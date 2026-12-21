package com.kobani4k.player

import android.content.Context
import android.graphics.SurfaceTexture
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Handler
import android.os.Looper
import android.view.Surface
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.SeekParameters
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.source.MediaSource
import androidx.media3.exoplayer.trackselection.DefaultTrackSelector
import androidx.media3.exoplayer.drm.LocalMediaDrmCallback
import androidx.media3.exoplayer.drm.DefaultDrmSessionManager
import androidx.media3.exoplayer.drm.FrameworkMediaDrm
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import javax.crypto.Cipher
import javax.crypto.spec.SecretKeySpec
import javax.crypto.spec.GCMParameterSpec
import android.util.Base64

/**
 * Native Kotlin ExoPlayer engine — Ghosten-level IPTV optimizations.
 *
 * Uses Texture-based rendering: ExoPlayer renders frames into a SurfaceTexture
 * provided by Flutter's TextureRegistry. Flutter displays it anywhere via
 * Texture(textureId). This allows the same video to appear on ANY page
 * (inline, fullscreen, PiP) without re-parenting issues.
 *
 * Key performance features (identical to Ghosten Player):
 * 1. forceEnableMediaCodecAsynchronousQueueing() — async HW decoder pipeline
 * 2. DefaultMediaSourceFactory + DefaultHttpDataSource — custom UA, cross-protocol redirects
 * 3. SeekParameters(3_000_000) — fast seeks on live streams
 * 4. HLS + RTSP + RTMP — all IPTV protocols natively supported
 */
