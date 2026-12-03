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
 */
class TasbihWidgetReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action != WidgetTasbihHelper.ACTION_TASBIH_INCREMENT) return
        try {
            val state = WidgetTasbihHelper.incrementTasbih(context)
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
