package app.ibad_al_rahmann

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent

/**
 * Native event scheduling boundary. Seasonal/night/fasting notifications are
 * owned by Flutter notification_service; keeping a second native owner caused
 * duplicate notifications.
 *
 * P3-1: this object no longer arms the midnight refresh. It used to schedule
 * its own 9999 alarm (00:00:01, payload "sync_only") while
 * WidgetUpdateHelper.scheduleMidnightRefresh armed a second 9999 (00:01,
 * full refresh) — PendingIntent identity ignores extras, so
 * FLAG_UPDATE_CURRENT let whichever ran last silently replace the other.
 * WidgetUpdateHelper is now the single owner of 9999 (armed from every
 * scheduleToday run and re-armed by the 9999 branch itself); the
 * "sync_only" branch in AlarmReceiver is kept only for stale intents
 * from older app versions. This function keeps only the legacy
 * 2000-2007 cleanup.
 */
object NativeEventScheduler {
    private val LEGACY_EVENT_IDS = 2000..2007

    fun scheduleEvents(context: Context, todayEpochs: LongArray, tomorrowFajrEpoch: Long) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager

        // Remove alarms created by the former native night/Ramadan/Arafah engine.
        // Use the same explicit receiver identity as scheduleSingleAlarm so the
        // cancellation also works after an app upgrade.
        for (id in LEGACY_EVENT_IDS) {
            val intent = Intent(context, AlarmReceiver::class.java)
            val pendingIntent = PendingIntent.getBroadcast(
                context, id, intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE
            )
            if (pendingIntent != null) {
                alarmManager.cancel(pendingIntent)
                pendingIntent.cancel()
            }
            try {
                val legacyIntent = Intent().setClassName(
                    context, "com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver"
                )
                val legacyPendingIntent = PendingIntent.getBroadcast(
                    context, id, legacyIntent,
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE
                )
                if (legacyPendingIntent != null) {
                    alarmManager.cancel(legacyPendingIntent)
                    legacyPendingIntent.cancel()
                }
            } catch (_: Exception) { }
        }
    }
}
