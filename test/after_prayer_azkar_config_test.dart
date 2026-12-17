import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/features/azkar/after_prayer_azkar_config.dart';

void main() {
  group('AfterPrayerAzkarConfig alarm IDs', () {
    test('today is 2900..2904 and tomorrow is 2910..2914', () {
      expect(
        [
          for (var prayer = 0; prayer < 5; prayer++)
            AfterPrayerAzkarConfig.alarmIdFor(
              dayOffset: 0,
              prayerIndex: prayer,
            ),
        ],
        [2900, 2901, 2902, 2903, 2904],
      );
      expect(
        [
          for (var prayer = 0; prayer < 5; prayer++)
            AfterPrayerAzkarConfig.alarmIdFor(
              dayOffset: 1,
              prayerIndex: prayer,
            ),
        ],
        [2910, 2911, 2912, 2913, 2914],
      );
    });

    test('all IDs are unique and clear of sibling ranges', () {
      final ids = AfterPrayerAzkarConfig.allAlarmIds;
      expect(ids.toSet().length, ids.length);
      // Kahf bases 2850/2860 (+ day offset), pre-prayer 3000+, azkar 1/3/4/5.
      for (final id in ids) {
        expect(id, greaterThan(2879));
        expect(id, lessThan(3000));
        expect(AfterPrayerAzkarConfig.isAfterPrayerAlarmId(id), isTrue);
      }
      expect(AfterPrayerAzkarConfig.isAfterPrayerAlarmId(1), isFalse);
      expect(AfterPrayerAzkarConfig.isAfterPrayerAlarmId(2905), isFalse);
      expect(AfterPrayerAzkarConfig.isAfterPrayerAlarmId(3000), isFalse);
    });
  });

  group('AfterPrayerAzkarConfig delay', () {
    test('defaults to 15 and clamps to 0..60', () {
      expect(AfterPrayerAzkarConfig.clampDelayMinutes(null), 15);
      expect(AfterPrayerAzkarConfig.clampDelayMinutes(-5), 0);
      expect(AfterPrayerAzkarConfig.clampDelayMinutes(0), 0);
      expect(AfterPrayerAzkarConfig.clampDelayMinutes(20), 20);
      expect(AfterPrayerAzkarConfig.clampDelayMinutes(600), 60);
    });

    test('sheet options include the default and stay in range', () {
      expect(
        AfterPrayerAzkarConfig.delayOptions,
        contains(AfterPrayerAzkarConfig.defaultDelayMinutes),
      );
      for (final option in AfterPrayerAzkarConfig.delayOptions) {
        expect(option, inInclusiveRange(0, 60));
      }
    });
  });

  group('AfterPrayerAzkarConfig toggle', () {
    test('absent prefs default to enabled like morning/evening', () {
      expect(AfterPrayerAzkarConfig.isEnabled(), isTrue);
      expect(AfterPrayerAzkarConfig.resolveMode(), 'sound');
    });

    test('mode none or legacy false disables', () {
      expect(AfterPrayerAzkarConfig.isEnabled(mode: 'none'), isFalse);
      expect(AfterPrayerAzkarConfig.isEnabled(legacyEnabled: false), isFalse);
      expect(
        AfterPrayerAzkarConfig.isEnabled(
          mode: 'silent_notif',
          legacyEnabled: true,
        ),
        isTrue,
      );
      expect(AfterPrayerAzkarConfig.resolveMode(legacyEnabled: false), 'none');
      expect(
        AfterPrayerAzkarConfig.resolveMode(
          storedMode: 'silent_notif',
          legacyEnabled: false,
        ),
        'silent_notif',
      );
      expect(AfterPrayerAzkarConfig.resolveMode(storedMode: 'bogus'), 'sound');
    });
  });
}
