import 'package:adhan/adhan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/prayer_day_helper.dart';

/// D4 hard block + P1-4 "expected" core, run against the pure cores with
/// fake Cairo prayer times. Fixed date 2026-12-03 (Thursday).
///
/// NOTE: `now` is always derived from the computed prayer times, never a
/// hardcoded clock time — the adhan library returns times in the VM's
/// local timezone (UTC here), so a hardcoded "10:00" would mean different
/// things on different machines.
void main() {
  PrayerTimes? fakeTimesFor(DateTime day) {
    return PrayerTimes(
      Coordinates(30.0444, 31.2357),
      DateComponents(day.year, day.month, day.day),
      CalculationMethod.egyptian.getParameters(),
    );
  }

  group('PrayerDayHelper.hasPrayerTimeArrivedFor (D4)', () {
    test('Isha in the morning has not arrived', () {
      final times = fakeTimesFor(DateTime(2026, 12, 3))!;
      final now = times.dhuhr.subtract(const Duration(hours: 1));
      expect(now.isBefore(times.isha), isTrue);
      expect(
        PrayerDayHelper.hasPrayerTimeArrivedFor(
          'العشاء',
          now,
          fakeTimesFor,
        ),
        isFalse,
      );
    });

    test('Isha in the evening has arrived', () {
      final times = fakeTimesFor(DateTime(2026, 12, 3))!;
      final now = times.isha.add(const Duration(hours: 1));
      expect(
        PrayerDayHelper.hasPrayerTimeArrivedFor(
          'العشاء',
          now,
          fakeTimesFor,
        ),
        isTrue,
      );
    });

    test('Isha in the small hours has arrived: last night\'s Isha (Rule 26)', () {
      final times = fakeTimesFor(DateTime(2026, 12, 3))!;
      // After midnight, before Fajr.
      final now = times.fajr.subtract(const Duration(hours: 2));
      expect(now.day, 3);
      expect(now.isAfter(DateTime(2026, 12, 3)), isTrue);
      expect(
        PrayerDayHelper.hasPrayerTimeArrivedFor(
          'العشاء',
          now,
          fakeTimesFor,
        ),
        isTrue,
      );
      // ...and the scheduled time itself is yesterday evening's Isha.
      final scheduled = PrayerDayHelper.scheduledTimeOfFor(
        'العشاء',
        now,
        fakeTimesFor,
      );
      expect(scheduled, isNotNull);
      expect(scheduled!.day, 2);
    });

    test('Isha in the evening belongs to today', () {
      final times = fakeTimesFor(DateTime(2026, 12, 3))!;
      final now = times.isha.add(const Duration(hours: 1));
      final scheduled = PrayerDayHelper.scheduledTimeOfFor(
        'العشاء',
        now,
        fakeTimesFor,
      );
      expect(scheduled, isNotNull);
      expect(scheduled!.day, 3);
    });

    test('Fajr shortly before dawn has arrived: yesterday\'s Fajr (cycle)', () {
      final times = fakeTimesFor(DateTime(2026, 12, 3))!;
      final now = times.fajr.subtract(const Duration(hours: 1));
      expect(now.day, 3);
      expect(
        PrayerDayHelper.hasPrayerTimeArrivedFor(
          'الفجر',
          now,
          fakeTimesFor,
        ),
        isTrue,
      );
    });

    test('Dhuhr in the morning has not arrived', () {
      final times = fakeTimesFor(DateTime(2026, 12, 3))!;
      final now = times.dhuhr.subtract(const Duration(hours: 1));
      expect(
        PrayerDayHelper.hasPrayerTimeArrivedFor(
          'الظهر',
          now,
          fakeTimesFor,
        ),
        isFalse,
      );
    });

    test('non-obligatory items are never blocked', () {
      final times = fakeTimesFor(DateTime(2026, 12, 3))!;
      final now = times.dhuhr.subtract(const Duration(hours: 1));
      for (final p in ['الضحى', 'القيام', 'السنن']) {
        expect(
          PrayerDayHelper.hasPrayerTimeArrivedFor(p, now, fakeTimesFor),
          isTrue,
        );
      }
    });

    test('no prayer times: fail-open, never blocks', () {
      final times = fakeTimesFor(DateTime(2026, 12, 3))!;
      final now = times.dhuhr.subtract(const Duration(hours: 1));
      expect(
        PrayerDayHelper.hasPrayerTimeArrivedFor(
          'العشاء',
          now,
          (_) => null,
        ),
        isTrue,
      );
    });
  });

  group('PrayerDayHelper.activeCycleTimesFor (Rule 26)', () {
    test('in the small hours the active cycle day is yesterday', () {
      final times = fakeTimesFor(DateTime(2026, 12, 3))!;
      final now = times.fajr.subtract(const Duration(hours: 2));
      final active = PrayerDayHelper.activeCycleTimesFor(now, fakeTimesFor);
      expect(active, isNotNull);
      expect(active!.fajr.day, 2);
    });

    test('after Fajr the active cycle day is today', () {
      final times = fakeTimesFor(DateTime(2026, 12, 3))!;
      final now = times.fajr.add(const Duration(hours: 1));
      final active = PrayerDayHelper.activeCycleTimesFor(now, fakeTimesFor);
      expect(active, isNotNull);
      expect(active!.fajr.day, 3);
    });
  });

  group('PrayerDayHelper.passedCountFor (P1-4 expected count)', () {
    test('in the small hours none of today\'s prayers has passed', () {
      final times = fakeTimesFor(DateTime(2026, 12, 3))!;
      final now = times.fajr.subtract(const Duration(hours: 2));
      expect(PrayerDayHelper.passedCountFor(now, times), 0);
    });

    test('one hour after Fajr exactly one has passed', () {
      final times = fakeTimesFor(DateTime(2026, 12, 3))!;
      final now = times.fajr.add(const Duration(hours: 1));
      expect(now.isBefore(times.sunrise), isTrue);
      expect(PrayerDayHelper.passedCountFor(now, times), 1);
    });

    test('one hour after Dhuhr two have passed', () {
      final times = fakeTimesFor(DateTime(2026, 12, 3))!;
      final now = times.dhuhr.add(const Duration(hours: 1));
      expect(now.isBefore(times.asr), isTrue);
      expect(PrayerDayHelper.passedCountFor(now, times), 2);
    });

    test('one hour after Isha all five have passed', () {
      final times = fakeTimesFor(DateTime(2026, 12, 3))!;
      final now = times.isha.add(const Duration(hours: 1));
      expect(PrayerDayHelper.passedCountFor(now, times), 5);
    });

    test('null times: 0 passed', () {
      final times = fakeTimesFor(DateTime(2026, 12, 3))!;
      final now = times.dhuhr.add(const Duration(hours: 1));
      expect(PrayerDayHelper.passedCountFor(now, null), 0);
    });
  });
}
