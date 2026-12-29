package app.ibad_al_rahmann

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.MediaPlayer

import android.media.AudioManager

class NotificationDismissReceiver : BroadcastReceiver() {
    companion object {
        var activeMediaPlayer: MediaPlayer? = null
        private var flipToMuteManager: FlipToMuteManager? = null
        
        var originalVolume: Int = -1
        var originalStreamType: Int = AudioManager.STREAM_MUSIC

        fun stopSound(context: Context? = null, targetAlarmId: Int = -1) {
            try {
                flipToMuteManager?.stopListening()
                activeMediaPlayer?.let {
                    try {
                        if (it.isPlaying) it.stop()
                    } catch (_: Exception) {}
                    try {
                        it.release()
                    } catch (_: Exception) {}
                }
                
                // Restore volume if it was saved (either in static var or SharedPreferences backup)
                if (context != null) {
                    val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
                    val volPrefs = context.getSharedPreferences("VolumeBackup", Context.MODE_PRIVATE)
                    
                    val vol = if (originalVolume != -1) originalVolume else volPrefs.getInt("orig_vol", -1)
                    val stream = if (originalVolume != -1) originalStreamType else volPrefs.getInt("orig_stream", AudioManager.STREAM_MUSIC)
                    
                    if (vol != -1) {
                        try {
                            audioManager.setStreamVolume(stream, vol, 0)
                        } catch (_: Exception) {}
                        // Clear backups
                        originalVolume = -1
                        volPrefs.edit().clear().apply()
                    }
                }
            } catch (e: Exception) {
                context?.let { NativeLogger.logFailure(it, "notification_dismiss_cleanup_failed", e) }
            }
            activeMediaPlayer = null
            if (context != null) {
                val stopIntent = Intent(context, AdhanSoundService::class.java).apply {
                    action = "STOP_SOUND"
                    if (targetAlarmId != -1) putExtra("notification_id", targetAlarmId)
                }
                // STOP must never startForegroundService: promoting a
                // service just to stop it risks
                // ForegroundServiceDidNotStartInTime and revives a
                // service the user is trying to silence.
                try {
                    context.startService(stopIntent)
                    NativeLogger.log(context, "NotificationDismissReceiver: forwarded audio stop to PrayerNotificationService target=$targetAlarmId")
                } catch (e: Exception) {
                    NativeLogger.log(context, "NotificationDismissReceiver: stop request failed; errorType=${e.javaClass.simpleName}")
                }
            }
        }

        fun startFlipToMute(context: Context) {
            if (flipToMuteManager == null) {
                flipToMuteManager = FlipToMuteManager(context)
            }
            flipToMuteManager?.startListening()
        }

        /**
         * Cancels any group summary whose group has no active children.
         * [dismissedNotificationIds] are IDs the caller just cancelled: they
         * are excluded even if they still show up in a stale
         * active-notifications snapshot, so a cancel-then-read race cannot
         * keep a summary alive. Logs one outcome line on every invocation
         * (child counts + which summaries were cancelled) so the on-device
         * log shows why a summary was kept or cancelled.
         */
        fun cleanupEmptyGroupSummaries(context: Context, dismissedNotificationIds: Set<Int> = emptySet()) {
            if (android.os.Build.VERSION.SDK_INT < android.os.Build.VERSION_CODES.M) return

            try {
                val notificationManager = context.getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
                val activeEntries = notificationManager.activeNotifications
                    ?.map { sbn -> ActiveNotificationGroupEntry(sbn.id, sbn.notification.group) }
                    .orEmpty()
                val counts = NotificationGroupCleanupPolicy.countChildren(
                    activeEntries,
                    dismissedNotificationIds = dismissedNotificationIds,
                )
                val summariesToCancel = NotificationGroupCleanupPolicy.summariesToCancel(
                    activeEntries,
                    dismissedNotificationIds = dismissedNotificationIds,
                )

                NativeLogger.log(
                    context,
                    "NotificationDismissReceiver: group cleanup: prayerChildren=${counts.prayer} generalChildren=${counts.general} dismissed=${dismissedNotificationIds.size} cancellingSummaries=$summariesToCancel",
                )
                for (summaryId in summariesToCancel) {
                    val groupName = if (summaryId == NotificationGroupCleanupPolicy.PRAYER_SUMMARY_ID) {
                        NotificationGroupCleanupPolicy.PRAYER_GROUP
                    } else {
                        NotificationGroupCleanupPolicy.GENERAL_GROUP
                    }
                    notificationManager.cancel(summaryId)
                    NativeLogger.logEvent(
                        context,
                        "notification_cancelled",
                        mapOf(
                            "notificationId" to summaryId,
                            "type" to "notification_group_summary",
                            "group" to groupName,
                            "reason" to "group_empty",
                        ),
                    )
                }
            } catch (e: Exception) {
                NativeLogger.log(context, "NotificationDismissReceiver: group summary cleanup failed; errorType=${e.javaClass.simpleName}")
            }
        }
        
        

    }
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action
        val alarmId = intent.getIntExtra("alarm_id", -1)
        NativeLogger.log(context, "NotificationDismissReceiver: Action: $action. AlarmId: $alarmId")
        // Only stop sound when the dismissed alarm is the one playing.
        // alarm_id=-1 is ignored, except the explicit flip-to-mute
        // action, which stops whatever is playing (rule 43).
        val activeId = PrayerNotificationService.activeAlarmIdSnapshot
        when {
            action == "app.ibad_al_rahmann.ACTION_STOP_SOUND" -> stopSound(context)
            alarmId == -1 -> NativeLogger.log(
                context,
                "NotificationDismissReceiver: dismiss with alarm_id=-1 ignored for sound (active=$activeId)",
            )
            alarmId == activeId -> stopSound(context, targetAlarmId = alarmId)
            else -> NativeLogger.log(
                context,
                "NotificationDismissReceiver: dismiss alarmId=$alarmId does not match active player $activeId — sound kept",
            )
        }
        // The summary must only be cancelled when the group is truly empty.
        // An ID is passed as "dismissed" ONLY when its cancel actually
        // succeeded: a failed cancel leaves the notification active, and
        // passing it as dismissed would hide a live child from the count
        // and could cancel the summary while the group still has
        // notifications.
        var cancelSucceeded = false
        if (alarmId != -1) {
            try {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
                nm.cancel(alarmId)
                cancelSucceeded = true
                NativeLogger.logEvent(
                    context,
                    "notification_cancelled",
                    mapOf(
                        "notificationId" to alarmId,
                        "type" to NotificationLogPolicy.typeFor(alarmId, null, null),
                        "action" to (action ?: "unknown"),
                        "reason" to "dismiss_receiver",
                    ),
                )
            } catch (e: Exception) {
                NativeLogger.logFailure(context, "notification_cancel_failed", e)
            }
        }
        cleanupEmptyGroupSummaries(
            context,
            dismissedNotificationIds = if (cancelSucceeded) setOf(alarmId) else emptySet(),
        )
    }
}
