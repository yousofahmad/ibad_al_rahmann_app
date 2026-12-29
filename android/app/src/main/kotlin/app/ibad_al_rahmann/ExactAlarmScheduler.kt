package app.ibad_al_rahmann

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.os.Build

/**
 * Single exact-alarm writer for every time-critical alarm.
 *
 * Why this exists (2026-12-29, adhan + صلاتي ~2 minutes late):
 * `setAndAllowWhileIdle` is an INEXACT alarm — Android batches and
 * defers it in Doze / standby / OEM policy, which is exactly the
 * 1-3 minute lateness signature. The old writers fell back to it
 * silently whenever `canScheduleExactAlarms()` was false (Android
 * 12 without the grant; USE_EXACT_ALARM only auto-grants on 13+),
 * and the self-check only verified PendingIntent existence, so the
 * app reported "all alarms present" while every prayer alarm was
 * batched.
 *
 * Contract: try the strongest exact form first, degrade one step
 * at a time, and ALWAYS report which form actually landed so the
 * caller can log it and surface a degraded state instead of
 * claiming success. Inexact is the last resort, never silent.
 */
object ExactAlarmScheduler {

    data class Outcome(
        /** True only when an exact form (alarm-clock / exact) landed. */
        val exact: Boolean,
        /** alarm_clock | exact_allow_while_idle | exact | inexact_allow_while_idle */
        val method: String,
        /** Why exact was unavailable, when it was. */
        val reason: String? = null,
    )

    /** Exact access as the platform reports it right now. */
    fun exactAccessAvailable(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        val alarmManager =
            context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
                ?: return false
        return try {
            alarmManager.canScheduleExactAlarms()
        } catch (_: Exception) {
            false
        }
    }

    /**
     * Schedules [pendingIntent] at [triggerAtMillis] (RTC_WAKEUP).
     * [alarmClock] selects setAlarmClock (pierces Doze, shows the
     * status-bar clock icon — the user decided 2026-12-27 to keep
     * it because removing it can delay) over setExactAndAllowWhileIdle.
     * Throws only when even the inexact last resort fails.
     */
    fun schedule(
        context: Context,
        triggerAtMillis: Long,
        pendingIntent: PendingIntent,
        alarmClock: Boolean = true,
    ): Outcome {
        val alarmManager =
            context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val exactAllowed = exactAccessAvailable(context)
        if (exactAllowed) {
            try {
                return if (alarmClock &&
                    Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP
                ) {
                    alarmManager.setAlarmClock(
                        AlarmManager.AlarmClockInfo(triggerAtMillis, pendingIntent),
                        pendingIntent,
                    )
                    Outcome(exact = true, method = "alarm_clock")
                } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    alarmManager.setExactAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP, triggerAtMillis, pendingIntent,
                    )
                    Outcome(exact = true, method = "exact_allow_while_idle")
                } else {
                    alarmManager.setExact(
                        AlarmManager.RTC_WAKEUP, triggerAtMillis, pendingIntent,
                    )
                    Outcome(exact = true, method = "exact")
                }
            } catch (e: SecurityException) {
                // Access revoked between the check and the call:
                // fall through to the inexact last resort below,
                // reported as degraded — never silently exact.
                return scheduleInexact(
                    alarmManager, triggerAtMillis, pendingIntent,
                    reason = "exact_denied_at_schedule:${e.message}",
                )
            }
        }
        return scheduleInexact(
            alarmManager, triggerAtMillis, pendingIntent,
            reason = "exact_alarm_access_unavailable",
        )
    }

    private fun scheduleInexact(
        alarmManager: AlarmManager,
        triggerAtMillis: Long,
        pendingIntent: PendingIntent,
        reason: String,
    ): Outcome {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            alarmManager.setAndAllowWhileIdle(
                AlarmManager.RTC_WAKEUP, triggerAtMillis, pendingIntent,
            )
        } else {
            // Pre-M has no Doze batching for set(); still inexact.
            @Suppress("DEPRECATION")
            alarmManager.set(
                AlarmManager.RTC_WAKEUP, triggerAtMillis, pendingIntent,
            )
        }
        return Outcome(
            exact = false,
            method = "inexact_allow_while_idle",
            reason = reason,
        )
    }
}
