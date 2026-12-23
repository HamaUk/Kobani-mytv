package com.brusk.player

import android.content.Context
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.HttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.upstream.DefaultLoadErrorHandlingPolicy
import androidx.media3.exoplayer.upstream.LoadErrorHandlingPolicy

/**
 * ─────────────────────────────────────────────────────────────────────────────
 *  PLAYER TUNING  —  shared ExoPlayer settings for weak connections
 *
 *  Users on slow mobile / DSL lines reported two symptoms:
 *
 *   1. channels take very long to open, and
 *   2. once playing, live TV freezes every few seconds.
 *
 *  Both are buffering problems, and both were caused by the same hardcoded
 *  values in two different players (the TV [com.brusk.app.tv.ui.PlayerScreen]
 *  and the Flutter [NativeExoPlayer]) that ignored the user's buffer
 *  preference and treated every network hiccup as a fatal error:
 *
 *   • the TV player asked for only 2s of media before starting and 5s before
 *     resuming after a rebuffer. On a 1 Mbps line a 4 Mbps channel stalls
 *     again immediately, so the picture freezes, reloads, freezes again;
 *   • both players gave up after the stock 3 load retries (≈ 1s/2s/3s), so a
 *     six-second network dip tore the stream down and forced a full reopen;
 *   • the HTTP timeouts (8s connect / 8s read, or 10s / 15s) were short enough
 *     that a slow-but-working link was reported as a dead channel.
 *
 *  This object holds the numbers that replace them. The values are chosen so
 *  a channel still starts quickly (a couple of seconds) but the player then
 *  holds a real cushion, and so that a slow link is ridden out instead of
 *  being treated as an error.
 *
 *  Everything here stays live-friendly: the buffer *target* is not raised past
 *  ~20s, because a live channel that sits 60s behind the satellite feed is a
 *  different bug.
 * ─────────────────────────────────────────────────────────────────────────────
 */
@OptIn(UnstableApi::class)
object PlayerTuning {

    /** `low` / `normal` / `high`, the same preference the Flutter settings write. */
    enum class BufferLevel { LOW, NORMAL, HIGH }

    /** SharedPreferences key (written by Dart with the `flutter.` prefix). */
    private const val PREF_BUFFER_LEVEL = "flutter.settings_buffer_level"

    /** SharedPreferences key of the manual video quality cap. */
    const val PREF_VIDEO_QUALITY = "settings.video_quality"

    /** Reads the buffer preference; anything unreadable falls back to NORMAL. */
    fun bufferLevel(context: Context?): BufferLevel {
        val raw = try {
            context?.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                ?.getString(PREF_BUFFER_LEVEL, null)
        } catch (_: Exception) {
            null
        }
        return when (raw?.trim()?.lowercase()) {
            "low" -> BufferLevel.LOW
            "high" -> BufferLevel.HIGH
            else -> BufferLevel.NORMAL
        }
    }

    /**
     * Minimum media the player always tries to keep buffered.
     *
     * Deliberately modest: this is also the live delay the viewer sees, so it
     * is the one value that must not grow too far.
     */
    fun minBufferMs(level: BufferLevel): Int = when (level) {
        BufferLevel.LOW -> 8_000
        BufferLevel.NORMAL -> 12_000
        BufferLevel.HIGH -> 20_000
    }

    /** Maximum media buffered ahead of the playhead. The shock absorber. */
    fun maxBufferMs(level: BufferLevel): Int = when (level) {
        BufferLevel.LOW -> 40_000
        BufferLevel.NORMAL -> 60_000
        BufferLevel.HIGH -> 90_000
    }

    /** Media needed before playback may START. Small: nobody wants a slow join. */
    fun bufferForPlaybackMs(level: BufferLevel): Int = when (level) {
        BufferLevel.LOW -> 1_500
        BufferLevel.NORMAL -> 2_500
        BufferLevel.HIGH -> 4_000
    }

    /**
     * Media needed before playback RESUMES after a rebuffer.
     *
     * This is the anti-freeze value. Resuming with less than this makes the
     * player come back immediately and stall again a second later, which is
     * exactly the "freezing live stream" report. Waiting a little longer buys
     * a cushion that actually gets through the next segment.
     */
    fun bufferForPlaybackAfterRebufferMs(level: BufferLevel): Int = when (level) {
        BufferLevel.LOW -> 8_000
        BufferLevel.NORMAL -> 12_000
        BufferLevel.HIGH -> 16_000
    }

