package app.ibad_al_rahmann

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Raddid #1 — widget tasbih tap receiver.
 *
 * Tapping the tasbih area of any home widget increments the SAME
 * SharedPreferences counter the in-app tasbih screen uses
 * (see WidgetTasbihHelper), without opening the app, then refreshes all
 * widgets so the new count shows immediately.
 *
 * Declared in AndroidManifest.xml (exported=false; only the app's own
 * widget PendingIntents target it). No sound or vibration is triggered
 * from the widget (Rule 13).
 *
 * The counter was reported stuck at 4/33 for 2 days (Dec 2026): the tap
 * increment itself worked, but the redraw relied ONLY on the
 * APPWIDGET_UPDATE broadcast round-trip, and if that broadcast was
 * dropped the widget kept showing the stale count. The receiver now
 * redraws the tasbih instances DIRECTLY via AppWidgetManager right after
 * incrementing (TasbihWidgetProvider.updateAllInstances) — the broadcast
 * refresh is kept only as an extra for the other providers.
 */
class TasbihWidgetReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action != WidgetTasbihHelper.ACTION_TASBIH_INCREMENT) return
        NativeLogger.log(context, "Widget.tasbih: tap received")
        try {
            val state = WidgetTasbihHelper.incrementTasbih(context)
            // Direct redraw — bypasses the APPWIDGET_UPDATE broadcast
            // round-trip, so the new count shows even if the broadcast
            // is dropped.
            TasbihWidgetProvider.updateAllInstances(context)
            WidgetTasbihHelper.refreshAllWidgets(context)
            NativeLogger.log(
                context,
                "Widget.tasbih: tap handled, count=${state.count} " +
                    "target=${state.target} targetMode=${state.targetMode}",
            )
        } catch (e: Exception) {
            NativeLogger.log(
                context,
                "Widget.tasbih: tap failed " +
                    "(${e.javaClass.simpleName}): ${e.message}",
            )
        }
    }
}
