package app.ibad_al_rahmann

import org.junit.Assert.assertEquals
import org.junit.Test

class NotificationLogPolicyTest {
    @Test fun typesAreNamed() {
        val expected = mapOf(
            100 to "adhan_Fajr",
            114 to "adhan_Isha",
            3004 to "pre_adhan_Isha",
            5000 to "iqama_Fajr",
            1 to "azkar_morning",
            3 to "azkar_evening",
            4 to "ruqyah_morning",
            2900 to "azkar_after_prayer_Fajr",
            732 to "duha",
            736 to "shurouq",
            10000 to "custom_reminder",
            400 to "ramadan_iftar_suhoor_arafah",
            2100 to "occasion_eid",
            2300 to "jumuah",
            2407 to "fasting_monday_thursday",
            2503 to "fasting_white_days",
            2700 to "qadaa",
            2850 to "kahf",
            9020 to "occasion_takbeerat",
            700000 to "fcm_announcement",
            724618 to "travel_location_refresh",
            777 to "persistent_bar",
            778 to "unlock_ayah_host",
            888 to "drive_sync",
            888003 to "drive_sync_result",
            888001 to "quran_video_export",
            888002 to "quran_video_export_foreground",
            950 to "salawat",
            999 to "widget_prayer_update",
            9990 to "widget_refresh",
            9995 to "persistent_bar_refresh",
            9999 to "midnight_refresh",
            12000 to "prayer_silence_boundary",
            12100 to "legacy_prayer_relative",
            29129 to "hijri_midnight_check",
            29131 to "hijri_correction",
            8884 to "unlock_ayah_watchdog",
            8886 to "salati_watchdog",
            8888 to "salati_snooze",
            99999 to "test_adhan",
        )
        for ((id, type) in expected) {
            assertEquals(type, NotificationLogPolicy.typeFor(id, "home", null))
        }
    }
}
