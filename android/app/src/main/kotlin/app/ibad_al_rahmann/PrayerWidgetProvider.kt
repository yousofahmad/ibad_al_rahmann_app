package app.ibad_al_rahmann

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.widget.RemoteViews
import android.net.Uri
import android.os.Build
import java.util.Calendar
import es.antonborri.home_widget.HomeWidgetProvider

class PrayerWidgetProvider : HomeWidgetProvider() {

    override fun onReceive(context: Context, intent: Intent) {
        val scheduledEpoch = intent.getLongExtra("scheduled_epoch", 0L)
        if (scheduledEpoch > 0L) {
            val firedAt = System.currentTimeMillis()
            NativeLogger.logEvent(
                context,
                "alarm_fired",
                mapOf(
                    "alarmId" to 9990,
                    "type" to "widget_refresh",
                    "widget" to "small",
                    "scheduledEpoch" to scheduledEpoch,
                    "firedAt" to firedAt,
                    "driftMs" to (firedAt - scheduledEpoch),
                    "late" to (firedAt - scheduledEpoch > 5_000L),
                ),
            )
        }
        super.onReceive(context, intent)
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        for (appWidgetId in appWidgetIds) {
            updateAppWidget(context, appWidgetManager, appWidgetId)
        }
    }

    private fun updateAppWidget(context: Context, appWidgetManager: AppWidgetManager, appWidgetId: Int) {
        val activeWidgetData = context.getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)
        val now = System.currentTimeMillis()

        // ── تحقق إن البيانات المخزنة للويدجيت هي لليوم الحالي ────────────────
        val storedFajr = PrayerDataPatcher.getSafeLong(activeWidgetData, "fajr_epoch", 0L)
        val todayStart = run {
            val c = Calendar.getInstance()
            c.set(Calendar.HOUR_OF_DAY, 0); c.set(Calendar.MINUTE, 0)
            c.set(Calendar.SECOND, 0); c.set(Calendar.MILLISECOND, 0)
            c.timeInMillis
        }
        val storedIsToday = storedFajr in todayStart..(todayStart + 24 * 3600 * 1000L)

        NativeLogger.log(context, "Widget.update: storedFajr=$storedFajr isToday=$storedIsToday")

        // لو البيانات مش لليوم الحالي → احسب من النيتيف وخزّن
        if (!storedIsToday || storedFajr == 0L) {
            NativeLogger.log(context, "Widget.update: stale data → patching from native")
            PrayerDataPatcher.patchTodayEpochsFrom30d(context)
        }

        val views = RemoteViews(context.packageName, R.layout.prayer_widget)

