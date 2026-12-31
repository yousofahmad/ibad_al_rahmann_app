package app.ibad_al_rahmann

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationChannelGroup
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Color
import android.os.Build
import android.os.IBinder
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.PowerManager
import java.io.File
import android.content.ContentResolver
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicLong

/**
 * Persistent prayer bar service (777). Case 36: sound playback lives
 * in [AdhanSoundService], a separate foreground-service instance
 * sharing this implementation; [isSoundService] separates the two
 * roles so bar-off can never kill the adhan and sound-end can never
 * remove the bar.
 */
open class PrayerNotificationService : Service() {

    /** Role switch: false = persistent bar, true = adhan sound. */
    protected open val isSoundService: Boolean = false

    private var lastStartId: Int = -1

    private var mediaPlayer: MediaPlayer? = null
    // Case 22: second player pinned to the built-in speaker while
    // the primary is pinned to the headset (force_speaker = both).
    private var secondaryPlayer: MediaPlayer? = null
    private var primaryPrepared = false
    private var secondaryPrepared = false
    private var secondaryFailed = false
    private lateinit var audioVolumeManager: AudioVolumeManager
    private var flipToMuteManager: FlipToMuteManager? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var audioFocusRequest: Any? = null
    private val syncExecutor: ExecutorService = Executors.newSingleThreadExecutor()
    private val syncGeneration = AtomicLong(0L)
    private var isForegroundPromoted = false
    private var foregroundNotificationId = -1
    private val audioHandler = android.os.Handler(android.os.Looper.getMainLooper())
    private var audioWatchdog: Runnable? = null
    private var activeAlarmId = -1
    private var activeSoundStartedAtElapsedMs = 0L
    // Voice-note/earpiece interruption handling: when another app
    // (e.g. WhatsApp) holds MODE_IN_COMMUNICATION on the earpiece,
    // starting instantly fights its focus/routing switch and the
    // first moments of iqama stutter. We settle briefly, pin prayer
    // sounds to speaker (+headset), and pause/resume on transient
    // focus changes instead of cutting.
    private var audioFocusGranted = false
    private var activeAudioUsage = AudioAttributes.USAGE_ALARM
    private var activeAudioStream = AudioManager.STREAM_ALARM
    private var audioModeAtFocusRequest = AudioManager.MODE_NORMAL
    private var focusSettleDone = true
    private var pendingStartRunnable: Runnable? = null
    private var prepareTimeoutRunnable: Runnable? = null
    private var activeScheduledEpochMs = 0L
    private var focusPausedPlayback = false
    private var focusDuckedPlayback = false
    private var speakerphoneForcedForPlayback = false
    private var speakerphoneWasOn = false
    
    private val refreshHandler = android.os.Handler(android.os.Looper.getMainLooper())
    private var refreshTickScheduledAtMs: Long = 0L
    private var lastPersistentRefreshEpochMs: Long = 0L
    private val refreshRunnable = object : Runnable {
        override fun run() {
            val actualAt = System.currentTimeMillis()
            NativeLogger.logEvent(
                this@PrayerNotificationService,
                "persistent_bar_tick_fired",
                mapOf(
                    "scheduledEpoch" to refreshTickScheduledAtMs,
                    "firedAt" to actualAt,
                    "driftMs" to if (refreshTickScheduledAtMs > 0L) {
                        actualAt - refreshTickScheduledAtMs
                    } else {
                        -1L
                    },
                ),
            )
            // Native replay of any background-isolate batch/rebuild the
            // missing channel could not deliver (<=15 min latency).
            Thread {
                try {
                PendingNativeWorkFlusher.flush(
                    this@PrayerNotificationService, "persistent_service_tick",
                )
                // Bar tick self-repair: silence window reconcile and
                // unlock-host decision (bar on = this service hosts).
                PrayerSilenceScheduler.reconcileIfNeeded(
                    this@PrayerNotificationService, "persistent_service_tick",
                )
                ScreenUnlockService.ensureRunning(
                    this@PrayerNotificationService, "persistent_service_tick",
                )
                } catch (e: Exception) {
                    NativeLogger.logFailure(
                        this@PrayerNotificationService,
                        "persistent_bar_tick_failed",
                        e,
                    )
                }
            }.start()
            enqueueSync()
            refreshTickScheduledAtMs = System.currentTimeMillis() + 15 * 60 * 1000
            refreshHandler.postDelayed(this, 15 * 60 * 1000)
        }
    }

    override fun onCreate() {
        super.onCreate()
        ensureAlertChannels(this)
        audioVolumeManager = AudioVolumeManager(this)
        flipToMuteManager = FlipToMuteManager(this)
        if (isSoundService) soundInstanceRunning = true else barInstanceRunning = true
        // Case 35: the unlock receiver has ONE owner —
        // MainApplication registers it once per process. This
        // service (and ScreenUnlockService) only keep the process
        // alive as foreground hosts; they no longer register their
        // own copies (three registrations deduped by timestamp was
        // the old, fragile arrangement).
        NativeLogger.log(
            this,
            "UnlockAyah event=host_service_created role=" +
                if (isSoundService) "adhan_sound" else "persistent_bar",
        )
    }


