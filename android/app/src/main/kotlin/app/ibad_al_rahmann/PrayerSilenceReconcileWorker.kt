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
        return try {
            PrayerSilenceScheduler.schedule(applicationContext, "periodic_worker")
            Result.success()
        } catch (e: Exception) {
            NativeLogger.log(
                applicationContext,
                "PrayerSilenceReconcileWorker failed: ${e.javaClass.simpleName}: ${e.message}",
            )
            Result.retry()
        }
    }

    companion object {
        private const val UNIQUE_NAME = "prayer_silence_reconcile"

        @Volatile
        private var enqueuedInProcess = false

        /** Idempotent: KEEP policy + in-process guard. */
        fun enqueue(context: Context) {
            if (enqueuedInProcess) return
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
            } catch (e: Exception) {
                NativeLogger.log(
                    context,
                    "PrayerSilenceReconcileWorker enqueue failed: " +
                        "${e.javaClass.simpleName}: ${e.message}",
                )
            }
        }

        fun cancel(context: Context) {
            enqueuedInProcess = false
            try {
                WorkManager.getInstance(context.applicationContext)
                    .cancelUniqueWork(UNIQUE_NAME)
            } catch (e: Exception) {
                NativeLogger.log(
                    context,
                    "PrayerSilenceReconcileWorker cancel failed: " +
                        "${e.javaClass.simpleName}: ${e.message}",
                )
            }
        }
    }
}