        val fEpoch = PrayerDataPatcher.getSafeLong(activeWidgetData, "fajr_epoch", 0L)
        val dEpoch = PrayerDataPatcher.getSafeLong(activeWidgetData, "dhuhr_epoch", 0L)
        val aEpoch = PrayerDataPatcher.getSafeLong(activeWidgetData, "asr_epoch", 0L)
        val mEpoch = PrayerDataPatcher.getSafeLong(activeWidgetData, "maghrib_epoch", 0L)
        val iEpoch = PrayerDataPatcher.getSafeLong(activeWidgetData, "isha_epoch", 0L)
        val nextFajrEpoch = PrayerDataPatcher.getSafeLong(activeWidgetData, "next_fajr_epoch", 0L)

        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK
        }
        val pi = PendingIntent.getActivity(context, 9106, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        views.setOnClickPendingIntent(R.id.widget_root, pi)

        if (fEpoch == 0L) {
            NativeLogger.log(context, "Widget.update: fajr_epoch still 0 after patch → showing setup")
            views.setTextViewText(R.id.tv_prayer_name, "افتح التطبيق للتفعيل")
            views.setTextViewText(R.id.tv_countdown, "--:--")
            appWidgetManager.updateAppWidget(appWidgetId, views)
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

        val statusText = if (isCountingUp) "مضى على $nextPrayerName" else "متبقي على $nextPrayerName"
        views.setTextViewText(R.id.tv_prayer_name, toArabicDigits(statusText))

        val timeDifference = targetEpoch - now
        val chronometerBase = android.os.SystemClock.elapsedRealtime() + timeDifference
        
        // Sign parity with the persistent notification bar: minus while
        // remaining before the prayer, plus once it has elapsed.
        val formatStr = if (isCountingUp) "+%s" else "-%s"
        views.setChronometer(R.id.tv_countdown, chronometerBase, formatStr, true)
        
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            views.setChronometerCountDown(R.id.tv_countdown, !isCountingUp)
        }

        // Hijri Date — Calculated natively so it updates immediately at midnight
        val hijriStr = try {
            NativePrayerManager.getHijriDate(context)
        } catch (_: Exception) {
            activeWidgetData.getString("hijri", "-- --") ?: "-- --"
        }
        views.setTextViewText(R.id.tv_hijri_date, toArabicDigits(hijriStr))

        // Prayer Times + distinction (Yousef 2026-12-19): CURRENT =
        // filled metallic gold cell + dark text; NEXT = glow + frame
        // + bright text; rest cream/gold on black. م/ص re-derived
        // from each epoch, stored-string suffix discarded.
        val activeIndex = when (nextPrayerName) {
            "الفجر" -> 0; "الظهر" -> 1; "العصر" -> 2; "المغرب" -> 3; else -> 4
        }
        val epochs = longArrayOf(fEpoch, dEpoch, aEpoch, mEpoch, iEpoch)
        val keys = arrayOf("fajr", "dhuhr", "asr", "maghrib", "isha")
        val cellIds = intArrayOf(R.id.ll_fajr_cell, R.id.ll_dhuhr_cell, R.id.ll_asr_cell, R.id.ll_maghrib_cell, R.id.ll_isha_cell)
        val nameIds = intArrayOf(R.id.tv_fajr_name, R.id.tv_dhuhr_name, R.id.tv_asr_name, R.id.tv_maghrib_name, R.id.tv_isha_name)
        val timeIds = intArrayOf(R.id.tv_fajr, R.id.tv_dhuhr, R.id.tv_asr, R.id.tv_maghrib, R.id.tv_isha)
        val darkMode = NativeThemeMode.isDark(context)
        if (!darkMode) {
            views.setInt(R.id.widget_root, "setBackgroundResource", R.drawable.widget_bg_light)
            views.setTextColor(R.id.tv_prayer_name, NativeThemeMode.primaryText(false))
            views.setTextColor(R.id.tv_countdown, NativeThemeMode.accentText(false))
            views.setTextColor(R.id.tv_hijri_date, NativeThemeMode.mutedText(false))
            views.setTextColor(R.id.tv_prayer_label, NativeThemeMode.primaryText(false))
        }
        val dark = android.graphics.Color.parseColor("#201500")
        val cream = NativeThemeMode.primaryText(darkMode)
        val gold = NativeThemeMode.nameText(darkMode)
        val brightGold = NativeThemeMode.nextNameText(darkMode)
        for (i in 0..4) {
            val baseTime = activeWidgetData.getString(keys[i], "--:--").orEmpty().split(" ")[0]
            val marker = amPmMarker(epochs[i])
            views.setTextViewText(timeIds[i], toArabicDigits(if (marker.isEmpty()) baseTime else "$baseTime $marker"))
            when {
                i == activeIndex && isCountingUp -> {
                    views.setInt(cellIds[i], "setBackgroundResource", R.drawable.widget_gold_box_active)
                    views.setTextColor(nameIds[i], dark)
                    views.setTextColor(timeIds[i], dark)
                }
                i == activeIndex -> {
                    views.setInt(cellIds[i], "setBackgroundResource", NativeThemeMode.nextCellDrawable(darkMode))
                    views.setTextColor(nameIds[i], brightGold)
                    views.setTextColor(timeIds[i], cream)
                }
                else -> {
                    views.setInt(cellIds[i], "setBackgroundResource", 0)
                    views.setTextColor(nameIds[i], gold)
                    views.setTextColor(timeIds[i], cream)
                }
            }
        }

        appWidgetManager.updateAppWidget(appWidgetId, views)
    }

    /**
     * Schedule an exact alarm to trigger a widget refresh at the specified time.
     * This ensures the widget switches from count-up to countdown mode precisely.
     */
    private fun scheduleRefresh(context: Context, triggerAtMillis: Long) {
        val intent = Intent(context, PrayerWidgetProvider::class.java).apply {
            action = AppWidgetManager.ACTION_APPWIDGET_UPDATE
            val ids = AppWidgetManager.getInstance(context)
                .getAppWidgetIds(android.content.ComponentName(context, PrayerWidgetProvider::class.java))
            putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
            putExtra("scheduled_epoch", triggerAtMillis)
        }
        val pendingIntent = PendingIntent.getBroadcast(
            context,
            9990, // Unique request code for this refresh
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        try {
            alarmManager.setAndAllowWhileIdle(AlarmManager.RTC, triggerAtMillis, pendingIntent)
            NativeLogger.logEvent(context, "alarm_scheduled", mapOf("alarmId" to 9990, "type" to "widget_refresh", "widget" to "small", "nextEpoch" to triggerAtMillis, "exact" to false, "method" to "setAndAllowWhileIdle"))
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "alarm_schedule_failed", e, mapOf("alarmId" to 9990, "type" to "widget_refresh", "widget" to "small", "nextEpoch" to triggerAtMillis, "fallback" to "set"))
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
