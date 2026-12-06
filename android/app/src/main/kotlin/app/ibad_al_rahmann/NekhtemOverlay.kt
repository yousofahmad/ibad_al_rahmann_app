package app.ibad_al_rahmann

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import org.json.JSONArray

/**
 * NekhtemOverlay — أوفرلاي آية الحفظ (على طريقة نختم) Native Kotlin Overlay.
 *
 * Same mechanism as PrayerFocusOverlay (WindowManager + TYPE_APPLICATION_OVERLAY
 * + FLAG_SHOW_WHEN_LOCKED + SYSTEM_ALERT_WINDOW + arm-while-screen-off /
 * consume-on-screen-on via ScreenUnlockReceiver, 60-min expiry) — but a
 * DIFFERENT touch model, per Yousef's decision:
 *   - VisualsView: full-screen TRANSPARENT, FLAG_NOT_TOUCHABLE. ALL touches
 *     pass through to the apps underneath.
 *   - ControlsView: a centred gold card (MATCH_PARENT width with margins,
 *     WRAP_CONTENT height) with FLAG_NOT_TOUCH_MODAL | FLAG_NOT_FOCUSABLE.
 *     It intercepts touches ONLY on the card itself; taps outside the card
 *     pass through (unlike Nekhtem, which blocks the whole phone until ✓).
 *
 * The overlay NEVER wakes the screen: it is shown when the user turns the
 * screen on himself (ScreenUnlockReceiver → showOnUnlock), and the pending
 * record + watchdog (+2 / +10 min, AlarmReceiver payload
 * "nekhtem_overlay_watchdog", request codes 8885/8884) re-show it if the
 * OEM drops the window — same safety net as صلاتي.
 *
 * Opt-in, OFF by default: nothing is shown unless the Dart pref
 * `nekhtem_overlay_enabled` is true AND Settings.canDrawOverlays() is true.
 * The permission is the SAME SYSTEM_ALERT_WINDOW permission صلاتي uses:
 * if صلاتي already granted it, this overlay shows as enabled and never
 * asks again (see OverlayPermissionService / OverlayPermissionTile).
 *
 * Prefs (written by the Nekhtem screen, read here — Dart's
 * shared_preferences stores them with the "flutter." prefix, plain keys
 * are accepted as fallback):
 *   - nekhtem_overlay_enabled (bool, default false)
 *   - nekhtem_current_position (String "surah_ayah")
 *   - nekhtem_current_ayah_text (String, Unicode ayah text)
 *   - nekhtem_current_surah_name (String)
 *   - nekhtem_current_ayah_number (int)
 * Prefs written here:
 *   - nekhtem_overlay_read_queue (String, JSON array of "surah_ayah" —
 *     appended on ✓; the stats service drains it)
 *   - nekhtem_current_position (+ text/name/number are cleared on ✓ /
 *     navigation and re-derived by Dart: native code cannot derive the
 *     next ayah's Unicode text, so after a ✓ / arrow navigation the
 *     overlay asks Dart to refresh the text prefs via the method
 *     channel — see play/navigate below).
 *
 * Buttons on the card:
 *   - ▶ تشغيل: plays the ayah with the selected reciter. Primary path: a
 *     method-channel call "nekhtem_overlay_play" {surah, ayah, position}
 *     into Dart's existing verse player (VersePlayerCubit.setVerse +
 *     initVerse). Fallback when the Flutter engine is not alive: opens
 *     MainActivity with target_page "nekhtem_play:<surah>_<ayah>" so the
 *     Nekhtem screen opens at that ayah and plays there.
 *   - ✓ "قرأت": records the read (append to nekhtem_overlay_read_queue),
 *     advances nekhtem_current_position to the next ayah, then dismisses.
 *   - 🕐 "لاحقًا": dismiss WITHOUT recording or advancing — the same ayah
 *     shows again next unlock.
 *   - ← / → arrows: browse ayahs without marking read (position pref is
 *     updated; Dart is asked to refresh the text prefs; the overlay
 *     re-shows with the new ayah).
 *   - ✕ close: dismiss without recording or advancing (same ayah next
 *     unlock, like "لاحقًا").
 */
object NekhtemOverlay {

    // ─── Prefs ───────────────────────────────────────────────────────────────
    private const val PREFS_FILE = "FlutterSharedPreferences"
    private const val KEY_ENABLED = "nekhtem_overlay_enabled"
    private const val KEY_POSITION = "nekhtem_current_position"
    private const val KEY_AYAH_TEXT = "nekhtem_current_ayah_text"
    private const val KEY_SURAH_NAME = "nekhtem_current_surah_name"
    private const val KEY_AYAH_NUMBER = "nekhtem_current_ayah_number"
    private const val KEY_READ_QUEUE = "nekhtem_overlay_read_queue"

