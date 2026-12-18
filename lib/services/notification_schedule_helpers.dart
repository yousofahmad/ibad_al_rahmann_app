/// Pure scheduling rules shared by the notification service and its tests.
class NotificationScheduleHelpers {
  const NotificationScheduleHelpers._();

  /// Calendar days are not always 24 elapsed hours across DST changes.
  /// Retain the wall-clock time and UTC/local representation of the input.
  static DateTime addCivilDays(DateTime date, int days) => date.isUtc
      ? DateTime.utc(
          date.year,
          date.month,
          date.day + days,
          date.hour,
          date.minute,
          date.second,
          date.millisecond,
          date.microsecond,
        )
      : DateTime(
          date.year,
          date.month,
          date.day + days,
          date.hour,
          date.minute,
          date.second,
          date.millisecond,
          date.microsecond,
        );

  /// Returns the first refresh window that has not already passed.
  /// Prayer alarms can be delivered late, so a missed lead-time window must
  /// be skipped rather than retried immediately in a tight loop.
  static DateTime? firstFuturePrayerRefreshAt({
    required DateTime now,
    required Iterable<DateTime> prayerTimes,
    required Duration leadTime,
  }) {
    for (final prayerTime in prayerTimes) {
      final refreshAt = prayerTime.subtract(leadTime);
      if (refreshAt.isAfter(now)) return refreshAt;
    }
    return null;
  }

  /// The night of Eid al-Fitr starts only when the following civil day is
  /// actually 1 Shawwal.  This avoids announcing Eid after a 29th Ramadan
  /// that is followed by the 30th.
  static bool isEidFitrNight({
    required int hijriMonth,
    required int hijriDay,
    required int nextHijriMonth,
    required int nextHijriDay,
  }) {
    return hijriMonth == 9 &&
        (hijriDay == 29 || hijriDay == 30) &&
        nextHijriMonth == 10 &&
        nextHijriDay == 1;
  }

  static bool isEidFitrDay({required int hijriMonth, required int hijriDay}) {
    return hijriMonth == 10 && hijriDay == 1;
  }

  static bool isFastingDayAllowed({required int month, required int day}) {
    if (month < 1 || month > 12 || day < 1 || day > 30) return false;
    return !(month == 10 && day == 1) &&
        !(month == 12 && day >= 10 && day <= 13);
  }

  static bool isVoluntaryOrQadaaFastAllowed({
    required int month,
    required int day,
  }) => month != 9 && isFastingDayAllowed(month: month, day: day);

  /// Prayer indexes (0=Fajr..4=Isha) that get a restricted takbeer
  /// (التكبيرات المقيدة) on the given Hijri date.
  ///
  /// Yousef's decision (2026-12-15): restricted takbeerat start at Dhuhr
  /// on Eid day (10 Dhul-Hijjah) — never after Fajr that day, and never
  /// on Arafah (day 9) or earlier. The end follows the user's range
  /// setting: 'ten' ends after Eid day, 'thirteen' runs through the
  /// Tashreeq days (13 Dhul-Hijjah), every prayer from day 11 on.
  static List<int> restrictedTakbeeratPrayerIndexes({
    required bool enabled,
    required int hijriMonth,
    required int hijriDay,
    required String range,
  }) {
    if (!enabled || hijriMonth != 12) return const [];
    final endDay = range == 'thirteen' ? 13 : 10;
    if (hijriDay < 10 || hijriDay > endDay) return const [];
    // Eid day: Dhuhr (1) is the first restricted takbeer; no Fajr (0).
    return hijriDay == 10 ? const [1, 2, 3, 4] : const [0, 1, 2, 3, 4];
  }

  static int intervalMinutesFromPreference(int value, {int fallback = 60}) {
    if (value <= 0) return fallback;
    // Despite the legacy preference key, alarms_screen.dart stores minutes.
    return value.clamp(2, 240);
  }

  /// Legacy name retained for callers migrated independently.
  static int intervalMinutesFromHoursPreference(
    int value, {
    int fallback = 60,
  }) => intervalMinutesFromPreference(value, fallback: fallback);

  static int intervalMinutes(int value, {int fallback = 15}) {
    if (value <= 0) return fallback;
    return value.clamp(2, 240);
  }

  static int clampHour(int value, {int fallback = 0}) =>
      value >= 0 && value <= 23 ? value : fallback;

  static int clampMinute(int value, {int fallback = 0}) =>
      value >= 0 && value <= 59 ? value : fallback;

  /// Salawat chain fingerprint (rule 43): the 950 interval chain is
  /// only reset when interval, allowed days, or sound actually
  /// change. Resetting on every scheduleAll restarted the interval
  /// from "now", so salawat drifted and could fire immediately after
  /// every app open.
  static String salawatChainFingerprint({
    required int intervalMinutes,
    required List<int> days,
    required String soundName,
  }) {
    final sortedDays = days.where((d) => d >= 1 && d <= 7).toSet().toList()
      ..sort();
    return '$intervalMinutes|${sortedDays.join(',')}|$soundName';
  }

  /// True when the existing salawat chain must be cancelled and
  /// re-armed: disabled, never armed, or fingerprint changed.
  static bool shouldResetSalawatChain({
    required int intervalMinutes,
    required List<int> days,
    required String soundName,
    required String? previousFingerprint,
    required bool chainArmed,
  }) {
    if (intervalMinutes <= 0 || days.isEmpty) return true;
    if (!chainArmed || previousFingerprint == null) return true;
    return previousFingerprint !=
        salawatChainFingerprint(
          intervalMinutes: intervalMinutes,
          days: days,
          soundName: soundName,
        );
  }
}
