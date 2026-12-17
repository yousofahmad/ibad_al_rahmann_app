/// أذكار بعد الصلاة (after-prayer azkar) notification config.
///
/// Scheduling itself is native (NativeAzkarScheduler +
/// AfterPrayerAzkarPolicy.kt) so it survives reboot/background like the
/// morning/evening azkar; this file is the Dart mirror of the shared
/// constants and the prefs contract used by the azkar alerts sheet.
/// Keep the values in sync with AfterPrayerAzkarPolicy.kt.
abstract final class AfterPrayerAzkarConfig {
  /// Notification payload; tap opens the after-prayer azkar reader.
  static const payload = 'azkar_after_prayer';

  /// 'sound' | 'silent_notif' | 'none' — same values as morning/evening.
  static const modeKey = 'azkar_after_prayer_mode';

  /// Legacy bool twin of [modeKey] (`mode != 'none'`), like the siblings.
  static const enabledKey = 'notif_azkar_after_prayer';

  /// Minutes after each prayer time before the reminder fires.
  static const delayMinutesKey = 'azkar_after_prayer_delay_minutes';

  static const defaultMode = 'sound';
  static const defaultDelayMinutes = 15;
  static const minDelayMinutes = 0;
  static const maxDelayMinutes = 60;

  /// Delay choices offered in the alerts sheet.
  static const delayOptions = <int>[0, 5, 10, 15, 20, 30, 45, 60];

  /// Deterministic native alarm IDs: 2900..2904 today (Fajr..Isha),
  /// 2910..2914 tomorrow. Native cancels all ten before re-arming.
  static const alarmIdBase = 2900;
  static const alarmDayStride = 10;
  static const prayersPerDay = 5;
  static const daysAhead = 2;

  static int alarmIdFor({required int dayOffset, required int prayerIndex}) =>
      alarmIdBase + dayOffset * alarmDayStride + prayerIndex;

  static List<int> get allAlarmIds => [
    for (var day = 0; day < daysAhead; day++)
      for (var prayer = 0; prayer < prayersPerDay; prayer++)
        alarmIdFor(dayOffset: day, prayerIndex: prayer),
  ];

  static bool isAfterPrayerAlarmId(int alarmId) =>
      allAlarmIds.contains(alarmId);

  static int clampDelayMinutes(int? raw) =>
      (raw ?? defaultDelayMinutes).clamp(minDelayMinutes, maxDelayMinutes);

  /// Enabled unless the mode is explicitly 'none' or the legacy bool is
  /// explicitly false; absent prefs default to enabled like the siblings.
  static bool isEnabled({String? mode, bool? legacyEnabled}) {
    if (mode == 'none') return false;
    if (legacyEnabled == false) return false;
    return true;
  }

  /// Resolves the sheet's mode from stored prefs (mode wins, legacy bool
  /// is the fallback), mirroring the morning/evening load logic.
  static String resolveMode({String? storedMode, bool? legacyEnabled}) {
    if (storedMode == 'sound' ||
        storedMode == 'silent_notif' ||
        storedMode == 'none') {
      return storedMode!;
    }
    return (legacyEnabled ?? true) ? defaultMode : 'none';
  }
}
