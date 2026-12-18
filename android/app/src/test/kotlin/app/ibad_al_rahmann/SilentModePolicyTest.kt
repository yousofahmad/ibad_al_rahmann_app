package app.ibad_al_rahmann

import android.app.NotificationManager
import android.media.AudioManager
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SilentModePolicyTest {
    private val sounds = listOf("nafis", "iqama", "saly_3ala_mo7amad", "default", "azkar")
    private val all = NotificationManager.INTERRUPTION_FILTER_ALL
    private val none = NotificationManager.INTERRUPTION_FILTER_NONE
    private val priority = NotificationManager.INTERRUPTION_FILTER_PRIORITY
    private val alarms = NotificationManager.INTERRUPTION_FILTER_ALARMS
    private val unknown = NotificationManager.INTERRUPTION_FILTER_UNKNOWN

    @Test
    fun silentOrVibrateNoBypassNeverPlaysAnyType() {
        for (sound in sounds) {
            assertEquals(sound, SilentModePolicy.Decision.RINGER_SILENT,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_SILENT, all, false))
            assertEquals(sound, SilentModePolicy.Decision.RINGER_VIBRATE,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_VIBRATE, all, false))
        }
    }

    @Test
    fun bypassOnPlaysEvenSilentAndDnd() {
        for (sound in sounds) {
            assertEquals(SilentModePolicy.Decision.PLAY,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_SILENT, none, true))
            assertEquals(SilentModePolicy.Decision.PLAY,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_VIBRATE, priority, true))
        }
    }

    @Test
    fun dndBlocksWithoutBypassAlarmsOnlyAllows() {
        for (sound in sounds) {
            assertEquals(SilentModePolicy.Decision.DND,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_NORMAL, none, false))
            assertEquals(SilentModePolicy.Decision.DND,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_NORMAL, priority, false))
            assertEquals(SilentModePolicy.Decision.PLAY,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_NORMAL, alarms, false))
            assertEquals(SilentModePolicy.Decision.PLAY,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_NORMAL, unknown, false))
            assertEquals(SilentModePolicy.Decision.PLAY,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_NORMAL, all, false))
        }
    }

    @Test
    fun appSilentSoundWinsOverBypass() {
        for (sound in listOf("silent_notif", "silent", "none", "ruqyah", "")) {
            assertEquals(sound, SilentModePolicy.Decision.APP_SILENT,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_NORMAL, all, true))
        }
    }

    @Test
    fun prayerSilenceWindowPlaysAdhanButManualDndStillBlocks() {
        assertEquals(SilentModePolicy.Decision.PLAY,
            SilentModePolicy.decide("nafis", AudioManager.RINGER_MODE_SILENT, all, false, true))
        assertEquals(SilentModePolicy.Decision.DND,
            SilentModePolicy.decide("nafis", AudioManager.RINGER_MODE_SILENT, none, false, true))
        // Window over / stale flag: manual silent honoured again.
        assertEquals(SilentModePolicy.Decision.RINGER_SILENT,
            SilentModePolicy.decide("nafis", AudioManager.RINGER_MODE_SILENT, all, false, false))
    }

    @Test
    fun vibrationMatrix() {
        assertTrue(SilentModePolicy.vibrationAllowed(AudioManager.RINGER_MODE_VIBRATE, all))
        assertTrue(SilentModePolicy.vibrationAllowed(AudioManager.RINGER_MODE_NORMAL, all))
        assertFalse(SilentModePolicy.vibrationAllowed(AudioManager.RINGER_MODE_SILENT, all))
        assertFalse(SilentModePolicy.vibrationAllowed(AudioManager.RINGER_MODE_VIBRATE, none))
    }
}
