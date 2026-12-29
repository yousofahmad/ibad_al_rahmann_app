package app.ibad_al_rahmann

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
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
 *
 * The counter was reported stuck at 4/33 for 2 days (Dec 2026) even though
 * Yousef uses the tasbih. Two links in the chain were fragile:
 *  (1) the tap refresh relied ONLY on the APPWIDGET_UPDATE broadcast
 *      round-trip (WidgetTasbihHelper.refreshAllWidgets) — if the broadcast
 *      is dropped, the widget never redraws after a tap, so it keeps
 *      showing the count from when it was added;
 *  (2) the in-app screen's SharedPreferences cache does not see native
 *      writes, so a later Dart persist could overwrite the widget's
 *      increments with the screen's stale in-memory counter (fixed on the
 *      Dart side in tasbeeh_screen.dart: reload() before reading, and the
 *      zekr field no longer rewrites the counter on every keystroke).
 * Fix (1) here: TasbihWidgetReceiver now redraws the tasbih instances
 * DIRECTLY via AppWidgetManager.updateAppWidget right after incrementing,
 * and refreshAllWidgets does the same — the broadcast is kept only as a
 * belt-and-braces extra for the other providers.
 */
class TasbihWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (appWidgetId in appWidgetIds) {
            try {
                updateAppWidget(context, appWidgetManager, appWidgetId)
            } catch (e: Exception) {
                // Last resort: minimal fallback layout instead of the
                // system «يتعذّر تحميل الأداة» error card.
                NativeLogger.log(
                    context,
                    "Widget.tasbih: onUpdate failed " +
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

    companion object {

        /**
         * Directly redraws every tasbih widget instance, bypassing the
         * APPWIDGET_UPDATE broadcast round-trip. Called by
         * TasbihWidgetReceiver right after a tap increment and by
         * WidgetTasbihHelper.refreshAllWidgets, so a tap shows the new
         * count immediately even if the broadcast is dropped.
         */
        fun updateAllInstances(context: Context) {
            try {
                val manager = AppWidgetManager.getInstance(context)
                val ids = manager.getAppWidgetIds(
                    ComponentName(context, TasbihWidgetProvider::class.java),
                )
                var updated = 0
                for (id in ids) {
                    updateAppWidget(context, manager, id)
                    updated++
                }
                NativeLogger.log(
                    context,
                    "Widget.tasbih: direct update applied to " +
                        "$updated instance(s)",
                )
            } catch (e: Exception) {
                NativeLogger.log(
                    context,
                    "Widget.tasbih: direct update failed " +
                        "(${e.javaClass.simpleName}): ${e.message}",
                )
            }
        }

        fun updateAppWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int,
        ) {
            val views = RemoteViews(context.packageName, R.layout.widget_tasbih)
            if (!NativeThemeMode.isDark(context)) {
                views.setInt(R.id.widget_tasbih_root, "setBackgroundResource", R.drawable.widget_bg_light)
                views.setTextColor(R.id.tv_tasbih_count, NativeThemeMode.accentText(false))
                views.setTextColor(R.id.tv_tasbih_zekr, NativeThemeMode.primaryText(false))
                views.setTextColor(R.id.tv_tasbih_title, NativeThemeMode.accentText(false))
                views.setTextColor(R.id.tv_tasbih_hint, NativeThemeMode.accentText(false))
            }
            // Defaults first — the widget is never blank even if the read
            // below fails.
            views.setTextViewText(R.id.tv_tasbih_count, toArabicDigits("0 / 33"))
            views.setTextViewText(R.id.tv_tasbih_zekr, "سبحان الله")
            // Click target next — independent of the state read, so the
            // widget stays tappable even when the read fails.
            try {
                val tapIntent = WidgetTasbihHelper.tasbihTapPendingIntent(
                    context,
                    WidgetTasbihHelper.REQUEST_CODE_TASBIH_WIDGET,
                )
                views.setOnClickPendingIntent(R.id.widget_tasbih_root, tapIntent)
                views.setOnClickPendingIntent(R.id.tv_tasbih_count, tapIntent)
            } catch (e: Exception) {
                NativeLogger.log(
                    context,
                    "Widget.tasbih: click binding failed " +
                        "(${e.javaClass.simpleName}): ${e.message}",
                )
            }
            // Counter fill — any failure keeps the defaults above.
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
            // Always apply — and never let an apply failure escape onUpdate.
            try {
                appWidgetManager.updateAppWidget(appWidgetId, views)
            } catch (e: Exception) {
                NativeLogger.log(
                    context,
                    "Widget.tasbih: apply failed " +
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
}
