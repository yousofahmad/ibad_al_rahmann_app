package app.ibad_al_rahmann

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import java.util.Date
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Native Prayer Scheduler — the single source of truth for scheduling
 * all 5 daily Adhans, Pre-Adhans, and Iqamas via AlarmManager.setAlarmClock().
 *
 * Runs 100% natively — fires even if the Flutter engine is completely dead.
 * Called on: device boot, midnight refresh (alarm 9999), and app open via
 * the startNativePrayerEngine MethodChannel.
 *
 * Audio / volume logic is not touched here.
 */
object NativePrayerScheduler {

    // Today's alarm IDs — must match Flutter's existing ID scheme exactly
    private val PRAYER_IDS  = intArrayOf(100, 101, 102, 103, 104) // Fajr, Dhuhr, Asr, Maghrib, Isha
    private val PRE_IDS     = intArrayOf(3000, 3001, 3002, 3003, 3004)
    private val IQAMA_IDS   = intArrayOf(5000, 5001, 5002, 5003, 5004)
    // Tomorrow's Fajr uses ID 110 (matches Flutter: 100 + 0 + 10)

    // Same-instant backup request codes live in
    // ExactAlarmScheduler (id + 20000: adhan/pre/iqama).

    private val PRAYER_NAMES_AR = arrayOf("الفجر", "الظهر", "العصر", "المغرب", "العشاء")
    private val PRAYER_NAMES_EN = arrayOf("Fajr", "Dhuhr", "Asr", "Maghrib", "Isha")

    // Proposal #15 (pre-Fajr self-check): a verification ~30 min before the
    // next Fajr that re-runs scheduleToday if alarm 100 is missing.
    // ID 874332 sits next to the Hijri night-update alarms (874330/874331)
    // and collides with nothing: 100-105, 110, 3000-3004, 5000-5004,
    // 6000+i, 732, 736, 999, 9999, 8888, 99999, Salawat 950/8000-8999,
    // Takbeerat 9000-9199, Wird 600-700/100000-600000.
    const val PRE_FAJR_SELF_CHECK_ALARM_ID = 874332
    private const val PRE_FAJR_CHECK_BEFORE_MS = 30 * 60 * 1000L

    // Post-Fajr verify (Dec 9 2026: alarm 100 was armed and verified at
    // 00:01 yet never fired, while 3000/6000 and Dhuhr 101 fired normally;
    // no cancel/reboot in between — a silent AlarmManager drop). ~2 min
    // after the Fajr that 100 covers, AlarmReceiver checks the existing
    // "alarm_100_last_fired_ms" marker and, if it is absent, shows the
    // صلاتي prayer-focus overlay for Fajr SILENTLY (no adhan audio, no
    // notification). The adhan is NEVER fired late — Yousef's decision
    // Dec 9 2026: a late adhan could be mistaken for the next prayer.
    // ID 874333 sits next to the pre-Fajr check (874332) and collides
    // with nothing (same list as above).
    const val POST_FAJR_VERIFY_ALARM_ID = 874333
    private const val POST_FAJR_VERIFY_AFTER_MS = 2 * 60 * 1000L

    // Coalescing debounce: never discard a settings change. The delayed call reads
    // SharedPreferences at execution time, so it always schedules the latest config.
    @Volatile private var lastScheduleMs = 0L
    private const val DEBOUNCE_MS = 12_000L // 12 seconds minimum between calls
    private val scheduleLock = Any()
    private val rebuildLock = Any()

    // Every rebuild (including the coalesced debounce retry and the
    // stale-tomorrow sweep) runs on this one background thread, never
    // on the main/UI thread: adjusting a prayer offset must not lag,
    // and a rebuild landing just before an adhan must not occupy the
    // main looper the receiver needs. One thread also serializes
    // rebuilds by construction; rebuildLock stays as belt-and-braces
    // for any direct internal caller.
    private val schedulingThread: HandlerThread by lazy {
        HandlerThread("ibad-native-scheduling").apply { start() }
    }
    private val schedulingHandler: Handler by lazy {
        Handler(schedulingThread.looper)
    }
    private var pendingRefresh: Runnable? = null
    private var queuedRebuild: RebuildTask? = null
    private var rebuildRunning = false

    // P3-2: a coalesced retry lives only as an in-memory Handler post — if
    // the process dies before it fires, the settings change is persisted
    // but the alarms are never rebuilt. Persist the pending state so a
    // restart still rebuilds (see scheduleToday).
    private const val RESCHEDULE_PENDING_KEY = "flutter.native_reschedule_pending"

    // User timing save generation persisted by Dart before the native
    // apply. Cleared here only after that generation's forced rebuild
    // completes, so process death cannot lose the edit or leave the
    // next occurrence on the old schedule.
    const val FORCE_REBUILD_GENERATION_KEY =
        "flutter.native_force_rebuild_generation_v1"

    // P3-5: how long a just-fired adhan counts as "covered" while its
    // replacement is being rebuilt (110-fire path + 12s debounce window).
    private const val FIRED_GRACE_MS = 5 * 60 * 1000L

    private class RebuildTask(
        val context: Context,
        var force: Boolean,
        var reason: String,
    ) : Runnable {
        val completionLatches = mutableListOf<CountDownLatch>()
        val forceGenerations = mutableSetOf<Long>()

        override fun run() {
            synchronized(scheduleLock) {
                if (queuedRebuild === this) queuedRebuild = null
                rebuildRunning = true
                lastScheduleMs = System.currentTimeMillis()
            }
            val startedAt = System.currentTimeMillis()
            try {
                synchronized(rebuildLock) { _scheduleTodayInternal(context) }
                NativeLogger.logEvent(
                    context, "native_prayer_rebuild_completed",
                    mapOf(
                        "reason" to reason,
                        "force" to force,
                        "duration_ms" to
                            (System.currentTimeMillis() - startedAt),
                        "thread" to Thread.currentThread().name,
                    ),
                )
            } catch (e: Exception) {
                NativeLogger.logFailure(
                    context, "native_prayer_rebuild_failed", e,
                    mapOf("reason" to reason, "force" to force),
                )
            } finally {
                val latches: List<CountDownLatch>
                val generations: Set<Long>
                synchronized(scheduleLock) {
                    rebuildRunning = false
                    latches = completionLatches.toList()
                    generations = forceGenerations.toSet()
                }
                val prefs = context.getSharedPreferences(
                    "FlutterSharedPreferences", Context.MODE_PRIVATE,
                )
                val editor = prefs.edit()
                if (generations.isNotEmpty() &&
                    prefs.getLong(FORCE_REBUILD_GENERATION_KEY, 0L) in generations
                ) {
                    editor.remove(FORCE_REBUILD_GENERATION_KEY)
                }
                synchronized(scheduleLock) {
                    if (pendingRefresh == null && queuedRebuild == null) {
                        editor.remove(RESCHEDULE_PENDING_KEY)
                    }
                }
                editor.apply()
                latches.forEach { it.countDown() }
            }
        }
    }

    /** Runs [work] on the scheduling thread, behind any queued rebuild. */
    fun enqueueSchedulingWork(context: Context, work: () -> Unit) {
        schedulingHandler.post {
            try {
                work()
            } catch (e: Exception) {
                NativeLogger.logFailure(
                    context, "enqueue_scheduling_work_failed", e,
                )
            }
        }
    }

