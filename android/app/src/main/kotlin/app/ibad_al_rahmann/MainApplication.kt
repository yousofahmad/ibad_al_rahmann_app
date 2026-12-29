package app.ibad_al_rahmann

import android.app.Application
import android.content.Context
import android.content.Intent
import android.os.Build
import android.content.IntentFilter
import android.content.SharedPreferences
import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.os.Handler
import android.os.Looper

class MainApplication : Application() {
    // NOTE — background isolates and the native_notifications channel:
    // android_alarm_manager_plus runs Dart callbacks in its own FlutterEngine,
    // created internally by FlutterBackgroundExecutor with no registration
    // hook, and this app-local plugin is not part of GeneratedPluginRegistrant,
    // so it cannot be registered for background isolates from here (or from
    // MainActivity, which only covers the main isolate). Pub plugins are
    // registered by DartPluginRegistrant.ensureInitialized() inside each Dart
    // callback instead. Dart-owned scheduling from background isolates must
    // therefore treat the channel as unavailable: NotificationService logs
    // the failure, persists the batch + a rebuild flag, and
    // PendingNativeWorkFlusher applies both natively instead of waiting
    // for the next foreground rebuild. The prefs listener below is the
    // immediate trigger: the background isolate runs in this process,
    // so when Dart persists the batch/rebuild flag the listener flushes
    // it within moments (2026-12-20 19:22 report: the batch sat
    // unflushed because process-start ran before Dart wrote it and the
    // persistent-bar tick never came). Process start / tick / boot /
    // midnight remain as backstops for a killed process.
    private var screenUnlockReceiver: ScreenUnlockReceiver? = null
    private var pendingWorkListener: SharedPreferences.OnSharedPreferenceChangeListener? = null

    override fun onCreate() {
        super.onCreate()

        // Diagnostics (Dec 9 2026, Yousef): rotate the native log when the
        // app was updated — BEFORE any other NativeLogger call in this
        // process, so the fresh log holds only the current build's lines —
        // and record the battery level at startup, so a later report can
        // tell a dead phone apart from an app bug.
        NativeLogger.rotateOnUpdateIfNeeded(this)
        DirectBootFajr.flushPendingLog(this, "app_process_start")
        NativeLogger.log(
            this,
            "MainApplication: app started version=${NativeLogger.installedVersionLabel(this)} " +
                "— ${BatteryInfo.summary(this)}",
        )
        NativeLogger.logEvent(
            this, "app_process_started",
            mapOf(
                "version" to NativeLogger.installedVersionLabel(this),
                "battery" to BatteryInfo.summary(this).removePrefix("Battery: "),
            ),
        )
        // Uncaught native crashes: record time + reason, then let the
        // previous handler do its normal job (crash dialog / process end).
        val previousHandler = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            try {
                NativeLogger.logFailure(
                    this, "uncaught_native_exception", error,
                    mapOf("thread" to thread.name),
                )
            } catch (_: Exception) {}
            previousHandler?.uncaughtException(thread, error)
        }

        logPreviousExitReason()
        // Any manual ringer change during app silence cancels that
        // window immediately (and stops sound in manual quiet).
        PrayerSilenceScheduler.registerRingerModeListener(this)
        watchPendingNativeWork()

        // Ensure prayer epoch data is always available for widgets & notification
        Thread {
            try {
                PrayerDataPatcher.patchTodayEpochsFrom30d(this)
                PendingNativeWorkFlusher.flush(this, "app_process_start")
            } catch (e: Exception) { NativeLogger.logFailure(this@MainApplication, "epoch_patch_failed", e) }
        }.start()

