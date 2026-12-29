package app.ibad_al_rahmann

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat

/**
 * ScreenUnlockService — dedicated foreground host for the dynamic
 * USER_PRESENT / SCREEN_ON receiver («آية عند فتح القفل» + unlock
 * salawat).
 *
 * Root cause of the Dec 23/25 reports (feature dead, zero unlock
 * lines in the log): ACTION_USER_PRESENT / ACTION_SCREEN_ON cannot be
 * received from the manifest (implicit-broadcast limits since
 * Android 8), so the receiver only exists while a process lives.
 * MainApplication's registration dies with the cached process, and
 * PrayerNotificationService only runs while the persistent bar is on
 * — with the bar off (or after the OEM killed the service) nothing
 * was alive to receive the unlock at all.
 *
 * This service is that living host when the bar is off. When the bar
 * is on, PrayerNotificationService already hosts the receiver and
 * this service stays stopped, so the user never sees two persistent
 * notifications. [ensureRunning] is the single decision point, called
 * on process start, app open/resume, boot/package/time reschedules,
 * midnight refresh and the persistent-service tick, so a killed host
 * self-repairs at the next opportunity. Every decision is logged.
 */
class ScreenUnlockService : Service() {

    private var promoted: Boolean = false

    override fun onCreate() {
        super.onCreate()
        isRunning = true
        // Case 35: single owner — MainApplication registers the
        // unlock receiver once per process. This service only keeps
        // the process alive (foreground host) while the bar is off;
        // it does not register its own copy.
        try {
            ScreenUnlockReceiver.initSoundPool(this)
        } catch (e: Exception) {
            NativeLogger.logFailure(this, "unlock_service_soundpool_failed", e)
        }
        NativeLogger.log(this, "UnlockAyah event=host_service_created source=unlock_service")
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // FGS contract: promote immediately, before any early return.
        try {
            val notification = buildNotification()
            if (Build.VERSION.SDK_INT >= 34) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            NativeLogger.logEvent(
                this,
                if (promoted) {
                    "foreground_notification_replaced"
                } else {
                    "foreground_notification_posted"
                },
                mapOf(
                    "notificationId" to NOTIFICATION_ID,
                    "type" to "unlock_ayah_host",
                    "channel" to "unlock_ayah_service_v1",
                    "action" to (intent?.action ?: "start"),
                    "startId" to startId,
                ),
            )
            promoted = true
        } catch (e: Exception) {
            NativeLogger.logFailure(
                this,
                "unlock_service_foreground_failed",
                e,
                mapOf("notificationId" to NOTIFICATION_ID),
            )
            stopSelf(startId)
            return START_NOT_STICKY
        }
        // Case 35 stop gate: explicit STOP (sent only when running,
        // see ensureRunning) — promotion above already happened, so
        // this is promote-then-stop, never a bare stopSelf before
        // startForeground.
        if (intent?.action == ACTION_STOP ||
            !unlockFeatureEnabled(this) || persistentBarEnabled(this)) {
            val stopReason = when {
                intent?.action == ACTION_STOP -> "explicit_stop"
                persistentBarEnabled(this) -> "bar_is_host"
                else -> "feature_disabled"
            }
            NativeLogger.logEvent(
                this,
                "notification_cancelled",
                mapOf(
                    "notificationId" to NOTIFICATION_ID,
                    "type" to "unlock_ayah_host",
                    "reason" to stopReason,
                ),
            )
            try {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } catch (e: Exception) {
                NativeLogger.logFailure(this, "unlock_service_stop_foreground_failed", e, mapOf("reason" to stopReason))
            }
            promoted = false
            stopSelf(startId)
            return START_NOT_STICKY
        }
        return START_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        if (persistentBarEnabled(this) || !unlockFeatureEnabled(this)) {
            NativeLogger.logEvent(
                this,
                "unlock_service_restart_skipped",
                mapOf(
                    "reason" to if (persistentBarEnabled(this)) {
                        "bar_is_host"
                    } else {
                        "feature_disabled"
                    },
                ),
            )
            super.onTaskRemoved(rootIntent)
            return
        }
        // Recents swipe must not kill unlock detection.
        try {
            val restart = Intent(applicationContext, ScreenUnlockService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                startForegroundService(restart)
            } else {
                startService(restart)
            }
            NativeLogger.log(this, "UnlockAyah event=unlock_service_restart_requested reason=task_removed")
        } catch (e: Exception) {
            NativeLogger.logFailure(this, "unlock_service_restart_failed", e)
        }
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        promoted = false
        isRunning = false
        NativeLogger.log(this, "UnlockAyah event=host_service_destroyed source=unlock_service")
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun buildNotification(): Notification {
        val channelId = "unlock_ayah_service_v1"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            getSystemService(NotificationManager::class.java)
                ?.createNotificationChannel(
                    NotificationChannel(
                        channelId,
                        "آية عند فتح القفل",
                        NotificationManager.IMPORTANCE_LOW,
                    ).apply {
                        setSound(null, null)
                        enableVibration(false)
                        setShowBadge(false)
                    },
                )
        }
        val openIntent = PendingIntent.getActivity(
            this,
            NOTIFICATION_ID,
            Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return NotificationCompat.Builder(this, channelId)
            .setSmallIcon(R.drawable.ic_stat_wird)
            .setColor(PrayerNotificationService.NOTIFICATION_GOLD)
            .setContentTitle("عباد الرحمن")
            .setContentText("آية عند فتح القفل مفعّلة")
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setOngoing(true)
            .setSilent(true)
            .setShowWhen(false)
            .setSortKey("0001_unlock_service")
            .setContentIntent(openIntent)
            .build()
    }

    companion object {
        const val NOTIFICATION_ID = 778
        const val ACTION_STOP = "app.ibad_al_rahmann.STOP_UNLOCK_HOST"

        /** Case 35: stop is only sent to a running instance. */
        @Volatile var isRunning: Boolean = false

        fun persistentBarEnabled(context: Context): Boolean =
            context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                .getBoolean("flutter.persistent_notification_enabled", true)

        fun ayahEnabled(context: Context): Boolean =
            context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                .getBoolean("flutter.nekhtem_overlay_enabled", false)

        fun salawatEnabled(context: Context): Boolean {
            val mode = context
                .getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                .getString("flutter.salah_unlock_mode", "none") ?: "none"
            return mode != "none"
        }

        fun unlockFeatureEnabled(context: Context): Boolean =
            ayahEnabled(context) || salawatEnabled(context)

        /**
         * Single host decision: bar on -> PrayerNotificationService is
         * the host (this service stops); bar off + an unlock feature
         * on -> this service runs; both off -> stopped. A background
         * FGS-start denial is logged, never thrown; the next trigger
         * (exact alarm / boot / app open) retries.
         */
        fun ensureRunning(context: Context, reason: String) {
            val app = context.applicationContext
            val bar = persistentBarEnabled(app)
            val ayah = ayahEnabled(app)
            val salawat = salawatEnabled(app)
            try {
                if (!bar && (ayah || salawat)) {
                    val intent = Intent(app, ScreenUnlockService::class.java)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        app.startForegroundService(intent)
                    } else {
                        app.startService(intent)
                    }
                    NativeLogger.log(
                        app,
                        "UnlockAyah event=unlock_service_ensured reason=$reason " +
                            "host=unlock_service ayah=$ayah salawat=$salawat bar=$bar " +
                            "wasRunning=$isRunning replacedExisting=$isRunning",
                    )
                } else {
                    // Dec 28: bar enabled in prefs is NOT proof the bar
                    // service is alive. The old code only logged
                    // host=persistent_service and started nothing, so if
                    // Samsung/OEM had killed PrayerNotificationService
                    // (or it never started after reinstall) the dynamic
                    // USER_PRESENT receiver died with the cached process
                    // and unlock ayah silently never fired, with zero
                    // native lines surviving Dart log rotation. Start
                    // the bar host for real when an unlock feature is on.
                    if (bar && (ayah || salawat) &&
                        !PrayerNotificationService.barInstanceRunning) {
                        val host = Intent(app, PrayerNotificationService::class.java)
                            .setAction("SYNC")
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            app.startForegroundService(host)
                        } else {
                            app.startService(host)
                        }
                        NativeLogger.log(
                            app,
                            "UnlockAyah event=bar_host_start_requested reason=$reason",
                        )
                    }
                    // Case 35 FGS stop-crash gate: never stopService()
                    // a possibly-pending foreground start, and never
                    // create the service just to stop it. Only a
                    // running instance gets the STOP intent, which it
                    // handles promote-then-stop in onStartCommand.
                    if (isRunning) {
                        app.startService(
                            Intent(app, ScreenUnlockService::class.java)
                                .setAction(ACTION_STOP),
                        )
                    }
                    NativeLogger.log(
                        app,
                        "UnlockAyah event=unlock_service_ensured reason=$reason host=" +
                            (if (bar) "persistent_service" else "none") +
                            " ayah=$ayah salawat=$salawat bar=$bar " +
                            "barRunning=${PrayerNotificationService.barInstanceRunning}",
                    )
                }
            } catch (e: Exception) {
                NativeLogger.logFailure(
                    app, "unlock_service_ensure_failed", e,
                    mapOf(
                        "reason" to reason, "ayah" to ayah,
                        "salawat" to salawat, "bar" to bar,
                    ),
                )
            }
        }

        fun stop(context: Context) {
            if (!isRunning) {
                NativeLogger.logEvent(context, "unlock_service_stop_skipped", mapOf("reason" to "not_running"))
                return
            }
            try {
                context.startService(
                    Intent(context, ScreenUnlockService::class.java)
                        .setAction(ACTION_STOP),
                )
                NativeLogger.logEvent(context, "unlock_service_stop_requested", mapOf("reason" to "explicit_stop"))
            } catch (e: Exception) {
                NativeLogger.logFailure(context, "unlock_service_stop_failed", e)
            }
        }
    }
}
