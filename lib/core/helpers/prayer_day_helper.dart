import 'package:adhan/adhan.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';

/// Date keys for the active prayer cycle, which changes at Fajr.
///
/// Rule 26 (user decision 2026-12-02, D1 option b): ONE prayer-cycle date
/// key, shared identically by Dart and Kotlin:
/// - civil date, except Isha between 00:00 and Fajr → yesterday's civil key.
/// - The daily accountability reset transitions at Fajr, never at midnight
///   and never at Maghrib.
/// The Maghrib-based Islamic key (IslamicDay.todayKey) is kept only where
/// Hijri/wird routines genuinely need it — never for the prayer cycle.
class PrayerDayHelper {
  const PrayerDayHelper._();

  /// Today's Fajr time. Falls back to 05:00 when no prayer times are
  /// available (no location configured) — Fajr in Egypt is never outside
  /// roughly 03:00–05:30, so the fallback only ever affects the 00:00–Fajr
  /// window it is used for.
  static DateTime _todayFajr(DateTime now) {
    final times = PrayerService().getPrayerTimesForDate(now);
    return times?.fajr ?? DateTime(now.year, now.month, now.day, 5, 0);
  }

  /// Pure, testable core: the active prayer-cycle day for [now] given
  /// today's Fajr [fajr]. Before Fajr the active day is still yesterday.
  @visibleForTesting
  static String activeDayKeyFor(DateTime now, DateTime fajr) {
    final date = now.isBefore(fajr)
        ? now.subtract(const Duration(days: 1))
        : now;
    return DateFormat('yyyy-MM-dd').format(date);
  }

  /// Returns the date key used by all records in the currently active cycle.
  static String getActivePrayerCycleDate() {
    final now = DateTime.now();
    return activeDayKeyFor(now, _todayFajr(now));
  }

  /// Pure, testable core: the date key under which [prayerName] is recorded
  /// for [now] given today's Fajr [fajr]. Isha before Fajr belongs to the
  /// previous night.
  @visibleForTesting
  static String prayerDateKeyFor(
    String prayerName,
    DateTime now,
    DateTime fajr,
  ) {
    if (prayerName == 'العشاء' && now.isBefore(fajr)) {
      return DateFormat('yyyy-MM-dd')
          .format(now.subtract(const Duration(days: 1)));
    }
    return activeDayKeyFor(now, fajr);
  }

  /// Prayer records are grouped by the active cycle date, not their save time.
  /// Isha between 00:00 and Fajr belongs to the previous night (Rule 26).
  static String getPrayerDateKey(String prayerName) {
    final now = DateTime.now();
    return prayerDateKeyFor(prayerName, now, _todayFajr(now));
  }

  // ─── Active cycle day's prayer times ──────────────────────────────────────

  /// Pure, testable core: the prayer times of the active cycle day for
  /// [now], where [timesForDay] maps a civil date to its prayer times.
  /// Before Fajr the active day is yesterday, so yesterday's times are
  /// returned — Isha's time is yesterday evening's Isha, not today's.
  @visibleForTesting
  static PrayerTimes? activeCycleTimesFor(
    DateTime now,
    PrayerTimes? Function(DateTime day) timesForDay,
  ) {
    final today = DateTime(now.year, now.month, now.day);
    final todayTimes = timesForDay(today);
    if (todayTimes == null) return null;
    final activeDay = DateTime.parse(activeDayKeyFor(now, todayTimes.fajr));
    if (activeDay == today) return todayTimes;
    return timesForDay(activeDay);
  }

  /// Prayer times of the active cycle day (before Fajr: yesterday's times).
  static PrayerTimes? getActiveCyclePrayerTimes() {
    return activeCycleTimesFor(
      DateTime.now(),
      PrayerService().getPrayerTimesForDate,
    );
  }

  /// Pure core: how many of [cycleTimes]' five prayer times have
  /// passed at [now]. Used for the stats "expected" counts (Rule 9): the
  /// expected count is the number of prayers whose time has actually passed
  /// in cycle terms, never the civil `currentPrayer()`.
  static int passedCountFor(DateTime now, PrayerTimes? cycleTimes) {
    if (cycleTimes == null) return 0;
    var passed = 0;
    if (now.isAfter(cycleTimes.fajr)) passed++;
    if (now.isAfter(cycleTimes.dhuhr)) passed++;
    if (now.isAfter(cycleTimes.asr)) passed++;
    if (now.isAfter(cycleTimes.maghrib)) passed++;
    if (now.isAfter(cycleTimes.isha)) passed++;
    return passed;
  }

