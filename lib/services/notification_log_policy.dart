/// Dart mirror of Kotlin `NotificationLogPolicy`: deterministic ID
/// ranges win over navigation payloads, so schedule/cancel/skip lines
/// name the notification type instead of a bare alarm id.
abstract final class NotificationLogPolicy {
  static String typeFor(int alarmId, {String? payload, String? title}) {
    final prayer = switch (alarmId % 10) {
      0 => 'Fajr',
      1 => 'Dhuhr',
      2 => 'Asr',
      3 => 'Maghrib',
      4 => 'Isha',
      _ => '$alarmId',
    };
    bool inRange(int start, int end) => alarmId >= start && alarmId <= end;

    if (inRange(100, 114) || inRange(1000, 1014) || inRange(4000, 4014)) {
      return 'adhan_$prayer';
    }
    if (inRange(3000, 3014)) return 'pre_adhan_$prayer';
    if (inRange(5000, 5014)) return 'iqama_$prayer';
    if (inRange(6000, 6014)) return 'pre_adhan_overlay_$prayer';
    if (inRange(2900, 2914)) return 'azkar_after_prayer_$prayer';
    // Exact summary IDs win over the 600-699 wird range: 667 is the
    // general group summary, not a wird notification.
    if (alarmId == 666) return 'prayer_notification_summary';
    if (alarmId == 667) return 'general_notification_summary';
    if (inRange(600, 699) || inRange(100000, 599999)) return 'wird_khatma';
    if (alarmId == 724618) return 'travel_location_refresh';
    if (inRange(700000, 799999)) return 'fcm_announcement';
    if (inRange(400, 429)) return 'ramadan_iftar_suhoor_arafah';
    if (inRange(705, 729)) return 'jumuah_kahf_legacy';
    if (inRange(2000, 2002) || inRange(2550, 2599)) {
      return 'qiyam_last_third';
    }
    if (inRange(2100, 2199)) return 'occasion_eid';
    if (inRange(2300, 2329)) return 'jumuah';
    if (inRange(2400, 2499)) return 'fasting_monday_thursday';
    if (inRange(2500, 2549)) return 'fasting_white_days';
    if (inRange(2600, 2649)) return 'qiyam_first_third';
    if (inRange(2650, 2699)) return 'midnight';
    if (inRange(2700, 2849)) return 'qadaa';
    if (inRange(2850, 2879)) return 'kahf';
    if (alarmId == 950 || alarmId == 951 || inRange(8000, 8999)) {
      return 'salawat';
    }
    if (inRange(9000, 9199)) return 'occasion_takbeerat';
    if (inRange(10000, 10011)) return 'custom_reminder';
    if (alarmId == 12100) return 'legacy_prayer_relative';
    if (inRange(9990, 9992)) return 'widget_refresh';
    if (inRange(12000, 12299)) return 'prayer_silence_boundary';

    return switch (alarmId) {
      1 => 'azkar_morning',
      2 => 'ruqyah',
      3 => 'azkar_evening',
      4 => 'ruqyah_morning',
      5 => 'ruqyah_evening',
      732 => 'duha',
      736 => 'shurouq',
      777 => 'persistent_bar',
      778 => 'unlock_ayah_host',
      779 => 'adhan_sound_foreground',
      888 => 'drive_sync',
      999 => 'widget_prayer_update',
      9999 => 'midnight_refresh',
      29129 => 'hijri_midnight_check',
      29131 => 'hijri_correction',
      874330 => 'hijri_night_update',
      874331 => 'hijri_night_update_retry',
      874332 => 'pre_fajr_self_check',
      874333 => 'post_fajr_verify',
      888001 => 'quran_video_export',
      888002 => 'quran_video_export_foreground',
      888003 => 'drive_sync_result',
      8884 || 8885 => 'unlock_ayah_watchdog',
      8886 || 8887 => 'salati_watchdog',
      8888 => 'salati_snooze',
      9995 => 'persistent_bar_refresh',
      99999 => 'test_adhan',
      _ when payload != null && payload.isNotEmpty && payload != 'home' =>
        payload,
      _ when title != null && title.isNotEmpty => 'notification',
      _ => 'notification_$alarmId',
    };
  }
}