    // ─── Pending overlay (screen-off arming, صلاتي pattern) ──────────────────
    private const val PENDING_OVERLAY_KEY = "nekhtem_pending_overlay_armed"
    private const val PENDING_OVERLAY_ARMED_MS_KEY = "nekhtem_pending_overlay_armed_ms"
    private const val PENDING_OVERLAY_MAX_AGE_MS = 60 * 60 * 1000L

    // ─── Watchdog alarms (8888 = صلاتي snooze, 8887/8886 = صلاتي watchdog) ───
    private const val WATCHDOG_ALARM_ID_FIRST = 8885
    private const val WATCHDOG_ALARM_ID_SECOND = 8884
    private const val WATCHDOG_PAYLOAD = "nekhtem_overlay_watchdog"

    private const val TAG = "NekhtemOverlay"

    private var visualsView: View? = null
    private var controlsView: View? = null
    private var lastShowTimestamp: Long = 0L
    private var lastShownPosition: String = ""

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

    /** Next ayah in mushaf order; wraps 114:6 → 1:1 (khatma completed, start over). */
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

    private fun isKeyguardLocked(context: Context): Boolean {
        return try {
            val km = context.getSystemService(Context.KEYGUARD_SERVICE) as? android.app.KeyguardManager
            km?.isKeyguardLocked ?: false
        } catch (_: Exception) { false }
    }

    fun isShowing(): Boolean = controlsView?.isAttachedToWindow == true

    // ─── Pending overlay (screen-off arming) ──────────────────────────────────
    // Mirrors PrayerFocusOverlay: the record lives until the ayah is
    // resolved (✓ / لاحقًا / ✕) or expires (60 min), and is NEVER cleared
    // just because the window was added — an OEM-dropped window is
    // re-shown from this record by the watchdog / screen-on check.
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
     * screen-on (attempt 0). Never wakes the screen.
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
     * read with ✓.
     */
    fun showOnUnlock(context: Context) {
        try {
            if (peekPendingOverlay(context) != null) {
                watchdogCheck(context, 0)
                return
            }
            if (isShowing()) return
            show(context)
        } catch (e: Exception) {
            NativeLogger.log(context, "$TAG showOnUnlock ERROR: ${e.javaClass.simpleName}: ${e.message}")
        }
    }

