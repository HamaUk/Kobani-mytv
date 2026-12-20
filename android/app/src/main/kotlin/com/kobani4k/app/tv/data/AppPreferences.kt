package com.kobani4k.app.tv.data

import android.content.Context
import android.content.SharedPreferences

class AppPreferences(context: Context) {
    private val prefs: SharedPreferences = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)

    var videoQuality: String
        get() = prefs.getString("settings.video_quality", "Auto") ?: "Auto"
        set(value) = prefs.edit().putString("settings.video_quality", value).apply()

    var audioLang: String
        get() = prefs.getString("settings.audio_lang", "Default") ?: "Default"
        set(value) = prefs.edit().putString("settings.audio_lang", value).apply()

    var subLang: String
        get() = prefs.getString("settings.sub_lang", "Off") ?: "Off"
        set(value) = prefs.edit().putString("settings.sub_lang", value).apply()

    var parentalEnabled: Boolean
        get() = prefs.getBoolean("settings.parental", false)
        set(value) = prefs.edit().putBoolean("settings.parental", value).apply()

    var autoPlayNext: Boolean
        get() = prefs.getBoolean("settings.autoplay", true)
        set(value) = prefs.edit().putBoolean("settings.autoplay", value).apply()

    var timeFormat24h: Boolean
        get() = prefs.getBoolean("settings.time24h", false)
        set(value) = prefs.edit().putBoolean("settings.time24h", value).apply()

    var theme: String
        get() = prefs.getString("settings.theme", "Dark") ?: "Dark"
        set(value) = prefs.edit().putString("settings.theme", value).apply()
        
    // Example for login data if needed
    var isLoggedIn: Boolean
        get() = prefs.getBoolean("flutter.auth_logged_in", false)
        set(value) = prefs.edit().putBoolean("flutter.auth_logged_in", value).apply()
        
    var favoriteChannels: Set<String>
        get() = prefs.getStringSet("settings.favorites", emptySet()) ?: emptySet()
        set(value) = prefs.edit().putStringSet("settings.favorites", value).apply()

    var appLanguage: String
        get() = prefs.getString("flutter.settings.app_lang", "ckb") ?: "ckb"
        set(value) = prefs.edit().putString("flutter.settings.app_lang", value).apply()

    // ── Manual Sort ────────────────────────────────────────────────────────
    var lastSelectedCategory: String
        get() = prefs.getString("sort.last_category", "") ?: ""
        set(value) = prefs.edit().putString("sort.last_category", value).apply()

    // Group order: comma-separated ordered group names
    var groupSortOrder: List<String>
        get() {
            val raw = prefs.getString("sort.group_order", "") ?: ""
            return if (raw.isEmpty()) emptyList() else raw.split("|||")
        }
        set(value) = prefs.edit().putString("sort.group_order", value.joinToString("|||")).apply()

    // Per-group channel order: key = "sort.channel_order.<group>", value = comma-separated URLs
    fun getChannelSortOrder(group: String): List<String> {
        val key = "sort.channel_order.${group.hashCode()}"
        val raw = prefs.getString(key, "") ?: ""
        return if (raw.isEmpty()) emptyList() else raw.split("|||")
    }

    fun setChannelSortOrder(group: String, urls: List<String>) {
        val key = "sort.channel_order.${group.hashCode()}"
        prefs.edit().putString(key, urls.joinToString("|||")).apply()
    }

    fun clearAllSortOrders() {
        val editor = prefs.edit()
        prefs.all.keys.filter { it.startsWith("sort.") }.forEach { editor.remove(it) }
        editor.apply()
    }

    fun clear() {
        prefs.edit().clear().apply()
    }
}