        // Case 35: SINGLE OWNER of the unlock receiver — registered
        // here, once per process. PrayerNotificationService (bar on)
        // and ScreenUnlockService (bar off) are only foreground
        // hosts keeping this process alive; neither registers its
        // own copy any more.
        // Register ScreenUnlockReceiver dynamically so it receives USER_PRESENT reliably
        try {
            ScreenUnlockReceiver.initSoundPool(this)
            val receiver = ScreenUnlockReceiver()
            screenUnlockReceiver = receiver
            val filter = IntentFilter().apply {
                addAction(Intent.ACTION_USER_PRESENT)
                addAction(Intent.ACTION_SCREEN_ON)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                registerReceiver(receiver, filter)
            }
            ScreenUnlockReceiver.receiverRegistered = true
            ScreenUnlockReceiver.receiverRegisteredAtMs = System.currentTimeMillis()
            NativeLogger.log(this, "UnlockAyah event=receiver_registered source=main_application")
        } catch (e: Exception) {
            ScreenUnlockReceiver.receiverRegistered = false
            NativeLogger.logFailure(this, "screen_unlock_receiver_register_failed", e)
        }
        // This registration dies with the cached process; make sure a
        // foreground host (bar service or unlock service) owns it.
        ScreenUnlockService.ensureRunning(this, "app_process_start")
    }

    /**
     * Immediate native flush when a background Dart isolate persists
     * pending scheduling work. SharedPreferences instances are cached
     * per file by ContextImpl, so this listener receives the plugin's
     * writes in this process.
     */
    private fun watchPendingNativeWork() {
        try {
            val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val listener = SharedPreferences.OnSharedPreferenceChangeListener { _, key ->
                if (key == PendingNativeWorkFlusher.REBUILD_REQUESTED_KEY ||
                    key == PendingNativeWorkFlusher.PENDING_BATCH_KEY ||
                    key == PendingNativeWorkFlusher.PENDING_CANCEL_IDS_KEY ||
                    key == PendingNativeWorkFlusher.NATIVE_WORK_NONCE_KEY ||
                    key == PendingNativeWorkFlusher.PERSISTENT_BAR_SYNC_KEY ||
                    key == NativePrayerScheduler.FORCE_REBUILD_GENERATION_KEY
                ) {
                    Thread {
                        // Brief settle so the batch write that follows
                        // the flag write is included in the same flush.
                        Thread.sleep(300)
                        PendingNativeWorkFlusher.flush(this, "prefs_flag_changed")
                    }.start()
                }
            }
            pendingWorkListener = listener
            prefs.registerOnSharedPreferenceChangeListener(listener)
            // Backstop poll while the process lives: the listener only
            // fires on value change (flag already true + identical batch
            // JSON = silence, 2026-12-23), and a background isolate in a
            // killed/recreated process may write before this watcher is
            // registered. Two preference reads a minute is cheap and
            // bounds the flush delay to ~60s even if every listener
            // signal is missed.
            val handler = Handler(Looper.getMainLooper())
            val poll = object : Runnable {
                override fun run() {
                    Thread {
                        PendingNativeWorkFlusher.flush(
                            this@MainApplication, "pending_work_poll",
                        )
                    }.start()
                    handler.postDelayed(this, 60_000L)
                }
            }
            handler.postDelayed(poll, 60_000L)
        } catch (e: Exception) {
            NativeLogger.logFailure(this, "pending_work_watch_failed", e)
        }
    }

    /**
     * Why did the previous process end? Android 11+ records exit
     * reasons (crash / ANR / killed / user request...). Log the newest
     * one once, so a crash that never reached the uncaught handler
     * (native audio crash, 2026-12-20) still names its reason in the
     * unified log on the next start.
     */
    private fun logPreviousExitReason() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        try {
            val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
            val exits = am.getHistoricalProcessExitReasons(packageName, 0, 1)
            val latest = exits.firstOrNull() ?: return
            val prefs = getSharedPreferences("NativeLoggerPrefs", Context.MODE_PRIVATE)
            if (prefs.getLong("last_exit_timestamp", 0L) >= latest.timestamp) return
            prefs.edit().putLong("last_exit_timestamp", latest.timestamp).apply()
            val reasonName = when (latest.reason) {
                ApplicationExitInfo.REASON_CRASH -> "crash"
                ApplicationExitInfo.REASON_CRASH_NATIVE -> "crash_native"
                ApplicationExitInfo.REASON_ANR -> "anr"
                ApplicationExitInfo.REASON_LOW_MEMORY -> "low_memory"
                ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE -> "excessive_resource_usage"
                ApplicationExitInfo.REASON_USER_REQUESTED -> "user_requested"
                ApplicationExitInfo.REASON_USER_STOPPED -> "user_stopped"
                ApplicationExitInfo.REASON_SIGNALED -> "signaled"
                ApplicationExitInfo.REASON_EXIT_SELF -> "exit_self"
                ApplicationExitInfo.REASON_INITIALIZATION_FAILURE -> "initialization_failure"
                ApplicationExitInfo.REASON_PERMISSION_CHANGE -> "permission_change"
                ApplicationExitInfo.REASON_OTHER -> "other"
                else -> "unknown_${latest.reason}"
            }
            NativeLogger.logEvent(
                this, "previous_process_exit",
                mapOf(
                    "reason" to reasonName,
                    "status" to latest.status,
                    "importance" to latest.importance,
                    "description" to (latest.description ?: "none"),
                    "exit_time_ms" to latest.timestamp,
                ),
            )
        } catch (e: Exception) {
            NativeLogger.logFailure(this, "previous_exit_read_failed", e)
        }
    }
}
