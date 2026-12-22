package com.kobani4k.app

import android.app.UiModeManager
import android.content.Context
import android.content.res.Configuration
import android.os.Build

/**
 * Shared device classification for car head units (BYD DiLink, Android
 * Automotive, Chinese aftermarket IVI units).
 *
 * A head unit is a wide, touch-first landscape panel with no telephony and no
 * battery — exactly the shape the TV-box heuristics in [MainActivity] look for,
 * and exactly the shape that produces "ppp"/"tun" modem interfaces the
 * VPN/proxy guard treats as a sniffer. Both need to know about it.
 */
object DeviceEnvironment {

    private const val PREFS = "FlutterSharedPreferences"

    /** Explicit user choice, read straight from the Flutter prefs file. */
    fun forcedMode(context: Context): String? {
        return try {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            prefs.getString("flutter.device_mode", null) ?: prefs.getString("device_mode", null)
        } catch (_: Exception) {
            null
        }
    }

    /**
     * True when the mode was picked by hand on the Device mode settings page.
     *
     * Onboarding also writes `device_mode`, so an auto-detected value cannot be
     * told apart from a deliberate one. Older builds could store "tv" for a car
     * head unit that was misread as a TV box; without this flag that stale value
     * would keep such a unit locked in the D-pad TV shell for good.
     */
    fun forcedModeIsExplicit(context: Context): Boolean {
        return try {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            prefs.getBoolean("flutter.device_mode_explicit", false) ||
                prefs.getBoolean("device_mode_explicit", false)
        } catch (_: Exception) {
            false
        }
    }

    private val keywordMarkers = listOf(
        "byd", "dilink", "di-link", "di link",
        "automotive", "headunit", "head unit", "head-unit",
        "cartablet", "car tablet", "carpad", "car pad",
        "caraudio", "car audio", "carkit", "ivi_", "ivi-",
        "tesla", "xpeng", "geely", "changan",
        "great wall", "haval", "denza", "fangchengbao", "yangwang"
    )

    private val wordMarker = Regex("\\b(car|vehicle|ivi|headunit|dilink)\\b")

