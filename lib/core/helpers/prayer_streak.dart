import 'package:adhan/adhan.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

/// Pure, testable core of the unified prayer streak (Rule 21).
///
/// Single source of truth for the streak in Dart; the Kotlin twin in
/// `PrayerFocusOverlay.recalculateTrueStreak` mirrors this logic exactly.
///
/// Rules, under the Fajr-based cycle key (Rule 26, D1 option b):
/// - Each cycle day D's log `K(D)` holds ALL five prayers of day D
///   (Maghrib/Isha of day D are in `K(D)`, never in `K(D+1)`), so a day is
///   read from its own log only — no `||` compensation from the
///   neighbouring day's log. A miss is never masked by the same prayer on
///   another day (P1-1).
/// - Days are walked backwards from today. The streak counts consecutive
///   logged prayers back from now and stops at the first miss. The prayer
///   whose window is currently open is pending, not missed: Salati opens
///   at its adhan before it can be logged, so it must preserve (not zero)
///   the streak earned by the prayers before it. It becomes a miss only
///   once the next prayer arrives. This includes yesterday's Isha before
///   today's Fajr. The walk breaks WITHOUT zeroing, so the count restarts
///   from prayers logged after an actual break (miss Dhuhr, pray Asr → 1).
/// - Completed past days require all five prayers; any unlogged prayer
///   other than the currently pending Isha breaks the walk (P1-3).
/// - Friday Dhuhr may be stored under 'الجمعة' or 'الظهر' — they are the
///   same prayer, and the lookup accepts either (the old Dart code asked
///   the parsed log for the 'الجمعة' key, which `_parseLog` never
///   produces, so every Friday broke the streak).
class PrayerStreak {
  const PrayerStreak._();

  static final _keyFormat = DateFormat('yyyy-MM-dd');

  static bool _isLogged(Map<String, String?>? log, String prayer) {
    if (log == null) return false;
    if (log[prayer] != null) return true;
    // Friday: Dhuhr may be stored under 'الجمعة' or 'الظهر'.
    if (prayer == 'الجمعة') return log['الظهر'] != null;
    if (prayer == 'الظهر') return log['الجمعة'] != null;
    return false;
  }

  /// Calculates the streak at [now].
  ///
  /// [logForDay] maps a cycle-day key ('yyyy-MM-dd') to that day's parsed
  /// log (`{'الفجر': 'ontime'/'late'/null, ...}`); [timesForDay] maps a
  /// civil date to its prayer times (used only for today's branch).
  /// A null [timesForDay] result for today falls back to counting back to
  /// the latest logged prayer, as before.
  static int calculate({
    required DateTime now,
    required Map<String, String?>? Function(String dateKey) logForDay,
    required PrayerTimes? Function(DateTime day) timesForDay,
  }) {
    var streak = 0;
    var shouldContinue = true;
    final today = DateTime(now.year, now.month, now.day);
    final todayTimes = timesForDay(today);
    String? pendingDateKey;
    String? pendingPrayer;
    if (todayTimes != null) {
      if (now.isBefore(todayTimes.fajr)) {
        pendingDateKey = _keyFormat.format(
          today.subtract(const Duration(days: 1)),
        );
        pendingPrayer = 'العشاء';
      } else {
        final isFriday = today.weekday == DateTime.friday;
        final ordered = <(String, DateTime)>[
          ('الفجر', todayTimes.fajr),
          (isFriday ? 'الجمعة' : 'الظهر', todayTimes.dhuhr),
          ('العصر', todayTimes.asr),
          ('المغرب', todayTimes.maghrib),
          ('العشاء', todayTimes.isha),
        ];
        for (final (name, time) in ordered) {
          if (!now.isBefore(time)) pendingPrayer = name;
        }
        if (pendingPrayer != null) {
          pendingDateKey = _keyFormat.format(today);
        }
      }
    }

    bool isPending(String dateKey, String prayer) {
      if (dateKey != pendingDateKey || pendingPrayer == null) return false;
      if (prayer == pendingPrayer) return true;
      return (prayer == 'الظهر' && pendingPrayer == 'الجمعة') ||
          (prayer == 'الجمعة' && pendingPrayer == 'الظهر');
    }

    for (var dayOffset = 0; dayOffset < 730; dayOffset++) {
      if (!shouldContinue) break;
      final d = today.subtract(Duration(days: dayOffset));
      final dateKey = _keyFormat.format(d);
      final logDay = logForDay(dateKey);
      final isFriday = d.weekday == DateTime.friday;
      final prayersInReverse = [
        'العشاء',
        'المغرب',
        'العصر',
        if (isFriday) 'الجمعة' else 'الظهر',
        'الفجر',
      ];

      if (dayOffset == 0) {
        final times = todayTimes;
        if (times != null) {
          final prayerMap = {
            'الفجر': times.fajr,
            if (isFriday) 'الجمعة': times.dhuhr else 'الظهر': times.dhuhr,
            'العصر': times.asr,
            'المغرب': times.maghrib,
            'العشاء': times.isha,
          };
          for (final p in prayersInReverse) {
            final pTime = prayerMap[p];
            final isPassed = pTime != null && now.isAfter(pTime);
            if (_isLogged(logDay, p)) {
              streak++;
            } else if (isPending(dateKey, p)) {
              continue;
            } else if (isPassed) {
              // Break the chain without zeroing: the count restarts from
              // the prayers logged after the break (P1-2).
              shouldContinue = false;
              break;
            }
          }
        } else {
          // No prayer times available: count back to the latest logged
          // prayer, as before.
          var foundLatest = false;
          for (final p in prayersInReverse) {
            if (_isLogged(logDay, p)) {
              foundLatest = true;
              streak++;
            } else if (foundLatest) {
              shouldContinue = false;
              break;
            }
          }
        }
      } else {
        for (final p in prayersInReverse) {
          if (_isLogged(logDay, p)) {
            streak++;
          } else if (isPending(dateKey, p)) {
            continue;
          } else {
            shouldContinue = false;
            break;
          }
        }
      }
    }

    return streak;
  }

  /// Test-only helper: builds a fake day log from logged prayer names.
  @visibleForTesting
  static Map<String, String?> fakeDayLog([List<String> logged = const []]) {
    const prayers = ['الفجر', 'الظهر', 'العصر', 'المغرب', 'العشاء'];
    return {for (final p in prayers) p: logged.contains(p) ? 'ontime' : null};
  }
}
