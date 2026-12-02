package app.ibad_al_rahmann

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Unit tests for [NotificationGroupCleanupPolicy] — pure logic, no Android
 * framework needed (runs as a local JVM unit test).
 *
 * Background: the prayer group (summary 666) sometimes stayed visible with
 * no children underneath it. The limit guard in PrayerNotificationService
 * cancelled the oldest notifications without any cleanup, and the policy
 * counted every ungrouped notification as a general child, so an ungrouped
 * Hijri correction notification (ID 29131) kept the general summary 667
 * alive with no real children. These tests pin the fixed behaviour.
 */
class NotificationGroupCleanupPolicyTest {

    private fun entry(id: Int, group: String?) = ActiveNotificationGroupEntry(id, group)

    @Test
    fun emptyActiveList_cancelsBothSummaries() {
        assertEquals(
            setOf(666, 667),
            NotificationGroupCleanupPolicy.summariesToCancel(emptyList()),
        )
    }

    @Test
    fun onlySummariesAndPersistent_cancelsBothSummaries() {
        val active = listOf(entry(666, "PRAYER_GROUP"), entry(667, "GENERAL_GROUP"), entry(777, null))
        assertEquals(setOf(666, 667), NotificationGroupCleanupPolicy.summariesToCancel(active))
    }

    @Test
    fun prayerChildPresent_keepsPrayerSummaryCancelsGeneral() {
        val active = listOf(entry(100, "PRAYER_GROUP"), entry(666, "PRAYER_GROUP"))
        assertEquals(setOf(667), NotificationGroupCleanupPolicy.summariesToCancel(active))
    }

    @Test
    fun generalChildPresent_keepsGeneralSummaryCancelsPrayer() {
        val active = listOf(entry(8001, "GENERAL_GROUP"), entry(667, "GENERAL_GROUP"))
        assertEquals(setOf(666), NotificationGroupCleanupPolicy.summariesToCancel(active))
    }

    @Test
    fun bothChildrenPresent_cancelsNothing() {
        val active = listOf(entry(100, "PRAYER_GROUP"), entry(8001, "GENERAL_GROUP"))
        assertTrue(NotificationGroupCleanupPolicy.summariesToCancel(active).isEmpty())
    }

    @Test
    fun ungroupedHijriCorrection_isNotAChildOfEitherGroup() {
        // HijriSyncWorker posts the correction notification (ID 29131) with
        // no group; it is displayed outside any group, so it must not keep
        // either summary alive.
        val active = listOf(entry(29131, null))
        assertEquals(setOf(666, 667), NotificationGroupCleanupPolicy.summariesToCancel(active))
    }

    @Test
    fun ungroupedLegacyPrayerId_countsAsPrayerChild() {
        // A notification created before group metadata existed has no group
        // but a legacy prayer ID — it belongs to the prayer group.
        val active = listOf(entry(102, null))
        assertEquals(setOf(667), NotificationGroupCleanupPolicy.summariesToCancel(active))
    }

    @Test
    fun ungroupedAlternateAdhanId_countsAsPrayerChild() {
        // Alternate adhan IDs (1000-1014) are legacy prayer IDs too.
        val active = listOf(entry(1005, null))
        assertEquals(setOf(667), NotificationGroupCleanupPolicy.summariesToCancel(active))
    }

    @Test
    fun dismissedIdsExcluded_evenIfStillInSnapshot() {
        // The limit guard cancels children and then reads active
        // notifications; a stale snapshot may still list the just-cancelled
        // IDs. Passing them as dismissed must not keep the summary alive.
        val active = listOf(entry(100, "PRAYER_GROUP"), entry(101, "PRAYER_GROUP"))
        assertEquals(
            setOf(666, 667),
            NotificationGroupCleanupPolicy.summariesToCancel(active, setOf(100, 101)),
        )
        assertEquals(
            setOf(667),
            NotificationGroupCleanupPolicy.summariesToCancel(active, setOf(100)),
        )
    }

    @Test
    fun countChildren_reportsBothGroups() {
        val active = listOf(
            entry(100, "PRAYER_GROUP"),
            entry(3000, "PRAYER_GROUP"),
            entry(8001, "GENERAL_GROUP"),
            entry(29131, null),
            entry(666, "PRAYER_GROUP"),
            entry(777, null),
        )
        assertEquals(
            GroupChildCounts(prayer = 2, general = 1),
            NotificationGroupCleanupPolicy.countChildren(active),
        )
    }

    @Test
    fun prayerChildrenToClearAfterIsha_returnsOnlyPrayerChildren() {
        val active = listOf(
            entry(100, "PRAYER_GROUP"),
            entry(732, "PRAYER_GROUP"),
            entry(8001, "GENERAL_GROUP"),
            entry(102, null),
            entry(29131, null),
            entry(666, "PRAYER_GROUP"),
            entry(777, null),
        )
        assertEquals(
            setOf(100, 732, 102),
            NotificationGroupCleanupPolicy.prayerChildrenToClearAfterIsha(active),
        )
    }
}