    /**
     * Main entry point. Reads user settings from FlutterSharedPreferences,
     * calculates today's prayer times via NativePrayerManager, and schedules
     * all alarms using setAlarmClock(). Safe to call repeatedly —
     * FLAG_UPDATE_CURRENT replaces existing alarms without creating duplicates.
     *
     * The rebuild always runs on the background scheduling thread.
     * Rapid non-forced calls within 12s coalesce into one delayed
     * refresh on that thread. A forced call (user timing edit,
     * exact-alarm grant, missing/inexact heal, iqama chaining)
     * bypasses the debounce, jumps the queue, and — when
     * [waitForCompletion] is set and the caller is not the main
     * thread — returns only after the rebuild actually landed, so a
     * "saved" indication never precedes the new schedule. Returns
     * true when the rebuild completed before this call returned.
     */
    fun scheduleToday(
        context: Context,
        force: Boolean = false,
        reason: String = "unspecified",
        waitForCompletion: Boolean = false,
        forceGeneration: Long = 0L,
        waitEvenOnMainThread: Boolean = false,
    ): Boolean {
        val appContext = context.applicationContext
        val now = System.currentTimeMillis()
        val onSchedulingThread =
            Thread.currentThread() === schedulingThread
        val onMainThread =
            Looper.myLooper() == Looper.getMainLooper()
        // Receiver-critical rebuilds (boot/midnight/pre-Fajr) may wait
        // even on main: returning from onReceive before the rebuild
        // lands risks process death losing tomorrow's Fajr. UI and
        // channel callers never wait on main.
        val latch = if (waitForCompletion && !onSchedulingThread &&
            (!onMainThread || waitEvenOnMainThread)
        ) {
            CountDownLatch(1)
        } else {
            null
        }
        var runInline: RebuildTask? = null
        var logMessage: String? = null
        synchronized(scheduleLock) {
            val prefs = appContext.getSharedPreferences(
                "FlutterSharedPreferences", Context.MODE_PRIVATE,
            )
            // P3-2: if a coalesced retry was persisted but no retry is
            // queued, the retry was lost (e.g. process died before the
            // Handler post fired) — run now instead of coalescing again.
            val lostRetry = prefs.getBoolean(RESCHEDULE_PENDING_KEY, false) &&
                pendingRefresh == null && queuedRebuild == null && !rebuildRunning
            // Never coalesce a rebuild that lands just before an
            // adhan: the delayed retry could re-arm after the epoch
            // passed and the prayer would be skipped entirely.
            val adhanImminent = nextAdhanEpochMs(appContext)?.let {
                it - now in 0..180_000L
            } == true
            if (!force && !lostRetry && !adhanImminent &&
                queuedRebuild == null && now - lastScheduleMs < DEBOUNCE_MS
            ) {
                val delay = (DEBOUNCE_MS - (now - lastScheduleMs)).coerceAtLeast(1L)
                pendingRefresh?.let { schedulingHandler.removeCallbacks(it) }
                val retry = Runnable {
                    synchronized(scheduleLock) { pendingRefresh = null }
                    scheduleToday(appContext, reason = "debounce_retry")
                }
                pendingRefresh = retry
                // Persist BEFORE posting: commit() is synchronous, so the
                // flag survives even if the process dies right after.
                prefs.edit().putBoolean(RESCHEDULE_PENDING_KEY, true).commit()
                schedulingHandler.postDelayed(retry, delay)
                logMessage =
                    "scheduleToday: coalesced latest request (${delay}ms delay, background thread) — reschedule pending persisted"
            } else {
                pendingRefresh?.let { schedulingHandler.removeCallbacks(it) }
                pendingRefresh = null
                prefs.edit().putBoolean(RESCHEDULE_PENDING_KEY, true).apply()
                val existing = queuedRebuild
                if (existing != null) {
                    // Latest settings win: the queued task reads prefs
                    // at execution time, so merging is exact. A forced
                    // request promotes it to the head of the queue.
                    existing.force = existing.force || force || adhanImminent
                    existing.reason = reason
                    if (latch != null) existing.completionLatches.add(latch)
                    if (forceGeneration != 0L) {
                        existing.forceGenerations.add(forceGeneration)
                    }
                    if (existing.force) {
                        schedulingHandler.removeCallbacks(existing)
                        schedulingHandler.postAtFrontOfQueue(existing)
                    }
                    logMessage =
                        "scheduleToday: merged into queued rebuild reason=$reason force=${existing.force}"
                } else {
                    val task = RebuildTask(
                        appContext,
                        force || adhanImminent || lostRetry,
                        reason,
                    )
                    if (latch != null) task.completionLatches.add(latch)
                    if (forceGeneration != 0L) {
                        task.forceGenerations.add(forceGeneration)
                    }
                    if (onSchedulingThread) {
                        runInline = task
                    } else {
                        queuedRebuild = task
                        if (task.force) {
                            schedulingHandler.postAtFrontOfQueue(task)
                        } else {
                            schedulingHandler.post(task)
                        }
                    }
                    logMessage = when {
                        lostRetry ->
                            "scheduleToday: recovering a coalesced reschedule lost to a restart — running now in background"
                        force ->
                            "scheduleToday: forced rebuild queued reason=$reason (debounce bypassed, background thread)"
                        else ->
                            "scheduleToday: rebuild queued reason=$reason (background thread)"
                    }
                }
            }
        }
        logMessage?.let { NativeLogger.log(appContext, it) }
        runInline?.let {
            it.run()
            return true
        }
        if (latch != null) {
            val completed = try {
                latch.await(30, TimeUnit.SECONDS)
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
                false
            }
            if (!completed) {
                NativeLogger.log(
                    appContext,
                    "scheduleToday: completion wait timed out reason=$reason",
                )
            }
            return completed
        }
        return false
    }

    /** Earliest future adhan epoch already armed, if any. */
    private fun nextAdhanEpochMs(context: Context): Long? {
        return try {
            val prefs = context.getSharedPreferences(
                "AzkarNativePrefs", Context.MODE_PRIVATE,
            )
            val now = System.currentTimeMillis()
            (PRAYER_IDS.toList() + 110)
                .map { prefs.getLong("alarm_${it}_scheduled_epoch", 0L) }
                .filter { it > now }
                .minOrNull()
        } catch (_: Exception) {
            null
        }
    }

