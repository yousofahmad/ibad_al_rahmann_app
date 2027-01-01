package app.ibad_al_rahmann

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationChannelGroup
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.StatFs
import android.os.Build
import android.os.Bundle
import androidx.activity.enableEdgeToEdge
import androidx.annotation.NonNull
import androidx.core.app.NotificationCompat
import androidx.core.content.FileProvider
import com.ryanheise.audioservice.AudioServiceFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Calendar

class MainActivity: AudioServiceFragmentActivity() {
    private val CHANNEL = "app.ibad_al_rahmann/native_notifications"
    private var resetNavigationToHomeOnEngineAttach = false
    private var homeResetDeliveryAttempts = 0

    companion object {
        var methodChannel: MethodChannel? = null
        var launchPayload: String? = null

        // Queued payload when the Flutter channel isn't ready yet
        var pendingNavigationPayload: String? = null

        // Process-lifetime markers for the Recents-swipe case. The prayer
        // foreground service can keep this process and the Flutter engine
        // alive after Android destroys MainActivity, so the next launcher
        // tap creates a fresh Activity over the old Dart navigation stack.
        @Volatile private var activityCreatedBeforeInProcess = false
        @Volatile private var taskRemovedResetPending = false

        /**
         * Called by PrayerNotificationService.onTaskRemoved(). This only
         * records that the next fresh Activity should land on Home; it must
         * never stop the service, alarms, or any other background work.
         */
        fun markTaskRemovedForHomeReset(context: Context) {
            taskRemovedResetPending = true
            NativeLogger.log(
                context,
                "RecentsHomeReset: task removed; next fresh launch will reset navigation to Home",
            )
        }

        private fun consumeTaskRemovedResetPending(): Boolean {
            val pending = taskRemovedResetPending
            taskRemovedResetPending = false
            return pending
        }

        fun getAndClearLaunchPayload(): String? {
            val p = launchPayload
            launchPayload = null
            return p
        }

        /**
         * Delivers payload to Flutter immediately if the channel is ready,
         * otherwise stores it so it can be flushed when the channel attaches.
         * Logs every attempt to NativeLogger.
         */
        fun deliverPayloadToFlutter(context: android.content.Context, payload: String) {
            val channel = BackgroundMethodChannelPlugin.currentChannel
            if (channel != null) {
                channel.invokeMethod("onPayloadReceived", payload)
                NativeLogger.log(context, "Navigation: payload delivered to Flutter channel (length=${payload.length})")
                pendingNavigationPayload = null
            } else {
                NativeLogger.log(context, "Navigation: Flutter channel null — queuing payload (length=${payload.length}) for retry")
                pendingNavigationPayload = payload
            }
        }

        fun scheduleAlarm(context: Context, id: Int, year: Int, month: Int, day: Int, hour: Int, minute: Int, soundName: String, title: String?, body: String?, payload: String?, isRepeating: Boolean, audioPath: String?, intervalMinutes: Int = 0, customSoundName: String? = null, allowedDays: String? = null, seasonEndEpoch: Long? = null): String {
            val prefs = context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
            val editor = prefs.edit()
            val outcome = scheduleAlarmInternal(context, editor, id, year, month, day, hour, minute, soundName, title, body, payload, isRepeating, audioPath, intervalMinutes, customSoundName, allowedDays, seasonEndEpoch)
            editor.apply()
            return outcome
        }

        fun scheduleAlarmInternal(context: Context, editor: android.content.SharedPreferences.Editor, id: Int, year: Int, month: Int, day: Int, hour: Int, minute: Int, soundName: String, title: String?, body: String?, payload: String?, isRepeating: Boolean, audioPath: String?, intervalMinutes: Int = 0, customSoundName: String? = null, allowedDays: String? = null, seasonEndEpoch: Long? = null): String {
            // No cancel-before-schedule: same requestCode + component
            // identity means AlarmManager replaces the old alarm
            // atomically. Cancelling first left a missing-alarm
            // window if the process died before the new arm landed.
            val replacedExisting = PendingIntent.getBroadcast(
                context, id, Intent(context, AlarmReceiver::class.java),
                PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
            ) != null
            val previousEpoch = context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
                .getLong("alarm_${id}_scheduled_epoch", -1L)

            editor.putInt("alarm_${id}_year", year)
            editor.putInt("alarm_${id}_month", month)
            editor.putInt("alarm_${id}_day", day)
            editor.putInt("alarm_${id}_hour", hour)
            editor.putInt("alarm_${id}_minute", minute)
            editor.putString("alarm_${id}_sound", soundName)
            editor.putString("alarm_${id}_audioPath", audioPath)
            if (title != null) editor.putString("alarm_${id}_title", title)
            if (body != null) editor.putString("alarm_${id}_body", body)
            if (payload != null) editor.putString("alarm_${id}_payload", payload)
            editor.putBoolean("alarm_${id}_active", true)
            editor.putInt("alarm_${id}_interval", intervalMinutes)
            if (allowedDays != null) editor.putString("alarm_${id}_allowed_days", allowedDays)
            if (seasonEndEpoch != null) editor.putLong("alarm_${id}_season_end", seasonEndEpoch) else editor.remove("alarm_${id}_season_end")
            
            // Persist custom sound so boot-reschedule can restore it
            if (customSoundName != null)
                editor.putString("alarm_${id}_custom_sound", customSoundName)
            else
                editor.remove("alarm_${id}_custom_sound")

            val intent = Intent(context, AlarmReceiver::class.java).apply {
                putExtra("alarm_id", id)
                putExtra("year", year)
                putExtra("month", month)
                putExtra("day", day)
                putExtra("hour", hour)
                putExtra("minute", minute)
                putExtra("sound_name", soundName)
                putExtra("audio_path", audioPath)
                putExtra("interval_minutes", intervalMinutes)
                if (allowedDays != null) putExtra("allowed_days", allowedDays)
                if (seasonEndEpoch != null) putExtra("season_end_epoch", seasonEndEpoch)
                if (title != null) putExtra("title", title)
                if (body != null) putExtra("body", body)
                if (payload != null) putExtra("payload", payload)
                if (customSoundName != null) putExtra("custom_sound_name", customSoundName)
            }
            
            val calendar = Calendar.getInstance().apply {
                if (year != -1 && month != -1 && day != -1) {
                    set(Calendar.YEAR, year)
                    set(Calendar.MONTH, month - 1)
                    set(Calendar.DAY_OF_MONTH, day)
                }
                set(Calendar.HOUR_OF_DAY, hour)
                set(Calendar.MINUTE, minute)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            
            if (year == -1 || intervalMinutes > 0) {
                 if (calendar.timeInMillis <= System.currentTimeMillis()) {
                      if (intervalMinutes > 0) {
                           // Catch up for interval-based alarms (e.g. Salawat)
                           while (calendar.timeInMillis <= System.currentTimeMillis()) {
                                calendar.add(Calendar.MINUTE, intervalMinutes)
                           }
                           NativeLogger.logEvent(context, "alarm_time_adjusted", mapOf("alarmId" to id, "type" to NotificationLogPolicy.typeFor(id, payload, title), "reason" to "interval_catch_up", "nextEpoch" to calendar.timeInMillis))
                      } else {
                           // Standard daily/repeating alarm
                           calendar.add(Calendar.DAY_OF_YEAR, 1)
                           NativeLogger.logEvent(context, "alarm_time_adjusted", mapOf("alarmId" to id, "type" to NotificationLogPolicy.typeFor(id, payload, title), "reason" to "daily_roll_to_tomorrow", "nextEpoch" to calendar.timeInMillis))
                      }
                 }
            } else {
                // For specific-date alarms, if it's already past (more than 1 min ago), don't schedule it.
                // This prevents "notification storms" on reboot.
                if (calendar.timeInMillis <= System.currentTimeMillis() - 60000) {
                    editor.putBoolean("alarm_${id}_active", false)
                    NativeLogger.logEvent(
                        context, "alarm_schedule_skipped",
                        mapOf(
                            "alarmId" to id,
                            "type" to NotificationLogPolicy.typeFor(id, payload, title),
                            "reason" to "past_specific_date",
                            "nextEpoch" to calendar.timeInMillis,
                            "previousEpoch" to previousEpoch,
                            "replacedExisting" to replacedExisting,
                            "staleAlarmRetained" to false,
                        ),
                    )
                    if (replacedExisting) {
                        try {
                            val stale = PendingIntent.getBroadcast(
                                context, id, Intent(context, AlarmReceiver::class.java),
                                PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
                            )
                            val am = context.getSystemService(Context.ALARM_SERVICE) as? android.app.AlarmManager
                            if (stale != null && am != null) {
                                am.cancel(stale)
                                stale.cancel()
                            }
                            ExactAlarmScheduler.cancelSameInstantBackup(context, id)
                            NativeLogger.logEvent(
                                context, "alarm_cancelled",
                                mapOf("alarmId" to id, "type" to NotificationLogPolicy.typeFor(id, payload, title), "reason" to "stale_alarm_removed_after_past_drop", "previousEpoch" to previousEpoch, "existed" to (stale != null)),
                            )
                        } catch (error: Exception) {
                            NativeLogger.logFailure(context, "stale_alarm_cancel_failed", error, mapOf("alarmId" to id, "type" to NotificationLogPolicy.typeFor(id, payload, title), "previousEpoch" to previousEpoch))
                        }
                    }
                    return "dropped_past"
                }
                
                // If it's in the past few seconds (due to truncation), push it slightly forward
                if (calendar.timeInMillis <= System.currentTimeMillis()) {
                    calendar.timeInMillis = System.currentTimeMillis() + 2000 // 2 seconds from now
                    NativeLogger.logEvent(context, "alarm_time_adjusted", mapOf("alarmId" to id, "type" to NotificationLogPolicy.typeFor(id, payload, title), "reason" to "recent_past_pushed_forward", "nextEpoch" to calendar.timeInMillis))
                }
            }

            // Epoch-drift guard (rule 43): the exact trigger epoch rides
            // in the intent and in prefs, so AlarmReceiver can tell a
            // real firing from a stale/chained one.
            intent.putExtra("scheduled_epoch", calendar.timeInMillis)
            intent.putExtra(
                ExactAlarmScheduler.EXTRA_DELIVERY_PATH,
                ExactAlarmScheduler.DELIVERY_PRIMARY,
            )
            editor.putLong("alarm_${id}_scheduled_epoch", calendar.timeInMillis)
            val pendingIntent = PendingIntent.getBroadcast(context, id, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)

            return try {
                val outcome = ExactAlarmScheduler.schedule(
                    context, calendar.timeInMillis, pendingIntent,
                )
                editor.putBoolean("alarm_${id}_exact", outcome.exact)
                // Same-instant backup for adhan/pre/iqama even when
                // this generic writer arms them: an alarm-clock
                // iqama was still delivered 118s late (2027-01-01).
                try {
                    val backupOutcome = ExactAlarmScheduler
                        .scheduleSameInstantBackup(
                            context, id, calendar.timeInMillis, intent,
                        )
                    if (backupOutcome != null) {
                        NativeLogger.logEvent(
                            context,
                            when (id) {
                                in 5000..5004 -> "iqama_backup_alarm_armed"
                                in 3000..3004 -> "pre_adhan_backup_alarm_armed"
                                else -> "adhan_backup_alarm_armed"
                            },
                            mapOf(
                                "alarmId" to id,
                                "type" to NotificationLogPolicy.typeFor(id, payload, title),
                                "nextEpoch" to calendar.timeInMillis,
                                "exact" to backupOutcome.exact,
                                "method" to backupOutcome.method,
                                "reason" to "oem_deferred_alarm_clock",
                                "writer" to "main_activity_generic",
                            ),
                        )
                    }
                } catch (error: Exception) {
                    NativeLogger.logFailure(
                        context, "same_instant_backup_alarm_failed", error,
                        mapOf("alarmId" to id, "nextEpoch" to calendar.timeInMillis),
                    )
                }
                NativeLogger.logEvent(
                    context, "alarm_scheduled",
                    mapOf(
                        "alarmId" to id,
                        "type" to NotificationLogPolicy.typeFor(id, payload, title),
                        "nextEpoch" to calendar.timeInMillis,
                        "sound" to soundName,
                        "exact" to outcome.exact,
                        "method" to outcome.method,
                        "reason" to (outcome.reason ?: "exact_access_granted"),
                        "previousEpoch" to previousEpoch,
                        "replacedExisting" to replacedExisting,
                    ),
                )
                if (replacedExisting) {
                    NativeLogger.logEvent(
                        context, "alarm_replaced",
                        mapOf("alarmId" to id, "type" to NotificationLogPolicy.typeFor(id, payload, title), "reason" to "reschedule_same_id", "previousEpoch" to previousEpoch, "nextEpoch" to calendar.timeInMillis, "outcome" to if (outcome.exact) "scheduled_exact" else "scheduled_inexact"),
                    )
                }
                if (outcome.exact) "scheduled_exact" else "scheduled_inexact"
            } catch (error: Exception) {
                editor.putBoolean("alarm_${id}_active", false)
                NativeLogger.logFailure(
                    context, "alarm_schedule_failed", error,
                    mapOf("alarmId" to id, "type" to NotificationLogPolicy.typeFor(id, payload, title), "nextEpoch" to calendar.timeInMillis, "previousEpoch" to previousEpoch, "replacedExisting" to replacedExisting, "staleAlarmRetained" to replacedExisting, "reason" to "alarm_manager_exception"),
                )
                "failed"
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // The whole app must never draw over the keyguard: screen off
        // with the app open, then screen on, showed MainActivity
        // before unlock and exiting it revealed the lock screen
        // (2026-12-30). Manifest flags are false too; set them here
        // as well so no launch path can re-enable them.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(false)
            setTurnScreenOn(false)
        } else {
            @Suppress("DEPRECATION")
            window.clearFlags(
                android.view.WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    android.view.WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON,
            )
        }
        enableEdgeToEdge()
        val activityCreatedBefore = activityCreatedBeforeInProcess
        activityCreatedBeforeInProcess = true
        val taskRemovedResetPending = consumeTaskRemovedResetPending()
        val fromNotificationForReset =
            intent?.getBooleanExtra("from_notification", false) ?: false
        val explicitTargetForReset =
            intent?.getStringExtra("target_page") ?: intent?.getStringExtra("payload")
        resetNavigationToHomeOnEngineAttach =
            RecentsHomeResetPolicy.shouldResetToHome(
                activityCreatedBeforeInProcess = activityCreatedBefore,
                hasSavedInstanceState = savedInstanceState != null,
                taskRemovedResetPending = taskRemovedResetPending,
                fromNotification = fromNotificationForReset,
                hasExplicitTarget = explicitTargetForReset != null,
                freshLaunchHome = intent?.getBooleanExtra(
                    RecentsHomeResetPolicy.EXTRA_FRESH_LAUNCH_HOME,
                    false,
                ) ?: false,
            )
        if (resetNavigationToHomeOnEngineAttach) {
            NativeLogger.log(
                this,
                "RecentsHomeReset: fresh MainActivity in surviving process; " +
                    "resetting Flutter navigation to Home",
            )
        }
        // Resume the last screen after a system kill (modern Android
        // task restoration); only a Recents swipe resets to Home, via
        // RecentsHomeResetPolicy above. Passing null unconditionally
        // discarded the restored state on every recreation.
        if (resetNavigationToHomeOnEngineAttach) {
            intent?.removeExtra("androidx.lifecycle.InstanceStateSavedStateRegistry.Key")
            super.onCreate(null)
        } else {
            super.onCreate(savedInstanceState)
        }
        try {
            HijriSyncScheduler.onAppStarted(this)
        } catch (e: Exception) {
            NativeLogger.log(this, "Hijri sync scheduling failed: ${e.message}")
        }
        // Only accept payloads that come from a real notification tap.
        // Widget taps and PrayerFocusOverlay internal navigation do NOT set from_notification,
        // so they won't trigger spurious warm-restart deliveries on subsequent app opens.
        val fromNotification = intent?.getBooleanExtra("from_notification", false) ?: false
        launchPayload = if (fromNotification) {
            intent?.getStringExtra("target_page") ?: intent?.getStringExtra("payload")
        } else {
            null
        }
        NativeLogger.log(this, "MainActivity.onCreate payload detected (length=${launchPayload?.length ?: 0}, fromNotif=$fromNotification)")
        if (fromNotification) cleanupOpenedNotification(intent)


        val stopSound = intent?.getBooleanExtra("stop_sound_on_open", true) ?: true
        if (stopSound && (launchPayload == "prayer" || launchPayload == "jumuah")) {
            val stopIntent = Intent(this, AdhanSoundService::class.java).apply { action = "STOP_SOUND" }
            startService(stopIntent)
            NativeLogger.log(this, "MainActivity: Sent STOP_SOUND to AdhanSoundService")
        }

        handleMigrationCleanup()
        
        // Refresh prayer times cache and reschedule all alarms on every app open
        Thread {
            try {
                NativePrayerScheduler.scheduleToday(
                    this, reason = "app_open",
                )
                NativeAzkarScheduler.scheduleAzkar(this)
                NativePrayerManager.generateThirtyDayCache(this)
                
                // Reschedule any custom interval alarms via AlarmReceiver
                val intent = Intent(this, AlarmReceiver::class.java).apply {
                    action = "android.intent.action.BOOT_COMPLETED"
                    putExtra("app_reschedule_only", true)
                }
                sendBroadcast(intent)

                val fp = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)

                // Start PrayerNotificationService (صلاتي bar) if enabled
                val isPersistentEnabled = fp.getBoolean("flutter.persistent_notification_enabled", true)
                if (isPersistentEnabled) {
                    val svcIntent = Intent(this, PrayerNotificationService::class.java).apply { action = "SYNC" }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) try { startForegroundService(svcIntent) } catch (e: Exception) { NativeLogger.logFailure(this, "persistent_service_start_failed", e); try { startService(svcIntent) } catch (e2: Exception) { NativeLogger.logFailure(this, "persistent_service_fallback_failed", e2) } }
                    else startService(svcIntent)
                }

                // Unlock host follows the bar (PrayerNotificationService
                // when on, ScreenUnlockService when off).
                ScreenUnlockService.ensureRunning(this, "app_open")
                PrayerSilenceScheduler.reconcileIfNeeded(this, "app_open")
            } catch (e: Exception) {
                NativeLogger.logFailure(this, "app_open_background_repair_failed", e)
            }
        }.start()
    }

