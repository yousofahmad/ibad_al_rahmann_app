package app.ibad_al_rahmann

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/**
 * Standalone dhikr-of-the-day widget (2x2) — Raddid #1, split out of the
 * main prayer widgets on Yousef's instruction (the 3 main widgets stay
 * untouched). Follows Raddid: dhikr of the day (text + source + repetition
 * count) as the main content, plus a small "أذكار اليوم" footer row.
 *
 * Tapping the dhikr or the footer opens the app (MainActivity). There is
 * no deep link to a specific azkar screen yet — that is a follow-up.
 *
 * Fully native: the dhikr is picked deterministically by day-of-year from
 * the bundled morning/evening azkar JSON (see
 * WidgetTasbihHelper.selectDhikrOfDay), so it changes every day without
 * the app needing to open. No sound or vibration from the widget
 * (Rule 13). Logging is counts/indices only — never the dhikr text.
 */
class DhikrWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (appWidgetId in appWidgetIds) {
            updateAppWidget(context, appWidgetManager, appWidgetId)
        }
    }

    private fun updateAppWidget(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
    ) {
        val views = RemoteViews(context.packageName, R.layout.widget_dhikr)
        try {
            val dhikr = WidgetTasbihHelper.selectDhikrOfDay(context)
            views.setTextViewText(R.id.tv_dhikr_text, dhikr.text)
            val sourceLabel = when (dhikr.source) {
                "morning.json" -> "أذكار الصباح"
                "evening.json" -> "أذكار المساء"
                else -> ""
            }
            val meta = buildString {
                if (sourceLabel.isNotEmpty()) append(sourceLabel)
                if (dhikr.count > 1) {
                    if (isNotEmpty()) append(" • ")
                    append("×").append(dhikr.count)
                }
            }
            views.setTextViewText(R.id.tv_dhikr_meta, toArabicDigits(meta))
            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK
            }
            val openApp = PendingIntent.getActivity(
                context,
                WidgetTasbihHelper.REQUEST_CODE_DHIKR_WIDGET,
                intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            views.setOnClickPendingIntent(R.id.widget_dhikr_root, openApp)
            views.setOnClickPendingIntent(R.id.tv_dhikr_text, openApp)
            views.setOnClickPendingIntent(R.id.tv_azkar_today_row, openApp)
            NativeLogger.log(
                context,
                "Widget.dhikr: updated source=${dhikr.source} " +
                    "repeatCount=${dhikr.count} chars=${dhikr.text.length}",
            )
        } catch (e: Exception) {
            NativeLogger.log(
                context,
                "Widget.dhikr: update failed " +
                    "(${e.javaClass.simpleName}): ${e.message}",
            )
        }
        appWidgetManager.updateAppWidget(appWidgetId, views)
    }

    private fun toArabicDigits(input: String): String {
        val english = arrayOf("0", "1", "2", "3", "4", "5", "6", "7", "8", "9")
        val arabic = arrayOf("٠", "١", "٢", "٣", "٤", "٥", "٦", "٧", "٨", "٩")
        var result = input
        for (i in english.indices) result = result.replace(english[i], arabic[i])
        return result
    }
}
