package com.brusk.player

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

    /**
     * Serialises the backend fetch only — NOT the callers that already have a
     * fresh list.
     *
     * This used to be a plain `@Synchronized` on [ensureFresh], so while one
     * channel was waiting for the link list every other caller (channel zap,
     * MultiView tile) blocked behind it. Now at most one fetch runs at a time
     * and callers with a fresh list return immediately; a caller that actually
     * needs a new token (cold start, or the retry after `invalidate()`) waits
     * for the fetch that is already running instead of starting a second one —
     * handing back the token that just failed would only fail again.
     */
    private val fetchLock = java.util.concurrent.locks.ReentrantLock()
    private val fetchDone: java.util.concurrent.locks.Condition = fetchLock.newCondition()
    @Volatile private var fetchInFlight = false

    // ─── Public API ──────────────────────────────────────────────────────

    /** True for the tokenised MyTV links (every bundled live channel). */
    fun looksLikeMyTvLink(url: String): Boolean =
        url.contains("__ih__") || url.contains("__hi__")

    /**
     * Starts the link refresh in the background so the index is already warm
     * the first time the viewer opens a channel.
     *
     * Called from the app entry points. Without this the first channel of
     * every cold start paid the full backend round trip out of its own
     * playback start-up time.
     */
    fun warmUp() {
        // Cheap early-out before spawning a thread: the list is still fresh, a
        // fetch is already running, or the backend was asked moments ago. Keeps
        // a channel-zapping burst from spawning a thread per channel.
        val now = System.currentTimeMillis()
        if (index != null && now - fetchedAt < TTL_MS) return
        if (fetchInFlight) return
        if (now - lastAttempt < MIN_FORCE_GAP_MS) return
        Thread({
            try {
                ensureFresh()
            } catch (_: Exception) {
            }
        }, "MyTvLinks-warmup").start()
    }

    /**
     * Swap [url] for its current MyTV twin. Returns [url] untouched when it is
     * not a MyTV link, or when the backend cannot be reached — the caller then
     * still tries the original link.
     */
    fun resolve(url: String): String {
        if (!looksLikeMyTvLink(url)) return url
        // With no list at all, or after invalidate(), there is nothing usable
        // to fall back to, so wait for the fetch. Otherwise use what we have
        // and let the refresh happen behind the playback start.
        if (needsFresh()) ensureFresh()
        else warmUp()
        return lookup(url) ?: url
    }

    /** True when there is no usable, un-invalidated list to look a link up in. */
    private fun needsFresh(): Boolean {
        val current = index ?: return true
        if (current.byKey.isEmpty()) return true
        return System.currentTimeMillis() - fetchedAt >= TTL_MS
    }

    /**
     * Marks the cached link set as stale so the next [resolve] asks the backend
     * again. Called when playback fails: most MyTV failures are an expired
     * session token, and the only cure is a freshly issued link.
     *
     * Deliberately lock-free — it is called from the player's error callback on
     * the main thread, and the fetch runs on a worker. The index itself is
     * kept: if the refetch fails the old links are still tried, which is no
     * worse than having nothing. Clearing `fetchedAt` is what makes the next
     * [resolve] wait for a fresh token instead of reusing the failed one.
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

    /**
     * Refreshes the index when it is missing or older than [TTL_MS].
     *
     * Only ONE fetch ever runs: the first caller takes the fetch flag and does
     * the network call, and every caller that actually needs the new list
     * waits on [fetchDone] for it to finish instead of issuing a second (or a
     * stale) request. Callers that merely want a warm cache never get here —
     * they go through [warmUp].
     */
    private fun ensureFresh(): Boolean {
        val now = System.currentTimeMillis()
        val current = index

        // Fresh enough: no network needed.
        if (current != null && now - fetchedAt < TTL_MS) return true

        // Rate limit: never ask the backend more than once per gap, so a retry
        // loop (or an offline device) cannot hammer it.
        if (now - lastAttempt < MIN_FORCE_GAP_MS) return current != null

        fetchLock.lock()
        try {
            // Another thread is fetching: wait for its result rather than
            // starting a second fetch or returning the token that just failed.
            if (fetchInFlight) {
                while (fetchInFlight) {
                    try {
                        fetchDone.await()
                    } catch (_: InterruptedException) {
                        Thread.currentThread().interrupt()
                        return index != null
                    }
                }
                return index != null
            }
            fetchInFlight = true
            lastAttempt = System.currentTimeMillis()
        } finally {
            fetchLock.unlock()
        }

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
        } finally {
            fetchLock.lock()
            try {
                fetchInFlight = false
                fetchDone.signalAll()
            } finally {
                fetchLock.unlock()
            }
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
