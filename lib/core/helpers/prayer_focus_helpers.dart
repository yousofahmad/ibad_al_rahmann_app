import 'package:intl/intl.dart';

/// Pure, unit-tested display helpers for the صلاتي screen and the Salawat
/// counter (proposals #2/#5/#6/#9/#13/#17, user decision D7 2026-12-02).
///
/// No widget code, no I/O — every function here is a pure function of its
/// arguments so it can be tested without the app running.
class PrayerFocusHelpers {
  const PrayerFocusHelpers._();

  // ─── #13: Saturday–Friday weekly buckets ───────────────────────────────

  /// The month's weeks as (startDay, endDay) day-of-month ranges, aligned
  /// to the Egyptian week (Saturday–Friday) instead of calendar slices
  /// (days 1–7, 8–14…). Always exactly 5 buckets: the chart painters draw
  /// 5 points/bars, so a short month pads with empty buckets and a month
  /// spanning 6 Sat–Fri weeks merges its leading 1-day stub into the
  /// following week (e.g. a month starting on Friday: [1–8] not [1–1]).
  ///
  /// An empty bucket is (0, 0) — the caller's `startDay > daysInMonth`
  /// guard treats it as a 0% week, exactly like the old slicing code did
  /// for a missing 5th week.
  static List<({int startDay, int endDay})> weekBucketsForMonth(
    int year,
    int month,
  ) {
    final daysInMonth = DateTime(year, month + 1, 0).day;
    // Dart weekday: Mon=1 … Sat=6, Sun=7. The week starts on Saturday.
    final firstSaturday =
        1 + ((DateTime.saturday - DateTime(year, month, 1).weekday) % 7);
    final buckets = <({int startDay, int endDay})>[];
    var start = 1;
    // First (possibly partial) week: day 1 up to the day before the first
    // Saturday — unless the month itself starts on a Saturday.
    if (firstSaturday > 1) {
      buckets.add((startDay: 1, endDay: firstSaturday - 1));
      start = firstSaturday;
    }
    while (start <= daysInMonth) {
      final end = (start + 6).clamp(1, daysInMonth);
      buckets.add((startDay: start, endDay: end));
      start = end + 1;
    }
    // A month starting on Friday spans 6 Sat–Fri weeks; merge the leading
    // stub (1 day) into the next week so the chart keeps its 5 slots.
    if (buckets.length > 5) {
      final merged = (startDay: buckets[0].startDay, endDay: buckets[1].endDay);
      buckets
        ..removeAt(0)
        ..removeAt(0)
        ..insert(0, merged);
    }
    while (buckets.length < 5) {
      buckets.add((startDay: 0, endDay: 0));
    }
    return buckets;
  }

  // ─── #5: Salawat carry-over ────────────────────────────────────────────

  /// The cycle-day key before [activeKey] ('yyyy-MM-dd' in, same out).
  /// The Salawat counter is keyed by the active (Fajr) day, so yesterday's
  /// final count lives under this key.
  static String previousDayKey(String activeKey) {
    final day = DateTime.parse(activeKey).subtract(const Duration(days: 1));
    return DateFormat('yyyy-MM-dd').format(day);
  }

  // ─── #2/#6: one streak, labelled ──────────────────────────────────────

  /// The single labelled streak string shown in صلاتي (and already in the
  /// native overlay): one number + the "consecutive prayers" label. The
  /// computation itself lives in `PrayerStreak.calculate` — this is only
  /// the display text, shared so the screen can never disagree with the
  /// overlay about the wording.
  static String streakLabel(int streak) {
    if (streak <= 0) return 'ابدأ سلسلة الصلاة اليوم';
    return '🔥 $streak صلوات متتالية';
  }

  // ─── #9: pre-adhan reschedule confirmation ────────────────────────────

  /// True when a native `scheduleToday` run actually completed after the
  /// user changed the pre-adhan setting at [changeMs]. The native call is
  /// debounced 12s inside Kotlin, so awaiting the method channel does NOT
  /// confirm the reschedule landed — only a `last_schedule_today_ms`
  /// timestamp newer than the change does.
  static bool isRescheduleConfirmed(int lastScheduleMs, int changeMs) {
    return lastScheduleMs > changeMs;
  }

  // ─── #17: midnight-refresh status ─────────────────────────────────────

  /// Short Arabic label for when the last midnight refresh ran, relative
  /// to [now] (defaults to the current time). 0 / negative means it never
  /// ran on this device.
  static String lastRefreshLabel(int lastRefreshMs, [DateTime? now]) {
    if (lastRefreshMs <= 0) return 'لم يعمل بعد';
    final current = now ?? DateTime.now();
    final when = DateTime.fromMillisecondsSinceEpoch(lastRefreshMs);
    final time = DateFormat('HH:mm').format(when);
    final today = DateTime(current.year, current.month, current.day);
    final thatDay = DateTime(when.year, when.month, when.day);
    final diffDays = today.difference(thatDay).inDays;
    if (diffDays == 0) return 'اليوم $time';
    if (diffDays == 1) return 'أمس $time';
    return DateFormat('d/M HH:mm').format(when);
  }
}