    /**
     * Builds a [DefaultLoadControl] for the given buffer preference.
     *
     * Time is prioritised over the byte threshold so a low-bitrate stream on a
     * slow link still fills its time window instead of stopping at a byte cap.
     */
    fun loadControl(level: BufferLevel): DefaultLoadControl =
        DefaultLoadControl.Builder()
            .setBufferDurationsMs(
                minBufferMs(level),
                maxBufferMs(level),
                bufferForPlaybackMs(level),
                bufferForPlaybackAfterRebufferMs(level),
            )
            .setPrioritizeTimeOverSizeThresholds(true)
            .build()

    // ── Network timeouts ──────────────────────────────────────────────────

    /**
     * Connect timeout. A DNS lookup plus TCP handshake on a congested mobile
     * network regularly needs more than the old 8s.
     */
    const val CONNECT_TIMEOUT_MS = 15_000

    /**
     * Read timeout. This is the gap allowed between two chunks of one segment;
     * a slow-but-working stream must not be killed by it.
     */
    const val READ_TIMEOUT_MS = 30_000

    /** HTTP factory with the shared slow-network-safe timeouts. */
    fun httpDataSourceFactory(userAgent: String): DefaultHttpDataSource.Factory =
        DefaultHttpDataSource.Factory()
            .setUserAgent(userAgent)
            .setAllowCrossProtocolRedirects(true)
            .setConnectTimeoutMs(CONNECT_TIMEOUT_MS)
            .setReadTimeoutMs(READ_TIMEOUT_MS)

    // ── Error handling ────────────────────────────────────────────────────

    /**
     * Load error policy tuned for live IPTV:
     *
     *  • a 4xx other than 408/429 is a dead link — fail immediately so the UI
     *    can fail over to the next server instead of hammering a dead host;
     *  • everything else (timeouts, socket resets, HTTP 5xx, truncated
     *    segments) is retried more often than the stock 3 times, with a short
     *    capped backoff, so a brief network dip never tears the stream down.
     */
    class LiveErrorPolicy(
        private val maxRetries: Int = 6,
    ) : DefaultLoadErrorHandlingPolicy(maxRetries) {

        override fun getRetryDelayMsFor(loadErrorInfo: LoadErrorHandlingPolicy.LoadErrorInfo): Long {
            val error = loadErrorInfo.exception

            if (error is HttpDataSource.InvalidResponseCodeException) {
                val code = error.responseCode
                // Permanently bad link: don't waste the failover window retrying.
                if (code in 400..499 && code != 408 && code != 429) return C.TIME_UNSET
            }

            val base = super.getRetryDelayMsFor(loadErrorInfo)
            if (base == C.TIME_UNSET) return C.TIME_UNSET

            // 0.75s, 1.5s, 2.25s … capped at 4s: quick enough that a recovered
            // network resumes playback while the viewer is still watching.
            return minOf(loadErrorInfo.errorCount * 750L, 4_000L)
        }
    }

    fun errorPolicy(): LoadErrorHandlingPolicy = LiveErrorPolicy()

    // ── Manual video quality cap ──────────────────────────────────────────

    /**
     * Height cap for the manual "Video quality" preference
     * (`settings.video_quality`), or `null` for no cap ("Auto").
     *
     * The TV settings screen has offered this choice for a long time but the
     * player never read it, so picking 480p to stop the freezing did nothing.
     */
    fun qualityHeightCap(quality: String?): Int? = when (quality?.trim()?.lowercase()) {
        "1080p (full hd)", "1080p" -> 1080
        "720p (hd)", "720p" -> 720
        "480p (sd)", "480p" -> 480
        "360p" -> 360
        else -> null // "Auto" / unset / unknown
    }

    /**
     * Bitrate ceiling that goes with [qualityHeightCap].
     *
     * Height alone is not enough: an HLS ladder can hold a 720p variant at
     * 5 Mbps, which a 1 Mbps line can never sustain. Capping the bitrate lets
     * ABR pick the variant that actually fits the connection.
     */
    fun qualityBitrateCap(height: Int?): Int? = when (height) {
        1080 -> 6_000_000
        720 -> 2_500_000
        480 -> 1_200_000
        360 -> 800_000
        else -> null
    }

    // ── Audio / subtitle language ─────────────────────────────────────────

    /**
     * ISO-639-2 code for a display name from the TV settings screen
     * ("English", "Kurdish Sorani", …), or `null` when the viewer picked
     * "Default" / "Off" / something unknown — the caller then leaves the
     * player's own choice alone.
     */
    fun isoLanguageCode(name: String?): String? = when (name?.trim()?.lowercase()) {
        "english" -> "eng"
        "arabic" -> "ara"
        "kurdish sorani", "kurdish kurmanji", "kurdish" -> "kur"
        "turkish" -> "tur"
        "french" -> "fra"
        "spanish" -> "spa"
        else -> null
    }
}