  /// The scheduled time of one of the five obligatory prayers in the active
  /// cycle, or null for anything else. Pure core; [timesForDay] maps a civil
  /// date to its prayer times.
  @visibleForTesting
  static DateTime? scheduledTimeOfFor(
    String prayerName,
    DateTime now,
    PrayerTimes? Function(DateTime day) timesForDay,
  ) {
    final cycleTimes = activeCycleTimesFor(now, timesForDay);
    if (cycleTimes == null) return null;
    return switch (prayerName) {
      'الفجر' => cycleTimes.fajr,
      'الظهر' || 'الجمعة' => cycleTimes.dhuhr,
      'العصر' => cycleTimes.asr,
      'المغرب' => cycleTimes.maghrib,
      'العشاء' => cycleTimes.isha,
      _ => null,
    };
  }

  /// The scheduled time of one of the five obligatory prayers in the active
  /// prayer cycle. Before Fajr, Isha is yesterday evening's Isha (Rule 26),
  /// so marking it is allowed; in the daytime, a prayer whose adhan has not
  /// come yet has a future time. Null when there are no prayer times or the
  /// name is not one of the five obligatory prayers.
  static DateTime? scheduledTimeOf(String prayerName, {DateTime? now}) {
    final current = now ?? DateTime.now();
    return scheduledTimeOfFor(
      prayerName,
      current,
      PrayerService().getPrayerTimesForDate,
    );
  }

  /// Pure core: the moment [prayerName]'s own time window ends in the
  /// active cycle — the start of the next prayer (Fajr ends at sunrise,
  /// Isha at the next cycle day's Fajr). Null for non-obligatory names
  /// or when the needed day's times are unavailable.
  @visibleForTesting
  static DateTime? windowEndOfFor(
    String prayerName,
    DateTime now,
    PrayerTimes? Function(DateTime day) timesForDay,
  ) {
    final cycleTimes = activeCycleTimesFor(now, timesForDay);
    if (cycleTimes == null) return null;
    return switch (prayerName) {
      'الفجر' => cycleTimes.sunrise,
      'الظهر' || 'الجمعة' => cycleTimes.asr,
      'العصر' => cycleTimes.maghrib,
      'المغرب' => cycleTimes.isha,
      'العشاء' => timesForDay(
        DateTime(
          cycleTimes.fajr.year,
          cycleTimes.fajr.month,
          cycleTimes.fajr.day + 1,
        ),
      )?.fajr,
      _ => null,
    };
  }

  /// The end of [prayerName]'s time window in the active prayer cycle
  /// (see [windowEndOfFor]). Before Fajr, Isha's window ends at today's
  /// Fajr, since the active cycle is still last night.
  static DateTime? windowEndOf(String prayerName, {DateTime? now}) {
    final current = now ?? DateTime.now();
    return windowEndOfFor(
      prayerName,
      current,
      PrayerService().getPrayerTimesForDate,
    );
  }

  /// Pure, testable core of [hasPrayerTimeArrived]: has [prayerName]'s
  /// scheduled time arrived in the active prayer cycle?
  @visibleForTesting
  static bool hasPrayerTimeArrivedFor(
    String prayerName,
    DateTime now,
    PrayerTimes? Function(DateTime day) timesForDay,
  ) {
    // No times, or not one of the five obligatory prayers: never block.
    final scheduled = scheduledTimeOfFor(prayerName, now, timesForDay);
    if (scheduled == null) return true;
    return now.isAfter(scheduled);
  }

  /// Shared "has this prayer's time arrived" check (D4 hard block, Rule 9 +
  /// Rule 21): one check used by صلاتي and by حاسب نفسك, so a future prayer
  /// cannot be marked from either screen. Times are the active cycle day's,
  /// so Isha before Fajr counts as arrived (it is last night's Isha).
  /// Fail-open: without prayer times, or for a non-obligatory item, marking
  /// is never blocked.
  static bool hasPrayerTimeArrived(String prayerName, {DateTime? now}) {
    final current = now ?? DateTime.now();
    return hasPrayerTimeArrivedFor(
      prayerName,
      current,
      PrayerService().getPrayerTimesForDate,
    );
  }
}
