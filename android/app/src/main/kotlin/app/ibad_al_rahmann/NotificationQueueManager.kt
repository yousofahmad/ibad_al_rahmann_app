package app.ibad_al_rahmann

import android.content.Context
import android.content.Intent
import android.os.Build
import java.util.PriorityQueue

/**
 * مدير الطابور: يمنع تداخل الأصوات ويحترم الأولويات (case 16).
 * Tiers: adhan > pre-adhan/iqama > everything else. A higher tier
 * preempts a playing lower tier; the interrupted sound is
 * re-queued behind it with a REFRESHED timestamp so the stale-drop
 * window and ordering restart from the requeue, not the original
 * fire time. Silent sounds (none/silent/ruqyah) show immediately
 * and never occupy the audio slot.
 *
 * Case 24: a queued sound shows its visual notification at fire
 * time (visual_only, no vibration yet) and PrayerNotificationService
 * re-posts the same notification ID when the sound actually starts
 * (queued_repost extra), so the shade entry is fresh at sound time.
 */
object NotificationQueueManager {

    enum class Priority(val value: Int) {
        ADHAN(0),
        PRE_IQAMA(1),
        OTHER(2),
        SILENT(3),
    }

    data class NotificationRequest(
        val intent: Intent,
        val priority: Priority,
        val timestamp: Long = System.currentTimeMillis(),
        var visualShown: Boolean = false,
    )

    // الطابور مرتب حسب الأولوية ثم الوقت
    private val queue = PriorityQueue<NotificationRequest> { a, b ->
        if (a.priority != b.priority) a.priority.value - b.priority.value
        else a.timestamp.compareTo(b.timestamp)
    }

    var isAudioPlaying = false
    private var currentRequest: NotificationRequest? = null

    /** Tier for an alarm ID (case 16), pure for tests. */
    fun priorityFor(alarmId: Int, soundName: String?): Priority = when {
        isSilent(soundName) -> Priority.SILENT
        isAdhan(alarmId) -> Priority.ADHAN
        alarmId in 3000..3014 || alarmId in 5000..5014 -> Priority.PRE_IQAMA
        else -> Priority.OTHER
    }

    /**
     * معالجة الإشعار القادم
     */
    fun processNotification(context: Context, intent: Intent) {
        val alarmId = intent.getIntExtra("notification_id", -1)
        val soundName = intent.getStringExtra("sound_name") ?: ""
        val priority = priorityFor(alarmId, soundName)
        val request = NotificationRequest(Intent(intent), priority)

        if (priority == Priority.SILENT) {
            // الإشعارات الصامتة تظهر فوراً دون انتظار — routed
            // through the service so case-14 vibration (vibrate
            // mode, incl. ruqyah) and the silent gate still run.
            showVisualNotification(context, request, visualOnly = false)
            return
        }

        synchronized(this) {
            val current = currentRequest
            if (isAudioPlaying && current != null) {
                if (priority.value < current.priority.value) {
                    // Higher tier preempts; the interrupted sound is
                    // re-queued with a refreshed timestamp (case 16).
                    // No STOP intent: PLAY_SOUND replaces the current
                    // player in-service (notifyQueue=false there).
                    enqueueLocked(context, current.copy(timestamp = System.currentTimeMillis()))
                    NativeLogger.log(
                        context,
                        "NotificationQueue: preempt alarmId=$alarmId priority=$priority " +
                            "interrupted=${current.intent.getIntExtra("notification_id", -1)} " +
                            "interruptedPriority=${current.priority} requeuedWithFreshTimestamp=true",
                    )
                    startAudioService(context, request)
                } else {
                    // No two sounds at once and none lost — show the
                    // visual now, queue the sound (case 24 re-posts
                    // the notification when it starts).
                    showVisualNotification(context, request, visualOnly = true)
                    enqueueLocked(context, request)
                }
            } else {
                startAudioService(context, request)
            }
        }
    }

    /** Bounded, de-duplicated (same alarm id), expiring queue. */
    private fun enqueueLocked(context: Context, request: NotificationRequest) {
        val id = request.intent.getIntExtra("notification_id", -1)
        queue.removeAll { it.intent.getIntExtra("notification_id", -2) == id }
        if (queue.size >= 6) queue.poll()
        queue.add(request)
        NativeLogger.log(context, "NotificationQueue: queued alarmId=$id priority=${request.priority} queueSize=${queue.size}")
    }

    /**
     * يُستدعى عند انتهاء الصوت أو إغلاقه
     */
    fun onAudioFinished(
        context: Context,
        continueQueue: Boolean = true,
        syncPersistentNotification: Boolean = true,
    ) {
        synchronized(this) {
            isAudioPlaying = false
            currentRequest = null

            // Force update persistent notification and widgets after Adhan finishes
            if (syncPersistentNotification) {
                val syncIntent = Intent(context, PrayerNotificationService::class.java).apply { action = "SYNC" }
                try { androidx.core.content.ContextCompat.startForegroundService(context, syncIntent) } catch (e: Exception) { e.printStackTrace() }
            }

            if (continueQueue) {
                // Skip stale entries (>10 min from queue/requeue
                // time): a late sound for an old reminder is worse
                // than none.
                var nextRequest = queue.poll()
                while (nextRequest != null &&
                    System.currentTimeMillis() - nextRequest.timestamp > 10 * 60 * 1000L) {
                    NativeLogger.log(context, "NotificationQueue: dropped stale queued alarmId=${nextRequest.intent.getIntExtra("notification_id", -1)}")
                    nextRequest = queue.poll()
                }
                if (nextRequest != null) {
                    startAudioService(context, nextRequest)
                }
            } else {
                queue.clear()
            }
        }
    }

    private fun startAudioService(context: Context, request: NotificationRequest) {
        isAudioPlaying = true
        currentRequest = request

        val serviceIntent = Intent(context, AdhanSoundService::class.java).apply {
            action = "PLAY_SOUND"
            putExtras(request.intent)
            putExtra("is_queued", true)
            // Case 24: visual already shown at fire time; the
            // service re-posts the notification at sound start.
            putExtra("queued_repost", request.visualShown)
            removeExtra("visual_only")
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try { androidx.core.content.ContextCompat.startForegroundService(context, serviceIntent) } catch (e: Exception) { e.printStackTrace() }
        } else {
            context.startService(serviceIntent)
        }
    }

    private fun showVisualNotification(
        context: Context,
        request: NotificationRequest,
        visualOnly: Boolean,
    ) {
        request.visualShown = true
        val serviceIntent = Intent(context, AdhanSoundService::class.java).apply {
            action = "PLAY_SOUND"
            putExtras(request.intent)
            putExtra("visual_only", visualOnly)
            removeExtra("is_queued")
            removeExtra("queued_repost")
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try { androidx.core.content.ContextCompat.startForegroundService(context, serviceIntent) } catch (e: Exception) { e.printStackTrace() }
        } else {
            context.startService(serviceIntent)
        }
    }

    // Adhan priority is adhan IDs only (100-114): suhoor/iftar,
    // takbeerat and salawat must not preempt a playing adhan.
    private fun isAdhan(id: Int): Boolean = AlarmIdPolicy.isAdhanId(id) || id == 99999

    private fun isSilent(soundName: String?): Boolean {
        if (soundName == null) return false
        val clean = soundName.replace(".mp3", "").lowercase().trim()
        return clean == "silent" || clean == "silent_notif" || clean == "none" || clean == "null" || clean == "ruqyah"
    }
}
