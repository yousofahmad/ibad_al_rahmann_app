package app.ibad_al_rahmann

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build

/**
 * Case 40: Direct Boot Fajr.
 *
 * After a reboot the phone sits in credential-encrypted (CE) locked
 * state until first unlock: FlutterSharedPreferences, filesDir and
 * the native log are unavailable, and BOOT_COMPLETED has not fired
 * yet (only LOCKED_BOOT_COMPLETED). A Fajr adhan due before first
 * unlock used to be lost entirely.
 *
 * Minimal contract: whenever the prayer engine arms a Fajr adhan
 * (100 today / 110 tomorrow) or the Fajr iqama (5000), a tiny
 * snapshot — epoch, title, body, sound, alarm id, nothing else —
 * is written to DEVICE-PROTECTED
 * storage, which is readable while locked. [DirectBootReceiver]
 * (directBootAware) reads it on LOCKED_BOOT_COMPLETED and arms an
 * AlarmClock for it; the alarm fires into AlarmReceiver with the
 * snapshot extras, so the adhan sound + notification play while
 * locked (Salati overlay stays armed for USER_PRESENT, case 33).
 * On BOOT_COMPLETED (first unlock) the normal full reschedule runs
 * and reconciles: it re-arms Fajr from real data, replacing the
 * direct-boot alarm by PendingIntent identity, and refreshes the
 * snapshot for the next Fajr.
 */
object DirectBootFajr {
    private const val PREFS = "direct_boot_fajr"
    private const val KEY_EPOCH = "epoch_ms"
    private const val KEY_TITLE = "title"
    private const val KEY_BODY = "body"
    private const val KEY_SOUND = "sound"
    private const val KEY_CUSTOM_SOUND = "custom_sound"
    private const val KEY_ALARM_ID = "alarm_id"
    // Fajr iqama (5000) snapshot, same shape, own keys: a locked
    // reboot used to keep the Fajr adhan but silently lose its iqama.
    private const val KEY_IQAMA_EPOCH = "iqama_epoch_ms"
    private const val KEY_IQAMA_TITLE = "iqama_title"
    private const val KEY_IQAMA_BODY = "iqama_body"
    private const val KEY_IQAMA_SOUND = "iqama_sound"
    private const val KEY_IQAMA_CUSTOM_SOUND = "iqama_custom_sound"
    const val EXTRA_DIRECT_BOOT = "direct_boot_fajr"

    // Persisted adhan-duplicate marker for Fajr (prayer index 0),
    // mirrored in device-protected storage under the same key
    // names AlarmReceiver uses in AzkarNativePrefs. While locked,
    // CE prefs are unavailable, so the locked DirectBoot firing
    // can only read/write this copy; AlarmReceiver's normal gate
    // checks and refreshes both copies, so a DirectBoot firing
    // and a regular 100/110 firing for the same Fajr cannot both
    // play, in either order.
    private const val KEY_ADHAN_LAST_PLAYED_EPOCH =
        "adhan_last_played_0_scheduled_epoch"
    private const val KEY_ADHAN_LAST_PLAYED_FIRED_MS =
        "adhan_last_played_0_fired_ms"
    // Same mirror for the Fajr iqama primary/backup pair: a locked
    // DirectBoot firing and a regular 5000 firing for the same
    // epoch must not both play, in either order.
    private const val KEY_IQAMA_LAST_PLAYED_EPOCH =
        "iqama_last_played_5000_scheduled_epoch"
    private const val KEY_IQAMA_LAST_PLAYED_FIRED_MS =
        "iqama_last_played_5000_fired_ms"

    /** (scheduledEpochMs, firedMs) of the last Fajr adhan that
     *  proceeded, from device-protected storage; (0, 0) if none. */
    fun adhanLastPlayedMarker(context: Context): Pair<Long, Long> {
        return try {
            val prefs = deviceProtectedPrefs(context)
            prefs.getLong(KEY_ADHAN_LAST_PLAYED_EPOCH, 0L) to
                prefs.getLong(KEY_ADHAN_LAST_PLAYED_FIRED_MS, 0L)
        } catch (_: Exception) {
            0L to 0L
        }
    }

