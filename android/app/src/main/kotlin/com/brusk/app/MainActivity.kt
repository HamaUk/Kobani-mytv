package com.brusk.app

import android.app.UiModeManager
import android.content.pm.PackageManager
import android.content.res.Configuration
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
import com.brusk.player.NativeExoPlayer
import java.io.File

@UnstableApi
class MainActivity: FlutterActivity() {
    private val CHANNEL = "com.optic.iptv/device"
    private val PLAYER_CHANNEL = "com.brusk/native_player"

    private var nativeExoPlayer: NativeExoPlayer? = null

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        GlobalProxyBypass.apply() // Enforce proxy bypass for ExoPlayer and native HTTP
        // Warm the MyTV link index during Flutter start-up so the first channel
        // of a cold start does not pay the backend round trip itself.
        com.brusk.player.MyTvLinks.warmUp()
        if (isTelevisionDevice()) {
            val intent = android.content.Intent(this, com.brusk.app.tv.TvMainActivity::class.java)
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

    /**
     * Car head-unit / IVI detection (BYD DiLink, Android Automotive, Chinese
     * aftermarket units). These screens look exactly like a TV box to the
     * heuristics below — no telephony, no battery, wide landscape panel — but
     * they are touch-first and must keep the normal touch UI instead of being
     * pushed into the D-pad TV shell.
     */
    private fun isAutomotiveDevice(): Boolean = DeviceEnvironment.isAutomotive(this)

    /// Comprehensive TV / STB detection covering both certified Android TV / Google TV
    /// and non-certified AOSP TV boxes (e.g. "MY TV", "MyTV", "X96", "TX3", "T95", "H96", etc.)
    private fun isTelevisionDevice(): Boolean {
        // 1. A mode picked by hand on the Device mode settings page always wins.
        //    Onboarding also stores `device_mode`, so only the explicit flag is
        //    trusted here: a stale auto-detected "tv" from an older build (which
        //    read every car head unit as a TV box) must not win over the
        //    automotive check below.
        try {
            if (DeviceEnvironment.forcedModeIsExplicit(this)) {
                val forcedMode = DeviceEnvironment.forcedMode(this)
                if (forcedMode == "tv") return true
                if (forcedMode == "phone") {
                    val hasTouch = packageManager.hasSystemFeature(PackageManager.FEATURE_TOUCHSCREEN)
                    if (hasTouch || isAutomotiveDevice()) return false
                }
            }
        } catch (_: Exception) {}

        // 1b. Car head units are touch-first: never route them into the TV shell.
        //     This must run BEFORE the no-telephony / no-battery heuristics below,
        //     which a car screen matches exactly.
        try {
            if (isAutomotiveDevice()) return false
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
     *
     * Shared with the player engine via [DeviceEnvironment] so a car head unit's
     * "ppp0" modem interface is not mistaken for a tunnel.
     */
    fun isVpnOrProxyActive(): Boolean = DeviceEnvironment.isVpnOrProxyActive(this)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Device info channel (existing)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "isTelevision") {
                result.success(isTelevisionDevice())
            } else if (call.method == "isAutomotive") {
                result.success(isAutomotiveDevice())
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
                val intent = Intent(this@MainActivity, com.brusk.app.tv.TvMainActivity::class.java)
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
            "com.brusk/native_player_view",
            com.brusk.player.NativeExoPlayerPlatformViewFactory(player)
        )
    }

    override fun onDestroy() {
        nativeExoPlayer?.dispose()
        nativeExoPlayer = null
        super.onDestroy()
    }
}