@UnstableApi
class NativeExoPlayer(
    private val context: Context,
    private val methodChannel: MethodChannel,
    private val textureRegistry: TextureRegistry,
) : Player.Listener {

    private val handler = Handler(Looper.getMainLooper())
    private var player: ExoPlayer
    private var textureEntry: TextureRegistry.SurfaceTextureEntry? = null
    private var surface: Surface? = null

    /** Off-main-thread worker for the MyTV link refresh (see open()). */
    private val ioExecutor = java.util.concurrent.Executors.newSingleThreadExecutor()

    /** Bumped on every open() so a slow link refresh cannot replace a newer channel. */
    private var openGeneration = 0

    /**
     * Preferred audio track language, written by Dart from
     * `AppSettingsData.audioLanguage` (`auto` | `ar` | `en` | `ku`).
     */
    private var audioLanguage: String = "auto"

    /**
     * Applies [audioLanguage] to the player's track selection.
     *
     * `auto` clears the preference so ExoPlayer keeps its default choice.
     * Otherwise the preference is matched against the audio group's language,
     * which ExoPlayer reports as an ISO-639 code.
     */
    private fun applyAudioLanguage() {
        val lang = audioLanguage
        val params = player.trackSelectionParameters.buildUpon()

        // Only the audio overrides are touched — the video size cap set by
        // `setMaxResolution` lives on the same builder and must survive.
        params.clearOverridesOfType(C.TRACK_TYPE_AUDIO)

        if (lang != "auto") {
            val iso = when (lang) {
                "ar" -> "ara"
                "en" -> "eng"
                "ku" -> "kur"
                else -> null
            }
            if (iso != null) params.setPreferredAudioLanguage(iso)
        }

        player.trackSelectionParameters = params.build()
    }

    /** The Flutter texture ID — Dart reads this to create Texture(textureId) */
    var textureId: Long = -1
        private set

    // Ghosten-identical HTTP factory: cross-protocol redirects + custom User-Agent
    private val httpDataSourceFactory = DefaultHttpDataSource.Factory()
        .setAllowCrossProtocolRedirects(true)
        .setConnectTimeoutMs(8_000)
        .setReadTimeoutMs(8_000)

    init {
        player = buildPlayer()
        // setupTexture() is deferred to the "init" MethodChannel call.
        // This prevents startup crashes on Xiaomi/Android 15+ devices where the
        // Flutter view isn't fully attached when configureFlutterEngine is called.
        startPositionPolling()
    }

    fun getExoPlayerInstance(): ExoPlayer {
        return player
    }

    /**
     * Reads the buffer preference written by Dart (`AppSettingsData.persist`).
     *
     * SharedPreferences stores Dart's `settings_buffer_level` under the
     * `flutter.` prefix, so the raw value is one of `low`, `normal`, `high`.
     * Anything else (first run, unreadable prefs) falls back to `normal`,
     * which keeps the original 32s / 64s buffer.
     */
    private fun bufferLevel(): String {
        return try {
            context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                .getString("flutter.settings_buffer_level", "normal") ?: "normal"
        } catch (e: Exception) {
            "normal"
        }
    }

    /** Minimum buffer hold-back. Bigger = smoother on a weak connection. */
    private fun bufferMinMs(): Int = when (bufferLevel()) {
        "low" -> 15000
        "high" -> 60000
        else -> 32000
    }

    /** Maximum buffer ahead of the playhead. */
    private fun bufferMaxMs(): Int = when (bufferLevel()) {
        "low" -> 30000
        "high" -> 120000
        else -> 64000
    }

    /**
     * Builds the ExoPlayer with all Ghosten-level optimizations.
     */
    private fun buildPlayer(): ExoPlayer {
        val renderersFactory = DefaultRenderersFactory(context).apply {
            setEnableDecoderFallback(true)
            setExtensionRendererMode(DefaultRenderersFactory.EXTENSION_RENDERER_MODE_ON)
            forceEnableMediaCodecAsynchronousQueueing() // ← KEY: async MediaCodec pipeline
        }

        val mediaSourceFactory = DefaultMediaSourceFactory(context)
            .setDataSourceFactory(
                DefaultDataSource.Factory(context, httpDataSourceFactory)
            )

        val loadControl = DefaultLoadControl.Builder()
            .setBufferDurationsMs(
                bufferMinMs(),
                bufferMaxMs(),
                2500,  // Buffer for playback to start 2.5s
                5000   // Buffer for playback to resume 5s
            )
            .build()

        val exo = ExoPlayer.Builder(context)
            .setRenderersFactory(renderersFactory)
            .setMediaSourceFactory(mediaSourceFactory)
            .setLoadControl(loadControl)
            .setSeekParameters(SeekParameters(3_000_000, 3_000_000)) // Fast seeks for live
            .build()

        exo.addListener(this)

        // Default track params: start with SD for fastest first frame, auto-upgrades to HD
        exo.trackSelectionParameters = exo.trackSelectionParameters
            .buildUpon()
            .setMaxVideoSizeSd()
            .build()

        return exo
    }

    /**
     * Creates a Flutter SurfaceTexture and connects ExoPlayer's video output to it.
     * Flutter can then display this texture anywhere via Texture(textureId: id).
     */
    private fun setupTexture() {
        val entry = textureRegistry.createSurfaceTexture()
        textureEntry = entry
        textureId = entry.id()

        val surfaceTexture: SurfaceTexture = entry.surfaceTexture()
        surface = Surface(surfaceTexture)
        player.setVideoSurface(surface)
        
        // Notify Dart side of new texture ID
        sendEvent("onTextureChanged", textureId)
    }

    // ─── MethodChannel Command Handler ───────────────────────────────────

    fun handleMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "init" -> {
                // Reinitialize texture if this is called again (new Flutter instance)
                // This happens when navigating back to player screen
                if (textureEntry == null) {
                    setupTexture()
                }
                // Return the texture ID so Flutter can display it
                result.success(textureId)
            }
            "open" -> {
                val url = call.argument<String>("url") ?: run {
                    result.error("MISSING_URL", "url is required", null)
                    return
                }
                val headers = call.argument<Map<String, String>>("headers") ?: emptyMap()
                val drmScheme = call.argument<String>("drmScheme")
                val drmLicense = call.argument<String>("drmLicense")
                open(url, headers, drmScheme, drmLicense)
                result.success(null)
            }
            "play" -> {
                play()
                result.success(null)
            }
            "pause" -> {
                pause()
                result.success(null)
            }
            "seekTo" -> {
                val positionMs = call.argument<Number>("position")?.toLong() ?: 0L
                seekTo(positionMs)
                result.success(null)
            }
            "setVolume" -> {
                val vol = call.argument<Double>("volume") ?: 1.0
                player.volume = vol.toFloat()
                result.success(true)
            }
            "setSpeed" -> {
                val speed = call.argument<Number>("speed")?.toFloat() ?: 1.0f
                player.setPlaybackSpeed(speed)
                result.success(null)
            }
            "stop" -> {
                player.stop()
                result.success(null)
            }
            "dispose" -> {
                dispose()
                result.success(null)
            }
            "getPosition" -> {
                result.success(player.currentPosition)
            }
            "getDuration" -> {
                val dur = if (player.duration == C.TIME_UNSET) 0L else player.duration
                result.success(dur)
            }
            "setMaxResolution" -> {
                val maxHeight = call.argument<Number>("maxHeight")?.toInt() ?: 0
                if (maxHeight <= 0) {
                    // Auto — remove resolution cap
                    player.trackSelectionParameters = player.trackSelectionParameters
                        .buildUpon()
                        .clearVideoSizeConstraints()
                        .build()
                } else {
                    // Cap to specific height (e.g. 480, 720, 1080)
                    val maxWidth = (maxHeight * 16 / 9) // Assume 16:9
                    player.trackSelectionParameters = player.trackSelectionParameters
                        .buildUpon()
                        .setMaxVideoSize(maxWidth, maxHeight)
                        .build()
                }
                result.success(null)
            }
            "setAudioLanguage" -> {
                audioLanguage = call.argument<String>("language") ?: "auto"
                applyAudioLanguage()
                result.success(null)
            }
            "getVideoSize" -> {
                val w = player.videoSize.width
                val h = player.videoSize.height
                result.success(mapOf("width" to w, "height" to h))
            }
            "getTracks" -> {
                val videoTracks = mutableListOf<Map<String, Any>>()
                for (group in player.currentTracks.groups) {
                    if (group.type == C.TRACK_TYPE_VIDEO) {
                        val trackGroup = group.mediaTrackGroup
                        for (i in 0 until trackGroup.length) {
                            val format = trackGroup.getFormat(i)
                            val width = format.width
                            val height = format.height
                            val bitrate = format.bitrate
                            val codecs = format.codecs ?: ""
                            if (width > 0 && height > 0) {
                                videoTracks.add(mapOf(
                                    "width" to width,
                                    "height" to height,
                                    "bitrate" to bitrate,
                                    "codecs" to codecs
                                ))
                            }
                        }
                    }
                }
                result.success(videoTracks)
            }
            else -> result.notImplemented()
        }
    }

    // ─── Player Operations ───────────────────────────────────────────────

    private fun decryptUrl(encryptedText: String): String {
        if (encryptedText.isEmpty() || encryptedText.startsWith("http")) return encryptedText
        try {
            if (encryptedText.startsWith("AES:")) {
                val base64Str = encryptedText.substring(4)
                val decoded = Base64.decode(base64Str, Base64.DEFAULT)
                val keyStr = "KOBANI_TV_SECURE_AES_KEY_2026_X0X".substring(0, 32)
                val keySpec = SecretKeySpec(keyStr.toByteArray(Charsets.UTF_8), "AES")
                val iv = ByteArray(16)
                val gcmSpec = GCMParameterSpec(128, iv)
                val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                cipher.init(Cipher.DECRYPT_MODE, keySpec, gcmSpec)
                val decryptedBytes = cipher.doFinal(decoded)
                return String(decryptedBytes, Charsets.UTF_8)
            } else {
                // Legacy XOR
                val key = "KOBANI_TV_SECRET_2026"
                val bytes = Base64.decode(encryptedText, Base64.DEFAULT)
                val result = ByteArray(bytes.size)
                for (i in bytes.indices) {
                    result[i] = (bytes[i].toInt() xor key[i % key.length].code).toByte()
                }
                return String(result)
            }
        } catch (e: Exception) {
            return encryptedText
        }
    }

    private fun isVpnOrProxyActive(): Boolean {
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val activeNetwork = cm.activeNetwork ?: return false
        val caps = cm.getNetworkCapabilities(activeNetwork) ?: return false
        if (caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) ||
            !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)) return true

        try {
            val interfaces = java.net.NetworkInterface.getNetworkInterfaces()
            while (interfaces != null && interfaces.hasMoreElements()) {
                val iface = interfaces.nextElement()
                if (iface.isUp) {
                    val name = iface.name.lowercase()
                    if (name.contains("tun") || name.contains("tap") || name.contains("ppp") || 
                        name.contains("pcap") || name.startsWith("utun")) {
                        return true
                    }
                }
            }
        } catch (_: Exception) {}

        // Check system-level proxy properties set by sniffers like HttpCanary
        val proxyHost = System.getProperty("http.proxyHost")
        val proxyPort = System.getProperty("http.proxyPort")
        if (!proxyHost.isNullOrEmpty() && !proxyPort.isNullOrEmpty()) return true
        val httpsProxy = System.getProperty("https.proxyHost")
        if (!httpsProxy.isNullOrEmpty()) return true
        return false
    }

    private fun open(url: String, headers: Map<String, String>, drmScheme: String?, drmLicense: String?) {
        // ── SECURITY: Pre-flight VPN/Proxy check ──────────────────────────
        // If a VPN or system proxy is active, refuse to open the stream.
        // This starves packet sniffers (HttpCanary, PCAPdroid) of ANY traffic.
        if (isVpnOrProxyActive()) {
            handler.post { sendEvent("vpn_detected", true) }
            return
        }
        player.stop()

        // Recreate texture to ensure clean state when opening new stream
        // This fixes black screen issue when navigating between tabs
        textureEntry?.release()
        textureEntry = null
        surface?.release()
        surface = null
        setupTexture()

        // Apply custom User-Agent from headers
        val userAgent = headers["User-Agent"] ?: "SmartIPTV"
        httpDataSourceFactory.setUserAgent(userAgent)

        // Set custom headers (Always set, so we clear previous channel's headers if empty)
        httpDataSourceFactory.setDefaultRequestProperties(headers)

        // Re-apply the audio language preference: a new media source resets
        // the track overrides that were set for the previous channel.
        applyAudioLanguage()

        var finalUrl = decryptUrl(url)
        var finalDrmScheme = drmScheme
        var finalDrmLicense = drmLicense

        if (url.contains("|drmScheme=")) {
            val parts = url.split("|")
            finalUrl = parts[0]
            val params = parts[1].split("&")
            for (param in params) {
                if (param.startsWith("drmScheme=")) {
                    finalDrmScheme = param.substringAfter("drmScheme=")
                } else if (param.startsWith("drmLicense=")) {
                    finalDrmLicense = param.substringAfter("drmLicense=")
                }
            }
        }

        // MyTV live links embed a session token that the stream hosts reject once
        // it goes stale (HTTP 406 "Rejected SessionID"). Swap in the token the
        // backend issues right now; if it cannot be reached the original URL is
        // used as before. This is a network call, so it runs off the main thread
        // and re-enters openResolved() once the link is known.
        // Bumped for every open() so a slow resolution can never override a
        // channel the user picked after it.
        val generation = ++openGeneration
        if (!MyTvLinks.looksLikeMyTvLink(finalUrl)) {
            openResolved(finalUrl, finalDrmScheme, finalDrmLicense)
            return
        }

        val pendingUrl = finalUrl
        val pendingScheme = finalDrmScheme
        val pendingLicense = finalDrmLicense
        ioExecutor.execute {
            val resolved = try {
                MyTvLinks.resolve(pendingUrl)
            } catch (e: Exception) {
                android.util.Log.w("NativeExoPlayer", "MyTV link refresh failed: ${e.message}")
                pendingUrl
            }
            handler.post {
                // A newer open() arrived while we were resolving — drop this one
                // so a stale channel can never replace the one the user picked.
                if (generation != openGeneration) return@post
                openResolved(resolved, pendingScheme, pendingLicense)
            }
        }
    }

    /** Builds the MediaItem for [finalUrl] and hands it to ExoPlayer. */
    private fun openResolved(finalUrl: String, finalDrmScheme: String?, finalDrmLicense: String?) {
        if (isDisposed) return

        val builder = MediaItem.Builder().setUri(finalUrl)
        
        if (finalUrl.contains("m3u8", ignoreCase = true)) {
            builder.setMimeType(androidx.media3.common.MimeTypes.APPLICATION_M3U8)
        } else if (finalUrl.contains("mpd", ignoreCase = true)) {
            builder.setMimeType(androidx.media3.common.MimeTypes.APPLICATION_MPD)
        }

        if (!finalDrmScheme.isNullOrEmpty() && !finalDrmLicense.isNullOrEmpty()) {
            val schemeUuid = when (finalDrmScheme!!.lowercase()) {
                "widevine" -> androidx.media3.common.C.WIDEVINE_UUID
                "playready" -> androidx.media3.common.C.PLAYREADY_UUID
                "clearkey" -> androidx.media3.common.C.CLEARKEY_UUID
                else -> androidx.media3.common.C.WIDEVINE_UUID
            }
            val drmConfigBuilder = MediaItem.DrmConfiguration.Builder(schemeUuid)
            
            if (finalDrmScheme!!.lowercase() == "clearkey" && finalDrmLicense!!.contains(":") && !finalDrmLicense!!.startsWith("http")) {
                try {
                    // Try parsing multiple keys if comma separated
                    val keys = finalDrmLicense!!.split(",")
                    val jsonKeys = keys.map { keyPair ->
                        val parts = keyPair.split(":")
                        if (parts.size == 2) {
                            val kidHex = parts[0].trim()
                            val keyHex = parts[1].trim()
                            val kidBytes = kidHex.chunked(2).map { it.toInt(16).toByte() }.toByteArray()
                            val keyBytes = keyHex.chunked(2).map { it.toInt(16).toByte() }.toByteArray()
                            val kidB64 = android.util.Base64.encodeToString(kidBytes, android.util.Base64.URL_SAFE or android.util.Base64.NO_PADDING or android.util.Base64.NO_WRAP)
                            val keyB64 = android.util.Base64.encodeToString(keyBytes, android.util.Base64.URL_SAFE or android.util.Base64.NO_PADDING or android.util.Base64.NO_WRAP)
                            "{\"kty\":\"oct\",\"k\":\"${keyB64}\",\"kid\":\"${kidB64}\"}"
                        } else ""
                    }.filter { it.isNotEmpty() }.joinToString(",")
                    
                    val json = "{\"keys\":[$jsonKeys],\"type\":\"temporary\"}"
                    
                    // Create a local DRM callback and a custom session manager for ClearKey
                    val drmCallback = LocalMediaDrmCallback(json.toByteArray())
                    val drmSessionManager = DefaultDrmSessionManager.Builder()
                        .setUuidAndExoMediaDrmProvider(androidx.media3.common.C.CLEARKEY_UUID, FrameworkMediaDrm.DEFAULT_PROVIDER)
                        .build(drmCallback)
                    
                    val customMediaSource = DefaultMediaSourceFactory(context)
                        .setDataSourceFactory(DefaultDataSource.Factory(context, httpDataSourceFactory))
                        .setDrmSessionManagerProvider { drmSessionManager }
                        .createMediaSource(builder.build())
                        
                    player.setMediaSource(customMediaSource)
                    player.prepare()
                    player.playWhenReady = true
                    player.play()
                    return // Fast path, skip standard setMediaItem below
                } catch (e: Exception) {
                    drmConfigBuilder.setLicenseUri(finalDrmLicense)
                }
            } else {
                drmConfigBuilder.setLicenseUri(finalDrmLicense)
            }
            drmConfigBuilder.setForceDefaultLicenseUri(true)
            drmConfigBuilder.setForceSessionsForAudioAndVideoTracks(true)
            builder.setDrmConfiguration(drmConfigBuilder.build())
        }

        player.setMediaItem(builder.build())
        player.playWhenReady = true
        player.prepare()
    }

    private fun play() {
        when (player.playbackState) {
            Player.STATE_IDLE -> {
                player.prepare()
                player.play()
            }
            Player.STATE_ENDED -> {
                player.seekTo(0)
                player.play()
            }
            else -> player.play()
        }
    }

    private fun pause() {
        player.pause()
    }

    private fun seekTo(positionMs: Long) {
        player.seekTo(positionMs)
    }

    fun dispose() {
        isDisposed = true // Bug 6 fix: signals polling loop to stop immediately
        openGeneration++ // cancel any MyTV link refresh still in flight
        ioExecutor.shutdownNow()
        handler.removeCallbacksAndMessages(null)
        player.removeListener(this)
        player.setVideoSurface(null)
        player.release()
        surface?.release()
        surface = null
        textureEntry?.release()
        textureEntry = null
    }

    // ─── Player.Listener callbacks → Flutter Events ──────────────────────

    override fun onIsPlayingChanged(isPlaying: Boolean) {
        if (player.playbackState == Player.STATE_BUFFERING) return
        sendEvent("onPlayingChanged", isPlaying)
    }

    override fun onPlaybackStateChanged(playbackState: Int) {
        when (playbackState) {
            Player.STATE_BUFFERING -> {
                sendEvent("onBufferingChanged", true)
            }
            Player.STATE_READY -> {
                sendEvent("onBufferingChanged", false)
                sendEvent("onPlayingChanged", player.isPlaying)
                val dur = if (player.duration == C.TIME_UNSET) 0L else player.duration
                sendEvent("onDurationChanged", dur)
            }
            Player.STATE_ENDED -> {
                sendEvent("onPlayingChanged", false)
                sendEvent("onCompleted", true)
            }
            Player.STATE_IDLE -> {
                sendEvent("onBufferingChanged", false)
            }
        }
    }

    override fun onVideoSizeChanged(videoSize: VideoSize) {
        // Multiply by pixelWidthHeightRatio to handle anamorphic widescreen correctly
        val ratio = if (videoSize.pixelWidthHeightRatio > 0) videoSize.pixelWidthHeightRatio else 1.0f
        val displayWidth = (videoSize.width * ratio).toInt()
        
        // Ensure the native Flutter SurfaceTexture receives the correct buffer dimensions
        // to prevent hardware squishing before the Texture widget renders it
        textureEntry?.surfaceTexture()?.setDefaultBufferSize(displayWidth, videoSize.height)

        sendEvent("onVideoSizeChanged", mapOf(
            "width" to displayWidth,
            "height" to videoSize.height
        ))
    }

    override fun onPlayerError(error: PlaybackException) {
        // A MyTV token that expired mid-playback needs a fresh one: drop the
        // cached index so the retry the UI triggers resolves a new link.
        MyTvLinks.invalidate()
        sendEvent("onError", error.message ?: "Unknown playback error")
    }

    // ─── Position Polling (matches Ghosten's 1-second interval) ──────────

    private var isDisposed = false

    private fun startPositionPolling() {
        handler.postDelayed(object : Runnable {
            override fun run() {
                // Bug 6 fix: stop polling if player has been disposed to avoid
                // invoking MethodChannel on a dead Flutter engine
                if (isDisposed) return
                if (player.isPlaying) {
                    sendEvent("onPositionChanged", player.currentPosition)
                    sendEvent("onBufferPositionChanged", player.bufferedPosition)
                }
                handler.postDelayed(this, 500) // 500ms for smooth scrubber
            }
        }, 500)
    }

    // ─── Event Sending ───────────────────────────────────────────────────

    private fun sendEvent(event: String, data: Any?) {
        handler.post {
            methodChannel.invokeMethod(event, data)
        }
    }
}