    private fun _scheduleTodayInternal(context: Context) {
        // Prayer alarms FIRST (2026-12-29 late-adhan audit): azkar
        // and silence rebuilds are heavy (dozens of alarms + log
        // IO) and used to run before the adhan was re-armed; a
        // rebuild landing just before a prayer could leave the
        // receiver queued behind this work on the main thread.
        // They run after the prayer self-check below.
        try {
            PrayerRelativeAlarmScheduler.cancel(context)
        } catch (e: Exception) {
            NativeLogger.log(context, "Legacy PrayerRelativeAlarm cancellation failed: ${e.message}")
        }
        val flutterPrefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val now          = System.currentTimeMillis()
        val tomorrowDate = java.util.Calendar.getInstance().apply {
            timeInMillis = now
            add(java.util.Calendar.DAY_OF_YEAR, 1)
        }.time

        var todayEpochs: LongArray? = null
        var tomorrowFajrEpoch: Long? = null

        NativeLogger.log(context, "--- Starting scheduleToday ---")

        // Stale tomorrow-adhan sweep (duplicate adhan after a
        // per-prayer time-offset change): identities 105-109 and
        // 111-114 are armed by no current scheduler — tomorrow's
        // prayers ride 100-104 (tomorrow epoch) plus 110 (Fajr
        // only) — but an older build / persisted arm can leave
        // e.g. 111 at the raw epoch T. Rebuilding after the user
        // set a -1 min adjustment moved 101 to T-60s and never
        // cancelled 111, so the adhan fired early AND again at T.
        // Cancel them on every pass, before arming anything.
        // 110 is excluded (the 100-vs-110 dedupe below owns it);
        // 301x/501x/601x are untouched.
        var staleTomorrowCancelled = 0
        for (staleId in AlarmIdPolicy.staleTomorrowAdhanIds) {
            if (isAdhanAlarmScheduled(context, staleId)) {
                staleTomorrowCancelled++
            }
            safeCancel(context, alarmManager, staleId)
        }
        NativeLogger.logEvent(
            context, "stale_tomorrow_adhan_sweep",
            mapOf(
                "ids" to AlarmIdPolicy.staleTomorrowAdhanIds.joinToString(","),
                "cancelledArmed" to staleTomorrowCancelled,
                "reason" to "tomorrow_adhan_identities_not_armed_by_current_scheduler",
            ),
        )
        // Diagnostics (Dec 9 2026, Yousef): battery level at the nightly
        // refresh, so a missed prayer can be told apart from a dead phone.
        NativeLogger.log(context, "scheduleToday: ${BatteryInfo.summary(context)}")


        // Try to calculate natively first (highest priority and freshest)
        try {
            val todayTimes = NativePrayerManager.calculatePrayerTimes(context, Date())
            if (todayTimes != null) {
                NativeLogger.log(context, "Native calculation SUCCESS for today.")
                todayEpochs = longArrayOf(
                    todayTimes.fajr.time,
                    todayTimes.dhuhr.time,
                    todayTimes.asr.time,
                    todayTimes.maghrib.time,
                    todayTimes.isha.time,
                    todayTimes.sunrise.time
                )
                val tomorrowTimes = NativePrayerManager.calculatePrayerTimes(context, tomorrowDate)
                if (tomorrowTimes != null) {
                    tomorrowFajrEpoch = tomorrowTimes.fajr.time
                }
            } else {
                NativeLogger.log(context, "Native calculation FAILED (returned null).")
            }
        } catch (e: Exception) {
            NativeLogger.log(context, "Native calculation EXCEPTION: ${e.message}")
            
        }

        // Fallback to Flutter's 30-day cache
        if (todayEpochs == null) {
            NativeLogger.log(context, "Attempting Fallback to 30-day cache...")
            todayEpochs = getEpochsFromCache(context, Date())
            if (todayEpochs != null) {
                NativeLogger.log(context, "Fallback SUCCESS for today.")
            } else {
                NativeLogger.log(context, "Fallback FAILED. No cache found.")
            }
        }
        if (tomorrowFajrEpoch == null) {
            val tomEpochs = getEpochsFromCache(context, tomorrowDate)
            if (tomEpochs != null) tomorrowFajrEpoch = tomEpochs[0]
        }

        if (todayEpochs == null) {
            NativeLogger.log(context, "CRITICAL ERROR: Both Native and Cache failed. Aborting scheduling.")
            NativeLogger.logEvent(context, "native_prayer_rebuild_aborted", mapOf("reason" to "no_prayer_epoch_data", "outcome" to "aborted_retained_existing_alarms"))
            return // Complete failure, no data available
        }

        // Plausible-ordering validation (rule 43): a corrupt cache or
        // calculation must never arm e.g. Fajr at midnight. Previously
        // armed alarms stay untouched; the next refresh retries.
        if (!AlarmIdPolicy.arePrayerEpochsPlausible(todayEpochs)) {
            NativeLogger.log(
                context,
                "CRITICAL ERROR: Implausible prayer epochs ${todayEpochs.joinToString()} — " +
                    "aborting scheduling, keeping previously armed alarms.",
            )
            NativeLogger.logEvent(context, "native_prayer_rebuild_aborted", mapOf("reason" to "implausible_prayer_epochs", "outcome" to "aborted_retained_existing_alarms"))
            return
        }
        if (tomorrowFajrEpoch != null &&
            (tomorrowFajrEpoch <= todayEpochs[4] ||
                tomorrowFajrEpoch - todayEpochs[0] > 36 * 60 * 60 * 1000L)
        ) {
            NativeLogger.log(
                context,
                "Tomorrow Fajr epoch implausible ($tomorrowFajrEpoch vs today fajr " +
                    "${todayEpochs[0]}, isha ${todayEpochs[4]}) — ignoring it, 100 covers Fajr.",
            )
            tomorrowFajrEpoch = null
        }

        // Rule 26 (D1, P0-4): keep flutter.fajr_epoch_today fresh natively, so
        // the overlay's post-midnight Isha resolution never depends on Dart
        // having run after midnight. todayEpochs[0] is today's Fajr epoch.
        todayEpochs?.getOrNull(0)?.let { fajrEpoch ->
            try {
                flutterPrefs.edit().putLong("flutter.fajr_epoch_today", fajrEpoch).apply()
                NativeLogger.log(context, "fajr_epoch_today updated natively: $fajrEpoch")
            } catch (e: Exception) {
                NativeLogger.log(context, "fajr_epoch_today native write FAILED: ${e.message}")
            }
        }

        val globalDefault = flutterPrefs.getString("flutter.adhan_muezzin_id", "nafis") ?: "nafis"
        // Shared downloaded-muezzin path (rule 43): Dart downloads to
        // getApplicationSupportDirectory()/adhans/<id>.mp3, which is
        // filesDir/adhans on Android. The old native path
        // (app_flutter/adhan/) never matched, so downloaded muezzins
        // silently fell back. resolveSoundUri also checks the old
        // location for files placed there by older builds.
        val adhanDirPath = context.filesDir.absolutePath + "/adhans/"
        
        var scheduledCount = 0
        // Epoch actually scheduled for Fajr (100), if any — used to dedupe
        // 100 vs 110 when both would cover tomorrow's Fajr.
        var fajrAdhanEpoch: Long? = null

        // Pre-calculate tomorrow's epochs — used as fallback when today's prayer already passed
        val tomorrowEpochsFallback: LongArray? = try {
            val tomDate = tomorrowDate
            val tomTimes = NativePrayerManager.calculatePrayerTimes(context, tomDate)
            if (tomTimes != null) longArrayOf(
                tomTimes.fajr.time, tomTimes.dhuhr.time, tomTimes.asr.time,
                tomTimes.maghrib.time, tomTimes.isha.time
            ) else getEpochsFromCache(context, tomDate)
        } catch (e: Exception) { null }

        for (i in 0..4) {
            val todayEpochRaw = (todayEpochs[i] / 60_000L) * 60_000L
            val tomEpochRaw = tomorrowEpochsFallback?.getOrNull(i)?.let { (it / 60_000L) * 60_000L }

            val candidates = listOfNotNull(todayEpochRaw, tomEpochRaw)
            
            var adhanScheduled = false
            var preScheduled = false
            var iqamaScheduled = false

            for ((candidateIndex, epoch) in candidates.withIndex()) {
                var engName = PRAYER_NAMES_EN[i]
                var arName  = PRAYER_NAMES_AR[i]
                var payload = "prayer"

                // Jumuah Check: If it's Dhuhr and the epoch is Friday
                val calendar = java.util.Calendar.getInstance()
                calendar.timeInMillis = epoch
                if (i == 1 && calendar.get(java.util.Calendar.DAY_OF_WEEK) == java.util.Calendar.FRIDAY) {
                    engName = "Jumuah"
                    arName = "الجمعة"
                    payload = "jumuah"
                }

                // Rotating Nusuk texts: a different (title, body) every day
                // per prayer (dayOfYear % poolSize). engName lowercased is
                // the pool key: "fajr"/"dhuhr"/"jumuah"/"asr"/"maghrib"/
                // "isha" — Jumuah (Friday Dhuhr) uses the single-entry
                // "jumuah" pool, so Friday keeps its special text. Null
                // (missing/bad JSON) falls back to the fixed text below.
                val rotatingAdhan =
                    PrayerNotificationTexts.rotatingText(
                        context,
                        engName.lowercase(java.util.Locale.ROOT),
                    )
                val adhanBody = rotatingAdhan?.second ?: when (engName) {
                    "Fajr" -> "من صلى الفجر في جماعة فهو في ذمة الله"
                    "Dhuhr" -> "لا تجعل عملك يلهيك عن أداء الصلاة"
                    "Jumuah" -> "فيه ساعة لا يوافقها عبد مسلم يسأل الله شيئا إلا أعطاه إياه"
                    "Asr" -> "حافظوا على الصلوات والصلاة الوسطى"
                    "Maghrib" -> "لا يزال الناس بخير ما عجلوا الفطر"
                    "Isha" -> "صلاة العشاء في جماعة كقيام نصف الليل"
                    else -> "حان موعد صلاة $arName"
                }

                val iqamaBody = if (engName == "Fajr") "تقام الآن صلاة الفجر .. أفلح من صلى" else "تقام الآن صلاة $arName .. استووا واعتدلوا"
                val preBody = "الدعاء لا يرد بين الأذان والإقامة .. استعد للصلاة"

                // ── ADHAN ─────────────────────────────────────────────────────────
                if (!adhanScheduled && epoch > System.currentTimeMillis()) {
                    // Single source of truth for the adhan enable: adhan_mode_<Name>,
                    // falling back to the legacy notif_prayer_<name> bool only when
                    // no mode was ever saved. AlarmReceiver no longer re-checks
                    // the legacy bool, so a stale false there cannot kill an
                    // adhan this scheduler decided to fire.
                    val adhanMode = adhanMode(flutterPrefs, engName)
                    var adhanOk = adhanMode == "none"
                    NativeLogger.log(context, "Adhan $engName (id ${PRAYER_IDS[i]}): mode=$adhanMode epoch=$epoch")
                    if (adhanMode != "none") {
                        val sound = adhanSoundFor(flutterPrefs, engName, globalDefault)
                        if (safeSchedule(
                            context, alarmManager,
                            id              = PRAYER_IDS[i],
                            epochMs         = epoch,
                            title           = rotatingAdhan?.first ?: "أذان $arName",
                            body            = adhanBody,
                            soundName       = if (adhanMode == "silent_notif") "silent_notif" else sound,
                            customSoundName = sound,
                            payload         = payload,
                            audioPath       = adhanDirPath + sound + ".mp3"
                        )) { scheduledCount++; adhanOk = true }

                        // Remember which epoch Fajr (100) was scheduled for so
                        // tomorrow's Fajr block can dedupe against 110.
                        if (i == 0 && adhanOk) fajrAdhanEpoch = epoch

                        // ── التذكير المبكر قبل الأذان (overlay فقط) ─────────────────
                        val preAdhanReminderMins = getSafeInt(flutterPrefs, "flutter.pre_adhan_reminder_minutes", 0)
                        if (preAdhanReminderMins > 0) {
                            val preAdhanEpoch = epoch - (preAdhanReminderMins * 60_000L)
                            if (preAdhanEpoch > System.currentTimeMillis()) {
                                if (safeSchedule(
                                    context, alarmManager,
                                    id              = 6000 + i,
                                    epochMs         = preAdhanEpoch,
                                    title           = "تذكير صلاة $arName",
                                    body            = "باقي $preAdhanReminderMins دقيقة على أذان $arName",
                                    soundName       = "silent_notif",
                                    customSoundName = null,
                                    payload         = "prayer",
                                    audioPath       = null
                                )) scheduledCount++
                            } else {
                                // P3-4: the new trigger is already past — the
                                // old 6000+i alarm must not survive: it would
                                // fire later showing a wrong "باقي X دقيقة"
                                // (the receiver reads the *new* minutes).
                                safeCancel(context, alarmManager, 6000 + i)
                            }
                        } else {
                            safeCancel(context, alarmManager, 6000 + i)
                        }
                    } else {
                        safeCancel(context, alarmManager, PRAYER_IDS[i])
                        safeCancel(context, alarmManager, 6000 + i)
                    }
                    // Only a landed (or disabled) adhan stops the
                    // tomorrow candidate from being tried.
                    adhanScheduled = adhanOk
                }

                // ── PRE-PRAYER ─────────────────────────────────────────────────────
                val preMins  = getSafeInt(flutterPrefs, "flutter.time_pre_$engName", 15)
                val preEpoch = epoch - (preMins * 60_000L)
                if (!preScheduled && preEpoch > System.currentTimeMillis()) {
                    val preMode = flutterPrefs.getString("flutter.pre_mode_$engName", null)
                        ?: if (flutterPrefs.getBoolean("flutter.notif_pre_$engName", false)) "sound" else "none"
                    var preOk = preMode == "none"
                    if (preMode != "none") {
                        val defaultPreSound = "pre_${engName.lowercase()}"
                        val preSoundRaw = flutterPrefs.getString("flutter.pre_sound_$engName", null)
                            ?.takeIf { it.isNotBlank() }
                            ?: defaultPreSound
                        // Original sound or user's custom file only —
                        // never a muezzin/adhan sound here.
                        val preSound = NonAdhanSoundPolicy.sanitize(preSoundRaw, defaultPreSound)
                        val preAudioPath = if (NonAdhanSoundPolicy.isCustom(preSound)) {
                            flutterPrefs.getString("flutter.pre_sound_${engName}_custom_path", null)
                                ?.takeIf { java.io.File(it).exists() }
                        } else null
                        val preEffective = if (NonAdhanSoundPolicy.isCustom(preSound) && preAudioPath == null) defaultPreSound else preSound
                        if (safeSchedule(
                            context, alarmManager,
                            id              = PRE_IDS[i],
                            epochMs         = preEpoch,
                            title           = "تنبيه $arName",
                            body            = preBody,
                            soundName       = if (preMode == "silent_notif") "silent_notif" else preEffective,
                            customSoundName = preEffective,
                            payload         = payload,
                            audioPath       = preAudioPath
                        )) { scheduledCount++; preOk = true }
                    } else {
                        safeCancel(context, alarmManager, PRE_IDS[i])
                    }
                    preScheduled = preOk
                }

                // ── IQAMA ──────────────────────────────────────────────────────────
                val iqamaMins  = getSafeInt(flutterPrefs, "flutter.iqama_minutes_$engName", 15)
                val iqamaEpoch = epoch + (iqamaMins * 60_000L)
                if (!iqamaScheduled && iqamaEpoch > System.currentTimeMillis()) {
                    val iqamaMode = iqamaMode(flutterPrefs, engName)
                    var iqamaOk = iqamaMode == "none"
                    if (iqamaMode != "none") {
                        val iqamaSoundRaw = flutterPrefs.getString("flutter.iqama_sound_$engName", "iqama") ?: "iqama"
                        val iqamaSound = NonAdhanSoundPolicy.sanitize(iqamaSoundRaw, "iqama")
                        val iqamaAudioPath = if (NonAdhanSoundPolicy.isCustom(iqamaSound)) {
                            flutterPrefs.getString("flutter.iqama_sound_${engName}_custom_path", null)
                                ?.takeIf { java.io.File(it).exists() }
                        } else null
                        val iqamaEffective = if (NonAdhanSoundPolicy.isCustom(iqamaSound) && iqamaAudioPath == null) "iqama" else iqamaSound
                        if (safeSchedule(
                            context, alarmManager,
                            id              = IQAMA_IDS[i],
                            epochMs         = iqamaEpoch,
                            title           = "إقامة $arName",
                            body            = iqamaBody,
                            soundName       = if (iqamaMode == "silent_notif") "silent_notif" else iqamaEffective,
                            customSoundName = iqamaEffective,
                            payload         = payload,
                            audioPath       = iqamaAudioPath
                        )) {
                            scheduledCount++; iqamaOk = true
                            // A landed arm for THIS epoch clears only
                            // its own failure record. Arming tomorrow
                            // must never silently overwrite today's
                            // still-future iqama failure (audit): the
                            // record stays until today lands or passes,
                            // and verify/banner keep reporting it.
                            clearIqamaFailureIfEpoch(context, IQAMA_IDS[i], iqamaEpoch)
                            if (candidateIndex > 0) {
                                val failedEpoch = iqamaFailureEpoch(context, IQAMA_IDS[i])
                                if (failedEpoch > System.currentTimeMillis()) {
                                    NativeLogger.logEvent(
                                        context, "iqama_tomorrow_armed_today_failure_preserved",
                                        mapOf("alarmId" to IQAMA_IDS[i], "failedEpoch" to failedEpoch, "armedEpoch" to iqamaEpoch, "reason" to "today_iqama_schedule_failed"),
                                    )
                                }
                            }
                        } else {
                            recordIqamaFailure(context, IQAMA_IDS[i], iqamaEpoch, candidateIndex)
                        }
                    } else {
                        safeCancel(context, alarmManager, IQAMA_IDS[i])
                        clearIqamaFailure(context, IQAMA_IDS[i], "iqama_disabled")
                    }
                    iqamaScheduled = iqamaOk
                }
            }
            // Delete-old guarantee: when no future candidate landed
            // (today passed and tomorrow unavailable, or scheduling
            // failed), the previous arm for this identity must not
            // survive and fire at the old timing.
            if (!adhanScheduled) {
                safeCancel(context, alarmManager, PRAYER_IDS[i])
                safeCancel(context, alarmManager, 6000 + i)
                NativeLogger.logEvent(
                    context, "stale_prayer_alarm_cancelled",
                    mapOf("alarmId" to PRAYER_IDS[i], "kind" to "adhan", "reason" to "no_future_candidate"),
                )
            }
            if (!preScheduled) {
                safeCancel(context, alarmManager, PRE_IDS[i])
                NativeLogger.logEvent(
                    context, "stale_prayer_alarm_cancelled",
                    mapOf("alarmId" to PRE_IDS[i], "kind" to "pre_adhan", "reason" to "no_future_candidate"),
                )
            }
            if (!iqamaScheduled) {
                safeCancel(context, alarmManager, IQAMA_IDS[i])
                NativeLogger.logEvent(
                    context, "stale_prayer_alarm_cancelled",
                    mapOf("alarmId" to IQAMA_IDS[i], "kind" to "iqama", "reason" to "no_future_candidate"),
                )
            }
        }

        // ── TOMORROW'S FAJR — guarantees midnight continuity ──────────────────
        if (tomorrowFajrEpoch != null) {
            val tFajrMode = adhanMode(flutterPrefs, "Fajr")
            val epoch = (tomorrowFajrEpoch / 60_000L) * 60_000L
            NativeLogger.log(context, "Tomorrow Fajr (110): mode=$tFajrMode epoch=$epoch fajr100Epoch=$fajrAdhanEpoch")
            if (tFajrMode != "none") {
                val fajr100Epoch = fajrAdhanEpoch
                val fajrEpochDiffMs =
                    if (fajr100Epoch != null) epoch - fajr100Epoch else null
                if (fajr100Epoch != null && fajrEpochDiffMs != null &&
                    fajrEpochDiffMs in -AlarmIdPolicy.ADHAN_DUPLICATE_WINDOW_MS..AlarmIdPolicy.ADHAN_DUPLICATE_WINDOW_MS
                ) {
                    // DEDUPE (tolerance, not exact equality): 100 was
                    // already scheduled for tomorrow's Fajr (evening
                    // app open: today's Fajr passed, so the loop used
                    // tomorrow's epoch for 100). Exact-equality dedupe
                    // missed a 60s split — offset change / stale cache
                    // vs fresh calculation — and both fired. Within
                    // 10 minutes it is the same Fajr: keep 100 only.
                    // Today-vs-tomorrow differs by ~24h, unaffected.
                    safeCancel(context, alarmManager, 110)
                    NativeLogger.log(
                        context,
                        "Tomorrow Fajr: 100 already covers tomorrow's Fajr " +
                            "(fajr100Epoch=$fajr100Epoch epoch110=$epoch " +
                            "diffMs=$fajrEpochDiffMs) — 110 cancelled (dedupe)",
                    )
                } else {
                    val sound = adhanSoundFor(flutterPrefs, "Fajr", globalDefault)
                    if (safeSchedule(
                        context, alarmManager,
                        id              = 110,
                        epochMs         = epoch,
                        title           = "أذان الفجر",
                        body            = "حان موعد صلاة الفجر",
                        soundName       = if (tFajrMode == "silent_notif") "silent_notif" else sound,
                        customSoundName = sound,
                        payload         = "prayer",
                        audioPath       = adhanDirPath + sound + ".mp3"
                    )) scheduledCount++
                }
            } else {
                safeCancel(context, alarmManager, 110)
            }
        }

        if (tomorrowFajrEpoch == null) {
            safeCancel(context, alarmManager, 110)
            NativeLogger.logEvent(context, "alarm_schedule_skipped", mapOf("alarmId" to 110, "type" to "adhan_Fajr", "reason" to "tomorrow_fajr_epoch_unavailable", "outcome" to "stale_cancelled"))
        }

        // ── PRE-FAJR SELF-CHECK (Proposal #15) ───────────────────────────
        // A verification ~30 min before the Fajr that 100 covers, re-running
        // scheduleToday if alarm 100 is missing, so a lost midnight
        // refresh is healed before Fajr instead of only being noticed
        // afterwards (banner). Armed on every engine run — FLAG_UPDATE_CURRENT
        // replaces the previous check — and handled in AlarmReceiver
        // (no notification, just the check). Skipped when the Fajr adhan
        // is disabled (mode "none"): there is nothing to heal. A stale
        // boot-restore is harmless: MainActivity.scheduleAlarmInternal
        // drops specific-date alarms more than 1 min past, and the boot
        // path runs scheduleToday, which re-arms a fresh check.
        // BUG FIX (Dec 9 2026): the check used to arm for tomorrowFajrEpoch
        // (the NEXT day's Fajr), so the 00:01 midnight refresh replaced the
        // same-day check with the next day's before it ever fired — on Dec 9
        // it was armed 3x for Dec 10 04:37 and never for Dec 9 04:37, and no
        // "Pre-Fajr self-check: Fajr adhan (100) armed." line exists. It now
        // tracks fajrAdhanEpoch (the Fajr 100 is actually scheduled for), so
        // a midnight refresh can only replace a check that already fired.
        if (fajrAdhanEpoch != null && adhanMode(flutterPrefs, "Fajr") != "none") {
            val checkEpoch = (fajrAdhanEpoch / 60_000L) * 60_000L - PRE_FAJR_CHECK_BEFORE_MS
            if (checkEpoch > now) {
                val checkArmed = safeSchedule(
                    context, alarmManager,
                    id              = PRE_FAJR_SELF_CHECK_ALARM_ID,
                    epochMs         = checkEpoch,
                    title           = "فحص أذان الفجر",
                    body            = "تحقق ذاتي من جدولة أذان الفجر قبل موعده",
                    soundName       = "silent_notif",
                    customSoundName = null,
                    payload         = "prefajr_self_check",
                    audioPath       = null
                )
                NativeLogger.logEvent(context, if (checkArmed) "alarm_scheduled" else "alarm_schedule_failed", mapOf("alarmId" to PRE_FAJR_SELF_CHECK_ALARM_ID, "type" to "pre_fajr_self_check", "nextEpoch" to checkEpoch, "fajrEpoch" to fajrAdhanEpoch, "outcome" to if (checkArmed) "armed" else "failed"))
            }
        }

        // ── POST-FAJR VERIFY ─────────────────────────────────────────────
        // Defense-in-depth for a silently dropped Fajr adhan (Dec 9 2026:
        // 100 armed + verified at 00:01, never fired, no cancel/reboot;
        // the pre-Fajr check above cannot catch this — its probe only
        // proves the PendingIntent exists, not that AlarmManager delivers
        // it). ~2 min after the Fajr that 100 covers, AlarmReceiver checks
        // the "alarm_100_last_fired_ms" marker and, if it is absent, shows
        // the صلاتي prayer-focus overlay for Fajr SILENTLY (same overlay
        // the adhan branch shows, same watchdog — no adhan audio, no
        // notification). The adhan is NEVER fired late: Yousef's decision
        // Dec 9 2026 — a late adhan could be mistaken for the next prayer.
        // Armed on every engine run next to the pre-Fajr check; it always
        // tracks fajrAdhanEpoch, so the midnight refresh can only replace
        // a verify that already fired. Skipped when the Fajr adhan is
        // disabled (mode "none"). The expected Fajr epoch rides in the
        // payload ("postfajr_verify:<epochMs>") so the handler knows
        // which Fajr to verify without a prefs lookup.
        if (fajrAdhanEpoch != null && adhanMode(flutterPrefs, "Fajr") != "none") {
            val verifyEpoch = (fajrAdhanEpoch / 60_000L) * 60_000L + POST_FAJR_VERIFY_AFTER_MS
            if (verifyEpoch > now) {
                val verifyArmed = safeSchedule(
                    context, alarmManager,
                    id              = POST_FAJR_VERIFY_ALARM_ID,
                    epochMs         = verifyEpoch,
                    title           = "تحقق من أذان الفجر",
                    body            = "تحقق من إطلاق أذان الفجر بعد موعده",
                    soundName       = "silent_notif",
                    customSoundName = null,
                    payload         = "postfajr_verify:${(fajrAdhanEpoch / 60_000L) * 60_000L}",
                    audioPath       = null
                )
                NativeLogger.logEvent(context, if (verifyArmed) "alarm_scheduled" else "alarm_schedule_failed", mapOf("alarmId" to POST_FAJR_VERIFY_ALARM_ID, "type" to "post_fajr_verify", "nextEpoch" to verifyEpoch, "fajrEpoch" to fajrAdhanEpoch, "outcome" to if (verifyArmed) "armed" else "failed"))
            }
        }

        // ── SUNRISE (الشروق) ───────────────────────────────────────────────
        val todaySunriseEpoch = if (todayEpochs.size >= 6) todayEpochs[5] else null
        if (todaySunriseEpoch != null) {
            val sunriseMode = flutterPrefs.getString("flutter.sunrise_mode", null)
                ?: if (flutterPrefs.getBoolean("flutter.notif_sunrise", true)) "sound" else "none"
            // Rotating Nusuk text for Shurouq (same text both branches —
            // it is picked by day, so today/tomorrow share the entry).
            // Falls back to the fixed "الشروق" / "حان موعد الشروق".
            val rotatingShurouq =
                PrayerNotificationTexts.rotatingText(context, "shurouq")
            val sunriseEpochMs = (todaySunriseEpoch / 60_000L) * 60_000L
            var sunriseScheduled = false
            if (sunriseMode != "none") {
                if (sunriseEpochMs > now) {
                    // Today's shurooq hasn't happened yet → schedule it
                    if (safeSchedule(
                        context, alarmManager,
                        id              = 736,
                        epochMs         = sunriseEpochMs,
                        title           = rotatingShurouq?.first ?: "الشروق",
                        body            = rotatingShurouq?.second ?: "حان موعد الشروق",
                        soundName       = if (sunriseMode == "silent_notif") "silent_notif" else "time_shurooq",
                        customSoundName = "time_shurooq",
                        payload         = "home",
                        audioPath       = null
                    )) { scheduledCount++; sunriseScheduled = true }
                } else {
                    // Today's shurooq already passed → schedule tomorrow's using cache
                    val tomorrowDate = tomorrowDate
                    val tomorrowEpochs = getEpochsFromCache(context, tomorrowDate)
                    val tomorrowSunriseMs = if (tomorrowEpochs != null && tomorrowEpochs.size >= 6)
                        (tomorrowEpochs[5] / 60_000L) * 60_000L else null
                    if (tomorrowSunriseMs != null && tomorrowSunriseMs > now) {
                        if (safeSchedule(
                            context, alarmManager,
                            id              = 736,
                            epochMs         = tomorrowSunriseMs,
                            title           = rotatingShurouq?.first ?: "الشروق",
                            body            = rotatingShurouq?.second ?: "حان موعد الشروق",
                            soundName       = if (sunriseMode == "silent_notif") "silent_notif" else "time_shurooq",
                            customSoundName = "time_shurooq",
                            payload         = "home",
                            audioPath       = null
                        )) { scheduledCount++; sunriseScheduled = true }
                    }
                }
                if (!sunriseScheduled) {
                    safeCancel(context, alarmManager, 736)
                    NativeLogger.logEvent(
                        context, "stale_prayer_alarm_cancelled",
                        mapOf("alarmId" to 736, "kind" to "sunrise", "reason" to "no_future_candidate"),
                    )
                }
            } else {
                safeCancel(context, alarmManager, 736)
            }

            // ── DUHA (الضحى) ────────────────────────────────────────────────
            // Default ON ("sound") — Yousef's decision 2026-12-05: the
            // Duha notification should fire unless the user turns it off.
            // A saved setting is still respected: this default applies
            // only when no "duha_mode_notif" value was ever saved.
            val duhaModeNotif = flutterPrefs.getString("flutter.duha_mode_notif", "sound") ?: "sound"
            var duhaScheduled = false
            if (duhaModeNotif != "none") {
                // Rotating Nusuk text for Duha (picked by day, same entry
                // for the today and tomorrow branches). Falls back to the
                // fixed "صلاة الضحى" / "صلاة الأوابين".
                val rotatingDuha =
                    PrayerNotificationTexts.rotatingText(context, "duha")
                val mode = flutterPrefs.getString("flutter.duha_mode", "start") ?: "start"
                val duhaTimeMs = when (mode) {
                    "start" -> sunriseEpochMs + (20 * 60_000L)
                    "mid" -> sunriseEpochMs + ((todayEpochs[1] - sunriseEpochMs) / 2) // Halfway to Dhuhr (todayEpochs[1])
                    "after_mins" -> {
                        val mins = getSafeInt(flutterPrefs, "flutter.duha_custom_minutes", 15)
                        sunriseEpochMs + (mins * 60_000L)
                    }
                    "before_dhuhr_mins" -> {
                        val mins = getSafeInt(flutterPrefs, "flutter.duha_custom_minutes", 15)
                        todayEpochs[1] - (mins * 60_000L)
                    }
                    else -> sunriseEpochMs + (20 * 60_000L)
                }

                if (duhaTimeMs > now) {
                    if (safeSchedule(
                        context, alarmManager,
                        id              = 732,
                        epochMs         = (duhaTimeMs / 60_000L) * 60_000L,
                        title           = rotatingDuha?.first ?: "صلاة الضحى",
                        body            = rotatingDuha?.second ?: "صلاة الأوابين",
                        soundName       = if (duhaModeNotif == "silent_notif") "silent_notif" else "time_duha",
                        customSoundName = "time_duha",
                        payload         = "home",
                        audioPath       = null
                    )) { scheduledCount++; duhaScheduled = true }
                } else {
                    // Today's Duha already passed → schedule tomorrow's Duha
                    val tomorrowDate = tomorrowDate
                    val tomorrowEpochs = getEpochsFromCache(context, tomorrowDate)
                    val tomorrowSunriseMs = if (tomorrowEpochs != null && tomorrowEpochs.size >= 6) (tomorrowEpochs[5] / 60_000L) * 60_000L else null
                    if (tomorrowSunriseMs != null) {
                        val tomorrowDhuhrMs = tomorrowEpochs!![1]
                        val tomorrowDuhaTimeMs = when (mode) {
                            "start" -> tomorrowSunriseMs + (20 * 60_000L)
                            "mid" -> tomorrowSunriseMs + ((tomorrowDhuhrMs - tomorrowSunriseMs) / 2)
                            "after_mins" -> {
                                val mins = getSafeInt(flutterPrefs, "flutter.duha_custom_minutes", 15)
                                tomorrowSunriseMs + (mins * 60_000L)
                            }
                            "before_dhuhr_mins" -> {
                                val mins = getSafeInt(flutterPrefs, "flutter.duha_custom_minutes", 15)
                                tomorrowDhuhrMs - (mins * 60_000L)
                            }
                            else -> tomorrowSunriseMs + (20 * 60_000L)
                        }
                        if (tomorrowDuhaTimeMs > now) {
                            if (safeSchedule(
                                context, alarmManager,
                                id              = 732,
                                epochMs         = (tomorrowDuhaTimeMs / 60_000L) * 60_000L,
                                title           = rotatingDuha?.first ?: "صلاة الضحى",
                                body            = rotatingDuha?.second ?: "صلاة الأوابين",
                                soundName       = if (duhaModeNotif == "silent_notif") "silent_notif" else "time_duha",
                                customSoundName = "time_duha",
                                payload         = "home",
                                audioPath       = null
                            )) { scheduledCount++; duhaScheduled = true }
                        }
                    }
                }
                if (!duhaScheduled) {
                    safeCancel(context, alarmManager, 732)
                    NativeLogger.logEvent(
                        context, "stale_prayer_alarm_cancelled",
                        mapOf("alarmId" to 732, "kind" to "duha", "reason" to "no_future_candidate"),
                    )
                }
            } else {
                safeCancel(context, alarmManager, 732)
            }
        }

        if (todayEpochs.size >= 5) {
            try {
                NativeEventScheduler.scheduleEvents(
                    context, todayEpochs, tomorrowFajrEpoch ?: 0L,
                )
                NativeLogger.log(context, "Successfully scheduled NativeEventScheduler alarms.")
            } catch (e: Exception) {
                NativeLogger.log(context, "Exception scheduling NativeEventScheduler alarms: ${e.message}")
            }
        }

        // ── ADHAN SELF-CHECK ──────────────────────────────────────────────
        // Verify the 5 adhan PendingIntents actually exist after scheduling.
        // A SecurityException swallowed by safeSchedule (e.g. exact-alarm
        // access revoked) would otherwise leave a prayer silently unscheduled.
        // Strict here (no fired-grace): scheduling was just attempted, so a
        // still-missing alarm is a real failure, not a rebuild in flight.
        val missingAdhan = verifyAdhanAlarms(context, applyFiredGrace = false)
        val inexactAdhan = inexactAdhanAlarms(context)
        val missingIqama = verifyIqamaAlarms(context, applyFiredGrace = false)
        val inexactIqama = inexactIqamaAlarms(context)
        if (missingIqama.isNotEmpty()) {
            NativeLogger.log(context, "Iqama self-check: MISSING iqama alarms: $missingIqama — iqama will NOT fire for these prayers!")
        }
        if (inexactIqama.isNotEmpty()) {
            NativeLogger.log(context, "Iqama self-check: INEXACT iqama alarms $inexactIqama — Android may batch these minutes late.")
        }
        if (inexactAdhan.isNotEmpty()) {
            NativeLogger.log(context, "Adhan self-check: INEXACT adhan alarms $inexactAdhan — Android may batch these minutes late; exact-alarm access is unavailable.")
        }
        if (missingAdhan.isEmpty()) {
            NativeLogger.log(context, "Adhan self-check: all enabled adhan alarms present (100-104).")
        } else {
            NativeLogger.log(context, "Adhan self-check: MISSING adhan alarms: $missingAdhan — adhan will NOT fire for these prayers!")
        }

        // P3-1: WidgetUpdateHelper is the single owner of the midnight
        // refresh (9999). Arming it here — on every engine run — also
        // re-arms it after a force-stop + app open, when no boot broadcast
        // will come to restore it.
        try {
            WidgetUpdateHelper.scheduleMidnightRefresh(context)
        } catch (e: Exception) {
            NativeLogger.log(context, "Midnight refresh arming failed: ${e.javaClass.simpleName}: ${e.message}")
        }

        NativeLogger.logEvent(context, "schedule_today_completed", mapOf("scheduled" to scheduledCount, "missingAdhan" to missingAdhan.joinToString(","), "inexactAdhan" to inexactAdhan.joinToString(","), "missingIqama" to missingIqama.joinToString(","), "inexactIqama" to inexactIqama.joinToString(","), "exactAccess" to ExactAlarmScheduler.exactAccessAvailable(context)))

        try {
            NativeAzkarScheduler.scheduleAzkar(context, scheduleWirdAfter = false)
            NativeLogger.log(context, "Native azkar and ruqyah alarms rescheduled with prayer engine.")
        } catch (e: Exception) {
            NativeLogger.log(context, "Native azkar reschedule failed: ${e.javaClass.simpleName}")
        }
        try {
            PrayerSilenceScheduler.schedule(context)
        } catch (e: Exception) {
            NativeLogger.log(context, "PrayerSilence scheduling failed: ${e.message}")
        }

        // Proposal #9: persist when this scheduleToday run completed so
        // Dart can confirm a (debounced) pre-adhan reschedule actually
        // landed. Only written on the success path — the early CRITICAL
        // ERROR return above skips it, so a failed run never confirms.
        try {
            flutterPrefs.edit().putLong("flutter.last_schedule_today_ms", System.currentTimeMillis()).apply()
        } catch (e: Exception) {
            NativeLogger.log(context, "last_schedule_today_ms write failed: ${e.message}")
        }
    }

