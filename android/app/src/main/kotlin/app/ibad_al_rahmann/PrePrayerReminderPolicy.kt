package app.ibad_al_rahmann

/**
 * Pre-prayer reminder (3000-3004) catch-up gate. Yousef 2026-12-19:
 * a reminder delivered late (reboot / ultra power saving) must be
 * cancelled when less than 5 minutes remain to the prayer — the
 * adhan itself is about to fire, a "prepare" reminder then is noise.
 */
object PrePrayerReminderPolicy {
    const val MIN_REMAINING_MS = 5 * 60_000L

    /** True when the reminder may still be shown. */
    fun shouldShow(nowMs: Long, prayerMs: Long): Boolean =
        prayerMs - nowMs >= MIN_REMAINING_MS
}
