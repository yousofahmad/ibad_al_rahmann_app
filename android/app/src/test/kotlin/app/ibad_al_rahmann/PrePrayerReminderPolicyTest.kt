package app.ibad_al_rahmann

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PrePrayerReminderPolicyTest {
    private val prayer = 1_000_000_000L

    @Test
    fun onTimeReminderShows() {
        assertTrue(PrePrayerReminderPolicy.shouldShow(prayer - 15 * 60_000L, prayer))
    }

    @Test
    fun exactlyFiveMinutesShows() {
        assertTrue(PrePrayerReminderPolicy.shouldShow(prayer - 5 * 60_000L, prayer))
    }

    @Test
    fun lateCatchUpUnderFiveMinutesCancelled() {
        // Isha reminder scheduled 18:11, delivered ~18:19 after reboot.
        assertFalse(PrePrayerReminderPolicy.shouldShow(prayer - 4 * 60_000L, prayer))
        assertFalse(PrePrayerReminderPolicy.shouldShow(prayer - 60_000L, prayer))
        assertFalse(PrePrayerReminderPolicy.shouldShow(prayer + 60_000L, prayer))
    }
}
