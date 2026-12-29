package app.ibad_al_rahmann

/** Pure policy for deciding which notification group summaries have no children. */
internal data class ActiveNotificationGroupEntry(
    val id: Int,
    val group: String?,
)

/** How many active children each group summary currently has. */
internal data class GroupChildCounts(val prayer: Int, val general: Int)

internal object NotificationGroupCleanupPolicy {
    const val PRAYER_GROUP = "PRAYER_GROUP"
    const val GENERAL_GROUP = "GENERAL_GROUP"
    const val PRAYER_SUMMARY_ID = 666
    const val GENERAL_SUMMARY_ID = 667
    private const val PERSISTENT_NOTIFICATION_ID = 777

    /**
     * At Isha completion, old prayer alerts are no longer actionable. Return
     * only active prayer children; leave summaries for the normal cleanup path.
     */
    fun prayerChildrenToClearAfterIsha(
        activeNotifications: Iterable<ActiveNotificationGroupEntry>,
    ): Set<Int> = activeNotifications.mapNotNull { notification ->
        if (notification.id == PRAYER_SUMMARY_ID ||
            notification.id == GENERAL_SUMMARY_ID ||
            notification.id == PERSISTENT_NOTIFICATION_ID
        ) {
            null
        } else {
            when (notification.group) {
                PRAYER_GROUP -> notification.id
                GENERAL_GROUP -> null
                else -> if (isLegacyPrayerNotificationId(notification.id)) {
                    notification.id
                } else {
                    null
                }
            }
        }
    }.toSet()

    /**
     * Counts the active children of each group. Explicit group membership
     * wins; ID ranges are only used for notifications created before group
     * metadata existed. A notification with no group (or another group) that
     * is NOT a legacy prayer ID is displayed outside any group, so it is a
     * child of NEITHER summary — it must never keep a summary alive
     * (previously every such notification counted as a general child, so an
     * ungrouped Hijri correction notification, ID 29131, kept the general
     * summary 667 posted with no real children underneath it).
     * [dismissedNotificationIds] are IDs that were just cancelled by the
     * caller: they are excluded even if they still show up in a stale
     * active-notifications snapshot, so a cancel-then-read race cannot keep
     * a summary alive. CALLERS MUST ONLY PASS IDs WHOSE CANCEL COMPLETED
     * WITHOUT THROWING: a failed cancel leaves the notification active, and
     * passing it as dismissed would hide a live child from the count and
     * cancel the summary while the group still has notifications. The
     * cleanup never cancels a summary while its group has any counted child.
     */
    fun countChildren(
        activeNotifications: Iterable<ActiveNotificationGroupEntry>,
        dismissedNotificationIds: Set<Int> = emptySet(),
    ): GroupChildCounts {
        var prayer = 0
        var general = 0

        for (notification in activeNotifications) {
            if (notification.id == PRAYER_SUMMARY_ID ||
                notification.id == GENERAL_SUMMARY_ID ||
                notification.id == PERSISTENT_NOTIFICATION_ID ||
                notification.id in dismissedNotificationIds
            ) {
                continue
            }

            when (notification.group) {
                PRAYER_GROUP -> prayer++
                GENERAL_GROUP -> general++
                else -> if (isLegacyPrayerNotificationId(notification.id)) {
                    prayer++
                }
            }
        }

        return GroupChildCounts(prayer, general)
    }

    /**
     * Returns summary IDs that should be cancelled. A summary is only
     * useful with at least two children: with a single child Samsung
     * shows the ongoing summary beside that child, which reads as a
     * duplicate notification (2026-12-29: one wird child 100000 plus
     * general summary 667). Cancel summaries below two children.
     */
    fun summariesToCancel(
        activeNotifications: Iterable<ActiveNotificationGroupEntry>,
        dismissedNotificationIds: Set<Int> = emptySet(),
    ): Set<Int> {
        val counts = countChildren(activeNotifications, dismissedNotificationIds)
        val summariesToCancel = mutableSetOf<Int>()
        if (counts.prayer < 2) summariesToCancel.add(PRAYER_SUMMARY_ID)
        if (counts.general < 2) summariesToCancel.add(GENERAL_SUMMARY_ID)
        return summariesToCancel
    }

    private fun isLegacyPrayerNotificationId(id: Int): Boolean =
        id in 100..139 ||
            id in 1000..1014 ||
            id in 3000..3099 ||
            id in 5000..5099 ||
            id in 730..739
}
