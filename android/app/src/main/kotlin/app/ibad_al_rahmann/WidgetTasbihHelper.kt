package app.ibad_al_rahmann

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import org.json.JSONArray
import java.util.Calendar

/**
 * Raddid #1 + #2 — shared home-widget tasbih counter + dhikr-of-the-day.
 *
 * Single source of truth for the tasbih counter is the Flutter
 * SharedPreferences file ("FlutterSharedPreferences"), keys
 * "flutter.tasbeeh_*". The in-app screen (lib/screens/tasbeeh_screen.dart)
 * and this helper read/write the SAME keys, so the widget and the app stay
 * in sync. The Dart side stores the keys WITHOUT the "flutter." prefix —
 * the shared_preferences plugin adds it; the constants below MUST stay in
 * sync with lib/services/tasbih_keys.dart.
 *
 * Dhikr-of-the-day is picked deterministically from the app's own azkar
 * data (assets/data/morning.json + evening.json, bundled under
 * flutter_assets/) by day-of-year, so it changes every day without the
 * app needing to open. If the bundled JSON cannot be read/parsed, a
 * small built-in list of short canonical dhikrs is used instead.
 *
 * Rule 28: widget tasbih taps, counter sync and dhikr selection are
 * logged via NativeLogger (counts/indices only — never the dhikr text
 * or any user content).
 */
object WidgetTasbihHelper {

    const val PREFS_NAME = "FlutterSharedPreferences"
    const val KEY_COUNTER = "flutter.tasbeeh_counter"
    const val KEY_TARGET = "flutter.tasbeeh_target"
    const val KEY_TARGET_MODE = "flutter.tasbeeh_target_mode"
    const val KEY_ZEKR = "flutter.tasbeeh_zekr"

    const val ACTION_TASBIH_INCREMENT =
        "app.ibad_al_rahmann.action.TASBIH_INCREMENT"

    // Distinct PendingIntent request codes per provider. Must not collide
    // with the 999x widget-refresh codes or any alarm ID.
    const val REQUEST_CODE_SMALL = 9101
    const val REQUEST_CODE_LARGE = 9102
    const val REQUEST_CODE_WIDE = 9103
    const val REQUEST_CODE_TASBIH_WIDGET = 9104
    const val REQUEST_CODE_DHIKR_WIDGET = 9105

    private const val DEFAULT_TARGET = 33

    data class TasbihState(
        val count: Int,
        val target: Int,
        val targetMode: Boolean,
        val zekr: String,
    )

    data class DhikrOfDay(val text: String, val count: Int, val source: String)

    // Short canonical dhikrs, drawn from the app's azkar data. Used only
    // when the bundled morning/evening JSON cannot be read.
    private val FALLBACK_DHIKRS = listOf(
        DhikrOfDay("سُبْحَانَ اللَّهِ وَبِحَمْدِهِ.", 100, "fallback"),
        DhikrOfDay("سُبْحَانَ اللَّهِ وَالْحَمْدُ لِلَّهِ وَلَا إِلَهَ إِلَّا اللَّهُ وَاللَّهُ أَكْبَرُ.", 1, "fallback"),
        DhikrOfDay("لَا إِلَهَ إِلَّا اللَّهُ وَحْدَهُ لَا شَرِيكَ لَهُ، لَهُ الْمُلْكُ وَلَهُ الْحَمْدُ وَهُوَ عَلَى كُلِّ شَيْءٍ قَدِيرٌ.", 10, "fallback"),
        DhikrOfDay("أَسْتَغْفِرُ اللَّهَ الْعَظِيمَ وَأَتُوبُ إِلَيْهِ.", 1, "fallback"),
        DhikrOfDay("اللَّهُمَّ صَلِّ وَسَلِّمْ عَلَى نَبِيِّنَا مُحَمَّدٍ.", 10, "fallback"),
        DhikrOfDay("حَسْبِيَ اللَّهُ لَا إِلَهَ إِلَّا هُوَ عَلَيْهِ تَوَكَّلْتُ وَهُوَ رَبُّ الْعَرْشِ الْعَظِيمِ.", 7, "fallback"),
        DhikrOfDay("بِسْمِ اللَّهِ الَّذِي لَا يَضُرُّ مَعَ اسْمِهِ شَيْءٌ فِي الْأَرْضِ وَلَا فِي السَّمَاءِ وَهُوَ السَّمِيعُ الْعَلِيمُ.", 3, "fallback"),
    )

