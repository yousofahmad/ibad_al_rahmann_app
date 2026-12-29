package app.ibad_al_rahmann

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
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
    const val PENDING_CANCEL_IDS_KEY = "flutter.pending_cancel_alarm_ids_v1"
    // Bumped by Dart on every undeliverable native call. SharedPreferences
    // listeners only fire on value CHANGE: the rebuild flag stayed true
    // and the batch JSON identical across rebuilds, so the watcher never
    // fired on 2026-12-23 and the batch sat unflushed all day. The nonce
    // always changes, so the watcher always runs.
    const val NATIVE_WORK_NONCE_KEY = "flutter.native_work_nonce_v1"
    const val PERSISTENT_BAR_SYNC_KEY =
        "flutter.persistent_bar_native_sync_requested_v1"

    private val flushing = AtomicBoolean(false)

    fun hasPendingWork(context: Context): Boolean {
        val prefs = context.getSharedPreferences(
            "FlutterSharedPreferences", Context.MODE_PRIVATE,
        )
        return prefs.getBoolean(REBUILD_REQUESTED_KEY, false) ||
            prefs.getLong(
                NativePrayerScheduler.FORCE_REBUILD_GENERATION_KEY, 0L,
            ) != 0L ||
            prefs.getBoolean("flutter.native_reschedule_pending", false) ||
            !prefs.getString(PENDING_BATCH_KEY, null).isNullOrEmpty() ||
)            !prefs.getString(PENDING_CANCEL_IDS_KEY, null).isNullOrEmpty() ||
            prefs.getBoolean(PERSISTENT_BAR_SYNC_KEY, false)
    }

    /**
     * Case 38: blocking apply for the Dart rebuild path. If the
     * prefs-watcher flush is already running, wait for it (bounded)
     * and then flush again if newer work was persisted meanwhile —
     * the Dart caller must not report failure while its batch is
     * being applied by the watcher, and must not race it with
     * direct cancel/schedule calls.
     */
    private fun hasPersistedBatchWork(context: Context): Boolean {
        val prefs = context.getSharedPreferences(
            "FlutterSharedPreferences", Context.MODE_PRIVATE,
        )
)        return prefs.getBoolean(REBUILD_REQUESTED_KEY, false) ||
            !prefs.getString(PENDING_BATCH_KEY, null).isNullOrEmpty() ||
            !prefs.getString(PENDING_CANCEL_IDS_KEY, null).isNullOrEmpty() ||
            prefs.getBoolean(PERSISTENT_BAR_SYNC_KEY, false)
    }

    /**
     * Applies a persistent-bar update/stop deferred from a background
     * Dart isolate (no native_notifications channel there). SYNC
     * recalculates natively and stops the bar when disabled.
     */
    private fun applyPersistentBarSync(context: Context, trigger: String) {
        val prefs = context.getSharedPreferences(
            "FlutterSharedPreferences", Context.MODE_PRIVATE,
        )
        if (!prefs.getBoolean(PERSISTENT_BAR_SYNC_KEY, false)) return
        prefs.edit().remove(PERSISTENT_BAR_SYNC_KEY).commit()
        val enabled = prefs.getBoolean(
            "flutter.persistent_notification_enabled", true,
        )
        if (!enabled && !PrayerNotificationService.barInstanceRunning) {
            NativeLogger.logEvent(
                context, "persistent_bar_sync_applied",
                mapOf(
                    "trigger" to trigger,
                    "enabled" to false,
                    "reason" to "bar_not_running_nothing_to_stop",
                ),
            )
            return
        }
        val intent = Intent(context, PrayerNotificationService::class.java)
            .apply { action = "SYNC" }
        try {
            if (PrayerNotificationService.barInstanceRunning) {
                context.startService(intent)
            } else {
                androidx.core.content.ContextCompat
                    .startForegroundService(context, intent)
            }
            NativeLogger.logEvent(
                context, "persistent_bar_sync_applied",
                mapOf("trigger" to trigger, "enabled" to enabled),
            )
        } catch (e: Exception) {
            NativeLogger.logFailure(
                context, "persistent_bar_sync_failed", e,
                mapOf("trigger" to trigger, "enabled" to enabled),
            )
        }
    }

    fun flushBlocking(context: Context, trigger: String): Boolean {
        val deadlineMs = System.currentTimeMillis() + 35_000L
        while (true) {
            if (flush(context, trigger)) return true
            if (!hasPendingWork(context)) return true
            if (System.currentTimeMillis() >= deadlineMs) {
                NativeLogger.log(
                    context,
                    "PendingNativeWorkFlusher: flushBlocking timed out trigger=$trigger",
                )
                return false
            }
            try {
                Thread.sleep(100L)
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
                return false
            }
        }
    }

    /** Returns true when pending work was found and applied. */
    fun flush(context: Context, trigger: String): Boolean {
        if (!hasPendingWork(context)) return false
        if (!flushing.compareAndSet(false, true)) return false
        var appliedAny = false
        try {
          // Bar-only sync must not trigger a full prayer rebuild.
          if (!hasPersistedBatchWork(context) ||
              (context.getSharedPreferences(
                  "FlutterSharedPreferences", Context.MODE_PRIVATE,
              ).getBoolean(PERSISTENT_BAR_SYNC_KEY, false) &&
                  !context.getSharedPreferences(
                      "FlutterSharedPreferences", Context.MODE_PRIVATE,
                  ).getBoolean(REBUILD_REQUESTED_KEY, false) &&
                  context.getSharedPreferences(
                      "FlutterSharedPreferences", Context.MODE_PRIVATE,
                  ).getString(PENDING_BATCH_KEY, null).isNullOrEmpty() &&
                  context.getSharedPreferences(
                      "FlutterSharedPreferences", Context.MODE_PRIVATE,
                  ).getString(PENDING_CANCEL_IDS_KEY, null).isNullOrEmpty())
          ) {
              applyPersistentBarSync(context, trigger)
              if (!hasPendingWork(context)) return true
          }
          // Loop until drained: work persisted mid-flush (its nonce
          // bump dropped because we were already running) must not
          // wait for the 60s poll.
          var rounds = 0
          // Repeat only for newly persisted batch/cancel/rebuild
          // work. A force generation / reschedule-pending flag alone
          // means the queued background rebuild already owns it;
          // looping would just re-merge into the same task.
          while (rounds < 5 && hasPendingWork(context) &&
              (rounds == 0 || hasPersistedBatchWork(context))) {
            rounds++
            appliedAny = true
            val rebuildRequestedAtRoundStart = context.getSharedPreferences(
                "FlutterSharedPreferences", Context.MODE_PRIVATE,
            ).getBoolean(REBUILD_REQUESTED_KEY, false)
            // User timing save: forced rebuild, generation cleared by
            // NativePrayerScheduler only after it completes.
            val forceGeneration = context.getSharedPreferences(
                "FlutterSharedPreferences", Context.MODE_PRIVATE,
            ).getLong(NativePrayerScheduler.FORCE_REBUILD_GENERATION_KEY, 0L)
            val flutterPrefs = context.getSharedPreferences(
                "FlutterSharedPreferences", Context.MODE_PRIVATE,
            )
            // Cancels FIRST, batch second: an id cancelled and re-armed
            // in the same rebuild (salawat 950) must end up armed.
            var cancelled = 0
            var existed = 0
            val cancelledTypes = mutableSetOf<String>()
            val rawCancels = flutterPrefs.getString(PENDING_CANCEL_IDS_KEY, null)
            if (!rawCancels.isNullOrEmpty()) {
                try {
                    val ids = JSONArray(rawCancels)
                    val alarmManager = context.getSystemService(
                        Context.ALARM_SERVICE,
                    ) as AlarmManager
                    val editor = context.getSharedPreferences(
                        "AzkarNativePrefs", Context.MODE_PRIVATE,
                    ).edit()
                    for (i in 0 until ids.length()) {
                        val id = ids.optInt(i, -1)
                        if (id < 0) continue
                        val intent = Intent(context, AlarmReceiver::class.java)
                        val existingPendingIntent = PendingIntent.getBroadcast(
                            context, id, intent,
                            PendingIntent.FLAG_IMMUTABLE or
                                PendingIntent.FLAG_NO_CREATE,
                        )
                        if (existingPendingIntent != null) existed++
                        cancelledTypes.add(NotificationLogPolicy.typeFor(id, null, null))
                        val pendingIntent = existingPendingIntent ?: PendingIntent.getBroadcast(
                            context, id, intent,
                            PendingIntent.FLAG_IMMUTABLE or
                                PendingIntent.FLAG_UPDATE_CURRENT,
                        )
                        alarmManager.cancel(pendingIntent)
                        editor.putBoolean("alarm_${id}_active", false)
                        try {
                            val legacyIntent = Intent().setClassName(
                                context,
                                "com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver",
                            )
                            val legacyPi = PendingIntent.getBroadcast(
                                context, id, legacyIntent,
                                PendingIntent.FLAG_IMMUTABLE or
                                    PendingIntent.FLAG_UPDATE_CURRENT,
                            )
                            alarmManager.cancel(legacyPi)
                        } catch (e: Exception) {
                            NativeLogger.logFailure(context, "alarm_cancel_failed", e, mapOf("alarmId" to id, "type" to NotificationLogPolicy.typeFor(id, null, null), "identity" to "legacy"))
                        }
                        cancelled++
                    }
                    editor.apply()
                    NativeLogger.logEvent(
                        context, "alarms_cancelled",
                        mapOf("count" to cancelled, "existedCount" to existed, "types" to cancelledTypes.joinToString(","), "reason" to "pending_native_work", "trigger" to trigger),
                    )
                } catch (e: Exception) {
                    NativeLogger.logFailure(
                        context, "pending_cancel_apply_failed", e,
                        mapOf("trigger" to trigger),
                    )
                }
            }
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
                        val outcome = MainActivity.scheduleAlarmInternal(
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
                        if (outcome == "dropped_past" || outcome == "failed") dropped++ else scheduled++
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
            // Compare-and-remove: Dart may persist a NEWER batch/cancel
            // set while this flush runs; deleting it unread would lose
            // alarms. Only clear values identical to what we applied —
            // a newer value stays, and its nonce bump re-triggers us.
            val rebuildAtStart = rebuildRequestedAtRoundStart
            val clearEditor = flutterPrefs.edit()
            if (flutterPrefs.getString(PENDING_BATCH_KEY, null) == rawBatch) {
                clearEditor.remove(PENDING_BATCH_KEY)
            }
            if (flutterPrefs.getString(PENDING_CANCEL_IDS_KEY, null) == rawCancels) {
                clearEditor.remove(PENDING_CANCEL_IDS_KEY)
            }
            // Only clear the rebuild flag we actually honoured; a
            // flag raised mid-flush stays for the next round.
            if (rebuildAtStart) clearEditor.remove(REBUILD_REQUESTED_KEY)
            clearEditor.commit()

            // Prayer alarms first: the 30-day cache and azkar/wird
            // rebuild must never delay re-arming the next adhan with
            // the user's new timing. A forced timing save waits for
            // the background rebuild to land (caller is off the main
            // thread on the Dart apply path); from the main thread it
            // queues and the follow-up work rides the same thread.
            val rebuildCompleted = NativePrayerScheduler.scheduleToday(
                context,
                force = forceGeneration != 0L,
                reason = if (forceGeneration != 0L) {
                    "user_timing_save"
                } else {
                    "pending_native_work_$trigger"
                },
                waitForCompletion = true,
                forceGeneration = forceGeneration,
            )
            val followUp: () -> Unit = {
                try {
                    NativeAzkarScheduler.scheduleAzkar(context)
                } catch (e: Exception) {
                    NativeLogger.logFailure(context, "pending_flush_azkar_failed", e,
                        mapOf("trigger" to trigger))
                }
                try {
                    NativePrayerManager.generateThirtyDayCache(context)
                } catch (e: Exception) {
                    NativeLogger.logFailure(context, "pending_flush_cache_failed", e,
                        mapOf("trigger" to trigger))
                }
            }
            if (rebuildCompleted) {
                followUp()
            } else {
                NativePrayerScheduler.enqueueSchedulingWork(context, followUp)
            }
            applyPersistentBarSync(context, trigger)
            NativeLogger.logEvent(
                context, "pending_native_work_flushed",
                mapOf(
                    "trigger" to trigger,
                    "alarm_count" to scheduled,
                    "cancelled_count" to cancelled,
                    "dropped" to dropped,
                    "forceTimingSave" to (forceGeneration != 0L),
                    "rebuildCompleted" to rebuildCompleted,
                    "missingAdhanAlarms" to NativePrayerScheduler
                        .verifyAdhanAlarms(context, applyFiredGrace = true).toString(),
                    "battery" to BatteryInfo.summary(context).removePrefix("Battery: "),
                ),
            )
          }
            return appliedAny
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "pending_native_work_flush_failed", e,
                mapOf("trigger" to trigger))
            return false
        } finally {
            flushing.set(false)
        }
    }
}
