package app.ibad_al_rahmann

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.content.res.ColorStateList
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import org.json.JSONArray
import java.util.Calendar

/**
 * NekhtemOverlay — «آية عند فتح الهاتف» Native Kotlin Overlay.
 *
 * Redesign approved by Yousef 2026-12-11 (decisions 2026-12-10 + the
 * safety package). The «الحفظ والتسميع» screen is DELETED: the feature
 * is this overlay only; stats, reciter download, the time window and
 * the tafsir book live behind the الورد اليومي entry
 * (NekhtemSettingsSection).
 *
 * Mechanism (unchanged): WindowManager + TYPE_APPLICATION_OVERLAY +
 * FLAG_SHOW_WHEN_LOCKED + SYSTEM_ALERT_WINDOW + arm-while-screen-off /
 * consume-on-screen-on via ScreenUnlockReceiver, 60-min expiry,
 * watchdog (+2 / +10 min, request codes 8885/8884). The overlay NEVER
 * wakes the screen.
 *
 * Touch model (unchanged):
 *   - VisualsView: full-screen flat light dark scrim, FLAG_NOT_TOUCHABLE.
 *     ALL touches pass through to the apps underneath.
 *   - ControlsView: a centred card (MATCH_PARENT width with margins,
 *     WRAP_CONTENT height) with FLAG_NOT_TOUCH_MODAL | FLAG_NOT_FOCUSABLE.
 *     It intercepts touches ONLY on the card itself.
 *
 * Card (Yousef screenshot spec, 2026-12-17 — replaces the 2026-12-11
 * card entirely): pure-black (dark) / cream (light) ornate bright-gold
 * frame with a geometric lattice band along the top edge, logo
 * centred inside a circular gold frame ring around the logo
 * itself, the ring tangent to (connected with) the semicircular
 * notch curving under it, empty behind the logo (no other
 * circles/flourishes/pendant/flying shapes, Yousef 2026-12-20/21),
 * compact spacing,
 * warm inner lighting like the app GoldCard (inner gradient + top
 * glow, bright not gloomy). Top icon row, physical positions: green
 * ✓ far left, clock («لاحقًا») next, «؟» and play on the right — plain
 * gold glyphs, 48dp targets. Ayah large cream/gold centred in the
 * bundled AmiriQuran font (Uthmani marks stay attached). Bottom
 * row: LEFT = next ayah, centre share beside the label
 * «(سورة X - آية N) جـ J» (no overlap), RIGHT = previous ayah
 * (Yousef: right goes back, left goes next, never reversed). The
 * card wraps its content height and sits centred vertically. Tafsir is HIDDEN by default and appears only when
 * «؟» is pressed (ornamental divider + book heading + text); card
 * height adapts, long ayah/tafsir scrolls, never truncated.
 * Background still follows the app theme light/dark resolution below
 * (dark = the screenshot, light = coherent cream variant); ✓ stays
 * green and the logo stays gold in every theme.
 *
 * Safety:
 *   - ✓ records IMMEDIATELY (Yousef, 2026-12-16: no confirm state, no
 *     delay): one tap queues the read once, advances the position
 *     once (wrapping 114:6 → 1:1), clears the pending-overlay record
 *     and dismisses. A re-entry guard makes a queued double tap a
 *     no-op, so the ayah can never advance twice.
 *   - The play button has visual states — loading (spinner), playing
 *     (pause icon; tap stops), error (red ring + Toast
 *     «تعذّر تشغيل الصوت»). Silence is forbidden: Dart forwards player
 *     state via the `nekhtemOverlayPlayState` method call, and a 25s
 *     loading timeout forces the error state if Dart never answers.
 *   - Play fallback (Flutter engine dead) opens the app HOME and plays
 *     the ayah there (payload `nekhtem_play:<pos>`; Dart plays without
 *     navigating — the old screen no longer exists), with a Toast so
 *     it is never silent.
 *   - Play once and stop. Repeat happens only when the user explicitly
 *     enabled it in Settings (verse-player loop / auto-play-next).
 *
 * Time window (Yousef's decision): always-on, OR a user-set window
 * (`nekhtem_overlay_window_enabled` + start/end minutes of day). The
 * gate applies to fresh shows on unlock only — an already-armed
 * pending overlay and in-card browsing are never blocked by it.
 *
 * Opt-in, OFF by default: nothing is shown unless the Dart pref
 * `nekhtem_overlay_enabled` is true AND Settings.canDrawOverlays() is
 * true. The permission is the SAME SYSTEM_ALERT_WINDOW permission
 * صلاتي uses.
 *
 * Prefs (written by Dart, read here — shared_preferences stores them
 * with the "flutter." prefix, plain keys accepted as fallback):
 *   - nekhtem_overlay_enabled (bool, default false)
 *   - nekhtem_overlay_window_enabled (bool, default false)
 *   - nekhtem_overlay_window_start_min / _end_min (int, minutes of day)
 *   - nekhtem_current_position (String "surah_ayah")
 *   - nekhtem_current_ayah_text (String, Unicode ayah text)
 *   - nekhtem_current_surah_name (String)
 *   - nekhtem_current_ayah_number (int)
 *   - nekhtem_current_tafsir_text / nekhtem_current_tafsir_book
 *   - nekhtem_overlay_theme_mode ("light"/"dark"/"system") +
 *     nekhtem_overlay_theme_<light|dark>_<card_bg|ayah_text|muted_text|
 *     accent|reference|play_bg|on_play|divider|scrim> (ARGB ints,
 *     written by Dart from the selected app theme)
 * Prefs written here:
 *   - nekhtem_overlay_read_queue (JSON array of "surah_ayah", appended
 *     on ✓ commit; the stats service drains it)
 *   - nekhtem_current_position (advanced/browsed; text fields cleared
 *     and re-derived by Dart — native has no Quran text source).
 */
object NekhtemOverlay {

    // ─── Prefs ───────────────────────────────────────────────────────────────
    private const val PREFS_FILE = "FlutterSharedPreferences"
    private const val KEY_ENABLED = "nekhtem_overlay_enabled"
    private const val KEY_WINDOW_ENABLED = "nekhtem_overlay_window_enabled"
    private const val KEY_WINDOW_START_MIN = "nekhtem_overlay_window_start_min"
    private const val KEY_WINDOW_END_MIN = "nekhtem_overlay_window_end_min"
    private const val KEY_POSITION = "nekhtem_current_position"
    private const val KEY_AYAH_TEXT = "nekhtem_current_ayah_text"
    private const val KEY_SURAH_NAME = "nekhtem_current_surah_name"
    private const val KEY_AYAH_NUMBER = "nekhtem_current_ayah_number"
    private const val KEY_READ_QUEUE = "nekhtem_overlay_read_queue"
    private const val KEY_TAFSIR_TEXT = "nekhtem_current_tafsir_text"
    private const val KEY_TAFSIR_BOOK = "nekhtem_current_tafsir_book"
    private const val KEY_THEME_MODE = "nekhtem_overlay_theme_mode"
    private const val KEY_THEME_PREFIX = "nekhtem_overlay_theme_"

    // ─── Pending overlay (screen-off arming, صلاتي pattern) ──────────────────
    private const val PENDING_OVERLAY_KEY = "nekhtem_pending_overlay_armed"
    private const val PENDING_OVERLAY_ARMED_MS_KEY = "nekhtem_pending_overlay_armed_ms"
    private const val PENDING_OVERLAY_MAX_AGE_MS = 60 * 60 * 1000L

    // ─── Watchdog alarms (8888 = صلاتي snooze, 8887/8886 = صلاتي watchdog) ───
    private const val WATCHDOG_ALARM_ID_FIRST = 8885
    private const val WATCHDOG_ALARM_ID_SECOND = 8884
    private const val WATCHDOG_PAYLOAD = "nekhtem_overlay_watchdog"

    private const val TAG = "NekhtemOverlay"

    /** Play loading longer than this with no Dart answer = error state. */
    private const val PLAY_LOADING_TIMEOUT_MS = 25_000L

    private var visualsView: View? = null
    private var controlsView: View? = null
    private var lastShowTimestamp: Long = 0L
    private var lastShownPosition: String = ""

    // ─── Live card state (main thread only) ──────────────────────────────────
    private val mainHandler = Handler(Looper.getMainLooper())

    /**
     * Set synchronously by the first ✓ tap on a shown card. It stays set
     * after dismissal until the next card is built, so a queued second
     * tap on the detached button cannot record/advance again.
     */
    private var readCommitStarted: Boolean = false
    private var playButtonView: FrameLayout? = null
    private var playIconView: ImageView? = null
    private var playSpinnerView: ProgressBar? = null
    private var playState: String = "idle"
    private var playTimeout: Runnable? = null
    private var appContext: Context? = null

    /** Cached AmiriQuran typeface for the ayah (loaded once per process). */
    private var cachedAyahTypeface: Typeface? = null
    private var ayahTypefaceLoadFailed: Boolean = false

    // ─── Theme palette (app theme, resolved at show time) ────────────────────
    /**
     * Colours for one show, resolved from the Dart-written palettes.
     * [label] is for the diagnostic log ("light"/"dark"/"fallback").
     */
    private data class OverlayPalette(
        val label: String,
        val cardBg: Int,
        val ayahText: Int,
        val mutedText: Int,
        val accent: Int,
        val reference: Int,
        val playBg: Int,
        val onPlay: Int,
        val divider: Int,
        val scrim: Int,
    )

