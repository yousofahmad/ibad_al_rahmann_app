import 'package:adhan/adhan.dart';
import 'package:flutter_test/flutter_test.dart';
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

  test('future obligatory prayers are excluded and past prayers are counted', () {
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
  });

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

  test('P2-2: tick status derives late from the prayer time + grace', () {
    final adhan = DateTime(2026, 12, 3, 12, 0);
    expect(
      AccountabilityPrayerStatus.deriveTickStatus(
        adhan,
        now: adhan.add(const Duration(minutes: 10)),
      ),
      'ontime',
    );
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
    expect(
      AccountabilityPrayerStatus.deriveTickStatus(
        adhan,
        now: adhan.add(const Duration(hours: 3)),
      ),
      'late',
    );
  });

  test('isObligatoryPrayer covers the five prayers and Jumuah only', () {
    for (final p in ['الفجر', 'الظهر', 'العصر', 'المغرب', 'العشاء', 'الجمعة']) {
      expect(AccountabilityPrayerStatus.isObligatoryPrayer(p), isTrue);
    }
    for (final p in ['الضحى', 'القيام', 'السنن', 'ورد خاص']) {
      expect(AccountabilityPrayerStatus.isObligatoryPrayer(p), isFalse);
    }
  });
}
