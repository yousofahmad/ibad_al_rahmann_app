package app.ibad_al_rahmann

import android.content.Context
import android.media.AudioManager

/**
 * مسئول عن إدارة مستويات الصوت للجهاز أثناء تشغيل الأذان/التنبيه.
 *
 * Cases 3/4 (conflicts audit):
 * - applySettings NEVER flips the ringer mode. The old
 *   bypassSilent flip to NORMAL (and its restore) raced the
 *   prayer-silence reconcile and could cancel a managed window
 *   early / fight a manual change. The player sounds on its
 *   selected stream regardless of the ringer; SilentModePolicy
 *   is the only gate.
 * - restoreState puts a stream volume back ONLY when the current
 *   value is still exactly the value this manager applied. If the
 *   user changed the volume during playback, their value wins.
 * - Speakerphone / audio mode are never touched (touching them
 *   could disturb an ongoing call, case 19).
 */
class AudioVolumeManager(private val context: Context) {
    private val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    /** Original volume per stream, captured before we change it. */
    private val originalVolumes = mutableMapOf<Int, Int>()

    /** Value we applied per stream; restore only if still current. */
    private val appliedVolumes = mutableMapOf<Int, Int>()

    private var isStateCaptured = false

    /**
     * يلتقط الحالة الحالية للجهاز.
     */
    fun captureState() {
        if (isStateCaptured) {
            NativeLogger.logEvent(context, "audio_volume_capture_skipped", mapOf("reason" to "already_captured"))
            return
        }
        originalVolumes.clear()
        appliedVolumes.clear()
        isStateCaptured = true
        NativeLogger.logEvent(context, "audio_volume_state_captured")
    }

    private fun rememberOriginal(stream: Int) {
        if (!originalVolumes.containsKey(stream)) {
            originalVolumes[stream] = audioManager.getStreamVolume(stream)
        }
    }

    /**
     * Record a volume change made by the caller (e.g. the adhan
     * zero-volume raise in PrayerNotificationService) so
     * restoreState can put the original back — but only while the
     * current value is still [appliedValue] (case 4).
     */
    fun noteAppliedVolume(stream: Int, originalValue: Int, appliedValue: Int) {
        if (!isStateCaptured) captureState()
        if (!originalVolumes.containsKey(stream)) {
            originalVolumes[stream] = originalValue
        }
        appliedVolumes[stream] = appliedValue
    }

    /**
     * يطبق إعدادات المستخدم (مستوى الصوت المخصص على القناة المختارة).
     * [bypassSilent]/[forceSpeaker] are kept for call-site
     * compatibility but deliberately do NOT touch the ringer or
     * speakerphone here (case 3; speaker+headset routing is the
     * player's preferred-device job, case 22).
     */
    fun applySettings(
        targetVolumePercent: Int,
        bypassSilent: Boolean,
        forceSpeaker: Boolean,
        stream: Int = AudioManager.STREAM_ALARM,
    ) {
        if (!isStateCaptured) captureState()
        if (targetVolumePercent < 0) {
            NativeLogger.logEvent(
                context, "audio_volume_apply_skipped",
                mapOf("stream" to stream, "reason" to "no_custom_volume"),
            )
            return
        }
        try {
            val maxVol = audioManager.getStreamMaxVolume(stream)
            val targetVol = if (targetVolumePercent > 0) {
                (maxVol * (targetVolumePercent / 100.0)).toInt().coerceIn(1, maxVol)
            } else {
                0
            }
            rememberOriginal(stream)
            audioManager.setStreamVolume(stream, targetVol, 0)
            appliedVolumes[stream] = targetVol
            NativeLogger.log(
                context,
                "AudioVolumeManager: applied custom volume stream=$stream " +
                    "percent=$targetVolumePercent value=$targetVol/$maxVol " +
                    "bypassSilent=$bypassSilent forceSpeaker=$forceSpeaker ringerUntouched=true",
            )
        } catch (e: Exception) {
            NativeLogger.log(
                context,
                "AudioVolumeManager: applySettings failed stream=$stream " +
                    "error=${e.javaClass.simpleName}: ${e.message}",
            )
        }
    }

    /**
     * يسترجع الحالة الأصلية — فقط للقيم التي ما زالت كما طبّقناها.
     */
    fun restoreState() {
        if (!isStateCaptured) {
            NativeLogger.logEvent(context, "audio_volume_restore_skipped", mapOf("reason" to "no_captured_state"))
            return
        }
        for ((stream, appliedValue) in appliedVolumes) {
            try {
                val current = audioManager.getStreamVolume(stream)
                val original = originalVolumes[stream]
                if (original != null && current == appliedValue) {
                    audioManager.setStreamVolume(stream, original, 0)
                    NativeLogger.logEvent(
                        context, "audio_volume_restored",
                        mapOf("stream" to stream, "value" to original),
                    )
                } else if (original != null) {
                    // User changed it during playback: their value wins.
                    NativeLogger.log(
                        context,
                        "AudioVolumeManager: restore skipped stream=$stream " +
                            "current=$current applied=$appliedValue original=$original " +
                            "reason=user_changed_during_playback",
                    )
                }
            } catch (e: Exception) {
                NativeLogger.log(
                    context,
                    "AudioVolumeManager: restore failed stream=$stream " +
                        "error=${e.javaClass.simpleName}: ${e.message}",
                )
            }
        }
        originalVolumes.clear()
        appliedVolumes.clear()
        isStateCaptured = false
    }
}
