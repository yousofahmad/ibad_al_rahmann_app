package app.ibad_al_rahmann

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator

object AudioVibrationManager {
    // One natural, gentle pulse for every notification/sound.
    // Yousef 2026-12-29: the old 500-300-500 full-strength double
    // buzz was tiring; never repeat it or raise this back to
    // DEFAULT_AMPLITUDE.
    const val GENTLE_VIBRATION_MS = 220L
    const val GENTLE_VIBRATION_AMPLITUDE = 110
    val GENTLE_VIBRATION_PATTERN = longArrayOf(0, GENTLE_VIBRATION_MS)

    
    /**
     * يقيم حالة الصوت والاهتزاز بدقة بناءً على القواعد الصارمة:
     * 1. صوت التطبيق صامت ("none", "silent_notif", "silent", "ruqyah") -> لا صوت إطلاقاً (false).
     * 2. الموبايل في وضع صامت (RINGER_MODE_SILENT) -> لا صوت إطلاقاً (false)،
     *    إلا إذا كان overrideSilent = true (مثلاً: الأذان يجب أن يُسمَع حتى
     *    أثناء نافذة "إسكات الصلاة" التي تُصمِت الرنين حول وقت الصلاة).
     * 3. الموبايل في وضع اهتزاز (RINGER_MODE_VIBRATE) -> لا صوت إطلاقاً (false)،
     *    إلا إذا كان overrideSilent = true.
     * 4. بخلاف ذلك (وضع رنين عادي + صوت غير صامت) -> السماح بتشغيل الصوت (true).
     */
    fun evaluateAudioVibrationState(
        context: Context,
        soundName: String,
        overrideSilent: Boolean = false,
        prayerSilenceManagedActive: Boolean = false,
        overrideDnd: Boolean = false,
    ): SilentModePolicy.Decision {
        val ringerMode = SilentModePolicy.ringerMode(context)
        val filter = SilentModePolicy.interruptionFilter(context)
        val decision = SilentModePolicy.decide(
            soundName, ringerMode, filter, overrideSilent,
            prayerSilenceManagedActive, overrideDnd,
            inCall = SilentModePolicy.inCall(context),
            manualQuietOverrideActive =
                SilentModePolicy.manualQuietOverrideActive(context),
        )
        NativeLogger.logEvent(
            context, "silent_mode_decision",
            mapOf(
                "decision" to decision.name,
                "ringerMode" to ringerMode,
                "interruptionFilter" to filter,
                "overrideSilent" to overrideSilent,
                "overrideDnd" to overrideDnd,
                "prayerSilenceManagedActive" to prayerSilenceManagedActive,
                "manualQuietOverrideActive" to
                    SilentModePolicy.manualQuietOverrideActive(context),
                "reason" to when (decision) {
                    SilentModePolicy.Decision.RINGER_SILENT ->
                        "manual_or_ringer_silent_no_sound"
                    SilentModePolicy.Decision.RINGER_VIBRATE ->
                        "manual_or_ringer_vibrate_no_sound"
                    SilentModePolicy.Decision.DND -> "dnd_no_sound"
                    SilentModePolicy.Decision.IN_CALL -> "in_call_no_sound"
                    SilentModePolicy.Decision.APP_SILENT -> "app_silent_sound"
                    SilentModePolicy.Decision.PLAY -> "allowed"
                },
            ),
        )
        // Case 14: vibrate mode vibrates for EVERYTHING — including
        // sound=none/ruqyah and sounds that still play via an
        // override — and case 19: in-call is visual + vibration.
        // Ringer-silent / DND-NONE never vibrate (vibrationAllowed).
        val shouldVibrate = SilentModePolicy.vibrationAllowed(ringerMode, filter) &&
            (ringerMode == android.media.AudioManager.RINGER_MODE_VIBRATE ||
                decision == SilentModePolicy.Decision.IN_CALL)
        if (shouldVibrate) {
            triggerVibration(context)
        } else {
            NativeLogger.logEvent(
                context, "vibration_skipped",
                mapOf("decision" to decision.name, "ringerMode" to ringerMode, "interruptionFilter" to filter),
            )
        }
        return decision
    }

    /**
     * Vibration for paths that never reach evaluate (sound=none
     * early return, unlock salawat): same case-14/19 rule.
     */
    fun vibrateIfAllowed(context: Context, inCall: Boolean = SilentModePolicy.inCall(context)) {
        val ringerMode = SilentModePolicy.ringerMode(context)
        val filter = SilentModePolicy.interruptionFilter(context)
        if (SilentModePolicy.vibrationAllowed(ringerMode, filter) &&
            (ringerMode == android.media.AudioManager.RINGER_MODE_VIBRATE || inCall)
        ) {
            triggerVibration(context)
        } else {
            NativeLogger.logEvent(
                context, "vibration_skipped",
                mapOf("ringerMode" to ringerMode, "interruptionFilter" to filter, "inCall" to inCall),
            )
        }
    }

    private fun triggerVibration(context: Context) {
        try {
            val vibrator = context.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vibrator.vibrate(
                    VibrationEffect.createOneShot(
                        GENTLE_VIBRATION_MS,
                        GENTLE_VIBRATION_AMPLITUDE,
                    ),
                )
            } else {
                @Suppress("DEPRECATION")
                vibrator.vibrate(GENTLE_VIBRATION_MS)
            }
            NativeLogger.logEvent(
                context, "vibration_triggered",
                mapOf(
                    "pattern" to "gentle_single",
                    "durationMs" to GENTLE_VIBRATION_MS,
                    "amplitude" to GENTLE_VIBRATION_AMPLITUDE,
                ),
            )
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "vibration_failed", e)
        }
    }
}
