import 'package:flutter/foundation.dart';
import 'package:hijri/hijri_calendar.dart';
import 'package:home_widget/home_widget.dart';
import 'package:intl/intl.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';
import 'package:ibad_al_rahmann/services/egyptian_hijri_calendar.dart';
import 'package:ibad_al_rahmann/services/egyptian_hijri_sync.dart';
import 'package:ibad_al_rahmann/services/notification_service.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';

/// A fully parsed Hijri date received from an Egyptian authority.
@immutable
class HijriSourceDate {
  final int day;
  final int month;
  final int year;

  const HijriSourceDate({
    required this.day,
    required this.month,
    required this.year,
  });

  bool matches(HijriCalendar date) =>
      day == date.hDay && month == date.hMonth && year == date.hYear;

  bool sameDate(HijriSourceDate other) =>
      day == other.day && month == other.month && year == other.year;

  static HijriSourceDate? parse(String raw) {
    final normalized = _normalize(raw);
    final numbers = RegExp(r'\d+').allMatches(normalized).toList();
    if (numbers.length < 2) return null;

    final day = int.tryParse(numbers.first.group(0)!);
    final year = int.tryParse(numbers.last.group(0)!);
    if (day == null || year == null || day < 1 || day > 30) return null;

    final monthText = normalized
        .substring(numbers.first.end, numbers.last.start)
        .trim();
    final month = _monthFromName(monthText);
    if (month == null || year < 1300 || year > 1700) return null;

    return HijriSourceDate(day: day, month: month, year: year);
  }

  static String _normalize(String value) {
    var result = value
        .replaceAll('ـ', '')
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670]'), '')
        .replaceAll('٠', '0')
        .replaceAll('١', '1')
        .replaceAll('٢', '2')
        .replaceAll('٣', '3')
        .replaceAll('٤', '4')
        .replaceAll('٥', '5')
        .replaceAll('٦', '6')
        .replaceAll('٧', '7')
        .replaceAll('٨', '8')
        .replaceAll('٩', '9')
        .replaceAll('۰', '0')
        .replaceAll('۱', '1')
        .replaceAll('۲', '2')
        .replaceAll('۳', '3')
        .replaceAll('۴', '4')
        .replaceAll('۵', '5')
        .replaceAll('۶', '6')
        .replaceAll('۷', '7')
        .replaceAll('۸', '8')
        .replaceAll('۹', '9')
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll(RegExp(r"['’`.-]"), '')
        .toLowerCase();
    return result.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static int? _monthFromName(String monthText) {
    final value = _normalize(monthText);

    if (value.contains('muharram') || value.contains('محرم')) return 1;
    if (value.contains('safar') || value.contains('صفر')) return 2;
    if (value.contains('rabi') || value.contains('ربيع')) {
      if (value.contains('awwal') ||
          value.contains('awal') ||
          value.contains('اول')) {
        return 3;
      }
      if (value.contains('thani') ||
          value.contains('akhir') ||
          value.contains('ثان') ||
          value.contains('اخر')) {
        return 4;
      }
    }
    if (value.contains('jumada') || value.contains('جماد')) {
      if (value.contains('thani') ||
          value.contains('akhir') ||
          value.contains('ثان') ||
          value.contains('اخر')) {
        return 6;
      }
      if (value.contains('awwal') ||
          value.contains('awal') ||
          value.contains('اول')) {
        return 5;
      }
    }
    if (value.contains('rajab') || value.contains('رجب')) return 7;
    if (value.contains('shaban') || value.contains('شعبان')) return 8;
    if (value.contains('shawwal') || value.contains('شوال')) return 10;
    if (value.contains('ramadan') || value.contains('رمضان')) return 9;
    if (value.contains('qidah') ||
        value.contains('qadah') ||
        value.contains('قعد')) {
      return 11;
    }
    if (value.contains('hijjah') ||
        value.contains('hijja') ||
        value.contains('حج')) {
      return 12;
    }
    return null;
  }
}

