package app.ibad_al_rahmann

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.work.BackoffPolicy
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.Constraints
import androidx.work.WorkManager
import java.util.Calendar
import java.util.concurrent.TimeUnit

/** Independent scheduling boundary for Egyptian Hijri date checks.
 * This deliberately does not use AlarmReceiver or the prayer-alarm scheduler.
 */
object HijriSyncScheduler {
    const val ACTION_MIDNIGHT_CHECK = "app.ibad_al_rahmann.action.HIJRI_MIDNIGHT_CHECK"
    private const val MIDNIGHT_REQUEST_CODE = 29129
    private const val PERIODIC_WORK_NAME = "egyptian_hijri_daily_authority_check"
    private const val ONE_TIME_WORK_NAME = "egyptian_hijri_due_check"
    private const val CONNECTED_RETRY_WORK_NAME = "egyptian_hijri_wait_for_network"
    private const val DAY29_WORK_NAME = "egyptian_hijri_day29_check"
    private const val DAY29_RETRY_WORK_NAME = "egyptian_hijri_day29_retry"
    private const val DAILY_INTERVAL_HOURS = 24L

    /** Stored official Hijri date: (is day 29, "year-month" key). Uses the
     * official stored date, NOT `current_hijri_day` (which advances at
     * Maghrib and would fire a day early). */
    private fun storedHijriDay29(context: Context): Pair<Boolean, String?> {
        val prefs = context.getSharedPreferences(
            "FlutterSharedPreferences",
            Context.MODE_PRIVATE,
        )
        fun readInt(key: String): Int? = when (val v = prefs.all[key]) {
            is Number -> v.toInt()
            is String -> v.toIntOrNull()
            else -> null
        }
        val day = readInt("flutter.local_hijri_official_day") ?: return false to null
        if (day != 29) return false to null
        val month = readInt("flutter.local_hijri_official_month")
        val year = readInt("flutter.local_hijri_official_year")
        if (month == null || year == null) return true to null
        return true to "$year-$month"
    }

    private fun isDay29AlreadyChecked(context: Context, monthKey: String): Boolean {
        val prefs = context.getSharedPreferences(
            "FlutterSharedPreferences",
            Context.MODE_PRIVATE,
        )
        val raw = prefs.getString("flutter.egyptian_hijri_sync_state_v2", null)
            ?: return false
        return runCatching {
            org.json.JSONObject(raw).optString("day29CheckedMonth") == monthKey
        }.getOrDefault(false)
    }

    private fun millisUntilCairoTime(hour: Int, minute: Int, pastMeansNow: Boolean): Long {
        val tz = java.util.TimeZone.getTimeZone("Africa/Cairo")
        val now = java.util.Calendar.getInstance(tz)
        val next = (now.clone() as java.util.Calendar).apply {
            set(java.util.Calendar.HOUR_OF_DAY, hour)
            set(java.util.Calendar.MINUTE, minute)
            set(java.util.Calendar.SECOND, 0)
            set(java.util.Calendar.MILLISECOND, 0)
            if (timeInMillis <= now.timeInMillis) {
                if (pastMeansNow) return 0L
                add(java.util.Calendar.DAY_OF_YEAR, 1)
            }
        }
        return (next.timeInMillis - now.timeInMillis).coerceAtLeast(0L)
    }

