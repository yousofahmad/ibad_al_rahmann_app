package app.ibad_al_rahmann

import android.content.Context
import android.content.Intent
import android.os.Build
import java.util.LinkedList
import java.util.PriorityQueue

/**
 * مدير الطابور المتقدم: يمنع تداخل الأصوات ويحترم الأولويات.
 * الأذان (Priority 0) له الأولوية القصوى.
 */
object NotificationQueueManager {
    
    // تعريف الأولويات
    enum class Priority(val value: Int) {
        ADHAN(0),
        NOTIFICATION_WITH_SOUND(1),
        SILENT(2)
    }

    data class NotificationRequest(
        val intent: Intent,
        val priority: Priority,
        val timestamp: Long = System.currentTimeMillis()
    )

    // الطابور مرتب حسب الأولوية ثم الوقت
    private val queue = PriorityQueue<NotificationRequest> { a, b ->
        if (a.priority != b.priority) a.priority.value - b.priority.value
        else (a.timestamp - b.timestamp).toInt()
    }

    var isAudioPlaying = false
    private var currentActivePriority: Priority? = null

    /**
     * معالجة الإشعار القادم
     */
    fun processNotification(context: Context, intent: Intent) {
        val alarmId = intent.getIntExtra("notification_id", -1)
        val soundName = intent.getStringExtra("sound_name") ?: ""
        
        // تحديد الأولوية
        val priority = when {
            isAdhan(alarmId) -> Priority.ADHAN
            isSilent(soundName) -> Priority.SILENT
            else -> Priority.NOTIFICATION_WITH_SOUND
        }

        val request = NotificationRequest(intent, priority)

        if (priority == Priority.SILENT) {
            // الإشعارات الصامتة تظهر فوراً دون انتظار
            showVisualNotification(context, intent)
            return
        }

        synchronized(this) {
            if (isAudioPlaying) {
                if (priority == Priority.ADHAN) {
                    // Adhan preempts; the interrupted non-adhan sound is
                    // re-queued behind it instead of being lost.
                    currentRequest?.let { enqueueLocked(context, it) }
                    // No STOP intent: PLAY_SOUND replaces the current
                    // player in-service (notifyQueue=false). A separate
                    // STOP raced it and could kill the adhan / clear
                    // the queue.
                    startAudioService(context, request)
                } else {
                    // Yousef 2026-12-20: no two sounds at once and none
                    // lost — show the visual now, queue the sound to
                    // play right after the current one finishes.
                    showVisualNotification(context, intent)
                    enqueueLocked(context, request)
                }
            } else {
                startAudioService(context, request)
            }
        }
    }

    private var currentRequest: NotificationRequest? = null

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
            currentActivePriority = null
            
            // Force update persistent notification and widgets after Adhan finishes
            if (syncPersistentNotification) {
                val syncIntent = Intent(context, PrayerNotificationService::class.java).apply { action = "SYNC" }
                try { androidx.core.content.ContextCompat.startForegroundService(context, syncIntent) } catch (e: Exception) { e.printStackTrace() }
            }

            currentRequest = null
            if (continueQueue) {
                // Skip stale entries (>10 min): a late sound for an old
                // reminder is worse than none.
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
        currentActivePriority = request.priority
        
        val serviceIntent = Intent(context, PrayerNotificationService::class.java).apply {
            action = "PLAY_SOUND"
            putExtras(request.intent)
            putExtra("is_queued", true)
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try { androidx.core.content.ContextCompat.startForegroundService(context, serviceIntent) } catch (e: Exception) { e.printStackTrace() }
        } else {
            context.startService(serviceIntent)
        }
    }

    private fun showVisualNotification(context: Context, intent: Intent) {
        // تنفيذ مباشر لعرض الإشعار بدون صوت طويل
        val id = intent.getIntExtra("notification_id", (Math.random() * 1000).toInt())
        val title = intent.getStringExtra("title") ?: ""
        val body = intent.getStringExtra("body") ?: ""
        val payload = intent.getStringExtra("target_page") ?: "home"
        // Force silent sound!
        val soundName = "silent" 
        
        AlarmReceiver.buildAndShowNotification(context, id, title, body, soundName, payload, null, null)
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
