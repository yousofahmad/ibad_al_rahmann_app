package app.ibad_al_rahmann

import android.app.NotificationManager
import android.content.Context
import android.media.AudioManager
import android.os.Build

/**
 * Central silent-mode decision for EVERY notification sound
 * (adhan, iqama, pre-adhan, salawat, azkar, reminders).
 *
 * Yousef, 2026-12-18: phone on silent + «تخطي الوضع الصامت»
 * (override_silent_mode) NOT enabled => NO sound, even though the
 * player uses USAGE_ALARM/STREAM_ALARM, which Android itself never
 * mutes for ringer-silent or DND. The gate must therefore be
 * explicit and central — the alarm stream is not a gate.
 *
 * Matrix (app-silent sound always wins, even over bypass):
 * - in a phone call -> no sound (visual + vibration only, case 19),
 *   even over both overrides: never blast into a call.
 * - DND NONE or PRIORITY_ONLY -> no sound unless the SEPARATE
 *   override_dnd_mode toggle is ON (cases 11/12). The silent
 *   override does NOT cross DND, and the DND override does NOT
 *   cross ringer silent/vibrate. DND ALARMS_ONLY -> play: the
 *   user explicitly allowed alarms. ALL/UNKNOWN -> play.
 * - overrideSilent ON  -> play despite ringer silent/vibrate.
 * - prayer-silence-managed window ACTIVE *and the live ringer/filter
 *   still exactly matches what the app applied* -> EVERY app sound
 *   plays despite the app-set ringer (case 8, not adhan-only).
 *   ANY manual ringer change after app silence starts cancels the
 *   app window entirely (no restore over the user); manual
 *   silent/vibrate then suppresses every sound, even over
 *   override_silent_mode, until that window would have ended.
 * - ringer SILENT or VIBRATE -> no sound.
 * - otherwise -> play.
 *
 * The notification itself is always posted by callers; this only
 * decides audio. Vibration (case 14): vibrate mode vibrates for
 * everything (including sound=none/ruqyah and unlock salawat),
 * ringer-silent and DND-NONE never vibrate.
 */
object SilentModePolicy {

    enum class Decision { PLAY, APP_SILENT, RINGER_SILENT, RINGER_VIBRATE, DND, IN_CALL }

    fun decide(
        soundName: String,
        ringerMode: Int,
        interruptionFilter: Int,
        overrideSilent: Boolean,
        prayerSilenceManagedActive: Boolean = false,
        overrideDnd: Boolean = false,
        inCall: Boolean = false,
        manualQuietOverrideActive: Boolean = false,
    ): Decision {
        val clean = soundName.replace(".mp3", "").lowercase().trim()
        if (clean.isEmpty() || clean == "none" || clean == "null" ||
            clean == "silent_notif" || clean == "silent" || clean == "ruqyah"
        ) {
            return Decision.APP_SILENT
        }
        if (inCall) return Decision.IN_CALL

        val dndBlocks = interruptionFilter == NotificationManager.INTERRUPTION_FILTER_NONE ||
            interruptionFilter == NotificationManager.INTERRUPTION_FILTER_PRIORITY
        if (dndBlocks && !overrideDnd) return Decision.DND

        if (manualQuietOverrideActive) {
            return when (ringerMode) {
                AudioManager.RINGER_MODE_SILENT -> Decision.RINGER_SILENT
                AudioManager.RINGER_MODE_VIBRATE -> Decision.RINGER_VIBRATE
                else -> Decision.PLAY
            }
        }
        if (overrideSilent) return Decision.PLAY
        if (prayerSilenceManagedActive) return Decision.PLAY

        return when (ringerMode) {
            AudioManager.RINGER_MODE_SILENT -> Decision.RINGER_SILENT
            AudioManager.RINGER_MODE_VIBRATE -> Decision.RINGER_VIBRATE
            else -> Decision.PLAY
        }
    }

    fun vibrationAllowed(ringerMode: Int, interruptionFilter: Int): Boolean =
        ringerMode != AudioManager.RINGER_MODE_SILENT &&
            interruptionFilter != NotificationManager.INTERRUPTION_FILTER_NONE

    /** Cellular (MODE_IN_CALL) or VoIP (MODE_IN_COMMUNICATION) call. */
    fun inCall(context: Context): Boolean {
        val mode = (context.getSystemService(Context.AUDIO_SERVICE) as AudioManager).mode
        return mode == AudioManager.MODE_IN_CALL ||
            mode == AudioManager.MODE_IN_COMMUNICATION
    }

    fun ringerMode(context: Context): Int =
        (context.getSystemService(Context.AUDIO_SERVICE) as AudioManager).ringerMode

    fun interruptionFilter(context: Context): Int =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
                .currentInterruptionFilter
        } else {
            NotificationManager.INTERRUPTION_FILTER_ALL
        }

    /**
     * True only while a prayer-silence window the app itself applied
     * is still running AND the live state still exactly matches the
     * app-applied state. The expiry alone is not enough: app vibrate
     * followed by a manual switch to silent used to keep returning
     * true, so the sound played in manual silent. A mismatch is
     * handed to PrayerSilenceScheduler, which cancels the whole app
     * window without restoring over the user and stops current
     * sound for manual silent/vibrate. A legacy/expired flag is
     * stale and is restored (lost end boundary), never trusted.
     */
    fun prayerSilenceManagedActive(context: Context, nowMs: Long = System.currentTimeMillis()): Boolean {
        val prefs = context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
        if (!prefs.getBoolean("prayer_silence_managed_ringer_mode", false)) return false
        val untilMs = prefs.getLong("prayer_silence_managed_until_ms", 0L)
        if (untilMs <= nowMs) {
            PrayerSilenceScheduler.restoreStaleManaged(context, "silent_mode_policy_check")
            return false
        }
        return PrayerSilenceScheduler.handleManualRingerChangeIfNeeded(
            context, "silent_mode_policy_gate",
        )
    }

    fun manualQuietOverrideActive(context: Context): Boolean =
        PrayerSilenceScheduler.manualQuietOverrideActive(context)
}
