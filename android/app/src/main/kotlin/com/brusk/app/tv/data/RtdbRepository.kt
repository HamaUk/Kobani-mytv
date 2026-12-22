package com.brusk.app.tv.data

import android.util.Log
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.Call
import okhttp3.Callback
import okhttp3.ConnectionSpec
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import java.io.IOException
import java.security.SecureRandom
import java.security.cert.X509Certificate
import java.util.concurrent.TimeUnit
import javax.net.ssl.SSLContext
import javax.net.ssl.TrustManager
import javax.net.ssl.X509TrustManager

data class TvChannel(
    val name: String = "",
    val url: String = "",
    val url2: String? = null,
    val url2Name: String? = null,
    val url3: String? = null,
    val url3Name: String? = null,
    val group: String = "General",
    val logo: String? = null,
    val type: String = "live",
    val order: Int = 999999,
    val drmScheme: String? = null,
    val drmLicense: String? = null,
    val userAgent: String? = null,
    val referer: String? = null
) {
    fun isMovie(): Boolean {
        if (type == "movie") return true
        if (type == "live") return false

        val g = group.lowercase()
        val n = name.lowercase()

        if (g.contains("live tv") || g == "live" || n.contains(" (live)")) return false
        if (g.contains("tv") && !g.contains("movie") && !g.contains("cinema")) return false

        if (g == "movies" || g == "vod" || g == "cinema" || g == "films") return true

        val movieKeywords = listOf("vod", "box office", "uhd", "4k", "action", "comedy", "horror", "drama", "thriller", "animation", "documentary")
        val isTaggedName = movieKeywords.any { n.contains(it) }

        return isTaggedName || g.contains("movie") || g.contains("film")
    }

    fun isSport(): Boolean {
        if (type == "sport") return true
        // Catalogue movies are explicitly typed — keep the name heuristics
        // below from pulling them into the Sport tab ("Being John Malkovich"
        // matches 'bein', "Bloodsport" matches 'sport').
        if (type == "movie") return false

        val g = group.lowercase()
        val n = name.lowercase()

        val sportKeywords = listOf("sport", "bein", "ad sports", "ssc", "eurospot", "espn", "arena", "bt sport", "sky sport", "alkass", "starzplay sports")
        return sportKeywords.any { g.contains(it) } || sportKeywords.any { n.contains(it) }
    }
}

// Bug 2 fix: added 'icon' field with default empty string.
// Previous code passed icon URL as 3rd positional arg but TvChannelGroup
// only had (key, name, order: Int) — caused a type mismatch compile crash.
data class TvChannelGroup(
    val key: String,
    val name: String,
    val order: Int,
    val icon: String = ""
)

data class AppUpdateInfo(
    val isActive: Boolean,
    val apkUrl: String,
    val versionCode: Int,
    val versionName: String,
    val releaseNotes: String
)

/**
 * ─────────────────────────────────────────────────────────────────────────────
 *  RTDB REPOSITORY  —  REST access to the project's Realtime Database
 *
 *  Replaces the old PocketBase client (`api.optictv.cloud/api/collections/...`).
 *  Every call now goes to the same database the Flutter half of the app uses:
 *
 *    https://brusk-2a7de-default-rtdb.asia-southeast1.firebasedatabase.app
 *
 *  Two rules apply to the REST API and shape the code below:
 *
 *   1. **Node paths, not collections.** `…/sync/global/updateManager.json`
 *      returns the stored object (or `null`), not a `{items: [...]}` wrapper.
 *   2. **Values come back loosely typed.** A field typed by hand in the
 *      Firebase console arrives as a string ("true", "12") where the code wants
 *      a bool or an int, so everything is read through the `*Or` helpers.
 *
 *  If the database rules are not public, add the database secret to
 *  [DB_SECRET]; it is appended as `?auth=` and gives this client full access.
 *  Reads then succeed while the default deny rule stays in place.
 * ─────────────────────────────────────────────────────────────────────────────
 */
class RtdbRepository {
    private val client: OkHttpClient = run {
        val builder = OkHttpClient.Builder()
            .connectTimeout(15, TimeUnit.SECONDS)
            .readTimeout(15, TimeUnit.SECONDS)
            .writeTimeout(15, TimeUnit.SECONDS)
            .retryOnConnectionFailure(true)
            .connectionSpecs(listOf(
                ConnectionSpec.MODERN_TLS,
                ConnectionSpec.COMPATIBLE_TLS,
                ConnectionSpec.CLEARTEXT
            ))
            .addInterceptor { chain ->
                val original = chain.request()
                val requestWithHeaders = original.newBuilder()
                    .header("User-Agent", "Mozilla/5.0 (Linux; Android 10; BRUSK 4K TV) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36")
                    .header("Accept", "application/json")
                    .build()
                chain.proceed(requestWithHeaders)
            }

        try {
            val trustAllCerts = arrayOf<TrustManager>(object : X509TrustManager {
                override fun checkClientTrusted(chain: Array<X509Certificate>?, authType: String?) {}
                override fun checkServerTrusted(chain: Array<X509Certificate>?, authType: String?) {}
                override fun getAcceptedIssuers(): Array<X509Certificate> = arrayOf()
            })
            val sslContext = SSLContext.getInstance("TLS")
            sslContext.init(null, trustAllCerts, SecureRandom())
            builder.sslSocketFactory(sslContext.socketFactory, trustAllCerts[0] as X509TrustManager)
            builder.hostnameVerifier { _, _ -> true }
        } catch (e: Exception) {
            Log.e(TAG, "Failed to configure custom SSL", e)
        }

        builder.build()
    }

