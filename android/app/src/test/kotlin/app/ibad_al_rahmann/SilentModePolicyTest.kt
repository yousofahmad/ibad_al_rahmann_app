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
    fun bypassOnPlaysEvenSilentButNotDnd() {
        // Cases 11/12: silent override and DND override are separate.
        for (sound in sounds) {
            assertEquals(SilentModePolicy.Decision.PLAY,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_SILENT, all, true))
            assertEquals(SilentModePolicy.Decision.DND,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_SILENT, none, true))
            assertEquals(SilentModePolicy.Decision.DND,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_VIBRATE, priority, true))
        }
    }

    @Test
    fun dndOverridePlaysThroughDndButNotRingerSilent() {
        for (sound in sounds) {
            assertEquals(SilentModePolicy.Decision.PLAY,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_NORMAL, none, false,
                    overrideDnd = true))
            assertEquals(SilentModePolicy.Decision.PLAY,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_NORMAL, priority, false,
                    overrideDnd = true))
            // DND override alone does not cross ringer silent/vibrate.
            assertEquals(SilentModePolicy.Decision.RINGER_SILENT,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_SILENT, none, false,
                    overrideDnd = true))
            assertEquals(SilentModePolicy.Decision.RINGER_VIBRATE,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_VIBRATE, priority, false,
                    overrideDnd = true))
            // Both overrides together cross both gates.
            assertEquals(SilentModePolicy.Decision.PLAY,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_SILENT, none, true,
                    overrideDnd = true))
        }
    }

    @Test
    fun inCallNeverPlaysEvenWithOverrides() {
        // Case 19: visual + vibration only during a call.
        for (sound in sounds) {
            assertEquals(SilentModePolicy.Decision.IN_CALL,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_NORMAL, all, true,
                    overrideDnd = true, inCall = true))
            assertEquals(SilentModePolicy.Decision.IN_CALL,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_SILENT, all, false,
                    prayerSilenceManagedActive = true, inCall = true))
        }
        // App-silent still wins over in-call (no vibration either:
        // evaluate only vibrates for IN_CALL / vibrate mode).
        assertEquals(SilentModePolicy.Decision.APP_SILENT,
            SilentModePolicy.decide("ruqyah", AudioManager.RINGER_MODE_NORMAL, all, true,
                inCall = true))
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
    fun prayerSilenceWindowPlaysEveryAppSoundButManualDndStillBlocks() {
        // Case 8: not adhan-only — every app sound plays in-window.
        for (sound in sounds) {
            assertEquals(sound, SilentModePolicy.Decision.PLAY,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_SILENT, all, false, true))
            assertEquals(sound, SilentModePolicy.Decision.PLAY,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_VIBRATE, alarms, false, true))
            assertEquals(sound, SilentModePolicy.Decision.DND,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_SILENT, none, false, true))
            // ...unless the separate DND override is on.
            assertEquals(sound, SilentModePolicy.Decision.PLAY,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_SILENT, none, false, true,
                    overrideDnd = true))
            // Window over / stale flag: manual silent honoured again.
            assertEquals(sound, SilentModePolicy.Decision.RINGER_SILENT,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_SILENT, all, false, false))
        }
    }

    @Test
    fun manualQuietAfterAppVibrateSuppressesEvenBypassAndManaged() {
        // App silence was vibrate; the user manually switched to
        // silent/vibrate during the window. That manual choice wins
        // over bypass and over any stale app-managed claim.
        for (sound in sounds) {
            assertEquals(sound, SilentModePolicy.Decision.RINGER_SILENT,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_SILENT, all, true,
                    prayerSilenceManagedActive = true,
                    manualQuietOverrideActive = true))
            assertEquals(sound, SilentModePolicy.Decision.RINGER_VIBRATE,
                SilentModePolicy.decide(sound, AudioManager.RINGER_MODE_VIBRATE, all, true,
                    prayerSilenceManagedActive = true,
                    manualQuietOverrideActive = true))
        }
    }

    @Test
    fun vibrationMatrix() {
        assertTrue(SilentModePolicy.vibrationAllowed(AudioManager.RINGER_MODE_VIBRATE, all))
        assertTrue(SilentModePolicy.vibrationAllowed(AudioManager.RINGER_MODE_NORMAL, all))
        assertFalse(SilentModePolicy.vibrationAllowed(AudioManager.RINGER_MODE_SILENT, all))
        assertFalse(SilentModePolicy.vibrationAllowed(AudioManager.RINGER_MODE_VIBRATE, none))
    }
}
