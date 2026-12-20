package app.ibad_al_rahmann

import android.content.Context
import android.os.Handler
import android.os.Looper

/**
 * Yousef 2026-12-20: صلاتي + آية عند فتح القفل + الصلاة على النبي عند
 * الفتح must all work together without conflict. Priority order:
 * صلاتي (prayer) first, then the unlock ayah, then the salawat sound.
 * Only ONE overlay window is up at a time: if صلاتي is showing, the
 * ayah waits (persisted, so process death cannot lose it) and appears
 * when صلاتي closes; if the ayah is up and صلاتي arrives, صلاتي takes
 * the screen and the ayah is re-queued behind it.
 */
object OverlayCoordinator {
    private const val PREFS = "overlay_coordinator"
    private const val KEY_PENDING_AYAH = "pending_ayah_after_salati"

    fun markAyahPending(context: Context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit().putBoolean(KEY_PENDING_AYAH, true).apply()
        NativeLogger.log(context, "OverlayCoordinator: ayah queued behind Salati")
    }

    fun hasPendingAyah(context: Context): Boolean =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getBoolean(KEY_PENDING_AYAH, false)

    private fun clearPendingAyah(context: Context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit().remove(KEY_PENDING_AYAH).apply()
    }

    /** صلاتي is taking the screen: park the ayah behind it if it is up. */
    fun onSalatiShowing(context: Context) {
        if (NekhtemOverlay.isShowing()) {
            markAyahPending(context)
            NekhtemOverlay.dismiss(context)
            NativeLogger.log(context, "OverlayCoordinator: ayah parked, Salati has priority")
        }
    }

    /** صلاتي closed: show the queued ayah next (one at a time). */
    fun onSalatiClosed(context: Context) {
        if (!hasPendingAyah(context)) return
        clearPendingAyah(context)
        Handler(Looper.getMainLooper()).postDelayed({
            if (!PrayerFocusOverlay.isShowing()) {
                NativeLogger.log(context, "OverlayCoordinator: showing queued ayah after Salati")
                NekhtemOverlay.showOnUnlock(context)
            } else {
                // Another Salati came up meanwhile — stay queued.
                markAyahPending(context)
            }
        }, 400L)
    }
}
