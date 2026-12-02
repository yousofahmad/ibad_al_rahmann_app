import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';

/// P3-8 (Rule 22): the Kahf completion gate — only a read finished inside
/// the Thu-Maghrib → Fri-Maghrib window counts for Friday's checkbox.
/// Fixtures: Thu 2026-12-03 / Fri 2026-12-04, Maghrib 17:30 both days.
void main() {
  group('PrayerService.isKahfTimeFor', () {
    final thuMaghrib = DateTime(2026, 12, 3, 17, 30);
    final friMaghrib = DateTime(2026, 12, 4, 17, 30);

    test('Thursday before Maghrib is outside the window', () {
      expect(
        PrayerService.isKahfTimeFor(DateTime(2026, 12, 3, 17, 0), thuMaghrib),
        isFalse,
      );
    });

    test('Thursday after Maghrib is inside the window', () {
      expect(
        PrayerService.isKahfTimeFor(DateTime(2026, 12, 3, 18, 0), thuMaghrib),
        isTrue,
      );
    });

    test('Thursday at exactly Maghrib is outside the window', () {
      expect(
        PrayerService.isKahfTimeFor(DateTime(2026, 12, 3, 17, 30), thuMaghrib),
        isFalse,
      );
    });

    test('Friday before Maghrib is inside the window', () {
      expect(
        PrayerService.isKahfTimeFor(DateTime(2026, 12, 4, 12, 0), friMaghrib),
        isTrue,
      );
    });

    test('Friday after Maghrib is outside the window', () {
      expect(
        PrayerService.isKahfTimeFor(DateTime(2026, 12, 4, 18, 0), friMaghrib),
        isFalse,
      );
    });

    test('Friday at exactly Maghrib is outside the window', () {
      expect(
        PrayerService.isKahfTimeFor(DateTime(2026, 12, 4, 17, 30), friMaghrib),
        isFalse,
      );
    });

    test('Saturday, Sunday and Wednesday are outside the window', () {
      final maghrib = DateTime(2026, 12, 5, 17, 30);
      expect(
        PrayerService.isKahfTimeFor(DateTime(2026, 12, 5, 12, 0), maghrib),
        isFalse,
      );
      expect(
        PrayerService.isKahfTimeFor(DateTime(2026, 12, 6, 12, 0), maghrib),
        isFalse,
      );
      expect(
        PrayerService.isKahfTimeFor(DateTime(2026, 12, 2, 20, 0), maghrib),
        isFalse,
      );
    });
  });
}
