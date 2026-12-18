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
 * - overrideSilent ON  -> play (that is what the toggle means).
 * - prayer-silence-managed window ACTIVE (the app itself silenced
 *   the ringer around the prayer; adhan/iqama/pre-adhan only,
 *   caller-scoped) -> play despite ringer silent, but a manual
 *   DND (NONE / PRIORITY_ONLY) is still honoured.
 * - ringer SILENT or VIBRATE -> no sound.
 * - DND NONE or PRIORITY_ONLY -> no sound. DND ALARMS_ONLY ->
 *   play: the user explicitly allowed alarms. ALL/UNKNOWN -> play.
 * - otherwise -> play.
 *
 * The notification itself is always posted by callers; this only
 * decides audio. Vibration: allowed in vibrate mode, never in
 * ringer-silent or DND-NONE.
 */
object SilentModePolicy {

    enum class Decision { PLAY, APP_SILENT, RINGER_SILENT, RINGER_VIBRATE, DND }

    fun decide(
        soundName: String,
        ringerMode: Int,
        interruptionFilter: Int,
        overrideSilent: Boolean,
        prayerSilenceManagedActive: Boolean = false,
    ): Decision {
        val clean = soundName.replace(".mp3", "").lowercase().trim()
        if (clean.isEmpty() || clean == "none" || clean == "null" ||
            clean == "silent_notif" || clean == "silent" || clean == "ruqyah"
        ) {
            return Decision.APP_SILENT
        }
        if (overrideSilent) return Decision.PLAY

        val dndBlocks = interruptionFilter == NotificationManager.INTERRUPTION_FILTER_NONE ||
            interruptionFilter == NotificationManager.INTERRUPTION_FILTER_PRIORITY
        if (dndBlocks) return Decision.DND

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
     * is still running. The managed flag carries an expiry
     * (prayer_silence_managed_until_ms); a legacy flag without an
     * expiry, or one past it, is stale — it must never turn a later
     * MANUAL silent into an audible adhan. Stale state is cleared.
     */
    fun prayerSilenceManagedActive(context: Context, nowMs: Long = System.currentTimeMillis()): Boolean {
        val prefs = context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
        if (!prefs.getBoolean("prayer_silence_managed_ringer_mode", false)) return false
        val untilMs = prefs.getLong("prayer_silence_managed_until_ms", 0L)
        if (untilMs > nowMs) return true
        prefs.edit()
            .remove("prayer_silence_managed_ringer_mode")
            .remove("prayer_silence_managed_until_ms")
            .remove("prayer_silence_original_ringer_mode")
            .apply()
        NativeLogger.log(
            context,
            "SilentModePolicy: cleared stale prayer-silence managed flag (untilMs=$untilMs now=$nowMs)",
        )
        return false
    }
}