/// Compatibility facade over the single source of truth,
/// [EgyptianHijriSync] + [EgyptianHijriCalendar].
///
/// The old v1 dual-sync (its own Dar/ESA fetch, offset resolution and
/// offline projection) is deleted: it selected the Survey table over Dar
/// Al-Ifta, which is the opposite of the current policy, and it wrote the
/// same `local_hijri_*` keys the Kotlin worker writes. Everything here now
/// delegates to v2 and only publishes the resolved date to the native
/// snapshot, widgets and notifications.
class HijriSourceService {
  static const String _localOffsetKey = 'local_hijri_offset';
  static const String _confirmedDateKey = 'local_hijri_confirmed_date';
  static const String _lockedMonthKey = 'local_hijri_locked_month';
  static const String _lockedYearKey = 'local_hijri_locked_year';
  static const String _temporarySourceKey = 'local_hijri_dar_alifta_temporary';
  static const String _lastNotifiedCorrectionKey =
      'local_hijri_last_notified_correction';
  static bool _isSyncing = false;

  /// Date the Kotlin worker last stored (official day/month/year keys).
  /// Kept as a read-only view of the native contract; Dart no longer
  /// writes these keys (v2 stores its state in `egyptian_hijri_sync_state_v2`).
  static HijriSourceDate? get storedHijriDate {
    final prefs = CacheHelper.prefs;
    final day = prefs.getInt('local_hijri_official_day');
    final month = prefs.getInt('local_hijri_official_month');
    final year = prefs.getInt('local_hijri_official_year');
    if (day == null || month == null || year == null) return null;
    if (day < 1 || day > 30 || month < 1 || month > 12) return null;
    return HijriSourceDate(day: day, month: month, year: year);
  }

  static bool get hasStoredDate => storedHijriDate != null;

  /// Any stored official date is trusted now: the Survey table is a
  /// legitimate backup source under the current policy (the old code
  /// distrusted `survey_authority`-sourced dates from the Dar-temporary era).
  static bool get hasTrustedStoredDate => hasStoredDate;

  static bool get needsInternetRefresh =>
      PrayerService.isEgyptianSystem && !hasTrustedStoredDate;

  /// Dar Al-Ifta is PRIMARY; the Survey table is only the backup when the
  /// API cannot be reached.
  static HijriSourceDate? selectLiveDate({
    required HijriSourceDate? darAlIftaDate,
    required HijriSourceDate? surveyAuthorityDate,
  }) => darAlIftaDate ?? surveyAuthorityDate;

  static HijriSourceDate projectOfflineDate(
    HijriSourceDate savedDate,
    int elapsedDays,
  ) {
    var projected = savedDate;
    for (var i = 0; i < elapsedDays; i++) {
      if (projected.day == 29) break;
      if (projected.day == 30) {
        final nextMonth = projected.month == 12 ? 1 : projected.month + 1;
        final nextYear = projected.month == 12
            ? projected.year + 1
            : projected.year;
        projected = HijriSourceDate(day: 1, month: nextMonth, year: nextYear);
      } else {
        projected = HijriSourceDate(
          day: projected.day + 1,
          month: projected.month,
          year: projected.year,
        );
      }
    }
    return projected;
  }

  /// The single entry point used by main, background callbacks and the
  /// system picker: run the v2 sync, then publish the resolved date to the
  /// native snapshot, widgets and (only when the date changed) notifications.
  static Future<void> syncOffsetIfNeeded({
    DateTime? now,
    bool rescheduleNotifications = true,
  }) async {
    await PrayerService.ensureHijriCountryDefaults();
    if (!PrayerService.isEgyptianSystem) {
      AppLogger.logEvent('HijriSync', 'sync_skipped', {
        'trigger': 'syncOffsetIfNeeded',
        'reason': 'non_egyptian_calendar',
      });
      return;
    }
    if (_isSyncing) {
      AppLogger.logEvent('HijriSync', 'sync_skipped', {
        'trigger': 'syncOffsetIfNeeded',
        'reason': 'another_sync_in_progress',
      });
      return;
    }
    final currentTime = now ?? DateTime.now();
    final today = EgyptianHijriSync.cairoToday(currentTime);
    final todayStr = DateFormat('yyyy-MM-dd').format(currentTime);
    final before = EgyptianHijriCalendar.instance.lookup(today);
    _isSyncing = true;
    try {
      final hasDate = await EgyptianHijriSync.instance.refresh(
        trigger: 'hijri_source_service',
      );
      await PrayerService.cacheHijriDatesForNative(
        PrayerService().hijriOffset,
      );
      await _refreshHijriWidgets();
      PrayerService().refreshUI();
      final after = EgyptianHijriCalendar.instance.lookup(today);
      if (!hasDate || after == null) {
        await _showSyncFailureNotification(todayStr);
        return;
      }
      if (rescheduleNotifications && before != after) {
        await PrayerService().scheduleNotifications(isUserAction: false);
      }
    } finally {
      _isSyncing = false;
    }
  }