    /** Previous fixed dark-gold card — used whenever theme prefs are absent/incomplete. */
    private val FALLBACK_PALETTE = OverlayPalette(
        label = "fallback",
        cardBg = 0xEE1E1C1A.toInt(),
        ayahText = Color.WHITE,
        mutedText = 0xFFCBB894.toInt(),
        accent = 0xFFD0A871.toInt(),
        reference = 0xFFE2BA84.toInt(),
        playBg = 0xFF9E6E2E.toInt(),
        onPlay = Color.WHITE,
        divider = 0x33D0A871.toInt(),
        scrim = 0x5912100E.toInt(),
    )

    /** Palette of the currently shown card (play-button ring redraws). */
    private var currentPalette: OverlayPalette = FALLBACK_PALETTE

    // ─── Quran tables (Hafs, 6,236 ayahs) ────────────────────────────────────
    // Ayah counts per surah (1..114). Used for prev/next navigation only.
    private val SURAH_AYAH_COUNTS = intArrayOf(
        7, 286, 200, 176, 120, 165, 206, 75, 129, 109,
        123, 111, 43, 52, 99, 128, 111, 110, 98, 135,
        112, 78, 118, 64, 77, 227, 93, 88, 69, 60,
        34, 30, 73, 54, 45, 83, 182, 88, 75, 85,
        54, 53, 89, 59, 37, 35, 38, 29, 18, 45,
        60, 49, 62, 55, 78, 96, 29, 22, 24, 13,
        14, 11, 11, 18, 12, 12, 30, 52, 52, 44,
        28, 28, 20, 56, 40, 31, 50, 40, 46, 42,
        29, 19, 36, 25, 22, 17, 19, 26, 30, 20,
        15, 21, 11, 8, 8, 19, 5, 8, 8, 11,
        11, 8, 3, 9, 5, 4, 7, 3, 6, 3,
        5, 4, 5, 6,
    )

    private val SURAH_NAMES = arrayOf(
        "الفاتحة", "البقرة", "آل عمران", "النساء", "المائدة",
        "الأنعام", "الأعراف", "الأنفال", "التوبة", "يونس",
        "هود", "يوسف", "الرعد", "إبراهيم", "الحجر",
        "النحل", "الإسراء", "الكهف", "مريم", "طه",
        "الأنبياء", "الحج", "المؤمنون", "النور", "الفرقان",
        "الشعراء", "النمل", "القصص", "العنكبوت", "الروم",
        "لقمان", "السجدة", "الأحزاب", "سبأ", "فاطر",
        "يس", "الصافات", "ص", "الزمر", "غافر",
        "فصلت", "الشورى", "الزخرف", "الدخان", "الجاثية",
        "الأحقاف", "محمد", "الفتح", "الحجرات", "ق",
        "الذاريات", "الطور", "النجم", "القمر", "الرحمن",
        "الواقعة", "الحديد", "المجادلة", "الحشر", "الممتحنة",
        "الصف", "الجمعة", "المنافقون", "التغابن", "الطلاق",
        "التحريم", "الملك", "القلم", "الحاقة", "المعارج",
        "نوح", "الجن", "المزمل", "المدثر", "القيامة",
        "الإنسان", "المرسلات", "النبأ", "النازعات", "عبس",
        "التكوير", "الانفطار", "المطففين", "الانشقاق", "البروج",
        "الطارق", "الأعلى", "الغاشية", "الفجر", "البلد",
        "الشمس", "الليل", "الضحى", "الشرح", "التين",
        "العلق", "القدر", "البينة", "الزلزلة", "العاديات",
        "القارعة", "التكاثر", "العصر", "الهمزة", "الفيل",
        "قريش", "الماعون", "الكوثر", "الكافرون", "النصر",
        "المسد", "الإخلاص", "الفلق", "الناس",
    )

    /** Standard juz start positions (surah to ayah), juz 1..30. */
    private val JUZ_STARTS = arrayOf(
        1 to 1, 2 to 142, 2 to 253, 3 to 93, 4 to 24, 4 to 148,
        5 to 82, 6 to 111, 7 to 88, 8 to 41, 9 to 93, 11 to 6,
        12 to 53, 15 to 1, 17 to 1, 18 to 75, 21 to 1, 23 to 1,
        25 to 21, 27 to 56, 29 to 46, 33 to 31, 36 to 28, 39 to 32,
        41 to 47, 46 to 1, 51 to 31, 58 to 1, 67 to 1, 78 to 1,
    )

    data class AyahRef(val surah: Int, val ayah: Int) {
        val position: String get() = "${surah}_$ayah"
    }