    companion object {
        private const val TAG = "RtdbRepository"

        /** Realtime Database instance for project `brusk-2a7de`. */
        const val BASE_URL = "https://brusk-2a7de-default-rtdb.asia-southeast1.firebasedatabase.app"

        /** Optional legacy database secret; appended as `?auth=` when set. */
        const val DB_SECRET = ""

        // Node paths — kept in sync with lib/services/rtdb.dart.
        const val PATH_PLAYLIST = "sync/global/managedPlaylist"
        const val PATH_GROUPS = "sync/global/channelGroups"
        const val PATH_ANNOUNCEMENT = "sync/global/announcement/globalannounce1"
        const val PATH_UPDATE_MANAGER = "sync/global/updateManager"
        const val PATH_ANALYTICS_EVENTS = "analytics/events"

        private val sessionId = java.util.UUID.randomUUID().toString()
        private var userId: String? = null

        /** Builds `BASE_URL/<path>.json`, with `?auth=` when a secret is set. */
        fun url(path: String): String {
            val clean = path.trim('/')
            val base = if (clean.isEmpty()) "$BASE_URL/.json" else "$BASE_URL/$clean.json"
            return if (DB_SECRET.isEmpty()) base else "$base?auth=$DB_SECRET"
        }

        // ── Loose JSON readers ────────────────────────────────────────────────
        // The console lets a bool be stored as "true" and a number as "12", so
        // no call site may rely on optBoolean/optInt alone.

        fun boolOf(obj: JSONObject, key: String, fallback: Boolean = false): Boolean {
            if (!obj.has(key) || obj.isNull(key)) return fallback
            return when (val v = obj.opt(key)) {
                is Boolean -> v
                is Number -> v.toInt() != 0
                is String -> when (v.trim().lowercase()) {
                    "true", "1", "yes", "on" -> true
                    "false", "0", "no", "off", "" -> false
                    else -> fallback
                }
                else -> fallback
            }
        }

        fun intOf(obj: JSONObject, key: String, fallback: Int = 0): Int {
            if (!obj.has(key) || obj.isNull(key)) return fallback
            return when (val v = obj.opt(key)) {
                is Int -> v
                is Number -> v.toInt()
                is Boolean -> if (v) 1 else 0
                is String -> v.trim().toIntOrNull() ?: v.trim().toDoubleOrNull()?.toInt() ?: fallback
                else -> fallback
            }
        }

        fun stringOf(obj: JSONObject, key: String, fallback: String = ""): String {
            if (!obj.has(key) || obj.isNull(key)) return fallback
            val v = obj.opt(key) ?: return fallback
            if (v == JSONObject.NULL) return fallback
            return v.toString()
        }

        /** Non-empty string, or `null` — the shape [TvChannel] stores. */
        private fun optString(obj: JSONObject, key: String, fallback: String? = null): String? {
            val s = stringOf(obj, key).trim()
            return s.ifEmpty { fallback }
        }
    }

    // ── Analytics ─────────────────────────────────────────────────────────────

    /**
     * Appends one analytics event to `analytics/events`.
     *
     * A plain `POST` to a Realtime Database location creates a child with a
     * push id, which is the REST equivalent of `push().set(...)`.
     */
    fun postAnalyticsEvent(eventType: String, channelId: String = "", channelName: String = "", context: android.content.Context? = null) {
        if (userId == null && context != null) {
            userId = android.provider.Settings.Secure.getString(context.contentResolver, android.provider.Settings.Secure.ANDROID_ID)
            if (userId == null) {
                userId = java.util.UUID.randomUUID().toString()
            }
        }
        val uid = userId ?: "unknown_tv_user"

        val json = JSONObject()
        json.put("user_id", uid)
        json.put("session_id", sessionId)
        json.put("event_type", eventType)
        json.put("channel_id", channelId)
        json.put("channel_name", channelName)
        json.put("created", System.currentTimeMillis())

        val mediaType = "application/json; charset=utf-8".toMediaType()
        val body = json.toString().toRequestBody(mediaType)
        val request = Request.Builder()
            .url(url(PATH_ANALYTICS_EVENTS))
            .post(body)
            .build()

        client.newCall(request).enqueue(object : Callback {
            override fun onFailure(call: Call, e: IOException) {
                Log.d(TAG, "Analytics event not sent: ${e.message}")
            }

            override fun onResponse(call: Call, response: Response) {
                response.close()
            }
        })
    }

