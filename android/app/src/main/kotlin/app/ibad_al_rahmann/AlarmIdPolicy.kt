package app.ibad_al_rahmann

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences

/**
 * Single source of truth for alarm-ID ownership (AI_RULES rule 43).
 *
 * Every alarm ID has exactly one owner and one repeat behaviour. The
 * 2026-12-18 notification audit found the old "<1000 chains daily"
 * default turning dated one-shots (tomorrow-Fajr 110, suhoor/iftar
 * 400-429, widget 999) into daily midnight alarms, and legacy IDs
 * resurrecting through rescheduleAllAlarms because their prefs were
 * never wiped. Chaining is therefore an ALLOWLIST: anything not
 * listed here is a dated one-shot, is deactivated when it fires, and
 * is re-armed only by its owning scheduler.
 */
internal object AlarmIdPolicy {

    enum class Chaining { DAILY, WEEKLY, INTERVAL, CUSTOM_DAILY, NONE }

    /** Daily fixed-clock azkar/ruqyah (NativeAzkarScheduler). */
    val dailyIds: Set<Int> = setOf(1, 3, 4, 5)

    /** Weekly fixed-clock reminders. */
    val weeklyIds: IntRange = 6..8

    /** Interval chains: salawat 950/8000-8999, takbeerat 9000-9199.
     *  Restricted-takbeerat one-shots (9020-9034) sit in the takbeerat
     *  range but carry interval 0, and the chaining code only re-arms
     *  when interval > 0, so they never chain. */
    fun isIntervalId(id: Int): Boolean =
        id == 950 || id in 8000..8999 || id in 9000..9199

    /** Custom reminders: fixed daily clock time. */
    val customDailyIds: IntRange = 10000..10011

    fun chainingFor(id: Int): Chaining = when {
        id in dailyIds -> Chaining.DAILY
        id in weeklyIds -> Chaining.WEEKLY
        isIntervalId(id) -> Chaining.INTERVAL
        id in customDailyIds -> Chaining.CUSTOM_DAILY
        else -> Chaining.NONE
    }

    /** Adhan IDs (today 100-104, tomorrow 110-114). */
    fun isAdhanId(id: Int): Boolean = id in 100..114

    /**
     * IDs owned by a native scheduler that re-arms them itself
     * (NativePrayerScheduler / WidgetUpdateHelper). rescheduleAllAlarms
     * must never rebuild these from persisted prefs: doing so armed
     * 110 next to 100 for the same Fajr (duplicate adhan).
     */
    fun isNativeOwnedId(id: Int): Boolean =
        id in 100..114 || id in 3000..3014 || id in 5000..5014 ||
            id in 6000..6014 || id == 732 || id == 736 ||
            id == 999 || id == 9999 ||
            id == NativePrayerScheduler.PRE_FAJR_SELF_CHECK_ALARM_ID ||
            id == NativePrayerScheduler.POST_FAJR_VERIFY_ALARM_ID

    /**
     * Legacy IDs from retired native engines. Cancelled AND wiped
     * (every alarm_<id>_* pref) on every scheduleToday pass, so a
     * boot/app-open reschedule can never resurrect them:
     * 2000-2007 old native night/Ramadan engine (qiyam 2002 duplicated
     * Dart 2551-2557, suhoor 2007 duplicated Dart 410-412),
     * 720-729 old fasting, 2350-2362 old Kahf/salawat (includes
     * LegacyKahfAlarmIds).
     */
    val legacySweepIds: Set<Int> =
        (2000..2007).toSet() + (720..729).toSet() + (2350..2362).toSet()

    fun isLegacyId(id: Int): Boolean = id in legacySweepIds

    /** Current fasting/qiyam IDs that must survive the stale sweep. */
    val currentFastingQiyamIds: Set<Int> =
        setOf(2407, 2453) + (2501..2507).toSet() +
            (2551..2557).toSet() + (2600..2602).toSet() + (2650..2652).toSet()

    /**
     * Stale fasting/qiyam IDs from older ID schemes (e.g. Thursday
     * 2450/2452, qiyam 2550). One-time migration sweep: cancel + wipe.
     * Current IDs (Mon 2407, Thu 2453, white days 2501-2507, qiyam
     * 2551-2557, first-third 2600-2602, midnight 2650-2652) survive.
     */
    fun isStaleMigrationId(id: Int): Boolean = when {
        id in currentFastingQiyamIds -> false
        id in 2400..2549 -> true
        id == 2550 -> true
        id in 2558..2599 -> true
        id in 2603..2649 -> true
        id in 2653..2699 -> true
        else -> false
    }

    val staleMigrationIds: Set<Int> =
        ((2400..2699).filter { isStaleMigrationId(it) }).toSet()