    private fun handleMigrationCleanup() {
        AppMigrationManager.checkAndPerformMigration(this)
        val prefs = getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
        // v12: fresh clean slate in v1.1.5 (huge wipe below).
        // v13 (rule 43): targeted stale-ID sweep only — legacy ranges
        // plus stale fasting/qiyam IDs, cancel + wipe prefs. It must
        // NOT re-run the v12 wipe, which would cancel live salawat/
        // seasonal chains that only Dart re-arms.
        val currentMigrationVersion = 13
        val lastMigrationVersion = prefs.getInt("migration_version", 0)

        if (lastMigrationVersion in 12 until currentMigrationVersion) {
            val staleIds = AlarmIdPolicy.legacySweepIds + AlarmIdPolicy.staleMigrationIds
            val wiped = AlarmIdPolicy.cancelAndWipe(this, staleIds)
            prefs.edit().putInt("migration_version", currentMigrationVersion).apply()
            NativeLogger.log(
                this,
                "Migration v13: stale-ID sweep cancelled+wiped $wiped alarm(s) " +
                    "(legacy 2000-2007/720-729/2350-2362, stale fasting/qiyam)",
            )
        }

        if (lastMigrationVersion < 12) {
            val alarmManager = getSystemService(Context.ALARM_SERVICE) as AlarmManager
            
            // Comprehensive list of IDs from old and current systems to wipe the slate clean
            val idsToCancel = mutableListOf<Int>()
            idsToCancel.addAll(1..20) // Basic Azkar
            idsToCancel.addAll(100..150) // Prayers
            idsToCancel.addAll(200..300) // Next Prayer
            idsToCancel.addAll(400..700) // Ramadan/Eid/Jumua
            idsToCancel.addAll(1000..1100) // Reminders
            idsToCancel.addAll(3000..6000) // Pre-prayer/Iqama
            idsToCancel.addAll(8000..9500) // Salawat/Takbeerat
            idsToCancel.add(2003) // Old native fasting alarm (now handled by Flutter only)
            
            // Wipe standard IDs
            var cancelledCount = 0
            for (id in idsToCancel) {
                val intent = Intent(this, AlarmReceiver::class.java)
                val pi = PendingIntent.getBroadcast(this, id, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE)
                if (pi != null) {
                    alarmManager.cancel(pi)
                    pi.cancel()
                    cancelledCount++
                }
            }

            // Mark all native alarms as inactive so they must be rescheduled by the new version
            val editor = prefs.edit()
            val allKeys = prefs.all.keys
            for (key in allKeys) {
                if (key.startsWith("alarm_") && key.endsWith("_active")) {
                    editor.putBoolean(key, false)
                }
            }
            editor.putInt("migration_version", currentMigrationVersion)
            editor.apply()
            NativeLogger.logEvent(
                this, "alarms_cancelled",
                mapOf("count" to cancelledCount, "requested" to idsToCancel.size, "reason" to "migration_v12_wipe"),
            )
            // A pre-v12 install also needs the v13 stale sweep: the
            // huge wipe above cancels alarms but only flips _active
            // flags, leaving stale prefs behind.
            val staleIds = AlarmIdPolicy.legacySweepIds + AlarmIdPolicy.staleMigrationIds
            AlarmIdPolicy.cancelAndWipe(this, staleIds)
        }
    }

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.plugins.add(BackgroundMethodChannelPlugin())
        // Resource-update gate: metered-network + free-space checks so
        // automatic resource downloads never spend mobile data
        // silently and know whether old+new fit side by side.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "app.ibad_al_rahmann/resource_update",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "networkState" -> {
                    val cm = getSystemService(Context.CONNECTIVITY_SERVICE)
                        as? ConnectivityManager
                    val caps = cm?.activeNetwork?.let { cm.getNetworkCapabilities(it) }
                    val metered = caps == null ||
                        !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
                    result.success(mapOf("metered" to metered))
                }
                "freeBytes" -> {
                    val stat = StatFs(filesDir.absolutePath)
                    result.success(stat.availableBytes)
                }
                else -> result.notImplemented()
            }
        }
        createNotificationChannels()
        deliverHomeResetIfPending("configureFlutterEngine")

        // ── Warm-restart payload delivery ──────────────────────────────────────
        // When the Android process is still alive (common on Samsung / MIUI),
        // swiping from Recent + tapping a notification triggers a NEW Activity
        // (onCreate fires) but reuses the existing Flutter engine. This means
        // SplashScreen._checkUser() never re-runs and launchPayload is never
        // consumed by Dart's getLaunchPayload().
        //
        // Strategy: read launchPayload AFTER a 1.5 s delay.
        //   • Cold start  → SplashScreen calls getLaunchPayload() at ~1 s,
        //     which calls getAndClearLaunchPayload() and sets launchPayload=null.
        //     At 1.5 s the callback finds null → no-op (navigation already handled).
        //   • Warm restart → getLaunchPayload() is never called, so launchPayload
        //     still holds the value at 1.5 s → we deliver it via onPayloadReceived,
        //     which the already-running Dart listener picks up immediately.
        android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
            val payload = launchPayload          // read AFTER delay, not before
            if (payload != null) {
                NativeLogger.log(this,
                    "configureFlutterEngine: warm-restart delivery of '$payload'")
                deliverPayloadToFlutter(this, payload)
                launchPayload = null             // prevent double delivery on next configure
            }
        }, 1500)
    }



    private fun deliverHomeResetIfPending(source: String) {
        if (!resetNavigationToHomeOnEngineAttach) return
        homeResetDeliveryAttempts++
        if (homeResetDeliveryAttempts >= 2) {
            resetNavigationToHomeOnEngineAttach = false
        }
        // In the Recents-swipe case Dart is already running and its
        // native_notifications handler is registered. Reset immediately,
        // before any delayed warm-restart notification payload is
        // delivered, so that payload opens above Home. onResume is a
        // bounded fallback if a cached-engine reattach does not call
        // configureFlutterEngine on a given Flutter/Android build.
        BackgroundMethodChannelPlugin.currentChannel?.invokeMethod(
            "resetNavigationToHome",
            null,
            object : MethodChannel.Result {
                override fun success(result: Any?) {
                    resetNavigationToHomeOnEngineAttach = false
                    NativeLogger.log(
                        this@MainActivity,
                        "RecentsHomeReset: Dart navigation reset delivered via $source",
                    )
                }

                override fun error(
                    errorCode: String,
                    errorMessage: String?,
                    errorDetails: Any?,
                ) {
                    NativeLogger.log(
                        this@MainActivity,
                        "RecentsHomeReset: Dart reset failed via $source ($errorCode)",
                    )
                }

                override fun notImplemented() {
                    NativeLogger.log(
                        this@MainActivity,
                        "RecentsHomeReset: Dart reset handler not implemented via $source",
                    )
                }
            },
        ) ?: NativeLogger.log(
            this,
            "RecentsHomeReset: Flutter channel unavailable via $source; fresh Dart start will land on Home",
        )
    }

    override fun onResume() {
        super.onResume()
        deliverHomeResetIfPending("onResume")
        NotificationDismissReceiver.cleanupEmptyGroupSummaries(this)
        // Self-repair on every foreground return (throttled inside):
        // a silence window whose end boundary was lost restores, and
        // a killed unlock host restarts while we may start FGS.
        Thread {
            try {
                PrayerSilenceScheduler.reconcileIfNeeded(this, "app_resume")
                ScreenUnlockService.ensureRunning(this, "app_resume")
            } catch (e: Exception) {
                NativeLogger.logFailure(this, "resume_self_repair_failed", e)
            }
        }.start()
    }

    private fun cleanupOpenedNotification(notificationIntent: Intent?) {
        val alarmId = notificationIntent?.getIntExtra("alarm_id", -1) ?: -1
        if (notificationIntent?.getBooleanExtra("from_notification", false) == true && alarmId != -1) {
            // Only treat the ID as dismissed when its cancel actually
            // succeeded (see NotificationDismissReceiver): a failed cancel
            // leaves the notification active, and passing it as dismissed
            // would hide a live child and could cancel the summary while
            // the group still has notifications.
            var cancelSucceeded = false
            try {
                (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(alarmId)
                cancelSucceeded = true
                NativeLogger.logEvent(
                    this,
                    "notification_cancelled",
                    mapOf(
                        "notificationId" to alarmId,
                        "type" to NotificationLogPolicy.typeFor(alarmId, null, null),
                        "reason" to "notification_tapped",
                    ),
                )
            } catch (e: Exception) {
                NativeLogger.logFailure(
                    this,
                    "notification_cancel_failed",
                    e,
                    mapOf(
                        "notificationId" to alarmId,
                        "type" to NotificationLogPolicy.typeFor(alarmId, null, null),
                        "reason" to "notification_tapped",
                    ),
                )
            }
            NotificationDismissReceiver.cleanupEmptyGroupSummaries(this, dismissedNotificationIds = if (cancelSucceeded) setOf(alarmId) else emptySet())
        } else {
            NotificationDismissReceiver.cleanupEmptyGroupSummaries(this)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        cleanupOpenedNotification(intent)
        val target = intent.getStringExtra("target_page") ?: intent.getStringExtra("payload")
        NativeLogger.log(this, "MainActivity.onNewIntent payload detected (length=${target?.length ?: 0}) | channel ready: ${BackgroundMethodChannelPlugin.currentChannel != null}")
        if (target != null) {
            val stopSound = intent.getBooleanExtra("stop_sound_on_open", true)
            if (stopSound && (target == "prayer" || target == "jumuah")) {
                val stopIntent = Intent(this, AdhanSoundService::class.java).apply { action = "STOP_SOUND" }
                startService(stopIntent)
            }
            // Deliver with retry — if channel is null now, queue it for when it becomes ready
            deliverPayloadToFlutter(this, target)
            if (pendingNavigationPayload != null) {
                // Schedule a retry after 500ms to cover Flutter engine startup delay
                android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
                    val queued = pendingNavigationPayload
                    if (queued != null) {
                        deliverPayloadToFlutter(this, queued)
                    }
                }, 500)
                // And one more retry after 1.5s in case of slow startup
                android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
                    val queued = pendingNavigationPayload
                    if (queued != null) {
                        NativeLogger.log(this, "Navigation: 1.5s retry for queued payload (length=${queued.length}) — channel: ${BackgroundMethodChannelPlugin.currentChannel != null}")
                        deliverPayloadToFlutter(this, queued)
                    }
                }, 1500)
            }
        }
    }

    private fun cancelAlarm(id: Int) {
        val alarmManager = getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val intent = Intent(this, AlarmReceiver::class.java)
        val existingPendingIntent = PendingIntent.getBroadcast(this, id, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE)
        val pendingIntent = existingPendingIntent ?: PendingIntent.getBroadcast(this, id, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        alarmManager.cancel(pendingIntent)
        ExactAlarmScheduler.cancelSameInstantBackup(this, id)
        // Mark as inactive so chaining logic won't restart it after it fires
        getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
            .edit().putBoolean("alarm_${id}_active", false).apply()
        NativeLogger.logEvent(this, "alarm_cancelled", mapOf("alarmId" to id, "type" to NotificationLogPolicy.typeFor(id, null, null), "existed" to (existingPendingIntent != null), "reason" to "main_activity"))
    }

    private fun createNotificationChannels() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

            val groups = listOf(
                NotificationChannelGroup("prayers_group", "مواقيت الصلاة"),
                NotificationChannelGroup("azkar_group", "الأذكار والرقية"),
                NotificationChannelGroup("ramadan_group", "رمضان والصيام"),
                NotificationChannelGroup("eid_group", "العيد"),
                NotificationChannelGroup("wird_group", "الورد اليومي"),
                NotificationChannelGroup("reminders_group", "تذكيرات عامة"),
            )
            notificationManager.createNotificationChannelGroups(groups)

            // The v8 channels (prayer_sound_channel_v8 /
            // strictly_silent_channel_v8) are dead: nothing posts to
            // them since prayer_sound_channel_v15 /
            // prayer_silent_channel_v2 took over. Delete leftovers so
            // users don't see phantom channels in system settings.
            try {
                notificationManager.deleteNotificationChannel("prayer_sound_channel_v8")
                notificationManager.deleteNotificationChannel("strictly_silent_channel_v8")
                notificationManager.deleteNotificationChannel("prayer_sound_channel_v14")
                notificationManager.deleteNotificationChannel("prayer_silent_channel_v1")
            } catch (_: Exception) {}
            // FCM announcements (topic all_users): background/killed messages
            // land here via the default_notification_channel_id meta-data in
            // AndroidManifest.xml. Default sound + vibration so an important
            // announcement is actually noticed.
            // v2: one gentle 220ms pulse (channel vibration settings
            // cannot be changed in place once created, hence the
            // new id; the old default-pattern channel is deleted).
            try {
                notificationManager.deleteNotificationChannel("announcements_channel_v1")
            } catch (_: Exception) {}
            val announcementsChannel = NotificationChannel("announcements_channel_v2", "إعلانات", NotificationManager.IMPORTANCE_HIGH).apply {
                group = "reminders_group"
                enableVibration(true)
                vibrationPattern = AudioVibrationManager.GENTLE_VIBRATION_PATTERN
            }
            notificationManager.createNotificationChannels(listOf(announcementsChannel))
        }
    }
}
