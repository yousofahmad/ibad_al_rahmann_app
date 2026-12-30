package app.ibad_al_rahmann

import android.app.KeyguardManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.SoundPool
import android.net.Uri
import android.os.Handler
import android.os.Looper
import java.io.File

/**
 * ScreenUnlockReceiver — يستمع لحدث فتح الشاشة (ACTION_USER_PRESENT)
 * ويشغل صوت الصلاة على النبي ﷺ فوراً بـ 0ms delay عبر SoundPool مع Debounce مانع للتكرار.
 */
class ScreenUnlockReceiver : BroadcastReceiver() {

    companion object {
        private var activeStreamId: Int = 0
        private val handler = Handler(Looper.getMainLooper())
        private var soundPool: SoundPool? = null
        private val soundMap = HashMap<String, Int>()
        private var isSoundPoolReady = false
        private var lastPlayTime: Long = 0L

        /** Last unlock-overlay handling, dedupes the two dynamic
         * registrations (MainApplication + PrayerNotificationService
         * foreground service) firing for the same unlock. */
        @Volatile private var lastUnlockOverlayMs: Long = 0L

        /** Live proof for the diagnostic report header. */
        @Volatile var receiverRegistered: Boolean = false
        @Volatile var receiverRegisteredAtMs: Long = 0L
        @Volatile var lastReceivedAtMs: Long = 0L
        @Volatile var lastReceivedAction: String = "none"

        private var mediaPlayer: MediaPlayer? = null
        private var originalVolume: Int? = null
        // Case 4: restore only while current == this applied value.
        private var appliedVolume: Int? = null
        private var flipToMuteManager: FlipToMuteManager? = null

        /** Case 24: unlock salawat always leaves a silent notification. */
        const val UNLOCK_SALAWAT_NOTIFICATION_ID = 951

        fun postUnlockSalawatNotification(context: Context, reason: String) {
            try {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE)
                    as android.app.NotificationManager
                if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
                    nm.createNotificationChannel(
                        android.app.NotificationChannel(
                            "prayer_silent_channel_v1", "إشعارات صامتة",
                            android.app.NotificationManager.IMPORTANCE_DEFAULT,
                        ).apply {
                            setSound(null, null)
                            enableVibration(false)
                        },
                    )
                }
                val openIntent = Intent(context, MainActivity::class.java).apply {
                    putExtra("payload", "home")
                    putExtra("from_notification", true)
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TASK
                }
                val pending = android.app.PendingIntent.getActivity(
                    context, UNLOCK_SALAWAT_NOTIFICATION_ID, openIntent,
                    android.app.PendingIntent.FLAG_UPDATE_CURRENT or
                        android.app.PendingIntent.FLAG_IMMUTABLE,
                )
                val notification = androidx.core.app.NotificationCompat.Builder(
                    context, "prayer_silent_channel_v1",
                )
                    .setSmallIcon(R.drawable.ic_stat_salawat)
                    .setColor(PrayerNotificationService.NOTIFICATION_GOLD)
                    .setContentTitle("اللهم صلِّ وسلِّم على نبينا محمد ﷺ")
                    .setContentText("صلاة على النبي عند فتح القفل")
                    .setPriority(androidx.core.app.NotificationCompat.PRIORITY_DEFAULT)
                    .setAutoCancel(true)
                    .setSilent(true)
                    .setContentIntent(pending)
                    .build()
                val replaced = android.os.Build.VERSION.SDK_INT >=
                    android.os.Build.VERSION_CODES.M &&
                    nm.activeNotifications.any {
                        it.id == UNLOCK_SALAWAT_NOTIFICATION_ID
                    }
                if (!nm.areNotificationsEnabled()) {
                    NativeLogger.logEvent(
                        context,
                        "notification_suppressed",
                        mapOf(
                            "notificationId" to UNLOCK_SALAWAT_NOTIFICATION_ID,
                            "type" to "salawat_unlock",
                            "reason" to "notifications_disabled",
                        ),
                    )
                }
                nm.notify(UNLOCK_SALAWAT_NOTIFICATION_ID, notification)
                NativeLogger.logEvent(
                    context,
                    if (replaced) "notification_replaced" else "notification_posted",
                    mapOf(
                        "notificationId" to UNLOCK_SALAWAT_NOTIFICATION_ID,
                        "type" to "salawat_unlock",
                        "channel" to "prayer_silent_channel_v1",
                        "reason" to reason,
                        "notificationsEnabled" to nm.areNotificationsEnabled(),
                    ),
                )
            } catch (e: Exception) {
                NativeLogger.logFailure(
                    context,
                    "notification_post_failed",
                    e,
                    mapOf(
                        "notificationId" to UNLOCK_SALAWAT_NOTIFICATION_ID,
                        "type" to "salawat_unlock",
                        "reason" to reason,
                    ),
                )
            }
        }

        /** Case 25: flip-to-mute stops unlock salawat too. */
        fun stopSalawat(context: Context, reason: String) {
            val wasPlaying = activeStreamId != 0 || mediaPlayer != null
            handler.removeCallbacksAndMessages(null)
            flipToMuteManager?.stopListening()
            flipToMuteManager = null
            if (activeStreamId != 0 && soundPool != null) {
                try { soundPool!!.stop(activeStreamId) } catch (_: Exception) {}
                activeStreamId = 0
            }
            mediaPlayer?.let {
                try {
                    if (it.isPlaying) it.stop()
                    it.release()
                } catch (_: Exception) {}
                mediaPlayer = null
            }
            restoreVolumeStatic(context)
            if (wasPlaying) {
                NativeLogger.log(
                    context,
                    "ScreenUnlockReceiver: salawat stopped reason=$reason",
                )
            }
        }

        private fun restoreVolumeStatic(context: Context) {
            flipToMuteManager?.stopListening()
            try {
                val audioManager = context.getSystemService(Context.AUDIO_SERVICE)
                    as? AudioManager
                if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
                    (activeFocusRequest as? android.media.AudioFocusRequest)?.let {
                        audioManager?.abandonAudioFocusRequest(it)
                    }
                } else {
                    @Suppress("DEPRECATION")
                    audioManager?.abandonAudioFocus(null)
                }
                activeFocusRequest = null
                val orig = originalVolume
                val applied = appliedVolume
                originalVolume = null
                appliedVolume = null
                if (orig != null && audioManager != null) {
                    val current = audioManager.getStreamVolume(targetStream)
                    // Case 4: only undo our own value.
                    if (applied == null || current == applied) {
                        audioManager.setStreamVolume(targetStream, orig, 0)
                    } else {
                        NativeLogger.log(
                            context,
                            "ScreenUnlockReceiver: volume restore skipped " +
                                "current=$current applied=$applied original=$orig " +
                                "reason=user_changed_during_playback",
                        )
                    }
                }
            } catch (_: Exception) {}
        }
        private var targetStream: Int = AudioManager.STREAM_MUSIC
        private var activeFocusRequest: Any? = null

        fun initSoundPool(context: Context) {
            if (soundPool != null && soundMap.isNotEmpty()) return  // Only skip if both pool AND sounds are loaded
            try {
                val attributes = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build()
                val pool = SoundPool.Builder()
                    .setMaxStreams(1)
                    .setAudioAttributes(attributes)
                    .build()

                val res1 = context.resources.getIdentifier("saly_3ala_mo7amad", "raw", context.packageName)
                val res2 = context.resources.getIdentifier("salah_2", "raw", context.packageName)

                if (res1 != 0) soundMap["saly_3ala_mo7amad"] = pool.load(context, res1, 1)
                if (res2 != 0) soundMap["salah_2"] = pool.load(context, res2, 1)

                soundPool = pool
                isSoundPoolReady = true
                NativeLogger.logEvent(context, "salawat_sound_pool_ready", mapOf("sounds" to soundMap.size))
            } catch (e: Exception) {
                NativeLogger.logFailure(context, "salawat_sound_pool_init_failed", e)
            }
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        lastReceivedAtMs = System.currentTimeMillis()
        lastReceivedAction = action.substringAfterLast('.')
        if (action != Intent.ACTION_USER_PRESENT && action != Intent.ACTION_SCREEN_ON) return

        // Pending prayer-focus overlay (a snooze / adhan fired while the
        // screen was off): the overlay never wakes the screen itself, so
        // show it now that the user has turned the screen on. This runs
        // before the salawat logic below and is not gated by it (no
        // quiet-hours / ringer checks — it is a visual overlay the user
        // already asked for, not a sound). The watchdog check peeks the
        // record without consuming it: if the window is already up it logs
        // "alive" and does nothing, and if the window is gone it re-shows
        // it now. The record itself lives until the prayer is resolved, so
        // a screen-on that finds the window alive cannot eat the safety net
        // for a later drop — the timed watchdog alarms cover that.
        try {
            // An unlock is a natural self-heal point for a silence
            // window whose end boundary was lost (throttled inside).
            PrayerSilenceScheduler.reconcileIfNeeded(context, "screen_unlock")
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "unlock_silence_reconcile_failed", e)
        }
        try {
            PrayerFocusOverlay.watchdogCheck(context)
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "unlock_salati_watchdog_failed", e)
        }

        // «آية عند فتح القفل» — USER_PRESENT only (the keyguard is
        // actually dismissed), never SCREEN_ON (lock screen still up).
        // Entry is ALWAYS logged with every gate's state: the
        // 2026-12-23 report had ZERO nekhtem/unlock lines, which is
        // how we know the receiver never fired at all (manifest
        // USER_PRESENT is dead since Android 8 implicit-broadcast
        // limits; the dynamic registration dies with the process —
        // PrayerNotificationService now also registers it, since
        // MainActivity already claimed it did but nothing did).
        try {
            val fp = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val ayahEnabled = fp.getBoolean("flutter.nekhtem_overlay_enabled", false)
            val canOverlay = android.os.Build.VERSION.SDK_INT < android.os.Build.VERSION_CODES.M ||
                android.provider.Settings.canDrawOverlays(context)
            val hasPosition = !fp.getString("flutter.nekhtem_current_position", null).isNullOrBlank()
            val hasText = !fp.getString("flutter.nekhtem_current_ayah_text", null).isNullOrBlank()
            NativeLogger.log(
                context,
                "UnlockAyah event=receiver_fired action=${action.substringAfterLast('.')} " +
                    "ayahEnabled=$ayahEnabled canDrawOverlays=$canOverlay " +
                    "hasPosition=$hasPosition hasAyahText=$hasText " +
                    "salatiShowing=${PrayerFocusOverlay.isShowing()} ayahShowing=${NekhtemOverlay.isShowing()}",
            )
            // USER_PRESENT is the unlock signal: the keyguard was
            // actually dismissed. SCREEN_ON alone is NOT an unlock
            // (2026-12-30: screen off with the app open, screen on,
            // and the ayah appeared BEFORE the lock was opened —
            // exiting it revealed the lock screen underneath).
            // isKeyguardLocked alone cannot gate this: a swipe /
            // non-secure keyguard that is SHOWING reports
            // isKeyguardLocked=false, and the overlay window used
            // FLAG_SHOW_WHEN_LOCKED, so it drew over the lock.
            // The gate is therefore: keyguard restricted-input
            // mode (keyguard showing, secure or swipe) OR device
            // locked OR keyguard locked. SCREEN_ON never shows
            // directly; it only arms one delayed recheck, and the
            // recheck shows only if the keyguard is fully gone
            // (no-lock devices / a missed USER_PRESENT) and the
            // screen is still interactive. The 3s dedupe keeps
            // USER_PRESENT + recheck from double-showing.
            val blockReason = keyguardBlockReason(context)
            val gateFields = keyguardLogFields(context)
            if (action == Intent.ACTION_USER_PRESENT && blockReason == null) {
                val nowMs = System.currentTimeMillis()
                if (nowMs - lastUnlockOverlayMs < 3000L) {
                    NativeLogger.log(context, "UnlockAyah event=duplicate_registration_ignored")
                } else {
                    lastUnlockOverlayMs = nowMs
                    NativeLogger.log(
                        context,
                        "UnlockAyah event=unlock_signal action=USER_PRESENT $gateFields",
                    )
                    NekhtemOverlay.showOnUnlock(context)
                }
            } else if (ayahEnabled) {
                val reason = if (action == Intent.ACTION_USER_PRESENT) {
                    "user_present_keyguard_still_showing"
                } else {
                    "screen_on_waiting_unlock"
                }
                NativeLogger.log(
                    context,
                    "UnlockAyah event=show_deferred reason=$reason " +
                        "blockReason=${blockReason ?: "none"} $gateFields recheckInMs=1200",
                )
                if (blockReason != null) {
                    // A stale ayah window from before the screen went
                    // off must not sit over the lock screen.
                    NekhtemOverlay.hideForKeyguard(context, reason)
                }
                scheduleUnlockRecheck(context)
            }
        } catch (e: Exception) {
            NativeLogger.log(context, "UnlockAyah event=receiver_error error=${e.javaClass.simpleName}: ${e.message}")
            NativeLogger.logFailure(context, "unlock_ayah_receiver_failed", e)
        }

        // For ACTION_SCREEN_ON or ACTION_USER_PRESENT, proceed to play.
        // The 10-second debounce will prevent duplicate plays if both actions fire.

        // 10-second debounce
        val now = System.currentTimeMillis()
        if (now - lastPlayTime < 10000L) return

        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val mode = prefs.getString("flutter.salah_unlock_mode", "none")
            ?: prefs.getString("salah_unlock_mode", "none")
            ?: "none"

        if (mode == "none") return

        // Central silent policy (same gate as adhan): ringer
        // silent/vibrate blocks unless override_silent_mode, DND
        // blocks unless the separate override_dnd_mode (11/12),
        // app-managed prayer silence lets it play (case 8), and an
        // ongoing call means visual+vibrate only (case 19).
        val overrideSilent = prefs.getBoolean("flutter.override_silent_mode", false)
        val overrideDnd = prefs.getBoolean("flutter.override_dnd_mode", false)
        val decision = SilentModePolicy.decide(
            "saly_3ala_mo7amad",
            SilentModePolicy.ringerMode(context),
            SilentModePolicy.interruptionFilter(context),
            overrideSilent,
            prayerSilenceManagedActive =
                SilentModePolicy.prayerSilenceManagedActive(context),
            overrideDnd = overrideDnd,
            inCall = SilentModePolicy.inCall(context),
            manualQuietOverrideActive =
                SilentModePolicy.manualQuietOverrideActive(context),
        )
        if (decision != SilentModePolicy.Decision.PLAY) {
            NativeLogger.log(context, "ScreenUnlockReceiver: skipping screen unlock salawat reason=$decision overrideSilent=$overrideSilent overrideDnd=$overrideDnd")
            // Cases 14/24: vibrate in vibrate mode / in-call, and
            // leave the silent notification even when suppressed.
            AudioVibrationManager.vibrateIfAllowed(context)
            postUnlockSalawatNotification(context, "suppressed_$decision")
            lastPlayTime = now
            return
        }
        // Case 14: vibrate mode vibrates even when an override lets
        // the sound play; silent mode never vibrates.
        AudioVibrationManager.vibrateIfAllowed(context)

        // Quiet hours for Salawat unlock — Rule 19: only when the toggle is ON.
        if (isInQuietHours(prefs)) {
            NativeLogger.log(context, "ScreenUnlockReceiver: skipping screen unlock salawat due to active quiet hours")
            return
        }

        // No conflict: if the adhan/a notification sound is playing
        // or صلاتي is on screen, the salawat waits its turn (retry
        // every 5s, up to 3 min) instead of overlapping or vanishing.
        if (NotificationQueueManager.isAudioPlaying || PrayerFocusOverlay.isShowing()) {
            NativeLogger.log(context, "ScreenUnlockReceiver: salawat deferred (audioBusy=${NotificationQueueManager.isAudioPlaying} salati=${PrayerFocusOverlay.isShowing()})")
            postUnlockSalawatNotification(context, "deferred_audio_busy")
            scheduleDeferredSalawat(context, mode, 0)
            return
        }
        lastPlayTime = now
        playSalawat(context, mode)
    }

    /**
     * Why the unlock ayah must not show right now, or null when the
     * keyguard is fully dismissed. isKeyguardLocked alone is not
     * enough: a showing swipe/non-secure keyguard reports it false.
     */
    private fun keyguardBlockReason(context: Context): String? {
        val km = context.getSystemService(Context.KEYGUARD_SERVICE)
            as? KeyguardManager ?: return "keyguard_manager_missing"
        @Suppress("DEPRECATION")
        val restricted = try {
            km.inKeyguardRestrictedInputMode()
        } catch (_: Exception) {
            true
        }
        val deviceLocked = try {
            km.isDeviceLocked
        } catch (_: Exception) {
            true
        }
        return when {
            restricted -> "keyguard_showing"
            deviceLocked -> "device_locked"
            km.isKeyguardLocked -> "keyguard_locked"
            else -> null
        }
    }

    private fun keyguardLogFields(context: Context): String {
        val km = context.getSystemService(Context.KEYGUARD_SERVICE)
            as? KeyguardManager
        @Suppress("DEPRECATION")
        val restricted = try {
            km?.inKeyguardRestrictedInputMode()
        } catch (_: Exception) {
            null
        }
        val deviceLocked = try {
            km?.isDeviceLocked
        } catch (_: Exception) {
            null
        }
        val pm = context.getSystemService(Context.POWER_SERVICE)
            as? android.os.PowerManager
        return "keyguardLocked=${km?.isKeyguardLocked} " +
            "deviceLocked=$deviceLocked keyguardShowing=$restricted " +
            "interactive=${pm?.isInteractive}"
    }

    /**
     * One delayed recheck after SCREEN_ON (or a USER_PRESENT that
     * raced the keyguard still showing). Shows only when the
     * keyguard is fully gone and the screen is still on; while
     * locked it logs the reason and shows nothing — the real
     * USER_PRESENT after the user unlocks is the show signal.
     */
    private fun scheduleUnlockRecheck(context: Context) {
        val appContext = context.applicationContext
        handler.postDelayed({
            try {
                val blockReason = keyguardBlockReason(appContext)
                val pm = appContext.getSystemService(Context.POWER_SERVICE)
                    as? android.os.PowerManager
                val interactive = pm?.isInteractive ?: false
                val nowMs = System.currentTimeMillis()
                when {
                    blockReason != null -> {
                        NativeLogger.log(
                            appContext,
                            "UnlockAyah event=screen_on_recheck " +
                                "outcome=still_locked blockReason=$blockReason " +
                                keyguardLogFields(appContext),
                        )
                        NekhtemOverlay.hideForKeyguard(
                            appContext, "screen_on_recheck_still_locked",
                        )
                    }
                    !interactive -> NativeLogger.log(
                        appContext,
                        "UnlockAyah event=screen_on_recheck " +
                            "outcome=screen_off " + keyguardLogFields(appContext),
                    )
                    nowMs - lastUnlockOverlayMs < 3000L -> NativeLogger.log(
                        appContext,
                        "UnlockAyah event=screen_on_recheck " +
                            "outcome=duplicate_ignored " +
                            keyguardLogFields(appContext),
                    )
                    else -> {
                        lastUnlockOverlayMs = nowMs
                        NativeLogger.log(
                            appContext,
                            "UnlockAyah event=screen_on_recheck " +
                                "outcome=keyguard_dismissed_show " +
                                keyguardLogFields(appContext),
                        )
                        NekhtemOverlay.showOnUnlock(appContext)
                    }
                }
            } catch (e: Exception) {
                NativeLogger.logFailure(appContext, "unlock_ayah_recheck_failed", e)
            }
        }, 1200L)
    }

    private fun scheduleDeferredSalawat(context: Context, mode: String, attempt: Int) {
        if (attempt >= 36) {
            NativeLogger.log(context, "ScreenUnlockReceiver: deferred salawat expired after 3min")
            return
        }
        handler.postDelayed({
            if (NotificationQueueManager.isAudioPlaying || PrayerFocusOverlay.isShowing()) {
                scheduleDeferredSalawat(context, mode, attempt + 1)
            } else {
                lastPlayTime = System.currentTimeMillis()
                playSalawat(context, mode)
            }
        }, 5000L)
    }

    private fun isInQuietHours(prefs: SharedPreferences): Boolean {
        // P2-4 (Rule 19): quiet hours apply only when the toggle is ON.
        // (Same keys AlarmReceiver.isInQuietHours checks: flutter-prefixed
        // or plain.) The toggle lives in the Salawat dialog (More screen);
        // an absent pref defaults to ON. An explicitly-set false is
        // still honoured.
        val hasToggle = prefs.contains("flutter.quiet_hours_enabled") ||
            prefs.contains("quiet_hours_enabled")
        val enabled = if (hasToggle) {
            prefs.getBoolean("flutter.quiet_hours_enabled", false) ||
                prefs.getBoolean("quiet_hours_enabled", false)
        } else {
            true
        }
        if (!enabled) return false

        // Flutter's shared_preferences stores ints as Longs on Android.
        // Reading as getInt() throws ClassCastException (caught below) and
        // silently falls back to the defaults — so a user-set window was
        // ignored and the hardcoded 23:00–07:00 always applied. Read via
        // prefs.all like AlarmReceiver.isInQuietHours does.
        fun getSafeInt(key: String, def: Int): Int {
            return try {
                if (prefs.contains(key)) {
                    val v = prefs.all[key]
                    if (v is Long) v.toInt()
                    else if (v is Int) v
                    else def
                } else def
            } catch (_: Exception) {
                def
            }
        }
        val startHour = getSafeInt("flutter.quiet_hours_start_hour", 23)
        val startMin = getSafeInt("flutter.quiet_hours_start_minute", 0)
        val endHour = getSafeInt("flutter.quiet_hours_end_hour", 7)
        val endMin = getSafeInt("flutter.quiet_hours_end_minute", 0)

        val cal = java.util.Calendar.getInstance()
        val nowTime = cal.get(java.util.Calendar.HOUR_OF_DAY) + cal.get(java.util.Calendar.MINUTE) / 60.0
        val startTime = startHour + startMin / 60.0
        val endTime = endHour + endMin / 60.0

        return if (startTime > endTime) {
            nowTime >= startTime || nowTime < endTime
        } else {
            // Exclusive end, matching AlarmReceiver.isInQuietHours.
            nowTime >= startTime && nowTime < endTime
        }
    }

    private fun playSalawat(context: Context, mode: String) {
        // Re-check the gate at actual play time: a deferred salawat
        // must not sound if a call / DND / manual silent started
        // while it waited (cases 11/12/19).
        val gatePrefs = context.getSharedPreferences(
            "FlutterSharedPreferences", Context.MODE_PRIVATE,
        )
        val gateDecision = SilentModePolicy.decide(
            "saly_3ala_mo7amad",
            SilentModePolicy.ringerMode(context),
            SilentModePolicy.interruptionFilter(context),
            gatePrefs.getBoolean("flutter.override_silent_mode", false),
            prayerSilenceManagedActive =
                SilentModePolicy.prayerSilenceManagedActive(context),
            overrideDnd = gatePrefs.getBoolean("flutter.override_dnd_mode", false),
            inCall = SilentModePolicy.inCall(context),
            manualQuietOverrideActive =
                SilentModePolicy.manualQuietOverrideActive(context),
        )
        if (gateDecision != SilentModePolicy.Decision.PLAY) {
            NativeLogger.log(
                context,
                "ScreenUnlockReceiver: salawat suppressed at play time reason=$gateDecision",
            )
            AudioVibrationManager.vibrateIfAllowed(context)
            postUnlockSalawatNotification(context, "suppressed_at_play_$gateDecision")
            return
        }
        initSoundPool(context)
        releasePlayer(context)
        // Case 24: never sound without a notification.
        postUnlockSalawatNotification(context, "playback_requested")
        // Case 25: flip-to-mute applies to unlock salawat too.
        try {
            if (flipToMuteManager == null) {
                flipToMuteManager = FlipToMuteManager(context.applicationContext)
            }
            flipToMuteManager?.startListening()
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "salawat_flip_to_mute_start_failed", e)
        }

        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val useCustomVolume = prefs.getBoolean("flutter.salah_unlock_use_custom_volume", false)
            || prefs.getBoolean("salah_unlock_use_custom_volume", false)
        val volumeRatio = try {
            val v = if (prefs.contains("flutter.salah_unlock_volume")) {
                prefs.getFloat("flutter.salah_unlock_volume", 1.0f)
            } else {
                prefs.getFloat("salah_unlock_volume", 1.0f)
            }
            if (v > 0) v else 1.0f
        } catch (_: Exception) {
            1.0f
        }.coerceIn(0.1f, 1.0f)

        val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager

        // Request transient audio focus with ducking so active media ducks
        try {
            if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
                val playbackAttributes = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build()
                val focusRequest = android.media.AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                    .setAudioAttributes(playbackAttributes)
                    .setAcceptsDelayedFocusGain(false)
                    .setOnAudioFocusChangeListener { }
                    .build()
                activeFocusRequest = focusRequest
                audioManager?.requestAudioFocus(focusRequest)
            } else {
                @Suppress("DEPRECATION")
                audioManager?.requestAudioFocus(
                    null,
                    AudioManager.STREAM_MUSIC,
                    AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK
                )
            }
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "salawat_audio_focus_failed", e)
        }

        if (audioManager != null) {
            try {
                val currentVol = audioManager.getStreamVolume(AudioManager.STREAM_MUSIC)
                val maxVol = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                // Case 18: the more-screen choice is explicit —
                // useCustomVolume=true («علّيه مؤقتًا») raises the
                // stream to the slider level for the salawat and
                // restores it after; false («سيبه زي ما هو») leaves
                // the phone volume exactly as it is. The old
                // else-branch raised a low volume to 55% anyway,
                // overriding the user's "leave it" choice.
                if (useCustomVolume) {
                    originalVolume = currentVol
                    val targetVol = (maxVol * volumeRatio).toInt().coerceIn(1, maxVol)
                    appliedVolume = targetVol
                    audioManager.setStreamVolume(AudioManager.STREAM_MUSIC, targetVol, 0)
                } else {
                    originalVolume = null
                    appliedVolume = null
                }
            } catch (e: Exception) {
                NativeLogger.logFailure(context, "salawat_volume_adjust_failed", e)
            }
        } else {
            originalVolume = null
            appliedVolume = null
        }

        val customPath = prefs.getString("flutter.salah_unlock_custom_path", null)

        // Try instant SoundPool playback for built-in audio (0ms latency!)
        val soundId = soundMap[mode]
        if (soundId != null && soundPool != null) {
            if (activeStreamId != 0) {
                soundPool!!.stop(activeStreamId)
                activeStreamId = 0
            }
            val playerVolume = if (useCustomVolume) volumeRatio else 1.0f
            val streamId = soundPool!!.play(soundId, playerVolume, playerVolume, 1, 0, 1.0f)
            if (streamId != 0) {
                activeStreamId = streamId
                NativeLogger.logEvent(context, "salawat_play_started", mapOf("mode" to mode, "streamId" to streamId, "source" to "sound_pool"))
                
                handler.removeCallbacksAndMessages(null)
                handler.postDelayed({ restoreVolume(context) }, 4500L)
                return
            } else {
                // SoundPool failed (possibly GC'd) — release and re-init for next time
                NativeLogger.logEvent(context, "salawat_sound_pool_failed", mapOf("mode" to mode, "reason" to "stream_zero_fallback_media_player"))
                soundPool?.release()
                soundPool = null
                soundMap.clear()
                isSoundPoolReady = false
            }
        }

        // Fallback to MediaPlayer (e.g. for custom path)
        try {
            val mp: MediaPlayer? = if (mode == "custom" && !customPath.isNullOrEmpty() && File(customPath).exists()) {
                MediaPlayer().apply {
                    setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build()
                    )
                    setDataSource(context, Uri.fromFile(File(customPath)))
                    setVolume(if (useCustomVolume) volumeRatio else 1.0f, if (useCustomVolume) volumeRatio else 1.0f)
                    prepare()
                }
            } else {
                val resName = if (mode == "salah_2") "salah_2" else "saly_3ala_mo7amad"
                val resId = context.resources.getIdentifier(resName, "raw", context.packageName)
                if (resId != 0) {
                    MediaPlayer.create(context, resId)?.apply {
                        setVolume(if (useCustomVolume) volumeRatio else 1.0f, if (useCustomVolume) volumeRatio else 1.0f)
                    }
                } else null
            }

            if (mp != null) {
                mediaPlayer = mp
                mp.setOnCompletionListener {
                    releasePlayer(context)
                }
                mp.setOnErrorListener { _, _, _ ->
                    releasePlayer(context)
                    true
                }
                mp.start()
            } else {
                restoreVolume(context)
            }
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "salawat_play_failed", e, mapOf("mode" to mode))
            releasePlayer(context)
        }
    }

    private fun releasePlayer(context: Context) {
        flipToMuteManager?.stopListening()
        handler.removeCallbacksAndMessages(null)
        if (activeStreamId != 0 && soundPool != null) {
            soundPool!!.stop(activeStreamId)
            activeStreamId = 0
        }
        mediaPlayer?.let {
            try {
                if (it.isPlaying) it.stop()
                it.release()
            } catch (_: Exception) {}
            mediaPlayer = null
        }
        restoreVolume(context)
    }

    private fun restoreVolume(context: Context) {
        // Case 4 logic lives in the companion (shared with flip stop).
        restoreVolumeStatic(context)
    }
}
