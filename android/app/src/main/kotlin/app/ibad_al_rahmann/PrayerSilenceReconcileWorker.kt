package app.ibad_al_rahmann

import android.content.Context
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import java.util.concurrent.TimeUnit

/**
 * Case 5: periodic safety net for prayer silence. Boundary alarms
 * (AlarmClock) are the primary mechanism; this 15-minute periodic
 * reconcile repairs a lost end boundary (phone left silent) or a
 * lost start boundary even if the app is never opened. WorkManager
 * is already a dependency (HijriSyncWorker). The user prompt for a
 * stuck window is handled in Dart later; native only reconciles.
 */
class PrayerSilenceReconcileWorker(
    context: Context,
    params: WorkerParameters,
) : Worker(context, params) {

    override fun doWork(): Result {
        NativeLogger.logEvent(applicationContext, "silence_reconcile_worker_started")
        return try {
            PrayerSilenceScheduler.schedule(applicationContext, "periodic_worker")
            NativeLogger.logEvent(applicationContext, "silence_reconcile_worker_finished", mapOf("outcome" to "success"))
            Result.success()
        } catch (e: Exception) {
            NativeLogger.logFailure(applicationContext, "silence_reconcile_worker_failed", e, mapOf("outcome" to "retry"))
            Result.retry()
        }
    }

    companion object {
        private const val UNIQUE_NAME = "prayer_silence_reconcile"

        @Volatile
        private var enqueuedInProcess = false

        /** Idempotent: KEEP policy + in-process guard. */
        fun enqueue(context: Context) {
            if (enqueuedInProcess) {
                NativeLogger.logEvent(context, "silence_reconcile_worker_enqueue_skipped", mapOf("reason" to "already_enqueued_in_process"))
                return
            }
            try {
                val request = PeriodicWorkRequestBuilder<PrayerSilenceReconcileWorker>(
                    15, TimeUnit.MINUTES,
                ).build()
                WorkManager.getInstance(context.applicationContext)
                    .enqueueUniquePeriodicWork(
                        UNIQUE_NAME,
                        ExistingPeriodicWorkPolicy.KEEP,
                        request,
                    )
                enqueuedInProcess = true
                NativeLogger.logEvent(context, "silence_reconcile_worker_enqueued", mapOf("policy" to "keep"))
            } catch (e: Exception) {
                NativeLogger.logFailure(context, "silence_reconcile_worker_enqueue_failed", e)
            }
        }

        fun cancel(context: Context) {
            enqueuedInProcess = false
            try {
                WorkManager.getInstance(context.applicationContext)
                    .cancelUniqueWork(UNIQUE_NAME)
                NativeLogger.logEvent(context, "silence_reconcile_worker_cancelled")
            } catch (e: Exception) {
                NativeLogger.logFailure(context, "silence_reconcile_worker_cancel_failed", e)
            }
        }
    }
}
