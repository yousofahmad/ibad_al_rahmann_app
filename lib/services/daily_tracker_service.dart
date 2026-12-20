import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import '../core/helpers/prayer_day_helper.dart';

class DailyTrackerService {
  static const String _lastStreakDateKey = 'last_streak_date';
  static const String _dailyPrefix = 'daily_';

  /// The accountability day key (Rule 26, D1): the prayer-cycle day, which
  /// flips at Fajr — never at Maghrib. Used for Azkar/Wird done-flags and
  /// the Azkar streak, so they no longer flip at Maghrib (P2-8).
  static Future<String> _getCycleDate(String category) async {
    return PrayerDayHelper.getActivePrayerCycleDate();
  }

  /// Marks a specific category as started for today.
  static Future<void> markAsStarted(String category) async {
    final prefs = CacheHelper.prefs;
    final String dateStr = await _getCycleDate(category);
    final String key = '$_dailyPrefix${dateStr}_${category}_started';
    await prefs.setBool(key, true);
  }

  /// Checks if a category is started today.
  static Future<bool> isStarted(String category) async {
    final prefs = CacheHelper.prefs;
    final String dateStr = await _getCycleDate(category);
    return prefs.getBool('$_dailyPrefix${dateStr}_${category}_started') ??
        false;
  }

  /// Marks a specific Azkar category as done for today.
  static Future<void> markAsDone(String category) async {
    final prefs = CacheHelper.prefs;
    final String dateStr = await _getCycleDate(category);
    final String key = '$_dailyPrefix${dateStr}_$category';

    if (!prefs.containsKey(key)) {
      if (category == 'morning_azkar' || category == 'evening_azkar') {
        await _updateStreak(prefs, dateStr, category);
      }
      await prefs.setBool(key, true);
    }
  }

  /// Sets/unsets a category's done flag for today (حاسب نفسك toggles
  /// both ways; unmarking must clear the service flag too, otherwise the
  /// next load resurrects the check).
  static Future<void> setDone(String category, bool value) async {
    if (value) {
      await markAsDone(category);
      return;
    }
    final prefs = CacheHelper.prefs;
    final String dateStr = await _getCycleDate(category);
    await prefs.remove('$_dailyPrefix${dateStr}_$category');
  }

  /// Checks if a category is done today.
  static Future<bool> isDone(String category) async {
    final prefs = CacheHelper.prefs;
    final String dateStr = await _getCycleDate(category);
    return prefs.getBool('$_dailyPrefix${dateStr}_$category') ?? false;
  }

  /// Checks if at least 50% of the session counters are completed, qualifying for streak.
  static Future<int> checkAndRecordAzkarStreak(
    String category,
    int currentTotalCount,
    int requiredTotalCount,
  ) async {
    if (requiredTotalCount <= 0) return await getStreak(category);
    // Integrity: a restored/corrupt total above the requirement
    // counts as exactly the requirement, never more.
    final effectiveCount = currentTotalCount.clamp(0, requiredTotalCount);
    if (effectiveCount >= (requiredTotalCount * 0.5)) {
      final prefs = CacheHelper.prefs;
      final String dateStr = await _getCycleDate(category);
      final String streakRecordedKey =
          '$_dailyPrefix${dateStr}_${category}_streak_recorded';
      if (!prefs.containsKey(streakRecordedKey)) {
        // Update first, flag after: _updateStreak is idempotent
        // per day, so a failure mid-way can safely retry instead
        // of the flag permanently blocking today's streak.
        await _updateStreak(prefs, dateStr, category);
        await prefs.setBool(streakRecordedKey, true);
      }
    }
    return await getStreak(category);
  }

  /// Updates the streak counter.
  static Future<void> _updateStreak(
    SharedPreferences prefs,
    String today,
    String azkarType,
  ) async {
    // Use per-type last date key to avoid cross-contamination
    final String lastDateKey = '${_lastStreakDateKey}_$azkarType';
    String? lastDate = prefs.getString(lastDateKey);
    int currentStreak = prefs.getInt('streak_$azkarType') ?? 0;

    if (lastDate == today) {
      // Already counted for today
      return;
    }

    final parsedLast = lastDate == null ? null : DateTime.tryParse(lastDate);
    if (parsedLast != null) {
      final difference = _dayDifference(parsedLast, DateTime.parse(today));

      if (difference == 1) {
        currentStreak++;
      } else {
        // Streak broken - reset to 1
        currentStreak = 1;
      }
    } else {
      currentStreak = 1;
    }

    await prefs.setInt('streak_$azkarType', currentStreak);
    await prefs.setString(lastDateKey, today);
  }

