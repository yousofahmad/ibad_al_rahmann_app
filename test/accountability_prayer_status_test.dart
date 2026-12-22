import 'dart:io';

import 'package:adhan/adhan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/prayer_day_helper.dart';
import 'package:ibad_al_rahmann/features/accountability/accountability_prayer_status.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late PrayerTimes times;

  setUp(() {
    final today = DateTime.now();
    times = PrayerTimes(
      Coordinates(30.0444, 31.2357),
      DateComponents(today.year, today.month, today.day),
      CalculationMethod.egyptian.getParameters(),
    );
  });

  test(
    'future obligatory prayers are excluded and past prayers are counted',
    () {
      final prayerTimes = <String, DateTime>{
        'الفجر': times.fajr,
        'الظهر': times.dhuhr,
        'العصر': times.asr,
        'المغرب': times.maghrib,
        'العشاء': times.isha,
      };

      for (final entry in prayerTimes.entries) {
        expect(
          AccountabilityPrayerStatus.isPast(
            entry.key,
            times,
            now: entry.value.subtract(const Duration(seconds: 1)),
          ),
          isFalse,
          reason: '${entry.key} should not count before its time',
        );
        expect(
          AccountabilityPrayerStatus.isPast(
            entry.key,
            times,
            now: entry.value.add(const Duration(seconds: 1)),
          ),
          isTrue,
          reason: '${entry.key} should count after its time',
        );
      }
    },
  );

  test('Friday maps to Dhuhr', () {
    expect(
      AccountabilityPrayerStatus.isPast(
        'الجمعة',
        times,
        now: times.dhuhr.subtract(const Duration(seconds: 1)),
      ),
      isFalse,
    );
    expect(
      AccountabilityPrayerStatus.isPast(
        'الجمعة',
        times,
        now: times.dhuhr.add(const Duration(seconds: 1)),
      ),
      isTrue,
    );
  });

  test('P2-3: non-obligatory items get real due times', () {
    // Fixed date so the test never depends on the time it runs.
    final dayTimes = PrayerTimes(
      Coordinates(30.0444, 31.2357),
      DateComponents(2026, 12, 3),
      CalculationMethod.egyptian.getParameters(),
    );

    // Duha is due after sunrise + 15 min, not all day.
    expect(
      AccountabilityPrayerStatus.isPast(
        'الضحى',
        dayTimes,
        now: dayTimes.sunrise.add(const Duration(minutes: 10)),
      ),
      isFalse,
    );
    expect(
      AccountabilityPrayerStatus.isPast(
        'الضحى',
        dayTimes,
        now: dayTimes.sunrise.add(const Duration(minutes: 20)),
      ),
      isTrue,
    );

    // Qiyam is a night prayer: not due at noon, due after Isha.
    expect(
      AccountabilityPrayerStatus.isPast(
        'القيام',
        dayTimes,
        now: dayTimes.dhuhr.add(const Duration(hours: 1)),
      ),
      isFalse,
    );
    expect(
      AccountabilityPrayerStatus.isPast(
        'القيام',
        dayTimes,
        now: dayTimes.isha.add(const Duration(hours: 1)),
      ),
      isTrue,
    );

    // Sunan are due with the first prayer of the cycle day (Fajr).
    expect(
      AccountabilityPrayerStatus.isPast(
        'السنن',
        dayTimes,
        now: dayTimes.fajr.subtract(const Duration(hours: 1)),
      ),
      isFalse,
    );
    expect(
      AccountabilityPrayerStatus.isPast(
        'السنن',
        dayTimes,
        now: dayTimes.fajr.add(const Duration(hours: 1)),
      ),
      isTrue,
    );

    // User-added custom items keep the old behaviour (counted as past).
    expect(
      AccountabilityPrayerStatus.isPast(
        'ورد خاص',
        dayTimes,
        now: dayTimes.fajr.subtract(const Duration(hours: 1)),
      ),
      isTrue,
    );
  });

  test('tick inside the prayer window is on time, after it is late', () {
    // Yousef 2026-12-22: ticking in حاسب نفسك while the prayer's time
    // is still running registered متأخراً in صلاتي (old rule was
    // adhan + 30 minutes only).
    final adhan = DateTime(2026, 12, 22, 18, 20); // Isha
    final windowEnd = DateTime(2026, 12, 23, 5, 10); // next Fajr
    String statusAt(DateTime now) =>
        AccountabilityPrayerStatus.deriveTickStatus(
          adhan,
          now: now,
          windowEnd: windowEnd,
        );
    expect(statusAt(adhan.add(const Duration(minutes: 10))), 'ontime');
    // Well past the old 30-minute grace, still inside Isha's time.
    expect(statusAt(DateTime(2026, 12, 22, 19, 35)), 'ontime');
    expect(statusAt(DateTime(2026, 12, 23, 1, 0)), 'ontime');
    expect(statusAt(windowEnd), 'ontime');
    expect(statusAt(windowEnd.add(const Duration(minutes: 1))), 'late');
  });

  test('grace floor and no-window fallback keep the old behaviour', () {
    final adhan = DateTime(2026, 12, 3, 12, 0);
    // A window ending sooner than the grace never makes an early tick late.
    expect(
      AccountabilityPrayerStatus.deriveTickStatus(
        adhan,
        now: adhan.add(const Duration(minutes: 20)),
        windowEnd: adhan.add(const Duration(minutes: 10)),
      ),
      'ontime',
    );
    // No window end known: adhan + 30-minute grace.
    expect(
      AccountabilityPrayerStatus.deriveTickStatus(
        adhan,
        now: adhan.add(const Duration(minutes: 30)),
      ),
      'ontime',
    );
    expect(
      AccountabilityPrayerStatus.deriveTickStatus(
        adhan,
        now: adhan.add(const Duration(minutes: 31)),
      ),
      'late',
    );
  });

  test('window end is the next prayer in the active cycle', () {
    PrayerTimes? timesForDay(DateTime day) => PrayerTimes(
      Coordinates(30.0444, 31.2357),
      DateComponents(day.year, day.month, day.day),
      CalculationMethod.egyptian.getParameters(),
    );
    final day = DateTime(2026, 12, 22);
    final t = timesForDay(day)!;
    final noon = DateTime(2026, 12, 22, 12, 0);
    expect(
      PrayerDayHelper.windowEndOfFor('الفجر', noon, timesForDay),
      t.sunrise,
    );
    expect(PrayerDayHelper.windowEndOfFor('الظهر', noon, timesForDay), t.asr);
    expect(PrayerDayHelper.windowEndOfFor('الجمعة', noon, timesForDay), t.asr);
    expect(
      PrayerDayHelper.windowEndOfFor('العصر', noon, timesForDay),
      t.maghrib,
    );
    expect(PrayerDayHelper.windowEndOfFor('المغرب', noon, timesForDay), t.isha);
    // Isha runs until the next day's Fajr.
    expect(
      PrayerDayHelper.windowEndOfFor('العشاء', noon, timesForDay),
      timesForDay(DateTime(2026, 12, 23))!.fajr,
    );
    // Before Fajr the active cycle is last night: Isha ends at today's Fajr.
    final afterMidnight = DateTime(2026, 12, 22, 1, 0);
    expect(
      PrayerDayHelper.windowEndOfFor('العشاء', afterMidnight, timesForDay),
      t.fajr,
    );
    expect(PrayerDayHelper.windowEndOfFor('الضحى', noon, timesForDay), isNull);
  });

  test('isObligatoryPrayer covers the five prayers and Jumuah only', () {
    for (final p in ['الفجر', 'الظهر', 'العصر', 'المغرب', 'العشاء', 'الجمعة']) {
      expect(AccountabilityPrayerStatus.isObligatoryPrayer(p), isTrue);
    }
    for (final p in ['الضحى', 'القيام', 'السنن', 'ورد خاص']) {
      expect(AccountabilityPrayerStatus.isObligatoryPrayer(p), isFalse);
    }
  });

  test('recording a prayer asks on-time or late and saves the choice', () {
    final screen = File(
      'lib/screens/accountability_screen.dart',
    ).readAsStringSync();
    // GoldPopup choice (Yousef 2026-12-22), dismissing records nothing.
    expect(screen, contains("primaryLabel: 'في وقتها'"));
    expect(screen, contains("secondaryLabel: 'متأخراً'"));
    expect(screen, contains("chosenStatus = onTime ? 'ontime' : 'late'"));
    expect(screen, contains('if (onTime == null || !mounted) return;'));
    // Checkmark meaning colours, never purple/default.
    expect(screen, contains('0xFF2E7D32'));
    expect(screen, contains('0xFFD84315'));
    expect(screen.toLowerCase(), isNot(contains('purple')));
  });
}
