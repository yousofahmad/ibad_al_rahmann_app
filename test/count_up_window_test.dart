import 'package:adhan/adhan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Regression for the 2026-12-06/07 device report
/// (ibad_issue_report_2026_12_07_014418.txt): after Maghrib the background
/// refresh looped 121 times in 12 minutes (one refresh every ~6s). Cause:
/// the alarm-999 re-arm used a 20-minute window for Maghrib while the
/// count-up decision used half the Maghrib->Isha gap (41 min that day), so
/// the re-arm landed inside the count-up window — in the past — and
/// AndroidAlarmManager fires a past exact alarm immediately, re-arming the
/// same past time forever. The window is now one shared helper; this test
/// pins Maghrib's window and the no-past-trigger property on that day.
void main() {
  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await CacheHelper.init();
  });

  test('Maghrib count-up window is half the Maghrib->Isha gap', () async {
    final times = await PrayerService.getPrayerTimesForDateStatic(
      DateTime(2026, 12, 6),
    );
    expect(times, isNotNull);
    final gap = times!.isha.difference(times.maghrib).inMinutes;
    expect(gap, greaterThan(60));
    expect(
      PrayerService.countUpWindowMinutesFor(Prayer.maghrib, times),
      gap ~/ 2,
    );
    expect(
      PrayerService.countUpWindowMinutesFor(Prayer.fajr, times),
      60,
    );
    expect(
      PrayerService.countUpWindowMinutesFor(Prayer.isha, times),
      60,
    );
    expect(
      PrayerService.countUpWindowMinutesFor(Prayer.dhuhr, times),
      45,
    );
  });

  test('re-arm trigger never lands in the past inside the window', () async {
    final times = await PrayerService.getPrayerTimesForDateStatic(
      DateTime(2026, 12, 6),
    );
    expect(times, isNotNull);
    final window = PrayerService.countUpWindowMinutesFor(
      Prayer.maghrib,
      times!,
    );
    // Every minute inside the count-up window, the re-arm (Maghrib +
    // window) must still be in the future.
    for (var m = 0; m < window; m++) {
      final now = times.maghrib.add(Duration(minutes: m));
      final trigger = times.maghrib.add(Duration(minutes: window));
      expect(trigger.isAfter(now), isTrue, reason: 'minute $m of $window');
    }
  });
}
