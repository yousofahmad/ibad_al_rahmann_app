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
            try {
                updateAppWidget(context, appWidgetManager, appWidgetId)
            } catch (e: Exception) {
                // Last resort: the minimal fallback layout, so the host
                // never shows the system «يتعذّر تحميل الأداة» card.
                // (The original error card was NOT an exception here —
                // the layout's plain <View> divider is not a
                // RemoteViews-supported class, so the LAUNCHER failed
                // to inflate it. Fixed in widget_dhikr.xml; this guard
                // covers provider-side failures.)
                NativeLogger.log(
                    context,
                    "Widget.dhikr: onUpdate failed " +
                        "(${e.javaClass.simpleName}): ${e.message} — applying fallback",
                )
                try {
                    appWidgetManager.updateAppWidget(
                        appWidgetId,
                        NativeThemeMode.fallbackViews(context),
                    )
                } catch (_: Exception) { }
            }
        }
    }

    private fun updateAppWidget(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
    ) {
        val views = RemoteViews(context.packageName, R.layout.widget_dhikr)
        if (!NativeThemeMode.isDark(context)) {
            views.setInt(R.id.widget_dhikr_root, "setBackgroundResource", R.drawable.widget_bg_light)
            views.setTextColor(R.id.tv_dhikr_text, NativeThemeMode.primaryText(false))
            views.setTextColor(R.id.tv_dhikr_meta, NativeThemeMode.accentText(false))
            views.setTextColor(R.id.tv_azkar_today_row, NativeThemeMode.accentText(false))
            views.setTextColor(R.id.tv_dhikr_title, NativeThemeMode.accentText(false))
            views.setInt(R.id.tv_dhikr_divider, "setBackgroundColor", android.graphics.Color.parseColor("#59C9A84C"))
        }
        // Defaults FIRST — the widget is never blank, even if everything
        // below fails. (The layout already carries placeholder text; these
        // explicit defaults make it independent of inflation order.)
        views.setTextViewText(R.id.tv_dhikr_text, "سُبْحَانَ اللَّهِ وَبِحَمْدِهِ.")
        views.setTextViewText(R.id.tv_dhikr_meta, "أذكار الصباح")
        // Click target next — independent of the dhikr load, so the widget
        // stays tappable even when the dhikr cannot be picked.
        try {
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
        } catch (e: Exception) {
            NativeLogger.log(
                context,
                "Widget.dhikr: click binding failed " +
                    "(${e.javaClass.simpleName}): ${e.message}",
            )
        }
        // Dhikr fill — any failure keeps the defaults above.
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
        // Always apply — and never let an apply failure escape onUpdate
        // (an uncaught throw here is what makes the host show
        // "يتعذّر تحميل الأداة" instead of the widget).
        try {
            appWidgetManager.updateAppWidget(appWidgetId, views)
            NativeLogger.log(
                context,
                "Widget.dhikr: applied views for widgetId=$appWidgetId",
            )
        } catch (e: Exception) {
            NativeLogger.log(
                context,
                "Widget.dhikr: apply failed " +
                    "(${e.javaClass.simpleName}): ${e.message}",
            )
        }
    }

    private fun toArabicDigits(input: String): String {
        val english = arrayOf("0", "1", "2", "3", "4", "5", "6", "7", "8", "9")
        val arabic = arrayOf("٠", "١", "٢", "٣", "٤", "٥", "٦", "٧", "٨", "٩")
        var result = input
        for (i in english.indices) result = result.replace(english[i], arabic[i])
        return result
    }
}
