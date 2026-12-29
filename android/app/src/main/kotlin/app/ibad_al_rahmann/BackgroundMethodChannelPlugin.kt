package app.ibad_al_rahmann

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel

class BackgroundMethodChannelPlugin : FlutterPlugin {
    private var channel: MethodChannel? = null
    private lateinit var context: Context

    companion object {
        private const val CHANNEL = "app.ibad_al_rahmann/native_notifications"
        var currentChannel: MethodChannel? = null
        
        // Keep a static reference for MainActivity to use if needed, 
        // though plugin registration is preferred.
        fun setupMethodChannel(context: Context, methodChannel: MethodChannel) {
            val instance = BackgroundMethodChannelPlugin()
            instance.context = context
            instance.channel = methodChannel
            instance.setup(methodChannel)
        }
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, CHANNEL)
        currentChannel = channel
        setup(channel!!)
        // Flush any pending navigation payload that arrived before the channel was ready
        val pending = MainActivity.pendingNavigationPayload
        if (pending != null) {
            NativeLogger.logEvent(context, "pending_navigation_payload_flushed", mapOf("payload" to pending))
            channel!!.invokeMethod("onPayloadReceived", pending)
            MainActivity.pendingNavigationPayload = null
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        if (currentChannel == channel) currentChannel = null
        channel = null
    }

