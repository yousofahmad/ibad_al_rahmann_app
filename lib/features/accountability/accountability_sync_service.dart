import 'dart:convert';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/services/daily_tracker_service.dart';
import 'package:ibad_al_rahmann/core/helpers/islamic_day.dart';
import 'package:ibad_al_rahmann/core/helpers/prayer_day_helper.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';
import 'accountability_prayer_status.dart';

class AccountabilitySyncService {
  static final List<String> _defaultPrayers = [
    'الفجر',
    'الظهر',
    'العصر',
    'المغرب',
    'العشاء',
    'الضحى',
    'القيام',
    'السنن',
  ];
  static final List<String> _defaultQuran = [
    'ورد التلاوة',
    'حفظ جديد',
    'مراجعة',
    'سماع قرآن',
  ];
  static final List<String> _defaultAzkar = [
    'أذكار الصباح',
    'أذكار المساء',
    'أذكار النوم',
    'أذكار الصلاة',
  ];
  static final List<String> _defaultGoodDeeds = [
    'بر الوالدين',
    'صدقة',
    'صلة رحم',
    'إطعام مسكين',
    'زيارة مريض',
    'طلب علم',
  ];

  static Map<String, bool> _loadOrCreateMap(
    String key,
    List<String> defaultList,
  ) {
    final prefs = CacheHelper.prefs;
    final custom = prefs.getStringList('custom_items_$key') ?? [];
    final deleted = (prefs.getStringList('deleted_items_$key') ?? []).toSet();
    final items = [
      ...defaultList.where((e) => !deleted.contains(e)),
      ...custom.where((e) => !deleted.contains(e)),
    ];

    Map<String, bool> map = {};
    for (var item in items) {
      map[item] = false;
    }
    final jsonStr = prefs.getString(key);
    if (jsonStr != null) {
      try {
        final decoded = json.decode(jsonStr) as Map;
        decoded.forEach((k, v) {
          if (map.containsKey(k.toString())) {
            map[k.toString()] = v == true;
          }
        });
      } catch (_) {}
    }
    return map;
  }

  static double _calcPercent(Map<String, bool> map) {
    int checked = map.values.where((e) => e).length;
    return map.isEmpty ? 0 : (checked / map.length) * 100;
  }

  static bool _isPrayerPast(String prayerName) {
    // Due times are the active cycle day's (before Fajr: yesterday's), so
    // at 03:00 last night's Isha still counts as due (P2-3).
    final times = PrayerDayHelper.getActiveCyclePrayerTimes();
    return AccountabilityPrayerStatus.isPast(prayerName, times);
  }

