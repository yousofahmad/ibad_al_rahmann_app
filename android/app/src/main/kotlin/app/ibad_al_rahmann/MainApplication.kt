package app.ibad_al_rahmann

import android.app.Application
import android.content.Context
import android.content.Intent
import android.os.Build
import android.content.IntentFilter
import androidx.core.content.ContextCompat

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
    // PendingNativeWorkFlusher applies both natively (process start,
    // persistent-bar tick, boot, midnight) instead of waiting for the
    // next foreground rebuild.
    private var screenUnlockReceiver: ScreenUnlockReceiver? = null

    override fun onCreate() {
        super.onCreate()

        // Diagnostics (Dec 9 2026, Yousef): rotate the native log when the
        // app was updated — BEFORE any other NativeLogger call in this
        // process, so the fresh log holds only the current build's lines —
        // and record the battery level at startup, so a later report can
        // tell a dead phone apart from an app bug.
        NativeLogger.rotateOnUpdateIfNeeded(this)
        NativeLogger.log(this, "MainApplication: app started — ${BatteryInfo.summary(this)}")
        NativeLogger.logEvent(
            this, "app_process_started",
            mapOf("battery" to BatteryInfo.summary(this).removePrefix("Battery: ")),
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

        // Ensure prayer epoch data is always available for widgets & notification
        Thread {
            try {
                PrayerDataPatcher.patchTodayEpochsFrom30d(this)
                PendingNativeWorkFlusher.flush(this, "app_process_start")
            } catch (e: Exception) { NativeLogger.logFailure(this@MainApplication, "epoch_patch_failed", e) }
        }.start()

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
                registerReceiver(receiver, filter, Context.RECEIVER_EXPORTED)
            } else {
                registerReceiver(receiver, filter)
            }
            android.util.Log.d("MainApplication", "ScreenUnlockReceiver registered dynamically successfully")
        } catch (e: Exception) {
            NativeLogger.logFailure(this, "screen_unlock_receiver_register_failed", e)
        }
    }
}
