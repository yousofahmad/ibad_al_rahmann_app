import 'package:adhan/adhan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/features/accountability/accountability_prayer_status.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';

/// Proposal #3: due-time hints — the الضحى/القيام/السنن rows grey out with
/// their time window until it arrives (display-only).
/// Proposal #4: Kahf checkbox display gate — the Kahf window
/// (Thu Maghrib → Fri Maghrib) with a civil-Friday fallback when prayer
/// times are unavailable.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Proposal #3: dueTime / dueWindowLabel / isNotYetDue', () {
    // Fixed date so the test never depends on the time it runs.
    late PrayerTimes dayTimes;

    setUp(() {
      dayTimes = PrayerTimes(
        Coordinates(30.0444, 31.2357),
        DateComponents(2026, 12, 3),
        CalculationMethod.egyptian.getParameters(),
      );
    });

    test('dueTime reuses the P2-3 due times', () {
      expect(
        AccountabilityPrayerStatus.dueTime('الضحى', dayTimes),
        dayTimes.sunrise.add(const Duration(minutes: 15)),
      );
      expect(
        AccountabilityPrayerStatus.dueTime('القيام', dayTimes),
        dayTimes.isha,
      );
      expect(
        AccountabilityPrayerStatus.dueTime('السنن', dayTimes),
        dayTimes.fajr,
      );
      expect(
        AccountabilityPrayerStatus.dueTime('الفجر', dayTimes),
        dayTimes.fajr,
      );
      expect(AccountabilityPrayerStatus.dueTime('ورد خاص', dayTimes), isNull);
      expect(AccountabilityPrayerStatus.dueTime('الضحى', null), isNull);
    });

    test('dueWindowLabel exists only for the three non-obligatory rows', () {
      expect(
        AccountabilityPrayerStatus.dueWindowLabel('الضحى'),
        'بعد الشروق',
      );
      expect(
        AccountabilityPrayerStatus.dueWindowLabel('القيام'),
        'بعد العشاء',
      );
      expect(AccountabilityPrayerStatus.dueWindowLabel('السنن'), 'بعد الفجر');
      for (final p in ['الفجر', 'الظهر', 'العصر', 'المغرب', 'العشاء', 'ورد خاص']) {
        expect(
          AccountabilityPrayerStatus.dueWindowLabel(p),
          isNull,
          reason: '$p must not get a due-time hint',
        );
      }
    });

    test('isNotYetDue is true only before the window, only for the three rows', () {
      // Duha: before sunrise + 15 min → not yet due; after → due.
      expect(
        AccountabilityPrayerStatus.isNotYetDue(
          'الضحى',
          dayTimes,
          now: dayTimes.sunrise.add(const Duration(minutes: 10)),
        ),
        isTrue,
      );
      expect(
        AccountabilityPrayerStatus.isNotYetDue(
          'الضحى',
          dayTimes,
          now: dayTimes.sunrise.add(const Duration(minutes: 20)),
        ),
        isFalse,
      );

      // Qiyam: at noon → not yet due; after Isha → due.
      expect(
        AccountabilityPrayerStatus.isNotYetDue(
          'القيام',
          dayTimes,
          now: dayTimes.dhuhr.add(const Duration(hours: 1)),
        ),
        isTrue,
      );
      expect(
        AccountabilityPrayerStatus.isNotYetDue(
          'القيام',
          dayTimes,
          now: dayTimes.isha.add(const Duration(hours: 1)),
        ),
        isFalse,
      );

      // Sunan: before Fajr → not yet due; after Fajr → due.
      expect(
        AccountabilityPrayerStatus.isNotYetDue(
          'السنن',
          dayTimes,
          now: dayTimes.fajr.subtract(const Duration(hours: 1)),
        ),
        isTrue,
      );
      expect(
        AccountabilityPrayerStatus.isNotYetDue(
          'السنن',
          dayTimes,
          now: dayTimes.fajr.add(const Duration(hours: 1)),
        ),
        isFalse,
      );

      // Obligatory prayers and custom items never grey out.
      expect(
        AccountabilityPrayerStatus.isNotYetDue(
          'الفجر',
          dayTimes,
          now: dayTimes.fajr.subtract(const Duration(hours: 1)),
        ),
        isFalse,
      );
      expect(
        AccountabilityPrayerStatus.isNotYetDue(
          'ورد خاص',
          dayTimes,
          now: dayTimes.fajr.subtract(const Duration(hours: 1)),
        ),
        isFalse,
      );

      // Unknown times never grey a row out.
      expect(
        AccountabilityPrayerStatus.isNotYetDue(
          'الضحى',
          null,
          now: dayTimes.sunrise,
        ),
        isFalse,
      );
    });
  });

  group('Proposal #4: showKahfCheckbox display gate', () {
    test('a known-open window shows the checkbox on any weekday', () {
      expect(
        PrayerService.showKahfCheckbox(
          kahfTime: true,
          now: DateTime(2026, 12, 3, 18, 0), // Thursday evening
        ),
        isTrue,
      );
      expect(
        PrayerService.showKahfCheckbox(
          kahfTime: true,
          now: DateTime(2026, 12, 4, 12, 0), // Friday noon
        ),
        isTrue,
      );
    });

    test('a known-closed window hides the checkbox even on Friday', () {
      expect(
        PrayerService.showKahfCheckbox(
          kahfTime: false,
          now: DateTime(2026, 12, 4, 18, 0), // Friday after Maghrib
        ),
        isFalse,
      );
      expect(
        PrayerService.showKahfCheckbox(
          kahfTime: false,
          now: DateTime(2026, 12, 3, 12, 0), // Thursday noon
        ),
        isFalse,
      );
    });

    test('unknown window falls back to civil Friday (old behaviour)', () {
      expect(
        PrayerService.showKahfCheckbox(
          kahfTime: null,
          now: DateTime(2026, 12, 4, 12, 0), // Friday
        ),
        isTrue,
      );
      expect(
        PrayerService.showKahfCheckbox(
          kahfTime: null,
          now: DateTime(2026, 12, 3, 18, 0), // Thursday evening
        ),
        isFalse,
      );
      expect(
        PrayerService.showKahfCheckbox(
          kahfTime: null,
          now: DateTime(2026, 12, 5, 12, 0), // Saturday
        ),
        isFalse,
      );
    });
  });
}
