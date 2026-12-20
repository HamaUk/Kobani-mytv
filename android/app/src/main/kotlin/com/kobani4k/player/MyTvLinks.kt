package com.kobani4k.player

import android.util.Base64
import android.util.Log
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import java.util.concurrent.TimeUnit
import javax.crypto.Cipher
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * ─────────────────────────────────────────────────────────────────────────────
 *  MyTV LINK REFRESHER
 *
 *  The live-channel URLs shipped in `assets/catalogue/mytv_channels.dat` are
 *  NOT permanent: every one of them embeds a session token, and the stream
 *  hosts answer `406 Rejected SessionID` once that token is stale. That is why
 *  every channel showed "Stream Connection Lost" while the movie rows (plain
 *  .mp4 URLs, no token) kept working.
 *
 *  MyTV itself never stores those links either — it asks its backend for a
 *  fresh list on every launch and decrypts the blob before playing. This object
 *  does the same, so the bundled snapshot stays the offline fallback / channel
 *  index and the playable URL is always current:
 *
 *    1. POST the MyTV channel endpoint (unsigned, the server accepts it).
 *    2. The body is base64 with one decimal digit injected at the midpoint.
 *       Dropping that digit leaves valid base64; the digit picks the AES-128
 *       key = KEY_SEED rotated LEFT by (16 - digit). IV is fixed.
 *    3. Index the fresh links by a token-independent key
 *       (`normalised-host|cache/path/master.m3u8`) — the host and the path are
 *       stable across refreshes, only the token in front of `---/` changes.
 *    4. Map the catalogue URL onto its fresh twin just before playback.
 *
 *  Tokens are cached for [TTL_MS]; a failed refresh keeps the previous cache so
 *  a flaky network never turns a working link into a dead one.
 * ─────────────────────────────────────────────────────────────────────────────
 */
object MyTvLinks {

    private const val TAG = "MyTvLinks"

    private const val HOST = "https://api.appmytv.com"
    private const val PATH_CHANNELS = "/android/v2/channels/getChannelsDetail_local.php"
    private const val UA = "And\$MyTV"

    // Reverse-engineered from the MyTV client (com.ngc.FastTvLitePlus 3.15.1).
    private const val KEY_SEED = "9z_z%C*F-JaNdWgU"
    private const val IV_SEED = "t2w!W%u&F(J@McWf"

    /** How long a fetched link set is trusted before asking the backend again. */
    private const val TTL_MS = 15 * 60 * 1000L

    /**
     * Floor between two backend calls. The player retries after 3s / 6s / 9s,
     * so this has to stay below the first backoff — otherwise a retry would be
     * handed the very token that just failed.
     */
    private const val MIN_FORCE_GAP_MS = 3 * 1000L

    private class Index(
        val byKey: Map<String, String>,
        val byTail: Map<String, String>
    )

    private val client = OkHttpClient.Builder()
        .connectTimeout(8, TimeUnit.SECONDS)
        .readTimeout(25, TimeUnit.SECONDS)
        .writeTimeout(15, TimeUnit.SECONDS)
        .retryOnConnectionFailure(true)
        .build()

    @Volatile private var index: Index? = null
    @Volatile private var fetchedAt: Long = 0L
    @Volatile private var lastAttempt: Long = 0L

    // ─── Public API ──────────────────────────────────────────────────────

    /** True for the tokenised MyTV links (every bundled live channel). */
    fun looksLikeMyTvLink(url: String): Boolean =
        url.contains("__ih__") || url.contains("__hi__")

    /**
     * Swap [url] for its current MyTV twin. Returns [url] untouched when it is
     * not a MyTV link, or when the backend cannot be reached — the caller then
     * still tries the original link.
     */
    fun resolve(url: String): String {
        if (!looksLikeMyTvLink(url)) return url
        ensureFresh()
        return lookup(url) ?: url
    }

    /**
     * Marks the cached link set as stale so the next [resolve] asks the backend
     * again. Called when playback fails: most MyTV failures are an expired
     * session token, and the only cure is a freshly issued link.
     *
     * Deliberately lock-free — it is called from the player's error callback on
     * the main thread, and [ensureFresh] holds the lock while it is on the
     * network. The index itself is kept: if the refetch fails the old links are
     * still tried, which is no worse than having nothing.
     */
    fun invalidate() {
        fetchedAt = 0L
        lastAttempt = 0L
    }

