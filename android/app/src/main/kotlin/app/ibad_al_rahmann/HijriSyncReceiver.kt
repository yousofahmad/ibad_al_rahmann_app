package app.ibad_al_rahmann

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Receives only system/date events for the isolated Hijri synchronization flow. */
class HijriSyncReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: run {
            NativeLogger.logEvent(context, "hijri_receiver_skipped", mapOf("reason" to "missing_action"))
            return
        }
        val scheduledEpoch = intent.getLongExtra("scheduled_epoch", 0L)
        val firedAt = System.currentTimeMillis()
        NativeLogger.logEvent(
            context,
            "hijri_receiver_fired",
            mapOf(
                "action" to action.substringAfterLast('.'),
                "type" to if (action == HijriSyncScheduler.ACTION_MIDNIGHT_CHECK) {
                    "hijri_midnight_check"
                } else {
                    "hijri_system_event"
                },
                "scheduledEpoch" to scheduledEpoch,
                "firedAt" to firedAt,
                "driftMs" to if (scheduledEpoch > 0L) firedAt - scheduledEpoch else -1L,
                "late" to (scheduledEpoch > 0L && firedAt - scheduledEpoch > 5_000L),
            ),
        )
        if (action == HijriSyncScheduler.ACTION_MIDNIGHT_CHECK) {
            HijriSyncScheduler.onMidnightAlarm(context)
        } else {
            HijriSyncScheduler.onSystemEvent(context, action)
        }
    }
}