  /// Whole calendar days from [from] to [to], computed in UTC so
  /// a 23/25-hour DST day never truncates a consecutive day to 0
  /// (or stretches a gap), which would break/reset the streak.
  static int _dayDifference(DateTime from, DateTime to) {
    final a = DateTime.utc(from.year, from.month, from.day);
    final b = DateTime.utc(to.year, to.month, to.day);
    return b.difference(a).inDays;
  }

  /// Returns current streak count.
  static Future<int> getStreak(String azkarType) async {
    final prefs = CacheHelper.prefs;
    final int storedStreak = prefs.getInt('streak_$azkarType') ?? 0;
    final String lastDateKey = '${_lastStreakDateKey}_$azkarType';
    final String? lastDateStr = prefs.getString(lastDateKey);

    if (storedStreak == 0 || lastDateStr == null) {
      return 0;
    }

    final DateTime? lastDate = DateTime.tryParse(lastDateStr);
    if (lastDate == null) {
      // Corrupt stored date (e.g. bad restore): reset cleanly
      // instead of crashing every streak read.
      await prefs.setInt('streak_$azkarType', 0);
      await prefs.remove(lastDateKey);
      return 0;
    }
    // Use the logical cycle date (e.g., past Maghrib = tomorrow's morning cycle)
    final String currentCycleDateStr = await _getCycleDate(azkarType);
    final DateTime currentCycleDate = DateTime.parse(currentCycleDateStr);

    final int difference = _dayDifference(lastDate, currentCycleDate);

    if (difference > 1 || difference < 0) {
      // Streak broken (or stored date in the future) - reset in
      // storage, including the last date so the next record
      // starts cleanly at 1.
      await prefs.setInt('streak_$azkarType', 0);
      await prefs.remove(lastDateKey);
      return 0;
    }

    return storedStreak;
  }

  /// Sets the progress for a specific session (e.g. Wird or Azkar)
  static Future<void> saveProgress(String key, dynamic value) async {
    final prefs = CacheHelper.prefs;
    if (value is int) {
      await prefs.setInt('progress_$key', value);
    } else if (value is String) {
      await prefs.setString('progress_$key', value);
    } else if (value is bool) {
      await prefs.setBool('progress_$key', value);
    }
  }

  /// Gets the progress for a specific session
  static Future<dynamic> getProgress(String key) async {
    final prefs = CacheHelper.prefs;
    return prefs.get('progress_$key');
  }

  /// Clears progress for a specific key
  static Future<void> clearProgress(String key) async {
    final prefs = CacheHelper.prefs;
    await prefs.remove('progress_$key');
  }

  /// Special helper for Wird
  static Future<void> saveWirdProgress(int sessionIndex, int lastPage) async {
    await saveProgress('active_wird_session', sessionIndex);
    await saveProgress('active_wird_page', lastPage);
  }

  static Future<Map<String, int?>> getWirdProgress() async {
    return {
      'sessionIndex': await getProgress('active_wird_session') as int?,
      'page': await getProgress('active_wird_page') as int?,
    };
  }

  static Future<void> clearWirdProgress() async {
    await clearProgress('active_wird_session');
    await clearProgress('active_wird_page');
  }

  // ─── Surah Al-Kahf (Friday) Helpers ─────────────────────────────────────

  /// Returns a unique ID for the current "Kahf Week" based on the date of the
  /// Friday that concludes the period (Thu Maghrib → Fri Maghrib).
  static String getKahfWeekId() {
    final now = DateTime.now();
    int daysUntilFriday = (DateTime.friday - now.weekday);
    if (daysUntilFriday < 0) daysUntilFriday += 7;
    final fridayDate = now.add(Duration(days: daysUntilFriday));
    return DateFormat('yyyy-MM-dd').format(fridayDate);
  }

  static Future<int?> getKahfProgress() async {
    final prefs = CacheHelper.prefs;
    final weekId = getKahfWeekId();
    final lastWeek = prefs.getString('kahf_last_week_reset');

    if (lastWeek != weekId) {
      // It's a new week, reset progress automatically
      await prefs.setString('kahf_last_week_reset', weekId);
      await prefs.remove('progress_kahf_page');
      return null;
    }

    return prefs.getInt('progress_kahf_page');
  }