    /**
     * Suspend wrapper for the Compose-for-TV screens, which resolve on
     * [kotlinx.coroutines.Dispatchers.IO] anyway.
     */
    suspend fun resolveSuspend(url: String): String =
        kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) { resolve(url) }

    // ─── Cache ───────────────────────────────────────────────────────────

    @Synchronized
    private fun ensureFresh(): Boolean {
        val now = System.currentTimeMillis()
        val current = index

        // Fresh enough: no network needed.
        if (current != null && now - fetchedAt < TTL_MS) return true

        // Rate limit: never ask the backend more than once per gap, so a retry
        // loop (or an offline device) cannot hammer it.
        if (now - lastAttempt < MIN_FORCE_GAP_MS) return current != null

        lastAttempt = now
        return try {
            val fresh = fetchIndex()
            if (fresh.byKey.isEmpty()) {
                false
            } else {
                index = fresh
                fetchedAt = System.currentTimeMillis()
                Log.d(TAG, "Refreshed ${fresh.byKey.size} MyTV links")
                true
            }
        } catch (e: Exception) {
            // Keep whatever we already had: an old token is better than none.
            Log.w(TAG, "MyTV link refresh failed: ${e.message}")
            false
        }
    }

    private fun lookup(url: String): String? {
        val idx = index ?: return null
        keyOf(url)?.let { k -> idx.byKey[k]?.let { return it } }
        tailOf(url)?.let { t -> idx.byTail[t]?.let { return it } }
        return null
    }

    // ─── Token-independent keys ──────────────────────────────────────────

    /**
     * `https://streamermytva.com/<TOKEN>---/cache/Iraqia-Kurd/master.m3u8`
     *                       →  `streamermytva.com|cache/iraqia-kurd/master.m3u8`
     *
     * The token in front of `---/` is the only part that changes per session.
     */
    private fun keyOf(url: String): String? {
        val host = hostOf(url) ?: return null
        val tail = tailOf(url) ?: return null
        return "$host|$tail"
    }

    private fun hostOf(url: String): String? {
        val u = url.trim()
        val marker = u.indexOf("---/")
        val head = if (marker >= 0) u.substring(0, marker) else u
        val host = head.substringAfter("://", head)
            .substringBefore('/')
            .lowercase()
            .removePrefix("www.")
            .substringBefore(':')
        return host.ifEmpty { null }
    }

    private fun tailOf(url: String): String? {
        val u = url.trim()
        val marker = u.indexOf("---/")
        if (marker < 0) return null
        val tail = u.substring(marker + 4).lowercase().trim()
        return tail.ifEmpty { null }
    }

    // ─── Network + decryption ────────────────────────────────────────────

    private fun fetchIndex(): Index {
        val body = JSONObject().apply {
            put("appVersion", "3.15.1")
            put("country", "IQ")
            put("deviceType", "Android")
            put("userId", "")
            put("uuid", UUID.randomUUID().toString())
        }.toString()

        val request = Request.Builder()
            .url(HOST + PATH_CHANNELS)
            .header("User-Agent", UA)
            .post(
                // ByteArray, not String: OkHttp's String overload appends
                // "; charset=utf-8" to the media type, and this endpoint
                // answers HTTP 500 to that Content-Type. The ByteArray
                // overload sends "application/json" verbatim.
                body.toByteArray(Charsets.UTF_8).toRequestBody("application/json".toMediaType())
            )
            .build()

        val text = client.newCall(request).execute().use { response ->
            if (!response.isSuccessful) throw IllegalStateException("HTTP ${response.code}")
            response.body?.string() ?: throw IllegalStateException("empty body")
        }

        val rows = JSONArray(decrypt(text))
        val byKey = HashMap<String, String>(rows.length() * 2)
        val byTail = HashMap<String, String>(rows.length() * 2)
        val ambiguousTails = HashSet<String>()

        for (i in 0 until rows.length()) {
            val row = rows.optJSONObject(i) ?: continue
            val link = row.optString("link", "").trim()
            if (link.isEmpty()) continue

            val key = keyOf(link) ?: continue
            byKey[key] = link

            val tail = tailOf(link) ?: continue
            if (byTail.containsKey(tail)) ambiguousTails.add(tail) else byTail[tail] = link
        }

        // A path shared by two different hosts cannot be resolved by path alone.
        for (t in ambiguousTails) byTail.remove(t)

        return Index(byKey, byTail)
    }

    /**
     * Undo MyTV's obfuscation: the response is base64 with a single decimal
     * digit inserted at len/2. That digit also selects the AES-128 key
     * (KEY_SEED rotated left by 16 - digit); the IV is fixed.
     */
    private fun decrypt(text: String): String {
        val blob = text.trim()
        val mid = blob.length / 2
        val digit = blob[mid] - '0'
        require(digit in 0..9) { "unexpected digit in MyTV payload" }

        val b64 = blob.substring(0, mid) + blob.substring(mid + 1)
        val raw = Base64.decode(b64, Base64.DEFAULT)

        val rotation = (16 - digit) % 16
        val key = (KEY_SEED.drop(rotation) + KEY_SEED.take(rotation)).toByteArray(Charsets.UTF_8)

        val cipher = Cipher.getInstance("AES/CBC/PKCS5Padding")
        cipher.init(
            Cipher.DECRYPT_MODE,
            SecretKeySpec(key, "AES"),
            IvParameterSpec(IV_SEED.toByteArray(Charsets.UTF_8))
        )
        return String(cipher.doFinal(raw), Charsets.UTF_8)
    }
}
