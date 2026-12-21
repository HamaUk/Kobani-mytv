package com.kobani4k.app

import android.app.UiModeManager
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import androidx.media3.common.util.UnstableApi
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import android.content.Intent
import android.net.Uri
import androidx.core.content.FileProvider
import android.view.WindowManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.media.AudioAttributes
import android.os.Build
import android.content.ContentResolver
import io.flutter.plugin.common.MethodChannel
import com.kobani4k.player.NativeExoPlayer
import java.io.File

@UnstableApi
class MainActivity: FlutterActivity() {
    private val CHANNEL = "com.optic.iptv/device"
    private val PLAYER_CHANNEL = "com.kobani4k/native_player"

    private var nativeExoPlayer: NativeExoPlayer? = null

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        GlobalProxyBypass.apply() // Enforce proxy bypass for ExoPlayer and native HTTP
        if (isTelevisionDevice()) {
            val intent = android.content.Intent(this, com.kobani4k.app.tv.TvMainActivity::class.java)
            startActivity(intent)
            finish()
        }
        
        // Create Firebase Notification Channel with custom dragon_studio sound
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                "optic_tv_channel",
                "Match Notifications",
                NotificationManager.IMPORTANCE_HIGH
            )
            
            val soundId = resources.getIdentifier("dragon_studio", "raw", packageName)
            if (soundId != 0) {
                val soundUri = Uri.parse(ContentResolver.SCHEME_ANDROID_RESOURCE + "://" + packageName + "/" + soundId)
                val audioAttributes = AudioAttributes.Builder()
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                    .build()
                channel.setSound(soundUri, audioAttributes)
            }
            
            val notificationManager = getSystemService(NotificationManager::class.java)
            notificationManager?.createNotificationChannel(channel)
        }
    }

    /// Comprehensive TV / STB detection covering both certified Android TV / Google TV
    /// and non-certified AOSP TV boxes (e.g. "MY TV", "MyTV", "X96", "TX3", "T95", "H96", etc.)
    private fun isTelevisionDevice(): Boolean {
        // 1. Check user preference if manually forced to TV or Phone
        try {
            val prefs = getSharedPreferences("FlutterSharedPreferences", android.content.Context.MODE_PRIVATE)
            val forcedMode = prefs.getString("flutter.device_mode", null) ?: prefs.getString("device_mode", null)
            if (forcedMode == "tv") return true
            if (forcedMode == "phone") {
                // If explicitly set to phone, only honor it if it has touchscreen hardware (actual phone/tablet)
                val hasTouch = packageManager.hasSystemFeature(PackageManager.FEATURE_TOUCHSCREEN)
                if (hasTouch) return false
            }
        } catch (_: Exception) {}

        // 2. Official Android TV / Leanback feature checks
        val uiModeManager = getSystemService(UI_MODE_SERVICE) as? UiModeManager
        if (uiModeManager?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION) {
            return true
        }
        val pm = packageManager
        if (pm.hasSystemFeature(PackageManager.FEATURE_TELEVISION) ||
            pm.hasSystemFeature(PackageManager.FEATURE_LEANBACK)) {
            return true
        }

        // 3. Hardware feature: NO TOUCHSCREEN = TV Box / STB
        // Smartphones and tablets always have FEATURE_TOUCHSCREEN. TV boxes never do.
        val hasTouchScreen = pm.hasSystemFeature(PackageManager.FEATURE_TOUCHSCREEN)
        if (!hasTouchScreen) {
            return true
        }

        // 4. Device strings check: Model, Device, Product, Brand, Hardware, Fingerprint
        // Generic Chinese TV boxes frequently have "mytv", "tv", "box", "stb", "amlogic", "rockchip", etc.
        val allProps = listOf(
            Build.MODEL,
            Build.DEVICE,
            Build.PRODUCT,
            Build.MANUFACTURER,
            Build.BRAND,
            Build.BOARD,
            Build.HARDWARE,
            Build.FINGERPRINT,
            Build.DISPLAY
        ).joinToString(" ").lowercase()

        val tvKeywords = listOf(
            "mytv", "my tv", "my-tv", "my_tv", "mytv4k",
            "tvbox", "tv_box", "tv box", "smarttv", "smart tv",
            "amlogic", "rockchip", "allwinner", "mstar", "sunxi", "droidlogic", "realtek",
            "x96", "tx3", "t95", "h96", "tanix", "mxq", "a95x", "hk1", "vontar", "qplus",
            "m8s", "t95z", "mecool", "beelink", "minix", "mibox", "mitv", "xiaomi tv",
            "firetv", "aft", "shield", "bravia", "chromecast", "stb", "ott", "settop"
        )
        if (tvKeywords.any { allProps.contains(it) }) {
            return true
        }

        // 5. Battery + Telephony + Screen geometry check
        try {
            val hasTelephony = pm.hasSystemFeature(PackageManager.FEATURE_TELEPHONY)
            val hasEthernet = pm.hasSystemFeature(PackageManager.FEATURE_ETHERNET)
            val batteryIntent = registerReceiver(null, android.content.IntentFilter(android.content.Intent.ACTION_BATTERY_CHANGED))
            val isBatteryPresent = batteryIntent?.getBooleanExtra(android.os.BatteryManager.EXTRA_PRESENT, true) ?: true

            val dm = resources.displayMetrics
            val isLandscape = dm.widthPixels > dm.heightPixels
            val swDp = resources.configuration.smallestScreenWidthDp

            // A device without cellular telephony, without a battery (AC wall plugged), in landscape orientation
            if (!hasTelephony && !isBatteryPresent && isLandscape && swDp >= 540) {
                return true
            }
            // A device with Ethernet, no telephony, in landscape orientation
            if (!hasTelephony && hasEthernet && isLandscape && swDp >= 540 && (allProps.contains("box") || allProps.contains("tv"))) {
                return true
            }
        } catch (_: Exception) {}

        return false
    }

    private fun isPackageInstalled(packageName: String): Boolean {
        return try {
            packageManager.getPackageInfo(packageName, 0)
            true
        } catch (e: PackageManager.NameNotFoundException) {
            false
        }
    }

    /**
     * Batch form of [isPackageInstalled]. The Dart side used to call the
     * single-package method once per entry of a ~40 name blacklist, and the
     * whole app waited on that loop before drawing anything. One round trip
     * over the list keeps startup instant.
     */
    private fun installedPackages(packageNames: List<String>): List<String> {
        val found = ArrayList<String>()
        for (pkg in packageNames) {
            if (isPackageInstalled(pkg)) found.add(pkg)
        }
        return found
    }

    /**
     * Native OS-level VPN and Proxy detection.
     * Uses ConnectivityManager + NetworkCapabilities — the most reliable method on Android.
     * Also checks system proxy properties which packet sniffers like HttpCanary set.
     */
    fun isVpnOrProxyActive(): Boolean {
        // 1. Check for VPN transport and NOT_VPN capability via ConnectivityManager
        val cm = getSystemService(CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return false
        val activeNetwork = cm.activeNetwork
        if (activeNetwork != null) {
            val caps = cm.getNetworkCapabilities(activeNetwork)
            if (caps != null) {
                if (caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) ||
                    !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)) {
                    return true
                }
            }
        }
        // 2. Check for active network interfaces with tun/tap/ppp/pcap (packet capture proxies)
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

        // 3. Check for a system-level HTTP proxy (set by apps like HttpCanary, PCAPdroid)
        val proxyHost = System.getProperty("http.proxyHost")
        val proxyPort = System.getProperty("http.proxyPort")
        if (!proxyHost.isNullOrEmpty() && !proxyPort.isNullOrEmpty()) {
            return true
        }
        // 4. Check for HTTPS proxy as well
        val httpsProxy = System.getProperty("https.proxyHost")
        if (!httpsProxy.isNullOrEmpty()) {
            return true
        }
        return false
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Device info channel (existing)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "isTelevision") {
                result.success(isTelevisionDevice())
            } else if (call.method == "isVpnOrProxyActive") {
                result.success(isVpnOrProxyActive())
            } else if (call.method == "isPackageInstalled") {
                val packageName = call.argument<String>("packageName")
                if (packageName != null) {
                    result.success(isPackageInstalled(packageName))
                } else {
                    result.error("INVALID_ARGUMENT", "packageName is required", null)
                }
            } else if (call.method == "installedPackages") {
                // Batch: one call for the whole blacklist instead of ~40.
                val names = call.argument<List<String>>("packageNames") ?: emptyList()
                result.success(installedPackages(names))
            } else if (call.method == "installApk") {
                val apkPath = call.argument<String>("apkPath")
                if (apkPath != null) {
                    try {
                        val file = File(apkPath)
                        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, "application/vnd.android.package-archive")
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("INSTALL_FAILED", e.message, null)
                    }
                } else {
                    result.error("INVALID_ARGUMENT", "apkPath is required", null)
                }
            } else if (call.method == "launchTvInterface") {
                val intent = Intent(this@MainActivity, com.kobani4k.app.tv.TvMainActivity::class.java)
                startActivity(intent)
                finish()
                result.success(true)
            } else {
                result.notImplemented()
            }
        }

        // Native ExoPlayer channel — Texture-based rendering
        val playerChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PLAYER_CHANNEL)
        val player = NativeExoPlayer(
            context = this,
            methodChannel = playerChannel,
            textureRegistry = flutterEngine.renderer,
        )
        nativeExoPlayer = player

        // Route player MethodChannel calls to the native engine
        playerChannel.setMethodCallHandler { call, result ->
            player.handleMethodCall(call, result)
        }

        // Register the PlatformView factory for HDR-capable SurfaceView rendering
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "com.kobani4k/native_player_view",
            com.kobani4k.player.NativeExoPlayerPlatformViewFactory(player)
        )
    }

    override fun onDestroy() {
        nativeExoPlayer?.dispose()
        nativeExoPlayer = null
        super.onDestroy()
    }
}