    // ── Update manager ────────────────────────────────────────────────────────

    /**
     * Reads `sync/global/updateManager`.
     *
     * The record sits at the top level of that node — there is no list to unwrap
     * any more, and no `{items: [...]}` envelope. Returns `null` when the node
     * is missing, the update is switched off, or the request fails.
     */
    suspend fun checkAppUpdate(): AppUpdateInfo? = withContext(Dispatchers.IO) {
        try {
            val request = Request.Builder()
                .url(url(PATH_UPDATE_MANAGER))
                .build()
            val response = client.newCall(request).execute()
            response.use { res ->
                if (!res.isSuccessful) {
                    Log.d(TAG, "updateManager read failed: HTTP ${res.code}")
                    return@withContext null
                }
                val bodyString = res.body?.string().orEmpty()
                if (bodyString.isBlank() || bodyString == "null") return@withContext null

                val json = JSONObject(bodyString)
                // Some older records used `active` instead of `isActive`.
                val isActive = boolOf(json, "isActive", boolOf(json, "active", false))
                val apkUrl = stringOf(json, "apkUrl").trim()

                if (!isActive || apkUrl.isEmpty()) return@withContext null

                AppUpdateInfo(
                    isActive = true,
                    apkUrl = apkUrl,
                    versionCode = intOf(json, "versionCode", 999999),
                    versionName = stringOf(json, "versionName", "New Update").ifEmpty { "New Update" },
                    releaseNotes = stringOf(json, "releaseNotes", "A new update is available.")
                        .ifEmpty { "A new update is available." }
                )
            }
        } catch (e: Exception) {
            Log.d(TAG, "updateManager read error: ${e.message}")
            null
        }
    }

    // ── Published catalogue ───────────────────────────────────────────────────

    /**
     * Channels the owner published from the admin portal
     * (`sync/global/managedPlaylist`).
     *
     * The Realtime Database stores this node either as an object keyed by push
     * id or, for older records, as an array — a `JSONArray` is iterated by index
     * and a `JSONObject` by its keys, which is the same shape
     * `LocalCatalogue._parsePublished` handles on the Flutter side.
     *
     * Best effort: any failure returns an empty list so the bundled catalogue can
     * still paint the dashboard on an offline start.
     */
    suspend fun fetchPublishedChannels(): List<TvChannel> = withContext(Dispatchers.IO) {
        try {
            val request = Request.Builder()
                .url(url(PATH_PLAYLIST))
                .build()
            val response = client.newCall(request).execute()
            response.use { res ->
                if (!res.isSuccessful) {
                    Log.d(TAG, "managedPlaylist read failed: HTTP ${res.code}")
                    return@withContext emptyList()
                }
                val bodyString = res.body?.string().orEmpty()
                if (bodyString.isBlank() || bodyString == "null") return@withContext emptyList()

                val trimmed = bodyString.trim()
                val out = mutableListOf<TvChannel>()

                if (trimmed.startsWith("[")) {
                    val arr = org.json.JSONArray(trimmed)
                    for (i in 0 until arr.length()) {
                        arr.optJSONObject(i)?.let { out.add(channelOf(it)) }
                    }
                } else {
                    val root = JSONObject(trimmed)
                    val keys = root.keys()
                    while (keys.hasNext()) {
                        val key = keys.next()
                        root.optJSONObject(key)?.let { out.add(channelOf(it)) }
                    }
                }

                val channels = out.filter { it.url.isNotBlank() }
                Log.d(TAG, "Fetched ${channels.size} published channels from RTDB")
                channels
            }
        } catch (e: Exception) {
            Log.d(TAG, "managedPlaylist read error: ${e.message}")
            emptyList()
        }
    }

    /** Maps one published row onto [TvChannel]; unknown types fall back to `live`. */
    private fun channelOf(obj: JSONObject): TvChannel {
        val name = stringOf(obj, "name").trim().ifEmpty { "Unknown" }
        val rawGroup = stringOf(obj, "group").ifEmpty { stringOf(obj, "category", "General") }
        val logo = optString(obj, "logo") ?: optString(obj, "icon_url")
        val type = stringOf(obj, "type", "live").trim().lowercase().ifEmpty { "live" }

        return TvChannel(
            name = name,
            url = stringOf(obj, "url").trim(),
            url2 = optString(obj, "url2"),
            url2Name = optString(obj, "url2Name"),
            url3 = optString(obj, "url3"),
            url3Name = optString(obj, "url3Name"),
            group = rawGroup.ifEmpty { "General" },
            logo = logo,
            type = when (type) {
                "movie", "vod" -> "movie"
                "sport" -> "sport"
                else -> "live"
            },
            order = intOf(obj, "order", 999999),
            drmScheme = optString(obj, "drmScheme"),
            drmLicense = optString(obj, "drmLicense"),
            userAgent = optString(obj, "userAgent") ?: optString(obj, "user_agent"),
            referer = optString(obj, "referer")
        )
    }
}
