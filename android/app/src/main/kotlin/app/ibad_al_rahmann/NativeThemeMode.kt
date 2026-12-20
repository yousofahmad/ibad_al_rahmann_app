package app.ibad_al_rahmann

import android.content.Context
import android.content.res.Configuration
import android.graphics.Color

/**
 * App light/dark for native surfaces (persistent bar + widgets),
 * Yousef 2026-12-20: «الاشعار الثابت ماشي دارك بس مش دارك ولايت».
 *
 * Dart is the source of truth: ThemeCubit persists
 * CacheKeys.themeMode ('darkTheme' | 'lightTheme', absent = system)
 * into FlutterSharedPreferences as 'flutter.themeMode'. Native only
 * reads it at build time — the persistent service rebuilds the bar
 * and refreshes widgets on its regular tick, so a theme change in
 * the app is picked up without any extra plumbing. 'system' resolves
 * via UI_MODE_NIGHT at build time.
 *
 * Light palette: cream #FFF6E3 surface, dark warm text #201500
 * (~15:1), deep gold accent #7A5A00 (~5.9:1 on cream) — bright gold
 * text on cream would be unreadable, the exact light-mode failure
 * fixed app-wide on 2026-12-19. Distinction levels stay: CURRENT =
 * filled metallic gold + dark text (both modes), NEXT = pale-gold
 * glow fill + deep-gold double frame + dark text in light,
 * glow + bright frame + bright text in dark.
 */
object NativeThemeMode {

    fun isDark(context: Context): Boolean {
        val prefs = context.getSharedPreferences(
            "FlutterSharedPreferences", Context.MODE_PRIVATE
        )
        return when (prefs.getString("flutter.themeMode", null)) {
            "darkTheme" -> true
            "lightTheme" -> false
            else -> (context.resources.configuration.uiMode and
                Configuration.UI_MODE_NIGHT_MASK) ==
                Configuration.UI_MODE_NIGHT_YES
        }
    }

    /** Primary readable text (prayer names/times, countdown label). */
    fun primaryText(dark: Boolean): Int =
        Color.parseColor(if (dark) "#FFF6E3" else "#201500")

    /** Accent text (countdown, headings). */
    fun accentText(dark: Boolean): Int =
        Color.parseColor(if (dark) "#F7E2A4" else "#7A5A00")

    /** Secondary text (Hijri date). م/ص marker always takes the time colour. */
    fun mutedText(dark: Boolean): Int =
        Color.parseColor(if (dark) "#E0BE6A" else "#8A6D1F")

    /** NEXT-prayer name text (stronger than rest, weaker than filled). */
    fun nextNameText(dark: Boolean): Int =
        Color.parseColor(if (dark) "#FFE9A8" else "#201500")

    /** NEXT-prayer time text. */
    fun nextTimeText(dark: Boolean): Int =
        Color.parseColor(if (dark) "#FFF6E3" else "#7A5A00")

    /** Prayer-name text for non-active cells. */
    fun nameText(dark: Boolean): Int =
        Color.parseColor(if (dark) "#E8C766" else "#7A5A00")

    /** NEXT cell background drawable for the mode. */
    fun nextCellDrawable(dark: Boolean): Int =
        if (dark) R.drawable.widget_gold_box_next
        else R.drawable.widget_gold_box_next_light

    /** Persistent-bar NEXT cell drawable for the mode. */
    fun nextNotificationCellDrawable(dark: Boolean): Int =
        if (dark) R.drawable.notification_cell_next
        else R.drawable.notification_cell_next_light
}
