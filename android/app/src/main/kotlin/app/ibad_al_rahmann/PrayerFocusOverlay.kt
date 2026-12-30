package app.ibad_al_rahmann

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.PixelFormat
import android.os.Build
import android.os.CountDownTimer
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.*

/**
 * PrayerFocusOverlay — شاشة التركيز للصلاة النيتف (Native Kotlin Overlay)
 *
 * • Split-Window Touch Hack:
 *   - VisualsView: Full-screen (MATCH_PARENT x MATCH_PARENT) dark backdrop + prayer info.
 *     Flags: FLAG_NOT_TOUCHABLE | FLAG_NOT_FOCUSABLE. ALL touches pass through to apps underneath!
 *   - ControlsView: Bottom aligned (MATCH_PARENT x WRAP_CONTENT) with transparent background.
 *     Flags: FLAG_NOT_TOUCH_MODAL | FLAG_NOT_FOCUSABLE. Intercepts touches ONLY on the buttons!
 * • عداد زمني حي دقيق بالثواني يحسب الوقت المتبقي على الصلاة القادمة.
 * • تطابق تام بين وضع المعاينة (Preview) والوضع الحي (Live).
 */
object PrayerFocusOverlay {

    private var visualsView: View? = null
    private var controlsView: View? = null
    private var snoozeHandler: Handler? = null
    private var snoozeRunnable: Runnable? = null
    private var liveTimer: CountDownTimer? = null
    private var lastShowTimestamp: Long = 0L
    private var lastShownPrayer: String = ""

    // ─── Theme palette (app theme, resolved at show time) ───────────────────
    // Yousef, 2026-12-14: the صلاتي overlay follows the app theme like the
    // Nekhtem overlay. It reads the SAME Dart-written prefs
    // (nekhtem_overlay_theme_* — both palettes of the selected family +
    // mode, written by NekhtemOverlayThemeSync from ThemeCubit; the theme
    // table is never copied into Kotlin) and resolves "system" here, at
    // show time, from the current UI_MODE_NIGHT — the system brightness
    // can flip while the app is closed. Missing/incomplete prefs → the
    // previous fixed dark-gold look, whole, never a half-themed overlay;
    // the overlay must never fail because of a theme.
    // Status colours are NOT theme elements and never change: green
    // 0xFF2E7D32 (في وقتها), orange 0xFFD84315 (متأخراً), amber streak
    // flame 0xFFFFA000.
    private const val KEY_THEME_MODE = "nekhtem_overlay_theme_mode"
    private const val KEY_THEME_PREFIX = "nekhtem_overlay_theme_"

    /**
     * Colours for one show. [label] is for the diagnostic log
     * ("light"/"dark"/"fallback").
     */
    private data class OverlayPalette(
        val label: String,
        val backdrop: Int,
        val backdropStrong: Int,
        val cardBg: Int,
        val text: Int,
        val mutedText: Int,
        val accent: Int,
        val buttonBg: Int,
        val onButton: Int,
        val softAccent: Int,
        val streakChipBg: Int,
        val timerBg: Int,
        val progressTrack: Int,
    )

    /** Previous fixed dark-gold look — used whenever theme prefs are absent/incomplete. */
    private val FALLBACK_PALETTE = OverlayPalette(
        label = "fallback",
        backdrop = Color.argb(195, 0, 0, 0),
        backdropStrong = Color.argb(210, 0, 0, 0),
        cardBg = 0xEE000000.toInt(),
        text = Color.WHITE,
        mutedText = 0xFFF3E3B3.toInt(),
        accent = 0xFFE9CE85.toInt(),
        buttonBg = 0xFFAA771C.toInt(),
        onButton = Color.WHITE,
        softAccent = 0x33C9A84C.toInt(),
        streakChipBg = 0x30E9CE85.toInt(),
        timerBg = 0x22FFFFFF.toInt(),
        progressTrack = 0x33FFFFFF.toInt(),
    )

    // صلاتي main-window buttons (Yousef 2026-12-19 screenshot: ذكرني
    // text invisible gold-on-gold). Root cause: snooze bg was the
    // translucent softAccent, but statusButtonBackground's shade()
    // rebuilt it opaque via Color.rgb, so both buttons rendered the
    // same solid gold. Now explicit, never palette-derived:
    // صليتُ والله = metallic gold gradient + dark text (worst stop
    // #AA771C vs #0F1520 = 4.67:1); ذكرني = warm-black secondary
    // with inner illumination + bright-gold text/border
    // (#E9CE85 on lightest stop #2A1D0B = 10.66:1), clearly
    // different from the primary. Sentinels select the background
    // recipe in buildFullWidthButton.
    private const val METALLIC_PRIMARY_BG = 0xFFAA771C.toInt()
    private const val METALLIC_ON_GOLD = 0xFF0F1520.toInt()
    private const val SECONDARY_DARK_BG = 0xFF171006.toInt()
    private const val SECONDARY_BRIGHT_GOLD = 0xFFE9CE85.toInt()

    /** [color] with its alpha replaced by [alpha] (0x00..0xFF). */
    private fun withAlpha(color: Int, alpha: Int): Int =
        (color and 0x00FFFFFF) or (alpha shl 24)

    /**
     * Native twin of Flutter's unified GoldCard, used only by the
     * achievement/streak popup (the main Salati window stays unchanged):
     * diagonal metallic frame, warm inner gradient, and a centre-top
     * radial glow fading toward both sides and downward. The previous
     * achievement card was only a flat linear gradient with a solid
     * stroke, so it visibly missed the unification applied everywhere
     * else. [emphasized] mirrors GoldCard's thicker frame/stronger glow
     * for the inner streak card.
     */
    private fun goldCardBackground(
        dm: android.util.DisplayMetrics,
        light: Boolean,
        cornerRadiusDp: Float,
        emphasized: Boolean = false,
    ): android.graphics.drawable.LayerDrawable {
        val frameWidthPx = ((if (emphasized) 3.0f else 1.8f) * dm.density).toInt()
        val frame = android.graphics.drawable.GradientDrawable(
            android.graphics.drawable.GradientDrawable.Orientation.TL_BR,
            if (light) {
                intArrayOf(
                    0xFFFCF6BA.toInt(), 0xFFE2C97E.toInt(),
                    0xFFC9A84C.toInt(), 0xFFB38728.toInt(),
                    0xFFE2C97E.toInt(),
                )
            } else {
                intArrayOf(
                    0xFFFCF6BA.toInt(), 0xFFF7E2A4.toInt(),
                    0xFFD9B96A.toInt(), 0xFFB38728.toInt(),
                    0xFFE9CE85.toInt(),
                )
            },
        ).apply {
            cornerRadius = cornerRadiusDp * dm.density
        }
        val inner = android.graphics.drawable.GradientDrawable(
            android.graphics.drawable.GradientDrawable.Orientation.TOP_BOTTOM,
            if (light) {
                intArrayOf(
                    0xFFFFF9EC.toInt(), 0xFFFFF3C4.toInt(),
                    0xFFFFF6E3.toInt(),
                )
            } else {
                intArrayOf(
                    0xFF4A3608.toInt(), 0xFF33240E.toInt(),
                    0xFF171006.toInt(), 0xFF000000.toInt(),
                )
            },
        ).apply {
            cornerRadius = (cornerRadiusDp - 2f).coerceAtLeast(0f) * dm.density
        }
        val glow = android.graphics.drawable.GradientDrawable(
            android.graphics.drawable.GradientDrawable.Orientation.TOP_BOTTOM,
            if (light) {
                intArrayOf(
                    withAlpha(0xFFF7E2A4.toInt(), if (emphasized) 0x8C else 0x70),
                    withAlpha(0xFFE2C97E.toInt(), if (emphasized) 0x4D else 0x38),
                    withAlpha(0xFFC9A84C.toInt(), 0x12),
                    0x00000000,
                )
            } else {
                intArrayOf(
                    withAlpha(0xFFF7E2A4.toInt(), if (emphasized) 0x66 else 0x40),
                    withAlpha(0xFFE9CE85.toInt(), if (emphasized) 0x55 else 0x40),
                    withAlpha(0xFFD9B96A.toInt(), if (emphasized) 0x2B else 0x14),
                    0x00000000,
                )
            },
        ).apply {
            gradientType = android.graphics.drawable.GradientDrawable.RADIAL_GRADIENT
            setGradientCenter(0.5f, -0.12f)
            gradientRadius = (if (emphasized) 260f else 380f) * dm.density
            cornerRadius = (cornerRadiusDp - 2f).coerceAtLeast(0f) * dm.density
        }
        return android.graphics.drawable.LayerDrawable(arrayOf(frame, inner, glow)).apply {
            setLayerInset(1, frameWidthPx, frameWidthPx, frameWidthPx, frameWidthPx)
            setLayerInset(2, frameWidthPx, frameWidthPx, frameWidthPx, frameWidthPx)
        }
    }

    /**
     * ARGB colour pref written by Dart via SharedPreferences.setInt
     * (stored as a Long; toInt() wraps back to the signed ARGB int).
     * Null when absent or unreadable.
     */
    private fun getPrefColorOrNull(context: Context, key: String): Int? {
        val p = context.getSharedPreferences(
            "FlutterSharedPreferences", Context.MODE_PRIVATE,
        )
        val raw = if (p.contains("flutter.$key")) p.all["flutter.$key"] else p.all[key]
        return when (raw) {
            is Long -> raw.toInt()
            is Int -> raw
            is Double -> raw.toLong().toInt()
            is String -> raw.toLongOrNull()?.toInt()
            else -> null
        }
    }

