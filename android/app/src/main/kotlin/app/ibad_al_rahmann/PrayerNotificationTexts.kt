package app.ibad_al_rahmann

import android.content.Context
import org.json.JSONObject
import java.util.Calendar

/**
 * Rotating prayer notification texts (Nusuk / Salatuk wording).
 *
 * The texts live in the bundled JSON assets/data/prayer_notification_texts.json
 * (8 pools: fajr, dhuhr, jumuah, asr, maghrib, isha, shurouq, duha — each
 * entry has a "title" and a "body"). One different text is shown per day
 * per prayer, deterministically: index = dayOfYear % poolSize — the same
 * rule WidgetTasbihHelper.selectDhikrOfDay uses — so the text changes
 * every day without the app needing to open, cycles through the whole
 * pool, then repeats.
 *
 * Failure contract: [rotatingText] returns null on ANY failure (missing
 * file, bad JSON, unknown key, empty pool). Callers must fall back to the
 * app's fixed title/body — the notification must never crash and never
 * show an empty title/body.
 *
 * Rule 28: only counts/keys/indices are logged via NativeLogger — never
 * the text content itself.
 */
object PrayerNotificationTexts {

    private const val ASSET_PATH =
        "flutter_assets/assets/data/prayer_notification_texts.json"

    // In-memory cache of the parsed pools: key -> list of (title, body).
    // Loaded once per process; a failed load is remembered too, so a
    // build without the file (old APK) falls back quietly every time
    // instead of re-reading + re-logging on every schedule.
    @Volatile private var cachedPools: Map<String, List<Pair<String, String>>>? = null
    @Volatile private var cachedFailed = false

    /**
     * The rotating (title, body) for [key] ("fajr", "dhuhr", "jumuah",
     * "asr", "maghrib", "isha", "shurouq", "duha"), or null when the text
     * cannot be provided — the caller falls back to its fixed text.
     */
    fun rotatingText(context: Context, key: String): Pair<String, String>? {
        return try {
            val pools = loadPools(context) ?: return null
            val pool = pools[key]
            if (pool == null) {
                NativeLogger.log(context, "PrayerTexts: unknown key '$key'")
                return null
            }
            if (pool.isEmpty()) {
                NativeLogger.log(context, "PrayerTexts: empty pool '$key'")
                return null
            }
            val dayOfYear = Calendar.getInstance().get(Calendar.DAY_OF_YEAR)
            val index = dayOfYear % pool.size
            NativeLogger.log(
                context,
                "PrayerTexts: key=$key dayOfYear=$dayOfYear " +
                    "poolSize=${pool.size} index=$index",
            )
            pool[index]
        } catch (e: Exception) {
            NativeLogger.log(
                context,
                "PrayerTexts: rotatingText failed for key '$key' " +
                    "(${e.javaClass.simpleName}): ${e.message}",
            )
            null
        }
    }

    private fun loadPools(
        context: Context,
    ): Map<String, List<Pair<String, String>>>? {
        cachedPools?.let { return it }
        if (cachedFailed) return null
        return try {
            val json = context.assets.open(ASSET_PATH).bufferedReader().use {
                it.readText()
            }
            val obj = JSONObject(json)
            val out = HashMap<String, List<Pair<String, String>>>()
            val keys = obj.keys()
            while (keys.hasNext()) {
                val k = keys.next()
                val arr = obj.optJSONArray(k) ?: continue
                val list = ArrayList<Pair<String, String>>()
                for (i in 0 until arr.length()) {
                    val entry = arr.optJSONObject(i) ?: continue
                    val title = entry.optString("title", "").trim()
                    val body = entry.optString("body", "").trim()
                    if (title.isEmpty() || body.isEmpty()) continue
                    list.add(title to body)
                }
                if (list.isNotEmpty()) out[k] = list
            }
            cachedPools = out
            NativeLogger.log(
                context,
                "PrayerTexts: loaded ${out.size} pool(s), " +
                    "${out.values.sumOf { it.size }} entrie(s)",
            )
            out
        } catch (e: Exception) {
            cachedFailed = true
            NativeLogger.log(
                context,
                "PrayerTexts: failed to load $ASSET_PATH " +
                    "(${e.javaClass.simpleName}): ${e.message}",
            )
            null
        }
    }
}
