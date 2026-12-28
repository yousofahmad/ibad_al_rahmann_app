package app.ibad_al_rahmann

import android.content.Context

/**
 * Cases 29/30 (Yousef 2026-12-27, correcting 2026-12-20): the unlock
 * ayah sits ABOVE صلاتي, not parked behind it. There is no parking
 * queue any more: when both are up, the ayah card is the top window
 * and its full-screen scrim goes transparent so صلاتي stays visible
 * and usable underneath; when صلاتي closes, the ayah scrim returns
 * to its normal dim. The ayah is never dismissed or deferred
 * because صلاتي arrived, and صلاتي is never blocked by the ayah.
 */
object OverlayCoordinator {
    private const val PREFS = "overlay_coordinator"
    private const val KEY_PENDING_AYAH = "pending_ayah_after_salati"

    /** Legacy parking-queue entry point: now a no-op that only
     *  clears any stale parked flag from older builds. */
    fun markAyahPending(context: Context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit().remove(KEY_PENDING_AYAH).apply()
        NativeLogger.log(
            context,
            "OverlayCoordinator: parking queue removed (case 29) — ayah stays above Salati",
        )
    }

    fun hasPendingAyah(context: Context): Boolean = false

    /** صلاتي is about to show: ayah (if up) goes transparent-scrim. */
    fun onSalatiShowing(context: Context) {
        NativeLogger.logEvent(context, "overlay_coordinator_transition", mapOf("transition" to "salati_showing", "ayahShowing" to NekhtemOverlay.isShowing()))
        NekhtemOverlay.setScrimTransparentForSalati(context, true)
    }

    /** صلاتي window actually added: re-raise the ayah above it
     *  (same overlay layer — last added is on top). */
    fun onSalatiWindowAdded(context: Context) {
        NativeLogger.logEvent(context, "overlay_coordinator_transition", mapOf("transition" to "salati_window_added", "ayahShowing" to NekhtemOverlay.isShowing()))
        NekhtemOverlay.setScrimTransparentForSalati(context, true)
        NekhtemOverlay.bringAboveSalati(context)
    }

    /** صلاتي closed: restore the ayah's normal scrim. Nothing is
     *  queued, so nothing is shown here. */
    fun onSalatiClosed(context: Context) {
        NativeLogger.logEvent(context, "overlay_coordinator_transition", mapOf("transition" to "salati_closed", "ayahShowing" to NekhtemOverlay.isShowing()))
        NekhtemOverlay.setScrimTransparentForSalati(context, false)
    }
}
