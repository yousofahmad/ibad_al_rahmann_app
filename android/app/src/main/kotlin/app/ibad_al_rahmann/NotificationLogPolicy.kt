package app.ibad_al_rahmann

/**
 * Human-readable notification type for the single main log, so every
 * scheduled/fired line names what it was (prayer/occasion/fasting/…)
 * instead of a bare alarm id. Pure logic, unit-tested.
 */
object NotificationLogPolicy {

    fun typeFor(alarmId: Int, payload: String?, title: String?): String {
        val prayer = when (alarmId % 100) {
            0 -> "Fajr"; 1 -> "Dhuhr"; 2 -> "Asr"; 3 -> "Maghrib"; 4 -> "Isha"
            else -> null
        }
        return when {
            alarmId in 100..114 -> "adhan_${prayer ?: alarmId}"
            alarmId in 3000..3004 -> "pre_adhan_${prayer ?: alarmId}"
            alarmId in 4000..4004 -> "adhan_${prayer ?: alarmId}"
            alarmId in 5000..5004 -> "iqama_${prayer ?: alarmId}"
            alarmId in 6000..6004 -> "pre_adhan_overlay_${prayer ?: alarmId}"
            alarmId == 1 -> "azkar_morning"
            alarmId == 3 -> "azkar_evening"
            alarmId in 2900..2914 -> "azkar_after_prayer"
            alarmId in 2400..2499 -> "fasting_monday_thursday"
            alarmId in 2500..2549 -> "fasting_white_days"
            alarmId in 400..429 -> "fasting_iftar_suhoor_arafah"
            alarmId in 2100..2199 -> "occasion_eid"
            alarmId in 9000..9199 -> "occasion_takbeerat"
            alarmId == 2300 || alarmId in 2300..2309 -> "jumuah"
            alarmId in 2850..2879 -> "kahf"
            alarmId == 950 || alarmId in 8000..8999 -> "salawat"
            alarmId == 888 -> "drive_sync"
            alarmId == 99999 -> "drive_sync_result"
            !payload.isNullOrBlank() -> payload
            !title.isNullOrBlank() -> "notification"
            else -> "notification_$alarmId"
        }
    }
}
