package app.ibad_al_rahmann

import android.content.Context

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
 * from older app versions.
 *
 * Rule 43: this function keeps only the legacy sweep — and it now
 * cancels AND wipes every alarm_<id>_* pref for the retired ranges
 * (2000-2007 old native night/Ramadan engine, 720-729 old fasting,
 * 2350-2362 old Kahf/salawat). Cancelling without wiping let
 * rescheduleAllAlarms re-arm them on boot/app-open (qiyam 2002 next
 * to Dart 2551-2557, suhoor 2007 next to Dart 410-412).
 */
object NativeEventScheduler {

    fun scheduleEvents(context: Context, todayEpochs: LongArray, tomorrowFajrEpoch: Long) {
        val wiped = AlarmIdPolicy.cancelAndWipe(context, AlarmIdPolicy.legacySweepIds)
        if (wiped > 0) {
            NativeLogger.log(
                context,
                "NativeEventScheduler: legacy sweep cancelled+wiped $wiped alarm(s) " +
                    "(2000-2007, 720-729, 2350-2362)",
            )
        }
    }
}
