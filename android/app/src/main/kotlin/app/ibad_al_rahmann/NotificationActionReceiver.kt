package app.ibad_al_rahmann

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class NotificationActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action
        if (action == "STOP_SOUND") {
            val targetId = intent.getIntExtra("notification_id", -1)
            NativeLogger.log(context, "NotificationActionReceiver: STOP_SOUND clicked target=$targetId. Stopping audio without dismissing notification.")
            val serviceIntent = Intent(context, AdhanSoundService::class.java).apply {
                this.action = "STOP_SOUND"
                if (targetId != -1) putExtra("notification_id", targetId)
            }
            // STOP via startService only — never promote an FGS to stop it.
            try { context.startService(serviceIntent) } catch (e: Exception) { NativeLogger.logFailure(context, "notification_stop_service_failed", e) }
        }
    }
}
