import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/prayer_day_helper.dart';
import 'package:intl/intl.dart';

/// Rule 26 (D1, user decision 2026-12-02): ONE prayer-cycle date key,
/// shared identically by Dart and Kotlin — civil date, except Isha between
/// 00:00 and Fajr, which belongs to yesterday's civil key. The daily
/// accountability reset transitions at Fajr, never at midnight and never
/// at Maghrib.
void main() {
  group('PrayerDayHelper.activeDayKeyFor', () {
    test('before Fajr the active day is still yesterday', () {
      final now = DateTime(2026, 12, 3, 1, 0);
      final fajr = DateTime(2026, 12, 3, 5, 0);
      expect(PrayerDayHelper.activeDayKeyFor(now, fajr), '2026-12-02');
    });

    test('after Fajr the active day is today', () {
      final now = DateTime(2026, 12, 3, 6, 0);
      final fajr = DateTime(2026, 12, 3, 5, 0);
      expect(PrayerDayHelper.activeDayKeyFor(now, fajr), '2026-12-03');
    });

    test('after Maghrib the active day is still today (no Maghrib flip)', () {
      final now = DateTime(2026, 12, 3, 19, 30);
      final fajr = DateTime(2026, 12, 3, 5, 0);
      expect(PrayerDayHelper.activeDayKeyFor(now, fajr), '2026-12-03');
    });

    test('at exactly Fajr the new day starts', () {
      final now = DateTime(2026, 12, 3, 5, 0);
      final fajr = DateTime(2026, 12, 3, 5, 0);
      expect(PrayerDayHelper.activeDayKeyFor(now, fajr), '2026-12-03');
    });

    test('year boundary: 01:00 Jan 1 belongs to Dec 31', () {
      final now = DateTime(2027, 1, 1, 1, 0);
      final fajr = DateTime(2027, 1, 1, 5, 0);
      expect(PrayerDayHelper.activeDayKeyFor(now, fajr), '2026-12-31');
    });
  });

  group('PrayerDayHelper.prayerDateKeyFor', () {
    test('Isha before Fajr belongs to yesterday', () {
      final now = DateTime(2026, 12, 3, 1, 0);
      final fajr = DateTime(2026, 12, 3, 5, 0);
      expect(
        PrayerDayHelper.prayerDateKeyFor('العشاء', now, fajr),
        '2026-12-02',
      );
    });

    test('Isha in the evening belongs to today', () {
      final now = DateTime(2026, 12, 3, 19, 30);
      final fajr = DateTime(2026, 12, 3, 5, 0);
      expect(
        PrayerDayHelper.prayerDateKeyFor('العشاء', now, fajr),
        '2026-12-03',
      );
    });

    test('Fajr/Dhuhr/Asr/Maghrib belong to the active day', () {
      final now = DateTime(2026, 12, 3, 6, 0);
      final fajr = DateTime(2026, 12, 3, 5, 0);
      for (final p in ['الفجر', 'الظهر', 'العصر', 'المغرب']) {
        expect(PrayerDayHelper.prayerDateKeyFor(p, now, fajr), '2026-12-03');
      }
    });

    // Proposal #14 (D7): after Maghrib, tapping tomorrow used to show
    // "2 / 5 صلوات" because the old Maghrib-cycle key wrote today's
    // prayers under tomorrow's civil key. Under the Fajr-based key no
    // prayer is ever recorded under a future civil date, so a future
    // day's log can never hold a shifted count — the bug cannot
    // reproduce. This test pins that property at every hour of the day.
    test('no prayer is ever keyed under a future civil date', () {
      const prayers = ['الفجر', 'الظهر', 'العصر', 'المغرب', 'العشاء'];
      for (var hour = 0; hour < 24; hour++) {
        final now = DateTime(2026, 12, 3, hour, 30);
        final fajr = DateTime(2026, 12, 3, 5, 0);
        final todayCivil = DateFormat('yyyy-MM-dd').format(now);
        for (final p in prayers) {
          final key = PrayerDayHelper.prayerDateKeyFor(p, now, fajr);
          expect(
            key.compareTo(todayCivil) <= 0,
            isTrue,
            reason: '$p at ${now.hour}:30 keyed $key (today $todayCivil)',
          );
        }
      }
    });
  });
}