    private fun startForegroundSafe(id: Int, notification: android.app.Notification, placeholder: Boolean = false): Boolean {
        // Switching the FGS notification ID removes the previous FGS
        // notification. When that ID is a fired alarm (Shurouq 736) and
        // the persistent bar (777) retakes the slot after the sound,
        // the alarm vanished from the drawer. Detach first so it stays
        // until the user dismisses it.
        if (isForegroundPromoted && foregroundNotificationId != -1 &&
            foregroundNotificationId != id && foregroundNotificationId != 777
        ) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    stopForeground(STOP_FOREGROUND_DETACH)
                } else {
                    @Suppress("DEPRECATION") stopForeground(false)
                }
                NativeLogger.log(this, "Notification kept: alarmId=$foregroundNotificationId reason=foreground_detach_before_switch nextForegroundId=$id")
            } catch (e: Exception) {
                NativeLogger.log(this, "Foreground detach failed for $foregroundNotificationId; errorType=${e.javaClass.simpleName}")
            }
            isForegroundPromoted = false
            foregroundNotificationId = -1
        }
        val previousNotificationId = foregroundNotificationId
        val replacedExisting = isForegroundPromoted && foregroundNotificationId == id
        try {
            if (Build.VERSION.SDK_INT >= 34) {
                startForeground(id, notification, android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
            } else {
                startForeground(id, notification)
            }
            isForegroundPromoted = true
            foregroundNotificationId = id
            NativeLogger.logEvent(
                this,
                if (replacedExisting) {
                    "foreground_notification_replaced"
                } else {
                    "foreground_notification_posted"
                },
                mapOf(
                    "notificationId" to id,
                    "type" to NotificationLogPolicy.typeFor(id, null, null),
                    "reason" to if (isSoundService) "adhan_sound" else "persistent_bar",
                    "previousNotificationId" to previousNotificationId,
                    "placeholder" to placeholder,
                ),
            )
            return true
        } catch (e: Exception) {
            NativeLogger.logFailure(
                this,
                "foreground_promotion_failed",
                e,
                mapOf(
                    "notificationId" to id,
                    "type" to NotificationLogPolicy.typeFor(id, null, null),
                    "previousNotificationId" to previousNotificationId,
                    "placeholder" to placeholder,
                ),
            )
            return false
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null) {
            NativeLogger.logEvent(
                this,
                "persistent_service_restarted",
                mapOf(
                    "reason" to "null_intent",
                    "flags" to flags,
                    "startId" to startId,
                    "role" to if (isSoundService) "adhan_sound" else "persistent_bar",
                ),
            )
        }
        val action = intent?.action ?: "SYNC"
        lastStartId = startId

        // Case 36 role routing. Sound service: only PLAY/STOP_SOUND.
        // Bar actions arriving here (stale sender) are ignored and
        // must never stop a playing adhan; if this instance was
        // foreground-started for one and nothing is playing,
        // promote-then-stop satisfies the FGS contract (case 35).
        if (isSoundService) {
            when (action) {
                "PLAY_SOUND" -> handlePlaySound(intent)
                "STOP_SOUND" -> handleStopSound(intent)
                else -> {
                    NativeLogger.log(
                        this,
                        "AdhanSoundService: ignoring bar action=$action " +
                            "playing=${mediaPlayer != null}",
                    )
                    if (mediaPlayer == null && secondaryPlayer == null) {
                        promoteThenStop(startId)
                        return START_NOT_STICKY
                    }
                }
            }
            return START_STICKY
        }
        // Bar service: forward sound intents to AdhanSoundService.
        if (action == "PLAY_SOUND" || action == "STOP_SOUND") {
            val forward = Intent(intent!!).setClass(this, AdhanSoundService::class.java)
            try {
                if (action == "PLAY_SOUND" &&
                    Build.VERSION.SDK_INT >= Build.VERSION_CODES.O
                ) {
                    startForegroundService(forward)
                } else {
                    startService(forward)
                }
                NativeLogger.log(
                    this,
                    "PrayerNotificationService: forwarded $action to AdhanSoundService",
                )
            } catch (e: Exception) {
                NativeLogger.logFailure(this, "adhan_sound_forward_failed", e)
            }
            // FGS contract for THIS instance if it was foreground-
            // started for the sound: bar on -> promote 777 via sync;
            // bar off -> promote-then-stop (case 35), never a bare
            // stopSelf before promotion.
            if (isPersistentNotificationEnabled()) {
                if (!isForegroundPromoted) {
                    startForegroundSafe(777, buildPersistentNotification("--:--", "--:--", "--:--", "--:--", "--:--", "انتظر", "", "", -1, 0L, false), placeholder = true)
                }
                enqueueSync(startId)
                refreshHandler.removeCallbacks(refreshRunnable)
                refreshTickScheduledAtMs = System.currentTimeMillis() + 15 * 60 * 1000
                refreshHandler.postDelayed(refreshRunnable, 15 * 60 * 1000)
                return START_STICKY
            }
            promoteThenStop(startId)
            return START_NOT_STICKY
        }

        if (action == "STOP_PRAYER_NOTIFICATION" ||
            ((action == "SYNC" || action == "UPDATE_PRAYER_NOTIFICATION") && !isPersistentNotificationEnabled())) {
            // Case 35 FGS stop-crash gate: if this instance was
            // foreground-started but never promoted (bar toggled off
            // in the same breath), promote first, then stop —
            // stopSelf before startForeground crashes the process
            // (ForegroundServiceDidNotStartInTime).
            if (!isForegroundPromoted) {
                startForegroundSafe(777, buildPersistentNotification("--:--", "--:--", "--:--", "--:--", "--:--", "انتظر", "", "", -1, 0L, false), placeholder = true)
            }
            syncGeneration.incrementAndGet()
            refreshHandler.removeCallbacks(refreshRunnable)
            cancelNextUpdateAlarm()
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.cancel(777)
            NativeLogger.logEvent(
                this,
                "notification_cancelled",
                mapOf(
                    "notificationId" to 777,
                    "type" to "persistent_bar",
                    "reason" to if (action == "STOP_PRAYER_NOTIFICATION") {
                        "persistent_bar_stopped"
                    } else {
                        "persistent_bar_disabled"
                    },
                ),
            )
            try {
                // REMOVE would delete a fired alarm holding the FGS
                // slot; detach it so only the bar (777) goes away.
                if (foregroundNotificationId != -1 && foregroundNotificationId != 777) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                        stopForeground(STOP_FOREGROUND_DETACH)
                    } else {
                        @Suppress("DEPRECATION") stopForeground(false)
                    }
                    NativeLogger.log(this, "Notification kept: alarmId=$foregroundNotificationId reason=persistent_stop_detach")
                } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    stopForeground(STOP_FOREGROUND_REMOVE)
                } else {
                    @Suppress("DEPRECATION")
                    stopForeground(true)
                }
            } catch (e: Exception) {}
            isForegroundPromoted = false
            foregroundNotificationId = -1
            stopSelf(startId)
            return START_NOT_STICKY
        }

        when (action) {
            "PLAY_SOUND" -> handlePlaySound(intent)
            "STOP_SOUND" -> handleStopSound(intent)
            "UPDATE_PRAYER_NOTIFICATION" -> handleUpdateIntent(intent!!)
            else -> {
                val scheduledEpoch = intent?.getLongExtra("scheduled_epoch", 0L) ?: 0L
                if (scheduledEpoch > 0L) {
                    val firedAt = System.currentTimeMillis()
                    NativeLogger.logEvent(
                        this,
                        "alarm_fired",
                        mapOf(
                            "alarmId" to 9995,
                            "type" to "persistent_bar_refresh",
                            "scheduledEpoch" to scheduledEpoch,
                            "firedAt" to firedAt,
                            "driftMs" to (firedAt - scheduledEpoch),
                            "late" to (firedAt - scheduledEpoch > 5_000L),
                        ),
                    )
                }
                // Promote before native prayer calculations; do not spend the FGS
                // start window waiting for calculatePrayerTimes().
                if (!isForegroundPromoted) {
                    startForegroundSafe(777, buildPersistentNotification("--:--", "--:--", "--:--", "--:--", "--:--", "انتظر", "", "", -1, 0L, false), placeholder = true)
                }
                enqueueSync(startId)
            }
        }

        refreshHandler.removeCallbacks(refreshRunnable)
        refreshTickScheduledAtMs = System.currentTimeMillis() + 15 * 60 * 1000
        refreshHandler.postDelayed(refreshRunnable, 15 * 60 * 1000)

        return START_STICKY
    }

    private fun handleStopSound(intent: Intent?) {
        // Targeted stop (dismiss/action for one alarm) only stops
        // that alarm's sound; an untargeted stop (flip to mute, app
        // open) stops whatever is playing.
        val targetId = intent?.getIntExtra("notification_id", -1) ?: -1
        val stopReason = intent?.getStringExtra("stop_reason")
            ?: "explicit_stop"
        if (targetId != -1 && targetId != activeAlarmId) {
            // Stop button on a queued (not yet playing) sound:
            // cancel that queued request only; never stop a
            // different current sound and never let the stopped
            // sound play later.
            val cancelledQueued =
                NotificationQueueManager.cancelQueuedAlarm(this, targetId)
            NativeLogger.log(
                this,
                "STOP_SOUND targeted queued/other: target=$targetId " +
                    "active=$activeAlarmId cancelledQueued=$cancelledQueued " +
                    "reason=$stopReason",
            )
            if (mediaPlayer == null && secondaryPlayer == null &&
                isSoundService && !isForegroundPromoted
            ) {
                promoteThenStop(lastStartId)
            }
            return
        }
        val wasPlaying = mediaPlayer != null || secondaryPlayer != null
        if (!wasPlaying && isSoundService && !isForegroundPromoted) {
            // Idle, never-promoted instance created by this STOP:
            // clear the queue, then promote-then-stop (case 35).
            NotificationQueueManager.onAudioFinished(
                this, continueQueue = false, syncPersistentNotification = false,
            )
            promoteThenStop(lastStartId)
            return
        }
        // Actually stop the player. This call was lost in the
        // case-36 service split: handleStopSound validated the
        // target and returned, so flip-to-mute (and every other
        // explicit STOP_SOUND) no longer silenced iqama/adhan.
        // stopAudio -> restoreForegroundAfterSound detaches the
        // notification and stopSelf(lastStartId)s the sound
        // instance (playing or idle-promoted alike).
        stopAudio(reason = stopReason, continueQueue = false)
    }

    /**
     * Case 35: promote (if not already) and then stop, so an
     * instance started with startForegroundService never dies
     * before startForeground (ForegroundServiceDidNotStartInTime
     * crash). The placeholder notification is removed with the
     * foreground state; a fired alarm notification holding the slot
     * is detached and kept.
     */
    private fun promoteThenStop(startId: Int) {
        try {
            if (!isForegroundPromoted) {
                val placeholder = NotificationCompat.Builder(this, SOUND_CHANNEL_ID)
                    .setSmallIcon(R.drawable.ic_stat_general)
                    .setColor(NOTIFICATION_GOLD)
                    .setContentTitle("عباد الرحمن")
                    .setSilent(true)
                    .setOnlyAlertOnce(true)
                    .setSound(null)
                    .setVibrate(null)
                    .setOngoing(true)
                    .build()
                startForegroundSafe(
                    if (isSoundService) 779 else 777,
                    placeholder,
                )
            }
            if (foregroundNotificationId != -1 &&
                foregroundNotificationId != 777 &&
                foregroundNotificationId != 779
            ) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    stopForeground(STOP_FOREGROUND_DETACH)
                } else {
                    @Suppress("DEPRECATION") stopForeground(false)
                }
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION") stopForeground(true)
            }
        } catch (e: Exception) {
            NativeLogger.log(this, "promoteThenStop failed: ${e.javaClass.simpleName}: ${e.message}")
        }
        isForegroundPromoted = false
        foregroundNotificationId = -1
        if (startId >= 0) stopSelf(startId) else stopSelf()
    }

    private fun handlePlaySound(intent: Intent?) {
        if (intent == null) return
        val alarmId = intent.getIntExtra("notification_id", -1)
        // FGS contract: callers start us with startForegroundService,
        // so promote immediately — before any early return — or
        // Android kills the process (ForegroundServiceDidNotStartInTime).
        // The adhan notification itself is the foreground notification;
        // showSoundNotification re-posts the same ID with full actions.
        try {
            val title = intent.getStringExtra("title") ?: "تنبيه"
            val body = intent.getStringExtra("body") ?: ""
            val fgId = if (alarmId > 0) alarmId else 777
            val fgNotification = NotificationCompat.Builder(this, SOUND_CHANNEL_ID)
                .setSmallIcon(smallIconForPayload(intent.getStringExtra("target_page") ?: "home", alarmId))
                .setColor(NOTIFICATION_GOLD)
                .setContentTitle(title)
                .setContentText(body)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setCategory(NotificationCompat.CATEGORY_ALARM)
                .setSilent(true)
                .setOnlyAlertOnce(true)
                .setSound(null)
                .setVibrate(null)
                .setOngoing(true)
                .build()
            startForegroundSafe(fgId, fgNotification)
        } catch (e: Exception) {
            NativeLogger.log(this, "handlePlaySound foreground promotion failed: ${e.javaClass.simpleName}: ${e.message}")
        }
        if (alarmId == -1) {
            NativeLogger.log(this, "handlePlaySound ignored: alarmId=-1 (no valid alarm)")
            // Remove the placeholder foreground notification again.
            if (isSoundService) {
                promoteThenStop(lastStartId)
            } else if (isPersistentNotificationEnabled()) {
                enqueueSync()
            } else {
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                        stopForeground(STOP_FOREGROUND_REMOVE)
                    } else {
                        @Suppress("DEPRECATION") stopForeground(true)
                    }
                } catch (_: Exception) {}
                isForegroundPromoted = false
                foregroundNotificationId = -1
            }
            return
        }
        playSoundAndNotify(intent, alarmId)
    }

    /**
     * After a sound ends (or is suppressed), hand the foreground slot
     * back: persistent bar re-promotes via sync when enabled; when
     * disabled, detach so the adhan notification stays visible as a
     * normal notification instead of being removed with the FGS.
     */
    private fun restoreForegroundAfterSound() {
        // Another sound (the adhan) is still playing: its finish
        // restores the foreground slot, not this suppressed one.
        if (mediaPlayer != null || secondaryPlayer != null) return
        if (isSoundService) {
            // Case 36: the sound service ends itself; the bar
            // service (777) is a different instance and is not
            // touched. Detach so the fired notification stays in
            // the shade. stopSelf(lastStartId) cannot kill a newer
            // PLAY_SOUND start that arrived after this sound ended.
            if (isForegroundPromoted) {
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                        stopForeground(STOP_FOREGROUND_DETACH)
                    } else {
                        @Suppress("DEPRECATION") stopForeground(false)
                    }
                } catch (_: Exception) {}
                isForegroundPromoted = false
                foregroundNotificationId = -1
            }
            if (lastStartId >= 0) stopSelf(lastStartId) else stopSelf()
            return
        }
        if (isPersistentNotificationEnabled()) {
            enqueueSync()
        } else if (isForegroundPromoted) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    stopForeground(STOP_FOREGROUND_DETACH)
                } else {
                    @Suppress("DEPRECATION") stopForeground(false)
                }
            } catch (_: Exception) {}
            isForegroundPromoted = false
            foregroundNotificationId = -1
        }
    }

    /** Case 21: flutter.audio_stream_channel -> (usage, stream). */
    private fun selectedAudioStream(): Pair<Int, Int> {
        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        return when (prefs.getString("flutter.audio_stream_channel", "alarm")) {
            "media" -> AudioAttributes.USAGE_MEDIA to AudioManager.STREAM_MUSIC
            "ringtone" -> AudioAttributes.USAGE_NOTIFICATION_RINGTONE to AudioManager.STREAM_RING
            else -> AudioAttributes.USAGE_ALARM to AudioManager.STREAM_ALARM
        }
    }

    private fun playSoundAndNotify(intent: Intent, alarmId: Int) {
        activeScheduledEpochMs = intent.getLongExtra("scheduled_epoch", 0L)
        val soundName = intent.getStringExtra("sound_name") ?: "default"
        val cleanSoundName = soundName.replace(".mp3", "").lowercase().trim()
        val isQueuedAudio = intent.getBooleanExtra("is_queued", false)
        val queuedRepost = intent.getBooleanExtra("queued_repost", false)
        // Case 24: queued sound's visual at fire time. Show the
        // silent notification now; no gate/vibration yet — those run
        // when the sound actually starts and re-posts this ID.
        if (intent.getBooleanExtra("visual_only", false)) {
            NativeLogger.log(this, "Notification visual only (queued): alarmId=$alarmId sound=$cleanSoundName")
            showSoundNotification(intent, alarmId, isSilent = true, reason = "queued_visual")
            restoreForegroundAfterSound()
            return
        }
        NativeLogger.log(this, "Audio playback requested: alarmId=$alarmId sound=$cleanSoundName queued=$isQueuedAudio queuedRepost=$queuedRepost")
        if (cleanSoundName == "none" || cleanSoundName == "null" || cleanSoundName.isEmpty()) {
            NativeLogger.logEvent(
                this, "notification_sound_skipped",
                mapOf("alarmId" to alarmId, "type" to NotificationLogPolicy.typeFor(alarmId, intent.getStringExtra("target_page"), intent.getStringExtra("title")), "reason" to "sound_none", "scheduledEpoch" to activeScheduledEpochMs, "firedAt" to System.currentTimeMillis(), "driftMs" to if (activeScheduledEpochMs > 0) System.currentTimeMillis() - activeScheduledEpochMs else -1L),
            )
            showSoundNotification(intent, alarmId, isSilent = true, reason = "sound_none")
            // Case 14: vibrate mode vibrates even for sound=none;
            // ringer-silent never does.
            AudioVibrationManager.vibrateIfAllowed(this)
            restoreForegroundAfterSound()
            if (isQueuedAudio) {
                NotificationQueueManager.onAudioFinished(this)
            }
            return
        }

        val flutterPrefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val customSoundName = intent.getStringExtra("custom_sound_name")
        val audioPath = intent.getStringExtra("audio_path")
        // Rule 13/D2: manual silent = silent. The UI default is
        // override_silent_mode=false, so native must default false too
        // (it defaulted true, overriding silent for users who never
        // touched the toggle).
        val overrideSilent = flutterPrefs.getBoolean("flutter.override_silent_mode", false)
        // Cases 11/12: separate DND override; the silent override
        // does not cross DND and vice versa.
        val overrideDnd = flutterPrefs.getBoolean("flutter.override_dnd_mode", false)
        // UI writes use_custom_notif_volume; native used to read the
        // never-written custom_notif_volume, so the slider never applied.
        val useCustomVolume = flutterPrefs.getBoolean("flutter.use_custom_notif_volume", false) ||
            flutterPrefs.getBoolean("flutter.custom_notif_volume", false)
        val volumePercent = (flutterPrefs.all["flutter.custom_notif_volume_level"] as? Number)?.toInt() ?: 100

        // Adhan / pre-adhan reminder / iqama sounds (100-114, 3000s, 5000s)
        // are carved out of the silence gate — but ONLY for silence that
        // Prayer Silence itself applied. Prayer Silence sets the phone
        // ringer SILENT from 5 min before to 30 min after each prayer, which
        // covers the adhan itself, so the adhan must never be silenced by
        // its own prayer window. D2 (user decision 2026-12-02, Rule 13
        // stands): a MANUAL silent/vibrate — set on the phone or via
        // override_silent_mode=false — is honoured, NO sound. The two
        // silences are distinguished by the flag PrayerSilenceScheduler
        // persists while its own window is active
        // (AzkarNativePrefs:prayer_silence_managed_ringer_mode); it is
        // cleared when the user changes the ringer by hand or the window
        // ends, so a stale "managed" state cannot leak into a later adhan.
        val isPrayerAdhanSound = alarmId in 100..114 || alarmId in 3000..3099 || alarmId in 5000..5099
        // Case 8: ALL app sounds play inside an app-managed silence
        // window (not adhan/pre/iqama only) — the app silenced the
        // ringer for other apps, not for itself. Managed flag alone
        // is not enough: it must still be inside its window, so a
        // stale flag cannot turn a later MANUAL silent audible.
        val prayerSilenceManaged = SilentModePolicy.prayerSilenceManagedActive(this)
        val effectiveOverrideSilent = overrideSilent || prayerSilenceManaged

        // 1. Evaluate State FIRST before initializing MediaPlayer.
        // Case 19 (in-call visual+vibrate) is inside evaluate.
        val silentDecision = AudioVibrationManager.evaluateAudioVibrationState(
            this, soundName, overrideSilent, prayerSilenceManaged, overrideDnd,
        )
        if (silentDecision != SilentModePolicy.Decision.PLAY) {
            val ringerMode = SilentModePolicy.ringerMode(this)
            val suppressionReason = when (silentDecision) {
                SilentModePolicy.Decision.APP_SILENT -> "app_silent_sound"
                SilentModePolicy.Decision.DND -> "dnd_gate"
                SilentModePolicy.Decision.IN_CALL -> "in_call_visual_vibrate"
                SilentModePolicy.Decision.RINGER_SILENT ->
                    "manual_or_ringer_silent_no_sound"
                SilentModePolicy.Decision.RINGER_VIBRATE ->
                    "manual_or_ringer_vibrate_no_sound"
                SilentModePolicy.Decision.PLAY -> "allowed"
            }
            NativeLogger.log(
                this,
                "Audio suppressed: alarmId=$alarmId sound=$cleanSoundName reason=$suppressionReason " +
                    "ringerMode=$ringerMode overrideSilent=$overrideSilent " +
                    "effectiveOverrideSilent=$effectiveOverrideSilent decision=$silentDecision " +
                    "interruptionFilter=${SilentModePolicy.interruptionFilter(this)} isAdhan=$isPrayerAdhanSound " +
                    "overrideDnd=$overrideDnd prayerSilenceManaged=$prayerSilenceManaged " +
                    "manualQuietOverride=${SilentModePolicy.manualQuietOverrideActive(this)}",
            )
            showSoundNotification(intent, alarmId, isSilent = true, reason = suppressionReason) // Visual only
            restoreForegroundAfterSound()
            if (isQueuedAudio) {
                NotificationQueueManager.onAudioFinished(this)
            }
            return
        }

        // Overlap guard (case 16 tiers): a lower/equal-tier sound
        // must never replace a playing higher-tier one on a direct
        // (non-queue) start. The queue normally prevents this; a
        // higher tier falls through and replaces below.
        val existingActuallyPlaying = try {
            mediaPlayer?.isPlaying == true
        } catch (_: Exception) {
            false
        }
        if (existingActuallyPlaying && alarmId != activeAlarmId &&
            NotificationQueueManager.priorityFor(alarmId, soundName).value >=
            NotificationQueueManager.priorityFor(activeAlarmId, "sound").value &&
            !AlarmIdPolicy.isAdhanId(alarmId)
        ) {
            NativeLogger.log(
                this,
                "Audio suppressed: alarmId=$alarmId sound=$cleanSoundName " +
                    "reason=higher_or_equal_tier_playing activeAlarmId=$activeAlarmId",
            )
            showSoundNotification(intent, alarmId, isSilent = true, reason = "higher_tier_playing")
            // No onAudioFinished: the playing sound owns the queue
            // slot and its finish drives the next request.
            return
        }

        // Do not advance/reset the queue while replacing the currently selected audio.
        stopAudio(reason = "replace_before_play", notifyQueue = false)
        acquireWakeLock()
        audioVolumeManager.captureState()
        val forceSpeaker = flutterPrefs.getBoolean("flutter.force_speaker", false)
        // Case 21: honour the user's audio_stream_channel choice.
        val (audioUsage, audioStream) = selectedAudioStream()
        if (useCustomVolume) {
            // Case 3: applySettings never flips the ringer; the
            // slider applies only to the selected stream, and
            // restore only undoes it if still at our value (case 4).
            audioVolumeManager.applySettings(
                volumePercent, overrideSilent, forceSpeaker, audioStream,
            )
        }

        // A zeroed selected stream makes a playing adhan inaudible.
        // For the adhan only (and no custom volume), raise to half
        // while it plays; restore puts 0 back only if the current
        // value is still our raised value (case 4).
        if (AlarmIdPolicy.isAdhanId(alarmId) && !useCustomVolume) {
            try {
                val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                val streamVol = am.getStreamVolume(audioStream)
                NativeLogger.log(this, "Adhan stream volume stream=$audioStream volume=$streamVol/${am.getStreamMaxVolume(audioStream)}")
                if (streamVol == 0) {
                    val target = (am.getStreamMaxVolume(audioStream) / 2).coerceAtLeast(1)
                    audioVolumeManager.noteAppliedVolume(audioStream, streamVol, target)
                    am.setStreamVolume(audioStream, target, 0)
                    NativeLogger.log(this, "Adhan stream was 0 — raised to $target for playback")
                }
            } catch (e: Exception) {
                NativeLogger.log(this, "Adhan volume check failed: ${e.javaClass.simpleName}")
            }
        }

        audioModeAtFocusRequest = try {
            (getSystemService(Context.AUDIO_SERVICE) as AudioManager).mode
        } catch (_: Exception) { AudioManager.MODE_NORMAL }
        activeAudioUsage = audioUsage
        activeAudioStream = audioStream
        audioFocusGranted = requestAudioFocus(audioUsage, audioStream)
        focusSettleDone = audioModeAtFocusRequest != AudioManager.MODE_IN_COMMUNICATION &&
            audioModeAtFocusRequest != AudioManager.MODE_IN_CALL
        NativeLogger.log(
            this,
            "Audio focus requested: alarmId=$alarmId granted=$audioFocusGranted " +
                "audioMode=$audioModeAtFocusRequest usage=$audioUsage stream=$audioStream " +
                "settleBeforeStart=${!focusSettleDone}",
        )

        val soundUri = resolveSoundUri(soundName, audioPath, customSoundName, alarmId)
        
        // Claim the active ID before posting the notification: a
        // stop press in the tiny interval before MediaPlayer
        // creation must stop THIS sound, not be mistaken for a
        // queued/other target while playback then starts anyway.
        activeAlarmId = alarmId
        activeAlarmIdSnapshot = alarmId
        // ALWAYS show the notification, regardless of whether the
        // audio plays successfully. Case 24: a queued sound re-posts
        // its fire-time visual now that the sound is starting.
        showSoundNotification(
            intent, alarmId,
            reason = if (queuedRepost) "queued_sound_start_repost" else "fired",
        )
        
        if (soundUri != null) {
            try {
                val player = MediaPlayer()
                mediaPlayer = player
                secondaryPlayer = null
                primaryPrepared = false
                secondaryPrepared = false
                secondaryFailed = false
                activeAlarmId = alarmId
                activeAlarmIdSnapshot = alarmId
                activeSoundStartedAtElapsedMs = 0L

                // Case 22: force_speaker means speaker AND headset.
                // Primary pinned to headset, secondary to speaker;
                // no headset (or API < 28) = single speaker player.
                // Any secondary failure falls back to single player.
                // Case 22 (speaker AND headset) applies to every
                // adhan/pre-alert/iqama, not only when force_speaker
                // is on: with a voice note on the earpiece
                // (MODE_IN_COMMUNICATION) an unpinned alarm player
                // is rerouted to the earpiece and stutters against
                // the other app. Pinning to speaker (+headset when
                // present) keeps it clean; other sounds keep the
                // force_speaker setting's behaviour.
                val routeSpeakerAndHeadset = forceSpeaker || isPrayerAdhanSound
                val headset = if (routeSpeakerAndHeadset) headsetDevice() else null
                val speaker = if (routeSpeakerAndHeadset) speakerDevice() else null
                val dual = headset != null && speaker != null &&
                    Build.VERSION.SDK_INT >= Build.VERSION_CODES.P
                if (routeSpeakerAndHeadset) {
                    NativeLogger.log(
                        this,
                        "Audio routing: alarmId=$alarmId forceSpeaker=$forceSpeaker " +
                            "prayerSound=$isPrayerAdhanSound dual=$dual " +
                            "headset=${headset?.type} speaker=${speaker?.type} " +
                            "audioMode=$audioModeAtFocusRequest sdk=${Build.VERSION.SDK_INT}",
                    )
                    // API < 28 has no preferredDevice: force the
                    // speakerphone for this playback only and
                    // restore it in stopAudio.
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P &&
                        audioModeAtFocusRequest == AudioManager.MODE_IN_COMMUNICATION
                    ) {
                        try {
                            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                            speakerphoneWasOn = am.isSpeakerphoneOn
                            @Suppress("DEPRECATION")
                            am.isSpeakerphoneOn = true
                            speakerphoneForcedForPlayback = true
                            NativeLogger.log(this, "Audio routing: speakerphone forced (pre-API28) alarmId=$alarmId wasOn=$speakerphoneWasOn")
                        } catch (e: Exception) {
                            NativeLogger.log(this, "Audio routing: speakerphone force failed alarmId=$alarmId error=${e.javaClass.simpleName}")
                        }
                    }
                }

                fun configure(mp: MediaPlayer, device: android.media.AudioDeviceInfo?) {
                    mp.setWakeMode(this@PrayerNotificationService, PowerManager.PARTIAL_WAKE_LOCK)
                    // Attributes BEFORE the data source: some OEM
                    // players lock the stream at setDataSource time.
                    // Case 21: usage from audio_stream_channel.
                    mp.setAudioAttributes(AudioAttributes.Builder()
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                        .setUsage(audioUsage)
                        .build())
                    if (device != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                        try {
                            mp.preferredDevice = device
                        } catch (e: Exception) {
                            NativeLogger.log(this@PrayerNotificationService, "Audio preferredDevice failed type=${device.type} error=${e.javaClass.simpleName}")
                        }
                    }
                    mp.setDataSource(this@PrayerNotificationService, soundUri)
                    mp.setVolume(1.0f, 1.0f)
                    mp.isLooping = false
                }

                if (dual) {
                    try {
                        val second = MediaPlayer()
                        secondaryPlayer = second
                        configure(second, speaker)
                        second.setOnPreparedListener { prepared ->
                            if (secondaryPlayer === prepared) {
                                secondaryPrepared = true
                                startPreparedPlayers(alarmId)
                            } else {
                                try { prepared.release() } catch (_: Exception) {}
                            }
                        }
                        second.setOnErrorListener { _, what, extra ->
                            if (secondaryPlayer === second) {
                                NativeLogger.log(this@PrayerNotificationService, "Audio secondary (speaker) error: alarmId=$alarmId what=$what extra=$extra fallback=single_player")
                                secondaryFailed = true
                                try { second.release() } catch (_: Exception) {}
                                secondaryPlayer = null
                                startPreparedPlayers(alarmId)
                            }
                            true
                        }
                        second.prepareAsync()
                    } catch (e: Exception) {
                        NativeLogger.log(this, "Audio secondary setup failed: alarmId=$alarmId error=${e.javaClass.simpleName} fallback=single_player")
                        secondaryFailed = true
                        try { secondaryPlayer?.release() } catch (_: Exception) {}
                        secondaryPlayer = null
                    }
                }
                // No headset: configure below pins the single
                // player to the speaker instead.
                configure(player, if (dual) headset else if (routeSpeakerAndHeadset) speaker else null)
                player.setOnPreparedListener { preparedPlayer ->
                    if (mediaPlayer !== preparedPlayer) {
                        try { preparedPlayer.release() } catch (_: Exception) {}
                        return@setOnPreparedListener
                    }
                    primaryPrepared = true
                    startPreparedPlayers(alarmId)
                }
                player.setOnCompletionListener {
                    if (mediaPlayer === player) stopAudio(reason = "completed")
                }
                player.setOnErrorListener { _, what, extra ->
                    if (mediaPlayer === player) {
                        NativeLogger.log(this@PrayerNotificationService, "Audio player error: alarmId=$alarmId what=$what extra=$extra")
                        retryWithNafisIfAdhan(intent, alarmId, "player_error")
                    }
                    true
                }
                player.prepareAsync()
                // Prepare timeout: a hung secondary (speaker) prepare
                // used to hold the primary forever, and a hung
                // primary never retried — the adhan simply never
                // started. 1.5s is generous for a local file.
                prepareTimeoutRunnable?.let { audioHandler.removeCallbacks(it) }
                val prepareTimeout = Runnable {
                    prepareTimeoutRunnable = null
                    if (mediaPlayer !== player || activeSoundStartedAtElapsedMs != 0L) {
                        return@Runnable
                    }
                    if (primaryPrepared && secondaryPlayer != null &&
                        !secondaryPrepared && !secondaryFailed
                    ) {
                        NativeLogger.log(this, "Audio secondary prepare timeout: alarmId=$alarmId fallback=single_player")
                        secondaryFailed = true
                        try { secondaryPlayer?.release() } catch (_: Exception) {}
                        secondaryPlayer = null
                        startPreparedPlayers(alarmId)
                    } else if (!primaryPrepared) {
                        NativeLogger.log(this, "Audio primary prepare timeout: alarmId=$alarmId retry=fallback")
                        retryWithNafisIfAdhan(intent, alarmId, "prepare_timeout")
                    }
                }
                prepareTimeoutRunnable = prepareTimeout
                audioHandler.postDelayed(prepareTimeout, 1_500L)

                flipToMuteManager?.startListening()

                // Serialize heavy prayer calculation away from the
                // service main thread — bar instance only (case 36);
                // the sound instance must not promote/sync 777.
                if (!isSoundService) enqueueSync()

            } catch (e: Exception) {
                NativeLogger.log(this, "Audio setup failed: alarmId=$alarmId errorType=${e.javaClass.simpleName}")
                retryWithNafisIfAdhan(intent, alarmId, "setup_error")
            }
        } else {
            NativeLogger.log(this, "Audio source unavailable: alarmId=$alarmId")
            activeAlarmId = -1
            activeAlarmIdSnapshot = -1
            abandonAudioFocus()
            releaseWakeLock()
            audioVolumeManager.restoreState()
            restoreForegroundAfterSound()
            NotificationQueueManager.onAudioFinished(this)
        }
    }

    /** Case 22: start primary (+secondary) once both are ready. */
    private fun startPreparedPlayers(alarmId: Int) {
        val primary = mediaPlayer ?: return
        if (!primaryPrepared) return
        val secondary = secondaryPlayer
        if (secondary != null && !secondaryPrepared && !secondaryFailed) {
            return // wait for the speaker player; its error path re-calls us
        }
        if (activeSoundStartedAtElapsedMs != 0L) return
        if (!focusSettleDone) {
            // Let the other app finish pausing/ducking and the
            // route leave the earpiece before the first sample,
            // instead of stuttering through the switch. One short
            // settle only; the notification is already posted.
            focusSettleDone = true
            val pending = Runnable {
                pendingStartRunnable = null
                if (mediaPlayer === primary) {
                    if (!audioFocusGranted) {
                        audioFocusGranted = requestAudioFocus(activeAudioUsage, activeAudioStream)
                        NativeLogger.log(this, "Audio focus re-requested after settle: alarmId=$alarmId granted=$audioFocusGranted")
                    }
                    startPreparedPlayers(alarmId)
                }
            }
            pendingStartRunnable = pending
            audioHandler.postDelayed(pending, 400L)
            NativeLogger.log(this, "Audio start settling for voice-communication route: alarmId=$alarmId delayMs=400")
            return
        }
        try {
            primary.start()
            try {
                secondary?.start()
            } catch (e: Exception) {
                NativeLogger.log(this, "Audio secondary start failed: alarmId=$alarmId error=${e.javaClass.simpleName} fallback=single_player")
                try { secondary?.release() } catch (_: Exception) {}
                secondaryPlayer = null
            }
            prepareTimeoutRunnable?.let { audioHandler.removeCallbacks(it) }
            prepareTimeoutRunnable = null
            activeSoundStartedAtElapsedMs = android.os.SystemClock.elapsedRealtime()
            if (activeScheduledEpochMs > 0L) {
                NativeLogger.logEvent(
                    this, "adhan_sound_started",
                    mapOf(
                        "alarmId" to alarmId,
                        "scheduledEpoch" to activeScheduledEpochMs,
                        "startedAt" to System.currentTimeMillis(),
                        "driftMs" to (System.currentTimeMillis() - activeScheduledEpochMs),
                    ),
                )
            }
            val durationMs = try { primary.duration.toLong() } catch (_: Exception) { 0L }
            val watchdogDelayMs = if (durationMs > 0L) {
                (durationMs + 30_000L).coerceAtMost(30 * 60 * 1000L)
            } else {
                15 * 60 * 1000L
            }
            val watchdog = Runnable {
                if (mediaPlayer === primary) {
                    NativeLogger.log(this@PrayerNotificationService, "Audio watchdog stopped playback: alarmId=$activeAlarmId elapsedMs=${android.os.SystemClock.elapsedRealtime() - activeSoundStartedAtElapsedMs}")
                    stopAudio(reason = "watchdog_timeout")
                }
            }
            audioWatchdog = watchdog
            audioHandler.postDelayed(watchdog, watchdogDelayMs)
            NativeLogger.log(this, "Audio playback started: alarmId=$alarmId durationMs=$durationMs watchdogMs=$watchdogDelayMs dual=${secondaryPlayer != null}")
        } catch (e: Exception) {
            NativeLogger.log(this, "Audio start failed: alarmId=$alarmId errorType=${e.javaClass.simpleName}")
            stopAudio(reason = "start_error")
        }
    }

    private fun outputDevices(): List<android.media.AudioDeviceInfo> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return emptyList()
        val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        return am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)?.filter { it.isSink }
            ?: emptyList()
    }

    private fun speakerDevice(): android.media.AudioDeviceInfo? =
        outputDevices().firstOrNull {
            it.type == android.media.AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
        }

    private fun headsetDevice(): android.media.AudioDeviceInfo? {
        val types = setOf(
            android.media.AudioDeviceInfo.TYPE_WIRED_HEADSET,
            android.media.AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
            android.media.AudioDeviceInfo.TYPE_USB_HEADSET,
            android.media.AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
            android.media.AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
        )
        return outputDevices().firstOrNull { it.type in types }
    }

    private fun acquireWakeLock() {
        try {
            if (wakeLock == null) {
                val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
                wakeLock = powerManager.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "PrayerApp:AdhanWakeLock").apply {
                    setReferenceCounted(false)
                }
            }
            if (wakeLock?.isHeld == false) {
                wakeLock?.acquire(10 * 60 * 1000L) // 10 minutes safety timeout
            }
        } catch (e: Exception) {
            NativeLogger.logFailure(this, "wakelock_acquire_failed", e)
        }
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
            }
        } catch (e: Exception) {
            NativeLogger.logFailure(this, "wakelock_release_failed", e)
        }
        wakeLock = null
    }

    private fun requestAudioFocus(
        usage: Int = AudioAttributes.USAGE_ALARM,
        stream: Int = AudioManager.STREAM_ALARM,
    ): Boolean {
        val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val playbackAttributes = AudioAttributes.Builder()
                    .setUsage(usage)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build()
                val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE)
                    .setAudioAttributes(playbackAttributes)
                    .setAcceptsDelayedFocusGain(false)
                    .setOnAudioFocusChangeListener { focusChange ->
                        onAudioFocusChange(focusChange)
                    }
                    .build()
                audioFocusRequest = request
                audioManager.requestAudioFocus(request) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
            } else {
                @Suppress("DEPRECATION")
                audioManager.requestAudioFocus(
                    { focusChange -> onAudioFocusChange(focusChange) },
                    stream,
                    AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE
                ) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
            }
        } catch (e: Exception) {
            NativeLogger.logFailure(this, "audio_focus_request_failed", e)
            false
        }
    }

    /**
     * Transient focus loss pauses (and gain resumes) instead of
     * cutting through the other app; duck lowers volume; only a
     * permanent loss stops. Every transition is logged with its
     * reason so the next report shows exactly what happened.
     */
    private fun onAudioFocusChange(focusChange: Int) {
        audioHandler.post {
            when (focusChange) {
                AudioManager.AUDIOFOCUS_LOSS -> {
                    NativeLogger.log(this, "Audio focus lost permanently: alarmId=$activeAlarmId action=stop")
                    stopAudio(reason = "audio_focus_loss")
                }
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                    var paused = false
                    try {
                        mediaPlayer?.let { if (it.isPlaying) { it.pause(); paused = true } }
                        secondaryPlayer?.let { if (it.isPlaying) it.pause() }
                    } catch (_: Exception) {}
                    focusPausedPlayback = paused
                    NativeLogger.log(this, "Audio focus lost transiently: alarmId=$activeAlarmId action=pause paused=$paused")
                }
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                    try {
                        mediaPlayer?.setVolume(0.2f, 0.2f)
                        secondaryPlayer?.setVolume(0.2f, 0.2f)
                        focusDuckedPlayback = true
                    } catch (_: Exception) {}
                    NativeLogger.log(this, "Audio focus duck requested: alarmId=$activeAlarmId action=duck")
                }
                AudioManager.AUDIOFOCUS_GAIN -> {
                    audioFocusGranted = true
                    var resumed = false
                    try {
                        if (focusDuckedPlayback) {
                            mediaPlayer?.setVolume(1.0f, 1.0f)
                            secondaryPlayer?.setVolume(1.0f, 1.0f)
                            focusDuckedPlayback = false
                        }
                        if (focusPausedPlayback) {
                            mediaPlayer?.start()
                            try { secondaryPlayer?.start() } catch (_: Exception) {}
                            focusPausedPlayback = false
                            resumed = true
                        }
                    } catch (e: Exception) {
                        NativeLogger.log(this, "Audio focus resume failed: alarmId=$activeAlarmId error=${e.javaClass.simpleName}")
                    }
                    NativeLogger.log(this, "Audio focus gained: alarmId=$activeAlarmId resumed=$resumed")
                }
                else -> NativeLogger.log(this, "Audio focus change ignored: alarmId=$activeAlarmId change=$focusChange")
            }
        }
    }

    private fun abandonAudioFocus() {
        val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                (audioFocusRequest as? AudioFocusRequest)?.let {
                    audioManager.abandonAudioFocusRequest(it)
                }
            } else {
                @Suppress("DEPRECATION")
                audioManager.abandonAudioFocus(null)
            }
        } catch (e: Exception) {
            NativeLogger.logFailure(this, "audio_focus_abandon_failed", e)
        }
        audioFocusRequest = null
    }

    /**
     * One retry with the built-in nafis adhan when a downloaded
     * muezzin file is corrupt/unplayable. Adhan IDs only, once only
     * (nafis_retry extra), so a broken file can never silence the
     * adhan or loop.
     */
    private fun retryWithNafisIfAdhan(intent: Intent, alarmId: Int, reason: String) {
        val alreadyRetried = intent.getBooleanExtra("nafis_retry", false)
        val soundName = intent.getStringExtra("sound_name") ?: ""
        if (!AlarmIdPolicy.isAdhanId(alarmId) || alreadyRetried ||
            soundName.replace(".mp3", "").lowercase().trim() == "nafis"
        ) {
            stopAudio(reason = reason)
            return
        }
        NativeLogger.log(
            this,
            "Audio fallback: alarmId=$alarmId reason=$reason — retrying with built-in nafis",
        )
        stopAudio(reason = reason, notifyQueue = false)
        val retryIntent = Intent(intent).apply {
            putExtra("sound_name", "nafis")
            putExtra("custom_sound_name", "nafis")
            removeExtra("audio_path")
            putExtra("nafis_retry", true)
        }
        playSoundAndNotify(retryIntent, alarmId)
    }

    private fun resolveSoundUri(soundName: String, audioPath: String?, customSoundName: String?, alarmId: Int): Uri? {
        val cleanName = soundName.replace(".mp3", "").lowercase().trim()
        val cleanCustomName = customSoundName?.replace(".mp3", "")?.lowercase()?.trim()

        fun usableFile(path: String?): Uri? {
            if (path.isNullOrBlank()) return null
            val file = File(path)
            // Zero-length = corrupt/partial download: treat as missing.
            return if (file.exists() && file.length() > 0L) Uri.fromFile(file) else null
        }

        // 1. Explicit path from the scheduler.
        usableFile(audioPath)?.let { return it }

        // 2. Shared downloaded-muezzin locations (rule 43): Dart
        //    downloads to filesDir/adhans/<id>.mp3
        //    (getApplicationSupportDirectory); older native builds
        //    looked in app_flutter/adhan/. Check both, for the sound
        //    name and the custom name.
        for (name in listOfNotNull(cleanName, cleanCustomName)) {
            if (name.isEmpty() || name == "default" || name == "silent" ||
                name == "silent_notif" || name == "none" || name == "null"
            ) continue
            usableFile(File(filesDir, "adhans/$name.mp3").absolutePath)?.let { return it }
            usableFile(
                File(getDir("flutter", Context.MODE_PRIVATE), "adhan/$name.mp3").absolutePath,
            )?.let { return it }
        }

        // 3. Built-in raw resource (custom name first, then sound name).
        if (cleanCustomName != null && cleanCustomName != "default" && cleanCustomName.isNotEmpty()) {
            val resId = resources.getIdentifier(cleanCustomName, "raw", packageName)
            if (resId != 0) return Uri.parse("${ContentResolver.SCHEME_ANDROID_RESOURCE}://$packageName/$resId")
        }
        if (cleanName != "default" && cleanName != "silent" && cleanName != "none" && cleanName != "null") {
            var resId = resources.getIdentifier(cleanName, "raw", packageName)
            if (resId == 0) resId = resources.getIdentifier("adhan_$cleanName", "raw", packageName)
            if (resId == 0) resId = resources.getIdentifier("full_adhan_$cleanName", "raw", packageName)
            if (resId != 0) return Uri.parse("${ContentResolver.SCHEME_ANDROID_RESOURCE}://$packageName/$resId")
        }

        // 4. Adhan with a missing/corrupt downloaded file (or a fake
        //    built-in that is not in res/raw): fall back to nafis,
        //    never to a generic tone and never to silence.
        if (AlarmIdPolicy.isAdhanId(alarmId)) {
            val nafisId = resources.getIdentifier("nafis", "raw", packageName)
            if (nafisId != 0) {
                NativeLogger.log(
                    this,
                    "Audio fallback: alarmId=$alarmId sound=$cleanName file missing/corrupt — using nafis",
                )
                return Uri.parse("${ContentResolver.SCHEME_ANDROID_RESOURCE}://$packageName/$nafisId")
            }
        }

        // 5. Ultimate fallback to app default tone (non-adhan only).
        val appToneId = resources.getIdentifier("ibad_al_rahmann_tone", "raw", packageName)
        if (appToneId != 0) {
            return Uri.parse("${ContentResolver.SCHEME_ANDROID_RESOURCE}://$packageName/$appToneId")
        }

        return RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
    }

    private fun isAdhan(id: Int): Boolean = AlarmIdPolicy.isAdhanId(id) || id == 99999

    private fun stopAudio(
        reason: String = "stopped",
        continueQueue: Boolean = true,
        notifyQueue: Boolean = true,
        syncPersistentNotification: Boolean = true,
    ) {
        val player = mediaPlayer
        mediaPlayer = null
        val secondary = secondaryPlayer
        secondaryPlayer = null
        primaryPrepared = false
        secondaryPrepared = false
        secondaryFailed = false
        audioWatchdog?.let { audioHandler.removeCallbacks(it) }
        audioWatchdog = null
        pendingStartRunnable?.let { audioHandler.removeCallbacks(it) }
        pendingStartRunnable = null
        prepareTimeoutRunnable?.let { audioHandler.removeCallbacks(it) }
        prepareTimeoutRunnable = null
        focusPausedPlayback = false
        focusDuckedPlayback = false
        focusSettleDone = true
        if (speakerphoneForcedForPlayback) {
            speakerphoneForcedForPlayback = false
            try {
                val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                @Suppress("DEPRECATION")
                am.isSpeakerphoneOn = speakerphoneWasOn
                NativeLogger.log(this, "Audio routing: speakerphone restored wasOn=$speakerphoneWasOn")
            } catch (_: Exception) {}
        }
        try {
            player?.let {
                if (it.isPlaying) it.stop()
                it.release()
            }
        } catch (e: Exception) {
            NativeLogger.log(this, "Audio cleanup error: alarmId=$activeAlarmId errorType=${e.javaClass.simpleName}")
        }
        try {
            secondary?.let {
                if (it.isPlaying) it.stop()
                it.release()
            }
        } catch (e: Exception) {
            NativeLogger.log(this, "Audio secondary cleanup error: alarmId=$activeAlarmId errorType=${e.javaClass.simpleName}")
        }
        val elapsedMs = if (activeSoundStartedAtElapsedMs > 0L) {
            android.os.SystemClock.elapsedRealtime() - activeSoundStartedAtElapsedMs
        } else 0L
        if (player != null || activeSoundStartedAtElapsedMs > 0L) {
            NativeLogger.log(this, "Audio playback stopped: alarmId=$activeAlarmId reason=$reason elapsedMs=$elapsedMs")
        }
        activeAlarmId = -1
        activeAlarmIdSnapshot = -1
        activeSoundStartedAtElapsedMs = 0L
        flipToMuteManager?.stopListening()
        abandonAudioFocus()
        releaseWakeLock()
        audioVolumeManager.restoreState() // Restoration guarantee
        if (notifyQueue) {
            // Real finish (not replace/retry): hand the foreground
            // slot back before the queue SYNC can remove it.
            restoreForegroundAfterSound()
        }
        if (notifyQueue) {
            NotificationQueueManager.onAudioFinished(
                this,
                continueQueue,
                syncPersistentNotification,
            )
        }
    }


    /**
     * Chronological shade ordering: every child used to share sortKey
     * "z_alarm" with no setWhen, so Android ranked by post time and
     * the day read backwards (evening azkar above the wird, duha
     * above shurouq, ruqyah separated from its azkar). The sort key
     * is now the scheduled epoch (zero-padded) plus a same-minute
     * tie-break: pre-prayer before adhan, azkar immediately before
     * its ruqyah, wird before evening azkar, shurouq before duha.
     */
    private fun notificationFamily(alarmId: Int, payload: String): String = when {
        alarmId == 1 -> "azkar_morning"
        alarmId == 3 -> "azkar_evening"
        alarmId == 4 -> "ruqyah_morning"
        alarmId == 5 -> "ruqyah_evening"
        alarmId == 736 -> "shurouq"
        alarmId == 732 -> "duha"
        alarmId in 100..114 -> "adhan_${(alarmId - 100) % 10}"
        alarmId in 3000..3014 -> "pre_adhan_${(alarmId - 3000) % 10}"
        alarmId in 6000..6014 -> "pre_adhan_overlay_${(alarmId - 6000) % 10}"
        alarmId in 5000..5014 -> "iqama_${(alarmId - 5000) % 10}"
        alarmId in 2900..2914 -> "azkar_after_prayer_${(alarmId - 2900) % 10}"
        alarmId in 600..699 || alarmId in 100000..599999 ->
            "wird_" + payload.removePrefix("khatma_").substringBefore("_")
        alarmId == 950 || alarmId in 8000..8999 -> "salawat"
        alarmId in 9000..9199 -> "takbeerat"
        alarmId in 2850..2879 -> "kahf"
        alarmId in 2700..2849 -> "qadaa"
        alarmId in 10000..10011 -> "custom_reminder_$alarmId"
        else -> NotificationLogPolicy.typeFor(alarmId, payload, null)
    }

    private fun chronologicalTieRank(alarmId: Int, payload: String): Int = when {
        alarmId in 3000..3014 || alarmId in 6000..6014 -> 10
        alarmId in 600..699 || alarmId in 100000..599999 -> 19
        alarmId == 1 || alarmId == 3 || alarmId == 736 -> 20
        alarmId == 4 || alarmId == 5 || alarmId == 732 -> 21
        alarmId in 100..114 -> 30
        alarmId in 5000..5014 -> 31
        alarmId in 2900..2914 -> 32
        else -> 50
    }

    /**
     * Yesterday's same-type notification is replaced, not accumulated:
     * rotating IDs (wird day offsets, tomorrow adhan 110-114, after-
     * prayer 2910-2914) meant each day posted under a new ID and the
     * old one stayed in the shade. Cancel active same-family
     * notifications posted before today before posting the new one.
     */
    private fun cancelYesterdaySameFamily(
        notificationManager: NotificationManager,
        alarmId: Int,
        family: String,
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        try {
            val startOfToday = java.util.Calendar.getInstance().apply {
                set(java.util.Calendar.HOUR_OF_DAY, 0)
                set(java.util.Calendar.MINUTE, 0)
                set(java.util.Calendar.SECOND, 0)
                set(java.util.Calendar.MILLISECOND, 0)
            }.timeInMillis
            val cancelled = mutableSetOf<Int>()
            for (sbn in notificationManager.activeNotifications) {
                if (sbn.id == alarmId || sbn.id == 666 || sbn.id == 667 ||
                    sbn.id == 777 || sbn.id == ScreenUnlockService.NOTIFICATION_ID
                ) continue
                val extras = sbn.notification.extras
                val otherFamily = extras?.getString("ibad_family")
                    ?: notificationFamily(sbn.id, "")
                if (otherFamily != family) continue
                val otherEpoch = extras?.getLong("ibad_scheduled_epoch", 0L) ?: 0L
                val postedBeforeToday = sbn.postTime < startOfToday ||
                    (otherEpoch in 1 until startOfToday)
                if (!postedBeforeToday) continue
                try {
                    notificationManager.cancel(sbn.id)
                    cancelled.add(sbn.id)
                } catch (e: Exception) {
                    NativeLogger.log(
                        this,
                        "Notification yesterday-replace cancel failed id=${sbn.id} " +
                            "errorType=${e.javaClass.simpleName}",
                    )
                }
            }
            if (cancelled.isNotEmpty()) {
                NativeLogger.log(
                    this,
                    "Notification cancelled: ids=$cancelled family=$family " +
                        "reason=yesterday_same_type_replaced_by_$alarmId",
                )
            }
        } catch (e: Exception) {
            NativeLogger.log(
                this,
                "Notification yesterday-replace check failed alarmId=$alarmId " +
                    "errorType=${e.javaClass.simpleName}",
            )
        }
    }

    private fun showSoundNotification(
        intent: Intent,
        alarmId: Int,
        isSilent: Boolean = false,
        reason: String = "fired",
    ) {
        val title = intent.getStringExtra("title") ?: "تنبيه"
        val body = intent.getStringExtra("body") ?: ""

        val payload = intent.getStringExtra("target_page") ?: "home"
        val soundName = intent.getStringExtra("sound_name") ?: "default"

        // The single "Notification Fired" line (AlarmReceiver no
        // longer logs a duplicate): payload + sound + reason included.
        val firedAtMs = System.currentTimeMillis()
        NativeLogger.log(
            this,
            "Notification fired: type=${NotificationLogPolicy.typeFor(alarmId, payload, title)} " +
                "alarmId=$alarmId at=${java.time.Instant.ofEpochMilli(firedAtMs)} " +
                "sound=${if (isSilent || soundName == "silent_notif" || soundName == "none") "silent" else soundName} " +
                "silentReason=${if (isSilent) reason else "none"} payload=$payload",
        )
        // Last-sent markers are written only after notify() succeeds
        // below; writing them here made a failed post look delivered.
        val customSoundName = intent.getStringExtra("custom_sound_name")
        val audioPath = intent.getStringExtra("audio_path")

        val stopIntent = Intent(this, NotificationActionReceiver::class.java).apply {
            action = "STOP_SOUND"
            putExtra("notification_id", alarmId)
        }
        val stopPendingIntent = PendingIntent.getBroadcast(this, alarmId + 10000, stopIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

        val fullIntent = Intent(this, MainActivity::class.java).apply {
            putExtra("payload", payload)
            putExtra("from_notification", true)   // ← marks a real notification tap
            putExtra("alarm_id", alarmId)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK
        }
        val fullPendingIntent = PendingIntent.getActivity(this, alarmId, fullIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

        val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val isSilentNotif = isSilent || soundName == "silent_notif" || soundName == "none"
        
        ensureAlertChannels(this)

        val channelId = if (isSilentNotif) SILENT_CHANNEL_ID else SOUND_CHANNEL_ID

        // Channel importance + DND at fire time: a user-lowered channel
        // or an active interruption filter explains a "silent" adhan
        // in the log instead of looking like an app bug.
        try {
            val channel = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                notificationManager.getNotificationChannel(channelId)
            } else {
                null
            }
            val channelImportance = channel?.importance
            val channelHasSound = channel?.sound != null
            val channelShouldVibrate = channel?.shouldVibrate()
            val channelVibrationPatternSize = channel?.vibrationPattern?.size
            val interruptionFilter = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                notificationManager.currentInterruptionFilter
            } else {
                null
            }
            val ringerMode = (getSystemService(Context.AUDIO_SERVICE) as AudioManager).ringerMode
            NativeLogger.log(
                this,
                "Notification channel: alarmId=$alarmId channel=$channelId " +
                    "importance=$channelImportance interruptionFilter=$interruptionFilter " +
                    "ringerMode=$ringerMode channelHasSound=$channelHasSound " +
                    "channelShouldVibrate=$channelShouldVibrate " +
                    "channelVibrationPatternSize=$channelVibrationPatternSize",
            )
        } catch (_: Exception) {
        }

        val isPrayerGroup = alarmId in 100..139 || alarmId in 1000..1014 || alarmId in 3000..3099 || alarmId in 5000..5099 || alarmId == 110 || alarmId in 730..739
        val notifGroup    = if (isPrayerGroup) "PRAYER_GROUP" else "GENERAL_GROUP"
        val summaryTitle  = if (isPrayerGroup) "مواقيت الصلاة" else "تنبيهات عامة"
        val summaryId     = if (isPrayerGroup) 666 else 667

        val deleteIntent = Intent(this, NotificationDismissReceiver::class.java).apply {
            action = "ACTION_NOTIFICATION_DISMISSED"
            putExtra("alarm_id", alarmId)
            putExtra("group_key", notifGroup)
            putExtra("summary_id", summaryId)
        }
        val deletePendingIntent = PendingIntent.getBroadcast(
            this,
            alarmId + 20000,
            deleteIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val scheduledEpoch = intent.getLongExtra("scheduled_epoch", 0L)
            .takeIf { it > 0L }
            ?: getSharedPreferences("AzkarNativePrefs", MODE_PRIVATE)
                .getLong("alarm_${alarmId}_scheduled_epoch", 0L)
                .takeIf { it > 0L }
            ?: firedAtMs
        NativeLogger.logEvent(
            this,
            "notification_fired",
            mapOf(
                "alarmId" to alarmId,
                "type" to NotificationLogPolicy.typeFor(alarmId, payload, title),
                "scheduledEpoch" to scheduledEpoch,
                "firedAt" to firedAtMs,
                "driftMs" to (firedAtMs - scheduledEpoch),
                "late" to (firedAtMs - scheduledEpoch > 5_000L),
                "silent" to isSilentNotif,
                "reason" to reason,
            ),
        )
        val family = notificationFamily(alarmId, payload)
        val sortKey = "%013d_%02d".format(
            scheduledEpoch,
            chronologicalTieRank(alarmId, payload),
        )
        cancelYesterdaySameFamily(notificationManager, alarmId, family)

        val builder = NotificationCompat.Builder(this, channelId)
            .setSmallIcon(smallIconForPayload(payload, alarmId))
            .setColor(NOTIFICATION_GOLD)
            .setContentTitle(title)
            .setContentText(body)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setSilent(true)
            .setOnlyAlertOnce(true)
            .setSound(null)
            .setVibrate(null)
            .setOngoing(false)
            .setAutoCancel(true)
            .setGroup(notifGroup)
            .setGroupAlertBehavior(NotificationCompat.GROUP_ALERT_CHILDREN)
            .setWhen(scheduledEpoch)
            .setShowWhen(true)
            .setSortKey(sortKey)
            .addExtras(
                android.os.Bundle().apply {
                    putString("ibad_family", family)
                    putLong("ibad_scheduled_epoch", scheduledEpoch)
                },
            )
            .addAction(android.R.drawable.ic_media_pause, "إيقاف الصوت", stopPendingIntent)
            .setContentIntent(fullPendingIntent)
            .setDeleteIntent(deletePendingIntent)

        // For Adhans, we can still use full screen intent to show over lock screen
        if (isAdhan(alarmId)) {
            val flutterPrefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val isOverlayEnabled = flutterPrefs.getBoolean("flutter.prayer_focus_enabled", false)
            
            if (!isOverlayEnabled) {
                val powerManager = getSystemService(Context.POWER_SERVICE) as android.os.PowerManager
                val isScreenOn = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.KITKAT_WATCH) {
                    powerManager.isInteractive
                } else {
                    @Suppress("DEPRECATION")
                    powerManager.isScreenOn
                }
                // Never launch the whole app over the keyguard
                // (2026-12-30): a full-screen intent is only attached
                // when no keyguard is showing (no-lock device). With
                // a lock, the adhan sound + notification carry it and
                // صلاتي stays armed for USER_PRESENT (case 33).
                val keyguardManager =
                    getSystemService(Context.KEYGUARD_SERVICE) as? android.app.KeyguardManager
                val keyguardShowing = try {
                    keyguardManager == null ||
                        keyguardManager.inKeyguardRestrictedInputMode() ||
                        keyguardManager.isDeviceLocked ||
                        keyguardManager.isKeyguardLocked
                } catch (_: Exception) { true }
                if (!isScreenOn && keyguardShowing) {
                    NativeLogger.log(
                        this,
                        "FullScreenIntent skipped alarmId=$alarmId reason=keyguard_showing_no_app_over_lock",
                    )
                }
                if (!isScreenOn && !keyguardShowing) {
                    // Full-screen launch is NOT a user tap: it must not
                    // stop the adhan it just started. MainActivity
                    // stops sound on open for payload=prayer unless
                    // stop_sound_on_open=false — the content intent
                    // (real tap) keeps the default, this separate
                    // PendingIntent (distinct request code, extras are
                    // ignored for identity) carries false. This was an
                    // adhan-only silence: iqama/salawat have no
                    // full-screen intent.
                    val fullScreenIntent = Intent(this, MainActivity::class.java).apply {
                        putExtra("payload", payload)
                        putExtra("from_notification", true)
                        putExtra("alarm_id", alarmId)
                        putExtra("stop_sound_on_open", false)
                        flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK
                    }
                    val fullScreenPendingIntent = PendingIntent.getActivity(
                        this,
                        alarmId + 30000,
                        fullScreenIntent,
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                    )
                    val fsiGranted = if (Build.VERSION.SDK_INT >= 34) {
                        (getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager).canUseFullScreenIntent()
                    } else true
                    NativeLogger.log(this, "FullScreenIntent alarmId=$alarmId granted=$fsiGranted sdk=${Build.VERSION.SDK_INT}")
                    builder.setFullScreenIntent(fullScreenPendingIntent, true)
                }
            }
        }

        val bitmap = getLargeIconForPayload(payload, alarmId)
        if (bitmap != null) builder.setLargeIcon(bitmap)

        // Do NOT cancel(alarmId) before re-posting: notify() replaces
        // in place, cancel() can fire the delete intent whose receiver
        // then cancels the fresh notification (appeared, sounded,
        // vanished).
        // --- Notification Limit Guard ---
        // Android limits visible notifications per app. Clean up old ones if limit reached.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val active = notificationManager.activeNotifications
            // Keep persistent (777), unlock host (778) and summaries
            // (666,667). Case 32: adhan notifications (100-114) are
            // exempt too — the guard must never cancel a live adhan
            // (or the FGS host notifications) to make room.
            val dismissable = active.filter {
                it.id != 777 && it.id != ScreenUnlockService.NOTIFICATION_ID &&
                    it.id != 666 && it.id != 667 && !AlarmIdPolicy.isAdhanId(it.id)
            }
            if (dismissable.size >= 20) {
                // Cancel the oldest notifications (sorted by post time).
                // The cancelled IDs are passed as dismissed IDs so the
                // cleanup below cannot see them as still-active children
                // even if the system snapshot lags behind the cancels —
                // without this, cancelling the last child of a group left
                // its summary posted with nothing underneath it (empty
                // prayer/general group stuck in the shade).
                val toCancel = dismissable.sortedBy { it.postTime }.take(dismissable.size - 15)
                // Each cancel is guarded: a single failing cancel must not
                // kill the new notification post below, and only IDs whose
                // cancel actually succeeded are passed as dismissed —
                // a failed cancel leaves the notification active, and
                // passing it as dismissed would hide a live child and
                // could cancel the summary while the group still has
                // notifications.
                val cancelledIds = mutableSetOf<Int>()
                for (entry in toCancel) {
                    try {
                        notificationManager.cancel(entry.id)
                        cancelledIds.add(entry.id)
                    } catch (e: Exception) {
                        NativeLogger.log(this, "PrayerNotificationService: limit guard cancel failed for ${entry.id}; errorType=${e.javaClass.simpleName}")
                    }
                }
                NativeLogger.log(this, "Notification cancelled: ids=$cancelledIds reason=limit_guard count=${cancelledIds.size}")
                NotificationDismissReceiver.cleanupEmptyGroupSummaries(this, cancelledIds)
            }
        }
        val replacedExisting = try {
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                notificationManager.activeNotifications.any { it.id == alarmId }
        } catch (e: Exception) {
            NativeLogger.logFailure(this, "notification_active_check_failed", e, mapOf("alarmId" to alarmId))
            false
        }
        val notificationsEnabled = try {
            notificationManager.areNotificationsEnabled()
        } catch (e: Exception) {
            NativeLogger.logFailure(this, "notification_enabled_check_failed", e, mapOf("alarmId" to alarmId))
            true
        }
        if (!notificationsEnabled) {
            NativeLogger.logEvent(
                this, "notification_suppressed",
                mapOf("alarmId" to alarmId, "type" to NotificationLogPolicy.typeFor(alarmId, payload, title), "reason" to "notifications_disabled", "scheduledEpoch" to scheduledEpoch, "firedAt" to firedAtMs, "driftMs" to (firedAtMs - scheduledEpoch)),
            )
            return
        }
        try {
            notificationManager.notify(alarmId, builder.build())
        } catch (e: Exception) {
            NativeLogger.logFailure(
                this, "notification_post_failed", e,
                mapOf("alarmId" to alarmId, "type" to NotificationLogPolicy.typeFor(alarmId, payload, title), "reason" to reason),
            )
            return
        }
        try {
            getSharedPreferences("AzkarNativePrefs", MODE_PRIVATE).edit()
                .putLong("alarm_${alarmId}_last_sent_ms", firedAtMs)
                .putLong("last_notification_sent_ms", firedAtMs)
                .putString("last_notification_sent_type", NotificationLogPolicy.typeFor(alarmId, payload, title))
                .apply()
        } catch (e: Exception) {
            NativeLogger.logFailure(this, "notification_last_sent_marker_failed", e, mapOf("alarmId" to alarmId))
        }
        NativeLogger.logEvent(
            this, if (replacedExisting) "notification_replaced" else "notification_posted",
            mapOf("alarmId" to alarmId, "type" to NotificationLogPolicy.typeFor(alarmId, payload, title), "scheduledEpoch" to scheduledEpoch, "firedAt" to firedAtMs, "driftMs" to (firedAtMs - scheduledEpoch), "group" to notifGroup, "summaryId" to summaryId, "reason" to reason, "notificationsEnabled" to notificationsEnabled),
        )

        // Group summary only when the group really has 2+ children.
        // With one child (e.g. a single wird notification) the ongoing
        // summary sits beside it and looks like a duplicate.
        val groupChildCount = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                NotificationGroupCleanupPolicy.countChildren(
                    notificationManager.activeNotifications.map {
                        ActiveNotificationGroupEntry(it.id, it.notification.group)
                    },
                ).let { if (isPrayerGroup) it.prayer else it.general }
            } else {
                2
            }
        } catch (_: Exception) {
            2
        }
        if (groupChildCount < 2) {
            try {
                notificationManager.cancel(summaryId)
            } catch (_: Exception) {
            }
            NativeLogger.logEvent(
                this,
                "notification_group_summary_skipped",
                mapOf(
                    "notificationId" to summaryId,
                    "group" to notifGroup,
                    "childCount" to groupChildCount,
                    "reason" to "single_child_no_summary",
                ),
            )
            return
        }

        // Group summary — setOngoing(true) prevents swiping it (which would dismiss ALL notifications)
        // setSilent(true) prevents the summary itself from making noise.
        // Case 6: tapping the summary opens the app (it had no
        // contentIntent, so taps did nothing).
        val summaryIntent = Intent(this, MainActivity::class.java).apply {
            putExtra("payload", "home")
            putExtra("from_notification", true)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK
        }
        val summaryPendingIntent = PendingIntent.getActivity(
            this, summaryId + 40000, summaryIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val groupSummary = NotificationCompat.Builder(this, channelId)
            // Group summaries carry the app-logo silhouette (ic_stat_general).
            .setSmallIcon(R.drawable.ic_stat_general)
            .setColor(NOTIFICATION_GOLD)
            .setContentTitle(summaryTitle)
            .setSubText(summaryTitle)
            .setGroup(notifGroup)
            .setGroupSummary(true)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setSortKey("z_summary")
            // Ongoing + no auto-cancel: summary swipe/tap must not
            // dismiss every child; empty-group cleanup cancels it.
            .setOngoing(true)
            .setAutoCancel(false)
            .setSilent(true)
            .setContentIntent(summaryPendingIntent)
            .setGroupAlertBehavior(NotificationCompat.GROUP_ALERT_CHILDREN)
            .build()
        val summaryReplacedExisting = try {
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                notificationManager.activeNotifications.any { it.id == summaryId }
        } catch (_: Exception) {
            false
        }
        try {
            notificationManager.notify(summaryId, groupSummary)
            NativeLogger.logEvent(
                this,
                if (summaryReplacedExisting) {
                    "notification_group_summary_replaced"
                } else {
                    "notification_group_summary_posted"
                },
                mapOf("notificationId" to summaryId, "group" to notifGroup, "reason" to "replace_or_refresh_summary"),
            )
        } catch (e: Exception) {
            NativeLogger.logFailure(
                this, "notification_group_summary_post_failed", e,
                mapOf("notificationId" to summaryId, "group" to notifGroup),
            )
        }
    }

    /**
     * Small (status-bar) icon per notification type. Android renders the
     * small icon as a monochrome alpha silhouette, so the colourful
     * launcher icon used before showed as an unreadable blob, identical
     * for every type. These are clean vector silhouettes (ic_stat_*).
     * Large notification images: see [getLargeIconForPayload]
     * (prayer images unchanged; gold images for the other types
     * approved 2026-12-17).
     * Alarm-ID ranges mirror the schedulers (NativePrayerScheduler,
     * NativeAzkarScheduler, NotificationService, CustomReminderService).
     */
    private fun smallIconForPayload(payload: String, alarmId: Int): Int = when {
        payload == "sabah" || payload == "morning" || alarmId == 1 ->
            R.drawable.ic_stat_sabah
        payload == "masaa" || payload == "night" || alarmId == 3 ->
            R.drawable.ic_stat_masaa
        payload == "ruqyah" || alarmId == 4 || alarmId == 5 ->
            R.drawable.ic_stat_ruqyah
        // Before the generic payload.contains("prayer") branch below:
        // "azkar_after_prayer" contains "prayer".
        payload == "azkar_after_prayer" ||
            alarmId in 2900..2904 || alarmId in 2910..2914 ->
            R.drawable.ic_stat_azkar_after_prayer
        // Takbeerat before salawat: 9000..9199 sits inside the wide
        // 8000..9500 range the large-icon mapping uses for salawat.
        alarmId in 9000..9199 -> R.drawable.ic_stat_takbeerat
        payload == "salawat" || alarmId == 950 || alarmId in 8000..8999 ->
            R.drawable.ic_stat_salawat
        payload == "kahf" || alarmId in 2850..2879 ->
            R.drawable.ic_stat_kahf
        payload == "qadaa" || alarmId in 2700..2849 ->
            R.drawable.ic_stat_qadaa
        payload == "custom_reminder" || alarmId in 10000..10011 ->
            R.drawable.ic_stat_custom
        payload.contains("fasting") || alarmId in 400..429 ||
            alarmId in 720..729 || alarmId in 2400..2549 ->
            R.drawable.ic_stat_fasting
        payload.contains("khatma") || payload.contains("wird") ||
            alarmId in 600..699 || alarmId in 100000..599999 ->
            R.drawable.ic_stat_wird
        alarmId == 736 -> R.drawable.ic_stat_shurouq
        alarmId == 732 -> R.drawable.ic_stat_duha
        alarmId in 2550..2699 -> R.drawable.ic_stat_qiyam
        // Eid prayer alerts (Fitr 2100+i, Adha 2150+i).
        alarmId in 2100..2199 -> R.drawable.ic_stat_occasions
        // Pre-prayer (3000+i) and pre-adhan reminder (6000+i), plus the
        // Jumuah-approaching reminder (2300+i).
        alarmId in 3000..3014 || alarmId in 6000..6014 ||
            alarmId in 2300..2329 ->
            R.drawable.ic_stat_prayer_before
        alarmId in 5000..5014 -> R.drawable.ic_stat_iqama
        payload.contains("prayer") || payload == "jumuah" ||
            isAdhan(alarmId) || alarmId in 100..114 ->
            R.drawable.ic_stat_prayer
        else -> R.drawable.ic_stat_general
    }

    private fun getLargeIconForPayload(payload: String, alarmId: Int): android.graphics.Bitmap? {
        val resName = when {
            payload == "sabah" || payload == "morning" -> "ic_sabah"
            payload == "masaa" || payload == "night" -> "ic_masaa"
            // Gold v2 image; before payload.contains("prayer") below.
            payload == "azkar_after_prayer" ||
                alarmId in 2900..2904 || alarmId in 2910..2914 ->
                "ic_azkar_after_prayer"
            // Gold large images approved 2026-12-17 for the types that
            // used to fall back to the generic logo. ID ranges mirror
            // smallIconForPayload / the schedulers. Takbeerat must stay
            // before the wide salawat range below (9000..9199 inside
            // 8000..9500).
            payload == "ruqyah" || alarmId == 4 || alarmId == 5 -> "ic_ruqyah"
            alarmId in 9000..9199 -> "ic_takbeerat"
            payload == "qadaa" || alarmId in 2700..2849 -> "ic_qadaa"
            payload == "custom_reminder" || alarmId in 10000..10011 ->
                "ic_custom_reminder"
            alarmId == 736 -> "ic_shurouq"
            alarmId == 732 -> "ic_duha"
            alarmId in 2550..2699 -> "ic_qiyam"
            // FCM foreground announcements (showImmediateNotification
            // reserved range); specific payloads above still win.
            alarmId in 700000..799999 -> "ic_fcm"
            payload.contains("fasting") || alarmId in 720..729 -> "ic_fasting"
            payload.contains("khatma") || payload.contains("wird") -> "ic_wird"
            payload == "salawat" || alarmId in 8000..9500 -> "ic_salawat"
            payload == "kahf" || alarmId in 705..719 -> "ic_jumuah" // General Jumuah stuff (not the prayer itself)
            
            payload.contains("prayer") || payload == "jumuah" || isAdhan(alarmId) -> {
                val baseId = if (alarmId in 100..104) alarmId - 100 
                             else if (alarmId in 3000..3004) alarmId - 3000 
                             else if (alarmId in 5000..5004) alarmId - 5000 
                             else if (alarmId in 6000..6004) alarmId - 6000 
                             else if (alarmId == 110) 0 else -1
                
                when (baseId) {
                    0 -> "ic_fajr"
                    1 -> {
                        val calendar = java.util.Calendar.getInstance()
                        if (calendar.get(java.util.Calendar.DAY_OF_WEEK) == java.util.Calendar.FRIDAY) "ic_jumuah_prayer" else "ic_dhuhr"
                    }
                    2 -> "ic_asr"
                    3 -> "ic_maghrib"
                    4 -> "ic_isha"
                    else -> if (payload == "jumuah") "ic_jumuah" else "logo"
                }
            }
            else -> "logo"
        }
        if (resName != null) {
            try {
                val resId = resources.getIdentifier(resName, "drawable", packageName)
                if (resId != 0) return BitmapDecode.decodeResourceFullQuality(resources, resId)
            } catch (e: Exception) { }
        }
        return null
    }

    private fun isPersistentNotificationEnabled(): Boolean {
        // Flutter writes to FlutterSharedPreferences with "flutter." prefix
        val flutterPrefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        return flutterPrefs.getBoolean("flutter.persistent_notification_enabled", true)
    }

    private fun handleUpdateIntent(intent: Intent) {
        if (!isPersistentNotificationEnabled()) return
        val fajr = intent.getStringExtra("fajr") ?: "--:--"
        val dhuhr = intent.getStringExtra("dhuhr") ?: "--:--"
        val asr = intent.getStringExtra("asr") ?: "--:--"
        val maghrib = intent.getStringExtra("maghrib") ?: "--:--"
        val isha = intent.getStringExtra("isha") ?: "--:--"
        val nextName = intent.getStringExtra("nextName") ?: "انتظر"
        val countdown = intent.getStringExtra("countdown") ?: ""
        val hijri = intent.getStringExtra("hijri") ?: ""
        val currentPrayerIndex = intent.getIntExtra("prayerIndex", -1)
        val nextPrayerEpoch = intent.getLongExtra("next_prayer_time_epoch", 0L)
        val isCountUp = intent.getBooleanExtra("isCountUp", false)

        val prefs = getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)
        prefs.edit().apply {
            putString("fajr", fajr); putString("dhuhr", dhuhr); putString("asr", asr); putString("maghrib", maghrib); putString("isha", isha)
            putString("nextName", nextName); putString("hijri", hijri); putInt("prayerIndex", currentPrayerIndex)
            putLong("next_prayer_time_epoch", nextPrayerEpoch); putBoolean("is_count_up", isCountUp)
            apply()
        }

        val notification = buildPersistentNotification(fajr, dhuhr, asr, maghrib, isha, nextName, countdown, hijri, currentPrayerIndex, nextPrayerEpoch, isCountUp)
        val generation = syncGeneration.get()
        refreshHandler.post {
            if (generation != syncGeneration.get() || !isPersistentNotificationEnabled()) {
                NativeLogger.logEvent(
                    this,
                    "persistent_bar_update_skipped",
                    mapOf(
                        "reason" to if (generation != syncGeneration.get()) {
                            "stale_generation"
                        } else {
                            "persistent_bar_disabled"
                        },
                        "generation" to generation,
                    ),
                )
                return@post
            }
            if (startForegroundSafe(777, notification)) {
                scheduleNextUpdate(currentPrayerIndex, nextPrayerEpoch, isCountUp)
            }
            updateAllWidgets()
        }
    }

    private fun syncFromSharedPrefs(startId: Int = -1, expectedGeneration: Long = syncGeneration.get()) {
        if (expectedGeneration != syncGeneration.get()) {
            NativeLogger.logEvent(
                this,
                "persistent_bar_sync_skipped",
                mapOf("reason" to "stale_generation", "generation" to expectedGeneration),
            )
            return
        }
        if (!isPersistentNotificationEnabled()) {
            NativeLogger.logEvent(
                this,
                "persistent_bar_sync_skipped",
                mapOf("reason" to "persistent_bar_disabled"),
            )
            return
        }

        val now = System.currentTimeMillis()
        val prefs = getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)

        // ── تحقق من أن البيانات المخزنة هي لليوم الحالي فعلاً ──────────────
        // إذا كان الـ fajr_epoch من أمس أو قديم → نحسب من النيتيف مباشرةً
        val storedFajr = PrayerDataPatcher.getSafeLong(prefs, "fajr_epoch", 0L)
        val todayStart = run {
            val c = java.util.Calendar.getInstance()
            c.set(java.util.Calendar.HOUR_OF_DAY, 0); c.set(java.util.Calendar.MINUTE, 0)
            c.set(java.util.Calendar.SECOND, 0); c.set(java.util.Calendar.MILLISECOND, 0)
            c.timeInMillis
        }
        val todayEnd = todayStart + 24 * 3600 * 1000L
        // الـ fajr صالح لو كان في نطاق اليوم (بين منتصف الليل ونهايته)
        val storedFajrIsToday = storedFajr in todayStart..todayEnd

        NativeLogger.log(this, "syncFromSharedPrefs: storedFajr=$storedFajr isToday=$storedFajrIsToday now=$now")

        // ── جلب أوقات الصلاة: نُفضّل الحساب المحلي دائماً للدقة ────────────
        var fajr = if (storedFajrIsToday) storedFajr else 0L

        val nativeTimes = NativePrayerManager.calculatePrayerTimes(this)
        if (nativeTimes != null) {
            // استخدم الحساب المحلي كمصدر أساسي دائماً (أحدث وأدق)
            fajr    = nativeTimes.fajr.time
            NativeLogger.log(this, "syncFromSharedPrefs: using native times fajr=${nativeTimes.fajr}")
        } else if (fajr <= 0L) {
            NativeLogger.logEvent(
                this,
                "persistent_bar_sync_skipped",
                mapOf("reason" to "native_calc_failed_no_stored_epoch_placeholder_kept"),
            )
            refreshHandler.postDelayed({ enqueueSync() }, 60_000L)
            return
        }

        // إذا نجح الحساب المحلي استخدمه، وإلا استخدم المخزون (لو صالح)
        var dhuhr   = if (nativeTimes != null) nativeTimes.dhuhr.time   else PrayerDataPatcher.getSafeLong(prefs, "dhuhr_epoch", 0L)
        var asr     = if (nativeTimes != null) nativeTimes.asr.time     else PrayerDataPatcher.getSafeLong(prefs, "asr_epoch", 0L)
        var maghrib = if (nativeTimes != null) nativeTimes.maghrib.time else PrayerDataPatcher.getSafeLong(prefs, "maghrib_epoch", 0L)
        var isha    = if (nativeTimes != null) nativeTimes.isha.time    else PrayerDataPatcher.getSafeLong(prefs, "isha_epoch", 0L)

        val cal = java.util.Calendar.getInstance()
        cal.add(java.util.Calendar.DAY_OF_YEAR, 1)
        val tomorrow = NativePrayerManager.calculatePrayerTimes(this, cal.time)
        val nextFajr = tomorrow?.fajr?.time ?: (isha + 8 * 3600 * 1000L)

        // Calculate Expiry/Switch Thresholds
        val fajrThreshold = fajr + (60 * 60 * 1000L)
        val dhuhrThreshold = dhuhr + (45 * 60 * 1000L)
        val asrThreshold = asr + (45 * 60 * 1000L)
        val maghribThreshold = maghrib + ((isha - maghrib) / 2)
        val ishaThreshold = isha + (60 * 60 * 1000L)

        var targetName = ""
        var targetEpoch = 0L
        var activeIndex = 0

        val cal2 = java.util.Calendar.getInstance()
        cal2.timeInMillis = now
        val isFriday = cal2.get(java.util.Calendar.DAY_OF_WEEK) == java.util.Calendar.FRIDAY
        val dhuhrName = if (isFriday) "الجمعة" else "الظهر"

        when {
            now < fajrThreshold -> {
                targetName = "الفجر"; targetEpoch = fajr; activeIndex = 0
            }
            now < dhuhrThreshold -> {
                targetName = dhuhrName; targetEpoch = dhuhr; activeIndex = 1
            }
            now < asrThreshold -> {
                targetName = "العصر"; targetEpoch = asr; activeIndex = 2
            }
            now < maghribThreshold -> {
                targetName = "المغرب"; targetEpoch = maghrib; activeIndex = 3
            }
            now < ishaThreshold -> {
                targetName = "العشاء"; targetEpoch = isha; activeIndex = 4
            }
            else -> {
                targetName = "الفجر"; targetEpoch = nextFajr; activeIndex = 0
            }
        }

        val isCountingUp = now >= targetEpoch
        val statusName = if (isCountingUp) "مضى على $targetName" else "متبقي على $targetName"
        
        val hijriStr = NativePrayerManager.getHijriDate(this)
        val flutterPrefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val is24H = flutterPrefs.getBoolean("flutter.is_24_hour", false)
        val fmt = java.text.SimpleDateFormat(if (is24H) "HH:mm" else "hh:mm a", java.util.Locale(if (is24H) "en" else "ar"))

        NativeLogger.log(this, "syncFromSharedPrefs: hijri=$hijriStr next=$targetName epoch=$targetEpoch countUp=$isCountingUp")
        if (expectedGeneration != syncGeneration.get()) {
            NativeLogger.logEvent(
                this,
                "persistent_bar_sync_skipped",
                mapOf("reason" to "stale_generation_before_post", "generation" to expectedGeneration),
            )
            return
        }
        val notification = buildPersistentNotification(
            fmt.format(java.util.Date(fajr)),
            fmt.format(java.util.Date(dhuhr)),
            fmt.format(java.util.Date(asr)),
            fmt.format(java.util.Date(maghrib)),
            fmt.format(java.util.Date(isha)),
            statusName, "", hijriStr, activeIndex, targetEpoch, isCountingUp
        )
        
        refreshHandler.post {
            if (expectedGeneration != syncGeneration.get() || !isPersistentNotificationEnabled()) return@post
            startForegroundSafe(777, notification)
            scheduleNextUpdate(activeIndex, targetEpoch, isCountingUp)
            updateAllWidgets()
        }
    }

    private fun updateAllWidgets() {
        val providers = arrayOf(PrayerWidgetProvider::class.java, PrayerWidgetLargeProvider::class.java, PrayerWidgetWideProvider::class.java, TasbihWidgetProvider::class.java, DhikrWidgetProvider::class.java)
        for (provider in providers) {
            val intent = Intent(this, provider).apply { action = android.appwidget.AppWidgetManager.ACTION_APPWIDGET_UPDATE }
            val ids = android.appwidget.AppWidgetManager.getInstance(this).getAppWidgetIds(android.content.ComponentName(this, provider))
            if (ids.isNotEmpty()) {
                intent.putExtra(android.appwidget.AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
                sendBroadcast(intent)
            }
        }
    }

    private fun scheduleNextUpdate(currentIndex: Int, targetEpoch: Long, isCountUp: Boolean) {
        val now = System.currentTimeMillis()
        var delay = 0L
        
        if (isCountUp) {
            val window = when (currentIndex) {
                3 -> {
                    val prefs = getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)
                    val maghrib = PrayerDataPatcher.getSafeLong(prefs, "maghrib_epoch", targetEpoch)
                    val isha = PrayerDataPatcher.getSafeLong(prefs, "isha_epoch", maghrib + 90 * 60 * 1000L)
                    (isha - maghrib) / 2
                }
                1, 2 -> 45 * 60 * 1000L
                else -> 60 * 60 * 1000L
            }
            delay = (targetEpoch + window) - now
        } else {
            delay = targetEpoch - now
        }

        if (delay <= 0) {
            NativeLogger.logEvent(
                this,
                "alarm_schedule_skipped",
                mapOf(
                    "alarmId" to 9995,
                    "type" to "persistent_bar_refresh",
                    "reason" to "non_positive_delay",
                    "delayMs" to delay,
                    "targetEpoch" to targetEpoch,
                ),
            )
        }
        if (delay > 0) {
            val triggerAt = now + delay + 1000
            val previousTriggerAt = lastPersistentRefreshEpochMs
            val intent = Intent(this, PrayerNotificationService::class.java).apply {
                action = "SYNC"
                putExtra("scheduled_epoch", triggerAt)
            }
            val pi = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                PendingIntent.getForegroundService(this, 9995, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            } else {
                @Suppress("DEPRECATION")
                PendingIntent.getService(this, 9995, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            }
            try {
                val outcome = ExactAlarmScheduler.schedule(
                    this, triggerAt, pi, alarmClock = false,
                )
                lastPersistentRefreshEpochMs = triggerAt
                NativeLogger.logEvent(
                    this,
                    if (previousTriggerAt > 0L) "alarm_replaced" else "alarm_scheduled",
                    mapOf(
                        "alarmId" to 9995,
                        "type" to "persistent_bar_refresh",
                        "nextEpoch" to triggerAt,
                        "previousNextEpoch" to previousTriggerAt,
                        "exact" to outcome.exact,
                        "method" to outcome.method,
                        "reason" to (outcome.reason ?: "persistent_bar_refresh"),
                    ),
                )
            } catch (e: Exception) {
                NativeLogger.logFailure(
                    this,
                    "alarm_schedule_failed",
                    e,
                    mapOf(
                        "alarmId" to 9995,
                        "type" to "persistent_bar_refresh",
                        "nextEpoch" to triggerAt,
                        "reason" to "persistent_bar_refresh",
                    ),
                )
            }
        }
    }

    private fun enqueueSync(startId: Int = -1) {
        val generation = syncGeneration.get()
        try {
            syncExecutor.execute {
                if (generation != syncGeneration.get()) {
                    NativeLogger.logEvent(
                        this,
                        "persistent_bar_sync_skipped",
                        mapOf("reason" to "stale_generation_queued", "generation" to generation),
                    )
                    return@execute
                }
                try { syncFromSharedPrefs(startId, generation) }
                catch (e: Exception) {
                    NativeLogger.logFailure(this, "persistent_bar_sync_failed", e)
                }
            }
        } catch (e: java.util.concurrent.RejectedExecutionException) {
            NativeLogger.logFailure(
                this,
                "persistent_bar_sync_skipped",
                e,
                mapOf("reason" to "executor_rejected", "generation" to generation),
            )
        }
    }

    private fun cancelNextUpdateAlarm(reason: String = "persistent_bar_stopped") {
        try {
            val intent = Intent(this, PrayerNotificationService::class.java).apply { action = "SYNC" }
            val pi = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
                PendingIntent.getForegroundService(this, 9995, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            else {
                @Suppress("DEPRECATION")
                PendingIntent.getService(this, 9995, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            }
            (getSystemService(Context.ALARM_SERVICE) as android.app.AlarmManager).cancel(pi)
            pi.cancel()
            NativeLogger.logEvent(
                this,
                "alarm_cancelled",
                mapOf(
                    "alarmId" to 9995,
                    "type" to "persistent_bar_refresh",
                    "reason" to reason,
                ),
            )
        } catch (e: Exception) {
            NativeLogger.logFailure(
                this,
                "alarm_cancel_failed",
                e,
                mapOf("alarmId" to 9995, "type" to "persistent_bar_refresh"),
            )
        }
    }

    private fun buildPersistentNotification(fajr: String, dhuhr: String, asr: String, maghrib: String, isha: String, nextName: String, countdown: String, hijri: String, activeIndex: Int, nextPrayerEpoch: Long, isCountUp: Boolean): Notification {
        val channelId = "persistent_prayer_v23"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            try {
                nm.deleteNotificationChannel("persistent_prayer_v20")
                nm.deleteNotificationChannel("persistent_prayer_v21")
                nm.deleteNotificationChannel("persistent_prayer_v22")
                nm.deleteNotificationChannel("persistent_prayer_v19")
                nm.deleteNotificationChannel("persistent_prayer_v18")
            } catch (_: Exception) {}
            val channel = NotificationChannel(channelId, "شريط وقت الصلاة", NotificationManager.IMPORTANCE_MAX)
            channel.setShowBadge(false)
            channel.setSound(null, null)
            channel.enableVibration(false)
            nm.createNotificationChannel(channel)
        }
        val collapsedView = RemoteViews(packageName, R.layout.notification_collapsed)
        collapsedView.setTextViewText(R.id.tv_next_prayer_name, toArabicDigits(nextName))
        collapsedView.setTextViewText(R.id.tv_hijri_date, toArabicDigits(hijri))
        val expandedView = RemoteViews(packageName, R.layout.custom_notification)
        fun setTime(timeStr: String, timeId: Int, ampmId: Int) {
            val parts = timeStr.trim().split(" ")
            expandedView.setTextViewText(timeId, toArabicDigits(parts.getOrNull(0) ?: timeStr))
            // Normalise the marker to a single م/ص: locale formats can
            // yield AM/PM or a full word, which read as a changed
            // letter in the cell (Yousef 2026-12-19). 24h = no marker.
            val rawMarker = parts.drop(1).joinToString(" ")
            val marker = when {
                rawMarker.isEmpty() -> ""
                rawMarker.contains("م") || rawMarker.equals("PM", true) -> "م"
                rawMarker.contains("ص") || rawMarker.equals("AM", true) -> "ص"
                else -> rawMarker
            }
            expandedView.setTextViewText(ampmId, marker)
        }
        setTime(fajr, R.id.tv_fajr_time, R.id.tv_fajr_am_pm); setTime(dhuhr, R.id.tv_dhuhr_time, R.id.tv_dhuhr_am_pm)
        setTime(asr, R.id.tv_asr_time, R.id.tv_asr_am_pm); setTime(maghrib, R.id.tv_maghrib_time, R.id.tv_maghrib_am_pm)
        setTime(isha, R.id.tv_isha_time, R.id.tv_isha_am_pm)
        expandedView.setTextViewText(R.id.tv_next_prayer_name, toArabicDigits(nextName))
        expandedView.setTextViewText(R.id.tv_hijri_date, toArabicDigits(hijri))
        val differenceMs = nextPrayerEpoch - System.currentTimeMillis()
        val baseTime = android.os.SystemClock.elapsedRealtime() + differenceMs
        val formatStr = if (isCountUp) "+%s" else "-%s"
        collapsedView.setChronometer(R.id.tv_next_prayer_countdown, baseTime, formatStr, true)
        expandedView.setChronometer(R.id.tv_next_prayer_countdown, baseTime, formatStr, true)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            collapsedView.setChronometerCountDown(R.id.tv_next_prayer_countdown, !isCountUp)
            expandedView.setChronometerCountDown(R.id.tv_next_prayer_countdown, !isCountUp)
        }
        // Bar colours (Yousef, 2026-12-17): bright metallic gold accent,
        // cream primary text, brighter gold secondary — on the
        // pure-black drawable background. No grey/orange/dark-brown.
        // Distinction (Yousef 2026-12-19: same colour + gold frame was
        // NOT clear): CURRENT prayer (count-up) = FILLED metallic gold
        // cell + dark bold text; NEXT prayer = secondary glow + frame
        // + brightest gold text; the rest cream on black.
        // Light/dark follows the app theme (Yousef 2026-12-20).
        val darkMode = NativeThemeMode.isDark(this)
        val accent = NativeThemeMode.accentText(darkMode)
        val activeGold = NativeThemeMode.nextNameText(darkMode)
        val cream = NativeThemeMode.primaryText(darkMode)
        val mutedGold = NativeThemeMode.mutedText(darkMode)
        val rootBg = if (darkMode) R.drawable.bg_notification_rounded
            else R.drawable.bg_notification_rounded_light
        collapsedView.setInt(R.id.root_collapsed, "setBackgroundResource", rootBg)
        expandedView.setInt(R.id.root_expanded, "setBackgroundResource", rootBg)
        if (!darkMode) expandedView.setInt(R.id.layout_prayer_table, "setBackgroundResource", R.drawable.notification_table_bg_light)
        val dark = Color.parseColor("#201500")
        val tIds = intArrayOf(R.id.tv_fajr_time, R.id.tv_dhuhr_time, R.id.tv_asr_time, R.id.tv_maghrib_time, R.id.tv_isha_time)
        val aIds = intArrayOf(R.id.tv_fajr_am_pm, R.id.tv_dhuhr_am_pm, R.id.tv_asr_am_pm, R.id.tv_maghrib_am_pm, R.id.tv_isha_am_pm)
        val lIds = intArrayOf(R.id.tv_fajr_label, R.id.tv_dhuhr_label, R.id.tv_asr_label, R.id.tv_maghrib_label, R.id.tv_isha_label)
        val cellIds = intArrayOf(R.id.layout_fajr, R.id.layout_dhuhr, R.id.layout_asr, R.id.layout_maghrib, R.id.layout_isha)
        for (i in 0..4) {
            val active = i == activeIndex
            when {
                active && isCountUp -> {
                    expandedView.setTextColor(tIds[i], dark)
                    expandedView.setTextColor(lIds[i], dark)
                    expandedView.setTextColor(aIds[i], dark)
                    expandedView.setInt(cellIds[i], "setBackgroundResource", R.drawable.notification_cell_active)
                }
                active -> {
                    expandedView.setTextColor(tIds[i], activeGold)
                    expandedView.setTextColor(lIds[i], activeGold)
                    expandedView.setTextColor(aIds[i], activeGold)
                    expandedView.setInt(cellIds[i], "setBackgroundResource", NativeThemeMode.nextNotificationCellDrawable(darkMode))
                }
                else -> {
                    expandedView.setTextColor(tIds[i], cream)
                    expandedView.setTextColor(lIds[i], cream)
                    expandedView.setTextColor(aIds[i], cream)
                    expandedView.setInt(cellIds[i], "setBackgroundResource", 0)
                }
            }
        }
        for (view in listOf(collapsedView, expandedView)) {
            view.setTextColor(R.id.tv_next_prayer_name, cream)
            view.setTextColor(R.id.tv_next_prayer_countdown, accent)
            view.setTextColor(R.id.tv_hijri_date, mutedGold)
        }
        val intent = Intent(this, MainActivity::class.java).apply {
            putExtra("payload", "prayer")
            // Warm tap on an existing Activity still opens prayer times via
            // onNewIntent. If Recents removal destroyed that Activity while
            // this service kept the process alive, the fresh launch is an
            // app reopen and must land on Home instead of the stale page.
            putExtra(RecentsHomeResetPolicy.EXTRA_FRESH_LAUNCH_HOME, true)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK
        }
        val pi = PendingIntent.getActivity(this, 9107, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        
        collapsedView.setOnClickPendingIntent(R.id.root_collapsed, pi)
        expandedView.setOnClickPendingIntent(R.id.root_expanded, pi)

        return NotificationCompat.Builder(this, channelId)
            // Coloured gold logo as the small icon (Yousef 2026-12-20:
            // built it, still white). The alpha silhouette +
            // setColorized(true) recipe was ignored by Samsung One UI
            // on his device, so the persistent bar goes back to the
            // exact pre-a5950241 resource that DID show gold there:
            // the full-colour transparent hollow gold launcher PNG,
            // which One UI vivid-icon rendering displays in colour in
            // the collapsed status bar. setColor is the theme background
            // (see below), not gold. Other notification types keep their
            // direction-A silhouettes with the gold tint.
            .setSmallIcon(R.mipmap.launcher_icon)
            // Surround follows the theme background, NOT gold (Yousef
            // 2026-12-20 screenshot: ugly gold surround around the bar).
            // Android 12+ FGS notifications derive the decorated
            // surround colour from setColor, so gold here painted the
            // whole area around the card gold and hid the inner glow.
            // Black in dark / white in light blends with the shade;
            // only the card's own metallic-gold frame line and inner
            // illumination (bg_notification_rounded[_light]) show.
            // The small icon stays the coloured gold logo PNG itself.
            .setColor(if (darkMode) Color.BLACK else Color.WHITE)
            // Restore the outer surround itself, recoloured to the
            // theme background (not deleted, not gold): colorized
            // paints the decorated area black in dark / white in light.
            .setColorized(true)
            .setCustomContentView(collapsedView)
            .setCustomBigContentView(expandedView)
            .setStyle(NotificationCompat.DecoratedCustomViewStyle())
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setSound(null)
            .setVibrate(null)
            .setOnlyAlertOnce(true)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setSortKey("0000_top")
            .setWhen(0)
            .setShowWhen(false)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setContentIntent(pi)
            .build()
    }

    private fun toArabicDigits(input: String): String {
        val eng = arrayOf("0","1","2","3","4","5","6","7","8","9")
        val ara = arrayOf("٠","١","٢","٣","٤","٥","٦","٧","٨","٩")
        var res = input
        for (i in eng.indices) res = res.replace(eng[i], ara[i])
        return res
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // Recents swipe: remember to reset only the UI navigation on the
        // next fresh Activity. Deliberately do not stopSelf(), stop the
        // foreground bar, cancel alarms, or touch any background work.
        // Sound instance: a Recents swipe must never stop the adhan.
        if (!isSoundService) {
            MainActivity.markTaskRemovedForHomeReset(this)
        }
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        NativeLogger.logEvent(
            this,
            if (isSoundService) "adhan_sound_service_destroyed"
            else "persistent_service_destroyed",
            mapOf("battery" to BatteryInfo.summary(this).removePrefix("Battery: ")),
        )
        if (isSoundService) soundInstanceRunning = false else barInstanceRunning = false
        syncGeneration.incrementAndGet()
        syncExecutor.shutdownNow()
        // Case 36: only the bar instance owns the next-update alarm
        // and the refresh tick; the sound instance dying must not
        // cancel the bar's schedule. Only the sound instance owns a
        // player; the bar dying must not stop the adhan.
        if (!isSoundService) {
            cancelNextUpdateAlarm()
            refreshHandler.removeCallbacks(refreshRunnable)
        } else {
            stopAudio(
                reason = "service_destroyed",
                continueQueue = false,
                syncPersistentNotification = false,
            )
            audioVolumeManager.restoreState() // Safety guarantee
        }
        super.onDestroy()
    }
    override fun onBind(intent: Intent?): IBinder? = null

    companion object {
        /**
         * Metallic-gold notification accent (Yousef 2026-12-19: the small
         * logo icon gold, not white). setColor tints the small icon and
         * app name in the notification shade header. The persistent bar's collapsed glyph is the
         * coloured gold launcher PNG itself (setColorized was ignored
         * by Samsung One UI on device, 2026-12-20); general/group
         * silhouettes stay system-tinted monochrome in the status bar.
         *
         * Gold audit 2026-12-20 — every builder carries setColor with
         * this value: the FGS promotion placeholder, the main
         * prayer/general/fasting/occasions builder, the group summary
         * and the persistent bar (all here), HijriSyncWorker's sync
         * notification, the Drive-sync Flutter notification
         * (backup_service.dart, literal 0xFFC9A84C) and background FCM
         * (manifest default_notification_color -> @color/notification_gold).
         * setColorized(true) was tried on the persistent bar and Samsung
         * One UI ignored it (white glyph on device), so it was removed
         * in favour of the coloured launcher PNG small icon; the
         * adhan FGS placeholder/main builder have no custom view, so
         * colorizing them would turn the entire shade card gold (and
         * the placeholder is immediately re-posted non-colorized under
         * the same ID), while ordinary general/group/hijri/backup
         * notifications would have the coloring ignored. Their gold
         * therefore shows in the shade header, and the status-bar
         * glyph remains system monochrome — a system limit, not a
         * missing tint.
         */
        // v15/v2 (Yousef 2026-12-31: harsh vibration on every
        // notification and the sound twice). The old v14/v1
        // channels already exist on his phone, and Android never
        // changes an existing channel's sound/vibration in place,
        // so the system alert (default sound + harsh vibration)
        // fired on the foreground post AND the full re-post,
        // beside the MediaPlayer sound. New ids start clean:
        // no channel sound, no channel vibration; the only sound
        // is the player's, the only vibration the gentle pulse.
        const val SOUND_CHANNEL_ID = "prayer_sound_channel_v15"
        const val SILENT_CHANNEL_ID = "prayer_silent_channel_v2"

        fun ensureAlertChannels(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val notificationManager = context.getSystemService(
                Context.NOTIFICATION_SERVICE,
            ) as NotificationManager
            notificationManager.createNotificationChannelGroup(
                NotificationChannelGroup("prayer_group", "إشعارات الصلاة"),
            )
            notificationManager.createNotificationChannelGroup(
                NotificationChannelGroup("general_group", "إشعارات عامة"),
            )
            try {
                notificationManager.deleteNotificationChannel("prayer_sound_channel_v12")
                notificationManager.deleteNotificationChannel("prayer_sound_channel_v13")
                notificationManager.deleteNotificationChannel("prayer_sound_channel_v14")
                notificationManager.deleteNotificationChannel("prayer_silent_channel_v1")
            } catch (_: Exception) {}
            notificationManager.createNotificationChannel(
                NotificationChannel(
                    SOUND_CHANNEL_ID, "صوت الأذان والتنبيهات",
                    NotificationManager.IMPORTANCE_HIGH,
                ).apply {
                    setSound(null, null)
                    enableVibration(false)
                    group = "prayer_group"
                },
            )
            notificationManager.createNotificationChannel(
                NotificationChannel(
                    SILENT_CHANNEL_ID, "إشعارات صامتة",
                    NotificationManager.IMPORTANCE_DEFAULT,
                ).apply {
                    setSound(null, null)
                    enableVibration(false)
                    group = "general_group"
                },
            )
        }

        const val NOTIFICATION_GOLD: Int = 0xFFC9A84C.toInt()

        /**
         * Alarm ID whose sound is currently playing, or -1. Read by
         * NotificationDismissReceiver so dismissing an unrelated
         * notification never stops the adhan (rule 43).
         */
        @Volatile var activeAlarmIdSnapshot: Int = -1

        /** Case 35/36 stop gate: which instances are alive, so a
         *  STOP is only sent to a running service (never creating
         *  one just to stop it, never stopService-ing a pending
         *  foreground start). */
        @Volatile var barInstanceRunning: Boolean = false
        @Volatile var soundInstanceRunning: Boolean = false

        /**
         * Flutter's shared_preferences plugin stores doubles on Android as raw Long bits
         * (Double.doubleToRawLongBits). However, some plugin versions or manual saves
         * may store them as Float or even String. This helper tries all formats.
         */
        fun readFlutterDouble(prefs: android.content.SharedPreferences, key: String, default: Double): Double {
            return try {
                val raw = prefs.all[key]
                when (raw) {
                    is Long   -> java.lang.Double.longBitsToDouble(raw)
                    is Float  -> raw.toDouble()
                    is Double -> raw
                    is Int    -> raw.toDouble()
                    is String -> raw.toDoubleOrNull() ?: default
                    null      -> default
                    else      -> default
                }
            } catch (e: Exception) {
                default
            }
        }
    }
}
