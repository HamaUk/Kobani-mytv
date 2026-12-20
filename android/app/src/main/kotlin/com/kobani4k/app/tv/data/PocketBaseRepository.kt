package com.kobani4k.app.tv.data

import android.util.Log
import kotlinx.coroutines.withContext
import kotlinx.coroutines.Dispatchers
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

class PocketBaseRepository {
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
                    .header("User-Agent", "Mozilla/5.0 (Linux; Android 10; KOBANI 4K TV) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36")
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
            Log.e("PocketBase", "Failed to configure custom SSL", e)
        }

        builder.build()
    }

    private val baseUrl = "https://api.optictv.cloud/api/collections"

    companion object {
        private val sessionId = java.util.UUID.randomUUID().toString()
        private var userId: String? = null
    }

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

        val mediaType = "application/json; charset=utf-8".toMediaType()
        val body = json.toString().toRequestBody(mediaType)
        val request = Request.Builder()
            .url("$baseUrl/analytics_events/records")
            .post(body)
            .build()
            
        client.newCall(request).enqueue(object : Callback {
            override fun onFailure(call: Call, e: IOException) {}
            override fun onResponse(call: Call, response: Response) { response.close() }
        })
    }

    suspend fun checkAppUpdate(): AppUpdateInfo? = withContext(Dispatchers.IO) {
        try {
            val request = Request.Builder()
                .url("$baseUrl/updateManager/records/globalupdate123")
                .build()
            val response = client.newCall(request).execute()
            if (!response.isSuccessful) return@withContext null
            val bodyString = response.body?.string() ?: ""
            val json = JSONObject(bodyString)
            
            return@withContext AppUpdateInfo(
                isActive = json.optBoolean("isActive", false),
                apkUrl = json.optString("apkUrl", ""),
                versionCode = json.optInt("versionCode", 999999),
                versionName = json.optString("versionName", "New Update"),
                releaseNotes = json.optString("releaseNotes", "A new update is available.")
            )
        } catch (e: Exception) {
            e.printStackTrace()
            return@withContext null
        }
    }

}