    // ─── Prefs helpers (flutter.-prefixed first, plain fallback) ─────────────
    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS_FILE, Context.MODE_PRIVATE)

    private fun getPrefString(context: Context, key: String): String? {
        val p = prefs(context)
        return p.getString("flutter.$key", null) ?: p.getString(key, null)
    }

    private fun getPrefBool(context: Context, key: String, def: Boolean): Boolean {
        val p = prefs(context)
        return if (p.contains("flutter.$key")) p.getBoolean("flutter.$key", def)
        else p.getBoolean(key, def)
    }

    private fun getPrefInt(context: Context, key: String, def: Int): Int {
        val p = prefs(context)
        val raw = if (p.contains("flutter.$key")) p.all["flutter.$key"] else p.all[key]
        return when (raw) {
            is Long -> raw.toInt()
            is Int -> raw
            is Double -> raw.toInt()
            is String -> raw.toIntOrNull() ?: def
            else -> def
        }
    }

    /**
     * ARGB colour pref written by Dart via SharedPreferences.setInt
     * (stored as a Long; toInt() wraps back to the signed ARGB int).
     * Null when absent or unreadable.
     */
    private fun getPrefColorOrNull(context: Context, key: String): Int? {
        val p = prefs(context)
        val raw = if (p.contains("flutter.$key")) p.all["flutter.$key"] else p.all[key]
        return when (raw) {
            is Long -> raw.toInt()
            is Int -> raw
            is Double -> raw.toLong().toInt()
            is String -> raw.toLongOrNull()?.toInt()
            else -> null
        }
    }

    /**
     * Resolves the card palette from the Dart-written theme prefs.
     * Mode "system" is decided HERE, at show time, from the current
     * UI_MODE_NIGHT — the system brightness can flip while the app is
     * closed, so Dart cannot bake the answer in. Any missing colour
     * (first run, incomplete prefs) → [FALLBACK_PALETTE] whole, never
     * a half-themed card.
     */
    private fun resolvePalette(context: Context): OverlayPalette {
        return try {
            val brightness = when (getPrefString(context, KEY_THEME_MODE)) {
                "light" -> "light"
                "dark" -> "dark"
                "system" -> {
                    val night = context.resources.configuration.uiMode and
                        Configuration.UI_MODE_NIGHT_MASK
                    if (night == Configuration.UI_MODE_NIGHT_YES) "dark" else "light"
                }
                else -> return FALLBACK_PALETTE
            }
            fun color(suffix: String): Int? =
                getPrefColorOrNull(context, "$KEY_THEME_PREFIX${brightness}_$suffix")
            val cardBg = color("card_bg") ?: return FALLBACK_PALETTE
            val ayahText = color("ayah_text") ?: return FALLBACK_PALETTE
            val mutedText = color("muted_text") ?: return FALLBACK_PALETTE
            val accent = color("accent") ?: return FALLBACK_PALETTE
            val reference = color("reference") ?: return FALLBACK_PALETTE
            val playBg = color("play_bg") ?: return FALLBACK_PALETTE
            val onPlay = color("on_play") ?: return FALLBACK_PALETTE
            val divider = color("divider") ?: return FALLBACK_PALETTE
            val scrim = color("scrim") ?: return FALLBACK_PALETTE
            OverlayPalette(
                label = brightness,
                cardBg = cardBg,
                ayahText = ayahText,
                mutedText = mutedText,
                accent = accent,
                reference = reference,
                playBg = playBg,
                onPlay = onPlay,
                divider = divider,
                scrim = scrim,
            )
        } catch (_: Exception) {
            FALLBACK_PALETTE
        }
    }

    /** Writes a String pref under BOTH keys (flutter.-prefixed + plain), like PrayerFocusOverlay does for its logs. */
    private fun putPrefString(context: Context, key: String, value: String) {
        prefs(context).edit()
            .putString("flutter.$key", value)
            .putString(key, value)
            .apply()
    }

    private fun removePrefString(context: Context, key: String) {
        prefs(context).edit()
            .remove("flutter.$key")
            .remove(key)
            .apply()
    }

    private fun parsePosition(raw: String?): AyahRef? {
        if (raw.isNullOrBlank()) return null
        val parts = raw.trim().split("_")
        if (parts.size != 2) return null
        val surah = parts[0].toIntOrNull() ?: return null
        val ayah = parts[1].toIntOrNull() ?: return null
        if (surah !in 1..114) return null
        if (ayah < 1 || ayah > SURAH_AYAH_COUNTS[surah - 1]) return null
        return AyahRef(surah, ayah)
    }

    /** Next ayah in mushaf order; wraps 114:6 → 1:1 (khatma completed, start over — Yousef's decision). */
    private fun nextAyah(ref: AyahRef): AyahRef {
        return if (ref.ayah < SURAH_AYAH_COUNTS[ref.surah - 1]) {
            AyahRef(ref.surah, ref.ayah + 1)
        } else if (ref.surah < 114) {
            AyahRef(ref.surah + 1, 1)
        } else {
            AyahRef(1, 1)
        }
    }

    /** Previous ayah in mushaf order; stays at 1:1 (no ayah before the first). */
    private fun prevAyah(ref: AyahRef): AyahRef {
        return if (ref.ayah > 1) {
            AyahRef(ref.surah, ref.ayah - 1)
        } else if (ref.surah > 1) {
            AyahRef(ref.surah - 1, SURAH_AYAH_COUNTS[ref.surah - 2])
        } else {
            ref
        }
    }

    private fun surahName(surah: Int): String =
        if (surah in 1..114) SURAH_NAMES[surah - 1] else "سورة $surah"

    private fun isScreenInteractive(context: Context): Boolean {
        return try {
            val pm = context.getSystemService(Context.POWER_SERVICE) as? android.os.PowerManager
            pm?.isInteractive ?: true
        } catch (_: Exception) { true }
    }

    fun isShowing(): Boolean = controlsView?.isAttachedToWindow == true

    // ─── Time window ─────────────────────────────────────────────────────────
    /**
     * True when a fresh show is allowed by the user's time window.
     * Window disabled = always allowed. start < end = same-day window
     * [start, end); start > end = overnight window (e.g. 22:00 → 06:00);
     * start == end = always allowed (degenerate, treated as no window).
     */
    private fun isWithinTimeWindow(context: Context): Boolean {
        if (!getPrefBool(context, KEY_WINDOW_ENABLED, false)) return true
        val start = getPrefInt(context, KEY_WINDOW_START_MIN, 7 * 60).coerceIn(0, 1439)
        val end = getPrefInt(context, KEY_WINDOW_END_MIN, 23 * 60).coerceIn(0, 1439)
        if (start == end) return true
        val cal = Calendar.getInstance()
        val nowMin = cal.get(Calendar.HOUR_OF_DAY) * 60 + cal.get(Calendar.MINUTE)
        return if (start < end) nowMin in start until end
        else nowMin >= start || nowMin < end
    }

    // ─── Pending overlay (screen-off arming) ──────────────────────────────────
    // Mirrors PrayerFocusOverlay: the record lives until the ayah is
    // resolved (✓ commit / لاحقًا) or expires (60 min), and is NEVER
    // cleared just because the window was added — an OEM-dropped window
    // is re-shown from this record by the watchdog / screen-on check.
    private fun armPendingOverlay(context: Context, armedMs: Long = System.currentTimeMillis()): Long {
        if (isScreenInteractive(context)) return 0L
        prefs(context).edit()
            .putBoolean(PENDING_OVERLAY_KEY, true)
            .putLong(PENDING_OVERLAY_ARMED_MS_KEY, armedMs)
            .apply()
        NativeLogger.log(context, "$TAG: overlay armed while screen off — will show when the user turns the screen on")
        return armedMs
    }

    private fun clearPendingOverlay(context: Context) {
        prefs(context).edit()
            .remove(PENDING_OVERLAY_KEY)
            .remove(PENDING_OVERLAY_ARMED_MS_KEY)
            .apply()
    }

    private fun peekPendingOverlay(context: Context): Long? {
        val p = prefs(context)
        if (!p.getBoolean(PENDING_OVERLAY_KEY, false)) return null
        val armedMs = p.getLong(PENDING_OVERLAY_ARMED_MS_KEY, 0L)
        val ageMs = System.currentTimeMillis() - armedMs
        if (armedMs == 0L || ageMs > PENDING_OVERLAY_MAX_AGE_MS) {
            clearPendingOverlay(context)
            NativeLogger.log(context, "$TAG: pending overlay expired (age=${ageMs}ms) — dropping")
            return null
        }
        return armedMs
    }

    // ─── Watchdog ────────────────────────────────────────────────────────────
    private fun scheduleWatchdog(context: Context) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val now = System.currentTimeMillis()
        val attempts = listOf(1 to 2 * 60 * 1000L, 2 to 10 * 60 * 1000L)
        val requestCodes = mapOf(1 to WATCHDOG_ALARM_ID_FIRST, 2 to WATCHDOG_ALARM_ID_SECOND)
        for ((attempt, delayMs) in attempts) {
            val requestCode = requestCodes[attempt] ?: WATCHDOG_ALARM_ID_FIRST
            val triggerAtMillis = now + delayMs
            val intent = Intent(context, AlarmReceiver::class.java).apply {
                putExtra("payload", WATCHDOG_PAYLOAD)
                putExtra("watchdog_attempt", attempt)
                putExtra("alarm_id", requestCode)
            }
            val pendingIntent = PendingIntent.getBroadcast(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                    alarmManager.setAlarmClock(AlarmManager.AlarmClockInfo(triggerAtMillis, null), pendingIntent)
                } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    alarmManager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMillis, pendingIntent)
                } else {
                    alarmManager.setExact(AlarmManager.RTC_WAKEUP, triggerAtMillis, pendingIntent)
                }
                NativeLogger.log(context, "$TAG: watchdog scheduled (attempt=$attempt at=$triggerAtMillis)")
            } catch (e: SecurityException) {
                NativeLogger.log(context, "$TAG: watchdog setAlarmClock denied (attempt=$attempt SecurityException: ${e.message})")
            } catch (e: Exception) {
                NativeLogger.log(context, "$TAG: failed to schedule watchdog (attempt=$attempt): ${e.message}")
            }
        }
    }

    /**
     * Watchdog: verifies a pending overlay's window is actually alive and
     * re-shows it when it is not. Runs from the watchdog alarms (+2 / +10
     * min after arming, attempt 1/2) and from ScreenUnlockReceiver on
     * screen-on (attempt 0). Never wakes the screen. The time window
     * does NOT gate this: the ayah was already armed inside the window.
     */
    fun watchdogCheck(context: Context, attempt: Int = 0) {
        val armedMs = peekPendingOverlay(context)
        if (armedMs == null) {
            if (attempt > 0) {
                NativeLogger.log(context, "$TAG event=watchdog_checked attempt=$attempt outcome=no_pending_overlay")
            }
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
            !android.provider.Settings.canDrawOverlays(context)) {
            NativeLogger.log(context, "$TAG event=watchdog_checked attempt=$attempt outcome=overlay_permission_missing")
            return
        }
        if (isShowing()) {
            NativeLogger.log(context, "$TAG event=watchdog_checked attempt=$attempt outcome=alive")
            return
        }
        NativeLogger.log(context, "$TAG event=watchdog_reshow attempt=$attempt reason=window_not_attached")
        try {
            show(context, bypassDebounce = true, preserveArmedMs = armedMs, scheduleWatchdogAlarms = false)
        } catch (e: Exception) {
            NativeLogger.log(context, "$TAG Watchdog reshow ERROR: ${e.javaClass.simpleName}: ${e.message}")
        }
    }

    /**
     * Screen-on entry point (called from ScreenUnlockReceiver on
     * ACTION_USER_PRESENT, before the salawat logic and not gated by it).
     * If a pending record exists, the watchdog decides (re-show if the
     * window was dropped, no-op if it is alive). Otherwise, show the
     * current ayah fresh — every unlock shows an ayah until it is marked
     * read with ✓ — unless the user's time window excludes now.
     */
    fun showOnUnlock(context: Context) {
        try {
            // One overlay at a time: صلاتي first, ayah queued behind it.
            if (PrayerFocusOverlay.isShowing()) {
                OverlayCoordinator.markAyahPending(context)
                return
            }
            if (peekPendingOverlay(context) != null) {
                watchdogCheck(context, 0)
                return
            }
            if (isShowing()) return
            if (!isWithinTimeWindow(context)) {
                NativeLogger.log(context, "$TAG event=show_skipped reason=outside_time_window")
                return
            }
            show(context)
        } catch (e: Exception) {
            NativeLogger.log(context, "$TAG showOnUnlock ERROR: ${e.javaClass.simpleName}: ${e.message}")
        }
    }

    // ─── Dismiss ──────────────────────────────────────────────────────────────
    fun dismiss(context: Context) {
        if (Looper.myLooper() != Looper.getMainLooper()) {
            mainHandler.post { dismiss(context) }
            return
        }
        cancelPlayTimeout()
        // Closing is final: clear the pending record and cancel the
        // watchdog alarms, otherwise the watchdog re-showed the ayah
        // minutes after the user closed it (2026-12-20).
        clearPendingOverlay(context)
        try {
            val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            for (code in listOf(WATCHDOG_ALARM_ID_FIRST, WATCHDOG_ALARM_ID_SECOND)) {
                val pi = PendingIntent.getBroadcast(
                    context, code,
                    Intent(context, AlarmReceiver::class.java).apply {
                        putExtra("payload", WATCHDOG_PAYLOAD)
                        putExtra("alarm_id", code)
                    },
                    PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
                )
                if (pi != null) { am?.cancel(pi); pi.cancel() }
            }
        } catch (_: Exception) {}
        NativeLogger.log(context, "$TAG event=dismissed pending_cleared=true watchdog_cancelled=true")
        playState = "idle"
        playButtonView = null
        playIconView = null
        playSpinnerView = null
        val wm = context.getSystemService(Context.WINDOW_SERVICE) as? WindowManager ?: return
        visualsView?.let {
            try { wm.removeView(it) } catch (_: Exception) {}
            visualsView = null
        }
        controlsView?.let {
            try { wm.removeView(it) } catch (_: Exception) {}
            controlsView = null
        }
    }

    // ─── Show ────────────────────────────────────────────────────────────────
    fun show(
        context: Context,
        isPreview: Boolean = false,
        bypassDebounce: Boolean = false,
        preserveArmedMs: Long = 0L,
        scheduleWatchdogAlarms: Boolean = true,
    ) {
        appContext = context.applicationContext
        // Opt-in, OFF by default: never show when disabled.
        if (!isPreview && !getPrefBool(context, KEY_ENABLED, false)) {
            NativeLogger.log(context, "$TAG event=show_skipped reason=feature_disabled")
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
            !android.provider.Settings.canDrawOverlays(context)) {
            NativeLogger.log(context, "$TAG event=show_skipped reason=overlay_permission_missing")
            return
        }
        val ref = parsePosition(getPrefString(context, KEY_POSITION))
        val ayahText = getPrefString(context, KEY_AYAH_TEXT)?.trim().orEmpty()
        if (ref == null) {
            NativeLogger.log(context, "$TAG event=show_skipped reason=no_current_position")
            return
        }
        // Never show an empty/broken overlay: without the ayah text there
        // is nothing to display (the text prefs are written by Dart).
        if (ayahText.isEmpty()) {
            NativeLogger.log(context, "$TAG event=show_skipped reason=no_ayah_text position=${ref.position}")
            return
        }
        val surahName = getPrefString(context, KEY_SURAH_NAME)?.trim().orEmpty()
            .ifEmpty { surahName(ref.surah) }
        val ayahNumber = getPrefInt(context, KEY_AYAH_NUMBER, ref.ayah)
        // Tafsir is prepared by Dart but HIDDEN by default (Yousef
        // 2026-12-17): it appears only when the user presses «؟».
        val tafsirText = getPrefString(context, KEY_TAFSIR_TEXT)?.trim().orEmpty()
        val tafsirBook = getPrefString(context, KEY_TAFSIR_BOOK)?.trim().orEmpty()

        val now = System.currentTimeMillis()
        if (!bypassDebounce && !isPreview && ref.position == lastShownPosition && (now - lastShowTimestamp) < 1500L) {
            NativeLogger.log(context, "$TAG duplicate show debounced for ${ref.position}")
            return
        }
        lastShowTimestamp = now
        lastShownPosition = ref.position

        // Arm the pending overlay if the screen is off (never wake it).
        // The record is NOT cleared when the window goes up — it lives
        // until the ayah is resolved, so the watchdog can re-show the
        // window if the OEM drops it. Previews are never armed.
        val armedAt = if (isPreview) 0L else armPendingOverlay(
            context, if (preserveArmedMs > 0L) preserveArmedMs else System.currentTimeMillis(),
        )
        if (!isPreview && armedAt != 0L && scheduleWatchdogAlarms) scheduleWatchdog(context)

        mainHandler.post {
            try {
                dismiss(context)
                val wm = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
                val dm = context.resources.displayMetrics
                // Card colours follow the selected app theme (resolved
                // now, incl. system brightness); fallback = dark gold.
                val palette = resolvePalette(context)
                currentPalette = palette

                // ── 1. Visuals View (full-screen scrim, touch-passthrough) ──
                // Flat light dark scrim (no gradient) + FLAG_NOT_TOUCHABLE:
                // every tap outside the card passes through underneath.
                val visualsLayout = FrameLayout(context).apply {
                    // Dark scrim must actually dim the wallpaper: the
                    // theme scrim alone was so light on device that
                    // the card looked background-less (2026-12-19).
                    setBackgroundColor(
                        if (palette.label == "light") palette.scrim else 0xB3000000.toInt(),
                    )
                }

                // ── 2. Card (Yousef screenshot spec, 2026-12-17) ─────────────
                // Ornate bright-gold frame + lattice band on the top edge,
                // logo inside its circular gold ring on the top edge, inner
                // warm lighting like the app GoldCard. Dark = the
                // screenshot exactly; light = coherent cream variant.
                val darkCard = palette.label != "light"
                val goldBright = if (darkCard) 0xFFE9CE85.toInt() else 0xFFB38728.toInt()
                val ayahColor = if (darkCard) 0xFFF5E7C8.toInt() else 0xFF3A2A10.toInt()
                val cardMargin = dpToPx(dm, 16)
                // The card ITSELF draws the ornate frame in onDraw,
                // sized to the card's final bounds. The previous
                // OrnateFrameView child measured 0x0 (so the card
                // would wrap content), but FrameLayout lays children
                // out at their MEASURED size — it never stretched
                // the MATCH_PARENT frame child, so on device the
                // frame/background/medallion ring never drew at all
                // and the ayah floated on the wallpaper (2026-12-19).
                val card = OrnateCardLayout(context, darkCard).apply {
                    layoutDirection = View.LAYOUT_DIRECTION_LTR
                }
                val mainContent = LinearLayout(context).apply {
                    orientation = LinearLayout.VERTICAL
                    gravity = Gravity.CENTER_HORIZONTAL
                    layoutDirection = View.LAYOUT_DIRECTION_LTR
                    setPadding(dpToPx(dm, 14), dpToPx(dm, 27), dpToPx(dm, 14), dpToPx(dm, 4))
                }
                readCommitStarted = false

                // Top icon row (physical positions, screenshot): green ✓
                // far left, clock next; «؟» and play on the right. Plain
                // gold glyphs, 48dp targets, no circles.
                val buttonsRow = FrameLayout(context).apply {
                    layoutDirection = View.LAYOUT_DIRECTION_LTR
                }
                val readBtn = buildGlyphButton(
                    context, R.drawable.ic_nekhtem_check, "قرأت الآية", 0xFF2ECC40.toInt(), 30,
                )
                val laterBtn = buildGlyphButton(
                    context, R.drawable.ic_nekhtem_clock, "لاحقًا", goldBright, 27,
                )
                val helpBtn = buildGlyphButton(
                    context, R.drawable.ic_nekhtem_help, "إظهار التفسير", goldBright, 28,
                )
                val playBtn = buildGlyphButton(
                    context, R.drawable.ic_nekhtem_play, "تشغيل الآية", goldBright, 28,
                )
                playButtonView = playBtn
                playIconView = playBtn.getChildAt(0) as? ImageView
                playSpinnerView = playBtn.getChildAt(1) as? ProgressBar
                playState = "idle"
                buttonsRow.addView(readBtn, FrameLayout.LayoutParams(dpToPx(dm, 48), dpToPx(dm, 48), Gravity.LEFT or Gravity.CENTER_VERTICAL))
                buttonsRow.addView(laterBtn, FrameLayout.LayoutParams(dpToPx(dm, 48), dpToPx(dm, 48), Gravity.LEFT or Gravity.CENTER_VERTICAL).apply { leftMargin = dpToPx(dm, 52) })
                buttonsRow.addView(helpBtn, FrameLayout.LayoutParams(dpToPx(dm, 48), dpToPx(dm, 48), Gravity.RIGHT or Gravity.CENTER_VERTICAL).apply { rightMargin = dpToPx(dm, 52) })
                buttonsRow.addView(playBtn, FrameLayout.LayoutParams(dpToPx(dm, 48), dpToPx(dm, 48), Gravity.RIGHT or Gravity.CENTER_VERTICAL))
                mainContent.addView(
                    buttonsRow,
                    LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT,
                        dpToPx(dm, 48),
                    ),
                )

                // Ayah large cream/gold centred; tafsir below it in the
                // same scroll area but HIDDEN until «؟» is pressed.
                // AmiriQuran glyphs sit smaller than the system font at
                // the same sp, hence the slightly larger sizes.
                val ayahFont = ayahTypeface(context)
                val contentWidthPx = dm.widthPixels - 2 * cardMargin - 2 * dpToPx(dm, 14)
                // Sane base size, then auto-fit: shrink until the
                // ayah fits its share of the screen (floor 18sp) so
                // long ayahs never blow up the card. 32sp on device
                // read as huge/full-width (2026-12-19).
                var ayahTextSizeSp = when {
                    ayahText.length <= 90 -> 27f
                    ayahText.length <= 180 -> 24f
                    ayahText.length <= 320 -> 21f
                    else -> 19f
                }
                while (ayahTextSizeSp > 18f &&
                    measureTextHeightPx(ayahText, ayahTextSizeSp, 1.2f, contentWidthPx, dm, ayahFont) >
                    dm.heightPixels * 0.34f
                ) {
                    ayahTextSizeSp -= 1f
                }
                val scrollContent = LinearLayout(context).apply {
                    orientation = LinearLayout.VERTICAL
                    gravity = Gravity.CENTER_HORIZONTAL
                }
                val ayahView = TextView(context).apply {
                    text = ayahText
                    textSize = ayahTextSizeSp
                    gravity = Gravity.CENTER
                    setTextColor(ayahColor)
                    // Bundled Quran font: the system default font left
                    // the Uthmani tashkeel detached/floating above the
                    // letters on device. AmiriQuran shapes the marks
                    // onto their letters; 1.2 spacing + font padding
                    // keeps tall marks clear of the line above. The
                    // height measurement below uses the SAME 1.2 —
                    // measuring at 1.45 left a band of empty space
                    // under the ayah (Yousef 2026-12-21).
                    typeface = ayahFont
                    includeFontPadding = true
                    setLineSpacing(0f, 1.2f)
                    setPadding(0, 0, 0, 0)
                }
                scrollContent.addView(ayahView)

                // Tafsir section: ornamental divider, book heading, text.
                // Its panel is GONE by default — «؟» toggles it.
                val tafsirSection = LinearLayout(context).apply {
                    orientation = LinearLayout.VERTICAL
                    gravity = Gravity.CENTER_HORIZONTAL
                }
                tafsirSection.addView(
                    OrnamentDividerView(context, darkCard),
                    LinearLayout.LayoutParams(dpToPx(dm, 220), dpToPx(dm, 18)).apply {
                        topMargin = dpToPx(dm, 6)
                        bottomMargin = dpToPx(dm, 4)
                    },
                )
                tafsirSection.addView(TextView(context).apply {
                    text = tafsirBook.ifEmpty { "التفسير" }
                    textSize = 16f
                    gravity = Gravity.CENTER
                    setTextColor(goldBright)
                    typeface = Typeface.DEFAULT_BOLD
                })
                tafsirSection.addView(TextView(context).apply {
                    text = tafsirText
                    textSize = 15f
                    gravity = Gravity.CENTER
                    setTextColor(ayahColor)
                    setLineSpacing(0f, 1.4f)
                    setPadding(0, dpToPx(dm, 4), 0, 0)
                })
                // Tafsir lives in its OWN panel added between the
                // ayah scroll and the bottom buttons row, so it
                // always opens ABOVE those buttons (2026-12-19:
                // inside the ayah scroll it read as below them).
                val tafsirScroll = ScrollView(context).apply {
                    isVerticalScrollBarEnabled = false
                    visibility = View.GONE
                    addView(
                        tafsirSection,
                        FrameLayout.LayoutParams(
                            FrameLayout.LayoutParams.MATCH_PARENT,
                            FrameLayout.LayoutParams.WRAP_CONTENT,
                        ),
                    )
                }

                val scrollView = ScrollView(context).apply {
                    isVerticalScrollBarEnabled = false
                    addView(
                        scrollContent,
                        FrameLayout.LayoutParams(
                            FrameLayout.LayoutParams.MATCH_PARENT,
                            FrameLayout.LayoutParams.WRAP_CONTENT,
                        ),
                    )
                }
                val ayahHeightPx = measureTextHeightPx(
                    ayahText, ayahTextSizeSp, 1.2f, contentWidthPx, dm, ayahFont,
                )
                val tafsirHeightPx = if (tafsirText.isNotEmpty()) {
                    dpToPx(dm, 54) + measureTextHeightPx(
                        tafsirText, 15f, 1.4f, contentWidthPx, dm,
                    )
                } else 0
                fun applyScrollHeight(tafsirVisible: Boolean) {
                    scrollView.layoutParams = LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT,
                        minOf(ayahHeightPx, (dm.heightPixels * 0.40f).toInt()),
                    )
                    tafsirScroll.layoutParams = LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT,
                        minOf(tafsirHeightPx, (dm.heightPixels * 0.30f).toInt()),
                    )
                }
                applyScrollHeight(false)
                mainContent.addView(scrollView)
                // Tafsir panel sits above the bottom buttons row.
                mainContent.addView(tafsirScroll)

                // Bottom row (physical, screenshot): LEFT = next ayah,
                // centre = share beside the reference label, RIGHT =
                // previous ayah. Yousef: «الأسهم اظبطها يمين يرجع
                // شمالي الآية اللي بعدها مش العكس». A horizontal
                // LinearLayout (not fixed FrameLayout offsets) so the
                // share icon can never overlap the label, however wide
                // the surah name is.
                val bottomRow = LinearLayout(context).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    layoutDirection = View.LAYOUT_DIRECTION_LTR
                }
                val nextBtn = buildGlyphButton(
                    context, R.drawable.ic_nekhtem_next, "الآية التالية", goldBright, 26,
                )
                val shareBtn = buildGlyphButton(
                    context, R.drawable.ic_nekhtem_share, "مشاركة الآية", goldBright, 24,
                )
                val prevBtn = buildGlyphButton(
                    context, R.drawable.ic_nekhtem_prev, "الآية السابقة", goldBright, 26,
                )
                val referenceView = TextView(context).apply {
                    // RLI…PDI isolates keep each part's internal RTL
                    // order, and the RTL paragraph direction keeps the
                    // parts in Arabic reading order — «(سورة X - آية N)»
                    // first (right), then «جـ J» — instead of bidi
                    // reversing them inside the LTR row.
                    text = "\u2067(سورة $surahName - آية $ayahNumber)\u2069 " +
                        "\u2067جـ ${juzOf(ref)}\u2069"
                    textSize = 15f
                    maxLines = 1
                    gravity = Gravity.CENTER
                    textDirection = View.TEXT_DIRECTION_RTL
                    setTextColor(goldBright)
                }
                val centreGroup = LinearLayout(context).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER
                    layoutDirection = View.LAYOUT_DIRECTION_LTR
                    addView(shareBtn, LinearLayout.LayoutParams(dpToPx(dm, 40), dpToPx(dm, 48)))
                    addView(
                        referenceView,
                        LinearLayout.LayoutParams(
                            LinearLayout.LayoutParams.WRAP_CONTENT,
                            LinearLayout.LayoutParams.WRAP_CONTENT,
                        ),
                    )
                }
                bottomRow.addView(nextBtn, LinearLayout.LayoutParams(dpToPx(dm, 48), dpToPx(dm, 48)))
                bottomRow.addView(
                    centreGroup,
                    LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f),
                )
                bottomRow.addView(prevBtn, LinearLayout.LayoutParams(dpToPx(dm, 48), dpToPx(dm, 48)))
                mainContent.addView(
                    bottomRow,
                    LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT,
                        dpToPx(dm, 48),
                    ),
                )
                card.addView(
                    mainContent,
                    FrameLayout.LayoutParams(
                        FrameLayout.LayoutParams.MATCH_PARENT,
                        FrameLayout.LayoutParams.WRAP_CONTENT,
                    ),
                )

                // Logo centred inside the circular gold frame ring
                // drawn around the logo itself (OrnateCardLayout),
                // the ring tangent to the frame's semicircular
                // notch curving under it, empty behind it — NO
                // other circles, flourishes, pendant or flying
                // shapes (Yousef 2026-12-20/21). The artwork is the
                // calligraphy ONLY (logo_calligraphy, cropped tight
                // from the hollow logo, transparent — no black
                // fill): the full logo drawable carries its own
                // ring, which would double the drawn ring.
                // Compact reference geometry (2026-12-21 redo):
                // ring radius 34dp, centre 34dp from the view top
                // (frameTop 24dp + notchR 44dp - ringR 34dp), so
                // its bottom point touches the notch arc. Logo
                // 60x25dp centred on the ring centre: topMargin
                // 22dp (34-12), corners inside the ring
                // (sqrt(30^2+12.5^2)=32.5dp < 34dp).
                val logoView = ImageView(context).apply {
                    setImageResource(R.drawable.logo_calligraphy)
                    scaleType = ImageView.ScaleType.FIT_CENTER
                    contentDescription = "عباد الرحمن"
                }
                card.addView(
                    logoView,
                    FrameLayout.LayoutParams(dpToPx(dm, 60), dpToPx(dm, 25), Gravity.TOP or Gravity.CENTER_HORIZONTAL).apply {
                        topMargin = dpToPx(dm, 22)
                    },
                )

                playBtn.setOnClickListener { onPlayPressed(context, ref) }
                readBtn.setOnClickListener { onReadPressed(context, ref) }
                laterBtn.setOnClickListener {
                    // Snooze: dismiss WITHOUT recording or advancing — the
                    // same ayah shows again next unlock.
                    clearPendingOverlay(context)
                    dismiss(context)
                    NativeLogger.log(context, "$TAG: ${ref.position} snoozed (لاحقًا) — same ayah next unlock")
                }
                // RIGHT arrow = previous ayah, LEFT arrow = next ayah.
                prevBtn.setOnClickListener { navigate(context, ref, -1) }
                nextBtn.setOnClickListener { navigate(context, ref, +1) }
                helpBtn.setOnClickListener {
                    if (tafsirText.isEmpty()) {
                        Toast.makeText(context, "التفسير غير متاح لهذه الآية", Toast.LENGTH_SHORT).show()
                    } else {
                        val show = tafsirScroll.visibility != View.VISIBLE
                        tafsirScroll.visibility = if (show) View.VISIBLE else View.GONE
                        helpBtn.contentDescription = if (show) "إخفاء التفسير" else "إظهار التفسير"
                        applyScrollHeight(show)
                    }
                }
                shareBtn.setOnClickListener {
                    try {
                        val shareText = ayahText + "\n(سورة " + surahName +
                            " - آية " + ayahNumber + ") جـ " + juzOf(ref)
                        val send = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, shareText)
                        }
                        val chooser = Intent.createChooser(send, "مشاركة الآية").apply {
                            flags = Intent.FLAG_ACTIVITY_NEW_TASK
                        }
                        context.startActivity(chooser)
                    } catch (e: Exception) {
                        NativeLogger.log(context, "$TAG share ERROR: ${e.javaClass.simpleName}: ${e.message}")
                    }
                }

                val lType = overlayLayerType()

                // NO screen wake: the overlay must never turn the screen on
                // (the phone may be in a pocket). With FLAG_SHOW_WHEN_LOCKED
                // the window is added while the screen is off and waits until
                // the user turns the screen on himself.
                val visFlags = WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                    WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE

                val visParams = WindowManager.LayoutParams(
                    WindowManager.LayoutParams.MATCH_PARENT,
                    WindowManager.LayoutParams.MATCH_PARENT,
                    lType, visFlags, PixelFormat.TRANSLUCENT,
                ).apply { gravity = Gravity.FILL }

                wm.addView(visualsLayout, visParams)
                visualsView = visualsLayout

                // NOT_TOUCH_MODAL: touches outside the card fall through to
                // the app underneath; only the card itself takes touches.
                val ctrlFlags = WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                    WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE

                val ctrlParams = WindowManager.LayoutParams(
                    WindowManager.LayoutParams.MATCH_PARENT,
                    WindowManager.LayoutParams.WRAP_CONTENT,
                    lType, ctrlFlags, PixelFormat.TRANSLUCENT,
                ).apply {
                    gravity = Gravity.CENTER
                    x = 0
                    y = 0
                }
                // Wrap the card in a padded container: the window itself is
                // full-width so outside taps still pass through, the card
                // sits centred with margins via the container padding.
                val controlsRoot = FrameLayout(context).apply {
                    setBackgroundColor(Color.TRANSPARENT)
                    setPadding(cardMargin, 0, cardMargin, 0)
                }
                controlsRoot.addView(
                    card,
                    FrameLayout.LayoutParams(
                        FrameLayout.LayoutParams.MATCH_PARENT,
                        FrameLayout.LayoutParams.WRAP_CONTENT,
                    ).apply { gravity = Gravity.CENTER },
                )

                wm.addView(controlsRoot, ctrlParams)
                controlsView = controlsRoot

                // The window is up, but the record STAYS: it lives until the
                // ayah is resolved, so the watchdog can re-show the window
                // if the OEM drops it (same lesson as صلاتي 2026-12-05).
                val powerManager = context.getSystemService(Context.POWER_SERVICE) as? android.os.PowerManager
                val keyguardManager = context.getSystemService(Context.KEYGUARD_SERVICE) as? android.app.KeyguardManager
                NativeLogger.log(
                    context,
                    "$TAG event=shown position=${ref.position} isPreview=$isPreview " +
                        "themePalette=${palette.label} " +
                        "screenInteractive=${powerManager?.isInteractive ?: false} " +
                        "keyguardLocked=${keyguardManager?.isKeyguardLocked ?: false}",
                )
            } catch (e: Exception) {
                e.printStackTrace()
                NativeLogger.log(context, "$TAG ERROR: ${e.javaClass.simpleName}: ${e.message}")
                dismiss(context)
                // The window never appeared: keep the safety net armed (with
                // the original timestamp, so the 60-minute expiry still
                // applies) if the screen is still off.
                if (armedAt != 0L && !isScreenInteractive(context)) {
                    armPendingOverlay(context, armedAt)
                }
            }
        }
    }

    // ─── ✓ قرأت (immediate commit) ───────────────────────────────────
    /**
     * ✓ pressed: record and advance IMMEDIATELY (Yousef, 2026-12-16 —
     * no confirm state and no delay). [readCommitStarted] is set
     * synchronously before any work, so a queued double tap on the
     * detached button cannot queue or advance a second time. It is
     * reset only when the next card is built in [show].
     */
    private fun onReadPressed(context: Context, ref: AyahRef) {
        if (readCommitStarted) return
        readCommitStarted = true
        onReadCommit(context, ref)
    }

    /** The ✓ commit: record the read once, advance once, dismiss. */
    private fun onReadCommit(context: Context, ref: AyahRef) {
        // Resolution: the ayah is read — the pending-overlay record (and
        // the watchdog with it) is done.
        clearPendingOverlay(context)
        appendToReadQueue(context, ref.position)
        // Advance to the next ayah (wraps 114:6 → 1:1). The Unicode text
        // / surah name / ayah number / tafsir for it are derived by Dart
        // (native code has no Quran text source): clear the OLD ayah's
        // text fields so the overlay can never show them under the new
        // position, and ask Dart to write the new ones
        // (nekhtem_overlay_advanced).
        val next = nextAyah(ref)
        putPrefString(context, KEY_POSITION, next.position)
        removePrefString(context, KEY_AYAH_TEXT)
        removePrefString(context, KEY_SURAH_NAME)
        removePrefString(context, KEY_AYAH_NUMBER)
        removePrefString(context, KEY_TAFSIR_TEXT)
        removePrefString(context, KEY_TAFSIR_BOOK)
        if (next == AyahRef(1, 1) && ref != AyahRef(1, 1)) {
            NativeLogger.log(context, "$TAG: ${ref.position} read — khatma complete, wrapping to 1:1")
        }
        notifyDart(context, "nekhtem_overlay_advanced", ref, next)
        dismiss(context)
        NativeLogger.log(context, "$TAG: ${ref.position} read ✓ — queued + advanced to ${next.position}")
    }

    /** Appends "surah_ayah" to nekhtem_overlay_read_queue (JSON array). A double-tap guard skips a duplicate trailing entry. */
    private fun appendToReadQueue(context: Context, position: String) {
        try {
            val raw = getPrefString(context, KEY_READ_QUEUE)
            val arr = try {
                if (raw.isNullOrBlank()) JSONArray() else JSONArray(raw)
            } catch (_: Exception) { JSONArray() }
            if (arr.length() == 0 || arr.optString(arr.length() - 1) != position) {
                arr.put(position)
            }
            putPrefString(context, KEY_READ_QUEUE, arr.toString())
        } catch (e: Exception) {
            NativeLogger.log(context, "$TAG read-queue append ERROR: ${e.javaClass.simpleName}: ${e.message}")
        }
    }

    // ─── ‹ / › browse (no read recorded) ──────────────────────────────────────
    private fun navigate(context: Context, current: AyahRef, direction: Int) {
        val target = if (direction < 0) prevAyah(current) else nextAyah(current)
        if (target == current) {
            NativeLogger.log(context, "$TAG: already at first ayah 1:1 — cannot go back")
            return
        }
        putPrefString(context, KEY_POSITION, target.position)
        // Clear the stale text fields so the overlay can never show the
        // PREVIOUS ayah's text under the new position; Dart rewrites them
        // (see notifyDart). If Dart is not alive, show() skips the overlay
        // instead of showing a wrong ayah.
        removePrefString(context, KEY_AYAH_TEXT)
        removePrefString(context, KEY_SURAH_NAME)
        removePrefString(context, KEY_AYAH_NUMBER)
        removePrefString(context, KEY_TAFSIR_TEXT)
        removePrefString(context, KEY_TAFSIR_BOOK)
        NativeLogger.log(context, "$TAG: navigated ${current.position} → ${target.position} (no read recorded)")
        val channelAlive = BackgroundMethodChannelPlugin.currentChannel != null
        if (channelAlive) {
            notifyDart(context, "nekhtem_overlay_navigate", current, target)
            // Give Dart ~800ms to write the new ayah text prefs, then
            // re-show with the new ayah. show() skips (and logs) if the
            // text still has not arrived.
            mainHandler.postDelayed({
                try { show(context, bypassDebounce = true) } catch (_: Exception) {}
            }, 800L)
        } else {
            // Flutter engine is not alive: queue the navigation so the
            // position/text prefs refresh next time the app opens.
            try {
                MainActivity.deliverPayloadToFlutter(context, "nekhtem:${target.position}")
            } catch (_: Exception) {}
            dismiss(context)
            NativeLogger.log(context, "$TAG: engine not alive — navigation queued as payload nekhtem:${target.position}")
        }
    }

    // ─── ▶ play + visual states ──────────────────────────────────────────────
    private fun onPlayPressed(context: Context, ref: AyahRef) {
        when (playState) {
            "loading" -> {
                // Already loading; a second tap must not queue a second play.
                NativeLogger.log(context, "$TAG: play tap ignored while loading (${ref.position})")
            }
            "playing" -> {
                // Tap while playing stops playback (play once and stop).
                try {
                    BackgroundMethodChannelPlugin.currentChannel?.invokeMethod(
                        "nekhtem_overlay_stop",
                        mapOf("surah" to ref.surah, "ayah" to ref.ayah, "position" to ref.position),
                    )
                } catch (e: Exception) {
                    NativeLogger.log(context, "$TAG stop channel ERROR: ${e.javaClass.simpleName}: ${e.message}")
                }
                setPlayState(context, "idle")
                NativeLogger.log(context, "$TAG: stop requested for ${ref.position}")
            }
            else -> playCurrentAyah(context, ref)
        }
    }

    private fun playCurrentAyah(context: Context, ref: AyahRef) {
        val channel = BackgroundMethodChannelPlugin.currentChannel
        if (channel != null) {
            // Primary path: method-channel call into Dart's existing verse
            // player (VersePlayerCubit.setVerse + initVerse, selected
            // reciter). The overlay stays up and shows the loading state;
            // Dart forwards loading/playing/error back via
            // nekhtemOverlayPlayState. Play once and stop — repeat only
            // if the user explicitly enabled it in Settings.
            setPlayState(context, "loading")
            armPlayTimeout(context, ref)
            try {
                channel.invokeMethod(
                    "nekhtem_overlay_play",
                    mapOf("surah" to ref.surah, "ayah" to ref.ayah, "position" to ref.position),
                )
                NativeLogger.log(context, "$TAG: play requested via method channel for ${ref.position}")
            } catch (e: Exception) {
                NativeLogger.log(context, "$TAG play channel ERROR: ${e.javaClass.simpleName}: ${e.message}")
                setPlayState(context, "error")
            }
            return
        }
        // Fallback: the engine is not alive — open the app HOME and play
        // the ayah there (payload nekhtem_play:<pos>; Dart plays without
        // navigating — the old «الحفظ والتسميع» screen is deleted).
        // Never silent: a Toast says what is happening.
        try {
            Toast.makeText(context, "جارٍ فتح التطبيق لتشغيل الآية", Toast.LENGTH_SHORT).show()
            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                putExtra("from_notification", true)
                putExtra("target_page", "nekhtem_play:${ref.position}")
            }
            context.startActivity(intent)
            dismiss(context)
            NativeLogger.log(context, "$TAG: engine not alive — opening app home to play ${ref.position}")
        } catch (e: Exception) {
            NativeLogger.log(context, "$TAG play open-app ERROR: ${e.javaClass.simpleName}: ${e.message}")
            setPlayState(context, "error")
        }
    }

    /**
     * Dart → native play-state forwarding (`nekhtemOverlayPlayState`).
     * States: "loading" / "playing" / "idle" / "error". Called from
     * BackgroundMethodChannelPlugin on the platform thread.
     */
    fun onPlayState(state: String) {
        mainHandler.post {
            val context = appContext ?: return@post
            if (controlsView == null) return@post
            setPlayState(context, state)
            NativeLogger.log(context, "$TAG: play state → $state")
        }
    }

    private fun setPlayState(context: Context, state: String) {
        playState = state
        val icon = playIconView
        val spinner = playSpinnerView
        val button = playButtonView
        when (state) {
            "loading" -> {
                icon?.visibility = View.INVISIBLE
                spinner?.visibility = View.VISIBLE
                button?.contentDescription = "جارٍ تحميل الصوت"
                setPlayButtonRing(context, null)
            }
            "playing" -> {
                cancelPlayTimeout()
                icon?.setImageResource(R.drawable.ic_nekhtem_pause)
                icon?.visibility = View.VISIBLE
                spinner?.visibility = View.GONE
                button?.contentDescription = "إيقاف التشغيل"
                setPlayButtonRing(context, null)
            }
            "error" -> {
                cancelPlayTimeout()
                icon?.setImageResource(R.drawable.ic_nekhtem_play)
                icon?.visibility = View.VISIBLE
                spinner?.visibility = View.GONE
                button?.contentDescription = "تعذّر تشغيل الصوت — اضغط للمحاولة مرة أخرى"
                setPlayButtonRing(context, 0xFFC62828.toInt())
                // Silence is forbidden (live silent failure 2026-12-10).
                Toast.makeText(context, "تعذّر تشغيل الصوت", Toast.LENGTH_SHORT).show()
            }
            else -> { // idle
                cancelPlayTimeout()
                icon?.setImageResource(R.drawable.ic_nekhtem_play)
                icon?.visibility = View.VISIBLE
                spinner?.visibility = View.GONE
                button?.contentDescription = "تشغيل الآية"
                setPlayButtonRing(context, null)
            }
        }
    }

    private fun setPlayButtonRing(context: Context, ringColor: Int?) {
        val button = playButtonView ?: return
        val dm = context.resources.displayMetrics
        button.background = if (ringColor == null) null else GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(Color.TRANSPARENT)
            setStroke((2 * dm.density).toInt(), ringColor)
        }
    }

    private fun armPlayTimeout(context: Context, ref: AyahRef) {
        cancelPlayTimeout()
        val timeout = Runnable {
            playTimeout = null
            if (playState == "loading") {
                NativeLogger.log(context, "$TAG: play loading timeout for ${ref.position} — forcing error state")
                setPlayState(context, "error")
            }
        }
        playTimeout = timeout
        mainHandler.postDelayed(timeout, PLAY_LOADING_TIMEOUT_MS)
    }

    private fun cancelPlayTimeout() {
        playTimeout?.let { mainHandler.removeCallbacks(it) }
        playTimeout = null
    }

    /** Fire-and-forget native → Dart call (no result expected). No-op when the engine is not alive. */
    private fun notifyDart(context: Context, method: String, from: AyahRef, to: AyahRef) {
        try {
            BackgroundMethodChannelPlugin.currentChannel?.invokeMethod(
                method,
                mapOf(
                    "from" to from.position,
                    "surah" to to.surah,
                    "ayah" to to.ayah,
                    "position" to to.position,
                ),
            )
        } catch (e: Exception) {
            NativeLogger.log(context, "$TAG notifyDart($method) ERROR: ${e.javaClass.simpleName}: ${e.message}")
        }
    }

    // ─── View helpers ─────────────────────────────────────────────────────────
    private fun overlayLayerType(): Int {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        else
            @Suppress("DEPRECATION") WindowManager.LayoutParams.TYPE_PHONE
    }

    private fun dpToPx(dm: android.util.DisplayMetrics, dp: Int): Int {
        return (dp * dm.density).toInt()
    }

    /** Juz (1..30) containing [ref], from the standard juz start table. */
    private fun juzOf(ref: AyahRef): Int {
        var juz = 1
        for (i in JUZ_STARTS.indices) {
            val (s, a) = JUZ_STARTS[i]
            if (ref.surah > s || (ref.surah == s && ref.ayah >= a)) juz = i + 1
        }
        return juz
    }

    /**
     * Plain gold glyph button (screenshot spec): no circle fill, 48dp
     * touch target, centred icon, hidden spinner child for play loading.
     */
    private fun buildGlyphButton(
        context: Context,
        iconRes: Int,
        description: String,
        iconTint: Int,
        iconDp: Int,
    ): FrameLayout {
        val dm = context.resources.displayMetrics
        val iconPx = dpToPx(dm, iconDp)
        return FrameLayout(context).apply {
            contentDescription = description
            isClickable = true
            isFocusable = true
            addView(
                ImageView(context).apply {
                    setImageResource(iconRes)
                    setColorFilter(iconTint)
                    scaleType = ImageView.ScaleType.FIT_CENTER
                },
                FrameLayout.LayoutParams(iconPx, iconPx, Gravity.CENTER),
            )
            addView(
                ProgressBar(context).apply {
                    isIndeterminate = true
                    indeterminateTintList = ColorStateList.valueOf(iconTint)
                    visibility = View.GONE
                },
                FrameLayout.LayoutParams(iconPx, iconPx, Gravity.CENTER),
            )
        }
    }

    /**
     * Ornate frame background (screenshot spec): bright-gold rounded
     * frame, geometric lattice band along the top edge, warm inner
     * lighting. The top edge curves down in a SEMICIRCLE under the
     * centred logo, and a circular gold frame ring around the logo
     * itself sits inside that semicircle, tangent to it at the
     * bottom point so ring and ornament are connected. The pocket
     * behind the logo stays EMPTY — no lattice, diamonds, other
     * circles, flourishes, pendant or flying shapes (Yousef
     * 2026-12-20/21). Frame rect starts 26dp below the view top.
     * Fill, glow clip and frame stroke all use the SAME notched
     * path, so no straight fill edge crosses behind the logo.
     */
    private class OrnateCardLayout(context: Context, private val dark: Boolean) :
        FrameLayout(context) {
        init {
            setLayerType(LAYER_TYPE_SOFTWARE, null)
            // FrameLayout skips onDraw by default; the frame is the
            // card background, drawn behind the content children.
            setWillNotDraw(false)
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val d = resources.displayMetrics.density
            val w = width.toFloat()
            val h = height.toFloat()
            val frameTop = 24f * d
            val inset = 3f * d
            val radius = 20f * d
            val rect = RectF(inset, frameTop, w - inset, h - inset)
            val goldLight = if (dark) 0xFFF7E2A4.toInt() else 0xFFE2C97E.toInt()
            val gold = if (dark) 0xFFE9CE85.toInt() else 0xFFC9A84C.toInt()
            val goldDeep = if (dark) 0xFFD9B96A.toInt() else 0xFFB38728.toInt()

            // Semicircular notch under the centred logo, radius
            // 44dp (compact, reference-tight), containing the
            // circular logo ring (below).
            val notchR = 44f * d
            // Circular gold frame ring around the logo itself:
            // radius 34dp, centre dropped by (notchR - ringR) below
            // frameTop so the ring is internally tangent to the
            // semicircular notch — ring bottom point =
            // frameTop + notchR, exactly on the notch arc, so the
            // ring is connected to the ornament, not floating.
            // Ring top sits at the view top (24+10-34=0).
            // Logo 60x25dp is centred on the ring centre.
            val logoRingR = 34f * d
            val logoRingCenterY = frameTop + (notchR - logoRingR)
            val cx = w / 2f
            val framePath = Path().apply {
                moveTo(cx + notchR, frameTop)
                lineTo(rect.right - radius, frameTop)
                arcTo(RectF(rect.right - 2 * radius, frameTop, rect.right, frameTop + 2 * radius), -90f, 90f)
                lineTo(rect.right, rect.bottom - radius)
                arcTo(RectF(rect.right - 2 * radius, rect.bottom - 2 * radius, rect.right, rect.bottom), 0f, 90f)
                lineTo(rect.left + radius, rect.bottom)
                arcTo(RectF(rect.left, rect.bottom - 2 * radius, rect.left + 2 * radius, rect.bottom), 90f, 90f)
                lineTo(rect.left, frameTop + radius)
                arcTo(RectF(rect.left, frameTop, rect.left + 2 * radius, frameTop + 2 * radius), 180f, 90f)
                lineTo(cx - notchR, frameTop)
                // Semicircle dipping below frameTop, containing the
                // logo: from (cx-notchR, frameTop) through
                // (cx, frameTop+notchR) back to the start point.
                // Android angles run clockwise (y down), so sweeping
                // 180 -> 90 -> 0 passes through the bottom point.
                arcTo(
                    RectF(cx - notchR, frameTop - notchR, cx + notchR, frameTop + notchR),
                    180f, -180f,
                )
                close()
            }

            // Inner fill: warm gradient (bright inner lighting),
            // following the notch so the pocket behind the logo is
            // empty, not filled with a straight top edge.
            val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(
                    0f, frameTop, 0f, h,
                    if (dark) intArrayOf(0xFF2A1D0B.toInt(), 0xFF171006.toInt(), 0xFF050403.toInt())
                    else intArrayOf(0xFFFFFFFF.toInt(), 0xFFFFF6E3.toInt()),
                    null, Shader.TileMode.CLAMP,
                )
            }
            canvas.drawPath(framePath, fill)

            // Top-centre inner glow, clipped to the notched frame.
            canvas.save()
            canvas.clipPath(framePath)
            val glow = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = RadialGradient(
                    cx, frameTop - 30f * d, w * 0.75f,
                    intArrayOf(
                        (gold and 0x00FFFFFF) or 0x57000000,
                        (goldDeep and 0x00FFFFFF) or 0x1F000000,
                        Color.TRANSPARENT,
                    ),
                    floatArrayOf(0f, 0.45f, 1f), Shader.TileMode.CLAMP,
                )
            }
            canvas.drawRect(rect, glow)

            // Lattice band along the top edge (geometric diamond
            // cross), stopping either side of the notch — empty
            // behind the centred logo, no flying shapes.
            val bandH = 12f * d
            val lattice = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 0.8f * d
                color = (goldDeep and 0x00FFFFFF) or 0xB3000000.toInt()
            }
            // Band bottom line ends where it meets the notch arc
            // (circle intersection bandH below frameTop) instead of
            // crossing straight behind the logo.
            val bandLineHalf =
                Math.sqrt((notchR * notchR - bandH * bandH).toDouble()).toFloat()
            canvas.drawLine(rect.left, frameTop + bandH, cx - bandLineHalf, frameTop + bandH, lattice)
            canvas.drawLine(cx + bandLineHalf, frameTop + bandH, rect.right, frameTop + bandH, lattice)
            val step = 7.5f * d
            var x = rect.left - bandH
            while (x < rect.right + bandH) {
                if (x + bandH < cx - notchR || x > cx + notchR) {
                    canvas.drawLine(x, frameTop + bandH, x + bandH, frameTop, lattice)
                    canvas.drawLine(x, frameTop, x + bandH, frameTop + bandH, lattice)
                }
                x += step
            }
            canvas.restore()

            // Rounded ornament around the logo (Yousef 2026-12-21):
            // the lattice does not stop in a straight cut far from
            // the ring — it curves around the logo through the
            // crescent between the ring and the semicircular notch
            // arc, coming within 2dp of the ring on both sides and
            // underneath. Crosshatch clipped to that crescent only:
            // inside the ring, behind the logo, stays empty.
            canvas.save()
            val crescent = Path().apply {
                addCircle(cx, frameTop, notchR, Path.Direction.CW)
            }
            canvas.clipPath(crescent)
            val ringClear = Path().apply {
                addCircle(cx, logoRingCenterY, logoRingR + 2f * d, Path.Direction.CW)
            }
            canvas.clipOutPath(ringClear)
            canvas.clipRect(
                cx - notchR, frameTop, cx + notchR, frameTop + notchR,
            )
            var lx = cx - notchR - bandH
            while (lx < cx + notchR + bandH) {
                canvas.drawLine(lx, frameTop + notchR, lx + notchR, frameTop, lattice)
                canvas.drawLine(lx, frameTop, lx + notchR, frameTop + notchR, lattice)
                lx += step
            }
            canvas.restore()

            // Fine detail (reference, not skimped): small gold
            // dots riding the notch arc either side of the ring,
            // and corner diamonds where the lattice band meets
            // the frame corners.
            val dotPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = gold }
            for (deg in intArrayOf(18, 38, 58, 122, 142, 162)) {
                val rad = Math.toRadians(deg.toDouble())
                canvas.drawCircle(
                    cx + (notchR - 5f * d) * Math.cos(rad).toFloat(),
                    frameTop + (notchR - 5f * d) * Math.sin(rad).toFloat(),
                    1.5f * d, dotPaint,
                )
            }
            for (cornerX in floatArrayOf(rect.left + 10f * d, rect.right - 10f * d)) {
                val diamond = Path().apply {
                    moveTo(cornerX, frameTop + 1.5f * d)
                    lineTo(cornerX + 4.5f * d, frameTop + 6f * d)
                    lineTo(cornerX, frameTop + 10.5f * d)
                    lineTo(cornerX - 4.5f * d, frameTop + 6f * d)
                    close()
                }
                canvas.drawPath(diamond, lattice)
            }

            // Frame stroke with soft outer glow, following the
            // semicircular notch under the logo.
            // One circular ring around the logo only; no other
            // circles, no flourishes, no pendant (2026-12-20/21).
            val frame = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 1.8f * d
                shader = LinearGradient(
                    0f, frameTop, w, h,
                    intArrayOf(goldLight, gold, goldDeep),
                    null, Shader.TileMode.CLAMP,
                )
                setShadowLayer(12f * d, 0f, 0f, (goldDeep and 0x00FFFFFF) or 0x66000000)
            }
            canvas.drawPath(framePath, frame)

            // Inner hairline frame, 4dp inside the outer frame,
            // following the same notched path scaled about the
            // card centre — the fine double-frame detail of the
            // reference, not a plain single border.
            canvas.save()
            val hairScaleX = (w - 8f * d) / w
            val hairScaleY = (h - frameTop - 8f * d) / (h - frameTop)
            canvas.translate(cx, frameTop)
            canvas.scale(hairScaleX, hairScaleY)
            canvas.translate(-cx, -frameTop)
            val hairline = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 0.8f * d
                color = (goldDeep and 0x00FFFFFF) or 0x8C000000.toInt()
            }
            canvas.drawPath(framePath, hairline)
            canvas.restore()

            // Circular gold frame ring around the logo itself,
            // tangent to the semicircular notch at its bottom
            // point (connected to the ornament). Stroke only —
            // the interior behind the logo stays empty, no fill,
            // no lattice, no flying shapes.
            val logoRing = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 1.8f * d
                shader = LinearGradient(
                    cx - logoRingR, logoRingCenterY - logoRingR,
                    cx + logoRingR, logoRingCenterY + logoRingR,
                    intArrayOf(goldLight, gold, goldDeep),
                    null, Shader.TileMode.CLAMP,
                )
                setShadowLayer(6f * d, 0f, 0f, (goldDeep and 0x00FFFFFF) or 0x66000000)
            }
            canvas.drawCircle(cx, logoRingCenterY, logoRingR, logoRing)
        }
    }

    /** Ornamental divider above the tafsir heading (line—diamond—line). */
    private class OrnamentDividerView(context: Context, private val dark: Boolean) : View(context) {
        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val d = resources.displayMetrics.density
            val w = width.toFloat()
            val cy = height / 2f
            val gold = if (dark) 0xFFD9B96A.toInt() else 0xFFB38728.toInt()
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 1.1f * d
                color = (gold and 0x00FFFFFF) or 0xB3000000.toInt()
            }
            canvas.drawLine(0f, cy, w / 2f - 26f * d, cy, paint)
            canvas.drawLine(w / 2f + 26f * d, cy, w, cy, paint)
            val diamond = Path().apply {
                moveTo(w / 2f, cy - 7f * d)
                lineTo(w / 2f + 10f * d, cy)
                lineTo(w / 2f, cy + 7f * d)
                lineTo(w / 2f - 10f * d, cy)
                close()
            }
            canvas.drawPath(diamond, paint)
            canvas.drawCircle(w / 2f, cy, 2f * d, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = gold })
            canvas.drawCircle(w / 2f - 20f * d, cy, 1.6f * d, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = gold })
            canvas.drawCircle(w / 2f + 20f * d, cy, 1.6f * d, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = gold })
        }
    }
    /**
     * AmiriQuran typeface for the ayah, loaded from the Flutter asset
     * bundled in the APK (pubspec declares
     * assets/fonts/AmiriQuran-Regular.ttf, so it ships at
     * flutter_assets/assets/fonts/AmiriQuran-Regular.ttf — the same
     * flutter_assets/ pattern PrayerNotificationTexts reads). Cached
     * per process; any failure falls back to the system default font
     * and is remembered, so the overlay never crashes over a font.
     */
    private fun ayahTypeface(context: Context): Typeface {
        cachedAyahTypeface?.let { return it }
        if (ayahTypefaceLoadFailed) return Typeface.DEFAULT
        return try {
            val loaded = Typeface.createFromAsset(
                context.applicationContext.assets,
                "flutter_assets/assets/fonts/AmiriQuran-Regular.ttf",
            )
            cachedAyahTypeface = loaded
            loaded
        } catch (e: Exception) {
            ayahTypefaceLoadFailed = true
            NativeLogger.log(
                context,
                "$TAG ayah font load failed, using system font: ${e.message}",
            )
            Typeface.DEFAULT
        }
    }

    /**
     * Measured height (px) of [text] at [textSizeSp] with [lineSpacing]
     * in [widthPx], so the scroll area hugs short ayahs and caps long
     * ones. Falls back to a character-count estimate pre-API 23.
     * [typeface] must match the TextView's, or the measured height
     * (and with it the wrap-content card) is wrong.
     */
    private fun measureTextHeightPx(
        text: String,
        textSizeSp: Float,
        lineSpacing: Float,
        widthPx: Int,
        dm: android.util.DisplayMetrics,
        typeface: Typeface = Typeface.DEFAULT,
    ): Int {
        if (text.isEmpty() || widthPx <= 0) return 0
        return try {
            val paint = TextPaint().apply {
                textSize = textSizeSp * dm.scaledDensity
                this.typeface = typeface
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val layout = StaticLayout.Builder
                    .obtain(text, 0, text.length, paint, widthPx)
                    .setAlignment(Layout.Alignment.ALIGN_CENTER)
                    .setLineSpacing(0f, lineSpacing)
                    .build()
                layout.height
            } else {
                val charsPerLine = maxOf(10, (widthPx / (textSizeSp * dm.scaledDensity * 0.55f)).toInt())
                val lines = (text.length + charsPerLine - 1) / charsPerLine
                (lines * textSizeSp * dm.scaledDensity * lineSpacing).toInt()
            }
        } catch (_: Exception) {
            (textSizeSp * dm.scaledDensity * lineSpacing * 2).toInt()
        }
    }
}
