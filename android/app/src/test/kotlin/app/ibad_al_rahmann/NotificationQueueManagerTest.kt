package app.ibad_al_rahmann

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Case 16 priority tiers: adhan > pre/iqama > others > silent. */
class NotificationQueueManagerTest {

    @Test
    fun adhanTier() {
        for (id in listOf(100, 101, 102, 103, 104, 110, 114, 99999)) {
            assertEquals(
                "id=$id",
                NotificationQueueManager.Priority.ADHAN,
                NotificationQueueManager.priorityFor(id, "nafis"),
            )
        }
    }

    @Test
    fun preAndIqamaTier() {
        for (id in listOf(3000, 3004, 3014, 5000, 5004, 5014)) {
            assertEquals(
                "id=$id",
                NotificationQueueManager.Priority.PRE_IQAMA,
                NotificationQueueManager.priorityFor(id, "default"),
            )
        }
    }

    @Test
    fun otherTier() {
        // Azkar, salawat, takbeerat, wird, custom reminders, duha/shurouq.
        for (id in listOf(1, 3, 732, 736, 950, 8000, 9000, 10000)) {
            assertEquals(
                "id=$id",
                NotificationQueueManager.Priority.OTHER,
                NotificationQueueManager.priorityFor(id, "default"),
            )
        }
    }

    @Test
    fun silentSoundsNeverOccupyAudioSlot() {
        for (sound in listOf("none", "silent", "silent_notif", "ruqyah", "ruqyah.mp3")) {
            assertEquals(
                "sound=$sound",
                NotificationQueueManager.Priority.SILENT,
                NotificationQueueManager.priorityFor(100, sound),
            )
        }
    }

    @Test
    fun tierOrdering() {
        assertTrue(
            NotificationQueueManager.Priority.ADHAN.value <
                NotificationQueueManager.Priority.PRE_IQAMA.value,
        )
        assertTrue(
            NotificationQueueManager.Priority.PRE_IQAMA.value <
                NotificationQueueManager.Priority.OTHER.value,
        )
        assertTrue(
            NotificationQueueManager.Priority.OTHER.value <
                NotificationQueueManager.Priority.SILENT.value,
        )
    }
}