    private var cachedDayOfYear = -1
    private var cachedDhikr: DhikrOfDay? = null

    /** Reads the shared tasbih state. Same semantics as the in-app screen. */
    fun readTasbihState(context: Context): TasbihState {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val count = PrayerDataPatcher
            .getSafeLong(prefs, KEY_COUNTER, 0L).toInt().coerceAtLeast(0)
        val target = PrayerDataPatcher
            .getSafeLong(prefs, KEY_TARGET, DEFAULT_TARGET.toLong())
            .toInt().coerceIn(1, 100000)
        val targetMode = prefs.getBoolean(KEY_TARGET_MODE, true)
        val zekr = prefs.getString(KEY_ZEKR, "") ?: ""
        return TasbihState(count, target, targetMode, zekr)
    }

    /**
     * Increments the shared counter by one, mirroring the in-app screen:
     * in target mode the tap that reaches the target resets the count
     * to 0 for the next round (Yousef 2026-12-17 — previously it sat
     * stuck at the target). Returns the state after the tap. No
     * sound/vibration is triggered from the widget (Rule 13 — the
     * widget must stay silent).
     */
    fun incrementTasbih(context: Context): TasbihState {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val before = readTasbihState(context)
        val next = before.count + 1
        val reset = before.targetMode && before.target > 0 && next >= before.target
        val after = if (reset) 0 else next
        prefs.edit().putLong(KEY_COUNTER, after.toLong()).apply()
        NativeLogger.log(
            context,
            "Widget.tasbih: tap increment count ${before.count} -> $after " +
                "target=${before.target} targetMode=${before.targetMode} " +
                "reset=$reset",
        )
        return readTasbihState(context)
    }

