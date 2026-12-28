import 'package:adhan/adhan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/prayer_streak.dart';

/// Rule 21 streak tests (P1-1 / P1-2 / P1-3), run against the pure core
/// with fake logs and fake Cairo prayer times — no SharedPreferences, no
/// device clock. Fixed dates: 2026-12-03 is a Thursday, 2026-12-04 a Friday.
void main() {
  PrayerTimes? fakeTimesFor(DateTime day) {
    return PrayerTimes(
      Coordinates(30.0444, 31.2357),
      DateComponents(day.year, day.month, day.day),
      CalculationMethod.egyptian.getParameters(),
    );
  }

  const allFive = ['الفجر', 'الظهر', 'العصر', 'المغرب', 'العشاء'];

  Map<String, Map<String, String?>> logs(Map<String, List<String>> byDay) {
    return {
      for (final e in byDay.entries) e.key: PrayerStreak.fakeDayLog(e.value),
    };
  }

  group('PrayerStreak.calculate', () {
    test('current Maghrib pending preserves the earned streak', () {
      final times0 = fakeTimesFor(DateTime(2026, 12, 3))!;
      // Salati has just opened for Maghrib, so Maghrib cannot be logged
      // yet. It is pending until Isha, not a miss that zeroes the chain.
      final now = times0.maghrib.add(const Duration(minutes: 1));
      expect(now.isBefore(times0.isha), isTrue);

      final streak = PrayerStreak.calculate(
        now: now,
        logForDay: (k) => logs({
          '2026-12-03': ['الفجر', 'الظهر', 'العصر'],
          '2026-12-02': allFive,
          '2026-12-01': allFive,
        })[k],
        timesForDay: fakeTimesFor,
      );
      expect(streak, 13);
    });

    test('unlogged Maghrib breaks once Isha window opens', () {
      final times0 = fakeTimesFor(DateTime(2026, 12, 3))!;
      final now = times0.isha.add(const Duration(minutes: 1));

      final streak = PrayerStreak.calculate(
        now: now,
        logForDay: (k) => logs({
          '2026-12-03': ['الفجر', 'الظهر', 'العصر'],
          '2026-12-02': allFive,
        })[k],
        timesForDay: fakeTimesFor,
      );
      // Isha is pending, but Maghrib is now an actual miss.
      expect(streak, 0);
    });

    test('yesterday Isha pending before Fajr preserves streak', () {
      final times0 = fakeTimesFor(DateTime(2026, 12, 3))!;
      final now = times0.fajr.subtract(const Duration(minutes: 30));

      final streak = PrayerStreak.calculate(
        now: now,
        logForDay: (k) => logs({
          '2026-12-02': ['الفجر', 'الظهر', 'العصر', 'المغرب'],
          '2026-12-01': allFive,
        })[k],
        timesForDay: fakeTimesFor,
      );
      expect(streak, 9);
    });

    test('P1-1: missed Fajr on a past day breaks the streak', () {
      final times0 = fakeTimesFor(DateTime(2026, 12, 3))!;
      final now = times0.fajr.add(const Duration(hours: 1));

      final streak = PrayerStreak.calculate(
        now: now,
        logForDay: (k) => logs({
          '2026-12-03': ['الفجر'],
          '2026-12-02': ['الظهر', 'العصر', 'المغرب', 'العشاء'],
          '2026-12-01': allFive,
        })[k],
        timesForDay: fakeTimesFor,
      );
      // Today Fajr (1) + yesterday Isha/Maghrib/Asr/Dhuhr (4), then the
      // missed Fajr breaks the walk — the next day's Fajr must NOT mask it.
      expect(streak, 5);
    });

    test('P1-2: streak restarts from 1 after a break', () {
      final times0 = fakeTimesFor(DateTime(2026, 12, 3))!;
      // After Asr, before Maghrib.
      final now = times0.asr.add(const Duration(minutes: 30));
      expect(now.isBefore(times0.maghrib), isTrue);

      final streak = PrayerStreak.calculate(
        now: now,
        logForDay: (k) => logs({
          '2026-12-03': ['الفجر', 'العصر'],
          '2026-12-02': allFive,
        })[k],
        timesForDay: fakeTimesFor,
      );
      // Missed Dhuhr, prayed Asr -> 1, not 0.
      expect(streak, 1);
    });

    test('today-branch only counts prayers whose time has passed', () {
      final times0 = fakeTimesFor(DateTime(2026, 12, 3))!;
      final now = times0.fajr.add(const Duration(hours: 1));

      final streak = PrayerStreak.calculate(
        now: now,
        logForDay: (k) => logs({
          '2026-12-03': ['الفجر'],
          '2026-12-02': allFive,
          '2026-12-01': allFive,
        })[k],
        timesForDay: fakeTimesFor,
      );
      // Today Fajr (1) + two full past days (10). Unpassed prayers today
      // do not break anything.
      expect(streak, 11);
    });

    test('Friday Dhuhr stored as الظهر counts (no Friday break)', () {
      final timesFri = fakeTimesFor(DateTime(2026, 12, 4))!;
      final now = timesFri.dhuhr.add(const Duration(hours: 1));
      expect(now.isBefore(timesFri.asr), isTrue);

      final streak = PrayerStreak.calculate(
        now: now,
        logForDay: (k) => logs({
          '2026-12-04': ['الفجر', 'الظهر'],
          '2026-12-03': allFive,
          '2026-12-02': allFive,
        })[k],
        timesForDay: fakeTimesFor,
      );
      // Friday Fajr + Dhuhr (2) + two full past days (10).
      expect(streak, 12);
    });

    test('Friday Dhuhr stored as الجمعة counts too', () {
      final timesFri = fakeTimesFor(DateTime(2026, 12, 4))!;
      final now = timesFri.dhuhr.add(const Duration(hours: 1));

      final fridayLog = PrayerStreak.fakeDayLog(['الفجر']);
      fridayLog['الجمعة'] = 'ontime';
      final dayLogs = {
        '2026-12-04': fridayLog,
        '2026-12-03': PrayerStreak.fakeDayLog(allFive),
        '2026-12-02': PrayerStreak.fakeDayLog(allFive),
      };

      final streak = PrayerStreak.calculate(
        now: now,
        logForDay: (k) => dayLogs[k],
        timesForDay: fakeTimesFor,
      );
      expect(streak, 12);
    });

    test('no prayer times: falls back to counting back to latest logged', () {
      final streak = PrayerStreak.calculate(
        now: DateTime(2026, 12, 3, 16, 0),
        logForDay: (k) => logs({
          '2026-12-03': ['العصر'],
        })[k],
        timesForDay: (_) => null,
      );
      expect(streak, 1);
    });

    test('nothing logged anywhere: streak is 0', () {
      final streak = PrayerStreak.calculate(
        now: DateTime(2026, 12, 3, 10, 0),
        logForDay: (_) => null,
        timesForDay: fakeTimesFor,
      );
      expect(streak, 0);
    });
  });
}
