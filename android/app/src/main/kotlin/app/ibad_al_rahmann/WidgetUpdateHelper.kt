package app.ibad_al_rahmann

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import es.antonborri.home_widget.HomeWidgetPlugin

/**
 * Helper that reads stored prayer data (written by Flutter's HomeWidgetService)
 * and pushes fresh data to the persistent notification + all home-screen widgets.
 *
 * Called from AlarmReceiver when a prayer alarm (adhan) fires so the
 * notification & widgets automatically move to the next prayer without
 * needing the Flutter app to be in the foreground.
 */
object WidgetUpdateHelper {

    // Prayer IDs that map to fajr(0), dhuhr(1), asr(2), maghrib(3), isha(4)
    // Alarm IDs: 100=Fajr, 101=Sunrise, 102=Dhuhr, 103=Asr, 104=Maghrib, 105=Isha
    fun prayerIndexFromAlarmId(alarmId: Int): Int {
        return when (alarmId) {
            100 -> 0  // Fajr  -> next is Dhuhr (1) [or Sunrise]
            101 -> 1  // Sunrise -> next is Dhuhr (1)
            102 -> 1  // Dhuhr -> next is Asr (2)
            103 -> 2  // Asr -> next is Maghrib (3)
            104 -> 3  // Maghrib -> next is Isha (4)
            105 -> 4  // Isha -> next is Fajr (0) tomorrow
            else -> -1
        }
    }

    fun nextPrayerIndex(currentAlarmId: Int): Int {
        return when (currentAlarmId) {
            100 -> 1  // After Fajr adhan  → next is Dhuhr
            101 -> 1  // After Sunrise     → next is Dhuhr
            102 -> 2  // After Dhuhr adhan → next is Asr
            103 -> 3  // After Asr adhan   → next is Maghrib
            104 -> 4  // After Maghrib adhan → next is Isha
            105 -> 0  // After Isha adhan  → next is Fajr (tomorrow)
            else -> -1
        }
    }

    fun nextPrayerName(nextIndex: Int): String {
        return when (nextIndex) {
            0 -> "الفجر"
            1 -> "الظهر"
            2 -> "العصر"
            3 -> "المغرب"
            4 -> "العشاء"
            else -> ""
        }
    }

    fun nextPrayerTimeKey(nextIndex: Int): String {
        return when (nextIndex) {
            0 -> "fajr_time"
            1 -> "dhuhr_time"
            2 -> "asr_time"
            3 -> "maghrib_time"
            4 -> "isha_time"
            else -> ""
        }
    }