    /** Build strings of the device, lowercased. */
    fun buildStrings(): String = listOf(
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

    /** Cached classification: the device identity cannot change at runtime. */
    @Volatile
    private var automotiveCache: Boolean? = null

    /**
     * True when this device is a car head unit / IVI unit.
     *
     * Deliberately conservative on TV boxes: no bare "alps" or "auto" markers,
     * which MediaTek TV boxes also carry.
     */
    fun isAutomotive(context: Context): Boolean {
        automotiveCache?.let { return it }

        val detected = detectAutomotive(context)
        automotiveCache = detected
        return detected
    }

    private fun detectAutomotive(context: Context): Boolean {
        try {
            val pm = context.packageManager
            if (pm.hasSystemFeature(android.content.pm.PackageManager.FEATURE_AUTOMOTIVE)) return true
            val uiModeManager = context.getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager
            if (uiModeManager?.currentModeType == Configuration.UI_MODE_TYPE_CAR) return true
        } catch (_: Exception) {}

        try {
            val props = buildStrings()
            if (keywordMarkers.any { props.contains(it) }) return true
            if (wordMarker.containsMatchIn(props)) return true
        } catch (_: Exception) {}

        try {
            val sp = Class.forName("android.os.SystemProperties")
            val get = sp.getMethod("get", String::class.java)
            val characteristics = (get.invoke(null, "ro.build.characteristics") as? String)?.lowercase() ?: ""
            if (characteristics.contains("automotive") || characteristics.contains("car")) return true
            val bydProp = (get.invoke(null, "ro.byd.model") as? String)?.lowercase() ?: ""
            if (bydProp.isNotEmpty()) return true
        } catch (_: Exception) {}

        return false
    }

    /** True for a proxy that points back at this device (127.0.0.1, ::1, localhost). */
    private fun isLoopbackHost(host: String): Boolean {
        val h = host.trim().lowercase().removePrefix("[").removeSuffix("]")
        return h == "127.0.0.1" || h == "::1" || h == "localhost" ||
            h.startsWith("127.") || h == "0.0.0.0"
    }

    /**
     * True when a real VPN transport or a traffic-sniffing proxy is active.
     *
     * Deliberately does NOT trust network interface names on a car head unit:
     * the built-in modem exposes "ppp0"/"ccmni0" style interfaces, which the old
     * name-based check reported as a packet sniffer and hard-blocked playback.
     * Packet sniffers (HttpCanary, PCAPdroid, mitmproxy) all create a VPN
     * transport or a *loopback* HTTP proxy, so those two signals are enough.
     *
     * A non-loopback proxy is only treated as a threat on phones: Chinese IVI
     * ROMs and carriers routinely configure a remote HTTP proxy on the built-in
     * modem, which is not an interception tool and must not lock the app out.
     */
    fun isVpnOrProxyActive(context: Context): Boolean {
        val automotive = isAutomotive(context)

        // 1. A real VPN transport. TRANSPORT_VPN is the canonical signal that
        //    HttpCanary/PCAPdroid/mitmproxy set. The "lacks NOT_VPN" fallback is
        //    kept on phones only: some vendor IVI ROMs mark their own internal
        //    data-routing network as VPN and would otherwise block the app.
        try {
            val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE)
                as? android.net.ConnectivityManager
            val activeNetwork = cm?.activeNetwork
            if (activeNetwork != null) {
                val caps = cm.getNetworkCapabilities(activeNetwork)
                if (caps != null) {
                    if (caps.hasTransport(android.net.NetworkCapabilities.TRANSPORT_VPN)) return true
                    if (!automotive &&
                        !caps.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
                    ) {
                        return true
                    }
                }
            }
        } catch (_: Exception) {}

        // 2. The proxy actually configured on the default network.
        //    A loopback proxy is what a sniffer installs on the Wi-Fi config.
        //    getDefaultProxy() is API 23; guard so an older ROM cannot throw
        //    NoSuchMethodError (an Error, which catch(Exception) would miss).
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            try {
                val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE)
                    as? android.net.ConnectivityManager
                val defaultProxy = cm?.defaultProxy
                if (defaultProxy != null && !defaultProxy.host.isNullOrEmpty()) {
                    if (isLoopbackHost(defaultProxy.host)) return true
                    if (!automotive) return true
                }
            } catch (_: Throwable) {}
        }

        // 3. JVM system proxy properties (set by Proxy.setHttpProxySystemProperty).
        try {
            val proxyHost = System.getProperty("http.proxyHost")
            val proxyPort = System.getProperty("http.proxyPort")
            if (!proxyHost.isNullOrEmpty() && !proxyPort.isNullOrEmpty()) {
                if (isLoopbackHost(proxyHost) || !automotive) return true
            }
            val httpsProxy = System.getProperty("https.proxyHost")
            if (!httpsProxy.isNullOrEmpty()) {
                if (isLoopbackHost(httpsProxy) || !automotive) return true
            }
        } catch (_: Exception) {}

        // 4. Interface names are only trusted off automotive devices, where a
        //    "ppp" interface really does mean a tunnel rather than a modem.
        if (!automotive) {
            try {
                val interfaces = java.net.NetworkInterface.getNetworkInterfaces()
                while (interfaces != null && interfaces.hasMoreElements()) {
                    val iface = interfaces.nextElement()
                    if (iface.isUp) {
                        val name = iface.name.lowercase()
                        if (name.contains("tun") || name.contains("tap") ||
                            name.contains("ppp") || name.contains("pcap") ||
                            name.startsWith("utun")
                        ) {
                            return true
                        }
                    }
                }
            } catch (_: Exception) {}
        }

        return false
    }
}