    /** rescheduleAllAlarms may only rebuild IDs it actually owns. */
    fun mayRescheduleFromPrefs(id: Int): Boolean =
        !isNativeOwnedId(id) && !isLegacyId(id) && !isStaleMigrationId(id)

    // ── Epoch drift guard (adhan 100-114) ─────────────────────────────
    const val EPOCH_DRIFT_TOLERANCE_MS: Long = 10 * 60 * 1000L

    /**
     * True when an adhan firing is more than [EPOCH_DRIFT_TOLERANCE_MS]
     * away from the epoch it was scheduled for (either direction).
     * Such a firing is a stale/chained alarm, never a real prayer:
     * reschedule only, no adhan, no overlay. A missing epoch (0)
     * cannot prove drift and does not block.
     */
    fun isEpochDriftTooLarge(
        scheduledEpochMs: Long,
        firedAtMs: Long,
        toleranceMs: Long = EPOCH_DRIFT_TOLERANCE_MS,
    ): Boolean {
        if (scheduledEpochMs <= 0L) return false
        val drift = firedAtMs - scheduledEpochMs
        return drift > toleranceMs || drift < -toleranceMs
    }

    /**
     * Plausible prayer-epoch ordering for one civil day:
     * fajr < sunrise < dhuhr < asr < maghrib < isha, all within a
     * 20-hour span. Guards against a corrupt cache/calculation arming
     * e.g. Fajr at midnight. [epochs] is
     * [fajr, dhuhr, asr, maghrib, isha, sunrise].
     */
    fun arePrayerEpochsPlausible(epochs: LongArray): Boolean {
        if (epochs.size < 6) return false
        val fajr = epochs[0]
        val dhuhr = epochs[1]
        val asr = epochs[2]
        val maghrib = epochs[3]
        val isha = epochs[4]
        val sunrise = epochs[5]
        if (fajr <= 0L || sunrise <= 0L || dhuhr <= 0L ||
            asr <= 0L || maghrib <= 0L || isha <= 0L
        ) return false
        if (!(fajr < sunrise && sunrise < dhuhr && dhuhr < asr &&
                asr < maghrib && maghrib < isha)
        ) return false
        if (isha - fajr > 20 * 60 * 60 * 1000L) return false
        return true
    }

    /**
     * Cancel [ids] in AlarmManager (AlarmReceiver + legacy
     * flutter_local_notifications identities) and wipe every
     * alarm_<id>_* pref, so nothing can resurrect them. The
     * *_last_fired_ms marker is preserved (post-Fajr verify reads it).
     * Returns how many IDs had any persisted state.
     */
    fun cancelAndWipe(context: Context, ids: Collection<Int>): Int {
        val alarmManager =
            context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
        val prefs = context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
        val editor = prefs.edit()
        var wiped = 0
        for (id in ids) {
            try {
                val intent = Intent(context, AlarmReceiver::class.java)
                val pi = PendingIntent.getBroadcast(
                    context, id, intent,
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE,
                )
                if (pi != null) {
                    alarmManager?.cancel(pi)
                    pi.cancel()
                }
            } catch (e: Exception) {
                NativeLogger.logFailure(context, "alarm_cancel_failed", e, mapOf("alarmId" to id, "identity" to "native"))
            }
            try {
                val legacyIntent = Intent().setClassName(
                    context,
                    "com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver",
                )
                val legacyPi = PendingIntent.getBroadcast(
                    context, id, legacyIntent,
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE,
                )
                if (legacyPi != null) {
                    alarmManager?.cancel(legacyPi)
                    legacyPi.cancel()
                }
            } catch (e: Exception) {
                NativeLogger.logFailure(context, "alarm_cancel_failed", e, mapOf("alarmId" to id, "identity" to "legacy"))
            }
            if (wipeAlarmPrefs(prefs, editor, id)) wiped++
        }
        editor.apply()
        NativeLogger.logEvent(
            context, "alarms_cancelled",
            mapOf("count" to ids.size, "wiped" to wiped, "reason" to "cancel_and_wipe"),
        )
        return wiped
    }

    /**
     * Remove every alarm_<id>_* key except the last-fired marker.
     * Returns true when anything was removed.
     */
    fun wipeAlarmPrefs(
        prefs: SharedPreferences,
        editor: SharedPreferences.Editor,
        id: Int,
    ): Boolean {
        val prefix = "alarm_${id}_"
        var removed = false
        for (key in prefs.all.keys) {
            if (key.startsWith(prefix) && key != "alarm_${id}_last_fired_ms") {
                editor.remove(key)
                removed = true
            }
        }
        // Even with no other keys, an explicit inactive flag stops any
        // reader that defaults active=true from reviving the ID.
        editor.putBoolean("alarm_${id}_active", false)
        return removed
    }
}
