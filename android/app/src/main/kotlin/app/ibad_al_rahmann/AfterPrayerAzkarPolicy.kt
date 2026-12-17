package app.ibad_al_rahmann

/**
 * Pure scheduling policy for the أذكار بعد الصلاة (after-prayer azkar)
 * notification. Kept Android-free so the ID/delay/toggle rules are
 * unit-testable on the JVM (AfterPrayerAzkarPolicyTest); the Dart mirror
 * is `lib/features/azkar/after_prayer_azkar_config.dart` — keep the
 * constants in sync.
 *
 * IDs are deterministic: 2900..2904 = today (Fajr..Isha), 2910..2914 =
 * tomorrow. A two-day window (same pattern as the prayer-type Khatma
 * wird) means a missed midnight refresh never drops a day; every
 * reschedule cancels all ten IDs before re-arming, so duplicates are
 * impossible. The range sits above the Kahf bases (2850/2860 + day
 * offset) and below the pre-prayer range (3000+).
 */
object AfterPrayerAzkarPolicy {

    const val ID_BASE = 2900
    const val DAY_STRIDE = 10
    const val PRAYERS_PER_DAY = 5
    const val DAYS_AHEAD = 2

    const val PAYLOAD = "azkar_after_prayer"
    const val MODE_KEY = "flutter.azkar_after_prayer_mode"
    const val ENABLED_KEY = "flutter.notif_azkar_after_prayer"
    const val DELAY_KEY = "flutter.azkar_after_prayer_delay_minutes"

    const val DEFAULT_DELAY_MINUTES = 15
    const val MIN_DELAY_MINUTES = 0
    const val MAX_DELAY_MINUTES = 60

    /** Prayer display names in Fajr..Isha order (Dhuhr becomes الجمعة on Friday). */
    val PRAYER_NAMES = listOf("الفجر", "الظهر", "العصر", "المغرب", "العشاء")

    fun idFor(dayOffset: Int, prayerIndex: Int): Int =
        ID_BASE + dayOffset * DAY_STRIDE + prayerIndex

    fun allIds(): List<Int> =
        (0 until DAYS_AHEAD).flatMap { day ->
            (0 until PRAYERS_PER_DAY).map { prayer -> idFor(day, prayer) }
        }

    fun isAfterPrayerAzkarId(alarmId: Int): Boolean = alarmId in allIds()

    fun clampDelayMinutes(raw: Int?): Int =
        (raw ?: DEFAULT_DELAY_MINUTES).coerceIn(MIN_DELAY_MINUTES, MAX_DELAY_MINUTES)

    /**
     * Enabled unless the mode is explicitly "none" or the legacy bool is
     * explicitly false. Absent prefs default to enabled, like the
     * morning/evening azkar modes.
     */
    fun isEnabled(mode: String?, legacyEnabled: Boolean?): Boolean {
        if (mode == "none") return false
        if (legacyEnabled == false) return false
        return true
    }

    fun isSilent(mode: String?): Boolean = mode == "silent_notif"

    data class PlannedAlarm(
        val id: Int,
        val prayerIndex: Int,
        val fireEpochMs: Long,
    )

    /**
     * Fire times for one day: each prayer epoch + delay, keeping only
     * future occurrences (a past one is dropped, never fired late).
     */
    fun planDay(
        dayOffset: Int,
        prayerEpochsMs: List<Long>,
        delayMinutes: Int,
        nowMs: Long,
    ): List<PlannedAlarm> {
        val delayMs = clampDelayMinutes(delayMinutes) * 60_000L
        return prayerEpochsMs.take(PRAYERS_PER_DAY).mapIndexedNotNull { index, epoch ->
            // Ceil to the next whole minute: alarms are minute-granular,
            // and truncating would fire up to 59s before the delay ends.
            val raw = epoch + delayMs
            val fire = if (raw % 60_000L == 0L) raw else raw + (60_000L - raw % 60_000L)
            if (fire <= nowMs) null
            else PlannedAlarm(idFor(dayOffset, index), index, fire)
        }
    }
}
