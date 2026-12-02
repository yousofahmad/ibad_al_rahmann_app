import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/helpers/islamic_day.dart';
import 'package:ibad_al_rahmann/core/helpers/prayer_day_helper.dart';
import 'package:ibad_al_rahmann/features/accountability/accountability_sync_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await CacheHelper.init();
  });

  test(
    'Prayer Focus marks immediately reflect in temp_prayers and stats_date',
    () async {
      final todayKey = PrayerDayHelper.getActivePrayerCycleDate();
      final prefs = CacheHelper.prefs;

      // Simulate Fajr and Dhuhr logged in Prayer Focus
      final focusLog = {
        'الفجر': {
          'status': 'ontime',
          'ts': DateTime.now().millisecondsSinceEpoch,
        },
        'الظهر': {
          'status': 'late',
          'ts': DateTime.now().millisecondsSinceEpoch,
        },
      };
      await prefs.setString(
        'prayer_focus_log_$todayKey',
        json.encode(focusLog),
      );

      // Run sync
      await AccountabilitySyncService.syncAndSaveTodayStats();

      // Verify temp_prayers is updated
      final tempPrayersRaw = prefs.getString('temp_prayers');
      expect(tempPrayersRaw, isNotNull);
      final Map<String, dynamic> tempPrayers = json.decode(tempPrayersRaw!);
      expect(tempPrayers['الفجر'], isTrue);
      expect(tempPrayers['الظهر'], isTrue);
      expect(tempPrayers['العصر'], isFalse);

      // Verify stats_$todayKey is saved with non-zero prayer score and total score
      final statsRaw = prefs.getString('stats_$todayKey');
      expect(statsRaw, isNotNull);
      final Map<String, dynamic> stats = json.decode(statsRaw!);
      expect(stats['date'], equals(todayKey));
      expect(stats['prayer'], greaterThan(0.0));
      expect(stats['total'], greaterThan(0.0));
    },
  );

  test('Only prayers present in today focus log remain checked', () async {
    final todayKey = PrayerDayHelper.getActivePrayerCycleDate();
    final prefs = CacheHelper.prefs;
    await prefs.setString(
      'temp_prayers',
      json.encode({
        'الفجر': true,
        'الظهر': true,
        'العصر': true,
        'المغرب': true,
        'العشاء': true,
      }),
    );
    await prefs.setString(
      'prayer_focus_log_$todayKey',
      json.encode({
        'الفجر': {'status': 'ontime'},
        'الظهر': {'status': 'late'},
      }),
    );

    await AccountabilitySyncService.syncAndSaveTodayStats();

    final saved = json.decode(prefs.getString('temp_prayers')!)
        as Map<String, dynamic>;
    expect(saved['الفجر'], isTrue);
    expect(saved['الظهر'], isTrue);
    expect(saved['العصر'], isFalse);
    expect(saved['المغرب'], isFalse);
    expect(saved['العشاء'], isFalse);
  });

  test(
    'Friday (الجمعة) prayer in Prayer Focus maps to Dhuhr (الظهر) in accountability',
    () async {
      final todayKey = PrayerDayHelper.getActivePrayerCycleDate();
      final prefs = CacheHelper.prefs;

      final focusLog = {
        'الجمعة': {
          'status': 'ontime',
          'ts': DateTime.now().millisecondsSinceEpoch,
        },
      };
      await prefs.setString(
        'prayer_focus_log_$todayKey',
        json.encode(focusLog),
      );

      await AccountabilitySyncService.syncAndSaveTodayStats();

      final tempPrayersRaw = prefs.getString('temp_prayers');
      expect(tempPrayersRaw, isNotNull);
      final Map<String, dynamic> tempPrayers = json.decode(tempPrayersRaw!);
      expect(tempPrayers['الظهر'], isTrue);
    },
  );

  test(
    'Pre-fix Maghrib-key focus log is still read via fallback, stats land under the active key',
    () async {
      // A focus log written before the Fajr-based key (Rule 26, D1) used the
      // Maghrib key. The sync must still merge it, and stats must be written
      // under the active (Fajr) key only.
      final activeKey = PrayerDayHelper.getActivePrayerCycleDate();
      final maghribKey = await IslamicDay.todayKey();
      final prefs = CacheHelper.prefs;
      await prefs.setString(
        'prayer_focus_log_$maghribKey',
        json.encode({
          'الفجر': {'status': 'ontime'},
        }),
      );

      await AccountabilitySyncService.syncAndSaveTodayStats();

      final tempPrayers = json.decode(prefs.getString('temp_prayers')!)
          as Map<String, dynamic>;
      expect(tempPrayers['الفجر'], isTrue);

      final statsRaw = prefs.getString('stats_$activeKey');
      expect(statsRaw, isNotNull);
      final Map<String, dynamic> stats = json.decode(statsRaw!);
      expect(stats['date'], equals(activeKey));
    },
  );
}
