package app.ibad_al_rahmann

/**
 * Human-readable notification type for the single main log, so every
 * schedule/fire/post/cancel/replace/skip line names what it was
 * (prayer/custom/azkar/occasion/…) instead of a bare alarm id.
 * Pure logic, unit-tested. Payload is only a fallback: deterministic
 * ID ranges win, because payloads are navigation targets and several
 * unrelated types share `home`.
 */
object NotificationLogPolicy {

    fun typeFor(alarmId: Int, payload: String?, title: String?): String {
        val prayer = when (alarmId % 10) {
            0 -> "Fajr"; 1 -> "Dhuhr"; 2 -> "Asr"; 3 -> "Maghrib"; 4 -> "Isha"
            else -> null
        }
        return when {
            alarmId in 100..114 -> "adhan_${prayer ?: alarmId}"
            alarmId in 1000..1014 -> "adhan_${prayer ?: alarmId}"
            alarmId in 3000..3014 -> "pre_adhan_${prayer ?: alarmId}"
            alarmId in 4000..4014 -> "adhan_${prayer ?: alarmId}"
            alarmId in 5000..5014 -> "iqama_${prayer ?: alarmId}"
            alarmId in 6000..6014 -> "pre_adhan_overlay_${prayer ?: alarmId}"
            alarmId == 1 -> "azkar_morning"
            alarmId == 2 -> "ruqyah"
            alarmId == 3 -> "azkar_evening"
            alarmId == 4 -> "ruqyah_morning"
            alarmId == 5 -> "ruqyah_evening"
            alarmId in 2900..2914 -> "azkar_after_prayer_${prayer ?: alarmId}"
            alarmId == 732 -> "duha"
            alarmId == 736 -> "shurouq"
            // Exact summary IDs win over the 600..699 wird range.
            alarmId == 666 -> "prayer_notification_summary"
            alarmId == 667 -> "general_notification_summary"
            alarmId in 600..699 || alarmId in 100000..599999 -> "wird_khatma"
            alarmId == 724618 -> "travel_location_refresh"
            alarmId in 700000..799999 -> "fcm_announcement"
            alarmId == 777 -> "persistent_bar"
            alarmId == 778 -> "unlock_ayah_host"
            alarmId == 779 -> "adhan_sound_foreground"
            alarmId == 888 -> "drive_sync"
            alarmId == 950 || alarmId == 951 || alarmId in 8000..8999 -> "salawat"
            alarmId == 999 -> "widget_prayer_update"
            alarmId in 9990..9992 -> "widget_refresh"
            alarmId == 9999 -> "midnight_refresh"
            alarmId in 400..429 -> "ramadan_iftar_suhoor_arafah"
            alarmId in 705..729 -> "jumuah_kahf_legacy"
            alarmId in 2000..2002 -> "qiyam_last_third"
            alarmId in 2100..2199 -> "occasion_eid"
            alarmId in 2300..2329 -> "jumuah"
            alarmId in 2400..2449 -> "fasting_monday_thursday"
            alarmId in 2450..2499 -> "fasting_monday_thursday"
            alarmId in 2500..2549 -> "fasting_white_days"
            alarmId in 2550..2599 -> "qiyam_last_third"
            alarmId in 2600..2649 -> "qiyam_first_third"
            alarmId in 2650..2699 -> "midnight"
            alarmId in 2700..2849 -> "qadaa"
            alarmId in 2850..2879 -> "kahf"
            alarmId in 9000..9199 -> "occasion_takbeerat"
            alarmId in 10000..10011 -> "custom_reminder"
            alarmId == 12100 -> "legacy_prayer_relative"
            alarmId in 12000..12299 -> "prayer_silence_boundary"
            alarmId == 29129 -> "hijri_midnight_check"
            alarmId == 29131 -> "hijri_correction"
            alarmId == 874330 -> "hijri_night_update"
            alarmId == 874331 -> "hijri_night_update_retry"
            alarmId == 874332 -> "pre_fajr_self_check"
            alarmId == 874333 -> "post_fajr_verify"
            alarmId == 888001 -> "quran_video_export"
            alarmId == 888002 -> "quran_video_export_foreground"
            alarmId == 888003 -> "drive_sync_result"
            alarmId == 8884 || alarmId == 8885 -> "unlock_ayah_watchdog"
            alarmId == 8886 || alarmId == 8887 -> "salati_watchdog"
            alarmId == 8888 -> "salati_snooze"
            alarmId == 9995 -> "persistent_bar_refresh"
            alarmId == 99999 -> "test_adhan"
            !payload.isNullOrBlank() && payload != "home" -> payload
            !title.isNullOrBlank() -> "notification"
            else -> "notification_$alarmId"
        }
    }
}
