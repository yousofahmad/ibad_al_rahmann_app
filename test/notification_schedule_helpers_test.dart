import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/services/notification_schedule_helpers.dart';

void main() {
  group('NotificationScheduleHelpers', () {
    test(
      'civil day shifts preserve wall-clock dates across DST and year boundaries',
      () {
        for (final date in [
          DateTime(2026, 4, 23, 23, 30),
          DateTime(2026, 10, 29, 0, 30),
          DateTime(2026, 3, 7, 23, 30),
          DateTime(2026, 11, 1, 0, 30),
          DateTime(2026, 12, 31, 23, 59),
        ]) {
          final next = NotificationScheduleHelpers.addCivilDays(date, 1);
          final expected = DateTime(date.year, date.month, date.day + 1);
          expect(
            [next.year, next.month, next.day],
            [expected.year, expected.month, expected.day],
          );
          expect([next.hour, next.minute], [date.hour, date.minute]);
          final back = NotificationScheduleHelpers.addCivilDays(next, -1);
          expect(
            [back.year, back.month, back.day, back.hour, back.minute],
            [date.year, date.month, date.day, date.hour, date.minute],
          );
        }
        final utc = DateTime.utc(2026, 12, 31, 23, 59, 58, 123, 456);
        final next = NotificationScheduleHelpers.addCivilDays(utc, 1);
        expect(next, DateTime.utc(2027, 1, 1, 23, 59, 58, 123, 456));
        expect(next.isUtc, isTrue);
      },
    );

    test('missed prayer refresh windows advance to a future prayer window', () {
      final eveningNow = DateTime(2026, 11, 10, 18, 12);
      expect(
        NotificationScheduleHelpers.firstFuturePrayerRefreshAt(
          now: eveningNow,
          prayerTimes: [
            DateTime(2026, 11, 10, 18, 21),
            DateTime(2026, 11, 11, 4, 47),
          ],
          leadTime: const Duration(minutes: 10),
        ),
        DateTime(2026, 11, 11, 4, 37),
      );

      final dawnNow = DateTime(2026, 11, 11, 4, 38);
      expect(
        NotificationScheduleHelpers.firstFuturePrayerRefreshAt(
          now: dawnNow,
          prayerTimes: [
            DateTime(2026, 11, 11, 4, 47),
            DateTime(2026, 11, 11, 12),
          ],
          leadTime: const Duration(minutes: 10),
        ),
        DateTime(2026, 11, 11, 11, 50),
      );
    });

    test(
      'returns null when no refresh window remains in the supplied range',
      () {
        expect(
          NotificationScheduleHelpers.firstFuturePrayerRefreshAt(
            now: DateTime(2026, 11, 11, 5),
            prayerTimes: [DateTime(2026, 11, 11, 4, 47)],
            leadTime: const Duration(minutes: 10),
          ),
          isNull,
        );
      },
    );

    test(
      'fasting rules exclude Eid, Tashreeq, unknown dates and Ramadan nafl',
      () {
        for (final day in [10, 11, 12, 13]) {
          expect(
            NotificationScheduleHelpers.isFastingDayAllowed(
              month: 12,
              day: day,
            ),
            isFalse,
          );
        }
        expect(
          NotificationScheduleHelpers.isFastingDayAllowed(month: 10, day: 1),
          isFalse,
        );
        expect(
          NotificationScheduleHelpers.isFastingDayAllowed(month: 0, day: 0),
          isFalse,
        );
        expect(
          NotificationScheduleHelpers.isFastingDayAllowed(month: 12, day: 9),
          isTrue,
        );
        expect(
          NotificationScheduleHelpers.isFastingDayAllowed(month: 12, day: 14),
          isTrue,
        );
        expect(
          NotificationScheduleHelpers.isFastingDayAllowed(month: 9, day: 15),
          isTrue,
        );
        expect(
          NotificationScheduleHelpers.isVoluntaryOrQadaaFastAllowed(
            month: 9,
            day: 15,
          ),
          isFalse,
        );
        expect(
          NotificationScheduleHelpers.intervalMinutesFromPreference(9999),
          240,
        );
        expect(NotificationScheduleHelpers.intervalMinutes(-10), 15);
      },
    );

    test('29 Ramadan is Eid night only when tomorrow is 1 Shawwal', () {
      expect(
        NotificationScheduleHelpers.isEidFitrNight(
          hijriMonth: 9,
          hijriDay: 29,
          nextHijriMonth: 9,
          nextHijriDay: 30,
        ),
        isFalse,
      );
      expect(
        NotificationScheduleHelpers.isEidFitrNight(
          hijriMonth: 9,
          hijriDay: 29,
          nextHijriMonth: 10,
          nextHijriDay: 1,
        ),
        isTrue,
      );
      expect(
        NotificationScheduleHelpers.isEidFitrNight(
          hijriMonth: 9,
          hijriDay: 30,
          nextHijriMonth: 10,
          nextHijriDay: 1,
        ),
        isTrue,
      );
    });

    test('Eid day and unrelated days are classified correctly', () {
      expect(
        NotificationScheduleHelpers.isEidFitrDay(hijriMonth: 10, hijriDay: 1),
        isTrue,
      );
      expect(
        NotificationScheduleHelpers.isEidFitrDay(hijriMonth: 10, hijriDay: 2),
        isFalse,
      );
    });

    test('takbeerat preference is already minutes and bounded', () {
      expect(NotificationScheduleHelpers.intervalMinutesFromPreference(2), 2);
      expect(NotificationScheduleHelpers.intervalMinutesFromPreference(0), 60);
      expect(NotificationScheduleHelpers.intervalMinutesFromPreference(60), 60);
      expect(
        NotificationScheduleHelpers.intervalMinutesFromPreference(240),
        240,
      );
      expect(NotificationScheduleHelpers.intervalMinutes(15), 15);
    });

    group('restricted takbeerat start boundary (Dhuhr on Eid day)', () {
      List<int> prayers({
        bool enabled = true,
        int month = 12,
        required int day,
        String range = 'ten',
      }) => NotificationScheduleHelpers.restrictedTakbeeratPrayerIndexes(
        enabled: enabled,
        hijriMonth: month,
        hijriDay: day,
        range: range,
      );

      test('Arafah (day 9) and earlier: no restricted takbeer at all', () {
        for (final range in ['ten', 'thirteen']) {
          for (final day in [1, 8, 9]) {
            expect(prayers(day: day, range: range), isEmpty);
          }
        }
      });

      test('Eid day: no Fajr, first is Dhuhr, then Asr/Maghrib/Isha', () {
        for (final range in ['ten', 'thirteen']) {
          final eid = prayers(day: 10, range: range);
          expect(eid, [1, 2, 3, 4]); // Dhuhr, Asr, Maghrib, Isha
          expect(eid, isNot(contains(0))); // never Fajr
        }
      });

      test('end boundary unchanged per range setting', () {
        // 'ten': Eid day only.
        for (final day in [11, 12, 13, 14]) {
          expect(prayers(day: day, range: 'ten'), isEmpty);
        }
        // 'thirteen': every prayer on Tashreeq days 11-13, then stops.
        for (final day in [11, 12, 13]) {
          expect(prayers(day: day, range: 'thirteen'), [0, 1, 2, 3, 4]);
        }
        expect(prayers(day: 14, range: 'thirteen'), isEmpty);
      });

      test('switch off or wrong month: none', () {
        expect(prayers(day: 10, enabled: false), isEmpty);
        expect(prayers(day: 11, range: 'thirteen', enabled: false), isEmpty);
        expect(prayers(month: 11, day: 10), isEmpty);
        expect(prayers(month: 1, day: 10), isEmpty);
        expect(prayers(month: 0, day: 0), isEmpty);
      });

      test('alarm IDs stay inside the takbeerat quiet-hours range', () {
        // Service schedules 9020 + dayOffset*5 + prayerIndex for the
        // current/next two days; the native quiet-hours gate covers
        // 9000-9199 and must keep applying to every restricted slot.
        for (var dayOffset = 0; dayOffset < 3; dayOffset++) {
          for (final p in prayers(day: 10, range: 'thirteen')) {
            final id = 9020 + dayOffset * 5 + p;
            expect(id, inInclusiveRange(9000, 9199));
          }
        }
      });
    });

    group('salawat chain preservation (rule 43)', () {
      String fingerprint({
        int interval = 60,
        List<int> days = const [5],
        String sound = 'saly_3ala_mo7amad',
      }) => NotificationScheduleHelpers.salawatChainFingerprint(
        intervalMinutes: interval,
        days: days,
        soundName: sound,
      );

      bool shouldReset({
        int interval = 60,
        List<int> days = const [5],
        String sound = 'saly_3ala_mo7amad',
        String? previous,
        bool armed = true,
      }) => NotificationScheduleHelpers.shouldResetSalawatChain(
        intervalMinutes: interval,
        days: days,
        soundName: sound,
        previousFingerprint: previous,
        chainArmed: armed,
      );

      test('unchanged interval/days/sound preserves the chain', () {
        expect(shouldReset(previous: fingerprint()), isFalse);
        // Day order does not matter.
        expect(
          shouldReset(days: [5, 1], previous: fingerprint(days: [1, 5])),
          isFalse,
        );
      });

      test('interval, days, or sound change resets the chain', () {
        expect(shouldReset(interval: 30, previous: fingerprint()), isTrue);
        expect(shouldReset(days: [1], previous: fingerprint()), isTrue);
        expect(shouldReset(sound: 'other', previous: fingerprint()), isTrue);
      });

      test('disabled, unarmed, or first run resets (cancels/arms)', () {
        expect(shouldReset(interval: 0, previous: fingerprint()), isTrue);
        expect(shouldReset(days: [], previous: fingerprint()), isTrue);
        expect(shouldReset(previous: fingerprint(), armed: false), isTrue);
        expect(shouldReset(previous: null), isTrue);
      });
    });

    test('invalid clock components fall back instead of rolling date', () {
      expect(NotificationScheduleHelpers.clampHour(24, fallback: 8), 8);
      expect(NotificationScheduleHelpers.clampMinute(60, fallback: 10), 10);
      expect(NotificationScheduleHelpers.clampHour(23), 23);
      expect(NotificationScheduleHelpers.clampMinute(59), 59);
    });
  });
}
