package app.ibad_al_rahmann

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.widget.RemoteViews

/**
 * Standalone tasbih widget (2x2) — Raddid #1+#2, split out of the main
 * prayer widgets on Yousef's instruction (the 3 main widgets stay untouched).
 *
 * Big counter + current zekr + target (default 33). Tapping the widget
 * increments the SAME SharedPreferences counter the in-app tasbih screen
 * uses (see WidgetTasbihHelper), WITHOUT opening the app, then refreshes
 * all widgets so the new count shows immediately.
 *
 * Fully native: reads FlutterSharedPreferences directly, no Flutter
 * widgetData needed. No sound or vibration from the widget (Rule 13).
 */
class TasbihWidgetProvider : AppWidgetProvider() {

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
        val views = RemoteViews(context.packageName, R.layout.widget_tasbih)
        try {
            val state = WidgetTasbihHelper.readTasbihState(context)
            val countText = if (state.targetMode) {
                "${state.count} / ${state.target}"
            } else {
                "${state.count}"
            }
            views.setTextViewText(R.id.tv_tasbih_count, toArabicDigits(countText))
            val zekr = state.zekr.ifBlank { "سبحان الله" }
            views.setTextViewText(R.id.tv_tasbih_zekr, zekr)
            val tapIntent = WidgetTasbihHelper.tasbihTapPendingIntent(
                context,
                WidgetTasbihHelper.REQUEST_CODE_TASBIH_WIDGET,
            )
            views.setOnClickPendingIntent(R.id.widget_tasbih_root, tapIntent)
            views.setOnClickPendingIntent(R.id.tv_tasbih_count, tapIntent)
            NativeLogger.log(
                context,
                "Widget.tasbih: updated count=${state.count} " +
                    "target=${state.target} targetMode=${state.targetMode}",
            )
        } catch (e: Exception) {
            NativeLogger.log(
                context,
                "Widget.tasbih: update failed " +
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