  /// Day-29 night check: after midnight on the morning after Hijri day 29,
  /// the API decides whether today is day 30 or day 1 of the next month.
  /// Returns true when no check was due, or when it completed.
  static Future<bool> checkEveOf29CriticalSync({
    DateTime? now,
    bool rescheduleNotifications = true,
  }) async {
    final completed = await EgyptianHijriSync.runDay29CheckIfDue(now: now);
    if (completed && rescheduleNotifications) {
      await PrayerService.cacheHijriDatesForNative(
        PrayerService().hijriOffset,
      );
      await _refreshHijriWidgets();
      PrayerService().refreshUI();
    }
    return completed;
  }

  /// Force fetch the full Hijri date from both Egyptian sources right now.
  static Future<bool> forceSync() async {
    await PrayerService.ensureHijriCountryDefaults();
    if (!PrayerService.isEgyptianSystem || _isSyncing) {
      AppLogger.logEvent('HijriSync', 'sync_skipped', {
        'trigger': 'manual_force_sync',
        'reason': PrayerService.isEgyptianSystem
            ? 'another_sync_in_progress'
            : 'non_egyptian_calendar',
      });
      return false;
    }
    final now = DateTime.now();
    final todayStr = DateFormat('yyyy-MM-dd').format(now);
    AppLogger.log('HijriSync', 'Manual forceSync requested for $todayStr.');
    _isSyncing = true;
    try {
      final success = await EgyptianHijriSync.instance.refresh(
        force: true,
        trigger: 'manual_force_sync',
      );
      await PrayerService.cacheHijriDatesForNative(
        PrayerService().hijriOffset,
      );
      await _refreshHijriWidgets();
      PrayerService().refreshUI();
      if (!success) {
        await _showSyncFailureNotification(todayStr);
        AppLogger.log(
          'HijriSync',
          'Manual forceSync failed to fetch a usable date from official sources.',
        );
      }
      return success;
    } finally {
      _isSyncing = false;
    }
  }

  /// Finds the small civil-day offset that makes a calculated Hijri date equal
  /// the complete day/month/year received from an authority. This handles the
  /// important 30 -> 1 and 1 -> 30 month-boundary cases.
  static int? resolveOffsetForDate(
    HijriSourceDate authoritativeDate,
    DateTime baseDate, {
    int maxOffset = 3,
  }) {
    final civilDate = DateTime(baseDate.year, baseDate.month, baseDate.day);
    for (var offset = -maxOffset; offset <= maxOffset; offset++) {
      final candidate = HijriCalendar.fromDate(
        civilDate.add(Duration(days: offset)),
      );
      if (authoritativeDate.matches(candidate)) return offset;
    }
    return null;
  }

  static Future<void> _saveStoredDate(
    HijriSourceDate date,
    DateTime civilDate,
    String source,
  ) async {
    final prefs = CacheHelper.prefs;
    await prefs.setInt('local_hijri_official_day', date.day);
    await prefs.setInt('local_hijri_official_month', date.month);
    await prefs.setInt('local_hijri_official_year', date.year);
    await prefs.setString(
      'local_hijri_anchor_civil_date',
      DateFormat('yyyy-MM-dd').format(civilDate),
    );
    await prefs.setString('local_hijri_date_source', source);
  }

  static Future<void> _showSyncFailureNotification(String todayStr) async {
    final prefs = CacheHelper.prefs;
    final key = 'local_hijri_failure_notified_$todayStr';
    if (prefs.getBool(key) == true) return;
    await prefs.setBool(key, true);

    final date = storedHijriDate;
    final body = date == null || !hasTrustedStoredDate
        ? 'تعذر الاتصال بالمصادر المصرية، ولا يوجد تاريخ رسمي محفوظ. سيُستخدم تاريخ المكتبة مؤقتًا؛ حدّثه من الإعدادات أو أدخله يدويًا.'
        : date.day >= 29
        ? 'فشل تحديث المصادر المصرية، ووصل التاريخ المحفوظ إلى اليوم 29. اتصل بالإنترنت لتأكيد هل الغد 30 أم غرة الشهر.'
        : 'تعذر الاتصال بالمصادر المصرية. سيواصل التطبيق من التاريخ المحفوظ مؤقتًا وسيحاول التحديث مجددًا.';
    await NotificationService.showImmediateNotification(
      title: 'تعذّر تحديث التاريخ الهجري',
      body: body,
      payload: 'hijri_confirmation',
    );
  }

