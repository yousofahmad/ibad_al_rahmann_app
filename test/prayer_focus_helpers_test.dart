import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/prayer_focus_helpers.dart';

/// Proposals #2/#5/#6/#9/#13/#17 (D7, user decision 2026-12-02): pure
/// display helpers for the صلاتي screen and the Salawat counter.
void main() {
  group('PrayerFocusHelpers.weekBucketsForMonth (#13)', () {
    List<(int, int)> asPairs(
      List<({int startDay, int endDay})> buckets,
    ) => buckets.map((b) => (b.startDay, b.endDay)).toList();

    test('December 2026 (starts Tuesday): Sat–Fri weeks, not 1–7 slices', () {
      expect(asPairs(PrayerFocusHelpers.weekBucketsForMonth(2026, 12)), [
        (1, 4),
        (5, 11),
        (12, 18),
        (19, 25),
        (26, 31),
      ]);
    });

    test('August 2026 (starts Saturday): clean 7-day weeks', () {
      expect(asPairs(PrayerFocusHelpers.weekBucketsForMonth(2026, 8)), [
        (1, 7),
        (8, 14),
        (15, 21),
        (22, 28),
        (29, 31),
      ]);
    });

    test('January 2027 (starts Friday): 6 weeks merge the 1-day stub', () {
      expect(asPairs(PrayerFocusHelpers.weekBucketsForMonth(2027, 1)), [
        (1, 8),
        (9, 15),
        (16, 22),
        (23, 29),
        (30, 31),
      ]);
    });

    test('February 2026 (starts Sunday, 28 days): 5 buckets, no padding', () {
      expect(asPairs(PrayerFocusHelpers.weekBucketsForMonth(2026, 2)), [
        (1, 6),
        (7, 13),
        (14, 20),
        (21, 27),
        (28, 28),
      ]);
    });

    test('February 2025 (starts Saturday, 28 days): pads the 5th bucket', () {
      expect(asPairs(PrayerFocusHelpers.weekBucketsForMonth(2025, 2)), [
        (1, 7),
        (8, 14),
        (15, 21),
        (22, 28),
        (0, 0),
      ]);
    });

    test('always exactly 5 buckets', () {
      for (var m = 1; m <= 12; m++) {
        expect(
          PrayerFocusHelpers.weekBucketsForMonth(2026, m).length,
          5,
          reason: 'month $m',
        );
      }
    });

    test('buckets cover every day of the month exactly once', () {
      for (var m = 1; m <= 12; m++) {
        final daysInMonth = DateTime(2026, m + 1, 0).day;
        final covered = <int>{};
        for (final b in PrayerFocusHelpers.weekBucketsForMonth(2026, m)) {
          for (var d = b.startDay; d <= b.endDay; d++) {
            expect(covered.add(d), isTrue, reason: 'month $m day $d twice');
          }
        }
        expect(
          covered.length,
          daysInMonth,
          reason: 'month $m: ${covered.length} != $daysInMonth',
        );
      }
    });
  });

  group('PrayerFocusHelpers.previousDayKey (#5)', () {
    test('ordinary day', () {
      expect(
        PrayerFocusHelpers.previousDayKey('2026-12-03'),
        '2026-12-02',
      );
    });

    test('month boundary', () {
      expect(
        PrayerFocusHelpers.previousDayKey('2026-12-01'),
        '2026-11-30',
      );
    });

    test('year boundary', () {
      expect(
        PrayerFocusHelpers.previousDayKey('2027-01-01'),
        '2026-12-31',
      );
    });
  });

  group('PrayerFocusHelpers.streakLabel (#2/#6)', () {
    test('positive streak: one number + the consecutive-prayers label', () {
      expect(PrayerFocusHelpers.streakLabel(7), '🔥 7 صلوات متتالية');
      expect(PrayerFocusHelpers.streakLabel(1), '🔥 1 صلوات متتالية');
    });

    test('zero streak invites starting', () {
      expect(PrayerFocusHelpers.streakLabel(0), 'ابدأ سلسلة الصلاة اليوم');
      expect(PrayerFocusHelpers.streakLabel(-1), 'ابدأ سلسلة الصلاة اليوم');
    });
  });

  group('PrayerFocusHelpers.isRescheduleConfirmed (#9)', () {
    test('a native run after the change confirms it', () {
      expect(PrayerFocusHelpers.isRescheduleConfirmed(2000, 1000), isTrue);
    });

    test('a run from before the change does not confirm it', () {
      expect(PrayerFocusHelpers.isRescheduleConfirmed(1000, 1000), isFalse);
      expect(PrayerFocusHelpers.isRescheduleConfirmed(500, 1000), isFalse);
    });

    test('no run recorded yet', () {
      expect(PrayerFocusHelpers.isRescheduleConfirmed(0, 1000), isFalse);
    });
  });

  group('PrayerFocusHelpers.lastRefreshLabel (#17)', () {
    test('never ran', () {
      expect(
        PrayerFocusHelpers.lastRefreshLabel(0, DateTime(2026, 12, 3, 10)),
        'لم يعمل بعد',
      );
    });

    test('today', () {
      final when = DateTime(2026, 12, 3, 0, 1);
      expect(
        PrayerFocusHelpers.lastRefreshLabel(
          when.millisecondsSinceEpoch,
          DateTime(2026, 12, 3, 10),
        ),
        'اليوم 00:01',
      );
    });

    test('yesterday', () {
      final when = DateTime(2026, 12, 2, 0, 1);
      expect(
        PrayerFocusHelpers.lastRefreshLabel(
          when.millisecondsSinceEpoch,
          DateTime(2026, 12, 3, 10),
        ),
        'أمس 00:01',
      );
    });

    test('older', () {
      final when = DateTime(2026, 11, 30, 0, 1);
      expect(
        PrayerFocusHelpers.lastRefreshLabel(
          when.millisecondsSinceEpoch,
          DateTime(2026, 12, 3, 10),
        ),
        '30/11 00:01',
      );
    });
  });
}
