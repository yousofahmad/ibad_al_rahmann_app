import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/helpers/prayer_day_helper.dart';
import 'package:ibad_al_rahmann/features/accountability/accountability_sync_service.dart';
import 'package:ibad_al_rahmann/services/daily_tracker_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await CacheHelper.init();
  });

  test('manual wird tick in حاسب نفسك persists across reload', () async {
    await DailyTrackerService.setWirdDone('ورد التلاوة - الفجر', true);
    // Restart-equivalent: re-read from prefs.
    await CacheHelper.prefs.reload();
    expect(await DailyTrackerService.isWirdDone('ورد التلاوة - الفجر'),
        isTrue);
    expect(
      DailyTrackerService.wirdDoneFlagsForDay()['ورد التلاوة - الفجر'],
      isTrue,
    );

    await DailyTrackerService.setWirdDone('ورد التلاوة - الفجر', false);
    await CacheHelper.prefs.reload();
    expect(await DailyTrackerService.isWirdDone('ورد التلاوة - الفجر'),
        isFalse);
  });

  test('wird recorded outside reflects in stats/achievement list', () async {
    final todayKey = PrayerDayHelper.getActivePrayerCycleDate();
    // External completion (Mushaf wird reader) writes only the flag.
    await DailyTrackerService.markWirdDone('ورد التلاوة - الفجر');

    await AccountabilitySyncService.syncAndSaveTodayStats();

    final prefs = CacheHelper.prefs;
    final tempQuran =
        json.decode(prefs.getString('temp_quran')!) as Map<String, dynamic>;
    expect(tempQuran['ورد التلاوة'], isTrue);
    final stats =
        json.decode(prefs.getString('stats_$todayKey')!)
            as Map<String, dynamic>;
    // Manual quran items minus duplicate ورد التلاوة (3) + 1 dynamic wird,
    // 1 checked → 25% (Kahf adds an item only inside its window).
    expect(stats['quran'], greaterThan(0.0));
    expect(stats['quran'], lessThanOrEqualTo(25.0));
    expect(stats['total'], greaterThan(0.0));

    // A second sync (e.g. triggered from صلاتي) must not erase it.
    await AccountabilitySyncService.syncAndSaveTodayStats();
    final stats2 =
        json.decode(prefs.getString('stats_$todayKey')!)
            as Map<String, dynamic>;
    expect(stats2['quran'], stats['quran']);
  });

  test('Kahf manual tick persists and un-tick clears', () async {
    await DailyTrackerService.setKahfDone(true);
    await CacheHelper.prefs.reload();
    expect(await DailyTrackerService.isKahfDone(), isTrue);
    await DailyTrackerService.setKahfDone(false);
    await CacheHelper.prefs.reload();
    expect(await DailyTrackerService.isKahfDone(), isFalse);
  });

  test('manual deeds item persists and registers in achievement stats',
      () async {
    final todayKey = PrayerDayHelper.getActivePrayerCycleDate();
    final prefs = CacheHelper.prefs;
    await prefs.setString(
      'temp_deeds',
      json.encode({'بر الوالدين': true, 'صدقة': true}),
    );

    await AccountabilitySyncService.syncAndSaveTodayStats();
    await prefs.reload();

    final deeds =
        json.decode(prefs.getString('temp_deeds')!) as Map<String, dynamic>;
    expect(deeds['بر الوالدين'], isTrue);
    expect(deeds['صدقة'], isTrue);
    final stats =
        json.decode(prefs.getString('stats_$todayKey')!)
            as Map<String, dynamic>;
    expect(stats['deeds'], greaterThan(0.0));
  });

  test('azkar un-tick clears the service flag (no resurrection)', () async {
    await DailyTrackerService.setDone('morning_azkar', true);
    expect(await DailyTrackerService.isDone('morning_azkar'), isTrue);
    await DailyTrackerService.setDone('morning_azkar', false);
    await CacheHelper.prefs.reload();
    expect(await DailyTrackerService.isDone('morning_azkar'), isFalse);
  });
}
