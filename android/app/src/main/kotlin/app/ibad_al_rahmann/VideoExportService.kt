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
 * Case 50: native foreground service for Quran video export.
 *
 * The Dart export singleton (QuranVideoExportService.instance) runs
 * FFmpeg in-process; without an FGS, Android/Samsung can kill the
 * process mid-export when the user leaves the app, and the old
 * flutter_local_notifications progress notification did not keep
 * the process alive. This service is the FGS host + progress
 * notification: Dart drives it over the native_notifications
 * method channel (videoExportStart / videoExportUpdate /
 * videoExportStop), it promotes immediately on start, updates the
 * progress bar in place, and promote-then-stops on stop (case 35
 * gate). It does no encoding itself.
 */
class VideoExportService : Service() {

    override fun onCreate() {
        super.onCreate()
        isRunning = true
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val percent = intent?.getIntExtra(EXTRA_PERCENT, -1) ?: -1
        val message = intent?.getStringExtra(EXTRA_MESSAGE) ?: "جارٍ إنشاء فيديو القرآن"
        // FGS contract: promote immediately, before any return —
        // including the STOP path (promote-then-stop, case 35).
        try {
            val notification = buildNotification(message, percent)
            if (Build.VERSION.SDK_INT >= 34) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (e: Exception) {
            NativeLogger.logFailure(this, "video_export_foreground_failed", e)
            stopSelf(startId)
            return START_NOT_STICKY
        }
        if (intent?.action == ACTION_STOP) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    stopForeground(STOP_FOREGROUND_REMOVE)
                } else {
                    @Suppress("DEPRECATION") stopForeground(true)
                }
            } catch (_: Exception) {}
            NativeLogger.log(this, "VideoExportService: stopped")
            stopSelf(startId)
            return START_NOT_STICKY
        }
        NativeLogger.log(
            this,
            "VideoExportService: progress percent=$percent action=${intent?.action}",
        )
        return START_STICKY
    }

    override fun onDestroy() {
        isRunning = false
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun buildNotification(message: String, percent: Int): Notification {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            getSystemService(NotificationManager::class.java)
                ?.createNotificationChannel(
                    NotificationChannel(
                        CHANNEL_ID,
                        "إنشاء فيديو القرآن",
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
                putExtra("payload", "quran_video")
                putExtra("from_notification", true)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TASK
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_general)
            .setColor(PrayerNotificationService.NOTIFICATION_GOLD)
            .setContentTitle("جارٍ إنشاء فيديو القرآن")
            .setContentText(
                if (percent in 0..100) "$message ($percent٪)" else message,
            )
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setOngoing(true)
            .setSilent(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openIntent)
        if (percent in 0..100) {
            builder.setProgress(100, percent, false)
        } else {
            builder.setProgress(0, 0, true)
        }
        return builder.build()
    }

    companion object {
        const val NOTIFICATION_ID = 888002
        const val CHANNEL_ID = "quran_video_export_fgs_v1"
        const val ACTION_START = "app.ibad_al_rahmann.VIDEO_EXPORT_START"
        const val ACTION_UPDATE = "app.ibad_al_rahmann.VIDEO_EXPORT_UPDATE"
        const val ACTION_STOP = "app.ibad_al_rahmann.VIDEO_EXPORT_STOP"
        private const val EXTRA_PERCENT = "percent"
        private const val EXTRA_MESSAGE = "message"

        @Volatile var isRunning: Boolean = false

        fun start(context: Context, message: String, percent: Int) {
            val intent = Intent(context, VideoExportService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_MESSAGE, message)
                putExtra(EXTRA_PERCENT, percent)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun update(context: Context, message: String, percent: Int) {
            // Update only a running instance; a stray update must
            // not resurrect the FGS after stop.
            if (!isRunning) {
                start(context, message, percent)
                return
            }
            val intent = Intent(context, VideoExportService::class.java).apply {
                action = ACTION_UPDATE
                putExtra(EXTRA_MESSAGE, message)
                putExtra(EXTRA_PERCENT, percent)
            }
            context.startService(intent)
        }

        fun stop(context: Context) {
            // Case 35 gate: only a running instance gets STOP.
            if (!isRunning) return
            val intent = Intent(context, VideoExportService::class.java).apply {
                action = ACTION_STOP
            }
            context.startService(intent)
        }
    }
}
