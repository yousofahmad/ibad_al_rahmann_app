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
 * (100 today / 110 tomorrow), a tiny snapshot — epoch, title, body,
 * sound, alarm id, nothing else — is written to DEVICE-PROTECTED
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
    const val EXTRA_DIRECT_BOOT = "direct_boot_fajr"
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
        if (alarmId != 100 && alarmId != 110) return
        if (epochMs <= System.currentTimeMillis()) return
        try {
            val prefs = deviceProtectedPrefs(context)
            val existing = prefs.getLong(KEY_EPOCH, 0L)
            if (existing > System.currentTimeMillis() && existing <= epochMs) {
                return
            }
            prefs.edit()
                .putLong(KEY_EPOCH, epochMs)
                .putString(KEY_TITLE, title)
                .putString(KEY_BODY, body)
                .putString(KEY_SOUND, sound)
                .putString(KEY_CUSTOM_SOUND, customSound)
                .putInt(KEY_ALARM_ID, alarmId)
                .commit()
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
        if (alarmId != 100 && alarmId != 110) return
        try {
            val prefs = deviceProtectedPrefs(context)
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
        return try {
            val prefs = deviceProtectedPrefs(context)
            val epochMs = prefs.getLong(KEY_EPOCH, 0L)
            val alarmId = prefs.getInt(KEY_ALARM_ID, 100)
            if (epochMs <= System.currentTimeMillis()) {
                queuePendingLog(context, "outcome=skipped reason=no_future_snapshot epoch=$epochMs alarmId=$alarmId")
                return false
            }
            val intent = Intent(context, AlarmReceiver::class.java).apply {
                putExtra("alarm_id", alarmId)
                putExtra("title", prefs.getString(KEY_TITLE, "أذان الفجر"))
                putExtra("body", prefs.getString(KEY_BODY, ""))
                putExtra("sound_name", prefs.getString(KEY_SOUND, "nafis"))
                putExtra("custom_sound_name", prefs.getString(KEY_CUSTOM_SOUND, null))
                putExtra("payload", "prayer")
                putExtra("scheduled_epoch", epochMs)
                putExtra(EXTRA_DIRECT_BOOT, true)
            }
            val pendingIntent = PendingIntent.getBroadcast(
                context, alarmId, intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE)
                as AlarmManager
            val exactAllowed = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
                alarmManager.canScheduleExactAlarms()
            if (exactAllowed && Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                alarmManager.setAlarmClock(
                    AlarmManager.AlarmClockInfo(epochMs, pendingIntent),
                    pendingIntent,
                )
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                alarmManager.setAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP, epochMs, pendingIntent,
                )
            } else {
                alarmManager.setExact(AlarmManager.RTC_WAKEUP, epochMs, pendingIntent)
            }
            queuePendingLog(context, "outcome=armed alarmId=$alarmId epoch=$epochMs exactAllowed=$exactAllowed")
            true
        } catch (e: Exception) {
            queuePendingLog(context, "outcome=failure reason=arm_failed errorType=${e.javaClass.simpleName}")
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
