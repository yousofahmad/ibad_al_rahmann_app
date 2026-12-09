package app.ibad_al_rahmann

import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager

/**
 * BatteryInfo — battery level + charging state for diagnostics (Dec 9 2026).
 *
 * Yousef asked to store the battery percentage in the log so a future
 * report can tell a dead phone apart from an app bug: on 2026-12-09 the
 * Fajr adhan (05:07) never fired and the phone was found dead in the
 * morning, but the log had no battery level, so the miss could not be
 * attributed from the report alone.
 *
 * Log format (stable, grep-friendly, one format on both sides):
 *   "Battery: 23% charging=false"  — or "Battery: unknown" when unreadable.
 * No permission is needed: ACTION_BATTERY_CHANGED is a sticky broadcast
 * and registerReceiver(null, …) just returns its last intent.
 */
object BatteryInfo {

    /** Level 0–100 and whether any charger is connected; nulls when unreadable. */
    data class Info(val level: Int?, val charging: Boolean?)

    fun read(context: Context): Info {
        return try {
            val battery = context.registerReceiver(
                null,
                IntentFilter(Intent.ACTION_BATTERY_CHANGED),
            )
            val level = battery?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
            val scale = battery?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
            val plugged = battery?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0
            if (level < 0 || scale <= 0) Info(null, null)
            else Info((level * 100) / scale, plugged != 0)
        } catch (_: Exception) {
            Info(null, null)
        }
    }

    /** The one log format, used by Kotlin log lines and the Dart report header. */
    fun summary(context: Context): String {
        val info = read(context)
        return format(info.level, info.charging)
    }

    fun format(level: Int?, charging: Boolean?): String {
        if (level == null || level < 0 || level > 100 || charging == null) {
            return "Battery: unknown"
        }
        return "Battery: $level% charging=$charging"
    }
}
