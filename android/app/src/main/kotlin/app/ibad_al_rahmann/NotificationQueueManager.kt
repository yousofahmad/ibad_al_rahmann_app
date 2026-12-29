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

    /**
     * Prayer index for adhan IDs: today 100-104 and tomorrow
     * 110-114 are the SAME prayer (100/110 both Fajr). Pure.
     */
    fun adhanPrayerIndex(alarmId: Int): Int = when (alarmId) {
        in 100..104 -> alarmId - 100
        in 110..114 -> alarmId - 110
        else -> -1
    }

    /** Same-prayer adhan duplicate (e.g. 100 vs 110), pure. */
    fun isSamePrayerAdhan(a: Int, b: Int): Boolean {
        val index = adhanPrayerIndex(a)
        return index >= 0 && index == adhanPrayerIndex(b)
    }

    /**
     * Stuck-slot escape age for iqama/pre-alert, pure: a slot held
     * this long with no finish callback is treated as wedged
     * (service killed / callback lost), not as a legitimately
     * playing sound, when an iqama/pre-alert arrives. Matches the
     * adhan stale-slot age; a normal adhan/iqama/pre sound is
     * shorter, and the interrupted request is dropped with a log
     * reason instead of re-queued to play stale minutes later.
     */
    const val STUCK_SLOT_ESCAPE_MS: Long = 150_000L

    fun isStuckSlot(currentAgeMs: Long): Boolean =
        currentAgeMs > STUCK_SLOT_ESCAPE_MS

    /**
     * Eviction choice, pure: index of the LOWEST-priority queued
     * request (largest tier value; oldest within that tier), or -1
     * when the incoming request itself is lower priority than
     * everything queued and must be dropped instead. The old
     * queue.poll() evicted the HIGHEST priority (adhan first).
     */
    fun evictionIndex(
        priorities: List<Priority>,
        timestamps: List<Long>,
        incoming: Priority,
    ): Int {
        if (priorities.isEmpty()) return -1
        var worst = 0
        for (i in priorities.indices) {
            val lowerPriority = priorities[i].value > priorities[worst].value
            val sameTierOlder = priorities[i].value == priorities[worst].value &&
                timestamps.getOrElse(i) { Long.MAX_VALUE } <
                timestamps.getOrElse(worst) { Long.MAX_VALUE }
            if (lowerPriority || sameTierOlder) worst = i
        }
        return if (incoming.value > priorities[worst].value) -1 else worst
    }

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
            // Duplicate adhan for the same PRAYER (100 today vs 110
            // tomorrow-Fajr are different IDs, same prayer): drop it
            // instead of queueing/preempting — a second adhan
            // minutes later is the reported defect. The old check
            // compared IDs only, so 100+110 both played. Queued
            // duplicates drop too, not only the playing one.
            if (priority == Priority.ADHAN) {
                val playingDuplicate = isAudioPlaying && current != null &&
                    current.priority == Priority.ADHAN &&
                    isSamePrayerAdhan(
                        alarmId,
                        current.intent.getIntExtra("notification_id", -2),
                    )
                val queuedDuplicate = queue.any {
                    it.priority == Priority.ADHAN && isSamePrayerAdhan(
                        alarmId,
                        it.intent.getIntExtra("notification_id", -2),
                    )
                }
                if (playingDuplicate || queuedDuplicate) {
                    NativeLogger.logEvent(
                        context, "notification_queue_duplicate_adhan_dropped",
                        mapOf(
                            "alarmId" to alarmId,
                            "prayerIndex" to adhanPrayerIndex(alarmId),
                            "reason" to if (playingDuplicate) {
                                "same_prayer_adhan_playing"
                            } else {
                                "same_prayer_adhan_queued"
                            },
                        ),
                    )
                    return
                }
            }
            if (isAudioPlaying && current != null) {
                // An adhan never waits: it preempts lower tiers,
                // an equal-tier (previous adhan/test) sound, and a
                // stale slot whose finish callback never arrived
                // (service killed) — each of those queued the adhan
                // behind a ~2-minute sound (2026-12-29 report).
                val currentAgeMs = System.currentTimeMillis() - current.timestamp
                val adhanPreempts = priority == Priority.ADHAN &&
                    (priority.value <= current.priority.value || isStuckSlot(currentAgeMs))
                // Iqama/pre-alert stuck-slot escape: previously only
                // an adhan could escape a wedged slot, so an iqama
                // queued behind a dead OTHER/adhan slot waited for
                // the 10-min stale drop (iqama in the silent gap).
                val preIqamaEscapesStuck = priority == Priority.PRE_IQAMA &&
                    isStuckSlot(currentAgeMs)
                if (preIqamaEscapesStuck && priority.value >= current.priority.value) {
                    NativeLogger.logEvent(
                        context, "notification_queue_stuck_slot_escape",
                        mapOf(
                            "alarmId" to alarmId,
                            "priority" to priority.name,
                            "stuckAlarmId" to current.intent.getIntExtra("notification_id", -1),
                            "stuckPriority" to current.priority.name,
                            "stuckAgeMs" to currentAgeMs,
                            "reason" to "stuck_slot_age_escape_iqama_prealert",
                        ),
                    )
                    // Dropped, not re-queued: it already held the
                    // slot past the escape age with no finish.
                    startAudioService(context, request)
                } else if (priority.value < current.priority.value || adhanPreempts) {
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
        val deduped = queue.count { it.intent.getIntExtra("notification_id", -2) == id }
        if (deduped > 0) {
            queue.removeAll { it.intent.getIntExtra("notification_id", -2) == id }
            NativeLogger.logEvent(context, "notification_queue_deduped", mapOf("alarmId" to id, "removed" to deduped, "reason" to "same_alarm_requeued"))
        }
        if (queue.size >= 6) {
            // Evict the LOWEST priority (oldest in that tier), never
            // queue.poll() — that removed the highest priority
            // (an adhan) to make room for a lesser sound. If the
            // incoming request is itself the lowest, drop it.
            val queued = queue.toList()
            val evictAt = evictionIndex(
                queued.map { it.priority },
                queued.map { it.timestamp },
                request.priority,
            )
            if (evictAt < 0) {
                NativeLogger.logEvent(
                    context, "notification_queue_evicted",
                    mapOf(
                        "alarmId" to id,
                        "priority" to request.priority.name,
                        "reason" to "queue_bound_incoming_lowest_priority_dropped",
                    ),
                )
                return
            }
            val evicted = queued[evictAt]
            queue.remove(evicted)
            NativeLogger.logEvent(
                context, "notification_queue_evicted",
                mapOf(
                    "alarmId" to evicted.intent.getIntExtra("notification_id", -1),
                    "priority" to evicted.priority.name,
                    "reason" to "queue_bound_lowest_priority_evicted",
                    "replacedBy" to id,
                ),
            )
        }
        queue.add(request)
        NativeLogger.log(context, "NotificationQueue: queued alarmId=$id priority=${request.priority} queueSize=${queue.size}")
    }

    /**
     * Notification stop button for a sound that is still queued:
     * cancel only that queued request. It must neither stop the
     * different sound currently playing nor play later after the
     * user explicitly pressed stop on its notification.
     */
    fun cancelQueuedAlarm(context: Context, alarmId: Int): Boolean {
        synchronized(this) {
            val before = queue.size
            queue.removeAll {
                it.intent.getIntExtra("notification_id", -2) == alarmId
            }
            val removed = before - queue.size
            NativeLogger.logEvent(
                context, "notification_queue_cancelled_by_stop",
                mapOf(
                    "alarmId" to alarmId,
                    "removed" to removed,
                    "queueSize" to queue.size,
                    "reason" to "notification_stop_button",
                ),
            )
            return removed > 0
        }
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
                try { androidx.core.content.ContextCompat.startForegroundService(context, syncIntent) } catch (e: Exception) { NativeLogger.logFailure(context, "notification_queue_sync_start_failed", e) }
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
                val cleared = queue.size
                queue.clear()
                NativeLogger.logEvent(context, "notification_queue_cleared", mapOf("count" to cleared, "reason" to "continue_queue_false"))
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

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                androidx.core.content.ContextCompat.startForegroundService(context, serviceIntent)
            } else {
                context.startService(serviceIntent)
            }
            val scheduledEpoch = request.intent.getLongExtra("scheduled_epoch", 0L)
            NativeLogger.logEvent(
                context, "notification_queue_audio_started",
                mapOf(
                    "alarmId" to request.intent.getIntExtra("notification_id", -1),
                    "priority" to request.priority.name,
                    "queueWaitMs" to (System.currentTimeMillis() - request.timestamp),
                    "scheduledEpoch" to scheduledEpoch,
                    "driftMs" to if (scheduledEpoch > 0L) {
                        System.currentTimeMillis() - scheduledEpoch
                    } else {
                        -1L
                    },
                ),
            )
        } catch (e: Exception) {
            NativeLogger.logFailure(
                context, "notification_queue_start_failed", e,
                mapOf("alarmId" to request.intent.getIntExtra("notification_id", -1)),
            )
            // Never wedge the queue on a failed start: release the
            // audio slot and advance to the next fresh request.
            synchronized(this) {
                if (currentRequest === request) {
                    isAudioPlaying = false
                    currentRequest = null
                }
                var nextRequest = queue.poll()
                while (nextRequest != null &&
                    System.currentTimeMillis() - nextRequest.timestamp > 10 * 60 * 1000L) {
                    NativeLogger.logEvent(
                        context, "notification_queue_dropped",
                        mapOf("alarmId" to nextRequest.intent.getIntExtra("notification_id", -1), "reason" to "stale_after_start_failure"),
                    )
                    nextRequest = queue.poll()
                }
                if (nextRequest != null) startAudioService(context, nextRequest)
            }
        }
    }

    private fun showVisualNotification(
        context: Context,
        request: NotificationRequest,
        visualOnly: Boolean,
    ) {
        request.visualShown = false
        val serviceIntent = Intent(context, AdhanSoundService::class.java).apply {
            action = "PLAY_SOUND"
            putExtras(request.intent)
            putExtra("visual_only", visualOnly)
            removeExtra("is_queued")
            removeExtra("queued_repost")
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                androidx.core.content.ContextCompat.startForegroundService(context, serviceIntent)
            } else {
                context.startService(serviceIntent)
            }
            request.visualShown = true
            NativeLogger.logEvent(
                context, "notification_queue_visual_started",
                mapOf("alarmId" to request.intent.getIntExtra("notification_id", -1), "visualOnly" to visualOnly),
            )
        } catch (e: Exception) {
            request.visualShown = false
            NativeLogger.logFailure(
                context, "notification_queue_visual_start_failed", e,
                mapOf("alarmId" to request.intent.getIntExtra("notification_id", -1), "visualOnly" to visualOnly),
            )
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
