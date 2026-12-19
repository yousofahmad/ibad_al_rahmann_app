package app.ibad_al_rahmann

import org.junit.Assert.assertEquals
import org.junit.Test

class NotificationLogPolicyTest {
    @Test fun typesAreNamed() {
        assertEquals("adhan_Fajr", NotificationLogPolicy.typeFor(100, null, null))
        assertEquals("pre_adhan_Isha", NotificationLogPolicy.typeFor(3004, null, null))
        assertEquals("fasting_monday_thursday", NotificationLogPolicy.typeFor(2407, "fasting", null))
        assertEquals("fasting_white_days", NotificationLogPolicy.typeFor(2503, "fasting", null))
        assertEquals("occasion_eid", NotificationLogPolicy.typeFor(2100, null, null))
        assertEquals("occasion_takbeerat", NotificationLogPolicy.typeFor(9020, null, null))
        assertEquals("drive_sync_result", NotificationLogPolicy.typeFor(99999, null, null))
    }
}