    private fun resolvePalette(context: Context): OverlayPalette {
        return try {
            val p = context.getSharedPreferences(
                "FlutterSharedPreferences", Context.MODE_PRIVATE,
            )
            val mode = p.getString("flutter.$KEY_THEME_MODE", null)
                ?: p.getString(KEY_THEME_MODE, null)
            val brightness = when (mode) {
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
            // card_bg = surfaceContainerHigh @ EE, ayah_text = onSurface,
            // muted_text = onSurfaceVariant, accent/reference =
            // colorScheme.primary (never the near-black raw seed),
            // play_bg = primary, on_play = onPrimary (see
            // nekhtem_overlay_theme_sync.dart paletteFor).
            val cardBg = color("card_bg") ?: return FALLBACK_PALETTE
            val text = color("ayah_text") ?: return FALLBACK_PALETTE
            val mutedText = color("muted_text") ?: return FALLBACK_PALETTE
            val accent = color("reference") ?: return FALLBACK_PALETTE
            val buttonBg = color("play_bg") ?: return FALLBACK_PALETTE
            val onButton = color("on_play") ?: return FALLBACK_PALETTE
            OverlayPalette(
                label = brightness,
                // Full-screen backdrop: the themed card colour at the
                // same alphas the fixed dark tint used (195 / 210).
                backdrop = withAlpha(cardBg, 195),
                backdropStrong = withAlpha(cardBg, 210),
                cardBg = cardBg,
                text = text,
                mutedText = mutedText,
                accent = accent,
                buttonBg = buttonBg,
                onButton = onButton,
                softAccent = withAlpha(accent, 0x33),
                streakChipBg = withAlpha(accent, 0x30),
                timerBg = withAlpha(text, 0x22),
                progressTrack = withAlpha(text, 0x33),
            )
        } catch (_: Exception) {
            FALLBACK_PALETTE
        }
    }

    // ─── Pending-snooze persistence ──────────────────────────────────────────
    // The snooze alarm is re-created after a reboot by AlarmReceiver
    // .rescheduleAllAlarms, which reads these EXACT keys. They are written to
    // both native prefs files the app uses (AzkarNativePrefs — the file
    // rescheduleAllAlarms already opens — and FlutterSharedPreferences, where
    // this overlay keeps all other state) so the restore finds them whichever
    // file it reads; both copies are always written and cleared together.
    private const val SNOOZE_PENDING_KEY = "snooze_pending"
    private const val SNOOZE_PRAYER_NAME_KEY = "snooze_prayer_name"
    private const val SNOOZE_ALARM_ID_KEY = "snooze_alarm_id"
    private const val SNOOZE_TRIGGER_MS_KEY = "snooze_trigger_ms"

    private fun snoozePrefsFiles(context: Context): List<android.content.SharedPreferences> = listOf(
        context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE),
        context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE),
    )

    private fun persistSnooze(context: Context, prayerName: String, alarmId: Int, triggerAtMillis: Long) {
        for (prefs in snoozePrefsFiles(context)) {
            prefs.edit()
                .putBoolean(SNOOZE_PENDING_KEY, true)
                .putString(SNOOZE_PRAYER_NAME_KEY, prayerName)
                .putInt(SNOOZE_ALARM_ID_KEY, alarmId)
                .putLong(SNOOZE_TRIGGER_MS_KEY, triggerAtMillis)
                .apply()
        }
    }

    private fun clearPersistedSnooze(context: Context) {
        for (prefs in snoozePrefsFiles(context)) {
            prefs.edit()
                .remove(SNOOZE_PENDING_KEY)
                .remove(SNOOZE_PRAYER_NAME_KEY)
                .remove(SNOOZE_ALARM_ID_KEY)
                .remove(SNOOZE_TRIGGER_MS_KEY)
                .apply()
        }
    }

    private fun getPersistedSnoozePrayerName(context: Context): String? {
        for (prefs in snoozePrefsFiles(context)) {
            if (prefs.getBoolean(SNOOZE_PENDING_KEY, false)) {
                return prefs.getString(SNOOZE_PRAYER_NAME_KEY, null)
            }
        }
        return null
    }

    // ─── Pending overlay (screen-off arming) ──────────────────────────────────
    // The overlay NEVER turns the screen on: the phone may be in a pocket and
    // a screen waking itself there causes accidental touches. When an overlay
    // is requested while the screen is off, the window is still added with
    // show-when-locked flag (path A) so it is waiting the moment the user
    // turns the screen on himself. Some OEMs drop overlay windows added while
    // the display is off, so the request is ALSO recorded here (path B).
    //
    // The record LIVES until the prayer is resolved — prayed, snoozed,
    // user-dismissed, expired (60 min), or superseded by the next overlay —
    // and is NEVER cleared just because the window was added: on 2026-12-05
    // the Fajr window was added while the screen was off and then silently
    // dropped, and because the old code cleared the record on addView there
    // was nothing left to bring it back with. The watchdog
    // (watchdogCheck, +2/+10 min alarms + screen-on) verifies the window
    // against this record and re-shows it immediately when it is gone, so
    // the user never has to open the app to get صلاتي back. Stored in
    // FlutterSharedPreferences only — that is the file both show() and
    // ScreenUnlockReceiver already read.
    private const val PENDING_OVERLAY_KEY = "pending_overlay_armed"
    private const val PENDING_OVERLAY_PRAYER_KEY = "pending_overlay_prayer_name"
    private const val PENDING_OVERLAY_ALARM_ID_KEY = "pending_overlay_alarm_id"
    private const val PENDING_OVERLAY_KIND_KEY = "pending_overlay_kind"
    private const val PENDING_OVERLAY_MINUTES_KEY = "pending_overlay_minutes_before"
    private const val PENDING_OVERLAY_ARMED_MS_KEY = "pending_overlay_armed_ms"
    private const val PENDING_OVERLAY_MAX_AGE_MS = 60 * 60 * 1000L

    data class PendingOverlay(
        val kind: String, // "prayer_focus" or "pre_adhan"
        val prayerName: String,
        val alarmId: Int,
        val minutesBefore: Int,
        // Original arming time: the 60-minute expiry always counts from the
        // first fire, even across watchdog re-shows (see preserveArmedMs).
        val armedMs: Long,
    )

    private fun isScreenInteractive(context: Context): Boolean {
        return try {
            val pm = context.getSystemService(Context.POWER_SERVICE) as? android.os.PowerManager
            pm?.isInteractive ?: true
        } catch (_: Exception) { true }
    }

    private fun isKeyguardLocked(context: Context): Boolean {
        // Full gate, same as the unlock ayah: isKeyguardLocked alone
        // is false while a swipe/non-secure keyguard is SHOWING, so
        // صلاتي/pre-adhan drew over the lock screen (2026-12-30).
        return try {
            val km = context.getSystemService(Context.KEYGUARD_SERVICE) as? android.app.KeyguardManager
                ?: return true
            val restricted = try {
                km.inKeyguardRestrictedInputMode()
            } catch (_: Exception) { false }
            val deviceLocked = try {
                km.isDeviceLocked
            } catch (_: Exception) { false }
            restricted || deviceLocked || km.isKeyguardLocked
        } catch (_: Exception) { true }
    }

    /**
     * Arms a pending overlay record ALWAYS (rule 71 audit): even with
     * the screen on and unlocked, an OEM/process drop of the just-added
     * window otherwise left the +15s/+45s/+2m/+10m watchdog with no
     * record to verify against, so صلاتي vanished silently. Arming
     * never wakes the screen and never shows over the lock screen:
     * watchdogCheck stays in awaiting_unlock while keyguard-locked
     * (case 33) and only re-shows after USER_PRESENT. The armed
     * timestamp is preserved across re-arms so the 60-minute expiry
     * always counts from the original fire, never restarts.
     */
    private fun armPendingOverlay(
        context: Context,
        kind: String,
        prayerName: String,
        alarmId: Int,
        minutesBefore: Int = 0,
        armedMs: Long = System.currentTimeMillis(),
    ): Long {
        val screenInteractive = isScreenInteractive(context)
        val keyguardLocked = isKeyguardLocked(context)
        context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE).edit()
            .putBoolean(PENDING_OVERLAY_KEY, true)
            .putString(PENDING_OVERLAY_PRAYER_KEY, prayerName)
            .putInt(PENDING_OVERLAY_ALARM_ID_KEY, alarmId)
            .putString(PENDING_OVERLAY_KIND_KEY, kind)
            .putInt(PENDING_OVERLAY_MINUTES_KEY, minutesBefore)
            .putLong(PENDING_OVERLAY_ARMED_MS_KEY, armedMs)
            .apply()
        NativeLogger.log(context, "PrayerFocus: watchdog record armed (kind=$kind prayer=$prayerName id=$alarmId screenInteractive=$screenInteractive keyguardLocked=$keyguardLocked reason=watchdog_record_always noWakeLocked=true)")
        return armedMs
    }

    private fun clearPendingOverlay(context: Context) {
        context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE).edit()
            .remove(PENDING_OVERLAY_KEY)
            .remove(PENDING_OVERLAY_PRAYER_KEY)
            .remove(PENDING_OVERLAY_ALARM_ID_KEY)
            .remove(PENDING_OVERLAY_KIND_KEY)
            .remove(PENDING_OVERLAY_MINUTES_KEY)
            .remove(PENDING_OVERLAY_ARMED_MS_KEY)
            .apply()
    }

    /**
     * Consumes the armed pending overlay (if any) and returns it, or null.
     * An expired record (older than PENDING_OVERLAY_MAX_AGE_MS) is cleared
     * and never shown — a stale overlay must not pop up hours later.
     */

    /**
     * Yousef 2026-12-30: a Salati prompt for the previous prayer expires
     * the moment the NEXT prayer time arrives — Maghrib must never show
     * after Isha. Returns the expiry epoch for a pending overlay, or
     * null when it cannot be computed (then the 60-minute cap applies).
     * pre_adhan prompts expire at their own prayer time.
     */
    private fun pendingExpiryMs(
        context: Context,
        kind: String,
        prayerName: String?,
        armedMs: Long,
    ): Long? {
        if (prayerName.isNullOrEmpty() || armedMs == 0L) return null
        return try {
            val pt = NativePrayerManager.calculatePrayerTimes(
                context,
                java.util.Date(armedMs),
            ) ?: return null
            val times = listOf(
                "الفجر" to pt.fajr.time,
                "الظهر" to pt.dhuhr.time,
                "الجمعة" to pt.dhuhr.time,
                "العصر" to pt.asr.time,
                "المغرب" to pt.maghrib.time,
                "العشاء" to pt.isha.time,
            )
            val idx = times.indexOfFirst { it.first == prayerName }
            if (idx < 0) return null
            if (kind == "pre_adhan") return times[idx].second
            // Next distinct prayer time after this one.
            val own = times[idx].second
            val next = times.map { it.second }.filter { it > own }.minOrNull()
            if (next != null) return next
            // Isha: expires at tomorrow's Fajr.
            val tomorrow = NativePrayerManager.calculatePrayerTimes(
                context,
                java.util.Date(armedMs + 24L * 60 * 60 * 1000),
            ) ?: return null
            tomorrow.fajr.time
        } catch (_: Exception) {
            null
        }
    }

    private fun isPendingExpired(
        context: Context,
        kind: String,
        prayerName: String?,
        armedMs: Long,
    ): Boolean {
        val now = System.currentTimeMillis()
        if (armedMs == 0L || now - armedMs > PENDING_OVERLAY_MAX_AGE_MS) {
            return true
        }
        val expiry = pendingExpiryMs(context, kind, prayerName, armedMs)
        return expiry != null && now >= expiry
    }

    fun takePendingOverlay(context: Context): PendingOverlay? {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        if (!prefs.getBoolean(PENDING_OVERLAY_KEY, false)) return null
        val armedMs = prefs.getLong(PENDING_OVERLAY_ARMED_MS_KEY, 0L)
        val ageMs = System.currentTimeMillis() - armedMs
        val prayerName = prefs.getString(PENDING_OVERLAY_PRAYER_KEY, null)
        val alarmId = prefs.getInt(PENDING_OVERLAY_ALARM_ID_KEY, 100)
        val kind = prefs.getString(PENDING_OVERLAY_KIND_KEY, "prayer_focus") ?: "prayer_focus"
        val minutesBefore = prefs.getInt(PENDING_OVERLAY_MINUTES_KEY, 0)
        clearPendingOverlay(context)
        if (isPendingExpired(context, kind, prayerName, armedMs)) {
            NativeLogger.log(context, "PrayerFocus: pending overlay expired (age=${ageMs}ms prayer=$prayerName kind=$kind reason=next_prayer_or_age) — dropping")
            return null
        }
        if (prayerName.isNullOrEmpty()) return null
        return PendingOverlay(kind, prayerName, alarmId, minutesBefore, armedMs)
    }

    /**
     * Reads the armed pending overlay WITHOUT consuming it. An expired
     * record is cleared and returns null. Unlike takePendingOverlay, the
     * record survives a peek: it lives until the prayer is resolved
     * (prayed / snoozed / user-dismissed) or expires, so the watchdog can
     * keep verifying the window against it.
     */
    fun peekPendingOverlay(context: Context): PendingOverlay? {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        if (!prefs.getBoolean(PENDING_OVERLAY_KEY, false)) return null
        val armedMs = prefs.getLong(PENDING_OVERLAY_ARMED_MS_KEY, 0L)
        val ageMs = System.currentTimeMillis() - armedMs
        val prayerName = prefs.getString(PENDING_OVERLAY_PRAYER_KEY, null)
        val alarmId = prefs.getInt(PENDING_OVERLAY_ALARM_ID_KEY, 100)
        val kind = prefs.getString(PENDING_OVERLAY_KIND_KEY, "prayer_focus") ?: "prayer_focus"
        val minutesBefore = prefs.getInt(PENDING_OVERLAY_MINUTES_KEY, 0)
        if (isPendingExpired(context, kind, prayerName, armedMs)) {
            clearPendingOverlay(context)
            NativeLogger.log(context, "PrayerFocus: pending overlay expired (age=${ageMs}ms prayer=$prayerName kind=$kind reason=next_prayer_or_age) — dropping")
            return null
        }
        if (prayerName.isNullOrEmpty()) return null
        return PendingOverlay(kind, prayerName, alarmId, minutesBefore, armedMs)
    }

    /**
     * Returns the prayer-cycle day (Rule 26) when this prayer is already
     * logged as prayed, or null. Shared by show() and watchdogCheck() so
     * both agree on whether the overlay is still needed.
     */
    private fun alreadyLoggedDay(context: Context, prayerName: String): String? {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val dayStr = resolvePrayerDate(prefs, prayerName)
        val logKey = "flutter.prayer_focus_log_$dayStr"
        val logStr = prefs.getString(logKey, null) ?: prefs.getString("prayer_focus_log_$dayStr", null)
        if (logStr != null) {
            try {
                if (isPrayerLogged(JSONObject(logStr), prayerName)) return dayStr
            } catch (_: Exception) {}
        }
        return null
    }

    // Watchdog alarms (requestCodes 8887/8886 — 8888 is the snooze alarm).
    private const val WATCHDOG_ALARM_ID_FIRST = 8887
    private const val WATCHDOG_ALARM_ID_SECOND = 8886
    private const val WATCHDOG_ALARM_ID_THIRD = 8879
    private const val WATCHDOG_ALARM_ID_FOURTH = 8878
    private const val WATCHDOG_PAYLOAD = "prayer_focus_watchdog"

    /**
     * Schedules the watchdog: +2 min and +10 min after arming, it verifies
     * the overlay window is actually alive and re-shows it when it is not.
     * setAlarmClock (like the snooze) so Doze cannot swallow the check.
     * The checks are harmless when the prayer is already resolved — the
     * watchdog clears the record and logs, it never re-shows a prayed
     * prayer. Only scheduled when the screen was off (a record exists);
     * previews never schedule.
     */
    private fun scheduleWatchdog(context: Context, prayerName: String, alarmId: Int) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val now = System.currentTimeMillis()
        val attempts = listOf(1 to 15_000L, 2 to 45_000L, 3 to 2 * 60_000L, 4 to 10 * 60_000L)
        val requestCodes = mapOf(1 to WATCHDOG_ALARM_ID_FIRST, 2 to WATCHDOG_ALARM_ID_SECOND, 3 to WATCHDOG_ALARM_ID_THIRD, 4 to WATCHDOG_ALARM_ID_FOURTH)
        for ((attempt, delayMs) in attempts) {
            val requestCode = requestCodes[attempt] ?: WATCHDOG_ALARM_ID_FIRST
            val triggerAtMillis = now + delayMs
            val intent = Intent(context, AlarmReceiver::class.java).apply {
                putExtra("payload", WATCHDOG_PAYLOAD)
                putExtra("watchdog_attempt", attempt)
                putExtra("watchdog_prayer_name", prayerName)
                putExtra("watchdog_alarm_id", alarmId)
                putExtra("alarm_id", requestCode)
                putExtra("scheduled_epoch", triggerAtMillis)
            }
            val pendingIntent = PendingIntent.getBroadcast(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            try {
                val outcome = ExactAlarmScheduler.schedule(context, triggerAtMillis, pendingIntent)
                NativeLogger.log(context, "PrayerFocus: watchdog scheduled (attempt=$attempt prayer=$prayerName at=$triggerAtMillis exact=${outcome.exact} method=${outcome.method})")
            } catch (e: Exception) {
                NativeLogger.log(context, "PrayerFocus: failed to schedule watchdog (attempt=$attempt): ${e.message}")
            }
        }
    }

    /**
     * Watchdog: verifies a pending overlay's window is actually alive and
     * re-shows it immediately when it is not — the user asked for this
     * instead of a fix that only works when he opens the app. Runs from
     * the watchdog alarms (+2 / +10 min after arming, attempt 1/2) and
     * from ScreenUnlockReceiver on screen-on (attempt 0). Never wakes the
     * screen: a re-show just re-adds the window with show-when-locked flag.
     */
    fun watchdogCheck(context: Context, attempt: Int = 0) {
        val pending = peekPendingOverlay(context)
        if (pending == null) {
            if (attempt > 0) {
                NativeLogger.log(context, "PrayerFocusOverlay event=watchdog_checked attempt=$attempt outcome=no_pending_overlay")
            }
            return
        }
        val screenInteractive = isScreenInteractive(context)
        val keyguardLocked = isKeyguardLocked(context)
        // Resolved already (prayed while the window was up): drop the record.
        if (alreadyLoggedDay(context, pending.prayerName) != null) {
            clearPendingOverlay(context)
            NativeLogger.log(
                context,
                PrayerFocusOverlayDiagnostics.watchdogChecked(pending.prayerName, pending.alarmId, attempt, true, screenInteractive, keyguardLocked, "already_prayed_clearing"),
            )
            return
        }
        // Overlay permission revoked after arming: re-showing is impossible,
        // say so instead of silently failing.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
            !android.provider.Settings.canDrawOverlays(context)) {
            NativeLogger.log(
                context,
                PrayerFocusOverlayDiagnostics.watchdogChecked(pending.prayerName, pending.alarmId, attempt, false, screenInteractive, keyguardLocked, "overlay_permission_missing"),
            )
            return
        }
        // Case 33: still locked — stay armed, show on USER_PRESENT.
        // (ScreenUnlockReceiver calls watchdogCheck on unlock; the
        // SCREEN_ON call while locked lands here and does nothing.)
        // No-wake-locked, unconditionally: even a window dropped
        // while locked is NOT re-added over the lock screen; the
        // record stays armed for USER_PRESENT.
        if (keyguardLocked) {
            NativeLogger.log(
                context,
                PrayerFocusOverlayDiagnostics.watchdogChecked(pending.prayerName, pending.alarmId, attempt, false, screenInteractive, keyguardLocked, "awaiting_unlock"),
            )
            return
        }
        val windowAttached = visualsView?.isAttachedToWindow == true &&
            controlsView?.isAttachedToWindow == true
        if (windowAttached) {
            NativeLogger.log(
                context,
                PrayerFocusOverlayDiagnostics.watchdogChecked(pending.prayerName, pending.alarmId, attempt, true, screenInteractive, keyguardLocked, "alive"),
            )
            return
        }
        // The window is gone (OEM dropped it, or the process died): say so,
        // then bring it back now — no app-open needed. The re-show does not
        // schedule new watchdog alarms: the +10 min alarm already covers it.
        NativeLogger.log(
            context,
            PrayerFocusOverlayDiagnostics.watchdogReshow(pending.prayerName, pending.alarmId, attempt, "window_not_attached"),
        )
        try {
            if (pending.kind == "pre_adhan") {
                showPreAdhan(context, pending.prayerName, pending.alarmId, pending.minutesBefore, preserveArmedMs = pending.armedMs, scheduleWatchdogAlarms = false)
            } else {
                show(context, pending.prayerName, pending.alarmId, bypassDebounce = true, preserveArmedMs = pending.armedMs, scheduleWatchdogAlarms = false)
            }
        } catch (e: Exception) {
            NativeLogger.log(context, "PrayerFocusOverlay Watchdog reshow ERROR: ${e.javaClass.simpleName}: ${e.message}")
        }
    }

    // ─── Dismiss ──────────────────────────────────────────────────────────────

    fun isShowing(): Boolean =
        visualsView?.isAttachedToWindow == true || controlsView?.isAttachedToWindow == true

    fun dismiss(
        context: Context,
        releaseQueuedAyah: Boolean = true,
        reason: String = if (releaseQueuedAyah) "closed" else "replacement",
    ) {
        if (Looper.myLooper() != Looper.getMainLooper()) {
            Handler(Looper.getMainLooper()).post { dismiss(context, releaseQueuedAyah, reason) }
            return
        }
        val wasShowing = isShowing()
        val wm = context.getSystemService(Context.WINDOW_SERVICE) as? WindowManager
        if (wm == null) {
            NativeLogger.logEvent(
                context, "salati_dismiss_failed",
                mapOf("reason" to reason, "wasShowing" to wasShowing, "failure" to "window_manager_unavailable"),
            )
            return
        }
        var removed = 0
        visualsView?.let {
            try { wm.removeView(it); removed++ } catch (e: Exception) { NativeLogger.logFailure(context, "salati_remove_visuals_failed", e) }
            visualsView = null
        }
        controlsView?.let {
            try { wm.removeView(it); removed++ } catch (e: Exception) { NativeLogger.logFailure(context, "salati_remove_controls_failed", e) }
            controlsView = null
        }
        NativeLogger.logEvent(
            context, "salati_dismissed",
            mapOf("reason" to reason, "wasShowing" to wasShowing, "windowsRemoved" to removed, "releaseQueuedAyah" to releaseQueuedAyah),
        )
        liveTimer?.cancel()
        liveTimer = null
        // Cases 29/30: no parking queue — closing صلاتي only
        // restores the ayah scrim. Internal replacement dismisses
        // (show()/achievement about to put a new window up) must NOT
        // restore it yet; the new window re-raises the ayah above
        // itself with the scrim still transparent.
        if (releaseQueuedAyah) OverlayCoordinator.onSalatiClosed(context)
    }

    fun cancelSnooze(context: Context) {
        snoozeRunnable?.let { snoozeHandler?.removeCallbacks(it) }
        snoozeHandler = null
        snoozeRunnable = null
        try {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            val intent = Intent(context, AlarmReceiver::class.java)
            val pendingIntent = PendingIntent.getBroadcast(
                context,
                8888,
                intent,
                PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
            )
            val outcome = when {
                alarmManager == null -> "alarm_manager_unavailable"
                pendingIntent == null -> "not_found"
                else -> {
                    alarmManager.cancel(pendingIntent)
                    pendingIntent.cancel()
                    "cancelled"
                }
            }
            NativeLogger.logEvent(context, "salati_snooze_cancelled", mapOf("reason" to "cancel_snooze", "outcome" to outcome))
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "salati_snooze_cancel_failed", e)
        }
        // A cancelled snooze must never come back after a reboot either.
        clearPersistedSnooze(context)
    }

    /**
     * Cancels the pending snooze only when it belongs to the prayer being
     * shown. A different prayer's overlay must never kill a pending snooze:
     * when the snooze fires, AlarmReceiver calls show() for that same
     * prayer, which clears it here — that is the "fired" case.
     */
    private fun cancelSnoozeIfSamePrayer(context: Context, prayerName: String) {
        val snoozedPrayer = getPersistedSnoozePrayerName(context)
        if (snoozedPrayer != null && snoozedPrayer != prayerName) {
            NativeLogger.log(context, "PrayerFocus: keeping pending snooze for $snoozedPrayer while showing $prayerName")
            return
        }
        cancelSnooze(context)
    }

    // ─── Pre-Adhan Reminder Overlay ───────────────────────────────────────────

    fun showPreAdhan(context: Context, prayerName: String, alarmId: Int, minutesBefore: Int, preserveArmedMs: Long = 0L, scheduleWatchdogAlarms: Boolean = true) {
        OverlayCoordinator.onSalatiShowing(context)
        // P3-6: re-check the feature flag on every show, including the
        // safety-net consume path (ScreenUnlockReceiver): the user may have
        // disabled صلاتي or set pre-adhan minutes to 0 between arming and
        // unlocking, and a stale overlay must not pop up anyway.
        val featurePrefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        if (!featurePrefs.getBoolean("flutter.prayer_focus_enabled", false)) {
            NativeLogger.log(
                context,
                PrayerFocusOverlayDiagnostics.showSkipped(
                    "pre_adhan", "feature_disabled", prayerName, alarmId, false,
                ),
            )
            return
        }
        val currentMinutes = when (val v = featurePrefs.all["flutter.pre_adhan_reminder_minutes"]) {
            is Long -> v.toInt()
            is Int -> v
            else -> 0
        }
        if (currentMinutes <= 0) {
            NativeLogger.log(
                context,
                PrayerFocusOverlayDiagnostics.showSkipped(
                    "pre_adhan", "pre_adhan_reminder_disabled", prayerName, alarmId, false,
                ),
            )
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
            !android.provider.Settings.canDrawOverlays(context)) {
            NativeLogger.log(
                context,
                PrayerFocusOverlayDiagnostics.showSkipped(
                    "pre_adhan", "overlay_permission_missing", prayerName, alarmId, false,
                ),
            )
            return
        }
        // A pre-adhan prompt expires at its own prayer time: a watchdog
        // re-show after the adhan must not pop up late.
        run {
            val now = System.currentTimeMillis()
            val armedForExpiry = if (preserveArmedMs > 0L) preserveArmedMs else now
            val expiry = pendingExpiryMs(context, "pre_adhan", prayerName, armedForExpiry)
            if (expiry != null && now >= expiry) {
                NativeLogger.log(context, "PrayerFocus: pre-adhan $prayerName expired at prayer time (expiry=$expiry now=$now) — not showing")
                if (featurePrefs.getString(PENDING_OVERLAY_PRAYER_KEY, null) == prayerName) {
                    clearPendingOverlay(context)
                }
                return
            }
        }

        // Arm the watchdog record always (never wake the screen): the
        // window is still added below; this record is the safety net that
        // the watchdog verifies (and ScreenUnlockReceiver checks on
        // screen-on). It is NOT cleared when the window goes up — it lives
        // until the prayer is resolved, so a dropped window can be
        // re-shown (see the header comment above).
        val preAdhanArmedAt = armPendingOverlay(context, "pre_adhan", prayerName, alarmId, minutesBefore, if (preserveArmedMs > 0L) preserveArmedMs else System.currentTimeMillis())
        if (preAdhanArmedAt != 0L && scheduleWatchdogAlarms) scheduleWatchdog(context, prayerName, alarmId)
        // Case 33: locked — stay armed, show on USER_PRESENT.
        if (isKeyguardLocked(context)) {
            NativeLogger.log(context, "PrayerFocus: pre-adhan overlay armed while locked (prayer=$prayerName) — will show on unlock")
            return
        }
        Handler(Looper.getMainLooper()).post {
            try {
                dismiss(context, releaseQueuedAyah = false)
                val wm = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
                val dm = context.resources.displayMetrics
                val palette = resolvePalette(context)
                val goldColor = palette.accent
                val subColor  = palette.mutedText
                val backdropBg = palette.backdrop

                // ── 1. Visuals View (Full-Screen, Touch-Passthrough) ──────────────────────────
                val visualsLayout = android.widget.FrameLayout(context).apply {
                    setBackgroundColor(backdropBg)
                }

                val centerContent = android.widget.LinearLayout(context).apply {
                    orientation = android.widget.LinearLayout.VERTICAL
                    gravity = Gravity.CENTER_HORIZONTAL
                    setPadding(dpToPx(dm, 24), dpToPx(dm, 32), dpToPx(dm, 24), dpToPx(dm, 20))
                }

                val imgName = when (prayerName) {
                    "الفجر"   -> "ic_fajr"
                    "الظهر"   -> "ic_dhuhr"
                    "الجمعة" -> "ic_jumuah_prayer"
                    "العصر"   -> "ic_asr"
                    "المغرب" -> "ic_maghrib"
                    "العشاء" -> "ic_isha"
                    else     -> "ic_fajr"
                }
                val iconView = android.widget.ImageView(context).apply {
                    try {
                        val id = context.resources.getIdentifier(imgName, "drawable", context.packageName)
                        if (id != 0) setImageResource(id)
                    } catch (_: Exception) {}
                    val sz = dpToPx(dm, 92)
                    layoutParams = android.widget.LinearLayout.LayoutParams(sz, sz).apply {
                        gravity = Gravity.CENTER
                        bottomMargin = dpToPx(dm, 14)
                    }
                }

                val subtitleView = android.widget.TextView(context).apply {
                    text = "تنبيه قبل الأذان"
                    textSize = 14f; gravity = Gravity.CENTER
                    setTextColor(subColor)
                    setPadding(0, 0, 0, dpToPx(dm, 4))
                }

                val prayerNameView = android.widget.TextView(context).apply {
                    text = "صلاة $prayerName"
                    textSize = 28f; gravity = Gravity.CENTER
                    setTextColor(goldColor)
                    typeface = android.graphics.Typeface.DEFAULT_BOLD
                    setPadding(0, 0, 0, dpToPx(dm, 8))
                }

                val timeView = android.widget.TextView(context).apply {
                    text = "باقي $minutesBefore دقيقة على موعد الأذان"
                    textSize = 16f; gravity = Gravity.CENTER
                    setTextColor(palette.text)
                    typeface = android.graphics.Typeface.DEFAULT_BOLD
                    setPadding(0, 0, 0, dpToPx(dm, 10))
                }

                centerContent.addView(iconView)
                centerContent.addView(subtitleView)
                centerContent.addView(prayerNameView)
                centerContent.addView(timeView)

                val centerParams = android.widget.FrameLayout.LayoutParams(
                    android.widget.FrameLayout.LayoutParams.MATCH_PARENT,
                    android.widget.FrameLayout.LayoutParams.WRAP_CONTENT
                ).apply {
                    gravity = Gravity.CENTER
                }
                visualsLayout.addView(centerContent, centerParams)

                // ── 2. Controls View (Bottom, Intercepts Touches) ──────────────────────────────
                val controlsLayout = android.widget.LinearLayout(context).apply {
                    orientation = android.widget.LinearLayout.VERTICAL
                    gravity = Gravity.CENTER_HORIZONTAL
                    setBackgroundColor(Color.TRANSPARENT)
                    setPadding(dpToPx(dm, 20), 0, dpToPx(dm, 20), dpToPx(dm, 36))
                }

                val dismissBtn = buildFullWidthButton(
                    context, "تم — جزاك الله خيراً", METALLIC_PRIMARY_BG, METALLIC_ON_GOLD, 16f, 0, 26f
                )
                dismissBtn.setOnClickListener {
                    // User explicitly closed the pre-adhan overlay: the
                    // prayer is NOT resolved, but he asked it gone — clear
                    // the record so the watchdog does not bring it back.
                    clearPendingOverlay(context)
                    dismiss(context)
                }
                controlsLayout.addView(dismissBtn)

                val lType = overlayLayerType()

                // NO screen wake: the overlay must never turn the screen on
                // (the phone may be in a pocket). With show-when-locked flag
                // the window is added while the screen is off and waits until
                // the user turns the screen on himself; the pending-overlay
                // record (see armPendingOverlay) is the safety net if this
                // window is dropped.
                val visFlags = WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                        WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS

                val visParams = WindowManager.LayoutParams(
                    WindowManager.LayoutParams.MATCH_PARENT,
                    WindowManager.LayoutParams.MATCH_PARENT,
                    lType, visFlags, PixelFormat.TRANSLUCENT
                ).apply {
                    gravity = Gravity.FILL
                }

                wm.addView(visualsLayout, visParams)
                visualsView = visualsLayout

                val ctrlFlags = WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE

                val ctrlParams = WindowManager.LayoutParams(
                    WindowManager.LayoutParams.MATCH_PARENT,
                    WindowManager.LayoutParams.WRAP_CONTENT,
                    lType, ctrlFlags, PixelFormat.TRANSLUCENT
                ).apply {
                    gravity = Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL
                }

                wm.addView(controlsLayout, ctrlParams)
                controlsView = controlsLayout
                // Cases 29/30: ayah stays above صلاتي, scrim transparent.
                OverlayCoordinator.onSalatiWindowAdded(context)

                // The window is up, but the record STAYS: it lives until the
                // prayer is resolved, so the watchdog can re-show the window
                // if the OEM drops it (2026-12-05 Fajr). Clearing it here
                // was the bug — nothing was left to bring the overlay back.

                val powerManager = context.getSystemService(Context.POWER_SERVICE) as? android.os.PowerManager
                val keyguardManager = context.getSystemService(Context.KEYGUARD_SERVICE) as? android.app.KeyguardManager
                NativeLogger.log(
                    context,
                    PrayerFocusOverlayDiagnostics.windowManagerAddViewReturned(
                        "pre_adhan", prayerName, alarmId, false,
                        powerManager?.isInteractive ?: false,
                        keyguardManager?.isKeyguardLocked ?: false,
                    ) + " minutesBefore=$minutesBefore themePalette=${palette.label}",
                )
            } catch (e: Exception) {
                
                NativeLogger.log(context, "PreAdhan overlay ERROR: ${e.javaClass.simpleName}: ${e.message}")
                // P3-3: a partial addView (visuals up, controls failed) must
                // not leave the dark backdrop stuck with no buttons and no
                // auto-dismiss — tear the window down first, then re-arm.
                dismiss(context)
                // The window never appeared: keep the safety net armed (with
                // the original timestamp, so the 60-minute expiry still
                // applies) if the screen is still off.
                if (preAdhanArmedAt != 0L) {
                    armPendingOverlay(context, "pre_adhan", prayerName, alarmId, minutesBefore, preAdhanArmedAt)
                }
            }
        }
    }

    // ─── Show Main Overlay ────────────────────────────────────────────────────

    fun show(context: Context, prayerName: String, alarmId: Int, isPreview: Boolean = false, bypassDebounce: Boolean = false, preserveArmedMs: Long = 0L, scheduleWatchdogAlarms: Boolean = true) {
        if (!isPreview) OverlayCoordinator.onSalatiShowing(context)
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        if (!isPreview && !prefs.getBoolean("flutter.prayer_focus_enabled", false)) {
            NativeLogger.log(
                context,
                PrayerFocusOverlayDiagnostics.showSkipped(
                    "prayer_focus", "feature_disabled", prayerName, alarmId, isPreview,
                ),
            )
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
            !android.provider.Settings.canDrawOverlays(context)) {
            NativeLogger.log(
                context,
                PrayerFocusOverlayDiagnostics.showSkipped(
                    "prayer_focus", "overlay_permission_missing", prayerName, alarmId, isPreview,
                ),
            )
            return
        }

        val now = System.currentTimeMillis()
        // Previous prayer expires at the next prayer time: a snooze
        // return or watchdog re-show for Maghrib after Isha is dropped.
        if (!isPreview) {
            val armedForExpiry = if (preserveArmedMs > 0L) preserveArmedMs else now
            val expiry = pendingExpiryMs(context, "prayer_focus", prayerName, armedForExpiry)
            if (expiry != null && now >= expiry) {
                NativeLogger.log(context, "PrayerFocus: $prayerName expired at next prayer (expiry=$expiry now=$now) — not showing")
                if (prefs.getString(PENDING_OVERLAY_PRAYER_KEY, null) == prayerName) {
                    clearPendingOverlay(context)
                }
                return
            }
        }
        // P1-5: the safety-net path (ScreenUnlockReceiver / watchdog) must
        // never be eaten by this debounce. The pending record is now kept
        // until the prayer is resolved, so a debounced return no longer
        // loses the overlay — but bypassing keeps the re-show immediate
        // instead of waiting for the next watchdog pass.
        // Normal alarm/preview paths keep the 1.5s duplicate guard.
        if (!bypassDebounce && !isPreview && prayerName == lastShownPrayer && (now - lastShowTimestamp) < 1500L) {
            NativeLogger.log(context, "PrayerFocusOverlay duplicate show debounced for $prayerName")
            return
        }
        lastShowTimestamp = now
        lastShownPrayer = prayerName

        // Only a snooze for THIS prayer is cleared by showing it; a pending
        // snooze for a different prayer must survive this overlay.
        cancelSnoozeIfSamePrayer(context, prayerName)

        if (!isPreview) {
            val loggedDay = alreadyLoggedDay(context, prayerName)
            if (loggedDay != null) {
                NativeLogger.log(context, "PrayerFocus: $prayerName already prayed for $loggedDay, aborting show.")
                return
            }
        }

        // Arm the watchdog record always (never wake the screen): the
        // window is still added below; this record is what the watchdog
        // verifies and what ScreenUnlockReceiver checks on screen-on. It is
        // NOT cleared when the window goes up — it lives until the prayer
        // is resolved. Previews are never armed — the user is looking at
        // the screen.
        val showArmedAt = if (isPreview) 0L else armPendingOverlay(context, "prayer_focus", prayerName, alarmId, 0, if (preserveArmedMs > 0L) preserveArmedMs else System.currentTimeMillis())
        if (!isPreview && showArmedAt != 0L && scheduleWatchdogAlarms) scheduleWatchdog(context, prayerName, alarmId)
        // Case 33: locked — صلاتي stays armed and shows on
        // USER_PRESENT; the adhan sound plays immediately regardless
        // (AlarmReceiver starts it independently of this overlay).
        if (!isPreview && isKeyguardLocked(context)) {
            NativeLogger.log(context, "PrayerFocus: overlay armed while locked (prayer=$prayerName id=$alarmId) — will show on unlock, adhan sound unaffected")
            return
        }

        Handler(Looper.getMainLooper()).post {
            try {
                dismiss(context, releaseQueuedAyah = false)
                val wm = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
                val dm = context.resources.displayMetrics
                val palette = resolvePalette(context)
                val goldColor  = palette.accent
                val subColor   = palette.mutedText
                val backdropBg = palette.backdrop // Full screen themed tint

                // ── 1. Visuals View (Full-Screen, Touch-Passthrough) ──────────────────────────
                val visualsLayout = android.widget.FrameLayout(context).apply {
                    setBackgroundColor(backdropBg)
                }

                val centerContent = android.widget.LinearLayout(context).apply {
                    orientation = android.widget.LinearLayout.VERTICAL
                    gravity = Gravity.CENTER_HORIZONTAL
                    setPadding(dpToPx(dm, 24), dpToPx(dm, 20), dpToPx(dm, 24), dpToPx(dm, 20))
                }

                val imageName = when {
                    alarmId == 100 || alarmId == 110 || alarmId == 3000 || alarmId == 5000 -> "ic_fajr"
                    alarmId == 101 || alarmId == 3001 || alarmId == 5001 ->
                        if (Calendar.getInstance().get(Calendar.DAY_OF_WEEK) == Calendar.FRIDAY) "ic_jumuah_prayer" else "ic_dhuhr"
                    alarmId == 102 || alarmId == 3002 || alarmId == 5002 -> "ic_asr"
                    alarmId == 103 || alarmId == 3003 || alarmId == 5003 -> "ic_maghrib"
                    alarmId == 104 || alarmId == 3004 || alarmId == 5004 -> "ic_isha"
                    prayerName == "الفجر" -> "ic_fajr"
                    prayerName == "الظهر" -> "ic_dhuhr"
                    prayerName == "الجمعة" -> "ic_jumuah_prayer"
                    prayerName == "العصر" -> "ic_asr"
                    prayerName == "المغرب" -> "ic_maghrib"
                    prayerName == "العشاء" -> "ic_isha"
                    else -> "logo"
                }

                val iconView = android.widget.ImageView(context).apply {
                    try {
                        val resId = context.resources.getIdentifier(imageName, "drawable", context.packageName)
                        if (resId != 0) setImageResource(resId)
                    } catch (_: Exception) {}
                    val size = dpToPx(dm, 96)
                    layoutParams = android.widget.LinearLayout.LayoutParams(size, size).apply {
                        gravity = Gravity.CENTER
                        bottomMargin = dpToPx(dm, 10)
                    }
                }

                val subtitleView = android.widget.TextView(context).apply {
                    text = "حان وقت الصلاة"
                    textSize = 14f; gravity = Gravity.CENTER
                    setTextColor(subColor)
                    setPadding(0, dpToPx(dm, 4), 0, dpToPx(dm, 2))
                }

                val prayerNameView = android.widget.TextView(context).apply {
                    text = "صلاة $prayerName"
                    textSize = 28f; gravity = Gravity.CENTER
                    setTextColor(goldColor)
                    typeface = android.graphics.Typeface.DEFAULT_BOLD
                    setPadding(0, 0, 0, dpToPx(dm, 6))
                }

                val prayerStreak = recalculateTrueStreak(context)
                val streakContainer = android.widget.LinearLayout(context).apply {
                    orientation = android.widget.LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER
                    background = android.graphics.drawable.GradientDrawable().apply {
                        setColor(palette.streakChipBg)
                        cornerRadius = 14f * dm.density
                    }
                    setPadding(dpToPx(dm, 16), dpToPx(dm, 6), dpToPx(dm, 16), dpToPx(dm, 6))
                    layoutParams = android.widget.LinearLayout.LayoutParams(
                        android.widget.LinearLayout.LayoutParams.WRAP_CONTENT,
                        android.widget.LinearLayout.LayoutParams.WRAP_CONTENT
                    ).apply {
                        bottomMargin = dpToPx(dm, 16)
                    }
                }

                val streakView = android.widget.TextView(context).apply {
                    text = if (prayerStreak > 0) "🔥 $prayerStreak صلاة متتالية" else "ابدأ سلسلة الصلاة اليوم"
                    textSize = 14f; gravity = Gravity.CENTER
                    setTextColor(if (prayerStreak > 0) 0xFFFFA000.toInt() else goldColor)
                    typeface = android.graphics.Typeface.DEFAULT_BOLD
                }
                streakContainer.addView(streakView)

                // ── Live Countdown & Progress Bar ──────────────────────────────────────────
                val timerContainer = android.widget.LinearLayout(context).apply {
                    orientation = android.widget.LinearLayout.VERTICAL
                    setPadding(dpToPx(dm, 16), dpToPx(dm, 12), dpToPx(dm, 16), dpToPx(dm, 14))
                    background = android.graphics.drawable.GradientDrawable().apply {
                        setColor(palette.timerBg)
                        cornerRadius = 16f * dm.density
                    }
                    layoutParams = android.widget.LinearLayout.LayoutParams(
                        android.widget.LinearLayout.LayoutParams.MATCH_PARENT,
                        android.widget.LinearLayout.LayoutParams.WRAP_CONTENT
                    ).apply {
                        bottomMargin = dpToPx(dm, 10)
                    }
                }

                val countdownView = android.widget.TextView(context).apply {
                    text = "جاري حساب الوقت..."
                    textSize = 14f; gravity = Gravity.CENTER
                    setTextColor(goldColor)
                    typeface = android.graphics.Typeface.DEFAULT_BOLD
                    setPadding(0, 0, 0, dpToPx(dm, 8))
                }

                val progressBar = android.widget.ProgressBar(context, null, android.R.attr.progressBarStyleHorizontal).apply {
                    isIndeterminate = false
                    progress = 0
                    max = 100
                    val h = dpToPx(dm, 8)
                    layoutParams = android.widget.LinearLayout.LayoutParams(
                        android.widget.LinearLayout.LayoutParams.MATCH_PARENT, h
                    )
                    val bgDrawable = android.graphics.drawable.GradientDrawable().apply {
                        setColor(palette.progressTrack)
                        cornerRadius = 8f * dm.density
                    }
                    val progressDrawable = android.graphics.drawable.GradientDrawable().apply {
                        setColor(goldColor)
                        cornerRadius = 8f * dm.density
                    }
                    val clipProgress = android.graphics.drawable.ClipDrawable(
                        progressDrawable, Gravity.START, android.graphics.drawable.ClipDrawable.HORIZONTAL
                    )
                    val layers = android.graphics.drawable.LayerDrawable(arrayOf(bgDrawable, clipProgress)).apply {
                        setId(0, android.R.id.background)
                        setId(1, android.R.id.progress)
                    }
                    this.progressDrawable = layers
                }

                timerContainer.addView(countdownView)
                timerContainer.addView(progressBar)

                centerContent.addView(iconView)
                centerContent.addView(subtitleView)
                centerContent.addView(prayerNameView)
                centerContent.addView(streakContainer)
                centerContent.addView(timerContainer)

                val centerParams = android.widget.FrameLayout.LayoutParams(
                    android.widget.FrameLayout.LayoutParams.MATCH_PARENT,
                    android.widget.FrameLayout.LayoutParams.WRAP_CONTENT
                ).apply {
                    gravity = Gravity.CENTER
                    setMargins(dpToPx(dm, 20), 0, dpToPx(dm, 20), dpToPx(dm, 70))
                }
                visualsLayout.addView(centerContent, centerParams)

                // ── Precise Live Countdown Calculation ──────────────────────────────────────
                val prayerWindow = calculatePrayerWindow(context, prayerName)
                val totalDuration = (prayerWindow.targetEpoch - prayerWindow.startEpoch).coerceAtLeast(1L)

                liveTimer?.cancel()
                val timeRemaining = prayerWindow.targetEpoch - System.currentTimeMillis()
                if (timeRemaining > 0) {
                    liveTimer = object : CountDownTimer(timeRemaining, 1000L) {
                        override fun onTick(millisUntilFinished: Long) {
                            val hrs = millisUntilFinished / (3600 * 1000L)
                            val mins = (millisUntilFinished % (3600 * 1000L)) / (60 * 1000L)
                            val secs = (millisUntilFinished % (60 * 1000L)) / 1000L

                            countdownView.text = "متبقي على صلاة ${prayerWindow.nextName}: ${hrs}س ${mins}د ${secs}ث"

                            val elapsed = (System.currentTimeMillis() - prayerWindow.startEpoch).coerceIn(0L, totalDuration)
                            val percent = ((elapsed.toDouble() / totalDuration) * 100).toInt().coerceIn(0, 100)
                            progressBar.progress = percent
                        }

                        override fun onFinish() {
                            countdownView.text = "حان وقت صلاة ${prayerWindow.nextName}"
                            progressBar.progress = 100
                        }
                    }.start()
                } else {
                    countdownView.text = "حان وقت صلاة ${prayerWindow.nextName}"
                    progressBar.progress = 100
                }

                // ── 2. Controls View (Bottom, Intercepts Touches) ──────────────────────────────
                val controlsLayout = android.widget.LinearLayout(context).apply {
                    orientation = android.widget.LinearLayout.VERTICAL
                    gravity = Gravity.CENTER_HORIZONTAL
                    setBackgroundColor(Color.TRANSPARENT)
                    setPadding(dpToPx(dm, 20), 0, dpToPx(dm, 20), dpToPx(dm, 32))
                }

                val prayedButton = buildFullWidthButton(
                    context, "صليتُ والله ✓ (10)", METALLIC_PRIMARY_BG, METALLIC_ON_GOLD, 17f, dpToPx(dm, 12), 26f
                )
                prayedButton.isEnabled = false
                prayedButton.alpha = 0.7f

                val snoozeMins = try {
                    val bits = prefs.getLong("flutter.focus_snooze_duration", -1L)
                    if (bits != -1L) bits.toInt().coerceIn(1, 60) else prefs.getInt("flutter.focus_snooze_duration", 5).coerceIn(1, 60)
                } catch (_: Exception) { 5 }

                val snoozeButton = buildFullWidthButton(
                    context, "ذكرني بعد $snoozeMins دقائق (5)",
                    SECONDARY_DARK_BG, SECONDARY_BRIGHT_GOLD, 14f, 0, 26f
                )
                snoozeButton.isEnabled = false
                snoozeButton.alpha = 0.85f

                val countdownHandler = Handler(Looper.getMainLooper())
                var prayedSecondsLeft = 10
                val countdownRunnable = object : Runnable {
                    override fun run() {
                        prayedSecondsLeft--
                        if (prayedSecondsLeft <= 0) {
                            prayedButton.text = "صليتُ والله ✓"
                            prayedButton.isEnabled = true
                            prayedButton.alpha = 1.0f
                        } else {
                            prayedButton.text = "صليتُ والله ✓ ($prayedSecondsLeft)"
                            countdownHandler.postDelayed(this, 1000L)
                        }
                    }
                }
                countdownHandler.postDelayed(countdownRunnable, 1000L)

                var snoozeSecondsLeft = 5
                val snoozeCountdownRunnable = object : Runnable {
                    override fun run() {
                        snoozeSecondsLeft--
                        if (snoozeSecondsLeft <= 0) {
                            snoozeButton.text = "ذكرني بعد $snoozeMins دقائق"
                            snoozeButton.isEnabled = true
                            snoozeButton.alpha = 1.0f
                        } else {
                            snoozeButton.text = "ذكرني بعد $snoozeMins دقائق ($snoozeSecondsLeft)"
                            countdownHandler.postDelayed(this, 1000L)
                        }
                    }
                }
                countdownHandler.postDelayed(snoozeCountdownRunnable, 1000L)

                snoozeButton.setOnClickListener {
                    countdownHandler.removeCallbacks(countdownRunnable)
                    countdownHandler.removeCallbacks(snoozeCountdownRunnable)
                    if (isPreview) {
                        dismiss(context)
                    } else {
                        onSnooze(context, prayerName, alarmId, snoozeMins)
                    }
                }

                prayedButton.setOnClickListener {
                    countdownHandler.removeCallbacks(countdownRunnable)
                    countdownHandler.removeCallbacks(snoozeCountdownRunnable)
                    showConfirmationButtons(context, controlsLayout, prayedButton, snoozeButton, prayerName, alarmId,
                        palette, isPreview)
                }

                controlsLayout.addView(prayedButton)
                controlsLayout.addView(snoozeButton)

                val lType = overlayLayerType()

                // NO screen wake: the overlay must never turn the screen on
                // (the phone may be in a pocket). With show-when-locked flag
                // the window is added while the screen is off and waits until
                // the user turns the screen on himself; the pending-overlay
                // record (see armPendingOverlay) is the safety net if this
                // window is dropped.
                val visFlags = WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                        WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS

                val visParams = WindowManager.LayoutParams(
                    WindowManager.LayoutParams.MATCH_PARENT,
                    WindowManager.LayoutParams.MATCH_PARENT,
                    lType, visFlags, PixelFormat.TRANSLUCENT
                ).apply {
                    gravity = Gravity.FILL
                }

                wm.addView(visualsLayout, visParams)
                visualsView = visualsLayout

                val ctrlFlags = WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE

                val ctrlParams = WindowManager.LayoutParams(
                    WindowManager.LayoutParams.MATCH_PARENT,
                    WindowManager.LayoutParams.WRAP_CONTENT,
                    lType, ctrlFlags, PixelFormat.TRANSLUCENT
                ).apply {
                    gravity = Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL
                }

                wm.addView(controlsLayout, ctrlParams)
                controlsView = controlsLayout
                // Cases 29/30: ayah stays above صلاتي, scrim transparent.
                OverlayCoordinator.onSalatiWindowAdded(context)

                // The window is up, but the record STAYS: it lives until the
                // prayer is resolved, so the watchdog can re-show the window
                // if the OEM drops it (2026-12-05 Fajr). Clearing it here
                // was the bug — nothing was left to bring the overlay back.
                // (Previews never armed one, so there is nothing to keep.)

                val powerManager = context.getSystemService(Context.POWER_SERVICE) as? android.os.PowerManager
                val keyguardManager = context.getSystemService(Context.KEYGUARD_SERVICE) as? android.app.KeyguardManager
                NativeLogger.log(
                    context,
                    PrayerFocusOverlayDiagnostics.windowManagerAddViewReturned(
                        "prayer_focus", prayerName, alarmId, isPreview,
                        powerManager?.isInteractive ?: false,
                        keyguardManager?.isKeyguardLocked ?: false,
                    ) + " themePalette=${palette.label}",
                )
            } catch (e: Exception) {
                
                NativeLogger.log(context, "PrayerFocusOverlay ERROR: ${e.javaClass.simpleName}: ${e.message}")
                // P3-3: a partial addView (visuals up, controls failed) must
                // not leave the dark backdrop stuck with no buttons and no
                // auto-dismiss — tear the window down first, then re-arm.
                dismiss(context)
                // The window never appeared: keep the safety net armed (with
                // the original timestamp, so the 60-minute expiry still
                // applies) if the screen is still off.
                if (showArmedAt != 0L) {
                    armPendingOverlay(context, "prayer_focus", prayerName, alarmId, 0, showArmedAt)
                }
            }
        }
    }

    private fun calculatePrayerWindow(context: Context, currentPrayerName: String): PrayerWindow {
        val now = System.currentTimeMillis()
        var start = now
        var target = now + 3 * 3600 * 1000L + 30 * 60 * 1000L
        var nextName = when (currentPrayerName) {
            "الفجر" -> "الظهر"
            "الظهر", "الجمعة" -> "العصر"
            "العصر" -> "المغرب"
            "المغرب" -> "العشاء"
            "العشاء" -> "الفجر"
            else -> "الصلاة القادمة"
        }

        try {
            val ptToday = NativePrayerManager.calculatePrayerTimes(context, Date(now))
            val ptTomorrow = NativePrayerManager.calculatePrayerTimes(context, Date(now + 86400000L))
            if (ptToday != null) {
                when (currentPrayerName) {
                    "الفجر" -> {
                        start = ptToday.fajr.time
                        target = ptToday.dhuhr.time
                        nextName = "الظهر"
                    }
                    "الظهر", "الجمعة" -> {
                        start = ptToday.dhuhr.time
                        target = ptToday.asr.time
                        nextName = "العصر"
                    }
                    "العصر" -> {
                        start = ptToday.asr.time
                        target = ptToday.maghrib.time
                        nextName = "المغرب"
                    }
                    "المغرب" -> {
                        start = ptToday.maghrib.time
                        target = ptToday.isha.time
                        nextName = "العشاء"
                    }
                    "العشاء" -> {
                        start = ptToday.isha.time
                        target = ptTomorrow?.fajr?.time ?: (ptToday.isha.time + 8 * 3600 * 1000L)
                        nextName = "الفجر"
                    }
                }
            }
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "salati_streak_overlay_failed", e)
        }

        if (target <= now) {
            target = now + 3600 * 1000L
        }

        return PrayerWindow(currentPrayerName, nextName, start, target)
    }

    data class PrayerWindow(
        val currentName: String,
        val nextName: String,
        val startEpoch: Long,
        val targetEpoch: Long
    )

    private fun showConfirmationButtons(
        context: Context,
        controlsLayout: android.widget.LinearLayout,
        prayedButton: android.widget.Button,
        snoozeButton: android.widget.Button,
        prayerName: String,
        alarmId: Int,
        palette: OverlayPalette,
        isPreview: Boolean
    ) {
        // Idempotent (Yousef 2026-12-23): a queued double-tap on
        // «صليتُ» ran this twice and stacked TWO «هل كانت في وقتها؟»
        // labels + button rows in the same controls layout.
        if (controlsLayout.findViewWithTag<View>("salati_confirm_row") != null) {
            NativeLogger.log(context, "PrayerFocusOverlay event=confirm_duplicate_ignored prayer=$prayerName")
            return
        }
        prayedButton.isEnabled = false
        snoozeButton.isEnabled = false
        prayedButton.visibility = View.GONE
        snoozeButton.visibility = View.GONE
        val dm = context.resources.displayMetrics

        val confirmLabel = android.widget.TextView(context).apply {
            tag = "salati_confirm_label"
            text = "هل كانت في وقتها؟"
            textSize = 15f; gravity = Gravity.CENTER
            setTextColor(palette.mutedText)
            setPadding(0, 0, 0, dpToPx(dm, 12))
        }

        val row = android.widget.LinearLayout(context).apply {
            tag = "salati_confirm_row"
            orientation = android.widget.LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(0, 0, 0, 0)
        }

        val onTimeBtn = buildHalfButton(context, "في وقتها ✓", 0xFF2E7D32.toInt(), Color.WHITE, 15f)
        val lateBtn   = buildHalfButton(context, "متأخراً  ⏳", 0xFFD84315.toInt(), Color.WHITE, 15f)

        val halfP1 = android.widget.LinearLayout.LayoutParams(0, android.widget.LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
            .apply { setMargins(0, 0, dpToPx(dm, 6), 0) }
        val halfP2 = android.widget.LinearLayout.LayoutParams(0, android.widget.LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
            .apply { setMargins(dpToPx(dm, 6), 0, 0, 0) }

        onTimeBtn.layoutParams = halfP1
        lateBtn.layoutParams   = halfP2

        onTimeBtn.setOnClickListener { onPrayed(context, prayerName, alarmId, isOnTime = true, palette = palette, isPreview = isPreview) }
        lateBtn.setOnClickListener   { onPrayed(context, prayerName, alarmId, isOnTime = false, palette = palette, isPreview = isPreview) }

        row.addView(onTimeBtn)
        row.addView(lateBtn)

        val prayedIndex = controlsLayout.indexOfChild(prayedButton)
        controlsLayout.addView(confirmLabel, prayedIndex + 1)
        controlsLayout.addView(row, prayedIndex + 2)
    }

    private fun onPrayed(
        context: Context,
        prayerName: String,
        alarmId: Int,
        isOnTime: Boolean,
        palette: OverlayPalette,
        isPreview: Boolean
    ) {
        cancelSnooze(context)
        // Resolution: the prayer is prayed — the pending-overlay record
        // (and the watchdog with it) is done. The watchdog's already-logged
        // check would clear it anyway once the log below is saved; clearing
        // here is explicit and immediate.
        if (!isPreview) clearPendingOverlay(context)

        // Cancel this prayer's adhan + pre-adhan + iqama notifications
        if (!isPreview) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
            // IDs cancelled here are passed to the group cleanup as
            // "dismissed": only an ID whose cancel actually succeeded is
            // added, so a stale active-notifications snapshot cannot keep
            // the summary alive — and a failed cancel never hides a live
            // child from the count.
            val dismissedIds = mutableSetOf<Int>()
            fun cancelAndTrack(id: Int) {
                try {
                    nm.cancel(id)
                    dismissedIds.add(id)
                } catch (e: Exception) {
                    NativeLogger.log(context, "onPrayed: cancel failed for $id; errorType=${e.javaClass.simpleName}")
                }
            }
            // alarmId is in 100-104 range for prayer adhans
            val prayerIndex = when (alarmId) {
                100, 110 -> 0  // Fajr
                101, 111 -> 1  // Dhuhr / Jumuah
                102, 112 -> 2  // Asr
                103, 113 -> 3  // Maghrib
                104, 114 -> 4  // Isha
                else -> -1
            }
            if (prayerIndex >= 0) {
                cancelAndTrack(100 + prayerIndex)            // Adhan
                cancelAndTrack(3000 + prayerIndex)           // Pre-adhan
                cancelAndTrack(5000 + prayerIndex)           // Iqama
                cancelAndTrack(1000 + prayerIndex)           // Alternate adhan IDs
                cancelAndTrack(110 + prayerIndex)            // Tomorrow's parallel adhan (110-114): the 110 overlay must cancel its own notification too
                NativeLogger.log(context, "onPrayed: cancelled notifications for prayerIndex=$prayerIndex (adhan=${100+prayerIndex}, altAdhan=${110+prayerIndex}, pre-adhan=${3000+prayerIndex}, iqama=${5000+prayerIndex})")
                if (prayerIndex == 4 && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    try {
                        val activeEntries = nm.activeNotifications
                            ?.map { sbn -> ActiveNotificationGroupEntry(sbn.id, sbn.notification.group) }
                            .orEmpty()
                        val stalePrayerIds =
                            NotificationGroupCleanupPolicy.prayerChildrenToClearAfterIsha(activeEntries)
                        stalePrayerIds.forEach { id -> cancelAndTrack(id) }
                        NativeLogger.log(
                            context,
                            "onPrayed: cleared ${stalePrayerIds.size} remaining prayer notifications after Isha",
                        )
                    } catch (e: Exception) {
                        NativeLogger.log(
                            context,
                            "onPrayed: stale prayer cleanup failed after Isha (${e.javaClass.simpleName})",
                        )
                    }
                }
            }
            // The group cleanup must run on every prayed path, not only when
            // the alarm maps to a known prayer: a future overlay path must
            // not be able to remove notifications and leave an empty group.
            NotificationDismissReceiver.cleanupEmptyGroupSummaries(
                context,
                dismissedNotificationIds = dismissedIds,
            )
        }

        val newStreak = if (!isPreview) {
            markPrayerInAccountability(context, prayerName)
            savePrayerLog(context, prayerName, if (isOnTime) "ontime" else "late")
            recalculateTrueStreak(context)
        } else {
            recalculateTrueStreak(context).coerceAtLeast(1)
        }
        NativeLogger.logEvent(
            context,
            "salati_prayer_recorded",
            mapOf(
                "prayer" to prayerName,
                "alarmId" to alarmId,
                "onTime" to isOnTime,
                "streak" to newStreak,
                "isPreview" to isPreview,
            ),
        )

        showAchievementScreen(context, prayerName, newStreak, palette)
    }

    private fun showAchievementScreen(
        context: Context,
        prayerName: String,
        streak: Int,
        palette: OverlayPalette
    ) {
        if (isKeyguardLocked(context)) {
            NativeLogger.log(context, "PrayerFocus: achievement window deferred while keyguard showing (prayer=$prayerName)")
            dismiss(context, releaseQueuedAyah = false)
            return
        }
        val wm = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager

        dismiss(context, releaseQueuedAyah = false)
        cancelSnooze(context)

        val dm = context.resources.displayMetrics
        val goldColor = palette.accent
        val backdropBg = palette.backdropStrong

        val root = android.widget.FrameLayout(context).apply {
            setBackgroundColor(backdropBg)
        }

        val card = android.widget.LinearLayout(context).apply {
            orientation = android.widget.LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            // Streak popup only: exact native GoldCard twin — metallic
            // frame + centre-top glow, same as the rest of the app.
            background = goldCardBackground(
                dm = dm,
                light = palette.label == "light",
                cornerRadiusDp = 28f,
            )
            setPadding(dpToPx(dm, 20), dpToPx(dm, 18), dpToPx(dm, 20), dpToPx(dm, 18))
        }

        val titleView = android.widget.TextView(context).apply {
            text = "الحمد لله!"
            textSize = 28f; gravity = Gravity.CENTER
            setTextColor(goldColor)
            typeface = android.graphics.Typeface.DEFAULT_BOLD
            setPadding(0, dpToPx(dm, 2), 0, dpToPx(dm, 2))
        }

        val descView = android.widget.TextView(context).apply {
            text = "أتممت صلاة $prayerName تقبل الله منا ومنكم صالح الأعمال"
            textSize = 14f; gravity = Gravity.CENTER
            setTextColor(palette.text)
            setPadding(0, 0, 0, dpToPx(dm, 16))
        }

        val streakCard = android.widget.LinearLayout(context).apply {
            orientation = android.widget.LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dpToPx(dm, 16), dpToPx(dm, 12), dpToPx(dm, 16), dpToPx(dm, 16))
            background = goldCardBackground(
                dm = dm,
                light = palette.label == "light",
                cornerRadiusDp = 18f,
                emphasized = true,
            )
        }

        val streakNum = android.widget.TextView(context).apply {
            text = "🔥 $streak"
            textSize = 38f; gravity = Gravity.CENTER
            setTextColor(0xFFFFA000.toInt())
            typeface = android.graphics.Typeface.DEFAULT_BOLD
        }

        val streakLabel = android.widget.TextView(context).apply {
            text = "صلوات متتالية دون انقطاع"
            textSize = 14f; gravity = Gravity.CENTER
            setTextColor(palette.text)
            setPadding(0, dpToPx(dm, 4), 0, 0)
        }

        streakCard.addView(streakNum)
        streakCard.addView(streakLabel)

        val streakCardParams = android.widget.LinearLayout.LayoutParams(
            android.widget.LinearLayout.LayoutParams.MATCH_PARENT,
            android.widget.LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply {
            bottomMargin = dpToPx(dm, 12)
        }
        streakCard.layoutParams = streakCardParams

        val continueBtn = buildFullWidthButton(
            context, "متابعة", METALLIC_PRIMARY_BG, METALLIC_ON_GOLD, 16f, 0, 26f
        )
        continueBtn.setOnClickListener { 
            cancelSnooze(context)
            dismiss(context) 
        }

        card.addView(titleView)
        card.addView(descView)
        card.addView(streakCard)
        card.addView(continueBtn)

        val cardParams = android.widget.FrameLayout.LayoutParams(
            android.widget.FrameLayout.LayoutParams.MATCH_PARENT,
            android.widget.FrameLayout.LayoutParams.WRAP_CONTENT
        ).apply {
            gravity = Gravity.CENTER
            setMargins(dpToPx(dm, 24), 0, dpToPx(dm, 24), 0)
        }
        root.addView(card, cardParams)
        
        val lType = overlayLayerType()
        
        val flags = WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or 
                    WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.MATCH_PARENT,
            lType, flags, PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.FILL
        }
        
        wm.addView(root, params)
        visualsView = root
        // Cases 29/30: ayah above the achievement window too.
        OverlayCoordinator.onSalatiWindowAdded(context)
    }

    private fun onSnooze(context: Context, prayerName: String, alarmId: Int, snoozeMinsParam: Int? = null) {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val snoozeMins = snoozeMinsParam ?: try {
            val raw = prefs.all["flutter.focus_snooze_duration"]
            when (raw) {
                is Long -> raw.toInt().coerceIn(1, 60)
                is Int -> raw.coerceIn(1, 60)
                is Double -> raw.toInt().coerceIn(1, 60)
                is String -> raw.toIntOrNull()?.coerceIn(1, 60) ?: 5
                else -> 5
            }
        } catch (_: Exception) { 5 }

        dismiss(context)
        cancelSnooze(context)
        // Resolution: snoozed — the pending record is done; the snooze
        // alarm re-arms a fresh one when it fires. Without this, the
        // watchdog would re-show the original overlay before the snooze.
        clearPendingOverlay(context)
        NativeLogger.log(context, "PrayerFocus: Snoozed $prayerName for $snoozeMins min")

        // 1. AlarmManager exact wakeup alarm (breaks through Doze mode & screen off)
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
        val intent = Intent(context, AlarmReceiver::class.java).apply {
            putExtra("is_snooze_overlay", true)
            putExtra("payload", "snooze_focus_overlay")
            putExtra("snooze_prayer_name", prayerName)
            putExtra("snooze_alarm_id", alarmId)
            putExtra("alarm_id", 8888)
        }
        val pendingIntent = PendingIntent.getBroadcast(
            context,
            8888,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val triggerAtMillis = System.currentTimeMillis() + (snoozeMins * 60 * 1000L)
        intent.putExtra("scheduled_epoch", triggerAtMillis)
        // Persist BEFORE scheduling so a reboot (or a process kill) inside
        // the window can still bring the overlay back: AlarmReceiver
        // .rescheduleAllAlarms rebuilds the alarm from these keys.
        persistSnooze(context, prayerName, alarmId, triggerAtMillis)

        var alarmScheduled = false
        if (alarmManager != null) {
            try {
                // Alarm-clock exactness wakes the device out of Doze
                // so the overlay is armed when it fires; it does NOT
                // turn the screen on. Without exact access the shared
                // writer still arms an inexact alarm (batched, but
                // survives sleep/process death) instead of dropping
                // to a Handler that dies with the process.
                val outcome = ExactAlarmScheduler.schedule(context, triggerAtMillis, pendingIntent)
                alarmScheduled = true
                NativeLogger.log(context, "PrayerFocus: snooze scheduled for $prayerName at $triggerAtMillis exact=${outcome.exact} method=${outcome.method}")
            } catch (e: Exception) {
                NativeLogger.log(context, "PrayerFocus: Failed to schedule snooze AlarmManager: ${e.message}; falling back to in-memory Handler")
            }
        }

        // In-memory Handler fallback only if AlarmManager was not scheduled.
        // NOTE: this cannot wake a sleeping phone and dies with the process —
        // the persisted snooze above is what restores it after a reboot.
        if (!alarmScheduled) {
            val h = Handler(Looper.getMainLooper())
            val r = Runnable { show(context, prayerName, alarmId) }
            snoozeHandler = h
            snoozeRunnable = r
            h.postDelayed(r, snoozeMins * 60 * 1000L)
            NativeLogger.log(context, "PrayerFocus: snooze using Handler.postDelayed fallback for $prayerName (${snoozeMins} min) — will not survive sleep/process death")
        }
    }

    private fun markPrayerInAccountability(context: Context, prayerName: String) {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        // Rule 26 (D1): the per-prayer key, not the Isha rule for every prayer.
        val prayerDayStr = resolvePrayerDate(prefs, prayerName)

        val existingJson1 = prefs.getString("flutter.temp_prayers", null)
        val map1 = try {
            if (existingJson1 != null) JSONObject(existingJson1) else JSONObject()
        } catch (_: Exception) { JSONObject() }
        map1.put(prayerName, true)
        prefs.edit().putString("flutter.temp_prayers", map1.toString()).apply()
        prefs.edit().putString("flutter.current_day_date", prayerDayStr).apply()

        val existingJson2 = prefs.getString("flutter.temp_prayers_data", null)
        val map2 = try {
            if (existingJson2 != null) JSONObject(existingJson2) else JSONObject()
        } catch (_: Exception) { JSONObject() }
        map2.put(prayerName, true)
        prefs.edit().putString("flutter.temp_prayers_data", map2.toString()).apply()
    }

    private fun resolvePrayerDate(prefs: android.content.SharedPreferences, prayerName: String): String {
        val sdf = SimpleDateFormat("yyyy-MM-dd", Locale.US)
        val now = System.currentTimeMillis()
        val cal = Calendar.getInstance()
        val todayStr = sdf.format(Date(now))

        if (prayerName == "العشاء") {
            val fajrKey = "flutter.fajr_epoch_today"
            val fajrEpoch = try {
                val raw = prefs.all[fajrKey]
                (raw as? Number)?.toLong() ?: raw?.toString()?.toLongOrNull() ?: -1L
            } catch (_: Exception) { -1L }

            if (fajrEpoch > 0 && now < fajrEpoch) {
                cal.timeInMillis = now
                cal.add(Calendar.DAY_OF_YEAR, -1)
                return sdf.format(cal.time)
            }
        }
        return todayStr
    }

    private fun savePrayerLog(context: Context, prayerName: String, status: String) {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val dayStr = resolvePrayerDate(prefs, prayerName)
        val key = "flutter.prayer_focus_log_${dayStr}"
        val rawKey = "prayer_focus_log_${dayStr}"
        val existingJson = prefs.getString(key, null) ?: prefs.getString(rawKey, null)
        val map = try {
            if (existingJson != null) JSONObject(existingJson) else JSONObject()
        } catch (_: Exception) { JSONObject() }
        val entry = JSONObject().apply {
            put("status", status)
            put("ts", System.currentTimeMillis())
        }
        map.put(prayerName, entry)
        prefs.edit()
            .putString(key, map.toString())
            .putString(rawKey, map.toString())
            .apply()

        // Also automatically update flutter.temp_prayers, current_day_date, and stats for Hasib Nafsak
        try {
            val tempKey = "flutter.temp_prayers"
            val tempJson = prefs.getString(tempKey, null) ?: prefs.getString("temp_prayers", null)
            val tempMap = if (tempJson != null) JSONObject(tempJson) else JSONObject()
            var pKey = prayerName
            if (pKey == "الجمعة") pKey = "الظهر"
            tempMap.put(pKey, true)

            // Calculate prayer score (8 default prayers: Fajr, Dhuhr, Asr, Maghrib, Isha, Duha, Qiyam, Sunan)
            val defaultPrayers = listOf("الفجر", "الظهر", "العصر", "المغرب", "العشاء", "الضحى", "القيام", "السنن")
            var checkedCount = 0
            for (p in defaultPrayers) {
                if (tempMap.optBoolean(p, false)) checkedCount++
            }
            val prayerScore = (checkedCount.toDouble() / defaultPrayers.size.toDouble()) * 100.0

            val statsKey = "flutter.stats_$dayStr"
            val rawStatsKey = "stats_$dayStr"
            val existingStatsJson = prefs.getString(statsKey, null) ?: prefs.getString(rawStatsKey, null)
            val statsObj = if (existingStatsJson != null) JSONObject(existingStatsJson) else JSONObject()
            val quranScore = statsObj.optDouble("quran", 0.0)
            val azkarScore = statsObj.optDouble("azkar", 0.0)
            val deedsScore = statsObj.optDouble("deeds", 0.0)
            val totalScore = (prayerScore + quranScore + azkarScore + deedsScore) / 4.0

            statsObj.put("date", dayStr)
            statsObj.put("prayer", prayerScore)
            statsObj.put("quran", quranScore)
            statsObj.put("azkar", azkarScore)
            statsObj.put("deeds", deedsScore)
            statsObj.put("total", totalScore)

            prefs.edit()
                .putString(tempKey, tempMap.toString())
                .putString("temp_prayers", tempMap.toString())
                .putString("flutter.current_day_date", dayStr)
                .putString("current_day_date", dayStr)
                .putString(statsKey, statsObj.toString())
                .putString(rawStatsKey, statsObj.toString())
                .apply()
        } catch (_: Exception) {}
    }

    fun getPrayerStreak(context: Context, prayerName: String): Int {
        return recalculateTrueStreak(context)
    }

    private fun isPrayerLogged(map: JSONObject, k: String): Boolean {
        var obj: Any? = if (map.has(k)) map.opt(k) else null
        if (obj == null || obj == false) {
            if (k == "الظهر" && map.has("الجمعة")) {
                obj = map.opt("الجمعة")
            } else if (k == "الجمعة" && map.has("الظهر")) {
                obj = map.opt("الظهر")
            }
        }
        if (obj == null || obj == false) return false
        if (obj is Boolean) return obj
        if (obj is String) return obj.isNotEmpty()
        if (obj is JSONObject) {
            val s = obj.optString("status", "")
            return s.isNotEmpty()
        }
        return true
    }

    private fun recalculateTrueStreak(context: Context): Int {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val sdf = SimpleDateFormat("yyyy-MM-dd", Locale.US)
        var streak = 0
        var shouldContinue = true
        var breakReason = "history_exhausted"
        var breakDate: String? = null
        var breakPrayer: String? = null
        val now = System.currentTimeMillis()
        val ptToday = try {
            NativePrayerManager.calculatePrayerTimes(context, Date(now))
        } catch (_: Exception) {
            null
        }
        var pendingDateStr: String? = null
        var pendingPrayer: String? = null
        if (ptToday != null) {
            if (now < ptToday.fajr.time) {
                val yesterday = Calendar.getInstance().apply {
                    add(Calendar.DAY_OF_YEAR, -1)
                }
                pendingDateStr = sdf.format(yesterday.time)
                pendingPrayer = "العشاء"
            } else {
                val todayCal = Calendar.getInstance()
                val dhuhrName = if (todayCal.get(Calendar.DAY_OF_WEEK) == Calendar.FRIDAY) {
                    "الجمعة"
                } else {
                    "الظهر"
                }
                val ordered = listOf(
                    "الفجر" to ptToday.fajr.time,
                    dhuhrName to ptToday.dhuhr.time,
                    "العصر" to ptToday.asr.time,
                    "المغرب" to ptToday.maghrib.time,
                    "العشاء" to ptToday.isha.time,
                )
                for ((name, time) in ordered) {
                    if (now >= time) pendingPrayer = name
                }
                if (pendingPrayer != null) {
                    pendingDateStr = sdf.format(todayCal.time)
                }
            }
        }
        fun isPending(dateStr: String, prayer: String): Boolean {
            if (dateStr != pendingDateStr || pendingPrayer == null) return false
            if (prayer == pendingPrayer) return true
            return (prayer == "الظهر" && pendingPrayer == "الجمعة") ||
                (prayer == "الجمعة" && pendingPrayer == "الظهر")
        }

        for (dayOffset in 0..730) {
            if (!shouldContinue) break
            val cal = Calendar.getInstance()
            cal.add(Calendar.DAY_OF_YEAR, -dayOffset)
            val dateStr = sdf.format(cal.time)
            val raw = prefs.getString("flutter.prayer_focus_log_$dateStr", null)
                ?: prefs.getString("prayer_focus_log_$dateStr", null)
            val map = if (raw != null) try { JSONObject(raw) } catch (_: Exception) { JSONObject() } else JSONObject()

            val isFriday = cal.get(Calendar.DAY_OF_WEEK) == Calendar.FRIDAY
            val prayersInReverse = listOf("العشاء", "المغرب", "العصر", if (isFriday) "الجمعة" else "الظهر", "الفجر")

            if (dayOffset == 0) {
                // Single source of truth with Dart's PrayerStreak.calculate
                // (Rule 21): the currently open prayer is pending, not a
                // miss. Salati opens at its adhan before it can be logged,
                // so it preserves the earned streak until the next prayer
                // arrives; yesterday's Isha is likewise pending before
                // Fajr. Actual misses break WITHOUT zeroing (P1-2).
                if (ptToday != null) {
                    val prayerMap = mapOf(
                        "الفجر" to ptToday.fajr.time,
                        (if (isFriday) "الجمعة" else "الظهر") to ptToday.dhuhr.time,
                        "العصر" to ptToday.asr.time,
                        "المغرب" to ptToday.maghrib.time,
                        "العشاء" to ptToday.isha.time
                    )
                    for (k in prayersInReverse) {
                        val pTime = prayerMap[k]
                        val isPassed = pTime != null && now > pTime
                        val isLogged = isPrayerLogged(map, k)
                        if (isLogged) {
                            streak++
                        } else if (isPending(dateStr, k)) {
                            continue
                        } else if (isPassed) {
                            shouldContinue = false
                            breakReason = "passed_unlogged"
                            breakDate = dateStr
                            breakPrayer = k
                            break
                        }
                    }
                } else {
                    // No prayer times available: count back to the latest
                    // logged prayer, as before.
                    var foundLatest = false
                    for (k in prayersInReverse) {
                        val isLogged = isPrayerLogged(map, k)
                        if (isLogged) {
                            foundLatest = true
                            streak++
                        } else if (foundLatest) {
                            shouldContinue = false
                            breakReason = "unlogged_before_latest_without_prayer_times"
                            breakDate = dateStr
                            breakPrayer = k
                            break
                        }
                    }
                }
            } else {
                for (k in prayersInReverse) {
                    val isLogged = isPrayerLogged(map, k)
                    if (isLogged) {
                        streak++
                    } else if (isPending(dateStr, k)) {
                        continue
                    } else {
                        shouldContinue = false
                        breakReason = "unlogged"
                        breakDate = dateStr
                        breakPrayer = k
                        break
                    }
                }
            }
        }

        prefs.edit().putLong("flutter.prayer_streak_unified", streak.toLong()).apply()
        NativeLogger.logEvent(
            context,
            "salati_streak_computed",
            mapOf(
                "streak" to streak,
                "pendingDate" to (pendingDateStr ?: "none"),
                "pendingPrayer" to (pendingPrayer ?: "none"),
                "prayerTimesAvailable" to (ptToday != null),
                "breakReason" to breakReason,
                "breakDate" to (breakDate ?: "none"),
                "breakPrayer" to (breakPrayer ?: "none"),
            ),
        )
        return streak
    }

    private fun overlayLayerType(): Int {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        else
            @Suppress("DEPRECATION") WindowManager.LayoutParams.TYPE_PHONE
    }

    private fun dpToPx(dm: android.util.DisplayMetrics, dp: Int): Int {
        return (dp * dm.density).toInt()
    }

    /**
     * Polished صلاتي button shape (Yousef 2026-12-18: green/red
     * buttons get a nice shape too, overlay and in-app alike):
     * diagonal gradient derived from the status colour (light →
     * base → deep), lighter frame stroke, elevation shadow, and a
     * darker pressed state. Status colours keep their meaning.
     */
    private fun statusButtonBackground(
        dm: android.util.DisplayMetrics,
        bgColor: Int,
        cornerRadiusDp: Float
    ): android.graphics.drawable.StateListDrawable {
        fun shade(color: Int, factor: Float): Int {
            val r = (Color.red(color) * factor).toInt().coerceIn(0, 255)
            val g = (Color.green(color) * factor).toInt().coerceIn(0, 255)
            val b = (Color.blue(color) * factor).toInt().coerceIn(0, 255)
            return Color.argb(Color.alpha(color), r, g, b)
        }
        fun gradient(darkened: Boolean): android.graphics.drawable.GradientDrawable {
            val f = if (darkened) 0.82f else 1f
            return android.graphics.drawable.GradientDrawable(
                android.graphics.drawable.GradientDrawable.Orientation.TL_BR,
                intArrayOf(
                    shade(bgColor, 1.45f * f),
                    shade(bgColor, 1.12f * f),
                    shade(bgColor, f),
                    shade(bgColor, 0.72f * f)
                )
            ).apply {
                cornerRadius = cornerRadiusDp * dm.density
                setStroke(
                    (1.2f * dm.density).toInt().coerceAtLeast(1),
                    shade(bgColor, 1.7f * f)
                )
            }
        }
        return android.graphics.drawable.StateListDrawable().apply {
            addState(intArrayOf(android.R.attr.state_pressed), gradient(true))
            addState(intArrayOf(), gradient(false))
        }
    }

    /** Laz2a metallic gradient (same stops as Dart MetallicGold). */
    private fun metallicPrimaryBackground(
        dm: android.util.DisplayMetrics,
        cornerRadiusDp: Float
    ): android.graphics.drawable.StateListDrawable {
        fun gradient(pressed: Boolean) = android.graphics.drawable.GradientDrawable(
            android.graphics.drawable.GradientDrawable.Orientation.TL_BR,
            if (pressed) intArrayOf(
                0xFFAA771C.toInt(), 0xFFFBF5B7.toInt(), 0xFFB38728.toInt(),
                0xFFFCF6BA.toInt(), 0xFFBF953F.toInt()
            ) else intArrayOf(
                0xFFBF953F.toInt(), 0xFFFCF6BA.toInt(), 0xFFB38728.toInt(),
                0xFFFBF5B7.toInt(), 0xFFAA771C.toInt()
            )
        ).apply {
            cornerRadius = cornerRadiusDp * dm.density
            setStroke((1.2f * dm.density).toInt().coerceAtLeast(1), 0xFFC9A84C.toInt())
        }
        return android.graphics.drawable.StateListDrawable().apply {
            addState(intArrayOf(android.R.attr.state_pressed), gradient(true))
            addState(intArrayOf(), gradient(false))
        }
    }

    /**
     * Secondary (ذكرني): warm-black fill lit from inside like the
     * عبادة cards (light centre-top stop, dark edges), bright-gold
     * frame; pressed brightens the inner light, no sheen sweep.
     */
    private fun secondaryDarkBackground(
        dm: android.util.DisplayMetrics,
        cornerRadiusDp: Float
    ): android.graphics.drawable.StateListDrawable {
        fun gradient(pressed: Boolean) = android.graphics.drawable.GradientDrawable(
            android.graphics.drawable.GradientDrawable.Orientation.TL_BR,
            if (pressed) intArrayOf(
                0xFF33240E.toInt(), 0xFF2A1D0B.toInt(), 0xFF171006.toInt()
            ) else intArrayOf(
                0xFF2A1D0B.toInt(), 0xFF171006.toInt(), 0xFF000000.toInt()
            )
        ).apply {
            cornerRadius = cornerRadiusDp * dm.density
            setStroke(
                (1.5f * dm.density).toInt().coerceAtLeast(1),
                SECONDARY_BRIGHT_GOLD
            )
        }
        return android.graphics.drawable.StateListDrawable().apply {
            addState(intArrayOf(android.R.attr.state_pressed), gradient(true))
            addState(intArrayOf(), gradient(false))
        }
    }

    private fun buildFullWidthButton(
        context: Context,
        text: String,
        bgColor: Int,
        textColor: Int,
        textSizeSp: Float,
        marginBottom: Int,
        cornerRadiusDp: Float = 26f
    ): android.widget.Button {
        val dm = context.resources.displayMetrics
        val paddingH = dpToPx(dm, 20)
        val paddingV = dpToPx(dm, 15)
        val btn = android.widget.Button(context).apply {
            this.text = text
            this.textSize = textSizeSp
            setTextColor(textColor)
            background = when (bgColor) {
                METALLIC_PRIMARY_BG -> metallicPrimaryBackground(dm, cornerRadiusDp)
                SECONDARY_DARK_BG -> secondaryDarkBackground(dm, cornerRadiusDp)
                else -> statusButtonBackground(dm, bgColor, cornerRadiusDp)
            }
            elevation = 6f * dm.density
            gravity = Gravity.CENTER
            setPadding(paddingH, paddingV, paddingH, paddingV)
            typeface = android.graphics.Typeface.DEFAULT_BOLD
            isAllCaps = false
        }
        btn.layoutParams = android.widget.LinearLayout.LayoutParams(
            android.widget.LinearLayout.LayoutParams.MATCH_PARENT,
            android.widget.LinearLayout.LayoutParams.WRAP_CONTENT
        ).also { it.setMargins(0, 0, 0, marginBottom) }
        return btn
    }

    private fun buildHalfButton(
        context: Context,
        text: String,
        bgColor: Int,
        textColor: Int,
        textSizeSp: Float,
        cornerRadiusDp: Float = 22f
    ): android.widget.Button {
        val dm = context.resources.displayMetrics
        return android.widget.Button(context).apply {
            this.text = text
            this.textSize = textSizeSp
            setTextColor(textColor)
            background = statusButtonBackground(dm, bgColor, cornerRadiusDp)
            elevation = 6f * dm.density
            gravity = Gravity.CENTER
            setPadding(dpToPx(dm, 12), dpToPx(dm, 14), dpToPx(dm, 12), dpToPx(dm, 14))
            typeface = android.graphics.Typeface.DEFAULT_BOLD
            isAllCaps = false
        }
    }
}
