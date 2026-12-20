package app.ibad_al_rahmann

/**
 * Yousef 2026-12-20: non-adhan notifications (pre-prayer, iqama, ...)
 * keep their ORIGINAL sounds — an adhan/muezzin sound must never play
 * for them, even if an old stored preference (the pre/iqama picker used
 * to open the muezzin list) names one. The user may instead add their
 * own custom sound file for non-adhan types; the adhan stays separate
 * (muezzin picker only).
 */
object NonAdhanSoundPolicy {
    /** Built-in original (non-adhan) sounds shipped in res/raw. */
    val ORIGINALS = setOf(
        "pre_fajr", "pre_dhuhr", "pre_asr", "pre_maghrib", "pre_isha",
        "pre_iftar", "iqama", "sabah", "masaa", "saly_3ala_mo7amad",
        "salah_2", "eid_takbeerat", "time_shurooq", "time_duha",
        "time_suhoor", "night_first", "night_mid", "night_last",
        "ibad_al_rahmann_tone", "default", "silent", "silent_notif", "none",
    )

    const val CUSTOM_PREFIX = "custom:"

    fun isCustom(sound: String?): Boolean =
        sound?.trim()?.startsWith(CUSTOM_PREFIX) == true

    fun isOriginal(sound: String?): Boolean {
        val clean = sound?.replace(".mp3", "")?.lowercase()?.trim() ?: return false
        return clean in ORIGINALS
    }

    /**
     * Sound allowed for a non-adhan alarm: the stored value when it is an
     * original or the user's custom file, otherwise [fallback] (the
     * type's original sound). This is what stops a stored muezzin id
     * from playing the adhan for a pre-prayer/iqama reminder.
     */
    fun sanitize(sound: String?, fallback: String): String {
        val s = sound?.trim().orEmpty()
        if (s.isEmpty()) return fallback
        if (isCustom(s)) return s
        return if (isOriginal(s)) s.replace(".mp3", "").lowercase() else fallback
    }

    /** Original fallback for pre-prayer (3000-3004) / iqama (5000-5004). */
    fun fallbackForAlarm(alarmId: Int): String? = when (alarmId) {
        3000 -> "pre_fajr"; 3001 -> "pre_dhuhr"; 3002 -> "pre_asr"
        3003 -> "pre_maghrib"; 3004 -> "pre_isha"
        in 5000..5004 -> "iqama"
        else -> null
    }

    /** Prefs key (FlutterSharedPreferences) holding the custom file path. */
    fun customPathKeyForAlarm(alarmId: Int): String? {
        val names = listOf("Fajr", "Dhuhr", "Asr", "Maghrib", "Isha")
        return when (alarmId) {
            in 3000..3004 -> "flutter.pre_sound_${names[alarmId - 3000]}_custom_path"
            in 5000..5004 -> "flutter.iqama_sound_${names[alarmId - 5000]}_custom_path"
            else -> null
        }
    }
}