    private fun setup(methodChannel: MethodChannel) {
        methodChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "nativeLog" -> {
                    val message = call.argument<String>("message") ?: ""
                    NativeLogger.log(context, "[Flutter] $message")
                    result.success(null)
                }
                // ── Log helpers ─────────────────────────────────────────────
                "getNativeLog" -> {
                    val lines = call.argument<Int>("lines") ?: 300
                    result.success(NativeLogger.tail(context, lines))
                }
                "clearNativeLog" -> {
                    NativeLogger.clear(context)
                    result.success(null)
                }
                "getNativeLogPath" -> {
                    result.success(NativeLogger.getLogFile(context).absolutePath)
                }
                // ── Battery diagnostics (Dec 9 2026, Yousef) ───────────────
                // Battery level + charging state for the diagnostic report
                // header and the app-open log line, so a future report can
                // tell a dead phone apart from an app bug. Returns
                // {"level": 23, "charging": false} or null when unreadable;
                // Dart formats it with the same "Battery: 23% charging=false"
                // format the native log lines use.
                "getBatteryInfo" -> {
                    val info = BatteryInfo.read(context)
                    if (info.level == null || info.charging == null) {
                        result.success(null)
                    } else {
                        result.success(mapOf("level" to info.level, "charging" to info.charging))
                    }
                }
                // ────────────────────────────────────────────────────────────
                // ── Nekhtem overlay play state (Dec 11 2026) ────────────────
                // Dart forwards verse-player state (loading / playing /
                // idle / error) so the overlay play button is never
                // silent: spinner while loading, pause icon while
                // playing, red ring + Toast on error.
                "nekhtemOverlayPlayState" -> {
                    val state = call.argument<String>("state") ?: "idle"
                    NekhtemOverlay.onPlayState(state)
                    result.success(null)
                }
                "getLaunchPayload" -> {
                    result.success(MainActivity.getAndClearLaunchPayload())
                }
                "cancelAlarm" -> {
                    val id = call.argument<Int>("id")
                    if (id == null) {
                        NativeLogger.logEvent(context, "alarm_cancel_skipped", mapOf("reason" to "missing_id"))
                        result.error("missing_id", "cancelAlarm requires id", null)
                    } else {
                    val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
                    val intent = Intent(context, AlarmReceiver::class.java)
                    val existingPendingIntent = PendingIntent.getBroadcast(context, id, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE)
                    val pendingIntent = existingPendingIntent ?: PendingIntent.getBroadcast(context, id, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
                    alarmManager.cancel(pendingIntent)
                    context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
                        .edit().putBoolean("alarm_${id}_active", false).apply()
                    NativeLogger.logEvent(context, "alarm_cancelled", mapOf("alarmId" to id, "type" to NotificationLogPolicy.typeFor(id, null, null), "existed" to (existingPendingIntent != null), "reason" to "dart_channel"))
                    result.success("Canceled")
                    }
                }
                "cancelAlarms" -> {
                    val ids = call.argument<List<Int>>("ids")
                    if (ids == null) {
                        NativeLogger.logEvent(context, "alarms_cancel_skipped", mapOf("reason" to "missing_ids"))
                        result.error("missing_ids", "cancelAlarms requires ids", null)
                    } else {
                        // Batch cancels (up to 501 salawat ids) run off
                        // the main thread; Dart awaits completion.
                        Thread {
                            var failure: Exception? = null
                            try {
                                val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
                                val prefs = context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
                                val editor = prefs.edit()
                                var existedCount = 0
                                for (id in ids) {
                                    val intent = Intent(context, AlarmReceiver::class.java)
                                    val existingPendingIntent = PendingIntent.getBroadcast(context, id, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE)
                                    if (existingPendingIntent != null) existedCount++
                                    val pendingIntent = existingPendingIntent ?: PendingIntent.getBroadcast(context, id, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
                                    alarmManager.cancel(pendingIntent)
                                    editor.putBoolean("alarm_${id}_active", false)
                                    try {
                                        val legacyIntent = Intent().setClassName(context, "com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver")
                                        val legacyPi = PendingIntent.getBroadcast(context, id, legacyIntent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
                                        alarmManager.cancel(legacyPi)
                                    } catch (e: Exception) {
                                        NativeLogger.logFailure(context, "alarm_cancel_failed", e, mapOf("alarmId" to id, "type" to NotificationLogPolicy.typeFor(id, null, null), "identity" to "legacy"))
                                    }
                                }
                                editor.apply()
                                NativeLogger.logEvent(context, "alarms_cancelled", mapOf("count" to ids.size, "existedCount" to existedCount, "reason" to "dart_channel_batch"))
                            } catch (e: Exception) {
                                failure = e
                                NativeLogger.logFailure(context, "alarms_cancel_batch_failed", e)
                            }
                            android.os.Handler(android.os.Looper.getMainLooper()).post {
                                if (failure == null) {
                                    result.success(mapOf("cancelled" to ids.size))
                                } else {
                                    result.error("alarms_cancel_failed", failure.message, null)
                                }
                            }
                        }.start()
                    }
                }
                "scheduleAlarm" -> {
                    val id = call.argument<Int>("id")
                    if (id == null) {
                        NativeLogger.logEvent(context, "alarm_schedule_skipped", mapOf("reason" to "missing_id"))
                        result.error("missing_id", "scheduleAlarm requires id", null)
                    } else {
                        val year = call.argument<Int>("year") ?: -1
                        val month = call.argument<Int>("month") ?: -1
                        val day = call.argument<Int>("day") ?: -1
                        val hour = call.argument<Int>("hour") ?: 6
                        val minute = call.argument<Int>("minute") ?: 0
                        val soundName = call.argument<String>("sound") ?: call.argument<String>("soundName") ?: "nafis"
                        val title = call.argument<String>("title")
                        val body = call.argument<String>("body")
                        val payload = call.argument<String>("payload")
                        val audioPath = call.argument<String>("audioPath")
                        val intervalMinutes = call.argument<Int>("intervalMinutes") ?: 0
                        val allowedDays = call.argument<String>("allowed_days")
                        val seasonEndEpoch = call.argument<Long>("season_end_epoch")
                        val customSoundName = call.argument<String>("custom_sound_name")
                        Thread {
                            var outcome = "failed"
                            try {
                                val prefs = context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
                                val editor = prefs.edit()
                                outcome = MainActivity.scheduleAlarmInternal(context, editor, id, year, month, day, hour, minute, soundName, title, body, payload, false, audioPath, intervalMinutes, customSoundName, allowedDays, seasonEndEpoch)
                                editor.apply()
                            } catch (e: Exception) {
                                NativeLogger.logFailure(context, "alarm_schedule_failed", e, mapOf("alarmId" to id, "type" to NotificationLogPolicy.typeFor(id, payload, title)))
                            }
                            NativeLogger.logEvent(context, "alarm_schedule_result", mapOf("alarmId" to id, "type" to NotificationLogPolicy.typeFor(id, payload, title), "outcome" to outcome, "trigger" to "dart_channel"))
                            android.os.Handler(android.os.Looper.getMainLooper()).post {
                                if (outcome == "dropped_past" || outcome == "failed") {
                                    result.error(outcome, "Alarm was not scheduled: $outcome", null)
                                } else {
                                    result.success(outcome)
                                }
                            }
                        }.start()
                    }
                }
                "scheduleAlarms" -> {
                    val alarms = call.argument<List<Map<String, Any>>>("alarms")
                    if (alarms == null) {
                        NativeLogger.logEvent(context, "alarms_schedule_skipped", mapOf("reason" to "missing_alarms"))
                        result.error("missing_alarms", "scheduleAlarms requires alarms", null)
                    } else {
                        Thread {
                            var scheduled = 0
                            var droppedPast = 0
                            var failed = 0
                            var invalid = 0
                            try {
                                val prefs = context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
                                val editor = prefs.edit()
                                for (alarm in alarms) {
                                    val id = alarm["id"] as? Int
                                    if (id == null) {
                                        invalid++
                                        continue
                                    }
                                    val year = alarm["year"] as? Int ?: -1
                                    val month = alarm["month"] as? Int ?: -1
                                    val day = alarm["day"] as? Int ?: -1
                                    val hour = alarm["hour"] as? Int ?: 6
                                    val minute = alarm["minute"] as? Int ?: 0
                                    val soundName = alarm["sound"] as? String ?: alarm["soundName"] as? String ?: "nafis"
                                    val title = alarm["title"] as? String
                                    val body = alarm["body"] as? String
                                    val payload = alarm["payload"] as? String
                                    val audioPath = alarm["audioPath"] as? String
                                    val intervalMinutes = alarm["intervalMinutes"] as? Int ?: 0
                                    val customSoundName = alarm["custom_sound_name"] as? String
                                    val allowedDays = alarm["allowed_days"] as? String
                                    val seasonEndEpoch = (alarm["season_end_epoch"] as? Number)?.toLong()
                                    when (MainActivity.scheduleAlarmInternal(context, editor, id, year, month, day, hour, minute, soundName, title, body, payload, false, audioPath, intervalMinutes, customSoundName, allowedDays, seasonEndEpoch)) {
                                        "dropped_past" -> droppedPast++
                                        "failed" -> failed++
                                        else -> scheduled++
                                    }
                                }
                                editor.apply()
                            } catch (e: Exception) {
                                failed++
                                NativeLogger.logFailure(context, "alarms_schedule_batch_failed", e)
                            }
                            NativeLogger.logEvent(
                                context, "alarms_schedule_result",
                                mapOf("scheduled" to scheduled, "droppedPast" to droppedPast, "failed" to failed, "invalid" to invalid, "trigger" to "dart_channel_batch"),
                            )
                            android.os.Handler(android.os.Looper.getMainLooper()).post {
                                result.success(mapOf("scheduled" to scheduled, "droppedPast" to droppedPast, "failed" to failed, "invalid" to invalid))
                            }
                        }.start()
                    }
                }
                "printAllAlarms" -> {
                    val prefs = context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
                    val allEntries = prefs.all
                    val activeAlarms = allEntries.keys.filter { it.endsWith("_active") && prefs.getBoolean(it, false) }
                        .map { it.replace("alarm_", "").replace("_active", "") }
                        
                    val sb = java.lang.StringBuilder()
                    sb.append("--- ALARM AUDIT LOG ---\n")
                    for (id in activeAlarms) {
                        val year = prefs.getInt("alarm_${id}_year", -1)
                        val month = prefs.getInt("alarm_${id}_month", -1)
                        val day = prefs.getInt("alarm_${id}_day", -1)
                        val hour = prefs.getInt("alarm_${id}_hour", -1)
                        val min = prefs.getInt("alarm_${id}_minute", -1)
                        val sound = prefs.getString("alarm_${id}_sound", "default")
                        val payload = prefs.getString("alarm_${id}_payload", "none")
                        val title = prefs.getString("alarm_${id}_title", "No Title")
                        
                        sb.append("ID: $id | Time: $hour:$min | Date: $year-$month-$day | Sound: $sound | Payload: $payload | Title: $title\n")
                    }
                    sb.append("-----------------------\n")
                    NativeLogger.log(context, sb.toString())
                    result.success(sb.toString())
                }
                // ── Adhan diagnostics (Fajr P0) ─────────────────────────────
                // Returns the adhan IDs (100-104) that should be scheduled
                // (mode != "none") but have no PendingIntent in AlarmManager.
                // Empty list = all enabled adhan alarms present. Used by the
                // صلاتي screen to warn when the Fajr adhan (100) is missing.
                "checkAdhanAlarms" -> {
                    // P3-5: the engine rebuilds on a background thread
                    // (startNativePrayerEngine), so a bare existence check
                    // can flash a false "missing adhan" banner while the
                    // rebuild is still in flight — and a consumed one-shot
                    // (e.g. Fajr 100 fired at 05:00) reads as missing until
                    // the next scheduleToday. If anything is missing,
                    // re-drive the engine and re-check once it settles
                    // (up to ~3s) before answering; the fired-grace in
                    // verifyAdhanAlarms covers the 110-fire rebuild window.
                    // Answered from a worker thread; the result is posted
                    // back to the main thread, and always delivered exactly
                    // once. Dart's call site is unchanged (it awaits this
                    // method); prayer_focus_screen.dart itself is untouched.
                    Thread {
                        var missing: List<Int> = emptyList()
                        var inexact: List<Int> = emptyList()
                        var iqamaMissing: List<Int> = emptyList()
                        var iqamaInexact: List<Int> = emptyList()
                        fun refresh() {
                            missing = NativePrayerScheduler.verifyAdhanAlarms(context)
                            inexact = NativePrayerScheduler.inexactAdhanAlarms(context)
                            iqamaMissing = NativePrayerScheduler.verifyIqamaAlarms(context)
                            iqamaInexact = NativePrayerScheduler.inexactIqamaAlarms(context)
                        }
                        var rescheduled = false
                        fun hasProblem() =
                            missing.isNotEmpty() || inexact.isNotEmpty() ||
                                iqamaMissing.isNotEmpty() || iqamaInexact.isNotEmpty()
                        try {
                            refresh()
                            if (hasProblem()) {
                                // Missing OR inexact (adhan or iqama)
                                // re-drives a FORCED rebuild before
                                // answering. Inexact alone previously
                                // never rescheduled, so granting exact
                                // access left the degraded arms in
                                // place while the banner cleared on
                                // permission alone.
                                NativeLogger.logEvent(
                                    context, "check_adhan_alarms_reschedule",
                                    mapOf(
                                        "missing" to missing.joinToString(","),
                                        "inexact" to inexact.joinToString(","),
                                        "iqamaMissing" to iqamaMissing.joinToString(","),
                                        "iqamaInexact" to iqamaInexact.joinToString(","),
                                        "exactAccess" to ExactAlarmScheduler.exactAccessAvailable(context),
                                        "reason" to "missing_or_inexact_force_reschedule",
                                    ),
                                )
                                try {
                                    NativePrayerScheduler.scheduleToday(
                                        context, force = true,
                                        reason = "check_adhan_alarms_missing_or_inexact",
                                        waitForCompletion = true,
                                    )
                                    rescheduled = true
                                } catch (e: Exception) {
                                    NativeLogger.log(context, "checkAdhanAlarms reschedule failed: ${e.javaClass.simpleName}: ${e.message}")
                                }
                                refresh()
                                // Wait only while a rebuild could
                                // still settle it: without exact
                                // access inexact cannot clear, so
                                // answer truthfully at once instead
                                // of stalling the banner for 3s.
                                val deadlineMs = System.currentTimeMillis() + 3000L
                                while (hasProblem() &&
                                    System.currentTimeMillis() < deadlineMs &&
                                    (missing.isNotEmpty() || iqamaMissing.isNotEmpty() ||
                                        ExactAlarmScheduler.exactAccessAvailable(context))
                                ) {
                                    try {
                                        Thread.sleep(250L)
                                    } catch (_: InterruptedException) {
                                        break
                                    }
                                    refresh()
                                }
                            }
                        } catch (e: Exception) {
                            NativeLogger.log(context, "checkAdhanAlarms failed: ${e.javaClass.simpleName}: ${e.message}")
                        }
                        NativeLogger.logEvent(
                            context, "check_adhan_alarms_result",
                            mapOf(
                                "missing" to missing.joinToString(","),
                                "inexact" to inexact.joinToString(","),
                                "iqamaMissing" to iqamaMissing.joinToString(","),
                                "iqamaInexact" to iqamaInexact.joinToString(","),
                                "exactAccess" to ExactAlarmScheduler.exactAccessAvailable(context),
                                "outcome" to if (hasProblem()) "degraded" else "healthy",
                            ),
                        )
                        val answer = mapOf(
                            "missing" to missing,
                            "inexact" to inexact,
                            "iqamaMissing" to iqamaMissing,
                            "iqamaInexact" to iqamaInexact,
                            "exactAccess" to ExactAlarmScheduler.exactAccessAvailable(context),
                            "rescheduled" to rescheduled,
                        )
                        android.os.Handler(android.os.Looper.getMainLooper()).post {
                            result.success(answer)
                        }
                    }.start()
                }
                "forceReschedulePrayerAlarms" -> {
                    // Exact-alarm grant (home / permissions / banner):
                    // rebuild NOW, bypassing the 12s debounce, then
                    // answer with the verified armed state so the
                    // Dart toast/banner tell the truth.
                    Thread {
                        var failure: String? = null
                        try {
                            NativePrayerScheduler.scheduleToday(
                                context, force = true,
                                reason = "dart_exact_alarm_grant_force_reschedule",
                                waitForCompletion = true,
                            )
                        } catch (e: Exception) {
                            failure = "${e.javaClass.simpleName}: ${e.message}"
                            NativeLogger.logFailure(context, "force_reschedule_prayer_alarms_failed", e)
                        }
                        val answer = mapOf(
                            "missing" to NativePrayerScheduler.verifyAdhanAlarms(context),
                            "inexact" to NativePrayerScheduler.inexactAdhanAlarms(context),
                            "iqamaMissing" to NativePrayerScheduler.verifyIqamaAlarms(context),
                            "iqamaInexact" to NativePrayerScheduler.inexactIqamaAlarms(context),
                            "exactAccess" to ExactAlarmScheduler.exactAccessAvailable(context),
                            "rescheduled" to (failure == null),
                        )
                        NativeLogger.logEvent(
                            context, "force_reschedule_prayer_alarms_result",
                            mapOf(
                                "missing" to (answer["missing"] as List<*>).joinToString(","),
                                "inexact" to (answer["inexact"] as List<*>).joinToString(","),
                                "iqamaMissing" to (answer["iqamaMissing"] as List<*>).joinToString(","),
                                "iqamaInexact" to (answer["iqamaInexact"] as List<*>).joinToString(","),
                                "exactAccess" to answer["exactAccess"].toString(),
                                "outcome" to if (failure == null) "rescheduled" else "failed:$failure",
                            ),
                        )
                        android.os.Handler(android.os.Looper.getMainLooper()).post {
                            result.success(answer)
                        }
                    }.start()
                }
                "rescheduleToday" -> {
                    // Dart rescheduleWird() calls this after queueing wird
                    // alarms; it was never implemented, so it threw
                    // MissingPluginException even in the foreground.
                    Thread {
                        try {
                            NativeAzkarScheduler.scheduleAzkar(context)
                            PendingNativeWorkFlusher.flush(context, "reschedule_today")
                        } catch (e: Exception) {
                            NativeLogger.logFailure(context, "reschedule_today_failed", e)
                        }
                    }.start()
                    result.success("Rescheduled")
                }
                "rescheduleNativeAlarms" -> {
                    // Off the platform/main thread; Dart awaits a
                    // truthful completion, so answer after it lands.
                    Thread {
                        var failure: Exception? = null
                        try {
                            NativeAzkarScheduler.scheduleAzkar(context)
                        } catch (e: Exception) {
                            failure = e
                            NativeLogger.logFailure(
                                context, "reschedule_native_alarms_failed", e,
                            )
                        }
                        android.os.Handler(android.os.Looper.getMainLooper()).post {
                            if (failure == null) {
                                result.success("Rescheduled")
                            } else {
                                result.error(
                                    "reschedule_native_alarms_failed",
                                    failure.message, null,
                                )
                            }
                        }
                    }.start()
                }
                "updatePrayerNotification" -> {
                    try {
                        val fajr = call.argument<String>("fajr")
                        
                        val intent = Intent(context, PrayerNotificationService::class.java)
                        
                        if (fajr == null) {
                            // Simple sync call
                            intent.action = "SYNC"
                        } else {
                            // Full update call
                            val dhuhr = call.argument<String>("dhuhr")
                            val asr = call.argument<String>("asr")
                            val maghrib = call.argument<String>("maghrib")
                            val isha = call.argument<String>("isha")
                            val nextName = call.argument<String>("nextName")
                            val countdown = call.argument<String>("countdown")
                            val hijri = call.argument<String>("hijri")
                            val prayerIndex = call.argument<Int>("prayerIndex") ?: -1
                            val nextPrayerEpoch = when (val epochArg = call.argument<Any>("nextPrayerEpoch")) {
                                is Long -> epochArg
                                is Int -> epochArg.toLong()
                                is String -> epochArg.toLongOrNull() ?: 0L
                                else -> 0L
                            }
                            val isCountUp = call.argument<Boolean>("isCountUp") ?: false

                            // Persist to SharedPreferences
                            val prefs = context.getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)
                            prefs.edit().apply {
                                putString("fajr", fajr)
                                putString("dhuhr", dhuhr)
                                putString("asr", asr)
                                putString("maghrib", maghrib)
                                putString("isha", isha)
                                putString("nextName", nextName)
                                putString("countdown", countdown)
                                putString("hijri", hijri)
                                putInt("prayerIndex", prayerIndex)
                                putLong("next_prayer_time_epoch", nextPrayerEpoch)
                                putBoolean("is_count_up", isCountUp)
                                apply()
                            }

                            intent.action = "UPDATE_PRAYER_NOTIFICATION"
                            intent.putExtra("fajr", fajr)
                            intent.putExtra("dhuhr", dhuhr)
                            intent.putExtra("asr", asr)
                            intent.putExtra("maghrib", maghrib)
                            intent.putExtra("isha", isha)
                            intent.putExtra("nextName", nextName)
                            intent.putExtra("countdown", countdown)
                            intent.putExtra("hijri", hijri)
                            intent.putExtra("prayerIndex", prayerIndex)
                            intent.putExtra("next_prayer_time_epoch", nextPrayerEpoch)
                            intent.putExtra("isCountUp", isCountUp)
                        }

                        var started = false
                        try {
                            androidx.core.content.ContextCompat.startForegroundService(context, intent)
                            started = true
                        } catch (e: Exception) {
                            NativeLogger.logFailure(context, "persistent_service_start_failed", e)
                            try {
                                context.startService(intent)
                                started = true
                                NativeLogger.logEvent(context, "persistent_bar_start_fallback_succeeded", mapOf("action" to (intent.action ?: "unknown")))
                            } catch (e2: Exception) {
                                NativeLogger.logFailure(context, "persistent_service_fallback_failed", e2)
                            }
                        }
                        if (started) {
                            NativeLogger.logEvent(context, "persistent_bar_update_requested", mapOf("action" to (intent.action ?: "unknown")))
                            result.success(null)
                        } else {
                            result.error("NOTIFICATION_ERROR", "Persistent bar service could not start", null)
                        }
                    } catch (e: Exception) {
                        NativeLogger.logFailure(context, "persistent_bar_update_failed", e)
                        result.error("NOTIFICATION_ERROR", e.message, null)
                    }
                }
                "stopPrayerNotification" -> {
                    // Case 35/36 stop gate: only a RUNNING bar
                    // instance gets the STOP (promote-then-stop in
                    // onStartCommand). Never create the bar service
                    // just to stop it, and never touch the separate
                    // AdhanSoundService — bar off cannot kill adhan.
                    if (!PrayerNotificationService.barInstanceRunning) {
                        NativeLogger.logEvent(context, "persistent_bar_stop_skipped", mapOf("reason" to "bar_not_running"))
                        result.success(null)
                    } else try {
                        val intent = Intent(context, PrayerNotificationService::class.java).apply {
                            action = "STOP_PRAYER_NOTIFICATION"
                        }
                        context.startService(intent)
                        NativeLogger.logEvent(context, "persistent_bar_stop_requested", mapOf("reason" to "dart_channel"))
                        result.success(null)
                    } catch (e: Exception) {
                        NativeLogger.logFailure(context, "notification_service_start_failed", e)
                        result.error("NOTIFICATION_ERROR", e.message, null)
                    }
                }
                "getLaunchPayload" -> {
                    result.success(MainActivity.getAndClearLaunchPayload())
                }
                "isBatteryOptimizationIgnored" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        val powerManager = context.getSystemService(Context.POWER_SERVICE) as android.os.PowerManager
                        result.success(powerManager.isIgnoringBatteryOptimizations(context.packageName))
                    } else {
                        result.success(true)
                    }
                }
                "checkBatteryOptimization" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        val powerManager = context.getSystemService(Context.POWER_SERVICE) as android.os.PowerManager
                        if (!powerManager.isIgnoringBatteryOptimizations(context.packageName)) {
                            val intent = Intent().apply {
                                action = android.provider.Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS
                                data = android.net.Uri.parse("package:${context.packageName}")
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            context.startActivity(intent)
                        }
                    }
                    result.success(null)
                }
                "vibrate" -> {
                    val duration = call.argument<Int>("duration")?.toLong() ?: 100L
                    val vibrator = context.getSystemService(Context.VIBRATOR_SERVICE) as android.os.Vibrator
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        vibrator.vibrate(android.os.VibrationEffect.createOneShot(duration, AudioVibrationManager.GENTLE_VIBRATION_AMPLITUDE))
                    } else {
                        @Suppress("DEPRECATION")
                        vibrator.vibrate(duration)
                    }
                    result.success(null)
                }
                "simulateTestAdhan" -> {
                    val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
                    val triggerTime = System.currentTimeMillis() + 60000L // 60 seconds
                    val testIntent = Intent(context, AlarmReceiver::class.java).apply {
                        action = "SIMULATE_ADHAN"
                        putExtra("alarm_id", 99999)
                        putExtra("scheduled_epoch", triggerTime)
                        putExtra("sound_name", "nafis")
                        putExtra("title", "أذان تجريبي")
                        putExtra("body", "هذا أذان تجريبي لاختبار النظام")
                        putExtra("payload", "home")
                    }
                    val pi = PendingIntent.getBroadcast(context, 99999, testIntent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
                    
                    try {
                        val outcome = ExactAlarmScheduler.schedule(context, triggerTime, pi)
                        NativeLogger.logEvent(context, "test_adhan_scheduled", mapOf("alarmId" to 99999, "type" to "test_adhan", "exact" to outcome.exact, "method" to outcome.method, "nextEpoch" to triggerTime))
                        result.success("تمت جدولة أذان تجريبي بعد 60 ثانية")
                    } catch (e: Exception) {
                        NativeLogger.logFailure(context, "test_adhan_schedule_failed", e, mapOf("alarmId" to 99999, "type" to "test_adhan"))
                        result.error("test_adhan_schedule_failed", e.message, null)
                    }
                }
                "generateThirtyDayCache" -> {
                    // Run in background to not block UI
                    Thread {
                        NativePrayerManager.generateThirtyDayCache(context)
                    }.start()
                    result.success("Cache generation started")
                }
                "startNativePrayerEngine" -> {
                    // Delegate prayer alarm scheduling entirely to native; safe to call on every app open
                    Thread {
                        try {
                            // Prayer alarms first; cache generation
                            // must not delay re-arming the next adhan.
                            NativePrayerScheduler.scheduleToday(
                                context, reason = "start_native_prayer_engine",
                            )
                            NativePrayerManager.generateThirtyDayCache(context)
                        } catch (e: Exception) { NativeLogger.logFailure(context, "native_prayer_engine_start_failed", e) }
                    }.start()
                    result.success("Native prayer engine started")
                }
                "prayerSilenceStatus" -> {
                    val state = context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
                    result.success(
                        mapOf(
                            "policyGranted" to PrayerSilenceScheduler.hasNotificationPolicyAccess(context),
                            "needsPermission" to state.getBoolean(
                                PrayerSilenceScheduler.NEEDS_PERMISSION_KEY, false,
                            ),
                            "managedActive" to
                                PrayerSilenceScheduler.isManagedActive(context),
                            "managedUntilMs" to
                                PrayerSilenceScheduler.managedUntilMs(context),
                        ),
                    )
                }
                "openNotificationPolicySettings" -> {
                    // Deep-link to the system page where the user grants
                    // notification policy access. Granting it does NOT
                    // enable Do Not Disturb; it only lets the app set
                    // the silent ringer mode (Yousef: صامت بس).
                    try {
                        // Permanent rule (Yousef 2026-12-19): every
                        // permission button deep-links directly to this
                        // app's entry, never the general list. The
                        // policy screen honours the app-package extra /
                        // package data on Samsung/AOSP builds that
                        // support it; unsupported builds open the list
                        // with this app present (no official per-app
                        // action exists for this screen).
                        val intent = Intent(
                            android.provider.Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS,
                        ).apply {
                            flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            data = android.net.Uri.parse("package:${context.packageName}")
                            putExtra(
                                android.provider.Settings.EXTRA_APP_PACKAGE,
                                context.packageName,
                            )
                            putExtra("app_package", context.packageName)
                        }
                        context.startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        NativeLogger.log(context, "openNotificationPolicySettings failed: ${e.message}")
                        result.success(false)
                    }
                }
                "endSilenceNow" -> {
                    // Case 1: end the current managed silence now and
                    // persist the cancelled-window marker so this
                    // window is not re-applied. Runs off the platform
                    // thread (window recomputation).
                    Thread {
                        val ended = try {
                            PrayerSilenceScheduler.endSilenceNow(context)
                        } catch (e: Exception) {
                            NativeLogger.log(context, "endSilenceNow failed: ${e.message}")
                            false
                        }
                        android.os.Handler(android.os.Looper.getMainLooper()).post {
                            result.success(ended)
                        }
                    }.start()
                }
                "schedulePrayerSilence" -> {
                    Thread {
                        var failure: Exception? = null
                        try {
                            PrayerSilenceScheduler.schedule(context, "settings")
                        } catch (e: Exception) {
                            failure = e
                            NativeLogger.log(context, "PrayerSilence scheduling failed: ${e.message}")
                        }
                        android.os.Handler(android.os.Looper.getMainLooper()).post {
                            if (failure == null) {
                                result.success(null)
                            } else {
                                result.error(
                                    "schedule_prayer_silence_failed",
                                    failure.message, null,
                                )
                            }
                        }
                    }.start()
                }
                "checkOverlayPermission" -> {
                    val hasPermission = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        android.provider.Settings.canDrawOverlays(context)
                    } else { true }
                    result.success(hasPermission)
                }
                "requestOverlayPermission" -> {
                    val intent = Intent(
                        android.provider.Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                        android.net.Uri.parse("package:${context.packageName}")
                    ).apply { flags = Intent.FLAG_ACTIVITY_NEW_TASK }
                    context.startActivity(intent)
                    result.success(null)
                }
                "checkFullScreenIntentPermission" -> {
                    val granted = if (Build.VERSION.SDK_INT >= 34) {
                        (context.getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager).canUseFullScreenIntent()
                    } else true
                    result.success(granted)
                }
                "requestFullScreenIntentPermission" -> {
                    try {
                        val intent = if (Build.VERSION.SDK_INT >= 34) {
                            Intent(android.provider.Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT,
                                android.net.Uri.parse("package:${context.packageName}"))
                        } else {
                            Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                android.net.Uri.parse("package:${context.packageName}"))
                        }.apply { flags = Intent.FLAG_ACTIVITY_NEW_TASK }
                        context.startActivity(intent)
                    } catch (e: Exception) { NativeLogger.logFailure(context, "full_screen_intent_settings_failed", e) }
                    result.success(null)
                }
                "setPrayerFocusEnabled" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                        .edit().putBoolean("flutter.prayer_focus_enabled", enabled).apply()
                    result.success(null)
                }
                "setPreAdhanReminderMinutes" -> {
                    // صلاتي calls this when the user changes "تذكير قبل الأذان".
                    // It was never implemented, so Dart got MissingPluginException
                    // (swallowed by catch) and the UI showed the new value while
                    // the alarms kept the old one. Persist here under the same
                    // key the scheduler reads, then rebuild today's prayer
                    // engine so the 6000+i pre-adhan alarms use the new value
                    // (or are cancelled when minutes == 0). scheduleToday is
                    // safe to call repeatedly: FLAG_UPDATE_CURRENT replaces
                    // existing alarms instead of duplicating them.
                    val minutes = (call.argument<Any>("minutes") as? Number)?.toInt() ?: 0
                    context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                        .edit().putInt("flutter.pre_adhan_reminder_minutes", minutes).apply()
                    NativeLogger.log(context, "setPreAdhanReminderMinutes: $minutes — rescheduling prayer engine")
                    // Discrete timing edit: forced background rebuild
                    // now (no 12s debounce), old 6000+i replaced from
                    // the next prayer. Dart confirms via the native
                    // completion timestamp.
                    NativePrayerScheduler.scheduleToday(
                        context, force = true,
                        reason = "pre_adhan_reminder_minutes_edit",
                    )
                    result.success(null)
                }
                "showFocusOverlayPreview" -> {
                    val prayerName = call.argument<String>("prayerName") ?: "العصر"
                    val alarmId = call.argument<Int>("alarmId") ?: 102
                    PrayerFocusOverlay.show(context, prayerName, alarmId, isPreview = true)
                    result.success(true)
                }
                "startScreenUnlockService" -> {
                    val mode   = call.argument<String>("mode")   ?: "saly_3ala_mo7amad"
                    val volume = call.argument<Double>("volume") ?: 1.0
                    val prefs  = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                    prefs.edit()
                        .putString("flutter.salah_unlock_mode",   mode)
                        .putString("salah_unlock_mode",   mode)
                        .putFloat("flutter.salah_unlock_volume",  volume.toFloat())
                        .putFloat("salah_unlock_volume",  volume.toFloat())
                        .apply()

                    NativeLogger.log(context, "startScreenUnlockService called: mode=$mode, volume=$volume")
                    ScreenUnlockService.ensureRunning(context, "salawat_enabled")
                    result.success(null)
                }
                "stopScreenUnlockService" -> {
                    val prefs  = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                    prefs.edit()
                        .putString("flutter.salah_unlock_mode", "none")
                        .putString("salah_unlock_mode", "none")
                        .apply()
                    NativeLogger.log(context, "stopScreenUnlockService called")
                    // Ayah-on-unlock may still need the host.
                    ScreenUnlockService.ensureRunning(context, "salawat_disabled")
                    result.success(null)
                }
                "diagnosticSnapshotLog" -> {
                    DiagnosticSnapshot.log(
                        context,
                        call.argument<String>("reason") ?: "dart_request",
                    )
                    result.success(null)
                }
                "unlockDiagnostics" -> {
                    result.success(
                        mapOf<String, Any?>(
                            "receiverRegistered" to ScreenUnlockReceiver.receiverRegistered,
                            "receiverRegisteredAtMs" to ScreenUnlockReceiver.receiverRegisteredAtMs,
                            "lastReceivedAtMs" to ScreenUnlockReceiver.lastReceivedAtMs,
                            "lastReceivedAction" to ScreenUnlockReceiver.lastReceivedAction,
                            "barServiceRunning" to PrayerNotificationService.barInstanceRunning,
                            "unlockServiceRunning" to ScreenUnlockService.isRunning,
                            "ayahEnabled" to ScreenUnlockService.ayahEnabled(context),
                            "salawatEnabled" to ScreenUnlockService.salawatEnabled(context),
                            "barEnabled" to ScreenUnlockService.persistentBarEnabled(context),
                        ) + NativeLogger.diagnostics(context) + DiagnosticSnapshot.capture(context),
                    )
                }
                "ensureUnlockHost" -> {
                    ScreenUnlockService.ensureRunning(
                        context,
                        call.argument<String>("reason") ?: "dart_request",
                    )
                    result.success(null)
                }
                // Case 50: video export FGS (start/update/stop).
                "videoExportStart" -> {
                    try {
                        VideoExportService.start(
                            context,
                            call.argument<String>("message") ?: "جارٍ إنشاء فيديو القرآن",
                            (call.argument<Any>("percent") as? Number)?.toInt() ?: 0,
                        )
                        result.success(true)
                    } catch (e: Exception) {
                        NativeLogger.logFailure(context, "video_export_start_failed", e)
                        result.success(false)
                    }
                }
                "videoExportUpdate" -> {
                    try {
                        VideoExportService.update(
                            context,
                            call.argument<String>("message") ?: "جارٍ إنشاء فيديو القرآن",
                            (call.argument<Any>("percent") as? Number)?.toInt() ?: 0,
                        )
                        result.success(true)
                    } catch (e: Exception) {
                        NativeLogger.logFailure(context, "video_export_update_failed", e)
                        result.success(false)
                    }
                }
                "videoExportStop" -> {
                    try {
                        VideoExportService.stop(context)
                        result.success(true)
                    } catch (e: Exception) {
                        NativeLogger.logFailure(context, "video_export_stop_failed", e)
                        result.success(false)
                    }
                }
                // Case 38: single native apply for a Dart rebuild —
                // Dart persists cancels+batch, native applies both
                // atomically (cancels first, batch second, then the
                // prayer/azkar engines) instead of Dart racing direct
                // cancelAlarms/scheduleAlarms calls against the
                // prefs-watcher flush.
                "applyPendingNativeWork" -> {
                    Thread {
                        val applied = try {
                            PendingNativeWorkFlusher.flushBlocking(
                                context, "dart_rebuild_apply",
                            )
                        } catch (e: Exception) {
                            NativeLogger.logFailure(
                                context, "apply_pending_native_work_failed", e,
                            )
                            false
                        }
                        android.os.Handler(android.os.Looper.getMainLooper()).post {
                            result.success(applied)
                        }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }
    }
}