    // ─── Dismiss ──────────────────────────────────────────────────────────────
    fun dismiss(context: Context) {
        if (Looper.myLooper() != Looper.getMainLooper()) {
            Handler(Looper.getMainLooper()).post { dismiss(context) }
            return
        }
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

        Handler(Looper.getMainLooper()).post {
            try {
                dismiss(context)
                val wm = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
                val dm = context.resources.displayMetrics
                val goldColor = 0xFFE2BA84.toInt()
                val goldDark = 0xFF9E6E2E.toInt()
                val goldBorder = 0xFFD0A871.toInt()
                val cardBg = 0xEE1E1C1A.toInt()

                // ── 1. Visuals View (Full-Screen, Touch-Passthrough) ─────────
                // Fully transparent + FLAG_NOT_TOUCHABLE: every tap outside
                // the card passes through to the app underneath.
                val visualsLayout = android.widget.FrameLayout(context).apply {
                    setBackgroundColor(Color.TRANSPARENT)
                }

                // ── 2. Controls View (Centred card, intercepts its own touches)
                val card = android.widget.LinearLayout(context).apply {
                    orientation = android.widget.LinearLayout.VERTICAL
                    gravity = Gravity.CENTER_HORIZONTAL
                    background = android.graphics.drawable.GradientDrawable().apply {
                        setColor(cardBg)
                        cornerRadius = 28f * dm.density
                        setStroke((2 * dm.density).toInt(), goldBorder)
                    }
                    setPadding(dpToPx(dm, 20), dpToPx(dm, 20), dpToPx(dm, 20), dpToPx(dm, 16))
                }

                val headerView = android.widget.TextView(context).apply {
                    text = "سورة $surahName • آية $ayahNumber"
                    textSize = 15f
                    gravity = Gravity.CENTER
                    setTextColor(goldColor)
                    typeface = android.graphics.Typeface.DEFAULT_BOLD
                    setPadding(0, 0, 0, dpToPx(dm, 12))
                }

                val ayahView = android.widget.TextView(context).apply {
                    text = ayahText
                    textSize = 22f
                    gravity = Gravity.CENTER
                    setTextColor(Color.WHITE)
                    setLineSpacing(0f, 1.5f)
                    setPadding(0, 0, 0, dpToPx(dm, 16))
                }

                card.addView(headerView)
                card.addView(ayahView)

                // Row 1: ▶ تشغيل | ✓ قرأت | 🕐 لاحقًا
                val row1 = android.widget.LinearLayout(context).apply {
                    orientation = android.widget.LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER
                }
                val playBtn = buildThirdButton(context, "▶ تشغيل", goldDark, Color.WHITE, 15f)
                val readBtn = buildThirdButton(context, "✓ قرأت", 0xFF2E7D32.toInt(), Color.WHITE, 15f)
                val laterBtn = buildThirdButton(context, "🕐 لاحقًا", 0x33D0A871.toInt(), goldColor, 15f)
                val thirdParams = { first: Boolean ->
                    android.widget.LinearLayout.LayoutParams(0, android.widget.LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
                        .apply { setMargins(if (first) 0 else dpToPx(dm, 6), 0, 0, 0) }
                }
                playBtn.layoutParams = thirdParams(true)
                readBtn.layoutParams = thirdParams(false)
                laterBtn.layoutParams = thirdParams(false)
                row1.addView(playBtn)
                row1.addView(readBtn)
                row1.addView(laterBtn)
                card.addView(row1)

                // Row 2: السابق | التالي | ✕ إغلاق
                val row2 = android.widget.LinearLayout(context).apply {
                    orientation = android.widget.LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER
                    setPadding(0, dpToPx(dm, 10), 0, 0)
                }
                val prevBtn = buildThirdButton(context, "‹ السابق", 0x22FFFFFF.toInt(), Color.WHITE, 14f)
                val nextBtn = buildThirdButton(context, "التالي ›", 0x22FFFFFF.toInt(), Color.WHITE, 14f)
                val closeBtn = buildThirdButton(context, "✕", 0x22FFFFFF.toInt(), 0xFFCCCCCC.toInt(), 14f)
                prevBtn.layoutParams = thirdParams(true)
                nextBtn.layoutParams = thirdParams(false)
                closeBtn.layoutParams = thirdParams(false)
                row2.addView(prevBtn)
                row2.addView(nextBtn)
                row2.addView(closeBtn)
                card.addView(row2)

                playBtn.setOnClickListener { playCurrentAyah(context, ref) }
                readBtn.setOnClickListener { onRead(context, ref) }
                laterBtn.setOnClickListener {
                    // Snooze: dismiss WITHOUT recording or advancing — the
                    // same ayah shows again next unlock.
                    clearPendingOverlay(context)
                    dismiss(context)
                    NativeLogger.log(context, "$TAG: ${ref.position} snoozed (لاحقًا) — same ayah next unlock")
                }
                closeBtn.setOnClickListener {
                    // Close: same as لاحقًا — dismiss without recording or
                    // advancing; the same ayah shows again next unlock.
                    clearPendingOverlay(context)
                    dismiss(context)
                    NativeLogger.log(context, "$TAG: ${ref.position} closed — same ayah next unlock")
                }
                prevBtn.setOnClickListener { navigate(context, ref, -1) }
                nextBtn.setOnClickListener { navigate(context, ref, +1) }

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
                // Horizontal margins so the card never touches the screen edges.
                val cardMargin = dpToPx(dm, 20)
                ctrlParams.width = WindowManager.LayoutParams.MATCH_PARENT
                // Wrap the card in a padded container: the window itself is
                // full-width so outside taps still pass through, the card
                // sits centred with margins via the container padding.
                val controlsRoot = android.widget.FrameLayout(context).apply {
                    setBackgroundColor(Color.TRANSPARENT)
                    setPadding(cardMargin, 0, cardMargin, 0)
                }
                controlsRoot.addView(
                    card,
                    android.widget.FrameLayout.LayoutParams(
                        android.widget.FrameLayout.LayoutParams.MATCH_PARENT,
                        android.widget.FrameLayout.LayoutParams.WRAP_CONTENT,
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

    // ─── ✓ قرأت ───────────────────────────────────────────────────────────────
    private fun onRead(context: Context, ref: AyahRef) {
        // Resolution: the ayah is read — the pending-overlay record (and
        // the watchdog with it) is done.
        clearPendingOverlay(context)
        appendToReadQueue(context, ref.position)
        // Advance to the next ayah. The Unicode text / surah name / ayah
        // number for it are derived by Dart (native code has no Quran
        // text source): clear the OLD ayah's text fields so the overlay
        // can never show them under the new position, and ask Dart to
        // write the new ones (nekhtem_overlay_advanced). If the engine
        // is not alive, show() skips the overlay until the app is opened
        // and the screen agent refreshes the text prefs.
        val next = nextAyah(ref)
        putPrefString(context, KEY_POSITION, next.position)
        removePrefString(context, KEY_AYAH_TEXT)
        removePrefString(context, KEY_SURAH_NAME)
        removePrefString(context, KEY_AYAH_NUMBER)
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

    // ─── ← / → browse (no read recorded) ──────────────────────────────────────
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
        NativeLogger.log(context, "$TAG: navigated ${current.position} → ${target.position} (no read recorded)")
        val channelAlive = BackgroundMethodChannelPlugin.currentChannel != null
        if (channelAlive) {
            notifyDart(context, "nekhtem_overlay_navigate", current, target)
            // Give Dart ~800ms to write the new ayah text prefs, then
            // re-show with the new ayah. show() skips (and logs) if the
            // text still has not arrived.
            Handler(Looper.getMainLooper()).postDelayed({
                try { show(context, bypassDebounce = true) } catch (_: Exception) {}
            }, 800L)
        } else {
            // Flutter engine is not alive: queue the navigation so the
            // Nekhtem screen opens at the new ayah next time the app opens.
            try {
                MainActivity.deliverPayloadToFlutter(context, "nekhtem:${target.position}")
            } catch (_: Exception) {}
            dismiss(context)
            NativeLogger.log(context, "$TAG: engine not alive — navigation queued as payload nekhtem:${target.position}")
        }
    }

    // ─── ▶ play ──────────────────────────────────────────────────────────────
    private fun playCurrentAyah(context: Context, ref: AyahRef) {
        val channel = BackgroundMethodChannelPlugin.currentChannel
        if (channel != null) {
            // Primary path: method-channel call into Dart's existing verse
            // player (VersePlayerCubit.setVerse + initVerse, selected
            // reciter). The overlay stays up; the user presses ✓ after
            // listening. Dart must handle "nekhtem_overlay_play" on the
            // app.ibad_al_rahmann/native_notifications channel.
            try {
                channel.invokeMethod(
                    "nekhtem_overlay_play",
                    mapOf("surah" to ref.surah, "ayah" to ref.ayah, "position" to ref.position),
                )
                NativeLogger.log(context, "$TAG: play requested via method channel for ${ref.position}")
            } catch (e: Exception) {
                NativeLogger.log(context, "$TAG play channel ERROR: ${e.javaClass.simpleName}: ${e.message}")
            }
            return
        }
        // Fallback: the engine is not alive — open the Nekhtem screen at
        // this ayah and play there (same navigation path as a notification
        // tap: from_notification + target_page).
        try {
            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                putExtra("from_notification", true)
                putExtra("target_page", "nekhtem_play:${ref.position}")
            }
            context.startActivity(intent)
            dismiss(context)
            NativeLogger.log(context, "$TAG: engine not alive — opening Nekhtem screen to play ${ref.position}")
        } catch (e: Exception) {
            NativeLogger.log(context, "$TAG play open-app ERROR: ${e.javaClass.simpleName}: ${e.message}")
        }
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

    // ─── View helpers (same shapes as PrayerFocusOverlay) ────────────────────
    private fun overlayLayerType(): Int {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        else
            @Suppress("DEPRECATION") WindowManager.LayoutParams.TYPE_PHONE
    }

    private fun dpToPx(dm: android.util.DisplayMetrics, dp: Int): Int {
        return (dp * dm.density).toInt()
    }

    private fun buildThirdButton(
        context: Context,
        text: String,
        bgColor: Int,
        textColor: Int,
        textSizeSp: Float,
        cornerRadiusDp: Float = 22f,
    ): android.widget.Button {
        val dm = context.resources.displayMetrics
        val bg = android.graphics.drawable.GradientDrawable().apply {
            setColor(bgColor)
            cornerRadius = cornerRadiusDp * dm.density
        }
        return android.widget.Button(context).apply {
            this.text = text
            this.textSize = textSizeSp
            setTextColor(textColor)
            background = bg
            setPadding(dpToPx(dm, 8), dpToPx(dm, 12), dpToPx(dm, 8), dpToPx(dm, 12))
            typeface = android.graphics.Typeface.DEFAULT_BOLD
            isAllCaps = false
        }
    }
}
