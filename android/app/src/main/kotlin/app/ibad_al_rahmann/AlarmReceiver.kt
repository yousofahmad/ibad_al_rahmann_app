package app.ibad_al_rahmann

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import androidx.core.app.NotificationCompat
import androidx.core.content.FileProvider
import java.io.File
import java.util.Calendar

class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action
        val alarmIdForLog = intent.getIntExtra("alarm_id", intent.getIntExtra("notification_id", -1))
        val firedAtForLog = System.currentTimeMillis()
        val scheduledEpochForLog = intent.getLongExtra("scheduled_epoch", 0L)
            .takeIf { it > 0L }
            ?: if (alarmIdForLog > 0) {
                try {
                    context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
                        .getLong("alarm_${alarmIdForLog}_scheduled_epoch", 0L)
                } catch (_: Exception) {
                    0L
                }
            } else {
                0L
            }
        val armedExactForLog = if (alarmIdForLog > 0) {
            try {
                context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
                    .getBoolean("alarm_${alarmIdForLog}_exact", false)
            } catch (_: Exception) {
                false
            }
        } else {
            false
        }
        NativeLogger.logEvent(
            context,
            "alarm_receiver_fired",
            mapOf(
                "action" to (action ?: "alarm"),
                "alarmId" to alarmIdForLog,
                "type" to NotificationLogPolicy.typeFor(
                    alarmIdForLog,
                    intent.getStringExtra("payload"),
                    intent.getStringExtra("title"),
                ),
                "scheduledEpoch" to scheduledEpochForLog,
                "firedAt" to firedAtForLog,
                "driftMs" to if (scheduledEpochForLog > 0L) {
                    firedAtForLog - scheduledEpochForLog
                } else {
                    -1L
                },
                "late" to (scheduledEpochForLog > 0L &&
                    firedAtForLog - scheduledEpochForLog > 5_000L),
                "armedExact" to armedExactForLog,
                "deliveryPath" to (intent.getStringExtra(
                    ExactAlarmScheduler.EXTRA_DELIVERY_PATH,
                ) ?: "unknown_legacy"),
                "exactAccess" to ExactAlarmScheduler.exactAccessAvailable(context),
            ),
        )

        // Case 40: Fajr fired from the direct-boot snapshot while
        // the user is still locked (CE storage unavailable). Play
        // the adhan sound + notification now from the snapshot
        // extras only; صلاتي is reconciled on BOOT_COMPLETED
        // (first unlock) below. Never fire it late: the snapshot
        // arm already refuses past epochs, and the epoch-drift
        // guard applies here too.
        if (intent.getBooleanExtra(DirectBootFajr.EXTRA_DIRECT_BOOT, false)) {
            val userManager = context.getSystemService(Context.USER_SERVICE)
                as? android.os.UserManager
            val unlocked = Build.VERSION.SDK_INT < Build.VERSION_CODES.N ||
                userManager?.isUserUnlocked == true
            if (!unlocked) {
                val epochMs = intent.getLongExtra("scheduled_epoch", 0L)
                if (epochMs > 0L &&
                    kotlin.math.abs(System.currentTimeMillis() - epochMs) > 10 * 60 * 1000L
                ) {
                    DirectBootFajr.queuePendingLog(context, "outcome=skipped reason=epoch_drift_too_large alarmId=${intent.getIntExtra("alarm_id", 100)} epoch=$epochMs driftMs=${System.currentTimeMillis() - epochMs}")
                    return
                }
                // Persisted duplicate gate (locked path): this
                // firing bypasses the normal gate below, and CE
                // prefs are unavailable while locked, so check and
                // write the device-protected Fajr marker. A regular
                // 100/110 for the same Fajr (epoch within 10 min)
                // that already proceeded — or proceeds after
                // unlock and reads this marker — must not play a
                // second adhan. Fajr iqama (5000) has the same
                // primary/backup pair and its own device-protected
                // marker, gated just below.
                if (intent.getIntExtra("alarm_id", 100) == 5000) {
                    val firedAtMs = System.currentTimeMillis()
                    val (prevEpochMs, prevFiredMs) =
                        DirectBootFajr.iqamaLastPlayedMarker(context)
                    if (AlarmIdPolicy.isDuplicateSameInstant(
                            prevEpochMs, epochMs, prevFiredMs, firedAtMs,
                        )
                    ) {
                        DirectBootFajr.queuePendingLog(context, "outcome=skipped reason=iqama_duplicate_dropped_persisted alarmId=5000 epoch=$epochMs prevEpoch=$prevEpochMs prevFiredMs=$prevFiredMs firedMs=$firedAtMs deliveryPath=${intent.getStringExtra(ExactAlarmScheduler.EXTRA_DELIVERY_PATH) ?: "unknown_legacy"}")
                        return
                    }
                    DirectBootFajr.markIqamaPlayed(context, epochMs, firedAtMs)
                } else {
                    val firedAtMs = System.currentTimeMillis()
                    val (prevEpochMs, prevFiredMs) =
                        DirectBootFajr.adhanLastPlayedMarker(context)
                    if (AlarmIdPolicy.isDuplicateAdhan(
                            prevEpochMs, epochMs, prevFiredMs, firedAtMs,
                        )
                    ) {
                        DirectBootFajr.queuePendingLog(context, "outcome=skipped reason=adhan_duplicate_dropped_persisted alarmId=${intent.getIntExtra("alarm_id", 100)} prayerIndex=0 epoch=$epochMs prevEpoch=$prevEpochMs prevFiredMs=$prevFiredMs firedMs=$firedAtMs")
                        return
                    }
                    DirectBootFajr.markAdhanPlayed(context, epochMs, firedAtMs)
                }
                DirectBootFajr.queuePendingLog(context, "outcome=firing_locked kind=${if (intent.getIntExtra("alarm_id", 100) == 5000) "iqama" else "adhan"} alarmId=${intent.getIntExtra("alarm_id", 100)} epoch=$epochMs driftMs=${System.currentTimeMillis() - epochMs}")
                showNotification(
                    context,
                    intent.getIntExtra("alarm_id", 100),
                    intent.getStringExtra("title") ?: "أذان الفجر",
                    intent.getStringExtra("body") ?: "",
                    intent.getStringExtra("sound_name") ?: "nafis",
                    "prayer",
                    null,
                    intent.getStringExtra("custom_sound_name"),
                )
                return
            }
            // Unlocked already: fall through to the normal adhan
            // path (overlay arming, chaining, widgets).
        }

        if (action == Intent.ACTION_SHUTDOWN) {
            NativeLogger.logEvent(
                context, "device_shutdown",
                mapOf("battery" to BatteryInfo.summary(context).removePrefix("Battery: ")),
            )
            val flutterPrefs = context.getSharedPreferences(
                "FlutterSharedPreferences",
                Context.MODE_PRIVATE,
            )
            if (flutterPrefs.getBoolean("flutter.auto_sync_drive", false)) {
                flutterPrefs.edit()
                    .putString(
                        "flutter.auto_sync_last_shutdown_epoch_ms",
                        System.currentTimeMillis().toString(),
                    )
                    .commit()
            }
            return
        }

        if (action == Intent.ACTION_BOOT_COMPLETED || action == "android.intent.action.QUICKBOOT_POWERON") {
            // Diagnostics (Dec 9 2026, Yousef): battery level at boot, so a
            // later report can tell whether the phone died overnight.
            NativeLogger.log(context, "AlarmReceiver: BOOT_COMPLETED — ${BatteryInfo.summary(context)}")
            DirectBootFajr.flushPendingLog(context, "boot_completed")
            if (!intent.getBooleanExtra("app_reschedule_only", false)) {
                val flutterPrefs = context.getSharedPreferences(
                    "FlutterSharedPreferences",
                    Context.MODE_PRIVATE,
                )
                val autoSyncEnabled = flutterPrefs.getBoolean(
                    "flutter.auto_sync_drive",
                    false,
                )
                val scheduledEpoch = flutterPrefs.getString(
                    "flutter.auto_sync_next_scheduled_epoch_ms",
                    null,
                )?.toLongOrNull() ?: 0L
                val shutdownEpoch = flutterPrefs.getString(
                    "flutter.auto_sync_last_shutdown_epoch_ms",
                    null,
                )?.toLongOrNull() ?: 0L
                val recoveryAlreadyActive = flutterPrefs.contains(
                    "flutter.auto_sync_recovery_attempts_remaining",
                )
                val missedWhilePoweredOff = shutdownEpoch > 0L &&
                    scheduledEpoch > shutdownEpoch &&
                    scheduledEpoch <= System.currentTimeMillis()
                if (autoSyncEnabled && !recoveryAlreadyActive &&
                    missedWhilePoweredOff) {
                    flutterPrefs.edit()
                        .putBoolean("flutter.auto_sync_recovery_pending", true)
                        .apply()
                }
                flutterPrefs.edit()
                    .remove("flutter.auto_sync_last_shutdown_epoch_ms")
                    .apply()
            }
            val bootStartedAt = System.currentTimeMillis()
            val bootSteps = linkedMapOf<String, String>()
            fun bootStep(name: String, block: () -> Unit) {
                try {
                    block(); bootSteps[name] = "success"
                } catch (e: Exception) {
                    bootSteps[name] = "failure:${e.javaClass.simpleName}:${e.message}"
                    NativeLogger.logFailure(context, "boot_reschedule_step_failed", e, mapOf("step" to name))
                }
            }
            bootStep("alarms") { rescheduleAllAlarms(context) }
            bootStep("pending_flush") {
                PendingNativeWorkFlusher.flush(context, "boot")
            }
            if (!intent.getBooleanExtra("app_reschedule_only", false)) {
                bootStep("azkar") { rescheduleAzkar(context) }
            }
            bootStep("prayer_refresh") {
                refreshFromStoredEpochs(
                    context,
                    // App-open reschedule must not block the UI;
                    // a real boot waits so Fajr is armed before
                    // the receiver returns.
                    waitOnMainThread =
                        !intent.getBooleanExtra("app_reschedule_only", false),
                )
            }
            bootStep("silence_and_unlock_host") {
                PrayerSilenceScheduler.schedule(context, "boot")
                ScreenUnlockService.ensureRunning(context, "boot")
            }
            bootStep("widgets") {
                WidgetUpdateHelper.onPrayerAlarmFired(context, -1)
                WidgetUpdateHelper.scheduleMidnightRefresh(context)
            }
            // Case 40 reconcile on first unlock: if the direct-boot
            // Fajr epoch passed within the last hour (it fired while
            // locked, or the phone was off), show صلاتي now — show()
            // itself skips when already prayed / feature disabled.
            // The full reschedule above already re-armed Fajr from
            // real data, replacing the snapshot alarm.
            bootStep("direct_boot_reconcile") {
                val snapshotEpoch = context.createDeviceProtectedStorageContext()
                    .getSharedPreferences("direct_boot_fajr", Context.MODE_PRIVATE)
                    .getLong("epoch_ms", 0L)
                val ageMs = System.currentTimeMillis() - snapshotEpoch
                if (snapshotEpoch > 0L && ageMs in 0..(60 * 60 * 1000L)) {
                    NativeLogger.log(
                        context,
                        "DirectBootFajr: reconcile on unlock — Fajr epoch=$snapshotEpoch ageMs=$ageMs, showing Salati",
                    )
                    PrayerFocusOverlay.show(context, "الفجر", 100)
                }
            }
            NativeLogger.logEvent(
                context, "boot_reschedule_finished",
                mapOf(
                    "outcome" to if (bootSteps.values.all { it == "success" }) "success" else "partial_failure",
                    "steps" to bootSteps.entries.joinToString(",") { "${it.key}:${it.value}" },
                    "elapsedMs" to (System.currentTimeMillis() - bootStartedAt),
                    "battery" to BatteryInfo.summary(context).removePrefix("Battery: "),
                    "missingAdhanAlarms" to NativePrayerScheduler.verifyAdhanAlarms(context, applyFiredGrace = true).toString(),
                ),
            )
            return
        }

        if (action == Intent.ACTION_MY_PACKAGE_REPLACED ||
            action == AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED
        ) {
            val trigger = if (action == Intent.ACTION_MY_PACKAGE_REPLACED) {
                "package_replaced"
            } else {
                "exact_alarm_permission_changed"
            }
            NativeLogger.logEvent(
                context, "reschedule_triggered",
                mapOf(
                    "trigger" to trigger,
                    "battery" to BatteryInfo.summary(context).removePrefix("Battery: "),
                ),
            )
            try {
                // Exact-alarm grant/revoke: force the prayer rebuild
                // NOW (no 12s debounce). Alarms armed inexactly
                // before the grant stay inexact until this lands;
                // log the armed-flag state before/after so the
                // grant's effect is provable from the one log.
                val inexactBefore = NativePrayerScheduler.inexactAdhanAlarms(context) +
                    NativePrayerScheduler.inexactIqamaAlarms(context)
                NativeLogger.logEvent(
                    context, "exact_alarm_permission_reschedule_started",
                    mapOf(
                        "trigger" to trigger,
                        "exactAccess" to ExactAlarmScheduler.exactAccessAvailable(context),
                        "inexactBefore" to inexactBefore.joinToString(","),
                        "reason" to "permission_state_changed_force_reschedule",
                    ),
                )
                rescheduleAllAlarms(context)
                PendingNativeWorkFlusher.flush(context, trigger)
                rescheduleAzkar(context)
                refreshFromStoredEpochs(context, force = true, reason = trigger)
                PrayerSilenceScheduler.schedule(context, trigger)
                ScreenUnlockService.ensureRunning(context, trigger)
                WidgetUpdateHelper.scheduleMidnightRefresh(context)
                NativeLogger.logEvent(
                    context, "reschedule_finished",
                    mapOf(
                        "trigger" to trigger, "outcome" to "success",
                        "missingAdhanAlarms" to NativePrayerScheduler.verifyAdhanAlarms(context, applyFiredGrace = true).toString(),
                        "inexactAdhanAlarms" to NativePrayerScheduler.inexactAdhanAlarms(context).toString(),
                        "missingIqamaAlarms" to NativePrayerScheduler.verifyIqamaAlarms(context, applyFiredGrace = true).toString(),
                        "inexactIqamaAlarms" to NativePrayerScheduler.inexactIqamaAlarms(context).toString(),
                        "exactAccess" to ExactAlarmScheduler.exactAccessAvailable(context),
                    ),
                )
            } catch (e: Exception) {
                NativeLogger.logFailure(context, "reschedule_failed", e, mapOf("trigger" to trigger))
            }
            return
        }

        // ── DST / date / time change ──────────────────────────────────────────────
        if (action == Intent.ACTION_TIMEZONE_CHANGED ||
            action == Intent.ACTION_DATE_CHANGED ||
            action == "android.intent.action.TIME_SET") {
            NativeLogger.logEvent(context, "reschedule_triggered", mapOf("trigger" to "time_or_timezone_changed"))
            try {
                // Case 41 travel: a timezone change means the stored
                // epochs AND the saved coordinates may both be for
                // the old place. Full rebuild, in order: refresh
                // location from the last known fix (auto mode only),
                // regenerate the 30-day cache, re-arm every alarm
                // family, widgets + midnight, silence, unlock host.
                // Stored-epoch-only refresh (the old path) kept
                // firing at the old city's times.
                val locationUpdated = refreshLocationFromLastKnown(context)
                try {
                    NativePrayerManager.generateThirtyDayCache(context)
                } catch (e: Exception) {
                    NativeLogger.log(context, "Timezone change: 30-day cache regen failed: ${e.message}")
                }
                rescheduleAllAlarms(context)
                refreshFromStoredEpochs(context)
                PendingNativeWorkFlusher.flush(context, "time_or_timezone_changed")
                rescheduleAzkar(context)
                PrayerSilenceScheduler.schedule(context, "time_or_timezone_changed")
                ScreenUnlockService.ensureRunning(context, "time_or_timezone_changed")
                WidgetUpdateHelper.onPrayerAlarmFired(context, -1)
                WidgetUpdateHelper.scheduleMidnightRefresh(context)
                NativeLogger.log(
                    context,
                    "Timezone change: full rebuild done locationUpdated=$locationUpdated tz=${java.util.TimeZone.getDefault().id}",
                )
                NativeLogger.logEvent(
                    context, "reschedule_finished",
                    mapOf("trigger" to "time_or_timezone_changed", "outcome" to "success"),
                )
            } catch (e: Exception) {
                NativeLogger.logFailure(
                    context, "reschedule_failed", e,
                    mapOf("trigger" to "time_or_timezone_changed"),
                )
            }
            return
        }

        val payload = intent.getStringExtra("payload") ?: "home"
        if (payload == "sync_only") {
            NativeLogger.logEvent(context, "alarm_sync_only_received", mapOf("reason" to "refresh_alarms"))
            refreshFromStoredEpochs(context)
            return
        }

        val alarmId = intent.getIntExtra("alarm_id", 0)
        val seasonEndEpoch = intent.getLongExtra("season_end_epoch", 0L)
        if (seasonEndEpoch > 0L && System.currentTimeMillis() >= seasonEndEpoch) {
            val prefs = context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
            prefs.edit().putBoolean("alarm_${alarmId}_active", false).apply()
            NativeLogger.log(context, "Seasonal alarm $alarmId expired at $seasonEndEpoch")
            return
        }

        if (intent.getBooleanExtra(PrayerRelativeAlarmScheduler.EXTRA_MARKER, false)) {
            try {
                PrayerRelativeAlarmScheduler.cancel(context)
            } catch (e: Exception) {
                NativeLogger.log(context, "Legacy PrayerRelativeAlarm cancellation failed: ${e.message}")
            }
            return
        }

        if (payload == PrayerSilenceScheduler.BOUNDARY_PAYLOAD) {
            try {
                PrayerSilenceScheduler.onBoundary(context, alarmIdForLog, intent.getLongExtra("scheduled_epoch", -1L))
            } catch (e: Exception) {
                NativeLogger.log(context, "PrayerSilence boundary failed: ${e.message}")
            }
            return
        }

        // ── محرك منتصف الليل (تحديث الويدجت والأذان لليوم الجديد ذاتياً) ──
        if (alarmId == 9999) {
            // CRITICAL: Regenerate 30-day cache FIRST so new month's prayer times are fresh.
            // This prevents the "Fajr fires at 12am / 28-hour countdown" bug during month transitions.
            try {
                NativePrayerManager.generateThirtyDayCache(context)
                NativeLogger.log(context, "Midnight: regenerated 30-day cache successfully.")
            } catch (e: Exception) {
                NativeLogger.log(context, "Midnight: generateThirtyDayCache failed: ${e.message}")
            }
            refreshFromStoredEpochs(context)
            PendingNativeWorkFlusher.flush(context, "midnight_refresh")
            PrayerSilenceScheduler.schedule(context, "midnight_refresh")
            ScreenUnlockService.ensureRunning(context, "midnight_refresh")
            WidgetUpdateHelper.scheduleMidnightRefresh(context)
            WidgetUpdateHelper.onPrayerAlarmFired(context, -1)
            // P3-7 (Rule 28): night-before check that Fajr is armed for the
            // new day. Strict (no fired-grace): the refresh just ran, so a
            // missing 100 here is a real gap, not a rebuild in flight.
            val missingAfterMidnight = NativePrayerScheduler.verifyAdhanAlarms(context, applyFiredGrace = false)
            if (missingAfterMidnight.contains(100)) {
                NativeLogger.log(context, "Night-before check: Fajr adhan (100) NOT armed after midnight refresh — missing: $missingAfterMidnight")
            } else {
                NativeLogger.log(context, "Night-before check: Fajr adhan armed for the new day.")
            }
            // Proposal #17: persist when this midnight refresh ran so the
            // صلاتي screen can show the healthy state (not just the
            // missing-adhan banner). Written after the refresh work above,
            // so only a completed refresh counts.
            try {
                context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                    .edit().putLong("flutter.last_midnight_refresh_ms", System.currentTimeMillis()).apply()
            } catch (e: Exception) {
                NativeLogger.log(context, "Midnight refresh timestamp write failed: ${e.message}")
            }
            return
        }

        // ── Pre-Fajr self-check (Proposal #15) ──────────────────────────
        // ~30 min before Fajr: if alarm 100 is missing (e.g. the midnight
        // refresh was lost), re-run scheduleToday now so Fajr still fires.
        // No notification — this alarm is purely a verification. Checked
        // against 100 specifically (not verifyAdhanAlarms' 110-covering):
        // at Fajr-30min, a surviving 110 is tomorrow's Fajr, not today's.
        // The check time is persisted for the صلاتي diagnostics.
        if (alarmId == NativePrayerScheduler.PRE_FAJR_SELF_CHECK_ALARM_ID) {
            try {
                val fajrArmed = NativePrayerScheduler.isAdhanAlarmScheduled(context, 100)
                context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                    .edit().putLong("flutter.last_prefajr_check_ms", System.currentTimeMillis()).apply()
                if (!fajrArmed) {
                    NativeLogger.log(context, "Pre-Fajr self-check: Fajr adhan (100) MISSING — re-running scheduleToday")
                    try {
                        NativePrayerScheduler.scheduleToday(
                            context, force = true,
                            reason = "pre_fajr_self_check_missing_100",
                            waitForCompletion = true,
                            waitEvenOnMainThread = true,
                        )
                    } catch (e: Exception) {
                        NativeLogger.log(context, "Pre-Fajr self-check reschedule failed: ${e.javaClass.simpleName}: ${e.message}")
                    }
                } else {
                    NativeLogger.log(context, "Pre-Fajr self-check: Fajr adhan (100) armed.")
                }
            } catch (e: Exception) {
                NativeLogger.log(context, "Pre-Fajr self-check failed: ${e.javaClass.simpleName}: ${e.message}")
            }
            return
        }
        
        // ── Post-Fajr verify ─────────────────────────────────────────────
        // ~2 min after the Fajr that 100 covers: if the "Fajr adhan fired"
        // marker is absent (or older than this Fajr), the adhan was silently
        // dropped (Dec 9 2026: 100 armed + verified at 00:01, never fired,
        // no cancel or reboot). The adhan is NEVER fired late — Yousef's
        // decision Dec 9 2026: a late adhan could be mistaken for the next
        // prayer. Instead, show the صلاتي prayer-focus overlay for Fajr
        // SILENTLY: the same PrayerFocusOverlay.show() call the adhan
        // branch makes (same overlay, same صلّيت / snooze buttons, same
        // 60-min expiry + watchdog) — no adhan audio, no notification.
        // If the adhan DID fire, do nothing: the normal overlay +
        // watchdog already cover it. Guarded by the Fajr mode: if the
        // user disabled the Fajr adhan after the verify was armed, no
        // overlay shows. The expected Fajr epoch rides in the payload
        // ("postfajr_verify:<epochMs>"). The marker is the existing
        // "alarm_100_last_fired_ms" (AzkarNativePrefs), written by the
        // adhan branch whenever 100 fires — the fallback deliberately does
        // NOT write it, so a later check can still see the adhan missing.
        // Diagnostics: the check time is persisted for the صلاتي
        // diagnostics, like the pre-Fajr check.
        if (alarmId == NativePrayerScheduler.POST_FAJR_VERIFY_ALARM_ID) {
            try {
                val expectedFajr = payload.substringAfter("postfajr_verify:", "").toLongOrNull()
                val nativePrefs = context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
                val lastFired = maxOf(
                    nativePrefs.getLong("alarm_100_last_fired_ms", 0L),
                    nativePrefs.getLong("alarm_110_last_fired_ms", 0L),
                )
                context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                    .edit().putLong("flutter.last_postfajr_check_ms", System.currentTimeMillis()).apply()
                val fired = expectedFajr != null && lastFired >= expectedFajr - 60_000L
                if (fired) {
                    NativeLogger.log(context, "Post-Fajr verify: Fajr adhan fired OK (expected $expectedFajr, marker $lastFired).")
                } else if (expectedFajr == null) {
                    NativeLogger.log(context, "Post-Fajr verify: cannot verify — expected Fajr epoch missing from payload")
                } else if (NativePrayerScheduler.adhanMode(context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE), "Fajr") == "none") {
                    NativeLogger.log(context, "Post-Fajr verify: Fajr adhan (100) did NOT fire for $expectedFajr, but Fajr adhan is disabled (mode none) — no overlay")
                } else {
                    NativeLogger.log(context, "Post-Fajr verify: Fajr adhan (100) did NOT fire (expected $expectedFajr, marker $lastFired) — showing صلاتي overlay (no audio)")
                    try { PrayerFocusOverlay.show(context, "الفجر", 100) }
                    catch (e: Exception) { NativeLogger.log(context, "Post-Fajr verify overlay ERROR: $e") }
                }
            } catch (e: Exception) {
                NativeLogger.log(context, "Post-Fajr verify failed: ${e.javaClass.simpleName}: ${e.message}")
            }
            return
        }
        
        // ── Prayer Focus Snooze Overlay (Doze-proof wakeup) ──
        if (intent.getBooleanExtra("is_snooze_overlay", false) || payload == "snooze_focus_overlay") {
            val prayerName = intent.getStringExtra("snooze_prayer_name") ?: "الصلاة"
            val snoozeAlarmId = intent.getIntExtra("snooze_alarm_id", 100)
            NativeLogger.log(context, "AlarmReceiver: Snooze fired for $prayerName (alarmId: $snoozeAlarmId)")
            // PARTIAL_WAKE_LOCK: onReceive runs on the main thread but the
            // CPU may sleep again before the overlay view is built (the
            // device just woke from Doze for this alarm). Hold the CPU awake
            // while show() builds the view; the 60s timeout is a safety net
            // and the lock is released explicitly right after show() returns.
            // The view is added with FLAG_SHOW_WHEN_LOCKED and never wakes
            // the screen: if the screen is off it waits, armed, until the
            // user turns the screen on himself (see the pending overlay in
            // PrayerFocusOverlay).
            val powerManager = context.getSystemService(Context.POWER_SERVICE) as? android.os.PowerManager
            val wakeLock = powerManager?.newWakeLock(android.os.PowerManager.PARTIAL_WAKE_LOCK, "IbadAlRahmann:SnoozeOverlay")
            try {
                try { wakeLock?.acquire(60_000L) } catch (e: Exception) {
                    NativeLogger.log(context, "AlarmReceiver: snooze wake-lock acquire failed: ${e.message}")
                }
                try {
                    PrayerFocusOverlay.show(context, prayerName, snoozeAlarmId)
                } catch (e: Exception) {
                    NativeLogger.log(context, "PrayerFocusOverlay Snooze ERROR: $e")
                }
            } finally {
                try { if (wakeLock?.isHeld == true) wakeLock.release() } catch (_: Exception) {}
            }
            return
        }

        // ── Prayer Focus Watchdog ──
        // +2 and +10 min after an overlay is armed: verify the window is
        // actually alive; if the OEM dropped it (or the process died),
        // re-show it now and log exactly why — the user never has to open
        // the app to get صلاتي back. Same wake-lock pattern as the snooze.
        if (payload == "prayer_focus_watchdog") {
            val attempt = intent.getIntExtra("watchdog_attempt", 0)
            NativeLogger.log(context, "AlarmReceiver: PrayerFocus watchdog fired (attempt=$attempt)")
            val powerManager = context.getSystemService(Context.POWER_SERVICE) as? android.os.PowerManager
            val wakeLock = powerManager?.newWakeLock(android.os.PowerManager.PARTIAL_WAKE_LOCK, "IbadAlRahmann:FocusWatchdog")
            try {
                try { wakeLock?.acquire(60_000L) } catch (e: Exception) {
                    NativeLogger.log(context, "AlarmReceiver: watchdog wake-lock acquire failed: ${e.message}")
                }
                try {
                    PrayerFocusOverlay.watchdogCheck(context, attempt)
                } catch (e: Exception) {
                    NativeLogger.log(context, "PrayerFocusOverlay Watchdog ERROR: $e")
                }
            } finally {
                try { if (wakeLock?.isHeld == true) wakeLock.release() } catch (_: Exception) {}
            }
            return
        }

        // ── Nekhtem Overlay Watchdog ──
        // Same pattern as the Prayer Focus watchdog, separate payload and
        // request codes (8885/8884): +2 and +10 min after a Nekhtem overlay
        // is armed, verify the window is actually alive; if the OEM dropped
        // it, re-show it now. Never wakes the screen.
        if (payload == "nekhtem_overlay_watchdog") {
            val attempt = intent.getIntExtra("watchdog_attempt", 0)
            NativeLogger.log(context, "AlarmReceiver: Nekhtem watchdog fired (attempt=$attempt)")
            val powerManager = context.getSystemService(Context.POWER_SERVICE) as? android.os.PowerManager
            val wakeLock = powerManager?.newWakeLock(android.os.PowerManager.PARTIAL_WAKE_LOCK, "IbadAlRahmann:NekhtemWatchdog")
            try {
                try { wakeLock?.acquire(60_000L) } catch (e: Exception) {
                    NativeLogger.log(context, "AlarmReceiver: Nekhtem watchdog wake-lock acquire failed: ${e.message}")
                }
                try {
                    NekhtemOverlay.watchdogCheck(context, attempt)
                } catch (e: Exception) {
                    NativeLogger.log(context, "NekhtemOverlay Watchdog ERROR: $e")
                }
            } finally {
                try { if (wakeLock?.isHeld == true) wakeLock.release() } catch (_: Exception) {}
            }
            return
        }

        // Ignore rogue broadcasts with no valid alarm_id.
        // This solves the bug where a rogue "تنبيه / حان الوقت" notification
        // appears alongside normal alarms (like Adhan).
        if (alarmId == 0) {
            NativeLogger.logEvent(context, "alarm_skipped", mapOf("alarmId" to 0, "reason" to "missing_alarm_id"))
            return
        }

        // Widget next-prayer update (999): refresh widgets/persistent
        // bar and let onPrayerAlarmFired arm the next update. It carries
        // no title/sound and must NEVER fall through to the generic
        // notification + chaining path (it used to chain daily 00:00).
        if (alarmId == 999) {
            NativeLogger.logEvent(context, "widget_update_alarm_fired", mapOf("alarmId" to 999))
            WidgetUpdateHelper.onPrayerAlarmFired(context, -1)
            return
        }

        // ── Adhan epoch-drift guard (100-114, rule 43) ─────────────────
        // An adhan firing >10 min from the epoch it was scheduled for is
        // a stale/chained alarm (e.g. a chained 110 at midnight), never
        // a real prayer: reschedule only — no adhan, no overlay.
        if (AlarmIdPolicy.isAdhanId(alarmId)) {
            val scheduledEpoch = intent.getLongExtra("scheduled_epoch", 0L)
                .takeIf { it > 0L } ?: readScheduledEpoch(context, alarmId) ?: 0L
            val firedAtMs = System.currentTimeMillis()
            if (AlarmIdPolicy.isEpochDriftTooLarge(scheduledEpoch, firedAtMs)) {
                NativeLogger.log(
                    context,
                    "Adhan epoch guard: alarmId=$alarmId scheduledEpoch=$scheduledEpoch " +
                        "firedAt=$firedAtMs driftMs=${firedAtMs - scheduledEpoch} — " +
                        "suppressing adhan/overlay, rescheduling only",
                )
                context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
                    .edit().putBoolean("alarm_${alarmId}_active", false).apply()
                refreshFromStoredEpochs(context)
                return
            }
            if (scheduledEpoch <= 0L) {
                NativeLogger.log(
                    context,
                    "Adhan epoch guard: alarmId=$alarmId has no scheduled epoch recorded — proceeding",
                )
            }
        }

        // ── Persisted adhan duplicate gate (100-104, 110-114) ─────
        // A per-prayer time-offset change can leave two identities
        // armed for one prayer (rebuilt 101 at T-60s, stale 111 at
        // T). The in-memory queue only drops a duplicate while the
        // first is still playing/queued; after it ends or the
        // process restarts, the second played in full. This gate
        // is prefs-read only — no delay, sound still starts first
        // below and Salati still waits for unlock when locked
        // (case 33) — and it covers 111-114, which never enter the
        // sound-first branch. The marker is per prayer index, so
        // today's and tomorrow's identities share it; it is
        // written when the gate passes (adhan proceeding). Test
        // adhan 99999 has no prayer index and is exempt, as are
        // the stale 105-109 identities (swept by scheduleToday).
        val adhanPrayerIndex = AlarmIdPolicy.prayerIndexForAdhanId(alarmId)
        if (adhanPrayerIndex != null) {
            val scheduledEpoch = intent.getLongExtra("scheduled_epoch", 0L)
                .takeIf { it > 0L } ?: readScheduledEpoch(context, alarmId) ?: 0L
            val firedAtMs = System.currentTimeMillis()
            val nativePrefs = context.getSharedPreferences(
                "AzkarNativePrefs", Context.MODE_PRIVATE,
            )
            val prevEpochMs = nativePrefs.getLong(
                "adhan_last_played_${adhanPrayerIndex}_scheduled_epoch", 0L,
            )
            val prevFiredMs = nativePrefs.getLong(
                "adhan_last_played_${adhanPrayerIndex}_fired_ms", 0L,
            )
            // Fajr also checks the device-protected marker: a
            // locked DirectBoot firing could only write that copy.
            val (bootPrevEpochMs, bootPrevFiredMs) =
                if (adhanPrayerIndex == 0) {
                    DirectBootFajr.adhanLastPlayedMarker(context)
                } else {
                    0L to 0L
                }
            val isDuplicate =
                AlarmIdPolicy.isDuplicateAdhan(
                    prevEpochMs, scheduledEpoch, prevFiredMs, firedAtMs,
                ) || AlarmIdPolicy.isDuplicateAdhan(
                    bootPrevEpochMs, scheduledEpoch, bootPrevFiredMs, firedAtMs,
                )
            if (isDuplicate) {
                NativeLogger.logEvent(
                    context, "adhan_duplicate_dropped_persisted",
                    mapOf(
                        "alarmId" to alarmId,
                        "prayerIndex" to adhanPrayerIndex,
                        "scheduledEpoch" to scheduledEpoch,
                        "prevScheduledEpoch" to prevEpochMs,
                        "prevFiredMs" to prevFiredMs,
                        "bootPrevScheduledEpoch" to bootPrevEpochMs,
                        "bootPrevFiredMs" to bootPrevFiredMs,
                        "firedAt" to firedAtMs,
                    ),
                )
                nativePrefs.edit()
                    .putBoolean("alarm_${alarmId}_active", false).apply()
                return
            }
            nativePrefs.edit()
                .putLong(
                    "adhan_last_played_${adhanPrayerIndex}_scheduled_epoch",
                    scheduledEpoch,
                )
                .putLong(
                    "adhan_last_played_${adhanPrayerIndex}_fired_ms",
                    firedAtMs,
                )
                // Commit, not apply (2027-01-02 Fajr): the same-instant
                // backup twin can land in a fresh process and must
                // already see this claim, exactly like pre/iqama below.
                .commit()
            if (adhanPrayerIndex == 0) {
                DirectBootFajr.markAdhanPlayed(
                    context, scheduledEpoch, firedAtMs,
                )
            }
        }

        // ── Persisted pre/iqama duplicate gate (3000-3004, 5000-5004) ──
        // Primary (alarm-clock) and backup (exact-allow-while-idle)
        // share one epoch; Samsung deferred the alarm-clock Asr
        // iqama 118s on 2027-01-01, so whichever path lands first
        // proceeds and the late twin is dropped here, before any
        // sound/notification, with the winning path in the log.
        // Exact-epoch only: a timing edit moving the next iqama is
        // a new instance. Fajr iqama also checks/refreshes the
        // device-protected marker a locked DirectBoot firing wrote.
        if (alarmId in 3000..3004 || alarmId in 5000..5004) {
            val scheduledEpoch = intent.getLongExtra("scheduled_epoch", 0L)
                .takeIf { it > 0L } ?: readScheduledEpoch(context, alarmId) ?: 0L
            val firedAtMs = System.currentTimeMillis()
            val nativePrefs = context.getSharedPreferences(
                "AzkarNativePrefs", Context.MODE_PRIVATE,
            )
            val prevEpochMs = nativePrefs.getLong(
                "alarm_${alarmId}_last_played_scheduled_epoch", 0L,
            )
            val prevFiredMs = nativePrefs.getLong(
                "alarm_${alarmId}_last_played_fired_ms", 0L,
            )
            val (bootPrevEpochMs, bootPrevFiredMs) =
                if (alarmId == 5000) {
                    DirectBootFajr.iqamaLastPlayedMarker(context)
                } else {
                    0L to 0L
                }
            val isDuplicate =
                AlarmIdPolicy.isDuplicateSameInstant(
                    prevEpochMs, scheduledEpoch, prevFiredMs, firedAtMs,
                ) || AlarmIdPolicy.isDuplicateSameInstant(
                    bootPrevEpochMs, scheduledEpoch, bootPrevFiredMs, firedAtMs,
                )
            val deliveryPath = intent.getStringExtra(
                ExactAlarmScheduler.EXTRA_DELIVERY_PATH,
            ) ?: "unknown_legacy"
            if (isDuplicate) {
                NativeLogger.logEvent(
                    context,
                    if (alarmId in 5000..5004) {
                        "iqama_duplicate_dropped_persisted"
                    } else {
                        "pre_adhan_duplicate_dropped_persisted"
                    },
                    mapOf(
                        "alarmId" to alarmId,
                        "scheduledEpoch" to scheduledEpoch,
                        "prevScheduledEpoch" to prevEpochMs,
                        "prevFiredMs" to prevFiredMs,
                        "bootPrevScheduledEpoch" to bootPrevEpochMs,
                        "bootPrevFiredMs" to bootPrevFiredMs,
                        "firedAt" to firedAtMs,
                        "driftMs" to if (scheduledEpoch > 0L) {
                            firedAtMs - scheduledEpoch
                        } else {
                            -1L
                        },
                        "deliveryPath" to deliveryPath,
                        "reason" to "same_instant_backup_twin",
                    ),
                )
                return
            }
            // Commit, not apply: the twin can land seconds later in
            // a fresh process and must already see this marker.
            nativePrefs.edit()
                .putLong(
                    "alarm_${alarmId}_last_played_scheduled_epoch",
                    scheduledEpoch,
                )
                .putLong("alarm_${alarmId}_last_played_fired_ms", firedAtMs)
                .commit()
            if (alarmId == 5000) {
                DirectBootFajr.markIqamaPlayed(
                    context, scheduledEpoch, firedAtMs,
                )
            }
        }

        // Sound first (2026-12-29 late-adhan audit): the 110 full
        // rebuild and the widget broadcasts used to run on the
        // receiver main thread BEFORE the adhan sound/overlay, so
        // a slow rebuild delayed the Fajr itself. The rebuild now
        // runs after sound + overlay are started below.
        var adhanSoundStarted = false
        if (alarmId in 100..104 || alarmId == 110) {

            // P3-7 (Rule 28): log the scheduled trigger vs the actual fire
            // time, so a late/early adhan is distinguishable in
            // native_prayer_log.txt. Also remember the fire so
            // verifyAdhanAlarms can tell a just-fired alarm (replacement
            // in flight) from a genuinely missing one (P3-5).
            val firedAtMs = System.currentTimeMillis()
            val scheduledEpoch = readScheduledEpoch(context, alarmId)
            val driftMs = scheduledEpoch?.let { firedAtMs - it }
            NativeLogger.logEvent(
                context, "adhan_alarm_fired",
                mapOf(
                    "alarmId" to alarmId,
                    "scheduledEpoch" to (scheduledEpoch ?: 0L),
                    "firedAt" to firedAtMs,
                    "driftMs" to (driftMs ?: -1L),
                    "late" to ((driftMs ?: 0L) > 5_000L),
                    "exactAccess" to ExactAlarmScheduler.exactAccessAvailable(context),
                    "armedExact" to context.getSharedPreferences(
                        "AzkarNativePrefs", Context.MODE_PRIVATE,
                    ).getBoolean("alarm_${alarmId}_exact", true),
                ),
            )
            if (scheduledEpoch != null) {
                NativeLogger.log(context, "Adhan fired: alarmId=$alarmId scheduledEpoch=$scheduledEpoch firedAt=$firedAtMs driftMs=${firedAtMs - scheduledEpoch}")
            } else {
                NativeLogger.log(context, "Adhan fired: alarmId=$alarmId firedAt=$firedAtMs (no scheduled epoch recorded)")
            }
            // Diagnostics (Dec 9 2026, Yousef): battery level at every adhan
            // firing, so a missed prayer can be told apart from a dead phone.
            NativeLogger.log(context, "Adhan fired: ${BatteryInfo.summary(context)}")
            context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE).edit()
                .putLong("alarm_${alarmId}_last_fired_ms", firedAtMs).apply()

            // Start the adhan sound + its notification NOW, before
            // overlay construction and widget broadcasts.
            try {
                showNotification(
                    context, alarmId,
                    intent.getStringExtra("title") ?: "",
                    intent.getStringExtra("body") ?: "",
                    intent.getStringExtra("sound_name") ?: "default",
                    payload,
                    intent.getStringExtra("audio_path"),
                    intent.getStringExtra("custom_sound_name"),
                    scheduledEpoch ?: intent.getLongExtra("scheduled_epoch", 0L),
                )
                adhanSoundStarted = true
            } catch (e: Exception) {
                NativeLogger.logFailure(context, "adhan_sound_start_failed", e, mapOf("alarmId" to alarmId))
            }

            // ── Prayer Focus Overlay (شاشة التركيز) ──────────────────────────
            // PRAYER_IDS fixed: 100=Fajr, 101=Dhuhr, 102=Asr, 103=Maghrib, 104=Isha
            val focusPrayerName = when (alarmId) {
                100, 110 -> "الفجر"
                101 -> if (Calendar.getInstance().get(Calendar.DAY_OF_WEEK) == Calendar.FRIDAY) "الجمعة" else "الظهر"
                102 -> "العصر"
                103 -> "المغرب"
                104 -> "العشاء"
                else -> null
            }
            if (focusPrayerName != null) {
                try { PrayerFocusOverlay.show(context, focusPrayerName, alarmId) }
                catch (e: Exception) { NativeLogger.log(context, "PrayerFocusOverlay ERROR: ${e}") }
            }

            // Force-push widget update to beat Doze-mode throttling
            val widgetManager = android.appwidget.AppWidgetManager.getInstance(context)
            val providers = listOf(
                PrayerWidgetProvider::class.java,
                PrayerWidgetLargeProvider::class.java,
                PrayerWidgetWideProvider::class.java,
                TasbihWidgetProvider::class.java,
                DhikrWidgetProvider::class.java,
            )
            for (provider in providers) {
                val ids = widgetManager.getAppWidgetIds(
                    android.content.ComponentName(context, provider)
                )
                if (ids.isNotEmpty()) {
                    val updateIntent = Intent(context, provider).apply {
                        setAction(android.appwidget.AppWidgetManager.ACTION_APPWIDGET_UPDATE)
                        putExtra(android.appwidget.AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
                    }
                    context.sendBroadcast(updateIntent)
                }
            }
            WidgetUpdateHelper.onPrayerAlarmFired(context, alarmId)
            if (alarmId == 110) {
                NativeLogger.log(context, "AlarmReceiver: Tomorrow Fajr (110) fired — rescheduling today's prayers after sound start")
                refreshFromStoredEpochs(context)
            }
        }

        // ── Iqama fired: drift log + marker (audit) ─────────────────────
        // Iqama previously fired with no scheduled-vs-fired record at
        // all, so a late iqama (silent-gap cluster) was undiagnosable.
        if (alarmId in 5000..5004) {
            val firedAtMs = System.currentTimeMillis()
            val scheduledEpoch = intent.getLongExtra("scheduled_epoch", 0L)
                .takeIf { it > 0L } ?: readScheduledEpoch(context, alarmId) ?: 0L
            val driftMs = if (scheduledEpoch > 0L) firedAtMs - scheduledEpoch else -1L
            NativeLogger.logEvent(
                context, "iqama_alarm_fired",
                mapOf(
                    "alarmId" to alarmId,
                    "scheduledEpoch" to scheduledEpoch,
                    "firedAt" to firedAtMs,
                    "driftMs" to driftMs,
                    "late" to (driftMs > 5_000L),
                    "exactAccess" to ExactAlarmScheduler.exactAccessAvailable(context),
                    "armedExact" to context.getSharedPreferences(
                        "AzkarNativePrefs", Context.MODE_PRIVATE,
                    ).getBoolean("alarm_${alarmId}_exact", false),
                    "deliveryPath" to (intent.getStringExtra(
                        ExactAlarmScheduler.EXTRA_DELIVERY_PATH,
                    ) ?: "unknown_legacy"),
                ),
            )
            context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE).edit()
                .putLong("alarm_${alarmId}_last_fired_ms", firedAtMs).apply()

            // Salati rescue at iqama (2027-01-02 Fajr: pre-adhan and
            // iqama delivered, adhan + Salati missing, and the
            // post-Fajr verify did not surface it either). Iqama is
            // the last delivered proof of this prayer: if the adhan
            // gate never proceeded for an epoch inside the iqama
            // window and no Salati record is armed for this prayer,
            // arm/show Salati now (locked: waits for unlock). When
            // the adhan DID proceed — including a Salati the user
            // already dismissed or snoozed — the marker is present
            // and this never re-shows it. No late adhan audio.
            try {
                val prayerIndex = alarmId - 5000
                val adhanId = 100 + prayerIndex
                val nativePrefs = context.getSharedPreferences(
                    "AzkarNativePrefs", Context.MODE_PRIVATE,
                )
                val adhanEpoch = nativePrefs.getLong(
                    "adhan_last_played_${prayerIndex}_scheduled_epoch", 0L,
                )
                val adhanFiredMs = nativePrefs.getLong(
                    "adhan_last_played_${prayerIndex}_fired_ms", 0L,
                )
                val bootMarker = if (prayerIndex == 0) {
                    DirectBootFajr.adhanLastPlayedMarker(context)
                } else {
                    0L to 0L
                }
                val adhanProceeded = listOf(
                    adhanEpoch to adhanFiredMs, bootMarker,
                ).any { (epoch, fired) ->
                    epoch > 0L && fired > 0L &&
                        epoch <= scheduledEpoch &&
                        scheduledEpoch - epoch <= 60 * 60 * 1000L
                }
                val prayerName = when (prayerIndex) {
                    0 -> "الفجر"
                    1 -> if (Calendar.getInstance()
                            .get(Calendar.DAY_OF_WEEK) == Calendar.FRIDAY
                    ) "الجمعة" else "الظهر"
                    2 -> "العصر"
                    3 -> "المغرب"
                    else -> "العشاء"
                }
                val pending = PrayerFocusOverlay.peekPendingOverlay(context)
                if (!adhanProceeded && pending?.prayerName != prayerName) {
                    NativeLogger.logEvent(
                        context, "salati_rescue_at_iqama",
                        mapOf(
                            "alarmId" to alarmId,
                            "adhanId" to adhanId,
                            "prayer" to prayerName,
                            "iqamaEpoch" to scheduledEpoch,
                            "adhanLastEpoch" to adhanEpoch,
                            "adhanLastFiredMs" to adhanFiredMs,
                            "bootAdhanEpoch" to bootMarker.first,
                            "reason" to "adhan_gate_never_proceeded",
                        ),
                    )
                    PrayerFocusOverlay.show(context, prayerName, adhanId)
                }
            } catch (e: Exception) {
                NativeLogger.logFailure(
                    context, "salati_rescue_at_iqama_failed", e,
                    mapOf("alarmId" to alarmId),
                )
            }
        }

        // ── تذكير ما قبل الأذان (IDs 6000-6004) ──────────────────────────────────
        if (alarmId in 6000..6004) {
            val fp = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            if (fp.getBoolean("flutter.prayer_focus_enabled", false)) {
                val mins = getSafeInt(fp, "flutter.pre_adhan_reminder_minutes", 0)
                val name = when (alarmId) {
                    6000 -> "الفجر"; 6001 -> "الظهر"; 6002 -> "العصر"
                    6003 -> "المغرب"; else -> "العشاء"
                }
                if (mins > 0) {
                    try {
                        PrayerFocusOverlay.showPreAdhan(context, name, alarmId, mins)
                        NativeLogger.logEvent(context, "pre_adhan_overlay_alarm", mapOf("alarmId" to alarmId, "outcome" to "shown", "minutes" to mins))
                    } catch (e: Exception) {
                        NativeLogger.logFailure(context, "pre_adhan_overlay_failed", e, mapOf("alarmId" to alarmId, "minutes" to mins))
                    }
                } else {
                    NativeLogger.logEvent(context, "pre_adhan_overlay_alarm", mapOf("alarmId" to alarmId, "outcome" to "skipped", "reason" to "minutes_zero"))
                }
            } else {
                NativeLogger.logEvent(context, "pre_adhan_overlay_alarm", mapOf("alarmId" to alarmId, "outcome" to "skipped", "reason" to "feature_disabled"))
            }
            return // Overlay-only, no regular notification
        }

        // --- Original Alarm Logic (Sound/Notification) ---
        val soundName = intent.getStringExtra("sound_name") ?: "default"
        val cleanSoundNameEarly = soundName.replace(".mp3", "").lowercase().trim()
        
        // Abort early only if truly disabled. Silent notifications should proceed.
        if (cleanSoundNameEarly == "none" || cleanSoundNameEarly == "null") {
            NativeLogger.logEvent(context, "alarm_skipped", mapOf("alarmId" to alarmId, "reason" to "sound_none_or_null", "chaining" to "skipped"))
            return
        }
        
        val isFriday = Calendar.getInstance().get(Calendar.DAY_OF_WEEK) == Calendar.FRIDAY
        val prayerNameFallback = when {
            alarmId == 100 || alarmId == 110 || alarmId == 1000 || alarmId == 3000 || alarmId == 4000 || alarmId == 5000 -> "الفجر"
            alarmId == 101 || alarmId == 111 || alarmId == 1001 || alarmId == 3001 || alarmId == 4001 || alarmId == 5001 -> if (isFriday) "الجمعة" else "الظهر"
            alarmId == 102 || alarmId == 112 || alarmId == 1002 || alarmId == 3002 || alarmId == 4002 || alarmId == 5002 -> "العصر"
            alarmId == 103 || alarmId == 113 || alarmId == 1003 || alarmId == 3003 || alarmId == 4003 || alarmId == 5003 -> "المغرب"
            alarmId == 104 || alarmId == 114 || alarmId == 1004 || alarmId == 3004 || alarmId == 4004 || alarmId == 5004 -> "العشاء"
            else -> null
        }

        val fallbackTitle = if (prayerNameFallback != null) {
            when {
                alarmId >= 5000 -> "إقامة صلاة $prayerNameFallback"
                alarmId >= 4000 -> "أذان صلاة $prayerNameFallback"
                alarmId >= 3000 -> "تنبيه موعد $prayerNameFallback"
                else -> "صلاة $prayerNameFallback"
            }
        } else {
            RuqyahAlarmFallback.forAlarmId(alarmId)?.title ?: when (alarmId) {
                1 -> "لا تنس أذكار الصباح، مفتاح البركة والنشاط"
                2 -> "الرقية الشرعية"
                3 -> "اجعل لسانك رطباً بذكر الله في المساء 💙"
                2000 -> "اغتنم وقت السحر بالدعاء 💙"
                2001 -> "اغتنم وقت السحر بالدعاء 💙"
                2002 -> "اغتنم وقت السحر بالدعاء 💙"
                732 -> "صلاة الضحى"
                736 -> "وقت الشروق"
                in 2900..2904, in 2910..2914 -> "أذكار بعد الصلاة"
                else -> ""
            }
        }

        val fallbackBody = if (prayerNameFallback != null) {
            when {
                // 1. Iqama Messages
                alarmId >= 5000 -> when (prayerNameFallback) {
                    "الفجر" -> "تقام الآن صلاة الفجر .. أفلح من صلى"
                    else -> "تقام الآن صلاة $prayerNameFallback .. استووا واعتدلوا"
                }
                // 2. Adhan/Prayer Messages (Wisdoms)
                alarmId >= 4000 || alarmId < 3000 -> when (prayerNameFallback) {
                    "الفجر" -> "من صلى الفجر في جماعة فهو في ذمة الله"
                    "الشروق" -> "حان الآن وقت شروق الشمس"
                    "الظهر" -> "لا تجعل عملك يلهيك عن أداء الصلاة"
                    "العصر" -> "حافظوا على الصلوات والصلاة الوسطى"
                    "المغرب" -> "لا يزال الناس بخير ما عجلوا الفطر"
                    "العشاء" -> "صلاة العشاء في جماعة كقيام نصف الليل"
                    else -> "حان الآن موعد صلاة $prayerNameFallback"
                }
                // 3. Pre-prayer Messages
                alarmId >= 3000 -> "الدعاء لا يرد بين الأذان والإقامة .. استعد للصلاة"
                else -> "حان الآن موعد صلاة $prayerNameFallback"
            }
        } else {
            RuqyahAlarmFallback.forAlarmId(alarmId)?.body ?: when (alarmId) {
                1 -> "أذكار الصباح تفتح لك أبواب الرزق والطمأنينة."
                2 -> "حصن نفسك الآن بالرقية الشرعية"
                3 -> "اللهم اجعل في هذا المساء نوراً في قلوبنا، وصفاءً في أرواحنا، وبركةً في أرزاقنا."
                2000 -> "هذا الليل أوسع من حزنك، توضأ، واغسل شحوبك، زمل قلبك الباكي قرآناً."
                2001 -> "هذا الليل أوسع من حزنك، توضأ، واغسل شحوبك، زمل قلبك الباكي قرآناً."
                2002 -> "هذا الليل أوسع من حزنك، توضأ، واغسل شحوبك، زمل قلبك الباكي قرآناً."
                732 -> "صلاة الأوابين .. حان الآن موعد صلاة الضحى"
                736 -> "حان الآن وقت الشروق"
                in 2900..2904, in 2910..2914 -> "لا تنس أذكار بعد الصلاة"
                else -> ""
            }
        }

        var title = (intent.getStringExtra("title") ?: fallbackTitle).trim().take(250)
        var body = (intent.getStringExtra("body") ?: fallbackBody).trim().take(500)
        // payload variable already extracted above
        val rawAudioPath = intent.getStringExtra("audio_path")
        val audioPath = if (rawAudioPath != null && (rawAudioPath.contains("..") || rawAudioPath.contains("\u0000"))) {
            null
        } else {
            rawAudioPath
        }
        val customSoundName = intent.getStringExtra("custom_sound_name")?.replace("..", "")?.take(100)
        
        if (payload.startsWith("khatma_")) {
            val parts = payload.split("_")
            if (parts.size >= 2) {
                val khatmaId = parts[1]
                if (!KhatmaHelper.isKhatmaValid(context, khatmaId)) {
                    NativeLogger.log(context, "AlarmReceiver: Dropping khatma notification since khatma_khatmaId was deleted.")
                    // Deleted khatma: kill the sequence and deactivate
                    // so rescheduleAllAlarms cannot resurrect it.
                    context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
                        .edit().putBoolean("alarm_${alarmId}_active", false).apply()
                    return
                }
                val delayText = KhatmaHelper.getDelayText(context, khatmaId)
                body = delayText + body
            }
        }

        if (title.isNotEmpty() && body.isNotEmpty()) {
            val year = intent.getIntExtra("year", -1)
            val month = intent.getIntExtra("month", -1)
            val day = intent.getIntExtra("day", -1)

            if (year != -1 && month != -1 && day != -1) {
                val intendedCal = Calendar.getInstance().apply {
                    set(Calendar.YEAR, year)
                    set(Calendar.MONTH, month - 1)
                    set(Calendar.DAY_OF_MONTH, day)
                    set(Calendar.HOUR_OF_DAY, intent.getIntExtra("hour", 0))
                    set(Calendar.MINUTE, intent.getIntExtra("minute", 0))
                    set(Calendar.SECOND, 0)
                    set(Calendar.MILLISECOND, 0)
                }
                
                // If the alarm fired more than 1 hour late (e.g. phone was off or Doze mode), drop it
                // to prevent stale notifications (like Friday's notification arriving on Saturday).
                // For repeating interval alarms, they will be rescheduled correctly by the chaining logic.
                if (System.currentTimeMillis() - intendedCal.timeInMillis > 3600000L) {
                    NativeLogger.log(context, "Notification skipped: type=${NotificationLogPolicy.typeFor(alarmId, payload, title)} alarmId=$alarmId title=$title reason=stale_over_1h scheduledFor=${java.time.Instant.ofEpochMilli(intendedCal.timeInMillis)}")
                    // We don't return here completely! We must still run the chaining logic below 
                    // so the NEXT occurrence gets scheduled!
                    val chainSoundName = soundName
                    val chainPayload = payload
                    val chainCustomSoundName = customSoundName
                    handleAlarmChaining(context, intent, alarmId, chainSoundName, title, body, chainPayload, audioPath)
                    return
                }
            }

            // ── Quiet Hours Gate for Salawat and Takbeerat ──
            var skipNotif = isNotificationExplicitlyDisabled(context, alarmId, soundName)
            if (!skipNotif) {
                if (alarmId == 950 || alarmId in 8000..8999) {
                    // Salawat range (8000+) uses general quiet_hours — Rule 19:
                    // only when the quiet-hours toggle is ON. The toggle
                    // lives in the Salawat dialog (More screen); an absent
                    // pref defaults to ON. An explicitly-set false is
                    // still honoured.
                    if (isInQuietHours(context, "quiet_hours", defaultEnabled = true)) {
                        skipNotif = true
                    }
                } else if (alarmId in 9000..9199) {
                    // Takbeerat range uses takbeerat_quiet_hours — the
                    // toggle lives in the Takbeerat card (Alarms screen);
                    // an absent pref defaults to ON, like Salawat.
                    if (isInQuietHours(context, "takbeerat_quiet_hours", defaultEnabled = true)) {
                        skipNotif = true
                    }
                } else if (alarmId in 10000..10011) {
                    // Custom reminders (Raddid #6) use the general
                    // quiet_hours window, exactly like Salawat (8000-8999)
                    // above: same toggle + hours mechanism, same
                    // absent-toggle default (ON). NOTE: AI_RULES.md Rule 19
                    // lists quiet hours for Salawat & Takbeerat only; the
                    // Raddid #6 task explicitly extends the Salawat window
                    // to custom reminders.
                    if (isInQuietHours(context, "quiet_hours", defaultEnabled = true)) {
                        skipNotif = true
                    }
                }
            }

            // --- Backward Compatibility for Ghost Salawat Alarms ---
            var finalSoundName = soundName
            var finalPayload = payload
            var finalCustomSoundName = customSoundName
            var finalAudioPath = audioPath
            // Non-adhan keeps its original sound (or user's custom
            // file); a stored muezzin id must never play the adhan
            // for pre-prayer/iqama.
            NonAdhanSoundPolicy.fallbackForAlarm(alarmId)?.let { fallback ->
                val sanitized = NonAdhanSoundPolicy.sanitize(finalSoundName, fallback)
                if (sanitized != finalSoundName) {
                    NativeLogger.log(context, "AlarmReceiver: non-adhan sound sanitized alarmId=$alarmId from=$finalSoundName to=$sanitized")
                }
                finalSoundName = sanitized
                finalCustomSoundName = sanitized
                if (NonAdhanSoundPolicy.isCustom(sanitized)) {
                    val key = NonAdhanSoundPolicy.customPathKeyForAlarm(alarmId)
                    val path = key?.let {
                        context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE).getString(it, null)
                    }
                    if (!path.isNullOrEmpty() && java.io.File(path).exists()) {
                        finalAudioPath = path
                    } else {
                        finalSoundName = fallback
                        finalCustomSoundName = fallback
                        finalAudioPath = null
                    }
                }
            }
            if (alarmId in 8000..8999) {
                finalPayload = "salawat"
            }

            // Pre-prayer reminder catch-up gate (Yousef 2026-12-19):
            // delivered late with <5min to the prayer => cancel it.
            if (!skipNotif && alarmId in 3000..3004) {
                val prayerMs = try {
                    val times = NativePrayerManager.calculatePrayerTimes(context)
                    when (alarmId) {
                        3000 -> times?.fajr?.time
                        3001 -> times?.dhuhr?.time
                        3002 -> times?.asr?.time
                        3003 -> times?.maghrib?.time
                        else -> times?.isha?.time
                    }
                } catch (e: Exception) {
                    null
                }
                if (prayerMs != null &&
                    !PrePrayerReminderPolicy.shouldShow(System.currentTimeMillis(), prayerMs)
                ) {
                    skipNotif = true
                    NativeLogger.log(
                        context,
                        "AlarmReceiver: cancelling late pre-prayer reminder alarmId=$alarmId " +
                            "remainingMs=${prayerMs - System.currentTimeMillis()}",
                    )
                }
            }

            if (!skipNotif) {
                // No "Notification Fired" line here: PrayerNotificationService
                // logs the single fired line with payload/sound/reason.
                // Diagnostics (Dec 9 2026, Yousef): battery level at every
                // pre-adhan reminder (3000-3004), the last proof the phone
                // was alive before a prayer.
                if (alarmId in 3000..3004) {
                    NativeLogger.log(context, "Pre-adhan fired: ${BatteryInfo.summary(context)}")
                }
                if (adhanSoundStarted) {
                    NativeLogger.logEvent(context, "adhan_sound_already_started", mapOf("alarmId" to alarmId, "reason" to "sound_first_path"))
                } else {
                    showNotification(
                        context, alarmId, title, body, finalSoundName,
                        finalPayload, finalAudioPath, finalCustomSoundName,
                        intent.getLongExtra("scheduled_epoch", 0L),
                    )
                }
            } else {
                NativeLogger.log(context, "Notification skipped: type=${NotificationLogPolicy.typeFor(alarmId, finalPayload, title)} alarmId=$alarmId title=$title reason=disabled_or_quiet_hours sound=$finalSoundName")
            }
        } else {
            NativeLogger.logEvent(context, "notification_skipped", mapOf("alarmId" to alarmId, "reason" to "empty_title_or_body", "titleEmpty" to title.isEmpty(), "bodyEmpty" to body.isEmpty()))
        }

        // Use the fixed soundName and payload for chaining
        var chainSoundName = soundName
        var chainPayload = payload
        var chainCustomSoundName = customSoundName
        if (alarmId in 8000..8999) {
            chainPayload = "salawat"
        }

        handleAlarmChaining(context, intent, alarmId, chainSoundName, title, body, chainPayload, audioPath)

        // Iqama chaining: the fired iqama ID is a dated one-shot
        // (chaining NONE above deactivated it) and tomorrow's same
        // iqama was only armed by the next scheduleToday/midnight —
        // a lost midnight refresh silently dropped it. Rebuild now
        // (forced) so the next iqama is armed from this firing.
        // Guard: a rebuild while this iqama's epoch is still future
        // would re-arm the SAME iqama and fire it twice.
        if (alarmId in 5000..5004) {
            val scheduledEpoch = intent.getLongExtra("scheduled_epoch", 0L)
                .takeIf { it > 0L } ?: readScheduledEpoch(context, alarmId) ?: 0L
            if (scheduledEpoch > System.currentTimeMillis() + 1_000L) {
                NativeLogger.logEvent(
                    context, "iqama_chain_next_skipped",
                    mapOf("alarmId" to alarmId, "scheduledEpoch" to scheduledEpoch, "reason" to "fired_early_rebuild_would_rearm_same_iqama"),
                )
            } else {
                try {
                    NativePrayerScheduler.scheduleToday(context, force = true, reason = "iqama_fired_chain_next")
                    NativeLogger.logEvent(
                        context, "iqama_chain_next_queued",
                        mapOf("alarmId" to alarmId),
                    )
                    NativePrayerScheduler.enqueueSchedulingWork(context) {
                        NativeLogger.logEvent(
                            context, "iqama_chain_next_completed",
                            mapOf(
                                "alarmId" to alarmId,
                                "missingIqamaAlarms" to NativePrayerScheduler.verifyIqamaAlarms(context, applyFiredGrace = true).toString(),
                                "inexactIqamaAlarms" to NativePrayerScheduler.inexactIqamaAlarms(context).toString(),
                            ),
                        )
                    }
                } catch (e: Exception) {
                    NativeLogger.logFailure(context, "iqama_chain_next_failed", e, mapOf("alarmId" to alarmId))
                }
            }
        }
    }

    private fun isNotificationExplicitlyDisabled(context: Context, alarmId: Int, soundName: String): Boolean {
        val cleanSoundName = soundName.replace(".mp3", "").lowercase().trim()
        if (cleanSoundName == "none" || cleanSoundName == "null" || cleanSoundName.isEmpty()) return true

        val fp = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)

        if (RuqyahAlarmFallback.shouldSuppressWhenDisabled(
                alarmId,
                fp.getBoolean("flutter.azkar_ruqyah_enabled", false),
            )
        ) return true

        // NOTE (Fajr adhan P0): the prayer-owned IDs below are intentionally
        // NOT gated on the legacy notif_* bools here. NativePrayerScheduler
        // is the single source of truth for the adhan/pre/sunrise/duha
        // enable (adhan_mode_<Name> / pre_mode_<Name> / sunrise_mode /
        // duha_mode_notif, with the legacy bool only as a fallback when no
        // mode was ever saved): when the mode is "none" the scheduler
        // cancels the alarm, so an alarm that fires was enabled. A stale
        // legacy bool (e.g. notif_prayer_fajr == false left over from an
        // older settings screen) used to drop the firing adhan here even
        // though the scheduler had scheduled it. Only alarms owned by other
        // schedulers (azkar, qiyam) keep their legacy-bool gate below.
        when (alarmId) {
            1 -> if (fp.contains("flutter.notif_azkar_morning") && !fp.getBoolean("flutter.notif_azkar_morning", true)) return true
            3 -> if (fp.contains("flutter.notif_azkar_evening") && !fp.getBoolean("flutter.notif_azkar_evening", true)) return true

            // After-prayer azkar (2900..2904, 2910..2914): a stale alarm
            // armed while enabled must never fire after the user turns it
            // off (mode "none" or the legacy bool), even if the cancel
            // pass has not run yet.
            in 2900..2904, in 2910..2914 -> if (
                !AfterPrayerAzkarPolicy.isEnabled(
                    fp.getString(AfterPrayerAzkarPolicy.MODE_KEY, null),
                    if (fp.contains(AfterPrayerAzkarPolicy.ENABLED_KEY)) {
                        fp.getBoolean(AfterPrayerAzkarPolicy.ENABLED_KEY, true)
                    } else {
                        null
                    },
                )
            ) return true

            2000, 2001, 2002 -> if (fp.contains("flutter.notif_qiyam") && !fp.getBoolean("flutter.notif_qiyam", false)) return true

            // Suhoor/iftar dated one-shots (400-429): honour the toggles
            // at fire time so a stale alarm cannot fire after the user
            // turns suhoor/iftar off (or leaves Ramadan/all-year mode).
            // 400-409 = iftar, 410-419 = suhoor (420-429 legacy spare,
            // gated on either toggle being explicitly off).
            in 400..409 -> if (fp.contains("flutter.iftar_alarm") && !fp.getBoolean("flutter.iftar_alarm", false)) return true
            in 410..419 -> if (fp.contains("flutter.suhoor_alarm") && !fp.getBoolean("flutter.suhoor_alarm", false)) return true
            in 420..429 -> if (
                (fp.contains("flutter.iftar_alarm") && !fp.getBoolean("flutter.iftar_alarm", false)) ||
                (fp.contains("flutter.suhoor_alarm") && !fp.getBoolean("flutter.suhoor_alarm", false))
            ) return true

            // Fasting reminders: a stale alarm scheduled while the toggle
            // was ON must not fire after the user turns it OFF (the Dart
            // scheduler cancels it on the next foreground rebuild, but a
            // background isolate cannot cancel — this is the safety net).
            // 2407 = Monday (Sunday night), 2453 = Thursday (Wednesday
            // night), 2501..2507 = white days (2500 + target weekday).
            2407 -> if (fp.contains("flutter.notif_fasting_monday") && !fp.getBoolean("flutter.notif_fasting_monday", true)) return true
            2453 -> if (fp.contains("flutter.notif_fasting_thursday") && !fp.getBoolean("flutter.notif_fasting_thursday", true)) return true
            in 2501..2507 -> if (fp.contains("flutter.notif_fasting_white_days") && !fp.getBoolean("flutter.notif_fasting_white_days", true)) return true

            // Whole fasting range (2400-2549), including stale IDs from
            // older schemes (2450/2452 etc.): a stale alarm must never
            // fire when every fasting toggle is off. Current IDs above
            // keep their specific toggle; this is the range safety net.
            in 2400..2549 -> if (
                fp.contains("flutter.notif_fasting_monday") && !fp.getBoolean("flutter.notif_fasting_monday", true) &&
                fp.contains("flutter.notif_fasting_thursday") && !fp.getBoolean("flutter.notif_fasting_thursday", true) &&
                fp.contains("flutter.notif_fasting_white_days") && !fp.getBoolean("flutter.notif_fasting_white_days", true)
            ) return true

            // Qiyam / first-third / midnight (2550-2699, current
            // 2551-2557 / 2600-2602 / 2650-2652 plus stale IDs): honour
            // the mode prefs at fire time, legacy bools as fallback.
            in 2550..2699 -> {
                val qiyamOff = (fp.getString("flutter.adhan_mode_Last_third", null) ?: if (fp.getBoolean("flutter.notif_qiyam", false)) "sound" else "none") == "none"
                val firstOff = (fp.getString("flutter.adhan_mode_First_third", null) ?: if (fp.getBoolean("flutter.notif_first_third", false)) "silent_notif" else "none") == "none"
                val midnightOff = (fp.getString("flutter.adhan_mode_Midnight", null) ?: if (fp.getBoolean("flutter.notif_midnight", false)) "silent_notif" else "none") == "none"
                val off = when (alarmId) {
                    in 2600..2649 -> firstOff
                    in 2650..2699 -> midnightOff
                    else -> qiyamOff
                }
                if (off) return true
            }
        }
        return false
    }

    private fun isInQuietHours(context: Context, prefix: String, ignoreEnabledFlag: Boolean = false, defaultEnabled: Boolean = false): Boolean {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        // The toggle pref is only honoured when it actually exists: a plain
        // getBoolean(default) would let an absent twin key override an
        // explicitly-set false. When neither key exists, fall back to
        // defaultEnabled (true for Salawat — no switch in settings, so the
        // hours imply ON; false for Takbeerat, its pre-existing default).
        val hasToggle = prefs.contains("flutter.${prefix}_enabled") || prefs.contains("${prefix}_enabled")
        val isEnabled = if (hasToggle) {
            prefs.getBoolean("flutter.${prefix}_enabled", false) || prefs.getBoolean("${prefix}_enabled", false)
        } else {
            defaultEnabled
        }
        if (!isEnabled && !ignoreEnabledFlag) return false
        
        // Flutter's shared_preferences stores ints as Longs on Android.
        // Reading as getInt() will crash if the value was saved by Flutter.
        // We use allKeys to check the actual type or use a helper.
        fun getSafeInt(key: String, def: Int): Int {
            return try {
                if (prefs.contains(key)) {
                    val v = prefs.all[key]
                    if (v is Long) v.toInt()
                    else if (v is Int) v
                    else def
                } else def
            } catch (e: Exception) {
                def
            }
        }

        val startHour = getSafeInt("flutter.${prefix}_start_hour", 23)
        val startMin = getSafeInt("flutter.${prefix}_start_minute", 0)
        val endHour = getSafeInt("flutter.${prefix}_end_hour", 7)
        val endMin = getSafeInt("flutter.${prefix}_end_minute", 0)

        val cal = Calendar.getInstance()
        val nowTime = cal.get(Calendar.HOUR_OF_DAY) + cal.get(Calendar.MINUTE) / 60.0
        val startTime = startHour + startMin / 60.0
        val endTime = endHour + endMin / 60.0

        return if (startTime <= endTime) {
            nowTime >= startTime && nowTime < endTime
        } else {
            nowTime >= startTime || nowTime < endTime
        }
    }

    private fun rescheduleAllAlarms(context: Context) {
        // Legacy IDs are cancelled + wiped first so they can never be
        // resurrected below (rule 43).
        try {
            val wiped = AlarmIdPolicy.cancelAndWipe(context, AlarmIdPolicy.legacySweepIds)
            if (wiped > 0) {
                NativeLogger.log(context, "rescheduleAllAlarms: legacy sweep wiped $wiped alarm(s)")
            }
        } catch (e: Exception) {
            NativeLogger.log(context, "rescheduleAllAlarms legacy sweep failed: ${e.message}")
        }
        val prefs = context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
        val allEntries = prefs.all

        for ((key, value) in allEntries) {
            // We look for keys like "alarm_123_active" where value is true
            if (key.startsWith("alarm_") && key.endsWith("_active") && value == true) {
                try {
                    val idStr = key.substring(6, key.length - 7)
                    val id = idStr.toIntOrNull() ?: continue

                    // Owner filter: native-owned IDs (adhan/pre/iqama/
                    // overlay/sunrise/duha/widget/midnight/self-checks)
                    // are re-armed by their own scheduler, and legacy/
                    // stale IDs are dead. Rebuilding them here armed
                    // 110 next to 100 for the same Fajr (duplicate).
                    if (!AlarmIdPolicy.mayRescheduleFromPrefs(id)) {
                        continue
                    }

                    val hour = getSafeInt(prefs, "alarm_${id}_hour", 6)
                    val minute = getSafeInt(prefs, "alarm_${id}_minute", 0)
                    val savedSound = prefs.getString("alarm_${id}_sound", null)
                    val soundName = savedSound ?: if (id in 100..105) "nafis" else "default"
                    val customSound = prefs.getString("alarm_${id}_custom_sound", null)
                    
                    val ruqyahFallback = RuqyahAlarmFallback.forAlarmId(id)
                    val fallbackTitle = ruqyahFallback?.title ?: when (id) {
                        100 -> "صلاة الفجر"
                        101 -> "وقت الشروق"
                        102 -> "صلاة الظهر"
                        103 -> "صلاة العصر"
                        104 -> "صلاة المغرب"
                        105 -> "صلاة العشاء"
                        else -> ""
                    }
                    val fallbackBody = ruqyahFallback?.body ?: when (id) {
                        100 -> "حان الآن موعد صلاة الفجر"
                        101 -> "حان الآن وقت الشروق"
                        102 -> "حان الآن موعد صلاة الظهر"
                        103 -> "حان الآن موعد صلاة العصر"
                        104 -> "حان الآن موعد صلاة المغرب"
                        105 -> "حان الآن موعد صلاة العشاء"
                        else -> ""
                    }
                    
                    val title = prefs.getString("alarm_${id}_title", fallbackTitle)
                    val body = prefs.getString("alarm_${id}_body", fallbackBody)
                    val payload = prefs.getString("alarm_${id}_payload", null)
                    val audioPath = prefs.getString("alarm_${id}_audioPath", null)
                    val interval = getSafeInt(prefs, "alarm_${id}_interval", 0)

                    val year = getSafeInt(prefs, "alarm_${id}_year", -1)
                    val month = getSafeInt(prefs, "alarm_${id}_month", -1)
                    val day = getSafeInt(prefs, "alarm_${id}_day", -1)
                    val allowedDays = prefs.getString("alarm_${id}_allowed_days", null)
                    val seasonEnd = prefs.getLong("alarm_${id}_season_end", 0L).takeIf { it > 0L }

                    // Drop + deactivate past dated one-shots instead of
                    // re-arming them (interval chains catch up by
                    // interval and are exempt).
                    if (interval <= 0 && year != -1 && month != -1 && day != -1) {
                        val datedCal = Calendar.getInstance().apply {
                            set(Calendar.YEAR, year)
                            set(Calendar.MONTH, month - 1)
                            set(Calendar.DAY_OF_MONTH, day)
                            set(Calendar.HOUR_OF_DAY, hour)
                            set(Calendar.MINUTE, minute)
                            set(Calendar.SECOND, 0)
                            set(Calendar.MILLISECOND, 0)
                        }
                        if (datedCal.timeInMillis <= System.currentTimeMillis()) {
                            prefs.edit().putBoolean("alarm_${id}_active", false).apply()
                            NativeLogger.log(context, "rescheduleAllAlarms: dropped past dated alarm $id (${datedCal.timeInMillis})")
                            continue
                        }
                    }

                    MainActivity.scheduleAlarm(context, id, year, month, day, hour, minute, soundName, title, body, payload, false, audioPath, interval, customSound, allowedDays, seasonEnd)
                } catch (e: Exception) {
                    NativeLogger.logFailure(context, "alarm_reschedule_failed", e)
                }
            }
        }

        // Restore a pending Prayer Focus snooze (reboot / package-replace /
        // midnight path) — see restorePendingSnooze below.
        restorePendingSnooze(context)
    }

    /**
     * Restores a pending Prayer Focus snooze after boot / package-replace.
     * PrayerFocusOverlay persists the snooze under these EXACT keys in BOTH
     * AzkarNativePrefs and FlutterSharedPreferences (always together);
     * AzkarNativePrefs is read first since this path already opens it.
     * Rebuilds the identical PendingIntent the overlay scheduled
     * (requestCode 8888, same extras) with setAlarmClock when the trigger
     * time is still in the future; clears the keys when it has passed so a
     * stale snooze can never fire late.
     */
    private fun restorePendingSnooze(context: Context) {
        try {
            val prefsFiles = listOf(
                context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE),
                context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE),
            )
            var triggerMs = 0L
            var prayerName: String? = null
            var alarmId = 100
            var found = false
            for (prefs in prefsFiles) {
                if (prefs.getBoolean("snooze_pending", false)) {
                    triggerMs = prefs.getLong("snooze_trigger_ms", 0L)
                    prayerName = prefs.getString("snooze_prayer_name", null)
                    alarmId = try {
                        prefs.getInt("snooze_alarm_id", 100)
                    } catch (e: Exception) {
                        (prefs.all["snooze_alarm_id"] as? Number)?.toInt() ?: 100
                    }
                    found = true
                    break
                }
            }
            if (!found) return

            val now = System.currentTimeMillis()
            if (triggerMs <= now) {
                // Trigger already passed (phone was off past the snooze):
                // drop it so it never fires late.
                for (prefs in prefsFiles) {
                    prefs.edit()
                        .remove("snooze_pending")
                        .remove("snooze_prayer_name")
                        .remove("snooze_alarm_id")
                        .remove("snooze_trigger_ms")
                        .apply()
                }
                NativeLogger.log(context, "AlarmReceiver: cleared expired pending snooze (trigger $triggerMs <= now $now)")
                return
            }

            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            val intent = Intent(context, AlarmReceiver::class.java).apply {
                putExtra("is_snooze_overlay", true)
                putExtra("payload", "snooze_focus_overlay")
                putExtra("snooze_prayer_name", prayerName)
                putExtra("snooze_alarm_id", alarmId)
                putExtra("alarm_id", 8888)
            }
            val pendingIntent = PendingIntent.getBroadcast(
                context, 8888, intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            val outcome = ExactAlarmScheduler.schedule(context, triggerMs, pendingIntent)
            NativeLogger.log(context, "AlarmReceiver: restored pending snooze for $prayerName (alarmId $alarmId) at $triggerMs exact=${outcome.exact} method=${outcome.method}")
        } catch (e: Exception) {
            NativeLogger.log(context, "AlarmReceiver: restorePendingSnooze failed: ${e.message}")
        }
    }

    private fun rescheduleAzkar(context: Context) {
        try {
            NativeAzkarScheduler.scheduleAzkar(context)
        } catch (error: Exception) {
            NativeLogger.log(
                context,
                "Unable to restore Azkar/Ruqyah alarms: ${error.message}",
            )
        }
    }

    private fun handleAlarmChaining(context: Context, intent: Intent, alarmId: Int, soundName: String, title: String, body: String, payload: String, audioPath: String?) {
        val prefs = context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
        // ... (rest of the method unchanged)

        if (AfterPrayerAzkarPolicy.isAfterPrayerAzkarId(alarmId)) {
            // After-prayer azkar are dated one-shots (prayer time + delay
            // moves daily), so they cannot chain at a fixed clock time.
            // Top up the two-day window after each firing; this also runs
            // when the notification itself was skipped/stale, and
            // scheduleAzkar re-checks the toggle, so a disabled reminder
            // stays cancelled. Wird is left to its own passes.
            prefs.edit().putBoolean("alarm_${alarmId}_active", false).apply()
            try {
                NativeAzkarScheduler.scheduleAzkar(context, scheduleWirdAfter = false)
            } catch (error: Exception) {
                NativeLogger.log(
                    context,
                    "After-prayer azkar top-up failed: ${error.message}",
                )
            }
            return
        }

        // Allowlist only (rule 43): everything else is a dated one-shot.
        // Deactivate it so rescheduleAllAlarms can never resurrect it;
        // its owning scheduler re-arms the next occurrence.
        if (AlarmIdPolicy.chainingFor(alarmId) == AlarmIdPolicy.Chaining.NONE) {
            prefs.edit().putBoolean("alarm_${alarmId}_active", false).apply()
            return
        }

        if (alarmId in 6..8) {
            val isActive = prefs.getBoolean("alarm_${alarmId}_active", true)
            if (!isActive) return
            val hour = intent.getIntExtra("hour", 0)
            val minute = intent.getIntExtra("minute", 0)
            val cal = Calendar.getInstance().apply { add(Calendar.DAY_OF_YEAR, 7) }
            MainActivity.scheduleAlarm(
                context, alarmId,
                cal.get(Calendar.YEAR), cal.get(Calendar.MONTH) + 1, cal.get(Calendar.DAY_OF_MONTH),
                hour, minute, soundName, title, body, payload, false, audioPath, 0
            )
            return
        } else if (alarmId in AlarmIdPolicy.dailyIds) {
            // Daily azkar/ruqyah only (1, 3, 4, 5). The old "<1000"
            // default chained 110/400-429/999 daily at 00:00.
            val isActive = prefs.getBoolean("alarm_${alarmId}_active", true)
            if (!isActive) return

            val hour = intent.getIntExtra("hour", 0)
            val minute = intent.getIntExtra("minute", 0)
            val interval = intent.getIntExtra("interval_minutes", 0)
            MainActivity.scheduleAlarm(context, alarmId, -1, -1, -1, hour, minute, soundName, title, body, payload, true, audioPath, interval)
        } else if (alarmId == 950 || alarmId in 8000..8999 || alarmId in 9000..9199) {
            val isActive = prefs.getBoolean("alarm_${alarmId}_active", true)
            if (!isActive) return

            val interval = intent.getIntExtra("interval_minutes", 0)
            if (interval > 0) {
                val durationMs = soundDurationMs(context, soundName, audioPath)

                // Rule 20: Cancel repeat if interval <= duration
                if (interval * 60000L <= durationMs) {
                    NativeLogger.log(context, "AlarmReceiver: Dropping repeat alarm $alarmId because interval ($interval min) <= duration (${durationMs/1000} sec)")
                    prefs.edit().putBoolean("alarm_${alarmId}_active", false).apply()
                    return
                }

                val cal = Calendar.getInstance()
                
                // Use the intended trigger time as base to prevent drift
                val triggerYear = intent.getIntExtra("year", cal.get(Calendar.YEAR))
                val triggerMonth = intent.getIntExtra("month", cal.get(Calendar.MONTH) + 1)
                val triggerDay = intent.getIntExtra("day", cal.get(Calendar.DAY_OF_MONTH))
                val triggerHour = intent.getIntExtra("hour", cal.get(Calendar.HOUR_OF_DAY))
                val triggerMinute = intent.getIntExtra("minute", cal.get(Calendar.MINUTE))
                
                cal.set(triggerYear, triggerMonth - 1, triggerDay, triggerHour, triggerMinute, 0)
                cal.set(Calendar.MILLISECOND, 0)
                
                // Add interval
                cal.add(Calendar.MINUTE, interval)
                
                // If the calculated next time is already in the past, keep adding interval 
                // until we find the next future occurrence (prevents 'notification storm' on wake)
                val now = Calendar.getInstance()
                while (cal.before(now)) {
                    cal.add(Calendar.MINUTE, interval)
                }

                // SALAWAT WEEKDAYS (Defect 2): allowed_days is a comma list
                // of Dart weekdays (Mon=1..Sun=7, DateTime.weekday) passed
                // through from scheduleSalawatReminders. The chain used to
                // reschedule every interval unconditionally, so salawat
                // fired daily even when the user picked e.g. Friday only.
                // Advance whole days (same clock time) until the next
                // allowed weekday instead of firing on a disallowed day.
                // Takbeerat (9000-9199) carries no allowed_days and skips this.
                val allowedDaysRaw = intent.getStringExtra("allowed_days")
                advanceToAllowedWeekday(context, alarmId, cal, allowedDaysRaw)

                // Rule 20 (repetition collision): if this repeat lands on
                // another notification, the other one fires first and the
                // repeat is delayed until after it. If the interval is
                // shorter than the other notification's sound, this
                // occurrence is skipped and the chain continues from the
                // next interval (the chain is never dropped outright).
                val seasonEndEpoch = intent.getLongExtra("season_end_epoch", 0L).takeIf { it > 0L }
                val ownDurationMs = if (durationMs > 0) durationMs else 120_000L
                var attempts = 0
                while (attempts < 3) {
                    val clash = findClashingAlarm(context, alarmId, cal.timeInMillis, ownDurationMs)
                    if (clash == null) break
                    val (otherId, otherEpoch, otherDurationMs) = clash
                    if (interval * 60000L <= otherDurationMs) {
                        NativeLogger.log(context, "AlarmReceiver: Skipping repeat $alarmId — interval ($interval min) <= clashing alarm $otherId sound (${otherDurationMs / 1000} sec)")
                        cal.add(Calendar.MINUTE, interval)
                        advanceToAllowedWeekday(context, alarmId, cal, allowedDaysRaw)
                        attempts++
                        continue
                    }
                    val delayed = otherEpoch + otherDurationMs + 60_000L
                    if (seasonEndEpoch != null && delayed >= seasonEndEpoch) {
                        // Delay would pass the season end: keep the
                        // original time (the fire-time season check drops
                        // it if it is past by then).
                        break
                    }
                    NativeLogger.log(context, "AlarmReceiver: Delaying repeat $alarmId past clashing alarm $otherId (new time ${java.util.Date(delayed)})")
                    cal.timeInMillis = delayed
                    advanceToAllowedWeekday(context, alarmId, cal, allowedDaysRaw)
                    attempts++
                }

                MainActivity.scheduleAlarm(
                    context, alarmId,
                    cal.get(Calendar.YEAR), cal.get(Calendar.MONTH) + 1, cal.get(Calendar.DAY_OF_MONTH),
                    cal.get(Calendar.HOUR_OF_DAY), cal.get(Calendar.MINUTE),
                    soundName, title, body, payload, false, audioPath, interval,
                    intent.getStringExtra("custom_sound_name"),
                    intent.getStringExtra("allowed_days"),
                    seasonEndEpoch
                )
            } else {
                // Interval-range ID with no interval (e.g. restricted
                // takbeerat one-shot 9020-9034): dated one-shot, done.
                prefs.edit().putBoolean("alarm_${alarmId}_active", false).apply()
            }
        } else if (alarmId in 10000..10011) {
            // Custom reminders (Raddid #6): fixed daily clock time, no
            // interval. Re-arm for the same time tomorrow so the reminder
            // repeats daily without the app opening — same pattern as the
            // daily (<1000) branch above. A reminder skipped by quiet
            // hours still chains (this runs regardless of skipNotif), and
            // a deleted/disabled reminder never chains: Dart cancels it
            // (alarm_<id>_active=false) on delete/disable, and
            // rescheduleAll() rebuilds the whole range on every edit.
            val isActive = prefs.getBoolean("alarm_${alarmId}_active", true)
            if (!isActive) return
            val hour = intent.getIntExtra("hour", 0)
            val minute = intent.getIntExtra("minute", 0)
            MainActivity.scheduleAlarm(context, alarmId, -1, -1, -1, hour, minute, soundName, title, body, payload, true, audioPath, 0)
        }
    }

    /**
     * Sound duration in ms for [soundName] (res/raw) or [audioPath] (file),
     * or 0 when it cannot be measured. Extracted from the Rule 20 interval
     * check so the collision scan can reuse it.
     */
    private fun soundDurationMs(context: Context, soundName: String?, audioPath: String?): Long {
        return try {
            val cleanName = soundName?.replace(".mp3", "")?.lowercase()?.trim()
            val resId = if (cleanName != null) context.resources.getIdentifier(cleanName, "raw", context.packageName) else 0
            val uri = if (audioPath != null && java.io.File(audioPath).exists()) android.net.Uri.fromFile(java.io.File(audioPath))
                      else if (resId != 0) android.net.Uri.parse("android.resource://${context.packageName}/$resId")
                      else null
            if (uri == null) return 0L
            val retriever = android.media.MediaMetadataRetriever()
            retriever.setDataSource(context, uri)
            val durationStr = retriever.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_DURATION)
            val durationMs = durationStr?.toLongOrNull() ?: 0L
            retriever.release()
            durationMs
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "audio_duration_read_failed", e)
            0L
        }
    }

    /**
     * Advance [cal] whole days (same clock time) until its weekday is in
     * [allowedDaysRaw] (comma list of Dart weekdays Mon=1..Sun=7), or leave
     * it unchanged when the list is blank. Used by the salawat chain and by
     * the Rule 20 collision loop after a delay/skip.
     */
    private fun advanceToAllowedWeekday(context: Context, alarmId: Int, cal: Calendar, allowedDaysRaw: String?) {
        if (allowedDaysRaw.isNullOrBlank()) return
        val allowed = allowedDaysRaw.split(",")
            .mapNotNull { it.trim().toIntOrNull() }.toSet()
        if (allowed.isEmpty()) return
        var daysAdvanced = 0
        while (daysAdvanced < 7) {
            // Calendar.SUNDAY=1..SATURDAY=7 -> Dart Mon=1..Sun=7
            val dartWeekday = ((cal.get(Calendar.DAY_OF_WEEK) + 5) % 7) + 1
            if (dartWeekday in allowed) break
            cal.add(Calendar.DAY_OF_YEAR, 1)
            daysAdvanced++
        }
        if (daysAdvanced > 0) {
            NativeLogger.log(context, "AlarmReceiver: salawat $alarmId advanced $daysAdvanced day(s) to an allowed weekday (allowed_days=$allowedDaysRaw)")
        }
    }

    /**
     * Next fire time (epoch ms) for a persisted alarm, or null when it will
     * not fire again. One-shot alarms use their stored date; repeating
     * alarms (year == -1) use their clock time — daily, or caught up by
     * interval — honouring a persisted allowed_days list.
     */
    private fun nextOccurrenceEpoch(
        prefs: android.content.SharedPreferences,
        id: Int,
        nowMs: Long,
    ): Long? {
        val year = getSafeInt(prefs, "alarm_${id}_year", -1)
        val month = getSafeInt(prefs, "alarm_${id}_month", -1)
        val day = getSafeInt(prefs, "alarm_${id}_day", -1)
        val hour = getSafeInt(prefs, "alarm_${id}_hour", -1)
        val minute = getSafeInt(prefs, "alarm_${id}_minute", -1)
        if (hour < 0 || minute < 0) return null
        val interval = getSafeInt(prefs, "alarm_${id}_interval", 0)
        val cal = Calendar.getInstance().apply { timeInMillis = nowMs }
        if (year != -1 && month != -1 && day != -1) {
            cal.set(Calendar.YEAR, year)
            cal.set(Calendar.MONTH, month - 1)
            cal.set(Calendar.DAY_OF_MONTH, day)
            cal.set(Calendar.HOUR_OF_DAY, hour)
            cal.set(Calendar.MINUTE, minute)
            cal.set(Calendar.SECOND, 0)
            cal.set(Calendar.MILLISECOND, 0)
            if (cal.timeInMillis <= nowMs) return null
            return cal.timeInMillis
        }
        // Repeating: today at hour:minute, caught up by interval or +1 day.
        cal.set(Calendar.HOUR_OF_DAY, hour)
        cal.set(Calendar.MINUTE, minute)
        cal.set(Calendar.SECOND, 0)
        cal.set(Calendar.MILLISECOND, 0)
        if (interval > 0) {
            while (cal.timeInMillis <= nowMs) cal.add(Calendar.MINUTE, interval)
        } else if (cal.timeInMillis <= nowMs) {
            cal.add(Calendar.DAY_OF_YEAR, 1)
        }
        // Honour allowed_days (salawat): advance whole days to an allowed weekday.
        val allowedDaysRaw = prefs.getString("alarm_${id}_allowed_days", null)
        if (!allowedDaysRaw.isNullOrBlank()) {
            val allowed = allowedDaysRaw.split(",").mapNotNull { it.trim().toIntOrNull() }.toSet()
            if (allowed.isNotEmpty()) {
                var advanced = 0
                while (advanced < 7) {
                    val dartWeekday = ((cal.get(Calendar.DAY_OF_WEEK) + 5) % 7) + 1
                    if (dartWeekday in allowed) break
                    cal.add(Calendar.DAY_OF_YEAR, 1)
                    advanced++
                }
                if (advanced >= 7) return null
            }
        }
        return cal.timeInMillis
    }

    /**
     * Rule 20 (repetition collision): find another ACTIVE alarm whose sound
     * window overlaps [repeatEpochMs, repeatEpochMs + ownDurationMs).
     * Returns (otherId, otherEpochMs, otherDurationMs) for the earliest
     * clashing alarm, or null. Excludes [selfId] and stale (past) entries,
     * and alarms whose season already ended. An unmeasurable sound
     * duration falls back to 120s. The scan pre-filters by a 10-minute
     * window so MediaMetadataRetriever is only opened for near alarms.
     */
    private fun findClashingAlarm(
        context: Context,
        selfId: Int,
        repeatEpochMs: Long,
        ownDurationMs: Long,
    ): Triple<Int, Long, Long>? {
        val prefs = context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
        val now = System.currentTimeMillis()
        var best: Triple<Int, Long, Long>? = null
        for (key in prefs.all.keys) {
            if (!key.startsWith("alarm_") || !key.endsWith("_active")) continue
            val id = key.removePrefix("alarm_").removeSuffix("_active").toIntOrNull() ?: continue
            if (id == selfId) continue
            if (!prefs.getBoolean(key, false)) continue
            val otherEpoch = nextOccurrenceEpoch(prefs, id, now) ?: continue
            val seasonEnd = prefs.getLong("alarm_${id}_season_end", 0L).takeIf { it > 0L }
            if (seasonEnd != null && seasonEnd <= otherEpoch) continue
            // Pre-filter without measuring: the other alarm can only clash
            // if it starts before this repeat ends, and cannot have ended
            // before this repeat starts (max plausible sound: 10 min).
            if (otherEpoch >= repeatEpochMs + ownDurationMs) continue
            if (otherEpoch + 600_000L <= repeatEpochMs) continue
            val otherSound = prefs.getString("alarm_${id}_sound", null)
            val otherAudioPath = prefs.getString("alarm_${id}_audioPath", null)
            val otherDuration = soundDurationMs(context, otherSound, otherAudioPath)
                .takeIf { it > 0 } ?: 120_000L
            val repeatEnd = repeatEpochMs + ownDurationMs
            val otherEnd = otherEpoch + otherDuration
            if (otherEpoch < repeatEnd && repeatEpochMs < otherEnd) {
                if (best == null || otherEpoch < best!!.second) {
                    best = Triple(id, otherEpoch, otherDuration)
                }
            }
        }
        return best
    }

    private fun getSafeInt(prefs: android.content.SharedPreferences, key: String, defValue: Int): Int {
        return try {
            val bits = prefs.getLong(key, -1L)
            if (bits != -1L) bits.toInt() else prefs.getInt(key, defValue)
        } catch (e: Exception) {
            try { prefs.getInt(key, defValue) } catch (e2: Exception) { defValue }
        }
    }

    /**
     * Scheduled trigger for [alarmId] as persisted by scheduleSingleAlarm /
     * MainActivity.scheduleAlarmInternal (AzkarNativePrefs alarm_<id>_year /
     * month / day / hour / minute), or null when nothing was recorded.
     * Used by the P3-7 scheduled-vs-actual fire log.
     */
    private fun readScheduledEpoch(context: Context, alarmId: Int): Long? {
        return try {
            val prefs = context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
            if (!prefs.contains("alarm_${alarmId}_year")) return null
            val cal = Calendar.getInstance().apply {
                set(Calendar.YEAR, prefs.getInt("alarm_${alarmId}_year", 1970))
                set(Calendar.MONTH, prefs.getInt("alarm_${alarmId}_month", 1) - 1)
                set(Calendar.DAY_OF_MONTH, prefs.getInt("alarm_${alarmId}_day", 1))
                set(Calendar.HOUR_OF_DAY, prefs.getInt("alarm_${alarmId}_hour", 0))
                set(Calendar.MINUTE, prefs.getInt("alarm_${alarmId}_minute", 0))
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            cal.timeInMillis
        } catch (_: Exception) {
            null
        }
    }

    /**
     * Case 41: on timezone change (travel), adopt the system's last
     * known location when the user is in auto-location mode (no
     * manual city) and location permission is granted. Only a fix
     * newer than the saved one and >1 km away replaces the saved
     * coordinates; anything else leaves them untouched. Doubles are
     * written as raw Long bits, the format Flutter's
     * shared_preferences uses on Android, so Dart reads them back
     * as the same doubles. Returns true when coordinates changed.
     */
    private fun refreshLocationFromLastKnown(context: Context): Boolean {
        return try {
            val flutterPrefs = context.getSharedPreferences(
                "FlutterSharedPreferences", Context.MODE_PRIVATE,
            )
            if (!flutterPrefs.getString("flutter.active_city_id", null).isNullOrEmpty()) {
                NativeLogger.log(context, "Timezone change: manual city active — location untouched")
                return false
            }
            val fineGranted = androidx.core.content.ContextCompat.checkSelfPermission(
                context, android.Manifest.permission.ACCESS_FINE_LOCATION,
            ) == android.content.pm.PackageManager.PERMISSION_GRANTED
            val coarseGranted = androidx.core.content.ContextCompat.checkSelfPermission(
                context, android.Manifest.permission.ACCESS_COARSE_LOCATION,
            ) == android.content.pm.PackageManager.PERMISSION_GRANTED
            if (!fineGranted && !coarseGranted) {
                NativeLogger.log(context, "Timezone change: no location permission — saved coordinates kept")
                return false
            }
            val locationManager = context.getSystemService(Context.LOCATION_SERVICE)
                as? android.location.LocationManager ?: return false
            val providers = listOf(
                android.location.LocationManager.GPS_PROVIDER,
                android.location.LocationManager.NETWORK_PROVIDER,
                android.location.LocationManager.PASSIVE_PROVIDER,
            )
            var best: android.location.Location? = null
            for (provider in providers) {
                try {
                    val fix = locationManager.getLastKnownLocation(provider) ?: continue
                    val currentBest = best
                    if (currentBest == null || fix.time > currentBest.time) best = fix
                } catch (_: SecurityException) {
                } catch (_: IllegalArgumentException) {
                }
            }
            val fix = best ?: run {
                NativeLogger.log(context, "Timezone change: no last known location — saved coordinates kept")
                return false
            }
            val savedMs = when (val v = flutterPrefs.all["flutter.last_gps_update_ms"]) {
                is Long -> v
                is Int -> v.toLong()
                else -> 0L
            }
            if (fix.time <= savedMs) {
                NativeLogger.log(context, "Timezone change: last known fix not newer than saved — kept")
                return false
            }
            fun savedDouble(key: String): Double = when (val v = flutterPrefs.all[key]) {
                is Long -> Double.fromBits(v)
                is Float -> v.toDouble()
                is Double -> v
                is String -> v.removePrefix(
                    "VGhpcyBpcyB0aGUgcHJlZml4IGZvciBEb3VibGUu",
                ).toDoubleOrNull() ?: 0.0
                else -> 0.0
            }
            val oldLat = savedDouble("flutter.latitude")
            val oldLng = savedDouble("flutter.longitude")
            if (oldLat != 0.0 || oldLng != 0.0) {
                val distance = FloatArray(1)
                android.location.Location.distanceBetween(
                    oldLat, oldLng, fix.latitude, fix.longitude, distance,
                )
                if (distance[0] < 1000f) {
                    NativeLogger.log(
                        context,
                        "Timezone change: last known fix within 1km — coordinates kept",
                    )
                    return false
                }
            }
            flutterPrefs.edit()
                .putLong("flutter.latitude", java.lang.Double.doubleToRawLongBits(fix.latitude))
                .putLong("flutter.longitude", java.lang.Double.doubleToRawLongBits(fix.longitude))
                .putLong("flutter.last_lat", java.lang.Double.doubleToRawLongBits(fix.latitude))
                .putLong("flutter.last_lng", java.lang.Double.doubleToRawLongBits(fix.longitude))
                .putLong("flutter.last_gps_update_ms", fix.time)
                .apply()
            NativeLogger.log(
                context,
                "Timezone change: coordinates updated from last known fix provider=${fix.provider}",
            )
            true
        } catch (e: Exception) {
            NativeLogger.log(context, "Timezone change: location refresh failed: ${e.javaClass.simpleName}: ${e.message}")
            false
        }
    }

    private fun refreshFromStoredEpochs(
        context: Context,
        force: Boolean = false,
        reason: String = "refresh_from_stored_epochs",
        waitOnMainThread: Boolean = true,
    ) {
        val rebuildCompleted = NativePrayerScheduler.scheduleToday(
            context, force = force, reason = reason,
            waitForCompletion = true,
            waitEvenOnMainThread = waitOnMainThread,
        )
        if (rebuildCompleted) {
            NativeAzkarScheduler.scheduleAzkar(context)
        } else {
            NativePrayerScheduler.enqueueSchedulingWork(context) {
                NativeAzkarScheduler.scheduleAzkar(context)
            }
        }

        // START FIX: Start persistent notification service when alarm fires
        try {
            val flutterPrefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val isPersistentEnabled = flutterPrefs.getBoolean("flutter.persistent_notification_enabled", true)
            if (isPersistentEnabled) {
                val svcIntent = Intent(context, PrayerNotificationService::class.java).apply {
                    action = "SYNC"
                }
                // Use startForegroundService on Android 8+ (it works reliably from alarm receivers)
                // On Android 12+ it may throw, which we catch below
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    try {
                        context.startForegroundService(svcIntent)
                    } catch (e: Exception) {
                        NativeLogger.logFailure(context, "persistent_service_start_failed", e, mapOf("mode" to "foreground"))
                        try { context.startService(svcIntent) } catch (e2: Exception) {
                            NativeLogger.logFailure(context, "persistent_service_start_failed", e2, mapOf("mode" to "background"))
                        }
                    }
                } else {
                    context.startService(svcIntent)
                }
            }
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "persistent_service_refresh_failed", e)
        }
        // END FIX

        WidgetUpdateHelper.onPrayerAlarmFired(context, -1)
        WidgetUpdateHelper.scheduleMidnightRefresh(context)
    }

    private fun showNotification(context: Context, notifId: Int, title: String, content: String, soundName: String, targetPage: String, audioPath: String?, customSoundName: String? = null, scheduledEpoch: Long = 0L) {
        val cleanSoundName = soundName.replace(".mp3", "").lowercase().trim()

        // Absolute return for none/null — ensures no ghost notifications
        if (cleanSoundName == "none" || cleanSoundName == "null") return

        // Case 16/24: every fired sound goes through the priority
        // queue (adhan > pre/iqama > others, visual first when
        // queued, re-post at sound start). This path used to start
        // the service directly, so the queue never ran at all.
        val queueIntent = Intent().apply {
            putExtra("notification_id", notifId)
            putExtra("title", title)
            putExtra("body", content)
            putExtra("target_page", targetPage)
            putExtra("sound_name", soundName)
            if (customSoundName != null) putExtra("custom_sound_name", customSoundName)
            if (audioPath != null) putExtra("audio_path", audioPath)
            if (scheduledEpoch > 0L) putExtra("scheduled_epoch", scheduledEpoch)
        }
        NotificationQueueManager.processNotification(context, queueIntent)
    }

    companion object {
        fun buildAndShowNotification(context: Context, notifId: Int, title: String, content: String, soundName: String, targetPage: String, audioPath: String?, customSoundName: String? = null) {
            val cleanSoundName = soundName.replace(".mp3", "").lowercase().trim()

            // Absolute return for none/null — ensures no ghost notifications
            if (cleanSoundName == "none" || cleanSoundName == "null") return

            // Same queue as the fire path (case 16): no bypass.
            val queueIntent = Intent().apply {
                putExtra("notification_id", notifId)
                putExtra("title", title)
                putExtra("body", content)
                putExtra("target_page", targetPage)
                putExtra("sound_name", soundName)
                if (customSoundName != null) putExtra("custom_sound_name", customSoundName)
                if (audioPath != null) putExtra("audio_path", audioPath)
            }
            NotificationQueueManager.processNotification(context, queueIntent)
        }

        fun forceUpdateAllWidgets(context: Context) {
            val providers = arrayOf(PrayerWidgetProvider::class.java, PrayerWidgetLargeProvider::class.java, PrayerWidgetWideProvider::class.java, TasbihWidgetProvider::class.java, DhikrWidgetProvider::class.java)
            for (provider in providers) {
                val intent = Intent(context, provider).apply { action = android.appwidget.AppWidgetManager.ACTION_APPWIDGET_UPDATE }
                val ids = android.appwidget.AppWidgetManager.getInstance(context).getAppWidgetIds(android.content.ComponentName(context, provider))
                if (ids.isNotEmpty()) {
                    intent.putExtra(android.appwidget.AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
                    context.sendBroadcast(intent)
                }
            }
        }
    }


}
