package com.kobani4k.app.tv.data

import android.content.Context
import android.util.Log
import java.io.ByteArrayOutputStream
import java.util.zip.GZIPInputStream
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject

/**
 * ─────────────────────────────────────────────────────────────────────────────
 *  LOCAL CATALOGUE  —  bundled assets, no login, no PocketBase
 *
 *  The Android TV half of the app now reads the same snapshots as the Flutter
 *  half. The files live in the Flutter asset folder
 *  (`assets/catalogue/mytv_channels.dat` and `mytv_movies.dat`), which Flutter
 *  packs into the APK's `assets/flutter_assets/...` directory — so they are
 *  readable here through the normal AssetManager at that prefixed path.
 *
 *  Both are gzipped JSON arrays of flat rows with single-letter keys:
 *
 *    i = id    n = name    u = stream url    g = group
 *    m = image  p = plot    r = rating        y = year
 *
 *  The extension is `.dat` on purpose: aapt2 transparently un-gzips assets
 *  named `*.gz`, which would inflate the APK by several megabytes.
 *
 *  Parsed once and cached — the movie table alone is ~12.8k rows.
 * ─────────────────────────────────────────────────────────────────────────────
 */
object LocalCatalogue {

    private const val TAG = "LocalCatalogue"
    private const val CHANNELS_ASSET = "flutter_assets/assets/catalogue/mytv_channels.dat"
    private const val MOVIES_ASSET = "flutter_assets/assets/catalogue/mytv_movies.dat"

    @Volatile private var channelsCache: List<TvChannel>? = null
    @Volatile private var moviesCache: List<TvChannel>? = null

    /** Live TV rows (dead rows with an empty URL are dropped). */
    suspend fun channels(context: Context): List<TvChannel> {
        channelsCache?.let { return it }
        val list = withContext(Dispatchers.IO) { load(context, CHANNELS_ASSET, isMovie = false) }
        channelsCache = list
        Log.d(TAG, "Loaded ${list.size} live channels from bundled catalogue")
        return list
    }

    /** VOD rows. */
    suspend fun movies(context: Context): List<TvChannel> {
        moviesCache?.let { return it }
        val list = withContext(Dispatchers.IO) { load(context, MOVIES_ASSET, isMovie = true) }
        moviesCache = list
        Log.d(TAG, "Loaded ${list.size} movies from bundled catalogue")
        return list
    }

    /** Live rows first, then movies — the shape DashboardScreen expects. */
    suspend fun all(context: Context): List<TvChannel> =
        channels(context) + movies(context)

    /**
     * Group list derived from the catalogue itself, ordered by entry count
     * (biggest categories first) so the meaty ones lead the TV category rail.
     */
    suspend fun groups(context: Context): List<TvChannelGroup> {
        val counts = LinkedHashMap<String, Int>()
        for (c in all(context)) {
            val g = c.group.ifEmpty { "General" }
            counts[g] = (counts[g] ?: 0) + 1
        }
        return counts.entries
            .sortedWith(compareByDescending<Map.Entry<String, Int>> { it.value }.thenBy { it.key })
            .mapIndexed { index, e -> TvChannelGroup(key = e.key, name = e.key, order = index) }
    }

    private fun load(context: Context, assetPath: String, isMovie: Boolean): List<TvChannel> {
        return try {
            val bytes = context.assets.open(assetPath).use { readAll(it) }
            val json = String(gunzip(bytes), Charsets.UTF_8)
            val array = JSONArray(json)
            val out = ArrayList<TvChannel>(array.length())
            for (i in 0 until array.length()) {
                val row = array.optJSONObject(i) ?: continue
                val url = row.optString("u", "").trim()
                if (url.isEmpty()) continue

                // Fold year + rating into the description so the detail screen
                // has something to show; TvChannel has no rating/year fields.
                val year = row.optString("y", "").trim()
                val rating = row.optString("r", "").trim()
                val plot = row.optString("p", "").trim()
                val meta = buildList {
                    if (year.isNotEmpty()) add(year)
                    if (rating.isNotEmpty()) add("★ $rating")
                }.joinToString("  ·  ")
                val description = listOf(meta, plot)
                    .filter { it.isNotEmpty() }
                    .joinToString("\n")

                val name = row.optString("n", "").trim().ifEmpty { "Unknown" }
                val group = row.optString("g", "").trim().ifEmpty { if (isMovie) "Movies" else "General" }
                val image = row.optString("m", "").trim().ifEmpty { null }

                out.add(
                    TvChannel(
                        name = name,
                        url = url,
                        group = group,
                        logo = image,
                        type = if (isMovie) "movie" else "live"
                    )
                )
            }
            out
        } catch (e: Exception) {
            Log.e(TAG, "Failed to load $assetPath", e)
            emptyList()
        }
    }

    private fun readAll(input: java.io.InputStream): ByteArray {
        val buffer = ByteArrayOutputStream()
        val chunk = ByteArray(16 * 1024)
        while (true) {
            val read = input.read(chunk)
            if (read <= 0) break
            buffer.write(chunk, 0, read)
        }
        return buffer.toByteArray()
    }

    private fun gunzip(bytes: ByteArray): ByteArray {
        // Be tolerant: if the file is not actually gzipped, use it as-is.
        if (bytes.size < 2 || bytes[0] != 0x1f.toByte() || bytes[1] != 0x8b.toByte()) {
            return bytes
        }
        return GZIPInputStream(bytes.inputStream()).use { readAll(it) }
    }
}
