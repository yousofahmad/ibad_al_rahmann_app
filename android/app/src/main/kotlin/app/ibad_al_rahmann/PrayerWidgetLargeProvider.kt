package app.ibad_al_rahmann

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import android.os.Build
import es.antonborri.home_widget.HomeWidgetPlugin
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.Calendar

/**
 * Large Golden Prayer Widget (4×2 minimum).
 */
class PrayerWidgetLargeProvider : AppWidgetProvider() {

    companion object {
        private val PRAYER_NAMES = arrayOf("الفجر", "الظهر", "العصر", "المغرب", "العشاء")
        private val PRAYER_TIME_KEYS = arrayOf("fajr", "dhuhr", "asr", "maghrib", "isha")
    }

    override fun onReceive(context: Context, intent: Intent) {
        val scheduledEpoch = intent.getLongExtra("scheduled_epoch", 0L)
        if (scheduledEpoch > 0L) {
            val firedAt = System.currentTimeMillis()
            NativeLogger.logEvent(
                context,
                "alarm_fired",
                mapOf(
                    "alarmId" to 9992,
                    "type" to "widget_refresh",
                    "widget" to "large",
                    "scheduledEpoch" to scheduledEpoch,
                    "firedAt" to firedAt,
                    "driftMs" to (firedAt - scheduledEpoch),
                    "late" to (firedAt - scheduledEpoch > 5_000L),
                ),
            )
        }
        super.onReceive(context, intent)
    }

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        NativeLogger.logEvent(context, "widget_update_started", mapOf("widget" to "large", "count" to appWidgetIds.size))
        for (appWidgetId in appWidgetIds) {
            try {
                updateAppWidget(context, appWidgetManager, appWidgetId)
            } catch (e: Exception) {
                // Never leave the host with nothing (system error card):
                // apply the minimal fallback layout instead.
                NativeLogger.logFailure(context, "widget_large_update_failed", e)
                try {
                    appWidgetManager.updateAppWidget(
                        appWidgetId,
                        NativeThemeMode.fallbackViews(context),
                    )
                } catch (fallbackError: Exception) {
                    NativeLogger.logFailure(context, "widget_large_fallback_failed", fallbackError, mapOf("widgetId" to appWidgetId))
                }
            }
        }
    }

    private fun updateAppWidget(context: Context, appWidgetManager: AppWidgetManager, appWidgetId: Int) {
        // 1. Centralized Data Source (HomeWidgetPreferences)
        val activeWidgetData = context.getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)
        
        // Trigger a refresh if data is missing
        if (PrayerDataPatcher.getSafeLong(activeWidgetData, "fajr_epoch", 0L) == 0L) {
            PrayerDataPatcher.patchTodayEpochsFrom30d(context)
        }

        val views = RemoteViews(context.packageName, R.layout.widget_large_golden)
        val now = System.currentTimeMillis()

        // ─── Data from Native Master ───
        val fEpoch = PrayerDataPatcher.getSafeLong(activeWidgetData, "fajr_epoch", 0L)
        val dEpoch = PrayerDataPatcher.getSafeLong(activeWidgetData, "dhuhr_epoch", 0L)
        val aEpoch = PrayerDataPatcher.getSafeLong(activeWidgetData, "asr_epoch", 0L)
        val mEpoch = PrayerDataPatcher.getSafeLong(activeWidgetData, "maghrib_epoch", 0L)
        val iEpoch = PrayerDataPatcher.getSafeLong(activeWidgetData, "isha_epoch", 0L)
        val nextFajrEpoch = PrayerDataPatcher.getSafeLong(activeWidgetData, "next_fajr_epoch", 0L)

        // 3. Fix the "Open App" Check
        if (fEpoch == 0L) {
             views.setTextViewText(R.id.tv_large_status_prefix, "افتح التطبيق للتفعيل")
             appWidgetManager.updateAppWidget(appWidgetId, views)
             NativeLogger.logEvent(context, "widget_update_skipped", mapOf("widget" to "large", "widgetId" to appWidgetId, "reason" to "missing_fajr_epoch"))
             return
        }

        val finalNextFajr = PrayerWidgetSchedule.nextFajrForNight(
            nowMillis = now,
            fajrEpochMillis = fEpoch,
            ishaEpochMillis = iEpoch,
            nextFajrEpochMillis = nextFajrEpoch,
        )

        val fajrThreshold = fEpoch + (60 * 60 * 1000L)
        val dhuhrThreshold = dEpoch + (45 * 60 * 1000L)
        val asrThreshold = aEpoch + (45 * 60 * 1000L)
        val maghribThreshold = mEpoch + ((iEpoch - mEpoch) / 2)
        val ishaThreshold = iEpoch + (60 * 60 * 1000L)
        if (now in iEpoch..ishaThreshold) {
            scheduleRefresh(context, ishaThreshold + 1000L)
        }

        var nextPrayerName = ""
        var targetEpoch = 0L
        var isCountingUp = false

        when {
            now < fajrThreshold -> { nextPrayerName = "الفجر"; targetEpoch = fEpoch }
            now < dhuhrThreshold -> { nextPrayerName = "الظهر"; targetEpoch = dEpoch }
            now < asrThreshold -> { nextPrayerName = "العصر"; targetEpoch = aEpoch }
            now < maghribThreshold -> { nextPrayerName = "المغرب"; targetEpoch = mEpoch }
            now < ishaThreshold -> { nextPrayerName = "العشاء"; targetEpoch = iEpoch }
            else -> { nextPrayerName = "الفجر"; targetEpoch = finalNextFajr }
        }

        isCountingUp = now >= targetEpoch
        val activeHighlightIndex = when(nextPrayerName) {
            "الفجر" -> 0
            "الظهر" -> 1
            "العصر" -> 2
            "المغرب" -> 3
            "العشاء" -> 4
            else -> 0
        }

        val statusText = if (isCountingUp) "مضى على $nextPrayerName" else "متبقي على $nextPrayerName"
        views.setTextViewText(R.id.tv_large_status_prefix, toArabicDigits(statusText))

        val timeDifference = targetEpoch - now
        val chronometerBase = android.os.SystemClock.elapsedRealtime() + timeDifference
        // Sign parity with the persistent notification bar: minus while
        // remaining before the prayer, plus once it has elapsed.
        val formatStr = if (isCountingUp) "+%s" else "-%s"
        views.setChronometer(R.id.tv_large_chronometer, chronometerBase, formatStr, true)
        
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            views.setChronometerCountDown(R.id.tv_large_chronometer, !isCountingUp)
        }

        // ─── Native Hijri Calculation ───
        val hijriStr = try {
            NativePrayerManager.getHijriDate(context)
        } catch (_: Exception) {
            activeWidgetData.getString("hijri", "-- --") ?: "-- --"
        }
        val gregorian = SimpleDateFormat("dd MMMM yyyy", Locale("ar")).format(Date())
        views.setTextViewText(R.id.tv_large_date, toArabicDigits(hijriStr))
        views.setTextViewText(R.id.tv_large_location, toArabicDigits(gregorian))

        val containerIds = intArrayOf(R.id.ll_large_fajr_container, R.id.ll_large_dhuhr_container, R.id.ll_large_asr_container, R.id.ll_large_maghrib_container, R.id.ll_large_isha_container)
        val nameIds = intArrayOf(R.id.tv_large_fajr_name, R.id.tv_large_dhuhr_name, R.id.tv_large_asr_name, R.id.tv_large_maghrib_name, R.id.tv_large_isha_name)
        val timeIds = intArrayOf(R.id.tv_large_fajr_time, R.id.tv_large_dhuhr_time, R.id.tv_large_asr_time, R.id.tv_large_maghrib_time, R.id.tv_large_isha_time)
        val ampmIds = intArrayOf(R.id.tv_large_fajr_ampm, R.id.tv_large_dhuhr_ampm, R.id.tv_large_asr_ampm, R.id.tv_large_maghrib_ampm, R.id.tv_large_isha_ampm)

        // ONE shape always (Yousef 2026-12-20): the large image
        // widget (widget_bg_gold) has no dark/light variants — only
        // the persistent bar (and small widgets) follow the theme.
        // The light cream version may become a separate widget
        // option later; it must not replace this one. Dark palette
        // is therefore fixed here regardless of app theme.
        val epochs = longArrayOf(fEpoch, dEpoch, aEpoch, mEpoch, iEpoch)
        for (i in 0..4) {
            views.setTextViewText(nameIds[i], PRAYER_NAMES[i])
            val prayerTime = activeWidgetData.getString(PRAYER_TIME_KEYS[i], "--:--").orEmpty()
            views.setTextViewText(timeIds[i], toArabicDigits(prayerTime.split(" ")[0]))
            // م/ص derived from the prayer epoch itself, never from the
            // stored string's suffix (format/locale changes made the
            // letter read wrong/changed — Yousef 2026-12-19).
            views.setTextViewText(ampmIds[i], amPmMarker(epochs[i]))

            // Distinction (Yousef 2026-12-19: a gold frame around the
            // same colour was NOT clear): CURRENT prayer (count-up
            // window) = FILLED metallic gold cell + dark bold text;
            // NEXT prayer = secondary glow + double frame + bright
            // text; the rest cream/gold on black.
            when {
                i == activeHighlightIndex && isCountingUp -> {
                    views.setInt(containerIds[i], "setBackgroundResource", R.drawable.widget_gold_box_active)
                    val dark = android.graphics.Color.parseColor("#201500")
                    views.setTextColor(nameIds[i], dark)
                    views.setTextColor(timeIds[i], dark)
                    views.setTextColor(ampmIds[i], dark)
                }
                i == activeHighlightIndex -> {
                    views.setInt(containerIds[i], "setBackgroundResource", NativeThemeMode.nextCellDrawable(true))
                    views.setTextColor(nameIds[i], NativeThemeMode.nextNameText(true))
                    views.setTextColor(timeIds[i], NativeThemeMode.nextTimeText(true))
                    views.setTextColor(ampmIds[i], NativeThemeMode.nextTimeText(true))
                }
                else -> {
                    views.setInt(containerIds[i], "setBackgroundResource", 0)
                    views.setTextColor(nameIds[i], NativeThemeMode.nameText(true))
                    views.setTextColor(timeIds[i], NativeThemeMode.primaryText(true))
                    views.setTextColor(ampmIds[i], NativeThemeMode.primaryText(true))
                }
            }
        }

        try {
            val intent = Intent(context, MainActivity::class.java).apply {
                action = Intent.ACTION_VIEW
                putExtra("target_page", "prayer_times")
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pendingIntent = PendingIntent.getActivity(context, appWidgetId + 300, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            views.setOnClickPendingIntent(R.id.prayers_container, pendingIntent)
            views.setOnClickPendingIntent(R.id.widget_root, pendingIntent)
        } catch (e: Exception) { NativeLogger.logFailure(context, "widget_large_click_intent_failed", e) }

        appWidgetManager.updateAppWidget(appWidgetId, views)
        NativeLogger.logEvent(context, "widget_update_finished", mapOf("widget" to "large", "widgetId" to appWidgetId, "outcome" to "success"))
    }

    private fun scheduleRefresh(context: Context, triggerAtMillis: Long) {
        val intent = Intent(context, PrayerWidgetLargeProvider::class.java).apply {
            action = AppWidgetManager.ACTION_APPWIDGET_UPDATE
            val ids = AppWidgetManager.getInstance(context)
                .getAppWidgetIds(ComponentName(context, PrayerWidgetLargeProvider::class.java))
            putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
            putExtra("scheduled_epoch", triggerAtMillis)
        }
        val pendingIntent = PendingIntent.getBroadcast(context, 9992, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        try {
            alarmManager.setAndAllowWhileIdle(AlarmManager.RTC, triggerAtMillis, pendingIntent)
            NativeLogger.logEvent(context, "widget_refresh_scheduled", mapOf("alarmId" to 9992, "type" to "widget_refresh", "widget" to "large", "nextEpoch" to triggerAtMillis, "exact" to false, "method" to "setAndAllowWhileIdle"))
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "widget_refresh_schedule_failed", e, mapOf("widget" to "large", "fallback" to "inexact"))
            alarmManager.set(AlarmManager.RTC, triggerAtMillis, pendingIntent)
        }
    }

    private fun amPmMarker(epochMillis: Long): String {
        if (epochMillis <= 0L) return ""
        val cal = Calendar.getInstance()
        cal.timeInMillis = epochMillis
        return if (cal.get(Calendar.HOUR_OF_DAY) >= 12) "م" else "ص"
    }

    private fun toArabicDigits(input: String): String {
        val english = arrayOf("0", "1", "2", "3", "4", "5", "6", "7", "8", "9")
        val arabic = arrayOf("٠", "١", "٢", "٣", "٤", "٥", "٦", "٧", "٨", "٩")
        var result = input
        for (i in english.indices) result = result.replace(english[i], arabic[i])
        return result
    }
}
