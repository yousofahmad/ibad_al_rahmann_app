package app.ibad_al_rahmann

import android.app.AlarmManager
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.SharedPreferences
import android.media.AudioManager
import android.os.Build
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

/**
 * Temporary quiet windows around the five fard prayers.
 *
 * Self-heal contract (Fajr stuck silent past its window, and the
 * 2026-12-26 window cancelled before its 25 minutes elapsed):
 * - Boundaries are registered BEFORE the previous set is cancelled
 *   (alternating alarm-ID banks), so a reschedule — or a process
 *   death mid-reschedule — can never lose the window-end alarm.
 * - A managed window is never restored before its recorded end
 *   unless the user changed the settings; a recomputation that finds
 *   no active window (calculation failure, stale epochs) defers to
 *   the recorded end and re-arms a boundary there.
 * - Adhan/bypass audio never touches the ringer while a managed
 *   window is active (AudioVolumeManager), so its restore can no
 *   longer look like a manual change that cancels the window.
 * - A stale managed flag (end passed, boundary lost) RESTORES the
 *   ringer instead of just clearing the flag (SilentModePolicy used
 *   to clear it and leave the phone silent forever).
 * - Reconcile runs on app open/resume, persistent-bar tick, boot,
 *   package/time changes, midnight and every boundary.
 * - Manual silent/vibrate/DND chosen by the user is never claimed:
 *   the window only applies from ringer NORMAL (silent/vibrate
 *   modes) or interruption-filter ALL + ringer NORMAL (DND mode).
 *   ANY manual ringer change after app silence starts cancels the
 *   app-silence window entirely: the dynamic ringer listener and
 *   the sound gate compare the live mode with the exact app-applied
 *   mode, clear managed state WITHOUT restoring over the user's
 *   mode, mark the window cancelled, and immediately stop current
 *   sound when the manual mode is silent/vibrate.
 * - Case 1: a manual change (or endSilenceNow) persists a
 *   cancelled-window marker, so the next reconcile does not
 *   re-silence the same window the user just cancelled. The
 *   marker is per-window: the next prayer's window still applies.
 * - Case 5: besides the boundary bank, a redundant end alarm
 *   (end+1s and end+5min, own IDs) and a 15-minute periodic
 *   WorkManager reconcile repair a lost end boundary.
 * - Case 7: windows are NOT merged and before/after minutes have
 *   no native 180 cap; overlapping windows stay separate, the
 *   latest-starting non-cancelled one owns the managed state.
 * - Case 9: Ramadan Taraweeh extension is uncapped, and with
 *   flutter.prayer_silence_ramadan_till_fajr (the key the Dart UI
 *   writes) the Isha window runs until
 *   the next Fajr (whole-night qiyam option).
 *
 * Modes (opt-in, default silent — Yousef 2026-12-19 «صامت بس»):
 * silent = ringer SILENT, vibrate = ringer VIBRATE,
 * dnd_alarms = interruption filter ALARMS_ONLY. Per-prayer enable +
 * own before/after minutes override the all-prayers values.
 * Ramadan extends the Isha window (Taraweeh) and occasion days
 * (Eid al-Fitr/Adha, Arafah, Ashura) extend Fajr, both opt-in and
 * following the chosen Hijri system (Dar Al-Ifta snapshot wins).
 */
object PrayerSilenceScheduler {
    const val BOUNDARY_PAYLOAD = "prayer_silence_boundary"

    private const val FLUTTER_PREFS = "FlutterSharedPreferences"
    private const val NATIVE_PREFS = "AzkarNativePrefs"
    private const val ENABLED_KEY = "flutter.prayer_silence_enabled"
    private const val BEFORE_KEY = "flutter.prayer_silence_before_minutes"
    private const val AFTER_KEY = "flutter.prayer_silence_after_minutes"
    private const val MODE_KEY = "flutter.prayer_silence_mode"
    private const val RAMADAN_ENABLED_KEY = "flutter.prayer_silence_ramadan_enabled"
    private const val RAMADAN_EXTRA_KEY = "flutter.prayer_silence_ramadan_isha_extra_minutes"
    private const val RAMADAN_TILL_FAJR_KEY =
        "flutter.prayer_silence_ramadan_till_fajr"
    private const val OCCASIONS_ENABLED_KEY = "flutter.prayer_silence_occasions_enabled"
    private const val OCCASIONS_EXTRA_KEY = "flutter.prayer_silence_occasions_extra_minutes"

    private const val MANAGED_KEY = "prayer_silence_managed_ringer_mode"
    private const val MANAGED_UNTIL_KEY = "prayer_silence_managed_until_ms"
    private const val ORIGINAL_RINGER_MODE_KEY = "prayer_silence_original_ringer_mode"
    private const val ORIGINAL_FILTER_KEY = "prayer_silence_original_filter"
    private const val MANAGED_KIND_KEY = "prayer_silence_managed_kind"
    private const val ORIGINAL_RING_VOLUME_KEY = "prayer_silence_original_ring_volume"
    private const val ORIGINAL_NOTIF_VOLUME_KEY = "prayer_silence_original_notif_volume"
    private const val MANAGED_PRAYER_KEY = "prayer_silence_managed_prayer"
    private const val LAST_FAILURE_WINDOW_KEY = "prayer_silence_last_failure_window"
    private const val LAST_SKIP_WINDOW_KEY = "prayer_silence_last_skip_window"
    private const val ACTIVE_BANK_KEY = "prayer_silence_active_boundary_bank"
    private const val MANAGED_START_KEY = "prayer_silence_managed_start_ms"
    private const val CANCELLED_START_KEY = "prayer_silence_cancelled_window_start_ms"
    private const val CANCELLED_END_KEY = "prayer_silence_cancelled_window_end_ms"
    private const val CANCELLED_PRAYER_KEY = "prayer_silence_cancelled_window_prayer"
    private const val CANCELLED_WINDOWS_KEY = "prayer_silence_cancelled_windows"
    private const val MANUAL_QUIET_UNTIL_KEY =
        "prayer_silence_manual_quiet_until_ms"
    private const val MANUAL_CANCEL_START_KEY =
        "prayer_silence_manual_cancel_start_ms"
    private const val MANUAL_CANCEL_UNTIL_KEY =
        "prayer_silence_manual_cancel_until_ms"
    private const val APP_RINGER_TRANSITION_UNTIL_KEY =
        "prayer_silence_app_ringer_transition_until_ms"
    private const val APP_RINGER_TRANSITION_MODE_KEY =
        "prayer_silence_app_ringer_transition_mode"

    // Read by BackgroundMethodChannelPlugin for the settings prompt, so public.
    const val NEEDS_PERMISSION_KEY = "prayer_silence_needs_permission"

    // Used only to restore DND that an earlier app version enabled.
    private const val LEGACY_MANAGED_DND_KEY = "prayer_silence_managed_dnd"
    private const val LEGACY_ORIGINAL_FILTER_KEY = "prayer_silence_original_filter"