  static Future<void> saveKahfProgress(int page) async {
    final prefs = CacheHelper.prefs;
    await prefs.setInt('progress_kahf_page', page);
    await prefs.setString('kahf_last_week_reset', getKahfWeekId());
  }

  static Future<void> markKahfDone() async {
    final prefs = CacheHelper.prefs;
    await prefs.setBool('kahf_done_${getKahfWeekId()}', true);
  }

  static Future<bool> isKahfDone() async {
    final prefs = CacheHelper.prefs;
    return prefs.getBool('kahf_done_${getKahfWeekId()}') ?? false;
  }

  /// Sets/unsets this week's Kahf done flag (حاسب نفسك manual toggle).
  static Future<void> setKahfDone(bool value) async {
    final prefs = CacheHelper.prefs;
    if (value) {
      await prefs.setBool('kahf_done_${getKahfWeekId()}', true);
    } else {
      await prefs.remove('kahf_done_${getKahfWeekId()}');
    }
  }

  /// Initializes a daily entry with 0% if it doesn't exist.
  /// Also handles resetting temporary progress keys for the new day.
  static Future<void> initStatsForToday() async {
    final prefs = CacheHelper.prefs;
    final String today = PrayerDayHelper.getActivePrayerCycleDate();

    // 1. Handle Reset of Temporary Keys
    final String? lastResetDate = prefs.getString('current_day_date');
    if (lastResetDate != today) {
      await prefs.setString('current_day_date', today);
      await prefs.remove('temp_prayers');
      await prefs.remove('temp_quran');
      await prefs.remove('temp_azkar');
      await prefs.remove('temp_deeds');
      await clearProgress('active_wird_page');

      debugPrint(
        'DailyTrackerService: New day detected ($today). Temporary data reset.',
      );
    }

    // 2. Initialize Stats Entry for Today
    final String key = 'stats_$today';
    if (!prefs.containsKey(key)) {
      Map<String, dynamic> initialData = {
        'date': today,
        'prayer': 0.0,
        'quran': 0.0,
        'azkar': 0.0,
        'deeds': 0.0,
        'total': 0.0,
      };
      await prefs.setString(key, json.encode(initialData));
    }
  }

  // ─── Wird Completion Helpers ──────────────────────────────────────────────

  /// Marks a Wird as completed for today. Called automatically from WirdCompletionService.
  static Future<void> markWirdDone(String label, {String? dateKey}) async {
    final prefs = CacheHelper.prefs;
    final String dateStr =
        dateKey ?? PrayerDayHelper.getActivePrayerCycleDate();
    await prefs.setBool('wird_done_${label}_$dateStr', true);
  }

  /// Checks if a Wird is completed for today.
  static Future<bool> isWirdDone(String label, {String? dateKey}) async {
    final prefs = CacheHelper.prefs;
    final String dateStr =
        dateKey ?? PrayerDayHelper.getActivePrayerCycleDate();
    return prefs.getBool('wird_done_${label}_$dateStr') ?? false;
  }

  /// Sets/unsets a Wird's done flag for today (حاسب نفسك manual toggle —
  /// marking there must persist exactly like completing in the Mushaf).
  static Future<void> setWirdDone(
    String label,
    bool value, {
    String? dateKey,
  }) async {
    final prefs = CacheHelper.prefs;
    final String dateStr =
        dateKey ?? PrayerDayHelper.getActivePrayerCycleDate();
    if (value) {
      await prefs.setBool('wird_done_${label}_$dateStr', true);
    } else {
      await prefs.remove('wird_done_${label}_$dateStr');
    }
  }

  /// Labels of Wirds recorded done for [dateKey] (default: active cycle
  /// day), read straight from prefs so stats never depend on whether the
  /// KhatmaCubit has finished loading.
  static Map<String, bool> wirdDoneFlagsForDay({String? dateKey}) {
    final prefs = CacheHelper.prefs;
    final String dateStr =
        dateKey ?? PrayerDayHelper.getActivePrayerCycleDate();
    final suffix = '_$dateStr';
    final flags = <String, bool>{};
    for (final key in prefs.getKeys()) {
      if (key.startsWith('wird_done_') && key.endsWith(suffix)) {
        final label = key.substring('wird_done_'.length, key.length - suffix.length);
        if (label.isNotEmpty) flags[label] = prefs.getBool(key) ?? false;
      }
    }
    return flags;
  }
}
