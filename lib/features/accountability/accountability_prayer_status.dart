import 'package:adhan/adhan.dart';

/// Determines whether an accountability prayer should count as due, and
/// derives the ontime/late status of a tick from its prayer time.
/// Non-obligatory custom items retain the existing behavior and are counted.
class AccountabilityPrayerStatus {
  const AccountabilityPrayerStatus._();

  /// The five obligatory prayers. Non-obligatory items (الضحى/القيام/السنن)
  /// never go into the صلاتي focus log.
  static const obligatoryPrayers = [
    'الفجر',
    'الظهر',
    'العصر',
    'المغرب',
    'العشاء',
  ];

  static bool isObligatoryPrayer(String prayerName) {
    return obligatoryPrayers.contains(prayerName) || prayerName == 'الجمعة';
  }

  /// Minimum grace after the adhan within which ticking a prayer counts as
  /// "في وقتها" even if its window somehow ends sooner. The real deadline
  /// is the end of the prayer's own time window (see [deriveTickStatus]).
  static const lateGrace = Duration(minutes: 30);

  /// Derives 'ontime'/'late' from the tick moment: ticking while the
  /// prayer's own time is still running — up to [windowEnd], the start of
  /// the next prayer (sunrise for Fajr, next Fajr for Isha; see
  /// `PrayerDayHelper.windowEndOf`) — is on time, ticking after it is
  /// late. [lateGrace] after the adhan is kept as a floor so a short
  /// window never makes an early tick late. Without a [windowEnd] (no
  /// prayer times) the old adhan + [lateGrace] rule applies.
  ///
  /// Yousef 2026-12-22: recording a prayer in حاسب نفسك while its time
  /// was still running registered as متأخراً in صلاتي because the old
  /// rule was adhan + 30 minutes only.
  static String deriveTickStatus(
    DateTime prayerTime, {
    DateTime? now,
    DateTime? windowEnd,
  }) {
    final current = now ?? DateTime.now();
    var deadline = prayerTime.add(lateGrace);
    if (windowEnd != null && windowEnd.isAfter(deadline)) {
      deadline = windowEnd;
    }
    return current.isAfter(deadline) ? 'late' : 'ontime';
  }

  /// Treats the focus log as the source of truth for obligatory prayers.
  /// Missing entries are false, so stale checked values cannot survive a sync.
  static void applyFocusLog(
    Map<String, bool> prayerStatuses,
    Map<String, dynamic> focusLog,
  ) {
    for (final prayer in obligatoryPrayers) {
      if (!prayerStatuses.containsKey(prayer)) continue;
      var entry = focusLog[prayer];
      if (prayer == 'الظهر' && (entry == null || entry == false)) {
        entry = focusLog['الجمعة'];
      }
      prayerStatuses[prayer] = _isLoggedAsDone(entry);
    }
  }

  static bool _isLoggedAsDone(Object? entry) {
    if (entry is Map) {
      final status = entry['status'];
      return status != null && status != 'missed';
    }
    if (entry is bool) return entry;
    if (entry is String) return entry.isNotEmpty && entry != 'missed';
    return false;
  }

  /// The scheduled due time of a prayer/item in the active cycle day.
  /// Non-obligatory items get real due times (P2-3): Duha is due after
  /// sunrise (+15 min, the app's own Duha time), Qiyam after Isha, Sunan
  /// with the first prayer of the cycle day (Fajr — the day's first sunnah
  /// opportunity). Returns null for user-added custom items (unknown names,
  /// no due time) and for the obligatory prayers' caller-side handling.
  static DateTime? dueTime(String prayerName, PrayerTimes? times) {
    if (times == null) return null;
    return switch (prayerName) {
      'الفجر' => times.fajr,
      'الظهر' || 'الجمعة' => times.dhuhr,
      'العصر' => times.asr,
      'المغرب' => times.maghrib,
      'العشاء' => times.isha,
      'الضحى' => times.sunrise.add(const Duration(minutes: 15)),
      'القيام' => times.isha,
      'السنن' => times.fajr,
      _ => null,
    };
  }

  /// Display-only window label for the non-obligatory rows (proposal #3):
  /// the time from which the row is due, e.g. 'بعد الشروق'. Null for
  /// everything else — only الضحى/القيام/السنن get a due-time hint.
  static String? dueWindowLabel(String prayerName) => switch (prayerName) {
    'الضحى' => 'بعد الشروق',
    'القيام' => 'بعد العشاء',
    'السنن' => 'بعد الفجر',
    _ => null,
  };

  /// Display-only (proposal #3): true while a non-obligatory row's due
  /// window has not arrived yet. Unknown times (null) never grey a row out.
  static bool isNotYetDue(
    String prayerName,
    PrayerTimes? times, {
    DateTime? now,
  }) {
    final due = dueTime(prayerName, times);
    if (due == null) return false;
    if (dueWindowLabel(prayerName) == null) return false;
    return (now ?? DateTime.now()).isBefore(due);
  }

  static bool isPast(String prayerName, PrayerTimes? times, {DateTime? now}) {
    if (times == null) return true;

    final currentTime = now ?? DateTime.now();
    // Only user-added custom items (unknown names, no due time) keep the
    // old behaviour of counting as past.
    final DateTime? prayerTime = dueTime(prayerName, times);

    return prayerTime == null || currentTime.isAfter(prayerTime);
  }
}