    /** Record that a Fajr adhan proceeded (gate passed). */
    fun markAdhanPlayed(context: Context, scheduledEpochMs: Long, firedMs: Long) {
        try {
            deviceProtectedPrefs(context).edit()
                .putLong(KEY_ADHAN_LAST_PLAYED_EPOCH, scheduledEpochMs)
                .putLong(KEY_ADHAN_LAST_PLAYED_FIRED_MS, firedMs)
                .commit()
        } catch (_: Exception) {
            // Best effort: the CE marker in AlarmReceiver is the
            // primary record once unlocked.
        }
    }
    /** (scheduledEpochMs, firedMs) of the last Fajr iqama that
     *  proceeded, from device-protected storage; (0, 0) if none. */
    fun iqamaLastPlayedMarker(context: Context): Pair<Long, Long> {
        return try {
            val prefs = deviceProtectedPrefs(context)
            prefs.getLong(KEY_IQAMA_LAST_PLAYED_EPOCH, 0L) to
                prefs.getLong(KEY_IQAMA_LAST_PLAYED_FIRED_MS, 0L)
        } catch (_: Exception) {
            0L to 0L
        }
    }

    /** Record that a Fajr iqama proceeded (gate passed). */
    fun markIqamaPlayed(context: Context, scheduledEpochMs: Long, firedMs: Long) {
        try {
            deviceProtectedPrefs(context).edit()
                .putLong(KEY_IQAMA_LAST_PLAYED_EPOCH, scheduledEpochMs)
                .putLong(KEY_IQAMA_LAST_PLAYED_FIRED_MS, firedMs)
                .commit()
        } catch (_: Exception) {
            // Best effort: the CE marker in AlarmReceiver is the
            // primary record once unlocked.
        }
    }

    private const val KEY_PENDING_LOG = "pending_unified_log"
    private const val MAX_PENDING_LOG_CHARS = 12000

    private fun deviceProtectedPrefs(context: Context) =
        context.createDeviceProtectedStorageContext()
            .getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /**
     * Locked-boot events cannot write the credential-encrypted unified
     * log yet. Queue them in device-protected storage and flush them
     * into that same log on first unlock / process start, so a locked
     * Fajr is never Logcat-only and invisible in the issue report.
     */
    fun queuePendingLog(context: Context, message: String) {
        try {
            val prefs = deviceProtectedPrefs(context)
            val stamped = "DirectBootFajr event=locked_boot atMs=${System.currentTimeMillis()} $message"
            val combined = listOf(prefs.getString(KEY_PENDING_LOG, ""), stamped)
                .filter { !it.isNullOrBlank() }
                .joinToString("\n")
                .takeLast(MAX_PENDING_LOG_CHARS)
            prefs.edit().putString(KEY_PENDING_LOG, combined).commit()
        } catch (_: Exception) {
            // Device-protected storage is the only locked-boot sink; if
            // it fails there is no unified-log file available to report to.
        }
    }