    /** PendingIntent fired when the user taps the tasbih area of a widget. */
    fun tasbihTapPendingIntent(context: Context, requestCode: Int): PendingIntent {
        val intent = Intent(context, TasbihWidgetReceiver::class.java).apply {
            action = ACTION_TASBIH_INCREMENT
        }
        return PendingIntent.getBroadcast(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    /**
     * Refreshes all five widget providers (3 main + tasbih + dhikr).
     *
     * The tasbih instances are ALSO redrawn directly here (bypassing the
     * APPWIDGET_UPDATE broadcast round-trip) — the broadcast alone proved
     * unreliable for the tasbih widget (counter stuck at 4/33 for 2 days,
     * Dec 2026). The broadcast is kept for the other providers.
     */
    fun refreshAllWidgets(context: Context) {
        try {
            // Direct redraw of the tasbih widget first — the one that was
            // reported stuck. (The broadcast below still covers it too.)
            TasbihWidgetProvider.updateAllInstances(context)
            val appWidgetManager = AppWidgetManager.getInstance(context)
            val providers = arrayOf(
                PrayerWidgetProvider::class.java,
                PrayerWidgetLargeProvider::class.java,
                PrayerWidgetWideProvider::class.java,
                TasbihWidgetProvider::class.java,
                DhikrWidgetProvider::class.java,
            )
            var refreshed = 0
            for (provider in providers) {
                val ids = appWidgetManager.getAppWidgetIds(
                    ComponentName(context, provider),
                )
                if (ids.isNotEmpty()) {
                    val intent = Intent(context, provider).apply {
                        action = AppWidgetManager.ACTION_APPWIDGET_UPDATE
                        putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
                    }
                    context.sendBroadcast(intent)
                    refreshed += ids.size
                }
            }
            NativeLogger.log(
                context,
                "Widget.tasbih: refreshed $refreshed widget instance(s)",
            )
        } catch (e: Exception) {
            NativeLogger.log(
                context,
                "Widget.tasbih: refresh failed " +
                    "(${e.javaClass.simpleName}): ${e.message}",
            )
        }
    }

    /**
     * Deterministic dhikr-of-the-day: index = day-of-year % list size.
     * Result is cached per day so the bundled JSON is parsed at most once
     * a day per process.
     */
    fun selectDhikrOfDay(context: Context): DhikrOfDay {
        val dayOfYear = Calendar.getInstance().get(Calendar.DAY_OF_YEAR)
        val cached = cachedDhikr
        if (cached != null && cachedDayOfYear == dayOfYear) return cached
        val list = loadShortDhikrs(context)
        val picked = if (list.isNotEmpty()) {
            list[dayOfYear % list.size]
        } else {
            FALLBACK_DHIKRS[dayOfYear % FALLBACK_DHIKRS.size]
        }
        cachedDayOfYear = dayOfYear
        cachedDhikr = picked
        NativeLogger.log(
            context,
            "Widget.dhikrOfDay: dayOfYear=$dayOfYear source=${picked.source} " +
                "poolSize=${list.size} repeatCount=${picked.count} " +
                "chars=${picked.text.length}",
        )
        return picked
    }

    /**
     * Loads short dhikrs (20–140 chars, so they fit a widget line) from the
     * app's bundled morning/evening azkar JSON. Returns an empty list on
     * any failure — the caller falls back to [FALLBACK_DHIKRS].
     */
    private fun loadShortDhikrs(context: Context): List<DhikrOfDay> {
        val out = ArrayList<DhikrOfDay>()
        val seen = HashSet<String>()
        val files = arrayOf(
            "flutter_assets/assets/data/morning.json" to "morning.json",
            "flutter_assets/assets/data/evening.json" to "evening.json",
        )
        for ((assetPath, source) in files) {
            try {
                val json = context.assets.open(assetPath).bufferedReader().use {
                    it.readText()
                }
                val arr = JSONArray(json)
                var kept = 0
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    val raw = obj.optString("zekr", "")
                    val text = raw
                        .replace('\n', ' ')
                        .replace('\r', ' ')
                        .replace('\t', ' ')
                        .split(Regex("\\s+"))
                        .filter { it.isNotEmpty() }
                        .joinToString(" ")
                        .trim()
                    // Skip the intro entry and anything too long/short for
                    // a widget line. The intro is long, so the length cap
                    // drops it; the content check is a second guard.
                    if (text.length < 20 || text.length > 140) continue
                    if (text.contains("هيا فلنبدأ")) continue
                    if (!seen.add(text)) continue
                    out.add(
                        DhikrOfDay(
                            text = text,
                            count = obj.optInt("count", 1).coerceAtLeast(1),
                            source = source,
                        ),
                    )
                    kept++
                }
                NativeLogger.log(
                    context,
                    "Widget.dhikrOfDay: loaded $kept short dhikr(s) " +
                        "from $source (entries=${arr.length()})",
                )
            } catch (e: Exception) {
                NativeLogger.log(
                    context,
                    "Widget.dhikrOfDay: failed to load $source " +
                        "(${e.javaClass.simpleName}): ${e.message}",
                )
            }
        }
        return out
    }

    /**
     * Binds the dhikr-of-the-day + tasbih counter into a widget's
     * RemoteViews. Each provider passes its own layout view IDs.
     */
    fun bindDhikrAndTasbih(
        context: Context,
        views: RemoteViews,
        dhikrViewId: Int,
        countViewId: Int,
        tapViewId: Int,
        rowViewId: Int,
        requestCode: Int,
    ) {
        try {
            val dhikr = selectDhikrOfDay(context)
            val dhikrText = buildString {
                append("ذكر اليوم: ")
                append(dhikr.text)
                if (dhikr.count > 1) append(" ×").append(dhikr.count)
            }
            views.setTextViewText(dhikrViewId, toArabicDigits(dhikrText))
        } catch (e: Exception) {
            NativeLogger.log(
                context,
                "Widget.dhikrOfDay: bind failed " +
                    "(${e.javaClass.simpleName}): ${e.message}",
            )
        }
        try {
            val state = readTasbihState(context)
            val countText = if (state.targetMode) {
                "${state.count} / ${state.target}"
            } else {
                "${state.count}"
            }
            views.setTextViewText(countViewId, toArabicDigits(countText))
            val tapIntent = tasbihTapPendingIntent(context, requestCode)
            views.setOnClickPendingIntent(tapViewId, tapIntent)
            views.setOnClickPendingIntent(rowViewId, tapIntent)
        } catch (e: Exception) {
            NativeLogger.log(
                context,
                "Widget.tasbih: bind failed " +
                    "(${e.javaClass.simpleName}): ${e.message}",
            )
        }
    }

    private fun toArabicDigits(input: String): String {
        val english = arrayOf("0", "1", "2", "3", "4", "5", "6", "7", "8", "9")
        val arabic = arrayOf("٠", "١", "٢", "٣", "٤", "٥", "٦", "٧", "٨", "٩")
        var result = input
        for (i in english.indices) result = result.replace(english[i], arabic[i])
        return result
    }
}
