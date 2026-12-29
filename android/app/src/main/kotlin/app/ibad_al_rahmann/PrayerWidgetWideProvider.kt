package app.ibad_al_rahmann

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.SystemClock
import android.os.Build
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetPlugin
import java.util.Calendar

class PrayerWidgetWideProvider : AppWidgetProvider() {

    override fun onReceive(context: Context, intent: Intent) {
        val scheduledEpoch = intent.getLongExtra("scheduled_epoch", 0L)
        if (scheduledEpoch > 0L) {
            val firedAt = System.currentTimeMillis()
            NativeLogger.logEvent(
                context,
                "alarm_fired",
                mapOf(
                    "alarmId" to 9991,
                    "type" to "widget_refresh",
                    "widget" to "wide",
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
        NativeLogger.logEvent(context, "widget_update_started", mapOf("widget" to "wide", "count" to appWidgetIds.size))
        PrayerDataPatcher.patchTodayEpochsFrom30d(context)
        val activeWidgetData = context.getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)
        val now = System.currentTimeMillis()
        
        // Epochs for Smart Logic
        val fEpoch = activeWidgetData.getLong("fajr_epoch", 0L)
        val dEpoch = activeWidgetData.getLong("dhuhr_epoch", 0L)
        val aEpoch = activeWidgetData.getLong("asr_epoch", 0L)
        val mEpoch = activeWidgetData.getLong("maghrib_epoch", 0L)
        val iEpoch = activeWidgetData.getLong("isha_epoch", 0L)
        val nextFajrEpoch = activeWidgetData.getLong("next_fajr_epoch", 0L)

        if (fEpoch == 0L) {
            NativeLogger.logEvent(context, "widget_update_skipped", mapOf("widget" to "wide", "reason" to "missing_fajr_epoch"))
            applyFallback(context, appWidgetManager, appWidgetIds); return
        }

        // ─── Smart Logic ───
        val epochs = longArrayOf(fEpoch, dEpoch, aEpoch, mEpoch, iEpoch)
        val names = arrayOf("الفجر", "الظهر", "العصر", "المغرب", "العشاء")
        val upcoming = PrayerWidgetSchedule.nextUpcomingPrayer(
            nowMillis = now,
            prayerEpochs = epochs,
            nextFajrEpochMillis = nextFajrEpoch,
 ) ?: run {
            NativeLogger.logEvent(context, "widget_update_skipped", mapOf("widget" to "wide", "reason" to "no_upcoming_prayer"))
            applyFallback(context, appWidgetManager, appWidgetIds); return
        }

        var currentIndex = 4
        if (now < epochs[0]) {
            currentIndex = 4
        } else {
            for (i in 0..4) {
                if (now >= epochs[i]) currentIndex = i
                else break
            }
        }
        val currentEpoch = epochs[currentIndex]
        val elapsedFromCurrent = now - currentEpoch
        val countUpWindowMs = 45 * 60 * 1000L
        val isCountUp = elapsedFromCurrent in 0..countUpWindowMs
        
        val targetEpochMs = if (isCountUp) currentEpoch else upcoming.epochMillis
        val statusName = if (isCountUp) "مضى على ${names[currentIndex]}" else "متبقي على ${upcoming.name}"
        val activeHighlightIndex = if (isCountUp) currentIndex else upcoming.index

        // ─── Native Hijri Calculation ───
        val hijriString = try {
            NativePrayerManager.getHijriDate(context)
        } catch (_: Exception) {
            activeWidgetData.getString("hijri", "").orEmpty()
        }

        // ─── Schedule refresh when count-up window expires ───
        if (isCountUp) {
            val switchTime = currentEpoch + countUpWindowMs + 1000
            scheduleRefresh(context, switchTime)
        }

        for (appWidgetId in appWidgetIds) {
            try {
                val views = RemoteViews(context.packageName, R.layout.widget_wide).apply {
                    val signStr = if (isCountUp) "+" else "-"

                    setTextViewText(R.id.tv_widget_wide_next_prayer, toArabicDigits(statusName))
                    setTextViewText(R.id.tv_widget_wide_status_sign, signStr)
                    setTextViewText(R.id.tv_widget_wide_hijri, toArabicDigits(hijriString))

                    var differenceMs = targetEpochMs - now
                    if (!isCountUp && differenceMs < 0) {
                        differenceMs = 0
                    }
                    val baseTime = SystemClock.elapsedRealtime() + differenceMs
                    if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.N) {  
                        setChronometer(R.id.tv_widget_wide_countdown, baseTime, null, true)      
                        setChronometerCountDown(R.id.tv_widget_wide_countdown, !isCountUp)       
                    } else {
                        setChronometer(R.id.tv_widget_wide_countdown, baseTime, null, true)
                    }

                    val timeIds = intArrayOf(R.id.tv_widget_wide_fajr, R.id.tv_widget_wide_dhuhr, R.id.tv_widget_wide_asr, R.id.tv_widget_wide_maghrib, R.id.tv_widget_wide_isha)
                    val nameIds = intArrayOf(R.id.tv_widget_wide_fajr_name, R.id.tv_widget_wide_dhuhr_name, R.id.tv_widget_wide_asr_name, R.id.tv_widget_wide_maghrib_name, R.id.tv_widget_wide_isha_name)
                    val cellIds = intArrayOf(R.id.ll_widget_wide_fajr, R.id.ll_widget_wide_dhuhr, R.id.ll_widget_wide_asr, R.id.ll_widget_wide_maghrib, R.id.ll_widget_wide_isha)

                    val prayerTimes = arrayOf(
                        activeWidgetData.getString("fajr", "--:--").orEmpty(),
                        activeWidgetData.getString("dhuhr", "--:--").orEmpty(),
                        activeWidgetData.getString("asr", "--:--").orEmpty(),
                        activeWidgetData.getString("maghrib", "--:--").orEmpty(),
                        activeWidgetData.getString("isha", "--:--").orEmpty()
                    )
                    
                    // Distinction (Yousef 2026-12-19): CURRENT = filled
                    // metallic gold + dark text; NEXT = glow + frame +
                    // bright text; rest cream/gold on black. (The old
                    // default was widget_text_primary #171006 on the
                    // dark inner background — 1.21:1, unreadable.)
                    val darkMode = NativeThemeMode.isDark(context)
                    if (darkMode) {
                        setInt(R.id.widget_wide_layout, "setBackgroundResource", R.drawable.widget_bg_black_gold)
                        setInt(R.id.ll_widget_wide_table, "setBackgroundResource", R.drawable.widget_inner_bg_dark)
                    }
                    if (!darkMode) {
                        setInt(R.id.widget_wide_layout, "setBackgroundResource", R.drawable.widget_bg_light)
                        setInt(R.id.ll_widget_wide_table, "setBackgroundResource", R.drawable.widget_inner_bg_light)
                        for (id in intArrayOf(R.id.tv_widget_wide_next_prayer, R.id.tv_widget_wide_status_sign, R.id.tv_widget_wide_countdown)) {
                            setTextColor(id, NativeThemeMode.accentText(false))
                        }
                        setTextColor(R.id.tv_widget_wide_hijri, NativeThemeMode.mutedText(false))
                    }
                    val dark = android.graphics.Color.parseColor("#201500")
                    val cream = NativeThemeMode.primaryText(darkMode)
                    val gold = NativeThemeMode.nameText(darkMode)
                    val brightGold = NativeThemeMode.nextNameText(darkMode)
                    for (i in 0..4) {
                        // م/ص re-derived from the epoch, suffix of the
                        // stored string discarded (see large widget).
                        val baseTime = prayerTimes[i].split(" ")[0]
                        val marker = amPmMarker(epochs[i])
                        setTextViewText(timeIds[i], toArabicDigits(if (marker.isEmpty()) baseTime else "$baseTime $marker"))
                        when {
                            i == activeHighlightIndex && isCountUp -> {
                                setInt(cellIds[i], "setBackgroundResource", R.drawable.widget_gold_box_active)
                                setTextColor(nameIds[i], dark)
                                setTextColor(timeIds[i], dark)
                            }
                            i == activeHighlightIndex -> {
                                setInt(cellIds[i], "setBackgroundResource", NativeThemeMode.nextCellDrawable(darkMode))
                                setTextColor(nameIds[i], brightGold)
                                setTextColor(timeIds[i], cream)
                            }
                            else -> {
                                setInt(cellIds[i], "setBackgroundResource", 0)
                                setTextColor(nameIds[i], gold)
                                setTextColor(timeIds[i], cream)
                            }
                        }
                    }

                    val intent = Intent(context, MainActivity::class.java).apply {
                        flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP      
                    }
                    val pendingIntent = PendingIntent.getActivity(context, appWidgetId + 400, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
                    setOnClickPendingIntent(R.id.widget_wide_layout, pendingIntent)
                }
                appWidgetManager.updateAppWidget(appWidgetId, views)
                NativeLogger.logEvent(context, "widget_update_finished", mapOf("widget" to "wide", "widgetId" to appWidgetId, "outcome" to "success"))
            } catch (e: Exception) { NativeLogger.logFailure(context, "widget_wide_update_failed", e); applyFallback(context, appWidgetManager, intArrayOf(appWidgetId)) }
        }
    }

    private fun applyFallback(context: Context, mgr: AppWidgetManager, ids: IntArray) {
        for (id in ids) {
            val views = NativeThemeMode.fallbackViews(context)
            val intent = Intent(context, MainActivity::class.java).apply { flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP }
            views.setOnClickPendingIntent(R.id.widget_fallback_root,
                PendingIntent.getActivity(context, 9200 + id, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
            mgr.updateAppWidget(id, views)
        }
    }

    private fun scheduleRefresh(context: Context, triggerAtMillis: Long) {
        val intent = Intent(context, PrayerWidgetWideProvider::class.java).apply {
            action = AppWidgetManager.ACTION_APPWIDGET_UPDATE
            val ids = AppWidgetManager.getInstance(context)
                .getAppWidgetIds(ComponentName(context, PrayerWidgetWideProvider::class.java))
            putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
            putExtra("scheduled_epoch", triggerAtMillis)
        }
        val pendingIntent = PendingIntent.getBroadcast(
            context, 9991, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        try {
            alarmManager.setAndAllowWhileIdle(AlarmManager.RTC, triggerAtMillis, pendingIntent)
            NativeLogger.logEvent(context, "widget_refresh_scheduled", mapOf("alarmId" to 9991, "type" to "widget_refresh", "widget" to "wide", "nextEpoch" to triggerAtMillis, "exact" to false, "method" to "setAndAllowWhileIdle"))
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "widget_refresh_schedule_failed", e, mapOf("widget" to "wide", "fallback" to "inexact"))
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
        for (i in english.indices) {
            result = result.replace(english[i], arabic[i])
        }
        return result
    }
}
