import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/helpers/prayer_day_helper.dart';
import 'package:ibad_al_rahmann/services/daily_tracker_service.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String cycleMinus(int days) {
    final cycle = DateTime.parse(PrayerDayHelper.getActivePrayerCycleDate());
    return DateFormat(
      'yyyy-MM-dd',
    ).format(DateTime.utc(cycle.year, cycle.month, cycle.day - days));
  }

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await CacheHelper.init();
  });

  setUp(() async => CacheHelper.prefs.clear());

  test('50% records once; repeated calls same day never double-count',
      () async {
    expect(
      await DailyTrackerService.checkAndRecordAzkarStreak(
        'morning_azkar',
        49,
        100,
      ),
      0,
    );
    expect(
      await DailyTrackerService.checkAndRecordAzkarStreak(
        'morning_azkar',
        50,
        100,
      ),
      1,
    );
    expect(
      await DailyTrackerService.checkAndRecordAzkarStreak(
        'morning_azkar',
        100,
        100,
      ),
      1,
    );
    // markAsDone the same day must not add a second day either.
    await DailyTrackerService.markAsDone('morning_azkar');
    expect(await DailyTrackerService.getStreak('morning_azkar'), 1);
  });

  test('consecutive day increments, gap resets to 1', () async {
    await CacheHelper.prefs.setInt('streak_evening_azkar', 5);
    await CacheHelper.prefs.setString(
      'last_streak_date_evening_azkar',
      cycleMinus(1),
    );
    expect(
      await DailyTrackerService.checkAndRecordAzkarStreak(
        'evening_azkar',
        10,
        10,
      ),
      6,
    );

    await CacheHelper.prefs.clear();
    await CacheHelper.prefs.setInt('streak_evening_azkar', 5);
    await CacheHelper.prefs.setString(
      'last_streak_date_evening_azkar',
      cycleMinus(3),
    );
    expect(await DailyTrackerService.getStreak('evening_azkar'), 0);
    expect(
      await DailyTrackerService.checkAndRecordAzkarStreak(
        'evening_azkar',
        10,
        10,
      ),
      1,
    );
  });

  test('corrupt/future stored date resets instead of crashing', () async {
    await CacheHelper.prefs.setInt('streak_morning_azkar', 9);
    await CacheHelper.prefs.setString(
      'last_streak_date_morning_azkar',
      'not-a-date',
    );
    expect(await DailyTrackerService.getStreak('morning_azkar'), 0);
    expect(
      await DailyTrackerService.checkAndRecordAzkarStreak(
        'morning_azkar',
        10,
        10,
      ),
      1,
    );
  });

  test('categories are independent', () async {
    await DailyTrackerService.checkAndRecordAzkarStreak(
      'morning_azkar',
      10,
      10,
    );
    expect(await DailyTrackerService.getStreak('evening_azkar'), 0);
    expect(await DailyTrackerService.getStreak('morning_azkar'), 1);
  });
}
