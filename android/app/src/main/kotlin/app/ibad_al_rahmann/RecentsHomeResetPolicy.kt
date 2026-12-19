package app.ibad_al_rahmann

/**
 * Decides whether a newly-created [MainActivity] should reset the surviving
 * Flutter navigation stack to Home.
 *
 * Removing the task from Recents destroys the Activity, but the foreground
 * prayer service can keep both the process and Flutter engine alive. A later
 * launcher tap therefore creates a fresh Activity over the old Dart route
 * stack. Normal background resume does not create an Activity, so it never
 * reaches this policy and keeps the current page.
 */
object RecentsHomeResetPolicy {
    const val EXTRA_FRESH_LAUNCH_HOME = "fresh_launch_home"

    fun shouldResetToHome(
        activityCreatedBeforeInProcess: Boolean,
        hasSavedInstanceState: Boolean,
        taskRemovedResetPending: Boolean,
        fromNotification: Boolean,
        hasExplicitTarget: Boolean,
        freshLaunchHome: Boolean,
    ): Boolean {
        val freshActivityInSurvivingProcess =
            activityCreatedBeforeInProcess && !hasSavedInstanceState
        if (!taskRemovedResetPending && !freshActivityInSurvivingProcess) {
            return false
        }

        // The persistent bar carries a prayer payload for warm taps, but a
        // fresh Activity after Recents removal is an app reopen: land Home.
        if (freshLaunchHome) return true

        // A notification target still wins after the stack is reset, so the
        // target opens above Home instead of above the stale page. Explicit
        // non-notification targets (for example the large widget) keep their
        // existing routing behaviour.
        return fromNotification || !hasExplicitTarget
    }
}