  /// Records an explicit sighting decision for the current Egyptian date.
  /// Manual override path (kept for compatibility); the normal manual flow
  /// is [EgyptianHijriSync.confirmDate] via the confirmation screen.
  static Future<bool> setManualHijriDate(HijriSourceDate date) async {
    if (!PrayerService.isEgyptianSystem) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final offset = resolveOffsetForDate(date, today);
    if (offset == null) return false;

    final prefs = CacheHelper.prefs;
    final previousOffset = prefs.getInt(_localOffsetKey);
    await prefs.setInt(_localOffsetKey, offset);
    await prefs.setInt(_lockedMonthKey, date.month);
    await prefs.setInt(_lockedYearKey, date.year);
    await prefs.setString(
      _confirmedDateKey,
      DateFormat('yyyy-MM-dd').format(today),
    );
    await prefs.setString(
      'local_hijri_confirmed_source_${DateFormat('yyyy-MM-dd').format(today)}',
      'manual',
    );
    await prefs.setBool(_temporarySourceKey, true);
    await _saveStoredDate(date, today, 'manual');
    await prefs.setBool('local_hijri_library_fallback_applied', false);
    await PrayerService.cacheHijriDatesForNative(offset);
    await _refreshHijriWidgets();
    PrayerService().refreshUI();
    final manualHijri = HijriCalendar.fromDate(today)
      ..hDate(date.year, date.month, date.day);
    await _showDateCorrectionNotification(
      manualHijri,
      DateFormat('yyyy-MM-dd').format(today),
      temporaryDarSource: false,
    );
    if (previousOffset != offset) {
      await PrayerService().scheduleNotifications(isUserAction: false);
    }
    return true;
  }

  static Future<void> _refreshHijriWidgets() async {
    for (final name in const [
      'PrayerWidgetProvider',
      'PrayerWidgetLargeProvider',
      'PrayerWidgetWideProvider',
    ]) {
      try {
        await HomeWidget.updateWidget(name: name);
      } catch (e) {
        AppLogger.log(
          'HijriSync',
          'Widget update failed for $name, error type: ${e.runtimeType}',
        );
      }
    }
  }

  static Future<void> _showDateCorrectionNotification(
    HijriCalendar date,
    String todayStr, {
    required bool temporaryDarSource,
  }) async {
    final correctionKey = '$todayStr:${date.hDay}-${date.hMonth}-${date.hYear}';
    final prefs = CacheHelper.prefs;
    if (prefs.getString(_lastNotifiedCorrectionKey) == correctionKey) return;

    HijriCalendar.setLocal('ar');
    final dateText = '${date.hDay} ${date.longMonthName} ${date.hYear} هـ';
    final body = temporaryDarSource
        ? 'تم تصحيح التاريخ إلى $dateText وفق دار الإفتاء المصرية مؤقتًا حتى تحديث جدول هيئة المساحة.'
        : 'تم تصحيح التاريخ الهجري إلى $dateText من المصدر المصري المتاح.';
    await NotificationService.showImmediateNotification(
      title: 'تم تحديث التاريخ الهجري',
      body: body,
      payload: 'home',
    );
    await prefs.setString(_lastNotifiedCorrectionKey, correctionKey);
  }

  static Future<void> setManualOffset(int offset) async {
    final prefs = CacheHelper.prefs;
    final today = DateTime.now();
    final todayStr = DateFormat('yyyy-MM-dd').format(today);
    final newHijri = HijriCalendar.fromDate(today.add(Duration(days: offset)));
    await prefs.setInt(_localOffsetKey, offset);
    await prefs.setInt(_lockedMonthKey, newHijri.hMonth);
    await prefs.setInt(_lockedYearKey, newHijri.hYear);
    await prefs.setString(_confirmedDateKey, todayStr);
    await prefs.setString('local_hijri_confirmed_source_$todayStr', 'manual');
    await PrayerService.cacheHijriDatesForNative(offset);
    await _refreshHijriWidgets();
    PrayerService().refreshUI();
    await PrayerService().scheduleNotifications(isUserAction: false);
  }

  static int? getLocalOffset() => CacheHelper.prefs.getInt(_localOffsetKey);

  static bool hasConfirmedToday() {
    final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
    return CacheHelper.prefs.getString(_confirmedDateKey) == todayStr;
  }
}