    private fun enqueueDay29Work(
        context: Context,
        workName: String,
        delayMs: Long,
        monthKey: String,
        policy: ExistingWorkPolicy,
    ) {
        val request = OneTimeWorkRequestBuilder<HijriSyncWorker>()
            .setInputData(
                androidx.work.workDataOf(
                    HijriSyncWorker.INPUT_REASON to HijriSyncWorker.INPUT_DAY29_CHECK,
                    HijriSyncWorker.INPUT_DAY29_MONTH to monthKey,
                ),
            )
            .setInitialDelay(delayMs, TimeUnit.MILLISECONDS)
            .setConstraints(
                Constraints.Builder()
                    .setRequiredNetworkType(NetworkType.NOT_REQUIRED)
                    .build(),
            )
            .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 15, TimeUnit.MINUTES)
            .build()
        WorkManager.getInstance(context).enqueueUniqueWork(workName, policy, request)
        NativeLogger.log(
            context,
            "HijriSyncScheduler: DAY29_ENQUEUE work=$workName month=$monthKey delayMs=$delayMs policy=$policy",
        )
    }

    /** Schedule the day-29 night check for 00:30 Cairo time (the API
     * updates with the natural day, sometimes ~01:00). Called from the
     * 00:05 midnight alarm when the stored official date is Hijri day 29. */
    fun scheduleDay29Check(context: Context) {
        val (is29, monthKey) = storedHijriDay29(context)
        if (!is29 || monthKey == null) return
        if (isDay29AlreadyChecked(context, monthKey)) return
        enqueueDay29Work(
            context,
            DAY29_WORK_NAME,
            millisUntilCairoTime(0, 30, pastMeansNow = false),
            monthKey,
            ExistingWorkPolicy.KEEP,
        )
    }

    /** Immediate day-29 check when the app opens after 00:30 on the morning
     * after a 29th and the check has not run yet for this Hijri month. */
    fun maybeEnqueueDay29Check(context: Context) {
        val (is29, monthKey) = storedHijriDay29(context)
        if (!is29 || monthKey == null) return
        if (isDay29AlreadyChecked(context, monthKey)) return
        val cairoNow = java.util.Calendar.getInstance(
            java.util.TimeZone.getTimeZone("Africa/Cairo"),
        )
        val minutes = cairoNow.get(java.util.Calendar.HOUR_OF_DAY) * 60 +
            cairoNow.get(java.util.Calendar.MINUTE)
        if (minutes < 30) return
        enqueueDay29Work(
            context,
            DAY29_WORK_NAME,
            0L,
            monthKey,
            ExistingWorkPolicy.KEEP,
        )
    }

    /** Retry at 01:30 when the 00:30 attempt was inconclusive (API
     * unreachable). Called by the worker; runs immediately if 01:30 today
     * has already passed. */
    fun enqueueDay29Retry(context: Context) {
        val (is29, monthKey) = storedHijriDay29(context)
        if (!is29 || monthKey == null) return
        if (isDay29AlreadyChecked(context, monthKey)) return
        enqueueDay29Work(
            context,
            DAY29_RETRY_WORK_NAME,
            millisUntilCairoTime(1, 30, pastMeansNow = true),
            monthKey,
            ExistingWorkPolicy.REPLACE,
        )
    }

    fun onAppStarted(context: Context) {
        NativeLogger.log(context, "HijriSyncScheduler: TRIGGER reason=app_open actualAt=${java.time.Instant.now()}")
        scheduleMidnightCheck(context)
        ensurePeriodicWork(context)
        enqueueOneTimeCheck(context, "app_open")
        maybeEnqueueDay29Check(context)
    }

    fun onSystemEvent(context: Context, action: String?) {
        NativeLogger.log(context, "HijriSyncScheduler: TRIGGER reason=system_event action=${action ?: "unknown"} actualAt=${java.time.Instant.now()}")
        scheduleMidnightCheck(context)
        ensurePeriodicWork(context)
        enqueueOneTimeCheck(context, action ?: "system_event")
    }

    fun onMidnightAlarm(context: Context) {
        NativeLogger.log(context, "HijriSyncScheduler: TRIGGER reason=midnight_alarm actualAt=${java.time.Instant.now()}")
        enqueueOneTimeCheck(context, "midnight")
        scheduleMidnightCheck(context)
        scheduleDay29Check(context)
    }

    private fun ensurePeriodicWork(context: Context) {
        val scheduleRequestedAt = System.currentTimeMillis()
        val expectedFirstRunAt = scheduleRequestedAt + millisUntilNextMidnight()
        NativeLogger.log(
            context,
            "HijriSyncScheduler: PERIODIC_ENQUEUE_REQUESTED reason=daily_authority_check requestedAt=${java.time.Instant.ofEpochMilli(scheduleRequestedAt)} expectedFirstRunAt=${java.time.Instant.ofEpochMilli(expectedFirstRunAt)} intervalHours=$DAILY_INTERVAL_HOURS backoff=exponential_15m",
        )
        val constraints = Constraints.Builder()
            .setRequiredNetworkType(NetworkType.NOT_REQUIRED)
            .build()
        val request = PeriodicWorkRequestBuilder<HijriSyncWorker>(
            DAILY_INTERVAL_HOURS,
            TimeUnit.HOURS,
        )
            .setInitialDelay(millisUntilNextMidnight(), TimeUnit.MILLISECONDS)
            .setConstraints(constraints)
            .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 15, TimeUnit.MINUTES)
            .build()
        WorkManager.getInstance(context).enqueueUniquePeriodicWork(
            PERIODIC_WORK_NAME,
            ExistingPeriodicWorkPolicy.KEEP,
            request,
        )
        NativeLogger.log(
            context,
            "HijriSyncScheduler: PERIODIC_ENQUEUE_SUBMITTED expectedFirstRunAt=${java.time.Instant.ofEpochMilli(expectedFirstRunAt)} policy=KEEP",
        )
    }

    private fun enqueueOneTimeCheck(context: Context, reason: String) {
        val requestedAt = System.currentTimeMillis()
        NativeLogger.log(
            context,
            "HijriSyncScheduler: ONE_TIME_ENQUEUE_REQUESTED reason=$reason requestedAt=${java.time.Instant.ofEpochMilli(requestedAt)} backoff=exponential_15m",
        )
        val constraints = Constraints.Builder()
            .setRequiredNetworkType(NetworkType.NOT_REQUIRED)
            .build()
        val request = OneTimeWorkRequestBuilder<HijriSyncWorker>()
            .setInputData(androidx.work.workDataOf(HijriSyncWorker.INPUT_REASON to reason))
            .setConstraints(constraints)
            .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 15, TimeUnit.MINUTES)
            .build()
        WorkManager.getInstance(context).enqueueUniqueWork(
            ONE_TIME_WORK_NAME,
            ExistingWorkPolicy.KEEP,
            request,
        )
        NativeLogger.log(
            context,
            "HijriSyncScheduler: ONE_TIME_ENQUEUE_SUBMITTED reason=$reason expectedEarliestAt=${java.time.Instant.ofEpochMilli(requestedAt)} policy=KEEP",
        )
    }

    fun enqueueConnectedRetry(context: Context) {
        val requestedAt = System.currentTimeMillis()
        NativeLogger.log(
            context,
            "HijriSyncScheduler: CONNECTED_RETRY_REQUESTED reason=network_restored requestedAt=${java.time.Instant.ofEpochMilli(requestedAt)}",
        )
        val constraints = Constraints.Builder()
            .setRequiredNetworkType(NetworkType.CONNECTED)
            .build()
        val request = OneTimeWorkRequestBuilder<HijriSyncWorker>()
            .setInputData(androidx.work.workDataOf(HijriSyncWorker.INPUT_REASON to "network_restored"))
            .setConstraints(constraints)
            .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 15, TimeUnit.MINUTES)
            .build()
        WorkManager.getInstance(context).enqueueUniqueWork(
            CONNECTED_RETRY_WORK_NAME,
            ExistingWorkPolicy.KEEP,
            request,
        )
        NativeLogger.log(
            context,
            "HijriSyncScheduler: CONNECTED_RETRY_SUBMITTED expectedAt=${java.time.Instant.ofEpochMilli(requestedAt)} networkRequired=CONNECTED policy=KEEP",
        )
    }

    private fun scheduleMidnightCheck(context: Context) {
        val next = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 5)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
            if (timeInMillis <= System.currentTimeMillis()) add(Calendar.DAY_OF_YEAR, 1)
        }
        val intent = Intent(context, HijriSyncReceiver::class.java).apply {
            action = ACTION_MIDNIGHT_CHECK
        }
        val pendingIntent = PendingIntent.getBroadcast(
            context,
            MIDNIGHT_REQUEST_CODE,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        var exact = true
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                alarmManager.setExactAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    next.timeInMillis,
                    pendingIntent,
                )
            } else {
                alarmManager.setExact(AlarmManager.RTC_WAKEUP, next.timeInMillis, pendingIntent)
            }
        } catch (_: SecurityException) {
            exact = false
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                alarmManager.setAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    next.timeInMillis,
                    pendingIntent,
                )
            } else {
                alarmManager.set(AlarmManager.RTC_WAKEUP, next.timeInMillis, pendingIntent)
            }
        }
        NativeLogger.log(
            context,
            "HijriSyncScheduler: MIDNIGHT_ALARM_SCHEDULED reason=daily_check scheduledFor=${java.time.Instant.ofEpochMilli(next.timeInMillis)} exact=$exact",
        )
    }

    private fun millisUntilNextMidnight(): Long {
        val now = Calendar.getInstance()
        val next = (now.clone() as Calendar).apply {
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 5)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
            if (timeInMillis <= now.timeInMillis) add(Calendar.DAY_OF_YEAR, 1)
        }
        return (next.timeInMillis - now.timeInMillis).coerceAtLeast(0L)
    }
}