    fun flushPendingLog(context: Context, reason: String) {
        try {
            val prefs = deviceProtectedPrefs(context)
            val pending = prefs.getString(KEY_PENDING_LOG, null)
            if (pending.isNullOrBlank()) return
            pending.lineSequence().filter { it.isNotBlank() }.forEach { line ->
                NativeLogger.log(context, "$line flushedReason=$reason")
            }
            prefs.edit().remove(KEY_PENDING_LOG).commit()
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "direct_boot_log_flush_failed", e, mapOf("reason" to reason))
        }
    }

    /**
     * Persist the next Fajr snapshot. Only the EARLIEST future Fajr
     * is kept: arming 110 (tomorrow) must not overwrite a still-
     * future 100 (today), and a past snapshot is always replaced.
     */
    fun snapshot(
        context: Context,
        alarmId: Int,
        epochMs: Long,
        title: String,
        body: String,
        sound: String,
        customSound: String?,
    ) {
        if (alarmId != 100 && alarmId != 110 && alarmId != 5000) return
        if (epochMs <= System.currentTimeMillis()) return
        try {
            val prefs = deviceProtectedPrefs(context)
            val isIqama = alarmId == 5000
            val epochKey = if (isIqama) KEY_IQAMA_EPOCH else KEY_EPOCH
            val existing = prefs.getLong(epochKey, 0L)
            if (existing > System.currentTimeMillis() && existing <= epochMs) {
                return
            }
            val editor = prefs.edit()
            if (isIqama) {
                editor.putLong(KEY_IQAMA_EPOCH, epochMs)
                    .putString(KEY_IQAMA_TITLE, title)
                    .putString(KEY_IQAMA_BODY, body)
                    .putString(KEY_IQAMA_SOUND, sound)
                    .putString(KEY_IQAMA_CUSTOM_SOUND, customSound)
            } else {
                editor.putLong(KEY_EPOCH, epochMs)
                    .putString(KEY_TITLE, title)
                    .putString(KEY_BODY, body)
                    .putString(KEY_SOUND, sound)
                    .putString(KEY_CUSTOM_SOUND, customSound)
                    .putInt(KEY_ALARM_ID, alarmId)
            }
            editor.commit()
            NativeLogger.log(
                context,
                "DirectBootFajr: snapshot saved alarmId=$alarmId epoch=$epochMs",
            )
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "direct_boot_snapshot_failed", e, mapOf("alarmId" to alarmId))
        }
    }

    /** Fajr disabled/cancelled: drop the snapshot if it was that id. */
    fun clearIfMatches(context: Context, alarmId: Int) {
        if (alarmId != 100 && alarmId != 110 && alarmId != 5000) return
        try {
            val prefs = deviceProtectedPrefs(context)
            if (alarmId == 5000) {
                prefs.edit()
                    .remove(KEY_IQAMA_EPOCH).remove(KEY_IQAMA_TITLE)
                    .remove(KEY_IQAMA_BODY).remove(KEY_IQAMA_SOUND)
                    .remove(KEY_IQAMA_CUSTOM_SOUND)
                    .commit()
                NativeLogger.log(
                    context,
                    "DirectBootFajr: iqama snapshot cleared alarmId=5000 reason=iqama_disabled_or_cancelled",
                )
                return
            }
            if (prefs.getInt(KEY_ALARM_ID, -1) == alarmId) {
                prefs.edit()
                    .remove(KEY_EPOCH).remove(KEY_TITLE).remove(KEY_BODY)
                    .remove(KEY_SOUND).remove(KEY_CUSTOM_SOUND).remove(KEY_ALARM_ID)
                    .commit()
                NativeLogger.log(
                    context,
                    "DirectBootFajr: snapshot cleared alarmId=$alarmId",
                )
            }
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "direct_boot_snapshot_clear_failed", e, mapOf("alarmId" to alarmId))
        }
    }

    /**
     * Locked-boot arm: read the snapshot from device-protected
     * storage and arm an AlarmClock into AlarmReceiver. No CE
     * storage or unified-log file is available while locked, so the
     * outcome is queued in device-protected storage and flushed into
     * the unified log after unlock. A past epoch is never fired late.
     */
    fun armFromSnapshot(context: Context): Boolean {
        var armedAny = false
        // Adhan and iqama arm independently: a past/missing adhan
        // snapshot must not lose a still-future Fajr iqama, and a
        // failed iqama arm must not lose the adhan.
        val snapshotAlarmId = try {
            deviceProtectedPrefs(context).getInt(KEY_ALARM_ID, 100)
        } catch (_: Exception) {
            100
        }
        armedAny = armOne(
            context,
            alarmId = snapshotAlarmId,
            epochKey = KEY_EPOCH, titleKey = KEY_TITLE, bodyKey = KEY_BODY,
            soundKey = KEY_SOUND, customSoundKey = KEY_CUSTOM_SOUND,
            defaultTitle = "أذان الفجر", defaultSound = "nafis", kind = "adhan",
        ) || armedAny
        armedAny = armOne(
            context,
            alarmId = 5000,
            epochKey = KEY_IQAMA_EPOCH, titleKey = KEY_IQAMA_TITLE,
            bodyKey = KEY_IQAMA_BODY, soundKey = KEY_IQAMA_SOUND,
            customSoundKey = KEY_IQAMA_CUSTOM_SOUND,
            defaultTitle = "إقامة الفجر", defaultSound = "iqama", kind = "iqama",
        ) || armedAny
        return armedAny
    }

    private fun armOne(
        context: Context,
        alarmId: Int,
        epochKey: String,
        titleKey: String,
        bodyKey: String,
        soundKey: String,
        customSoundKey: String,
        defaultTitle: String,
        defaultSound: String,
        kind: String,
    ): Boolean {
        return try {
            val prefs = deviceProtectedPrefs(context)
            val epochMs = prefs.getLong(epochKey, 0L)
            if (epochMs <= System.currentTimeMillis()) {
                queuePendingLog(context, "outcome=skipped kind=$kind reason=no_future_snapshot epoch=$epochMs alarmId=$alarmId")
                return false
            }
            val intent = Intent(context, AlarmReceiver::class.java).apply {
                putExtra("alarm_id", alarmId)
                putExtra("title", prefs.getString(titleKey, defaultTitle))
                putExtra("body", prefs.getString(bodyKey, ""))
                putExtra("sound_name", prefs.getString(soundKey, defaultSound))
                putExtra("custom_sound_name", prefs.getString(customSoundKey, null))
                putExtra("payload", "prayer")
                putExtra("scheduled_epoch", epochMs)
                putExtra(
                    ExactAlarmScheduler.EXTRA_DELIVERY_PATH,
                    ExactAlarmScheduler.DELIVERY_PRIMARY,
                )
                putExtra(EXTRA_DIRECT_BOOT, true)
            }
            val pendingIntent = PendingIntent.getBroadcast(
                context, alarmId, intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            val outcome = ExactAlarmScheduler.schedule(context, epochMs, pendingIntent)
            queuePendingLog(context, "outcome=armed kind=$kind alarmId=$alarmId epoch=$epochMs exact=${outcome.exact} method=${outcome.method} reason=${outcome.reason}")
            // Same-instant backup on the other exact path: alarms
            // do not survive reboot, so the locked-boot arm needs
            // its own pair or a deferred alarm-clock Fajr iqama
            // (118s late, 2027-01-01) repeats after a locked reboot.
            try {
                val backupOutcome = ExactAlarmScheduler
                    .scheduleSameInstantBackup(context, alarmId, epochMs, intent)
                if (backupOutcome != null) {
                    queuePendingLog(context, "outcome=backup_armed kind=$kind alarmId=$alarmId epoch=$epochMs exact=${backupOutcome.exact} method=${backupOutcome.method} reason=oem_deferred_alarm_clock")
                }
            } catch (e: Exception) {
                queuePendingLog(context, "outcome=backup_failed kind=$kind alarmId=$alarmId epoch=$epochMs errorType=${e.javaClass.simpleName}")
            }
            true
        } catch (e: Exception) {
            queuePendingLog(context, "outcome=failure kind=$kind alarmId=$alarmId reason=arm_failed errorType=${e.javaClass.simpleName}")
            false
        }
    }
}

/**
 * directBootAware receiver for LOCKED_BOOT_COMPLETED only. Runs
 * before first unlock with device-protected storage only; all it
 * does is arm the Fajr snapshot alarm. Full reconcile happens on
 * BOOT_COMPLETED in AlarmReceiver.
 */
class DirectBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_LOCKED_BOOT_COMPLETED) {
            DirectBootFajr.queuePendingLog(
                context,
                "outcome=skipped reason=unexpected_action action=${intent.action}",
            )
            return
        }
        DirectBootFajr.queuePendingLog(context, "outcome=receiver_fired action=locked_boot_completed")
        DirectBootFajr.armFromSnapshot(context)
    }
}