    /**
     * Single source of truth for whether a prayer's adhan is enabled:
     * adhan_mode_<Name> ("sound" / "silent_notif" / "none"), falling back to
     * the legacy notif_prayer_<name> bool only when no mode was ever saved.
     * Used by the scheduler, the adhan self-check, the post-Fajr verify
     * and the diagnostics channel — AlarmReceiver must NOT re-decide this
     * from the legacy bool.
     */
    fun adhanMode(flutterPrefs: SharedPreferences, engName: String): String {
        return flutterPrefs.getString("flutter.adhan_mode_$engName", null)
            ?: if (flutterPrefs.getBoolean("flutter.notif_prayer_${engName.lowercase()}", true)) "sound" else "none"
    }

    /**
     * Per-prayer muezzin: canonical key adhan_sound_<Name> (capitalised,
     * written by prayer_alarms_screen), then the legacy lowercase key
     * adhan_sound_<name> (written by the global muezzin picker), then
     * the global default. Both Dart writers now write both casings.
     */
    fun adhanSoundFor(flutterPrefs: SharedPreferences, engName: String, globalDefault: String): String {
        return flutterPrefs.getString("flutter.adhan_sound_$engName", null)
            ?: flutterPrefs.getString("flutter.adhan_sound_${engName.lowercase()}", null)
            ?: globalDefault
    }