    /**
     * Called when a prayer alarm fires. Updates the persistent notification
     * and all widget providers with the next prayer info.
     */
    fun onPrayerAlarmFired(context: Context, alarmId: Int) {
        try {
            PrayerDataPatcher.patchTodayEpochsFrom30d(context)
            NativeHijriHelper.updateNativeHijriDate(context)
            
            val activeWidgetData = context.getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)
            val now = System.currentTimeMillis()

            // 1) Evaluate the new targeted prayer epoch based solely on current time + native logic
            val fEpoch = activeWidgetData.getLong("fajr_epoch", 0L)
            val dEpoch = activeWidgetData.getLong("dhuhr_epoch", 0L)
            val aEpoch = activeWidgetData.getLong("asr_epoch", 0L)
            val mEpoch = activeWidgetData.getLong("maghrib_epoch", 0L)
            val iEpoch = activeWidgetData.getLong("isha_epoch", 0L)

            if (fEpoch == 0L) {
                // No prayer data yet — still refresh the widgets so the
                // dhikr-of-the-day (which needs no prayer data) rolls
                // over at midnight instead of going stale.
                updateWidgets(context)
                return
            }

            val epochs = longArrayOf(fEpoch, dEpoch, aEpoch, mEpoch, iEpoch)
            val nextTargetEpoch = PrayerWidgetSchedule.nextUpcomingPrayer(
                nowMillis = now,
                prayerEpochs = epochs,
                nextFajrEpochMillis = activeWidgetData.getLong("next_fajr_epoch", 0L),
            )?.epochMillis ?: return

            // 2) Update all home-screen widgets
            updateWidgets(context)

            // 3) Update persistent notification if enabled
            val isNotificationEnabled = activeWidgetData.getBoolean("persistent_notification_enabled", true)
            if (isNotificationEnabled) {
                updateNotification(context)
            }

            // 4) Schedule NEXT autonomous update alarm
            scheduleNextWidgetUpdate(context, nextTargetEpoch)
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "widget_update_failed", e)
        }
    }

    private fun updateWidgets(context: Context) {
        try {
            val appWidgetManager = AppWidgetManager.getInstance(context)
            // Tasbih + dhikr included: the midnight refresh (alarm
            // 9999 -> onPrayerAlarmFired) is what rolls the
            // dhikr-of-the-day over to the new day.
            val providers = arrayOf(
                // Case 37: the small widget was missing here, so it
                // never got the midnight/prayer refresh broadcasts.
                PrayerWidgetProvider::class.java,
                PrayerWidgetLargeProvider::class.java,
                PrayerWidgetWideProvider::class.java,
                TasbihWidgetProvider::class.java,
                DhikrWidgetProvider::class.java,
            )
            for (provider in providers) {
                val ids = appWidgetManager.getAppWidgetIds(ComponentName(context, provider))
                if (ids.isNotEmpty()) {
                    val intent = Intent(context, provider).apply {
                        action = AppWidgetManager.ACTION_APPWIDGET_UPDATE
                        putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
                    }
                    context.sendBroadcast(intent)
                }
            }
        } catch (e: Exception) { NativeLogger.logFailure(context, "widget_broadcast_failed", e) }
    }

    private fun updateNotification(context: Context) {
        try {
            val intent = Intent(context, PrayerNotificationService::class.java).apply { action = "SYNC" }
            context.startService(intent) // Safe because the service is already running in foreground
        } catch (e: Exception) { NativeLogger.logFailure(context, "widget_notification_sync_failed", e) }
    }

    private fun scheduleNextWidgetUpdate(context: Context, triggerAtMillis: Long) {
        val intent = Intent(context, AlarmReceiver::class.java).apply {
             putExtra("alarm_id", 999) // Special ID for widget update
             putExtra("scheduled_epoch", triggerAtMillis)
        }
        val pendingIntent = PendingIntent.getBroadcast(
            context, 999, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        
        // Case 37: quiet, non-wakeup rescue — RTC (not RTC_WAKEUP),
        // inexact. The widget refreshes when the device next wakes;
        // only the midnight rebuild (scheduleMidnightRefresh, which
        // arms tomorrow's Fajr) keeps its AlarmClock.
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                alarmManager.setAndAllowWhileIdle(AlarmManager.RTC, triggerAtMillis, pendingIntent)
            } else {
                alarmManager.set(AlarmManager.RTC, triggerAtMillis, pendingIntent)
            }
            NativeLogger.logEvent(
                context,
                "alarm_scheduled",
                mapOf(
                    "alarmId" to 999,
                    "type" to "widget_prayer_update",
                    "nextEpoch" to triggerAtMillis,
                    "exact" to false,
                    "method" to "setAndAllowWhileIdle",
                ),
            )
        } catch (e: Exception) {
            NativeLogger.logFailure(
                context,
                "alarm_schedule_failed",
                e,
                mapOf(
                    "alarmId" to 999,
                    "type" to "widget_prayer_update",
                    "nextEpoch" to triggerAtMillis,
                ),
            )
        }
    }

    // أضف هذه الدالة في نهاية الملف قبل القوس الأخير }
    fun scheduleMidnightRefresh(context: Context) {
        try {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val intent = Intent(context, AlarmReceiver::class.java).apply {
                putExtra("alarm_id", 9999) // ID مخصص لمنتصف الليل
            }
            val pendingIntent = PendingIntent.getBroadcast(
                context, 9999, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            // حساب وقت 12:01 صباحاً لليوم التالي
            val cal = java.util.Calendar.getInstance().apply {
                add(java.util.Calendar.DAY_OF_YEAR, 1)
                set(java.util.Calendar.HOUR_OF_DAY, 0)
                set(java.util.Calendar.MINUTE, 1)
                set(java.util.Calendar.SECOND, 0)
            }

            // setAlarmClock (not setExactAndAllowWhileIdle): the midnight
            // refresh is what rebuilds tomorrow's Fajr adhan — if Doze
            // defers it, Fajr never gets scheduled. Same approach as
            // NativePrayerScheduler.scheduleSingleAlarm. A SecurityException
            // (exact-alarm access revoked) must not silently lose the
            // refresh: scheduleExactOrInexact falls back to inexact, and
            // only a failure of both arms the chained retry below.
            intent.putExtra("scheduled_epoch", cal.timeInMillis)
            val replacedIntent = PendingIntent.getBroadcast(
                context, 9999, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            scheduleExactOrInexact(context, alarmManager, cal.timeInMillis, replacedIntent)
        } catch (e: Exception) {
            NativeLogger.log(context, "Midnight refresh scheduling failed (${e.javaClass.simpleName}): ${e.message} — retrying in 5 min")
            retryMidnightRefresh(context)
        }
    }

    /**
     * P2-6 (Rule 28): try setAlarmClock, fall back to setAndAllowWhileIdle
     * when exact-alarm access is unavailable/revoked — mirroring
     * MainActivity.scheduleAlarmInternal. Throws only when both fail.
     */
    private fun scheduleExactOrInexact(context: Context, alarmManager: AlarmManager, triggerAtMillis: Long, pendingIntent: PendingIntent) {
        val outcome = ExactAlarmScheduler.schedule(context, triggerAtMillis, pendingIntent)
        NativeLogger.logEvent(
            context,
            "alarm_scheduled",
            mapOf(
                "alarmId" to 9999,
                "type" to "midnight_refresh",
                "nextEpoch" to triggerAtMillis,
                "exact" to outcome.exact,
                "method" to outcome.method,
                "reason" to (outcome.reason ?: "midnight_refresh"),
            ),
        )
    }

    fun retryMidnightRefresh(context: Context, attempt: Int = 1) {
        // P2-6 (Rule 28): the old retry was single-shot — if the +5 min
        // retry also threw, the midnight refresh was lost with no further
        // attempt. Chain bounded backoff: 5, 15, then 30 min. After the
        // last attempt the log says so plainly; the next scheduleToday
        // (app open / boot / alarm fire) re-arms the refresh.
        val delaysMin = intArrayOf(5, 15, 30)
        if (attempt > delaysMin.size) {
            NativeLogger.log(context, "Midnight refresh retry exhausted after ${delaysMin.size} attempts — waiting for the next scheduleToday to re-arm it")
            return
        }
        try {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val intent = Intent(context, AlarmReceiver::class.java).apply {
                putExtra("alarm_id", 9999)
            }
            val pendingIntent = PendingIntent.getBroadcast(
                context, 9999, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            val delayMin = delaysMin[attempt - 1]
            val triggerTime = System.currentTimeMillis() + (delayMin * 60 * 1000)
            intent.putExtra("scheduled_epoch", triggerTime)
            val replacedIntent = PendingIntent.getBroadcast(
                context, 9999, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            scheduleExactOrInexact(context, alarmManager, triggerTime, replacedIntent)
            NativeLogger.logEvent(
                context,
                "alarm_scheduled",
                mapOf(
                    "alarmId" to 9999,
                    "type" to "midnight_refresh",
                    "nextEpoch" to triggerTime,
                    "reason" to "retry_$attempt",
                ),
            )
        } catch (e: Exception) {
            NativeLogger.log(context, "Midnight refresh retry $attempt failed (${e.javaClass.simpleName}): ${e.message} — chaining attempt ${attempt + 1}")
            retryMidnightRefresh(context, attempt + 1)
        }
    }
}
