package app.ibad_al_rahmann

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AlarmIdPolicyTest {

    @Test
    fun chainingAllowlistOnly() {
        for (id in listOf(1, 3, 4, 5)) {
            assertEquals("$id", AlarmIdPolicy.Chaining.DAILY, AlarmIdPolicy.chainingFor(id))
        }
        for (id in 6..8) {
            assertEquals("$id", AlarmIdPolicy.Chaining.WEEKLY, AlarmIdPolicy.chainingFor(id))
        }
        for (id in listOf(950, 8000, 8500, 8999, 9000, 9100, 9199)) {
            assertEquals("$id", AlarmIdPolicy.Chaining.INTERVAL, AlarmIdPolicy.chainingFor(id))
        }
        for (id in 10000..10011) {
            assertEquals("$id", AlarmIdPolicy.Chaining.CUSTOM_DAILY, AlarmIdPolicy.chainingFor(id))
        }
    }

    @Test
    fun datedOneShotsNeverChain() {
        // The audit's midnight/duplicate sources, plus every other
        // dated family: adhan, suhoor/iftar, widget, fasting, qiyam,
        // kahf, qadaa, after-prayer, wird, eid, jumua.
        val oneShots = listOf(
            100, 101, 102, 103, 104, 110, 111, 114,
            400, 401, 402, 410, 411, 412, 429,
            732, 736, 999, 9999,
            2000, 2002, 2007, 2100, 2150, 2300,
            2407, 2453, 2501, 2507, 2551, 2557, 2600, 2650,
            2700, 2750, 2800, 2850, 2860, 2900, 2914,
            3000, 3004, 5000, 5004, 6000, 6004,
            600, 699, 100000, 874332, 874333,
        )
        for (id in oneShots) {
            assertEquals("$id must not chain", AlarmIdPolicy.Chaining.NONE, AlarmIdPolicy.chainingFor(id))
        }
    }

    @Test
    fun legacySweepCoversRetiredEnginesOnly() {
        for (id in 2000..2007) assertTrue("$id", AlarmIdPolicy.isLegacyId(id))
        for (id in 720..729) assertTrue("$id", AlarmIdPolicy.isLegacyId(id))
        for (id in 2350..2362) assertTrue("$id", AlarmIdPolicy.isLegacyId(id))
        assertTrue(AlarmIdPolicy.legacySweepIds.containsAll(LegacyKahfAlarmIds.all))
        // Current IDs are never legacy.
        for (id in AlarmIdPolicy.currentFastingQiyamIds) {
            assertFalse("$id", AlarmIdPolicy.isLegacyId(id))
        }
        for (id in listOf(1, 3, 4, 5, 100, 110, 2850, 2860, 2900)) {
            assertFalse("$id", AlarmIdPolicy.isLegacyId(id))
        }
    }

    @Test
    fun staleMigrationSweepKeepsCurrentFastingAndQiyam() {
        for (id in listOf(2400, 2406, 2408, 2450, 2452, 2454, 2500, 2508, 2549)) {
            assertTrue("$id stale", AlarmIdPolicy.isStaleMigrationId(id))
        }
        for (id in listOf(2550, 2558, 2599, 2603, 2649, 2653, 2699)) {
            assertTrue("$id stale", AlarmIdPolicy.isStaleMigrationId(id))
        }
        for (id in AlarmIdPolicy.currentFastingQiyamIds) {
            assertFalse("$id current", AlarmIdPolicy.isStaleMigrationId(id))
        }
        // Neighbouring families untouched.
        for (id in listOf(2300, 2700, 2750, 2800, 2850, 2900)) {
            assertFalse("$id", AlarmIdPolicy.isStaleMigrationId(id))
        }
    }

    @Test
    fun rescheduleFromPrefsSkipsNativeOwnedAndLegacy() {
        for (id in listOf(
            100, 110, 114, 3000, 3014, 5000, 5014, 6000, 6014,
            732, 736, 999, 9999, 874332, 874333,
            2002, 2007, 720, 2350, 2450, 2550,
        )) {
            assertFalse("$id", AlarmIdPolicy.mayRescheduleFromPrefs(id))
        }
        for (id in listOf(1, 3, 400, 411, 950, 2407, 2551, 2850, 2900, 10000)) {
            assertTrue("$id", AlarmIdPolicy.mayRescheduleFromPrefs(id))
        }
    }

    @Test
    fun epochDriftGuard() {
        val fajr = 1_700_000_000_000L
        assertFalse(AlarmIdPolicy.isEpochDriftTooLarge(fajr, fajr))
        assertFalse(AlarmIdPolicy.isEpochDriftTooLarge(fajr, fajr + 9 * 60_000L))
        assertFalse(AlarmIdPolicy.isEpochDriftTooLarge(fajr, fajr - 9 * 60_000L))
        // Chained 110 firing at midnight, hours before its Fajr epoch.
        assertTrue(AlarmIdPolicy.isEpochDriftTooLarge(fajr, fajr - 5 * 60 * 60_000L))
        // Stale alarm firing hours late.
        assertTrue(AlarmIdPolicy.isEpochDriftTooLarge(fajr, fajr + 60 * 60_000L))
        // Unknown epoch cannot prove drift.
        assertFalse(AlarmIdPolicy.isEpochDriftTooLarge(0L, fajr))
    }

    @Test
    fun prayerEpochOrderingPlausibility() {
        val h = 60 * 60 * 1000L
        val base = 1_700_000_000_000L
        // fajr, dhuhr, asr, maghrib, isha, sunrise
        assertTrue(
            AlarmIdPolicy.arePrayerEpochsPlausible(
                longArrayOf(base, base + 7 * h, base + 10 * h, base + 13 * h, base + 14 * h, base + h),
            ),
        )
        // Fajr at/after sunrise, swapped, zero, absurd span.
        assertFalse(
            AlarmIdPolicy.arePrayerEpochsPlausible(
                longArrayOf(base + 2 * h, base + 7 * h, base + 10 * h, base + 13 * h, base + 14 * h, base + h),
            ),
        )
        assertFalse(
            AlarmIdPolicy.arePrayerEpochsPlausible(
                longArrayOf(0L, base + 7 * h, base + 10 * h, base + 13 * h, base + 14 * h, base + h),
            ),
        )
        assertFalse(
            AlarmIdPolicy.arePrayerEpochsPlausible(
                longArrayOf(base, base + 7 * h, base + 10 * h, base + 13 * h, base + 30 * h, base + h),
            ),
        )
        assertFalse(AlarmIdPolicy.arePrayerEpochsPlausible(longArrayOf(base, base + h)))
    }

    @Test
    fun prayerIndexForAdhanIdMapsTodayAndTomorrowOntoSamePrayer() {
        for (i in 0..4) {
            assertEquals(i, AlarmIdPolicy.prayerIndexForAdhanId(100 + i))
            assertEquals(i, AlarmIdPolicy.prayerIndexForAdhanId(110 + i))
        }
        // Stale tomorrow identities, test adhan, neighbours: no prayer.
        for (id in listOf(105, 106, 107, 108, 109, 99999, 3000, 5000, 6000, 99, 115)) {
            assertEquals("$id", null, AlarmIdPolicy.prayerIndexForAdhanId(id))
        }
    }

    @Test
    fun staleTomorrowAdhanSweepIds() {
        assertEquals(
            listOf(105, 106, 107, 108, 109, 111, 112, 113, 114),
            AlarmIdPolicy.staleTomorrowAdhanIds,
        )
        // 110 is owned by the 100-vs-110 dedupe; pre/iqama/pre-adhan
        // families are never swept here.
        for (id in listOf(100, 101, 102, 103, 104, 110, 3011, 5011, 6011)) {
            assertFalse("$id", id in AlarmIdPolicy.staleTomorrowAdhanIds)
        }
    }

    @Test
    fun duplicateAdhanPersistedGate() {
        val t = 1_700_000_000_000L
        val min = 60_000L
        // No previous firing: always passes.
        assertFalse(AlarmIdPolicy.isDuplicateAdhan(0L, t, 0L, t))
        // The reported bug: rebuilt 101 fired at T-60s, stale 111
        // fires at raw T — same prayer, duplicate.
        assertTrue(
            AlarmIdPolicy.isDuplicateAdhan(t - min, t, t - min, t),
        )
        // Same epoch under the other identity (100 vs 110).
        assertTrue(AlarmIdPolicy.isDuplicateAdhan(t, t, t, t))
        // Window edge inclusive, beyond it passes.
        assertTrue(
            AlarmIdPolicy.isDuplicateAdhan(t, t + 10 * min, t, t + 10 * min),
        )
        assertFalse(
            AlarmIdPolicy.isDuplicateAdhan(t, t + 11 * min, t, t + 11 * min),
        )
        // Next day's same prayer (~24h) always passes.
        assertFalse(
            AlarmIdPolicy.isDuplicateAdhan(
                t, t + 24 * 60 * min, t, t + 24 * 60 * min,
            ),
        )
        // Unknown epoch: fired-within-window decides.
        assertTrue(AlarmIdPolicy.isDuplicateAdhan(t, 0L, t, t + 2 * min))
        assertFalse(AlarmIdPolicy.isDuplicateAdhan(0L, 0L, t, t + 11 * min))
        // Previous epoch known but no fired marker, epoch far: passes.
        assertFalse(
            AlarmIdPolicy.isDuplicateAdhan(t, t + 24 * 60 * min, 0L, t),
        )
    }

    @Test
    fun sameInstantBackupFamiliesAndGate() {
        for (id in listOf(100, 104, 110, 3000, 3004, 5000, 5004)) {
            assertTrue("$id", AlarmIdPolicy.hasSameInstantBackup(id))
        }
        for (id in listOf(105, 111, 3005, 5005, 6000, 99999)) {
            assertFalse("$id", AlarmIdPolicy.hasSameInstantBackup(id))
        }
        val t = 1_700_000_000_000L
        val min = 60_000L
        // Backup twin of the same epoch, 118s late: duplicate.
        assertTrue(
            AlarmIdPolicy.isDuplicateSameInstant(t, t, t, t + 118_000L),
        )
        // A timing edit moving the next iqama one minute is a new
        // instance, never suppressed by the previous firing.
        assertFalse(
            AlarmIdPolicy.isDuplicateSameInstant(t, t + min, t, t + min),
        )
        // Next day passes; no previous firing passes.
        assertFalse(
            AlarmIdPolicy.isDuplicateSameInstant(
                t, t + 24 * 60 * min, t, t + 24 * 60 * min,
            ),
        )
        assertFalse(AlarmIdPolicy.isDuplicateSameInstant(0L, t, 0L, t))
        // Unknown epoch: fired-within-window decides.
        assertTrue(AlarmIdPolicy.isDuplicateSameInstant(t, 0L, t, t + 2 * min))
        assertFalse(AlarmIdPolicy.isDuplicateSameInstant(t, 0L, t, t + 11 * min))
    }

    @Test
    fun idAuditRangesAreDisjoint() {
        // Legacy, stale-migration and current fasting/qiyam never overlap.
        assertTrue(
            AlarmIdPolicy.legacySweepIds.intersect(AlarmIdPolicy.staleMigrationIds).isEmpty(),
        )
        assertTrue(
            AlarmIdPolicy.legacySweepIds.intersect(AlarmIdPolicy.currentFastingQiyamIds).isEmpty(),
        )
        assertTrue(
            AlarmIdPolicy.staleMigrationIds.intersect(AlarmIdPolicy.currentFastingQiyamIds).isEmpty(),
        )
        // Chaining families never overlap native-owned adhan IDs.
        for (id in 100..114) {
            assertEquals(AlarmIdPolicy.Chaining.NONE, AlarmIdPolicy.chainingFor(id))
            assertTrue(AlarmIdPolicy.isAdhanId(id))
        }
    }
}
