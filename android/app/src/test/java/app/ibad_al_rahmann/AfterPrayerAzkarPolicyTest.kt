package app.ibad_al_rahmann

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Unit tests for [AfterPrayerAzkarPolicy] — pure logic, no Android
 * framework needed (runs as a local JVM unit test). Pins the
 * deterministic IDs, delay clamping, toggle semantics and the
 * reschedule plan (past occurrences dropped, never fired late).
 */
class AfterPrayerAzkarPolicyTest {

    @Test
    fun `ids are deterministic today and tomorrow ranges`() {
        assertEquals(
            listOf(2900, 2901, 2902, 2903, 2904, 2910, 2911, 2912, 2913, 2914),
            AfterPrayerAzkarPolicy.allIds(),
        )
        assertEquals(2900, AfterPrayerAzkarPolicy.idFor(0, 0))
        assertEquals(2914, AfterPrayerAzkarPolicy.idFor(1, 4))
        assertTrue(AfterPrayerAzkarPolicy.isAfterPrayerAzkarId(2903))
        assertTrue(AfterPrayerAzkarPolicy.isAfterPrayerAzkarId(2910))
        // Sibling ranges stay untouched: azkar 1/3/4/5, Kahf 2850s/2860s,
        // pre-prayer 3000+.
        assertFalse(AfterPrayerAzkarPolicy.isAfterPrayerAzkarId(1))
        assertFalse(AfterPrayerAzkarPolicy.isAfterPrayerAzkarId(2865))
        assertFalse(AfterPrayerAzkarPolicy.isAfterPrayerAzkarId(2905))
        assertFalse(AfterPrayerAzkarPolicy.isAfterPrayerAzkarId(3000))
    }

    @Test
    fun `delay defaults to 15 and clamps to 0-60`() {
        assertEquals(15, AfterPrayerAzkarPolicy.clampDelayMinutes(null))
        assertEquals(0, AfterPrayerAzkarPolicy.clampDelayMinutes(-5))
        assertEquals(0, AfterPrayerAzkarPolicy.clampDelayMinutes(0))
        assertEquals(20, AfterPrayerAzkarPolicy.clampDelayMinutes(20))
        assertEquals(60, AfterPrayerAzkarPolicy.clampDelayMinutes(600))
    }

    @Test
    fun `toggle - absent prefs enabled, none or legacy false disables`() {
        assertTrue(AfterPrayerAzkarPolicy.isEnabled(null, null))
        assertTrue(AfterPrayerAzkarPolicy.isEnabled("sound", true))
        assertTrue(AfterPrayerAzkarPolicy.isEnabled("silent_notif", null))
        assertFalse(AfterPrayerAzkarPolicy.isEnabled("none", true))
        assertFalse(AfterPrayerAzkarPolicy.isEnabled("sound", false))
        assertFalse(AfterPrayerAzkarPolicy.isEnabled(null, false))
        assertTrue(AfterPrayerAzkarPolicy.isSilent("silent_notif"))
        assertFalse(AfterPrayerAzkarPolicy.isSilent("sound"))
        assertFalse(AfterPrayerAzkarPolicy.isSilent(null))
    }

    @Test
    fun `planDay adds delay, ceils to minute, drops past prayers`() {
        val minute = 60_000L
        // Prayers at 05:00:30, 12:00, 15:30, 18:45, 20:15 (epoch minutes).
        val prayers = listOf(300 * minute + 30_000L, 720 * minute, 930 * minute, 1125 * minute, 1215 * minute)
        val now = 800 * minute // 13:20 — Fajr and Dhuhr already passed.
        val planned = AfterPrayerAzkarPolicy.planDay(0, prayers, 15, now)
        assertEquals(listOf(2902, 2903, 2904), planned.map { it.id })
        assertEquals(listOf(2, 3, 4), planned.map { it.prayerIndex })
        assertEquals(945 * minute, planned[0].fireEpochMs)
        assertEquals(1140 * minute, planned[1].fireEpochMs)
        assertEquals(1230 * minute, planned[2].fireEpochMs)
    }

    @Test
    fun `planDay ceils seconds so it never fires before the delay ends`() {
        val minute = 60_000L
        val prayers = listOf(300 * minute + 30_000L)
        val planned = AfterPrayerAzkarPolicy.planDay(1, prayers, 15, 0L)
        assertEquals(1, planned.size)
        assertEquals(2910, planned[0].id)
        // 05:00:30 + 15m = 05:15:30 → ceiled to 05:16, never 05:15.
        assertEquals(316 * minute, planned[0].fireEpochMs)
    }

    @Test
    fun `reschedule plan is stable - same inputs give same ids and times`() {
        val minute = 60_000L
        val prayers = listOf(300, 720, 930, 1125, 1215).map { it * minute }
        val first = AfterPrayerAzkarPolicy.planDay(0, prayers, 10, 0L)
        val second = AfterPrayerAzkarPolicy.planDay(0, prayers, 10, 0L)
        assertEquals(first, second)
        // Changing only the delay shifts every fire time, ids unchanged.
        val delayed = AfterPrayerAzkarPolicy.planDay(0, prayers, 30, 0L)
        assertEquals(first.map { it.id }, delayed.map { it.id })
        assertEquals(
            first.map { it.fireEpochMs + 20 * minute },
            delayed.map { it.fireEpochMs },
        )
    }
}