    // Two alternating banks: the new boundary set is registered in the
    // idle bank first, only then is the old bank cancelled.
    private const val FIRST_ALARM_ID = 12000
    private const val MAX_BOUNDARY_ALARMS = 40
    // Case 5 redundant end alarms, outside both boundary banks.
    private const val REDUNDANT_END_ALARM_ID = 12200
    private const val REDUNDANT_END_LATE_ALARM_ID = 12201
    private const val BOUNDARY_ACTION = "app.ibad_al_rahmann.action.PRAYER_SILENCE_BOUNDARY"
    private const val MINUTE_MS = 60_000L
    private const val TWO_DAYS_MS = 2 * 24 * 60 * 60 * 1000L

    private val PRAYERS = listOf("fajr", "dhuhr", "asr", "maghrib", "isha")

    @Volatile private var lastReconcileMs: Long = 0L
    @Volatile private var ringerListenerRegistered = false

    private val ringerModeReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action != AudioManager.RINGER_MODE_CHANGED_ACTION) return
            val mode = intent.getIntExtra(
                AudioManager.EXTRA_RINGER_MODE,
                SilentModePolicy.ringerMode(context),
            )
            onRingerModeChanged(context, mode)
        }
    }

    /**
     * Dynamic listener for the whole process lifetime. MainApplication
     * registers it once; foreground hosts keep that process alive
     * during a managed window/playback. The sound gate also checks
     * live state, so a killed process cannot resurrect app-managed
     * treatment after a manual change.
     */
    fun registerRingerModeListener(context: Context) {
        if (ringerListenerRegistered) return
        try {
            val app = context.applicationContext
            val filter = IntentFilter(AudioManager.RINGER_MODE_CHANGED_ACTION)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                app.registerReceiver(
                    ringerModeReceiver, filter, Context.RECEIVER_NOT_EXPORTED,
                )
            } else {
                app.registerReceiver(ringerModeReceiver, filter)
            }
            ringerListenerRegistered = true
            NativeLogger.logEvent(
                context, "silence_ringer_listener_registered",
                mapOf("action" to AudioManager.RINGER_MODE_CHANGED_ACTION),
            )
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "silence_ringer_listener_failed", e)
        }
    }

    fun onRingerModeChanged(context: Context, observedMode: Int) {
        NativeLogger.logEvent(
            context, "silence_ringer_mode_changed",
            mapOf("mode" to modeName(observedMode)),
        )
        handleManualRingerChangeIfNeeded(
            context, "ringer_mode_broadcast", observedMode,
        )
    }

    private fun expectedManagedRingerMode(
        state: SharedPreferences,
        kind: String?,
    ): Int = when (kind) {
        "vibrate" -> AudioManager.RINGER_MODE_VIBRATE
        "dnd", "streams" -> state.getInt(
            ORIGINAL_RINGER_MODE_KEY, AudioManager.RINGER_MODE_NORMAL,
        )
        else -> AudioManager.RINGER_MODE_SILENT
    }

    private fun stillInManagedState(
        context: Context,
        audioManager: AudioManager,
        state: SharedPreferences,
        kind: String?,
    ): Boolean {
        val ringerMatches = audioManager.ringerMode ==
            expectedManagedRingerMode(state, kind)
        // A pre-existing manual silent/vibrate can never become
        // app-managed merely because DND/streams were applied over it.
        val manualQuietUnderManaged = (kind == "dnd" || kind == "streams") &&
            audioManager.ringerMode != AudioManager.RINGER_MODE_NORMAL
        return ringerMatches && !manualQuietUnderManaged && when (kind) {
            "streams" ->
                audioManager.getStreamVolume(AudioManager.STREAM_RING) == 0 &&
                    audioManager.getStreamVolume(
                        AudioManager.STREAM_NOTIFICATION,
                    ) == 0
            "dnd" -> SilentModePolicy.interruptionFilter(context) ==
                NotificationManager.INTERRUPTION_FILTER_ALARMS
            else -> true
        }
    }

    private fun noteAppRingerTransition(
        state: SharedPreferences,
        expectedMode: Int,
    ) {
        state.edit()
            .putLong(
                APP_RINGER_TRANSITION_UNTIL_KEY,
                System.currentTimeMillis() + 3_000L,
            )
            .putInt(APP_RINGER_TRANSITION_MODE_KEY, expectedMode)
            .apply()
    }

    private fun isAppRingerTransition(
        state: SharedPreferences,
        observedMode: Int,
        now: Long,
    ): Boolean =
        state.getLong(APP_RINGER_TRANSITION_UNTIL_KEY, 0L) > now &&
            state.getInt(APP_RINGER_TRANSITION_MODE_KEY, -1) == observedMode

    /**
     * Manual quiet chosen by changing the ringer during an app
     * window. It suppresses even override_silent_mode until that
     * window would have ended; switching back to NORMAL clears it.
     */
    fun manualQuietOverrideActive(
        context: Context,
        nowMs: Long = System.currentTimeMillis(),
    ): Boolean {
        val state = context.getSharedPreferences(NATIVE_PREFS, Context.MODE_PRIVATE)
        val until = state.getLong(MANUAL_QUIET_UNTIL_KEY, 0L)
        if (until <= nowMs) {
            if (until != 0L) {
                state.edit().remove(MANUAL_QUIET_UNTIL_KEY).apply()
            }
            return false
        }
        val mode = SilentModePolicy.ringerMode(context)
        if (mode == AudioManager.RINGER_MODE_NORMAL) {
            state.edit().remove(MANUAL_QUIET_UNTIL_KEY).apply()
            NativeLogger.logEvent(
                context, "silence_manual_quiet_cleared",
                mapOf("reason" to "ringer_normal", "untilMs" to until),
            )
            return false
        }
        return mode == AudioManager.RINGER_MODE_SILENT ||
            mode == AudioManager.RINGER_MODE_VIBRATE
    }

    /**
     * Returns true only when an unexpired managed window still
     * exactly matches the state the app applied. Any mismatch is a
     * manual change: cancel the whole app window, never restore
     * over the user's mode, and stop current sound immediately for
     * manual silent/vibrate.
     */
    @Synchronized
    fun handleManualRingerChangeIfNeeded(
        context: Context,
        reason: String,
        observedMode: Int = SilentModePolicy.ringerMode(context),
    ): Boolean {
        val state = context.getSharedPreferences(NATIVE_PREFS, Context.MODE_PRIVATE)
        val now = System.currentTimeMillis()
        if (isAppRingerTransition(state, observedMode, now)) {
            NativeLogger.logEvent(
                context, "silence_ringer_change_ignored",
                mapOf(
                    "reason" to "app_transition",
                    "mode" to modeName(observedMode),
                    "trigger" to reason,
                ),
            )
            return state.getBoolean(MANAGED_KEY, false) &&
                state.getLong(MANAGED_UNTIL_KEY, 0L) > now
        }
        if (!state.getBoolean(MANAGED_KEY, false)) {
            if (observedMode == AudioManager.RINGER_MODE_NORMAL) {
                manualQuietOverrideActive(context, now)
            } else if (
                state.getLong(MANUAL_QUIET_UNTIL_KEY, 0L) > now &&
                (observedMode == AudioManager.RINGER_MODE_SILENT ||
                    observedMode == AudioManager.RINGER_MODE_VIBRATE)
            ) {
                // Still inside the cancelled window: a further manual
                // quiet change keeps suppressing/stopping sound.
                stopCurrentSoundForManualQuiet(context, observedMode, reason)
            }
            return false
        }
        val managedUntil = state.getLong(MANAGED_UNTIL_KEY, 0L)
        if (managedUntil <= now) {
            restoreStaleManaged(context, "manual_change_check_$reason")
            return false
        }
        val audioManager =
            context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val kind = state.getString(MANAGED_KIND_KEY, null)
        if (stillInManagedState(context, audioManager, state, kind)) {
            return true
        }

        val managedStart = state.getLong(MANAGED_START_KEY, now)
        val prayer = state.getString(MANAGED_PRAYER_KEY, "unknown")
        val expectedMode = expectedManagedRingerMode(state, kind)
        markWindowCancelled(state, managedStart, managedUntil, prayer)
        state.edit()
            .putLong(MANUAL_CANCEL_START_KEY, managedStart)
            .putLong(MANUAL_CANCEL_UNTIL_KEY, managedUntil)
            .apply()
        if (observedMode == AudioManager.RINGER_MODE_SILENT ||
            observedMode == AudioManager.RINGER_MODE_VIBRATE
        ) {
            state.edit()
                .putLong(MANUAL_QUIET_UNTIL_KEY, managedUntil)
                .apply()
        } else {
            state.edit().remove(MANUAL_QUIET_UNTIL_KEY).apply()
        }
        // Clear ownership only. Deliberately NO restoreManaged():
        // the live ringer/filter is the user's manual choice now.
        clearManaged(state)
        NativeLogger.log(
            context,
            "PrayerSilence: event=silence_manual_change_cancelled_window " +
                "time=${fmtTime(now)} prayer=$prayer kind=$kind " +
                "expected_mode=${modeName(expectedMode)} " +
                "mode_now=${modeName(observedMode)} trigger=$reason " +
                "action=cancel_app_silence_no_restore " +
                "manual_quiet_until=${fmtTime(managedUntil)}",
        )
        NativeLogger.logEvent(
            context,
            "silence_state_transition",
            mapOf(
                "transition" to "managed_to_manual_cancelled",
                "prayer" to (prayer ?: "unknown"),
                "kind" to (kind ?: "unknown"),
                "expectedMode" to modeName(expectedMode),
                "observedMode" to modeName(observedMode),
                "windowStartMs" to managedStart,
                "windowEndMs" to managedUntil,
                "trigger" to reason,
                "restore" to false,
            ),
        )
        if (observedMode == AudioManager.RINGER_MODE_SILENT ||
            observedMode == AudioManager.RINGER_MODE_VIBRATE
        ) {
            stopCurrentSoundForManualQuiet(context, observedMode, reason)
        }
        // Re-arm future boundaries; cancelled marker prevents this
        // window (including overlaps) from being re-applied.
        schedule(context, "manual_ringer_change")
        return false
    }

    private fun stopCurrentSoundForManualQuiet(
        context: Context,
        observedMode: Int,
        reason: String,
    ) {
        try {
            ScreenUnlockReceiver.stopSalawat(
                context, "manual_ringer_${modeName(observedMode)}",
            )
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "manual_quiet_stop_salawat_failed", e)
        }
        try {
            NotificationDismissReceiver.stopSound(context)
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "manual_quiet_stop_legacy_failed", e)
        }
        try {
            context.startService(
                Intent(context, AdhanSoundService::class.java).apply {
                    action = "STOP_SOUND"
                    putExtra("stop_reason", "manual_ringer_change")
                },
            )
            NativeLogger.logEvent(
                context, "silence_manual_quiet_stop_requested",
                mapOf(
                    "mode" to modeName(observedMode),
                    "trigger" to reason,
                    "reason" to "manual_ringer_change",
                ),
            )
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "manual_quiet_stop_service_failed", e)
        }
        if (observedMode == AudioManager.RINGER_MODE_VIBRATE) {
            AudioVibrationManager.vibrateIfAllowed(context)
        }
    }

    private data class Window(
        val startMs: Long,
        var endMs: Long,
        var prayer: String,
        val prayerMs: Long,
    )

    private data class Config(
        val enabled: Boolean,
        val beforeMinutes: Int,
        val afterMinutes: Int,
        val mode: String,
        val ramadanEnabled: Boolean,
        val ramadanExtraMinutes: Int,
        val ramadanTillFajr: Boolean,
        val occasionsEnabled: Boolean,
        val occasionsExtraMinutes: Int,
    )

    private fun readConfig(fp: SharedPreferences): Config = Config(
        enabled = fp.getBoolean(ENABLED_KEY, false),
        // Case 7: no native 180 cap (Dart UI limits are its own).
        beforeMinutes = safeInt(fp.all[BEFORE_KEY], 5).coerceAtLeast(0),
        afterMinutes = safeInt(fp.all[AFTER_KEY], 30).coerceAtLeast(0),
        mode = when (fp.getString(MODE_KEY, "silent")) {
            "vibrate" -> "vibrate"
            "dnd_alarms" -> "dnd_alarms"
            else -> "silent"
        },
        ramadanEnabled = fp.getBoolean(RAMADAN_ENABLED_KEY, false),
        // Case 9: Taraweeh extension uncapped.
        ramadanExtraMinutes = safeInt(fp.all[RAMADAN_EXTRA_KEY], 60).coerceAtLeast(0),
        ramadanTillFajr = fp.getBoolean(RAMADAN_TILL_FAJR_KEY, false),
        occasionsEnabled = fp.getBoolean(OCCASIONS_ENABLED_KEY, false),
        occasionsExtraMinutes = safeInt(fp.all[OCCASIONS_EXTRA_KEY], 60).coerceAtLeast(0),
    )

    /** True while an app-managed quiet window is still running. */
    fun isManagedActive(context: Context, nowMs: Long = System.currentTimeMillis()): Boolean {
        val state = context.getSharedPreferences(NATIVE_PREFS, Context.MODE_PRIVATE)
        return state.getBoolean(MANAGED_KEY, false) &&
            state.getLong(MANAGED_UNTIL_KEY, 0L) > nowMs
    }

    fun managedUntilMs(context: Context): Long =
        context.getSharedPreferences(NATIVE_PREFS, Context.MODE_PRIVATE)
            .getLong(MANAGED_UNTIL_KEY, 0L)

    /**
     * Persist the case-1 marker: this exact window stays cancelled.
     * A set, not a single slot: overlapping unmerged windows (case 7)
     * can each be cancelled without cancelling the next prayer.
     */
    private fun markWindowCancelled(
        state: SharedPreferences,
        startMs: Long,
        endMs: Long,
        prayer: String?,
    ) {
        val now = System.currentTimeMillis()
        if (endMs <= now) return
        val kept = (state.getStringSet(CANCELLED_WINDOWS_KEY, emptySet()) ?: emptySet())
            .filter { entry ->
                val end = entry.substringAfter('_', "0").toLongOrNull() ?: 0L
                end > now
            }
            .toMutableSet()
        kept.add("${startMs}_$endMs")
        state.edit()
            .putStringSet(CANCELLED_WINDOWS_KEY, kept)
            .putLong(CANCELLED_START_KEY, startMs)
            .putLong(CANCELLED_END_KEY, endMs)
            .putString(CANCELLED_PRAYER_KEY, prayer ?: "unknown")
            .apply()
    }

    private fun isWindowCancelled(state: SharedPreferences, window: Window): Boolean {
        if (window.endMs <= System.currentTimeMillis()) return false
        val manualCancelStart = state.getLong(MANUAL_CANCEL_START_KEY, 0L)
        val manualCancelUntil = state.getLong(MANUAL_CANCEL_UNTIL_KEY, 0L)
        if (manualCancelUntil > System.currentTimeMillis() &&
            window.startMs < manualCancelUntil &&
            window.endMs > manualCancelStart
        ) {
            return true
        }
        val cancelled = state.getStringSet(CANCELLED_WINDOWS_KEY, emptySet())
            ?: emptySet()
        return "${window.startMs}_${window.endMs}" in cancelled
    }

    /**
     * Case 1: user ends the current silence now (settings button /
     * prompt). Restores only if the phone is still in the app-set
     * state (case 4, inside restoreManaged), persists the
     * cancelled-window marker so reconcile does not re-apply this
     * window, and re-arms boundaries for the next windows.
     * Returns true when a managed/active window was ended.
     */
    @Synchronized
    fun endSilenceNow(context: Context): Boolean {
        val state = context.getSharedPreferences(NATIVE_PREFS, Context.MODE_PRIVATE)
        val now = System.currentTimeMillis()
        val fp = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
        val config = readConfig(fp)
        val activeCandidates = if (config.enabled) {
            buildWindows(context, now, fp, config)
                .filter { now >= it.startMs && now < it.endMs }
        } else {
            emptyList()
        }
        val active = activeCandidates.maxByOrNull { it.startMs }
        val managed = state.getBoolean(MANAGED_KEY, false)
        val managedUntil = state.getLong(MANAGED_UNTIL_KEY, 0L)
        if (!managed && active == null) {
            NativeLogger.log(
                context,
                "PrayerSilence: event=silence_end_now_noop time=${fmtTime(now)} " +
                    "reason=no_managed_or_active_window",
            )
            return false
        }
        // Marker first: even if restore throws, this window must not
        // be re-applied by the reconcile below.
        val markerStart = active?.startMs
            ?: state.getLong(MANAGED_START_KEY, now)
        val markerEnd = active?.endMs ?: managedUntil
        markWindowCancelled(
            state, markerStart, markerEnd,
            active?.prayer ?: state.getString(MANAGED_PRAYER_KEY, "unknown"),
        )
        // Overlapping unmerged windows active right now are part of
        // the silence the user is ending; mark each (case 7).
        for (candidate in activeCandidates) {
            markWindowCancelled(state, candidate.startMs, candidate.endMs, candidate.prayer)
        }
        if (managed) {
            restoreManaged(context, state, endReason = "user_end_now")
        }
        NativeLogger.log(
            context,
            "PrayerSilence: event=silence_end_now time=${fmtTime(now)} " +
                "prayer=${active?.prayer ?: state.getString(CANCELLED_PRAYER_KEY, "unknown")} " +
                "window=${fmtTime(markerStart)}..${fmtTime(markerEnd)} managed=$managed",
        )
        schedule(context, "end_silence_now")
        return true
    }

    /**
     * Restore a managed window whose end already passed (lost end
     * boundary). Returns true when state was restored/cleared. This is
     * the Fajr-stuck-silent repair: never just clear the flag.
     */
    @Synchronized
    fun restoreStaleManaged(context: Context, reason: String): Boolean {
        val state = context.getSharedPreferences(NATIVE_PREFS, Context.MODE_PRIVATE)
        if (!state.getBoolean(MANAGED_KEY, false)) return false
        val until = state.getLong(MANAGED_UNTIL_KEY, 0L)
        if (until > System.currentTimeMillis()) return false
        NativeLogger.log(
            context,
            "PrayerSilence: event=silence_stale_managed_restoring reason=$reason " +
                "until=${fmtTime(until)} prayer=${state.getString(MANAGED_PRAYER_KEY, "unknown")}",
        )
        restoreManaged(context, state, endReason = "stale_window_end_$reason")
        return true
    }

    /** Throttled reconcile for frequent triggers (unlock, resume). */
    fun reconcileIfNeeded(context: Context, reason: String) {
        val now = System.currentTimeMillis()
        val state = context.getSharedPreferences(NATIVE_PREFS, Context.MODE_PRIVATE)
        val managedExpired = state.getBoolean(MANAGED_KEY, false) &&
            state.getLong(MANAGED_UNTIL_KEY, 0L) <= now
        if (!managedExpired && now - lastReconcileMs < 5 * 60_000L) {
            NativeLogger.logEvent(
                context, "silence_reconcile_skipped",
                mapOf("reason" to "throttled", "trigger" to reason, "managedExpired" to false),
            )
            return
        }
        schedule(context, reason)
    }

    fun schedule(context: Context) = schedule(context, "schedule")

    /**
     * Called from the prayer scheduler, settings bridge, boot/time/
     * midnight reschedules, app resume, bar tick and after a boundary
     * fires. [reason] starting with "settings" means the user just
     * changed the configuration, so a managed window may end early.
     */
    @Synchronized
    fun schedule(context: Context, reason: String) {
        lastReconcileMs = System.currentTimeMillis()
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        restoreLegacyDnd(context)

        val fp = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
        val config = readConfig(fp)
        val state = context.getSharedPreferences(NATIVE_PREFS, Context.MODE_PRIVATE)
        val now = System.currentTimeMillis()

        if (!config.enabled ||
            (config.beforeMinutes == 0 && config.afterMinutes == 0 &&
                PRAYERS.none { prayerHasOwnWindow(fp, it) } &&
                !(config.ramadanEnabled &&
                    (config.ramadanExtraMinutes > 0 || config.ramadanTillFajr)) &&
                !(config.occasionsEnabled && config.occasionsExtraMinutes > 0))
        ) {
            NativeLogger.log(
                context,
                "PrayerSilence: event=silence_not_scheduled reason=$reason " +
                    "enabled=${config.enabled} before_minutes=${config.beforeMinutes} " +
                    "after_minutes=${config.afterMinutes} mode=${config.mode} " +
                    "permission=${hasNotificationPolicyAccess(context)}",
            )
            reconcileRingerMode(context, null, endReason = "disabled_or_zero_window")
            cancelBoundaries(context, alarmManager, bank = 0)
            cancelBoundaries(context, alarmManager, bank = 1)
            cancelRedundantEndAlarms(context, alarmManager)
            PrayerSilenceReconcileWorker.cancel(context)
            return
        }

        val windows = buildWindows(context, now, fp, config)
        // Case 7: unmerged windows — the latest-starting active
        // window that the user did not cancel owns the state.
        val activeCandidates = windows.filter { now >= it.startMs && now < it.endMs }
        val active = activeCandidates
            .filterNot { isWindowCancelled(state, it) }
            .maxByOrNull { it.startMs }
        val allActiveCancelled = active == null && activeCandidates.isNotEmpty()
        if (allActiveCancelled) {
            val cancelledWindow = activeCandidates.maxByOrNull { it.startMs }
            if (cancelledWindow != null &&
                state.getLong(LAST_SKIP_WINDOW_KEY, -1L) != cancelledWindow.startMs
            ) {
                state.edit().putLong(LAST_SKIP_WINDOW_KEY, cancelledWindow.startMs).apply()
                NativeLogger.log(
                    context,
                    "PrayerSilence: event=silence_window_cancelled_respected time=${fmtTime(now)} " +
                        "prayer=${cancelledWindow.prayer} reason=manual_cancel_marker",
                )
            }
        }
        reconcileRingerMode(
            context,
            active,
            endReason = when {
                allActiveCancelled -> "manual_cancelled_window"
                reason.startsWith("settings") -> "settings_changed"
                else -> "window_end"
            },
        )

        // Boundaries: every window edge in the horizon, plus the
        // recorded managed end (a deferred restore must still fire
        // even if recomputation lost the window).
        val horizon = now + TWO_DAYS_MS
        val boundarySet = sortedSetOf<Long>()
        windows.forEach { boundarySet.add(it.startMs); boundarySet.add(it.endMs) }
        val managedUntil = state.getLong(MANAGED_UNTIL_KEY, 0L)
        if (state.getBoolean(MANAGED_KEY, false) && managedUntil > now) {
            boundarySet.add(managedUntil)
        }
        val eligibleBoundaries = boundarySet.filter { it > now && it <= horizon }
        val boundaries = eligibleBoundaries.take(MAX_BOUNDARY_ALARMS)
        val truncatedBoundaries = eligibleBoundaries.size - boundaries.size

        // Register-before-cancel: arm the new set in the idle bank,
        // then cancel the old bank. A failure/kill in between leaves
        // at least one complete set of boundaries armed.
        val oldBank = state.getInt(ACTIVE_BANK_KEY, 0).coerceIn(0, 1)
        val newBank = 1 - oldBank
        var exactBoundaries = 0
        var inexactBoundaries = 0
        var failedBoundaries = 0
        boundaries.forEachIndexed { index, triggerAt ->
            when (scheduleBoundary(
                context, alarmManager,
                FIRST_ALARM_ID + newBank * MAX_BOUNDARY_ALARMS + index,
                triggerAt,
            )) {
                "exact" -> exactBoundaries++
                "inexact" -> inexactBoundaries++
                else -> failedBoundaries++
            }
        }
        state.edit().putInt(ACTIVE_BANK_KEY, newBank).apply()
        cancelBoundaries(context, alarmManager, bank = oldBank)

        // Case 5: redundant end alarms + periodic reconcile, so a
        // single lost boundary can never leave the phone silent.
        val managedUntilAfter = state.getLong(MANAGED_UNTIL_KEY, 0L)
        if (state.getBoolean(MANAGED_KEY, false) && managedUntilAfter > now) {
            val redundantOutcome = scheduleBoundary(
                context, alarmManager, REDUNDANT_END_ALARM_ID,
                managedUntilAfter + 1_000L,
            )
            val redundantLateOutcome = scheduleBoundary(
                context, alarmManager, REDUNDANT_END_LATE_ALARM_ID,
                managedUntilAfter + 5 * MINUTE_MS,
            )
            NativeLogger.logEvent(
                context, "silence_redundant_end_armed",
                mapOf("outcome" to redundantOutcome, "lateOutcome" to redundantLateOutcome),
            )
        } else {
            cancelRedundantEndAlarms(context, alarmManager)
        }
        PrayerSilenceReconcileWorker.enqueue(context)

        NativeLogger.log(
            context,
            "PrayerSilence: event=silence_scheduled reason=$reason " +
                "boundaries=${boundaries.size} exact=$exactBoundaries inexact=$inexactBoundaries " +
                    "failed=$failedBoundaries truncated=$truncatedBoundaries bank=$newBank mode=${config.mode} " +
                "before_minutes=${config.beforeMinutes} after_minutes=${config.afterMinutes} " +
                "ramadan=${config.ramadanEnabled} occasions=${config.occasionsEnabled} " +
                "permission=${hasNotificationPolicyAccess(context)} " +
                "active_window=${active?.prayer ?: "none"} " +
                "next_boundary=${boundaries.firstOrNull()?.let { fmtTime(it) } ?: "none"}",
        )
    }

    fun onBoundary(context: Context, alarmId: Int = -1, scheduledEpoch: Long = -1L) {
        val firedAt = System.currentTimeMillis()
        NativeLogger.logEvent(
            context, "silence_boundary_fired",
            mapOf("alarmId" to alarmId, "type" to "prayer_silence_boundary", "scheduledEpoch" to scheduledEpoch, "firedAt" to firedAt, "driftMs" to if (scheduledEpoch > 0) firedAt - scheduledEpoch else -1L, "late" to (scheduledEpoch > 0 && firedAt - scheduledEpoch > 5_000L)),
        )
        schedule(context, "boundary")
    }

    private fun prayerHasOwnWindow(fp: SharedPreferences, prayer: String): Boolean {
        if (!fp.getBoolean("flutter.prayer_silence_${prayer}_enabled", true)) return false
        val before = safeInt(fp.all["flutter.prayer_silence_${prayer}_before_minutes"], -1)
        val after = safeInt(fp.all["flutter.prayer_silence_${prayer}_after_minutes"], -1)
        return before > 0 || after > 0
    }

    private fun modeName(mode: Int): String = when (mode) {
        AudioManager.RINGER_MODE_SILENT -> "silent"
        AudioManager.RINGER_MODE_VIBRATE -> "vibrate"
        AudioManager.RINGER_MODE_NORMAL -> "normal"
        else -> "unknown($mode)"
    }

    private fun fmtTime(ms: Long): String =
        SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US).format(Date(ms))

    /**
     * Hijri (day, month) for a civil date from the chosen system: the
     * Dart-written snapshot first (Dar Al-Ifta wins in Egyptian mode),
     * then the native helper. Null = unknown; extensions then simply
     * do not apply and the log says so.
     */
    private fun hijriDayMonth(context: Context, date: Date): Pair<Int, Int>? {
        val fp = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
        val key = "flutter.notification_hijri_" +
            SimpleDateFormat("yyyy-MM-dd", Locale.US).format(date)
        val parts = fp.getString(key, null)?.split(',')
        val day = parts?.getOrNull(0)?.toIntOrNull()
        val month = parts?.getOrNull(1)?.toIntOrNull()
        if (day != null && month != null && day in 1..30 && month in 1..12) {
            return day to month
        }
        val components = try {
            HijriCalendarHelper.getHijriDateComponents(context, date)
        } catch (_: Exception) {
            null
        } ?: return null
        return components.first to components.second
    }

    private fun occasionName(day: Int, month: Int): String? = when {
        month == 10 && day == 1 -> "eid_fitr"
        month == 12 && day == 9 -> "arafah"
        month == 12 && day == 10 -> "eid_adha"
        month == 1 && day == 10 -> "ashura"
        else -> null
    }

    private fun buildWindows(
        context: Context,
        now: Long,
        fp: SharedPreferences,
        config: Config,
    ): List<Window> {
        val rawWindows = mutableListOf<Window>()
        val base = Calendar.getInstance().apply {
            timeInMillis = now
            set(Calendar.HOUR_OF_DAY, 12)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }

        // Yesterday (midnight-crossing windows) through +3 days.
        for (dayOffset in -1..3) {
            val dateCalendar = (base.clone() as Calendar).apply {
                add(Calendar.DAY_OF_YEAR, dayOffset)
            }
            val times = try {
                NativePrayerManager.calculatePrayerTimes(context, dateCalendar.time)
            } catch (e: Exception) {
                NativeLogger.log(context, "PrayerSilence: prayer-time calculation failed: ${e.message}")
                null
            } ?: continue

            val hijri = if (config.ramadanEnabled || config.occasionsEnabled) {
                hijriDayMonth(context, dateCalendar.time)
            } else {
                null
            }
            if ((config.ramadanEnabled || config.occasionsEnabled) && hijri == null) {
                NativeLogger.log(
                    context,
                    "PrayerSilence: event=hijri_unavailable_for_extension " +
                        "date=${SimpleDateFormat("yyyy-MM-dd", Locale.US).format(dateCalendar.time)}",
                )
            }
            val isRamadan = hijri?.second == 9
            val occasion = hijri?.let { occasionName(it.first, it.second) }

            val prayerEpochs = listOf(
                "fajr" to times.fajr.time,
                "dhuhr" to times.dhuhr.time,
                "asr" to times.asr.time,
                "maghrib" to times.maghrib.time,
                "isha" to times.isha.time,
            )
            for ((prayerName, prayerEpoch) in prayerEpochs) {
                if (!fp.getBoolean("flutter.prayer_silence_${prayerName}_enabled", true)) {
                    continue
                }
                val ownBefore = safeInt(
                    fp.all["flutter.prayer_silence_${prayerName}_before_minutes"], -1,
                )
                val ownAfter = safeInt(
                    fp.all["flutter.prayer_silence_${prayerName}_after_minutes"], -1,
                )
                // Case 7: no native 180 cap on per-prayer values.
                val before = (if (ownBefore >= 0) ownBefore else config.beforeMinutes)
                    .coerceAtLeast(0)
                var after = (if (ownAfter >= 0) ownAfter else config.afterMinutes)
                    .coerceAtLeast(0)
                var label = prayerName
                var tillFajrEndMs: Long? = null
                if (config.ramadanEnabled && isRamadan && prayerName == "isha") {
                    // Case 9: uncapped extra, or whole night till Fajr.
                    after += config.ramadanExtraMinutes
                    label = "isha+ramadan_taraweeh"
                    if (config.ramadanTillFajr) {
                        tillFajrEndMs = try {
                            val nextDay = (dateCalendar.clone() as Calendar).apply {
                                add(Calendar.DAY_OF_YEAR, 1)
                            }
                            NativePrayerManager
                                .calculatePrayerTimes(context, nextDay.time)
                                ?.fajr?.time
                        } catch (e: Exception) {
                            NativeLogger.log(
                                context,
                                "PrayerSilence: till-Fajr calculation failed: ${e.message}",
                            )
                            null
                        }
                        if (tillFajrEndMs != null) label = "isha+ramadan_till_fajr"
                    }
                }
                if (config.occasionsEnabled && occasion != null && prayerName == "fajr") {
                    after += config.occasionsExtraMinutes
                    label = "fajr+$occasion"
                }
                val minuteAligned = prayerEpoch / MINUTE_MS * MINUTE_MS
                val start = minuteAligned - before * MINUTE_MS
                val end = tillFajrEndMs ?: (minuteAligned + after * MINUTE_MS)
                if (end > start) rawWindows.add(Window(start, end, label, minuteAligned))
            }
        }

        // Case 7: windows stay UNMERGED. Overlapping windows each
        // keep their own boundaries and cancel marker; reconcile
        // picks the latest-starting non-cancelled active window.
        return rawWindows.sortedBy { it.startMs }
    }

    /** True when Android lets us set silent ringer / DND filter. */
    fun hasNotificationPolicyAccess(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
            (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
                .isNotificationPolicyAccessGranted

    private fun reconcileRingerMode(
        context: Context,
        activeWindow: Window?,
        endReason: String,
    ) {
        val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val state = context.getSharedPreferences(NATIVE_PREFS, Context.MODE_PRIVATE)
        val managed = state.getBoolean(MANAGED_KEY, false)
        val kind = state.getString(MANAGED_KIND_KEY, null)
        val currentMode = audioManager.ringerMode
        val permission = hasNotificationPolicyAccess(context)
        val now = System.currentTimeMillis()
        val fp = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
        val config = readConfig(fp)

        if (activeWindow != null) {
            val windowEndMs = activeWindow.endMs
            if (managed) {
                if (!stillInManagedState(context, audioManager, state, kind)) {
                    handleManualRingerChangeIfNeeded(
                        context, "reconcile", currentMode,
                    )
                } else {
                    state.edit()
                        .putLong(MANAGED_START_KEY, activeWindow.startMs)
                        .putLong(MANAGED_UNTIL_KEY, windowEndMs)
                        .putString(MANAGED_PRAYER_KEY, activeWindow.prayer)
                        .apply()
                }
                return
            }
            // Manual silent/vibrate/DND is the user's own choice:
            // never claim it, never change it, never restore over it.
            val manualQuiet = when (config.mode) {
                "dnd_alarms" ->
                    SilentModePolicy.interruptionFilter(context) !=
                        NotificationManager.INTERRUPTION_FILTER_ALL ||
                        currentMode != AudioManager.RINGER_MODE_NORMAL
                else -> currentMode != AudioManager.RINGER_MODE_NORMAL
            }
            if (manualQuiet) {
                if (state.getLong(LAST_SKIP_WINDOW_KEY, -1L) != activeWindow.startMs) {
                    state.edit().putLong(LAST_SKIP_WINDOW_KEY, activeWindow.startMs).apply()
                    NativeLogger.log(
                        context,
                        "PrayerSilence: event=silence_skipped time=${fmtTime(now)} " +
                            "prayer=${activeWindow.prayer} mode=${config.mode} " +
                            "window=${fmtTime(activeWindow.startMs)}..${fmtTime(windowEndMs)} " +
                            "mode_before=${modeName(currentMode)} permission=$permission " +
                            "reason=user_already_quiet_manual_unchanged",
                    )
                }
                return
            }

            val needsPolicy = config.mode != "vibrate"
            if (!needsPolicy || permission) {
                try {
                    val originalFilter = SilentModePolicy.interruptionFilter(context)
                    noteAppRingerTransition(
                        state,
                        when (config.mode) {
                            "vibrate" -> AudioManager.RINGER_MODE_VIBRATE
                            "dnd_alarms" -> currentMode
                            else -> AudioManager.RINGER_MODE_SILENT
                        },
                    )
                    when (config.mode) {
                        "vibrate" -> audioManager.ringerMode =
                            AudioManager.RINGER_MODE_VIBRATE
                        "dnd_alarms" -> {
                            val nm = context.getSystemService(
                                Context.NOTIFICATION_SERVICE,
                            ) as NotificationManager
                            nm.setInterruptionFilter(
                                NotificationManager.INTERRUPTION_FILTER_ALARMS,
                            )
                        }
                        else -> audioManager.ringerMode =
                            AudioManager.RINGER_MODE_SILENT
                    }
                    state.edit()
                        .putInt(ORIGINAL_RINGER_MODE_KEY, currentMode)
                        .putInt(ORIGINAL_FILTER_KEY, originalFilter)
                        .putBoolean(MANAGED_KEY, true)
                        .putString(
                            MANAGED_KIND_KEY,
                            when (config.mode) {
                                "vibrate" -> "vibrate"
                                "dnd_alarms" -> "dnd"
                                else -> "ringer"
                            },
                        )
                        .putString(MANAGED_PRAYER_KEY, activeWindow.prayer)
                        .putLong(MANAGED_START_KEY, activeWindow.startMs)
                        .putLong(MANAGED_UNTIL_KEY, windowEndMs)
                        .putBoolean(NEEDS_PERMISSION_KEY, false)
                        .remove(MANUAL_QUIET_UNTIL_KEY)
                        .apply()
                    NativeLogger.log(
                        context,
                        "PrayerSilence: event=silence_start time=${fmtTime(now)} " +
                            "prayer=${activeWindow.prayer} " +
                            "prayer_time=${fmtTime(activeWindow.prayerMs)} " +
                            "window=${fmtTime(activeWindow.startMs)}..${fmtTime(windowEndMs)} " +
                            "mode=${config.mode} mode_before=${modeName(currentMode)} " +
                            "mode_after=${modeName(audioManager.ringerMode)} permission=$permission",
                    )
                    return
                } catch (e: Exception) {
                    NativeLogger.log(
                        context,
                        "PrayerSilence: event=silence_failed time=${fmtTime(now)} " +
                            "prayer=${activeWindow.prayer} mode=${config.mode} " +
                            "mode_before=${modeName(currentMode)} permission=$permission " +
                            "reason=apply_rejected error=${e.javaClass.simpleName}: ${e.message}",
                    )
                }
            }

            // No policy access: never fake it. Surface the prompt.
            state.edit().putBoolean(NEEDS_PERMISSION_KEY, true).apply()
            if (state.getLong(LAST_FAILURE_WINDOW_KEY, -1L) != activeWindow.startMs) {
                state.edit().putLong(LAST_FAILURE_WINDOW_KEY, activeWindow.startMs).apply()
                NativeLogger.log(
                    context,
                    "PrayerSilence: event=silence_failed time=${fmtTime(now)} " +
                        "prayer=${activeWindow.prayer} mode=${config.mode} " +
                        "window=${fmtTime(activeWindow.startMs)}..${fmtTime(windowEndMs)} " +
                        "mode_before=${modeName(currentMode)} permission=false " +
                        "reason=notification_policy_access_not_granted",
                )
            }
            return
        }

        if (!managed) return
        // Respect the recorded window end: a recomputation that finds
        // no active window must not end the silence early (Dec 26).
        val managedUntil = state.getLong(MANAGED_UNTIL_KEY, 0L)
        if (managedUntil > now && endReason == "window_end") {
            // (manual_cancelled_window / settings_changed fall
            // through to restoreManaged below.)
            NativeLogger.log(
                context,
                "PrayerSilence: event=silence_restore_deferred time=${fmtTime(now)} " +
                    "prayer=${state.getString(MANAGED_PRAYER_KEY, "unknown")} " +
                    "managed_until=${fmtTime(managedUntil)} " +
                    "reason=no_active_window_but_window_not_ended",
            )
            return
        }
        restoreManaged(context, state, endReason)
    }

    private fun restoreManaged(
        context: Context,
        state: SharedPreferences,
        endReason: String,
    ) {
        val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val kind = state.getString(MANAGED_KIND_KEY, null)
        val managedPrayer = state.getString(MANAGED_PRAYER_KEY, "unknown")
        val permission = hasNotificationPolicyAccess(context)
        val now = System.currentTimeMillis()
        val currentMode = audioManager.ringerMode
        noteAppRingerTransition(
            state,
            when (kind) {
                "dnd", "streams" -> currentMode
                else -> state.getInt(
                    ORIGINAL_RINGER_MODE_KEY,
                    AudioManager.RINGER_MODE_NORMAL,
                )
            },
        )
        try {
            when (kind) {
                "streams" -> {
                    if (audioManager.getStreamVolume(AudioManager.STREAM_RING) == 0) {
                        audioManager.setStreamVolume(
                            AudioManager.STREAM_RING,
                            state.getInt(ORIGINAL_RING_VOLUME_KEY, 1), 0,
                        )
                    }
                    if (audioManager.getStreamVolume(AudioManager.STREAM_NOTIFICATION) == 0) {
                        audioManager.setStreamVolume(
                            AudioManager.STREAM_NOTIFICATION,
                            state.getInt(ORIGINAL_NOTIF_VOLUME_KEY, 1), 0,
                        )
                    }
                }
                "dnd" -> {
                    // Only restore a filter still at our managed value;
                    // a manual DND change during the window wins.
                    if (SilentModePolicy.interruptionFilter(context) ==
                        NotificationManager.INTERRUPTION_FILTER_ALARMS
                    ) {
                        val nm = context.getSystemService(
                            Context.NOTIFICATION_SERVICE,
                        ) as NotificationManager
                        nm.setInterruptionFilter(
                            state.getInt(
                                ORIGINAL_FILTER_KEY,
                                NotificationManager.INTERRUPTION_FILTER_ALL,
                            ),
                        )
                    }
                }
                else -> {
                    val originalMode = state.getInt(
                        ORIGINAL_RINGER_MODE_KEY,
                        AudioManager.RINGER_MODE_NORMAL,
                    )
                    val managedMode = if (kind == "vibrate") {
                        AudioManager.RINGER_MODE_VIBRATE
                    } else {
                        AudioManager.RINGER_MODE_SILENT
                    }
                    if (audioManager.ringerMode == managedMode) {
                        audioManager.ringerMode = originalMode
                    }
                }
            }
            NativeLogger.log(
                context,
                "PrayerSilence: event=silence_end time=${fmtTime(now)} " +
                    "prayer=$managedPrayer kind=$kind " +
                    "mode_before=${modeName(currentMode)} " +
                    "mode_after=${modeName(audioManager.ringerMode)} " +
                    "restored_original=${modeName(state.getInt(ORIGINAL_RINGER_MODE_KEY, AudioManager.RINGER_MODE_NORMAL))} " +
                    "permission=$permission reason=$endReason",
            )
            clearManaged(state)
        } catch (e: Exception) {
            NativeLogger.log(
                context,
                "PrayerSilence: event=silence_restore_failed time=${fmtTime(now)} " +
                    "prayer=$managedPrayer kind=$kind " +
                    "mode_now=${modeName(audioManager.ringerMode)} " +
                    "permission=$permission reason=$endReason " +
                    "error=${e.javaClass.simpleName}: ${e.message}",
            )
        }
    }

    private fun clearManaged(state: SharedPreferences) {
        state.edit()
            .remove(MANAGED_KEY)
            .remove(MANAGED_KIND_KEY)
            .remove(MANAGED_UNTIL_KEY)
            .remove(ORIGINAL_RINGER_MODE_KEY)
            .remove(ORIGINAL_FILTER_KEY)
            .remove(ORIGINAL_RING_VOLUME_KEY)
            .remove(ORIGINAL_NOTIF_VOLUME_KEY)
            .remove(MANAGED_PRAYER_KEY)
            .remove(MANAGED_START_KEY)
            .apply()
    }

    private fun cancelRedundantEndAlarms(context: Context, alarmManager: AlarmManager) {
        for (alarmId in listOf(REDUNDANT_END_ALARM_ID, REDUNDANT_END_LATE_ALARM_ID)) {
            val pendingIntent = PendingIntent.getBroadcast(
                context,
                alarmId,
                boundaryIntent(context, alarmId),
                PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
            ) ?: continue
            alarmManager.cancel(pendingIntent)
            pendingIntent.cancel()
            NativeLogger.logEvent(context, "silence_boundary_cancelled", mapOf("alarmId" to alarmId, "type" to "prayer_silence_boundary", "reason" to "redundant_end_replaced", "existed" to true))
        }
    }

    /** Undo a DND state managed by the preceding app version. */
    private fun restoreLegacyDnd(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        val state = context.getSharedPreferences(NATIVE_PREFS, Context.MODE_PRIVATE)
        if (!state.getBoolean(LEGACY_MANAGED_DND_KEY, false)) return
        try {
            val manager = context.getSystemService(
                Context.NOTIFICATION_SERVICE,
            ) as NotificationManager
            if (!manager.isNotificationPolicyAccessGranted) return
            if (manager.currentInterruptionFilter ==
                NotificationManager.INTERRUPTION_FILTER_ALARMS
            ) {
                val originalFilter = state.getInt(
                    LEGACY_ORIGINAL_FILTER_KEY,
                    NotificationManager.INTERRUPTION_FILTER_ALL,
                )
                manager.setInterruptionFilter(originalFilter)
                NativeLogger.log(context, "PrayerSilence: restored legacy DND filter $originalFilter")
            }
            state.edit()
                .remove(LEGACY_MANAGED_DND_KEY)
                .remove(LEGACY_ORIGINAL_FILTER_KEY)
                .apply()
        } catch (e: Exception) {
            NativeLogger.log(context, "PrayerSilence: unable to restore legacy DND state: ${e.message}")
        }
    }

    private fun scheduleBoundary(
        context: Context,
        alarmManager: AlarmManager,
        alarmId: Int,
        triggerAt: Long,
    ): String {
        val pendingIntent = PendingIntent.getBroadcast(
            context,
            alarmId,
            boundaryIntent(context, alarmId),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        return try {
            // Alarm-clock exactness: a late end boundary is a phone
            // left silent; a late start is a ringing phone in prayer.
            val outcome = ExactAlarmScheduler.schedule(context, triggerAt, pendingIntent)
            NativeLogger.logEvent(
                context, "alarm_scheduled",
                mapOf("alarmId" to alarmId, "type" to "prayer_silence_boundary", "nextEpoch" to triggerAt, "exact" to outcome.exact, "method" to outcome.method, "reason" to (outcome.reason ?: "exact_access_granted")),
            )
            if (outcome.exact) "exact" else "inexact"
        } catch (fallback: Exception) {
            NativeLogger.logFailure(context, "alarm_schedule_failed", fallback, mapOf("alarmId" to alarmId, "type" to "prayer_silence_boundary", "nextEpoch" to triggerAt))
            "failed"
        }
    }

    private fun cancelBoundaries(context: Context, alarmManager: AlarmManager, bank: Int) {
        val first = FIRST_ALARM_ID + bank * MAX_BOUNDARY_ALARMS
        for (alarmId in first until first + MAX_BOUNDARY_ALARMS) {
            val pendingIntent = PendingIntent.getBroadcast(
                context,
                alarmId,
                boundaryIntent(context, alarmId),
                PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
            ) ?: continue
            alarmManager.cancel(pendingIntent)
            pendingIntent.cancel()
            NativeLogger.logEvent(context, "silence_boundary_cancelled", mapOf("alarmId" to alarmId, "type" to "prayer_silence_boundary", "bank" to bank, "reason" to "boundary_reschedule", "existed" to true))
        }
    }

    private fun boundaryIntent(context: Context, alarmId: Int, scheduledEpoch: Long = -1L): Intent =
        Intent(context, AlarmReceiver::class.java).apply {
            action = BOUNDARY_ACTION
            putExtra("alarm_id", alarmId)
            putExtra("payload", BOUNDARY_PAYLOAD)
            if (scheduledEpoch > 0) putExtra("scheduled_epoch", scheduledEpoch)
        }

    private fun safeInt(value: Any?, default: Int): Int = when (value) {
        is Int -> value
        is Long -> value.toInt()
        is Float -> value.toInt()
        is Double -> value.toInt()
        is String -> value.toIntOrNull() ?: default
        else -> default
    }
}
