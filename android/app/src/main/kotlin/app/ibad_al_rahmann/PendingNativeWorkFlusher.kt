package app.ibad_al_rahmann

import android.content.Context
import org.json.JSONArray
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Root fix for the 2026-12-20 missed-notification report.
 *
 * android_alarm_manager_plus runs Dart callbacks in its own FlutterEngine
 * with no plugin-registration hook, and the app-local
 * native_notifications plugin is not in GeneratedPluginRegistrant, so
 * every native call from a background isolate throws
 * MissingPluginException (cancelAlarms / startNativePrayerEngine /
 * scheduleAlarms / updatePrayerNotification at 05:06, six minutes
 * before Fajr). Dart already persisted the undeliverable alarm batch
 * (flutter.pending_native_alarm_batch_v1) and now also flags
 * flutter.native_rebuild_requested_v1 — but replay only happened on
 * the next foreground rebuild, which may be hours later.
 *
 * This flusher is the native side of that contract: any native entry
 * point that runs without Dart (app process start, persistent-bar
 * service tick, boot / package-replaced / time-change, midnight
 * refresh) checks the two persisted keys and, when present, schedules
 * the batch directly with AlarmManager, regenerates the prayer cache,
 * re-runs the native prayer engine (adhan/pre/iqama) and the native
 * azkar/wird scheduler, then clears the keys. Cheap when idle: two
 * preference reads. Firing stays logged in the one main log via
 * NativeLogger / AlarmReceiver (rule 58).
 */
object PendingNativeWorkFlusher {
    const val PENDING_BATCH_KEY = "flutter.pending_native_alarm_batch_v1"
    const val REBUILD_REQUESTED_KEY = "flutter.native_rebuild_requested_v1"

    private val flushing = AtomicBoolean(false)

    fun hasPendingWork(context: Context): Boolean {
        val prefs = context.getSharedPreferences(
            "FlutterSharedPreferences", Context.MODE_PRIVATE,
        )
        return prefs.getBoolean(REBUILD_REQUESTED_KEY, false) ||
            !prefs.getString(PENDING_BATCH_KEY, null).isNullOrEmpty()
    }

    /** Returns true when pending work was found and applied. */
    fun flush(context: Context, trigger: String): Boolean {
        if (!hasPendingWork(context)) return false
        if (!flushing.compareAndSet(false, true)) return false
        try {
            val flutterPrefs = context.getSharedPreferences(
                "FlutterSharedPreferences", Context.MODE_PRIVATE,
            )
            val rawBatch = flutterPrefs.getString(PENDING_BATCH_KEY, null)
            var scheduled = 0
            var dropped = 0
            if (!rawBatch.isNullOrEmpty()) {
                val alarms = JSONArray(rawBatch)
                val editor = context.getSharedPreferences(
                    "AzkarNativePrefs", Context.MODE_PRIVATE,
                ).edit()
                for (i in 0 until alarms.length()) {
                    val alarm = alarms.optJSONObject(i) ?: continue
                    if (!alarm.has("id")) { dropped++; continue }
                    fun str(key: String): String? =
                        if (alarm.isNull(key)) null else alarm.optString(key).ifEmpty { null }
                    try {
                        MainActivity.scheduleAlarmInternal(
                            context, editor,
                            alarm.optInt("id"),
                            alarm.optInt("year", -1),
                            alarm.optInt("month", -1),
                            alarm.optInt("day", -1),
                            alarm.optInt("hour", 6),
                            alarm.optInt("minute", 0),
                            str("sound") ?: str("soundName") ?: "nafis",
                            str("title"), str("body"), str("payload"),
                            false, str("audioPath"),
                            alarm.optInt("intervalMinutes", 0),
                            str("custom_sound_name"),
                            str("allowed_days"),
                            if (alarm.has("season_end_epoch") &&
                                !alarm.isNull("season_end_epoch")
                            ) alarm.optLong("season_end_epoch") else null,
                        )
                        scheduled++
                    } catch (e: Exception) {
                        dropped++
                        NativeLogger.logFailure(
                            context, "pending_batch_alarm_failed", e,
                            mapOf("trigger" to trigger, "alarmId" to alarm.optInt("id")),
                        )
                    }
                }
                editor.apply()
            }
            // Clear BEFORE the engine rebuild: scheduleToday/scheduleAzkar
            // replace by ID, and a crash mid-rebuild must not replay a
            // stale batch over fresher foreground scheduling.
            flutterPrefs.edit()
                .remove(PENDING_BATCH_KEY)
                .remove(REBUILD_REQUESTED_KEY)
                .commit()

            try {
                NativePrayerManager.generateThirtyDayCache(context)
            } catch (e: Exception) {
                NativeLogger.logFailure(context, "pending_flush_cache_failed", e,
                    mapOf("trigger" to trigger))
            }
            NativePrayerScheduler.scheduleToday(context)
            try {
                NativeAzkarScheduler.scheduleAzkar(context)
            } catch (e: Exception) {
                NativeLogger.logFailure(context, "pending_flush_azkar_failed", e,
                    mapOf("trigger" to trigger))
            }
            NativeLogger.logEvent(
                context, "pending_native_work_flushed",
                mapOf(
                    "trigger" to trigger,
                    "alarm_count" to scheduled,
                    "dropped" to dropped,
                    "missingAdhanAlarms" to NativePrayerScheduler
                        .verifyAdhanAlarms(context, applyFiredGrace = true).toString(),
                    "battery" to BatteryInfo.summary(context).removePrefix("Battery: "),
                ),
            )
            return true
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "pending_native_work_flush_failed", e,
                mapOf("trigger" to trigger))
            return false
        } finally {
            flushing.set(false)
        }
    }
}