    /**
     * One alarm's failure (e.g. SecurityException from setAlarmClock when
     * exact-alarm access was revoked) must not abort the whole day's
     * scheduling — scheduleToday keeps going and the self-check at the end
     * reports the missing alarm.
     */
    private fun safeSchedule(
        context: Context,
        alarmManager: AlarmManager,
        id: Int,
        epochMs: Long,
        title: String,
        body: String,
        soundName: String,
        customSoundName: String?,
        payload: String,
        audioPath: String? = null
    ): Boolean {
        return try {
            scheduleSingleAlarm(context, alarmManager, id, epochMs, title, body, soundName, customSoundName, payload, audioPath)
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "alarm_schedule_failed", e, mapOf("alarmId" to id, "trigger" to "schedule_today"))
            false
        }
    }

    private fun safeCancel(context: Context, alarmManager: AlarmManager, id: Int) {
        try {
            cancelSingleAlarm(context, alarmManager, id)
        } catch (e: Exception) {
            NativeLogger.log(context, "scheduleToday: FAILED to cancel alarm $id: ${e.javaClass.simpleName}: ${e.message}")
        }
    }

    /** FLAG_NO_CREATE lookup: true when AlarmManager still holds this alarm. */
    fun isAdhanAlarmScheduled(context: Context, id: Int): Boolean {
        return try {
            val intent = Intent(context, AlarmReceiver::class.java)
            val pi = PendingIntent.getBroadcast(
                context, id, intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE
            )
            pi != null
        } catch (e: Exception) {
            false
        }
    }

    /**
     * Returns the adhan IDs (100-104) that SHOULD be scheduled (mode !=
     * "none") but have no PendingIntent in AlarmManager. Fajr counts as
     * covered when either 100 or tomorrow's Fajr (110) exists, because the
     * 100-vs-110 dedupe intentionally keeps only one of them.
     *
     * P3-5 (time-blindness): a one-shot that fired minutes ago is not
     * "missing" — its replacement is still being rebuilt (the 110-fire
     * path, or a scheduleToday coalesced into the 12s debounce). With
     * [applyFiredGrace] (the default, for checkAdhanAlarms) an alarm that
     * fired within the last 5 minutes counts as covered; the scheduleToday
     * self-check passes false, because scheduling was just attempted there
     * and a still-missing alarm is a real failure.
     * Used by the scheduleToday self-check and the checkAdhanAlarms
     * diagnostics channel.
     */
    fun verifyAdhanAlarms(context: Context, applyFiredGrace: Boolean = true): List<Int> {
        val flutterPrefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val missing = mutableListOf<Int>()
        for (i in 0..4) {
            val mode = adhanMode(flutterPrefs, PRAYER_NAMES_EN[i])
            if (mode == "none") continue
            if (isAdhanAlarmScheduled(context, PRAYER_IDS[i])) continue
            // Fajr is also covered by tomorrow's Fajr alarm (110).
            if (i == 0 && isAdhanAlarmScheduled(context, 110)) continue
            if (applyFiredGrace && firedWithinGraceMs(context, PRAYER_IDS[i], i == 0)) {
                NativeLogger.log(context, "verifyAdhanAlarms: ${PRAYER_IDS[i]} treated as covered — fired within the last 5 min, replacement in flight")
                continue
            }
            missing.add(PRAYER_IDS[i])
        }
        return missing
    }

    /**
     * Enabled adhan IDs armed INEXACTLY (batched delivery, minutes
     * late possible). Existence alone used to pass the self-check;
     * the UI banner and diagnostics use this so a degraded state
     * is visible instead of reported as healthy.
     */
    fun inexactAdhanAlarms(context: Context): List<Int> {
        // Armed-flag truth, NOT current permission: after the user
        // grants exact access the already-armed alarms are still the
        // inexact ones until a rebuild lands. Returning empty on
        // permission alone hid that state and the banner lied.
        val flutterPrefs = context.getSharedPreferences(
            "FlutterSharedPreferences", Context.MODE_PRIVATE,
        )
        val nativePrefs = context.getSharedPreferences(
            "AzkarNativePrefs", Context.MODE_PRIVATE,
        )
        val inexact = mutableListOf<Int>()
        for (i in 0..4) {
            if (adhanMode(flutterPrefs, PRAYER_NAMES_EN[i]) == "none") continue
            val id = if (i == 0 && !isAdhanAlarmScheduled(context, 100) &&
                isAdhanAlarmScheduled(context, 110)
            ) 110 else PRAYER_IDS[i]
            if (isAdhanAlarmScheduled(context, id) &&
                (!nativePrefs.contains("alarm_${id}_exact") ||
                    !nativePrefs.getBoolean("alarm_${id}_exact", false))
            ) {
                inexact.add(id)
            }
        }
        return inexact
    }

    /** Iqama enable, same single-source rule as [adhanMode]. */
    fun iqamaMode(flutterPrefs: SharedPreferences, engName: String): String {
        return flutterPrefs.getString("flutter.iqama_mode_$engName", null)
            ?: if (flutterPrefs.getBoolean("flutter.iqama_enabled_$engName", false)) "sound" else "none"
    }

    private fun iqamaFailureEpoch(context: Context, id: Int): Long =
        context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
            .getLong("alarm_${id}_schedule_failed_epoch", 0L)

    private fun recordIqamaFailure(context: Context, id: Int, epochMs: Long, candidateIndex: Int) {
        // Keep the EARLIEST still-future failure: a tomorrow failure
        // must not replace today's, and vice versa the record is the
        // banner's evidence until that epoch lands or passes.
        val existing = iqamaFailureEpoch(context, id)
        if (existing > System.currentTimeMillis() && existing <= epochMs) {
            NativeLogger.logEvent(
                context, "iqama_schedule_failed_earlier_failure_preserved",
                mapOf("alarmId" to id, "failedEpoch" to existing, "alsoFailedEpoch" to epochMs, "candidateIndex" to candidateIndex),
            )
            return
        }
        context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE).edit()
            .putLong("alarm_${id}_schedule_failed_epoch", epochMs)
            .putLong("alarm_${id}_schedule_failed_at_ms", System.currentTimeMillis())
            .putString("alarm_${id}_schedule_failed_reason", "safe_schedule_returned_false")
            .apply()
        NativeLogger.logEvent(
            context, "iqama_schedule_failed_recorded",
            mapOf("alarmId" to id, "failedEpoch" to epochMs, "candidateIndex" to candidateIndex, "reason" to "safe_schedule_returned_false"),
        )
    }

    private fun clearIqamaFailureIfEpoch(context: Context, id: Int, epochMs: Long) {
        if (iqamaFailureEpoch(context, id) == epochMs) {
            clearIqamaFailure(context, id, "iqama_armed_for_failed_epoch")
        }
    }

    private fun clearIqamaFailure(context: Context, id: Int, reason: String) {
        val prefs = context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
        if (!prefs.contains("alarm_${id}_schedule_failed_epoch")) return
        prefs.edit()
            .remove("alarm_${id}_schedule_failed_epoch")
            .remove("alarm_${id}_schedule_failed_at_ms")
            .remove("alarm_${id}_schedule_failed_reason")
            .apply()
        NativeLogger.logEvent(context, "iqama_schedule_failure_cleared", mapOf("alarmId" to id, "reason" to reason))
    }

    /**
     * Enabled iqama IDs (5000-5004) with no PendingIntent, plus any
     * whose recorded schedule failure is still in the future even if
     * tomorrow's arm overwrote the PendingIntent. The iqama family
     * previously had NO verify at all: a missing/inexact iqama was
     * invisible to self-check, banner and log summary.
     */
    fun verifyIqamaAlarms(context: Context, applyFiredGrace: Boolean = true): List<Int> {
        val flutterPrefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val missing = mutableListOf<Int>()
        for (i in 0..4) {
            if (iqamaMode(flutterPrefs, PRAYER_NAMES_EN[i]) == "none") continue
            val id = IQAMA_IDS[i]
            val failedEpoch = iqamaFailureEpoch(context, id)
            if (failedEpoch > System.currentTimeMillis()) {
                missing.add(id)
                continue
            }
            if (isAdhanAlarmScheduled(context, id)) continue
            if (applyFiredGrace && firedWithinGraceMs(context, id, false)) {
                NativeLogger.log(context, "verifyIqamaAlarms: $id treated as covered — fired within the last 5 min, chaining rebuild in flight")
                continue
            }
            missing.add(id)
        }
        return missing
    }

    /** Enabled iqama IDs armed inexactly, by armed flag (not permission). */
    fun inexactIqamaAlarms(context: Context): List<Int> {
        val flutterPrefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val nativePrefs = context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
        val inexact = mutableListOf<Int>()
        for (i in 0..4) {
            if (iqamaMode(flutterPrefs, PRAYER_NAMES_EN[i]) == "none") continue
            val id = IQAMA_IDS[i]
            if (isAdhanAlarmScheduled(context, id) &&
                (!nativePrefs.contains("alarm_${id}_exact") ||
                    !nativePrefs.getBoolean("alarm_${id}_exact", false))
            ) {
                inexact.add(id)
            }
        }
        return inexact
    }

    /** True when [alarmId] (or, for Fajr, tomorrow's Fajr 110) fired recently. */
    private fun firedWithinGraceMs(context: Context, alarmId: Int, alsoCheck110: Boolean): Boolean {
        return try {
            val prefs = context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
            val now = System.currentTimeMillis()
            val lastFired = prefs.getLong("alarm_${alarmId}_last_fired_ms", 0L)
            if (lastFired > 0L && now - lastFired < FIRED_GRACE_MS) return true
            if (alsoCheck110) {
                val lastFired110 = prefs.getLong("alarm_110_last_fired_ms", 0L)
                if (lastFired110 > 0L && now - lastFired110 < FIRED_GRACE_MS) return true
            }
            false
        } catch (_: Exception) {
            false
        }
    }

        /**
     * Schedules a single alarm using setAlarmClock() — pierces Doze mode completely.
     * FLAG_UPDATE_CURRENT cancels the existing alarm for this ID before setting the new one.
     * Also persists metadata to AzkarNativePrefs so the boot-reschedule chain is maintained.
     */
    fun scheduleSingleAlarm(
        context: Context,
        alarmManager: AlarmManager,
        id: Int,
        epochMs: Long,
        title: String,
        body: String,
        soundName: String,
        customSoundName: String?,
        payload: String,
        audioPath: String? = null
    ): Boolean {
        val now = System.currentTimeMillis()
        // Skip alarms that are in the past to prevent immediate firing
        if (epochMs <= now) {
            NativeLogger.logEvent(context, "alarm_schedule_skipped", mapOf("alarmId" to id, "type" to NotificationLogPolicy.typeFor(id, payload, title), "reason" to "past_epoch", "nextEpoch" to epochMs, "nowEpoch" to now))
            return false
        }
        val replacedExisting = PendingIntent.getBroadcast(
            context, id, Intent(context, AlarmReceiver::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE,
        ) != null

        val intent = Intent(context, AlarmReceiver::class.java).apply {
            putExtra("alarm_id",          id)
            putExtra("title",             title)
            putExtra("body",              body)
            putExtra("sound_name",        soundName)
            putExtra("custom_sound_name", customSoundName)
            putExtra("payload",           payload)
            // Epoch-drift guard (rule 43): AlarmReceiver suppresses an
            // adhan firing >10 min from this epoch.
            putExtra("scheduled_epoch",   epochMs)
            putExtra(
                ExactAlarmScheduler.EXTRA_DELIVERY_PATH,
                ExactAlarmScheduler.DELIVERY_PRIMARY,
            )
            if (audioPath != null) putExtra("audio_path", audioPath)
        }

        val pi = PendingIntent.getBroadcast(
            context, id, intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )

        // Exact form via the shared writer: setAlarmClock pierces
        // Doze; the inexact last resort is batched by Android and
        // was the ~2-minute-late adhan (2026-12-29) — it is now
        // reported, persisted and surfaced, never silent.
        val outcome = ExactAlarmScheduler.schedule(context, epochMs, pi)
        val exactOutcome = outcome.exact
        if (!outcome.exact) {
            NativeLogger.logEvent(
                context, "alarm_scheduled_inexact_degraded",
                mapOf(
                    "alarmId" to id, "type" to NotificationLogPolicy.typeFor(id, payload, title), "nextEpoch" to epochMs,
                    "method" to outcome.method,
                    "reason" to (outcome.reason ?: "unknown"),
                    "effect" to "android_may_batch_and_deliver_minutes_late",
                ),
            )
        }

        // Redundant same-instant backup for adhan/pre/iqama
        // (2026-12-30: Isha alarm_clock exact delivered 112s late
        // on Samsung while idle; 2027-01-01: Asr iqama alarm_clock
        // exact delivered 118s late, scheduled 14:57:00 fired
        // 14:58:58). A second exact alarm on the OTHER delivery
        // path (setExactAndAllowWhileIdle) at the same epoch,
        // distinct PendingIntent request code but the same
        // alarm_id extra: whichever lands first plays, the
        // persisted duplicate gate in AlarmReceiver drops the
        // second and logs which path won.
        try {
            val backupOutcome = ExactAlarmScheduler
                .scheduleSameInstantBackup(context, id, epochMs, intent)
            if (backupOutcome != null) {
                val backupEvent = when (id) {
                    in 5000..5004 -> "iqama_backup_alarm_armed"
                    in 3000..3004 -> "pre_adhan_backup_alarm_armed"
                    else -> "adhan_backup_alarm_armed"
                }
                NativeLogger.logEvent(
                    context, backupEvent,
                    mapOf(
                        "alarmId" to id,
                        "type" to NotificationLogPolicy.typeFor(id, payload, title),
                        "nextEpoch" to epochMs,
                        "exact" to backupOutcome.exact,
                        "method" to backupOutcome.method,
                        "reason" to if (id in 5000..5004) {
                            "oem_deferred_alarm_clock_2027_01_01"
                        } else {
                            "oem_deferred_alarm_clock_2026_12_30"
                        },
                    ),
                )
            }
        } catch (e: Exception) {
            val backupFailedEvent = when (id) {
                in 5000..5004 -> "iqama_backup_alarm_failed"
                in 3000..3004 -> "pre_adhan_backup_alarm_failed"
                else -> "adhan_backup_alarm_failed"
            }
            NativeLogger.logFailure(
                context, backupFailedEvent, e,
                mapOf("alarmId" to id, "nextEpoch" to epochMs),
            )
        }

        // Cancel any legacy flutter_local_notifications alarms with the same ID
        try {
            val legacyIntent = Intent().setClassName(context, "com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver")
            val legacyPi = PendingIntent.getBroadcast(context, id, legacyIntent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            alarmManager.cancel(legacyPi)
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "alarm_cancel_failed", e, mapOf("alarmId" to id, "type" to NotificationLogPolicy.typeFor(id, payload, title), "identity" to "legacy"))
        }

        // Case 40: keep the device-protected Fajr snapshot current
        // so a reboot before first unlock can still arm Fajr.
        DirectBootFajr.snapshot(context, id, epochMs, title, body, soundName, customSoundName)

        // Persist so the boot-reschedule chain knows this alarm was active.
        // Hour/minute (and date) are persisted too: rescheduleAllAlarms
        // rebuilds from these fields, and without them prayer alarms came
        // back at a wrong default 06:00.
        val triggerCal = java.util.Calendar.getInstance().apply { timeInMillis = epochMs }
        context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE).edit().apply {
            putBoolean("alarm_${id}_active",      true)
            putString("alarm_${id}_sound",        soundName)
            putString("alarm_${id}_title",        title)
            putString("alarm_${id}_body",         body)
            putString("alarm_${id}_payload",      payload)
            putInt("alarm_${id}_hour",            triggerCal.get(java.util.Calendar.HOUR_OF_DAY))
            putInt("alarm_${id}_minute",          triggerCal.get(java.util.Calendar.MINUTE))
            putInt("alarm_${id}_year",            triggerCal.get(java.util.Calendar.YEAR))
            putInt("alarm_${id}_month",           triggerCal.get(java.util.Calendar.MONTH) + 1)
            putInt("alarm_${id}_day",             triggerCal.get(java.util.Calendar.DAY_OF_MONTH))
            putLong("alarm_${id}_scheduled_epoch", epochMs)
            putBoolean("alarm_${id}_exact", exactOutcome)
            // Persist the downloaded-muezzin path so a boot reschedule
            // keeps it (it was intent-only before, so reboot lost it).
            if (audioPath != null) putString("alarm_${id}_audioPath", audioPath)
            else remove("alarm_${id}_audioPath")
            if (customSoundName != null) putString("alarm_${id}_custom_sound", customSoundName)
            apply()
        }
        NativeLogger.logEvent(
            context, if (replacedExisting) "alarm_replaced" else "alarm_scheduled",
            mapOf("alarmId" to id, "type" to NotificationLogPolicy.typeFor(id, payload, title), "nextEpoch" to epochMs, "sound" to soundName, "exact" to exactOutcome, "method" to outcome.method, "trigger" to "native_prayer_scheduler"),
        )
        return true
    }

    private fun cancelSingleAlarm(context: Context, alarmManager: AlarmManager, id: Int) {
        // Case 40: a cancelled/disabled Fajr must not fire from the
        // direct-boot snapshot after a reboot.
        DirectBootFajr.clearIfMatches(context, id)
        try {
            val intent = Intent(context, AlarmReceiver::class.java)
            val existingPi = PendingIntent.getBroadcast(
                context, id, intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE
            )
            val pi = existingPi ?: PendingIntent.getBroadcast(
                context, id, intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            alarmManager.cancel(pi)

            // Cancel the redundant same-instant backup with its
            // primary (adhan/pre/iqama), so a disabled or moved
            // iqama never fires from the backup identity.
            ExactAlarmScheduler.cancelSameInstantBackup(context, id)

            // Also cancel legacy
            val legacyIntent = Intent().setClassName(context, "com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver")
            val legacyPi = PendingIntent.getBroadcast(context, id, legacyIntent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            alarmManager.cancel(legacyPi)
            
            context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE).edit().apply {
                remove("alarm_${id}_active")
                apply()
            }
            NativeLogger.logEvent(context, "alarm_cancelled", mapOf("alarmId" to id, "type" to NotificationLogPolicy.typeFor(id, null, null), "existed" to (existingPi != null), "reason" to "prayer_disabled_or_reschedule"))
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "alarm_cancel_failed", e, mapOf("alarmId" to id, "type" to NotificationLogPolicy.typeFor(id, null, null)))
        }
    }

    /**
     * Safely reads an Int stored by Flutter's shared_preferences package.
     * Flutter persists int values as Long on Android, so we must handle both types.
     */
    private fun getSafeInt(prefs: android.content.SharedPreferences, key: String, default: Int): Int {
        return when (val v = prefs.all[key]) {
            is Long   -> v.toInt()
            is Int    -> v
            is Float  -> v.toInt()
            is String -> v.toIntOrNull() ?: default
            else      -> default
        }
    }

    private fun getEpochsFromCache(context: Context, date: Date): LongArray? {
        try {
            val prefs = context.getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)
            val jsonStr = prefs.getString("prayer_times_30d", null) ?: return null
            val root = org.json.JSONObject(jsonStr)
            val dateKey = java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US).format(date)
            if (root.has(dateKey)) {
                val dayObj = root.getJSONObject(dateKey)
                return longArrayOf(
                    dayObj.getLong("f"),
                    dayObj.getLong("d"),
                    dayObj.getLong("a"),
                    dayObj.getLong("m"),
                    dayObj.getLong("i"),
                    dayObj.getLong("s")
                )
            }
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "prayer_cache_parse_failed", e)
        }
        return null
    }
}