  static Future<void> syncAndSaveTodayStats() async {
    final prefs = CacheHelper.prefs;
    // todayKey is the pre-fix Maghrib key, kept ONLY as a fallback read for
    // focus logs written before the Fajr-based key (Rule 26, D1). Stats are
    // written under the active (Fajr) key only.
    final todayKey = await IslamicDay.todayKey();
    final activeKey = PrayerDayHelper.getActivePrayerCycleDate();

    // 1. Load temp maps
    final prayersMap = _loadOrCreateMap('temp_prayers', _defaultPrayers);
    final quranMap = _loadOrCreateMap('temp_quran', _defaultQuran);
    final azkarMap = _loadOrCreateMap('temp_azkar', _defaultAzkar);
    final deedsMap = _loadOrCreateMap('temp_deeds', _defaultGoodDeeds);

    // 2. Sync Prayer Focus
    final focusLogRaw =
        prefs.getString('prayer_focus_log_$activeKey') ??
        prefs.getString('prayer_focus_log_$todayKey');
    if (focusLogRaw != null) {
      try {
        final Map<String, dynamic> focusMap = json.decode(focusLogRaw);
        AccountabilityPrayerStatus.applyFocusLog(prayersMap, focusMap);
      } catch (_) {}
    }

    // 3. Sync Azkar
    if (azkarMap.containsKey('أذكار الصباح')) {
      final done = await DailyTrackerService.isDone('morning_azkar');
      if (done) azkarMap['أذكار الصباح'] = true;
    }
    if (azkarMap.containsKey('أذكار المساء')) {
      final done = await DailyTrackerService.isDone('evening_azkar');
      if (done) azkarMap['أذكار المساء'] = true;
    }
    if (azkarMap.containsKey('أذكار الصلاة')) {
      final done = await DailyTrackerService.isDone('prayer_azkar');
      if (done) azkarMap['أذكار الصلاة'] = true;
    }

    // 3b. Sync Wird/Kahf recorded outside حاسب نفسك (Mushaf wird reader,
    // Kahf screen, or a manual tick there): the done-flags in prefs are
    // the source of truth, so a صلاتي-triggered stats rewrite can never
    // erase them from the achievement list again.
    final wirdFlags = DailyTrackerService.wirdDoneFlagsForDay(
      dateKey: activeKey,
    );
    final anyWirdDone = wirdFlags.values.any((done) => done);
    if (anyWirdDone && quranMap.containsKey('ورد التلاوة')) {
      quranMap['ورد التلاوة'] = true;
    }
    final kahfInWindow = PrayerService.showKahfCheckbox(
      kahfTime: PrayerService().isKahfTimeOrNull(),
      now: DateTime.now(),
    );
    final kahfDone = kahfInWindow && await DailyTrackerService.isKahfDone();

    // 4. Save temp maps back
    await prefs.setString('temp_prayers', json.encode(prayersMap));
    await prefs.setString('temp_quran', json.encode(quranMap));
    await prefs.setString('temp_azkar', json.encode(azkarMap));
    await prefs.setString('temp_deeds', json.encode(deedsMap));

    // 5. Calculate and save stats
    final pastPrayers = prayersMap.keys.where((k) => _isPrayerPast(k)).toList();
    int totalPrayers = pastPrayers.length;
    int checkedPrayers = pastPrayers.where((k) => prayersMap[k] == true).length;
    double prayerScore =
        totalPrayers == 0 ? 0.0 : (checkedPrayers / totalPrayers) * 100.0;

    // Dynamic khatma wirds + Kahf count toward Quran exactly as on the
    // حاسب نفسك screen. When dynamic wirds exist, the manual
    // 'ورد التلاوة' item is the same wird — excluded here to avoid
    // counting it twice.
    final manualQuran = Map<String, bool>.from(quranMap);
    if (wirdFlags.isNotEmpty) manualQuran.remove('ورد التلاوة');
    int totalQuran =
        manualQuran.length + wirdFlags.length + (kahfInWindow ? 1 : 0);
    int checkedQuran =
        manualQuran.values.where((e) => e).length +
        wirdFlags.values.where((e) => e).length +
        (kahfDone ? 1 : 0);
    double quranScore =
        totalQuran == 0 ? 0.0 : (checkedQuran / totalQuran) * 100.0;

    int totalAzkar = azkarMap.length;
    int checkedAzkar = azkarMap.values.where((e) => e).length;
    double azkarScore =
        totalAzkar == 0 ? 0.0 : (checkedAzkar / totalAzkar) * 100.0;

    int totalDeeds = deedsMap.length;
    int checkedDeeds = deedsMap.values.where((e) => e).length;
    double deedsScore =
        totalDeeds == 0 ? 0.0 : (checkedDeeds / totalDeeds) * 100.0;

    int totalAll = totalPrayers + totalQuran + totalAzkar + totalDeeds;
    int totalChecked =
        checkedPrayers + checkedQuran + checkedAzkar + checkedDeeds;
    double totalScore =
        totalAll == 0 ? 0.0 : (totalChecked / totalAll) * 100.0;

    Map<String, dynamic> dailyData = {
      'date': activeKey,
      'prayer': prayerScore,
      'quran': quranScore,
      'azkar': azkarScore,
      'deeds': deedsScore,
      'total': totalScore,
    };
    await prefs.setString('stats_$activeKey', json.encode(dailyData));
  }
}
