import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hijri_date_resolver.dart';

// Policy (Yousef, 2026-11-29): Dar Al-Ifta is PRIMARY for Egypt, refreshed
// daily; the Survey Authority table is the BACKUP. When Dar disagrees with
// the table, Dar wins and the disagreement is recorded as a DarCorrection
// (anchored on the civil date it was observed) until the next successful
// Survey re-sync agrees with it. Never show a Survey date the API has
// contradicted. Non-Egypt countries use the `hijri` library instead.
const egyptianHijriStateKey = 'egyptian_hijri_sync_state_v2';
const egyptianHijriConfirmationKey = 'egyptian_hijri_user_confirmation_v1';
const egyptianHijriDeferredKey = 'egyptian_hijri_confirmation_deferred_v1';

class EgyptianHijriDate {
  final int hDay, hMonth, hYear;
  const EgyptianHijriDate({
    required this.hDay,
    required this.hMonth,
    required this.hYear,
  });
  static const _months = [
    '',
    'محرم',
    'صفر',
    'ربيع الأول',
    'ربيع الآخر',
    'جمادى الأولى',
    'جمادى الآخرة',
    'رجب',
    'شعبان',
    'رمضان',
    'شوال',
    'ذو القعدة',
    'ذو الحجة',
  ];
  String get longMonthName => _months[hMonth];
  String get format => '$hDay $longMonthName $hYear هـ';
  Map<String, int> toJson() => {'day': hDay, 'month': hMonth, 'year': hYear};
  @override
  bool operator ==(Object other) =>
      other is EgyptianHijriDate &&
      other.hDay == hDay &&
      other.hMonth == hMonth &&
      other.hYear == hYear;
  @override
  int get hashCode => Object.hash(hDay, hMonth, hYear);
}

class PendingHijriConfirmation {
  final DateTime civilDate;
  final EgyptianHijriDate displayedDate;
  final EgyptianHijriDate? surveyDate, darDate;
  final String reason;
  const PendingHijriConfirmation({
    required this.civilDate,
    required this.displayedDate,
    this.surveyDate,
    this.darDate,
    required this.reason,
  });
}

/// A user-confirmed anchor, advanced only within the same Hijri month to 29.
/// It never guesses whether a month ends on 29 or 30.
class EgyptianHijriUserConfirmation {
  final DateTime anchorDate;
  final EgyptianHijriDate hijri;
  final String confirmedAt;
  const EgyptianHijriUserConfirmation({
    required this.anchorDate,
    required this.hijri,
    required this.confirmedAt,
  });
  DateTime get expiresOn => DateTime(
    anchorDate.year,
    anchorDate.month,
    anchorDate.day + (hijri.hDay < 29 ? 29 - hijri.hDay : 0),
  );
  EgyptianHijriDate? lookup(DateTime civil) {
    final offset = DateTime.utc(civil.year, civil.month, civil.day)
        .difference(
          DateTime.utc(anchorDate.year, anchorDate.month, anchorDate.day),
        )
        .inDays;
    final value = hijri.hDay + offset;
    if (offset < 0 || value > 29 && offset != 0 || value < 1) return null;
    return EgyptianHijriDate(
      hDay: value,
      hMonth: hijri.hMonth,
      hYear: hijri.hYear,
    );
  }

  bool recheckDue(DateTime today) =>
      !DateTime.utc(today.year, today.month, today.day).isBefore(
        DateTime.utc(expiresOn.year, expiresOn.month, expiresOn.day),
      ) &&
      EgyptianHijriCalendar.civilKey(today) !=
          EgyptianHijriCalendar.civilKey(anchorDate);
  Map<String, dynamic> toJson() => {
    'anchorDate': EgyptianHijriCalendar.civilKey(anchorDate),
    ...hijri.toJson(),
    'confirmedAt': confirmedAt,
    'expiresOn': EgyptianHijriCalendar.civilKey(expiresOn),
  };
  static EgyptianHijriUserConfirmation parse(String raw) {
    final x = jsonDecode(raw);
    if (x is! Map || x['anchorDate'] is! String) {
      throw const FormatException('Invalid confirmation');
    }
    final date = EgyptianHijriCalendar.parseCivilKey(x['anchorDate']);
    final value = EgyptianHijriCalendar.parseDates({
      x['anchorDate']: x,
    })[x['anchorDate']]!;
    final stamp = DateTime.tryParse(x['confirmedAt']?.toString() ?? '');
    if (stamp == null) {
      throw const FormatException('Invalid confirmation timestamp');
    }
    final result = EgyptianHijriUserConfirmation(
      anchorDate: date,
      hijri: value,
      confirmedAt: stamp.toUtc().toIso8601String(),
    );
    if (x['expiresOn'] != EgyptianHijriCalendar.civilKey(result.expiresOn)) {
      throw const FormatException('Invalid confirmation expiry');
    }
    return result;
  }
}

/// One national calendar. Cairo is only the representative ESA row fetched.
class EgyptianHijriCalendar extends ChangeNotifier {
  EgyptianHijriCalendar._();
  static const assetPath = 'assets/data/egyptian_hijri_calendar.json';
  static const sourceName = 'الهيئة المصرية العامة للمساحة';
  static const sourceUrl = 'https://www.esa.gov.eg/monthlymwaket.aspx';
  static const city = 'القاهرة';
  static final instance = EgyptianHijriCalendar._();
  Map<String, EgyptianHijriDate> _survey = const {};
  EgyptianHijriUserConfirmation? _confirmation;
  PendingHijriConfirmation? _pending;
  String? _deferredOn, _status, _error;
  DarCorrection? _darCorrection;
  EgyptianHijriDate? _darToday;
  String? _darTodayCivilKey;
  bool _initialized = false;
  bool get isInitialized => _initialized;
  String? get verificationStatus => _status;
  String? get lastError => _error;
  Map<String, EgyptianHijriDate> get surveyDates => _survey;
  EgyptianHijriUserConfirmation? get userConfirmation => _confirmation;
  PendingHijriConfirmation? get pendingConfirmation => _pending;

  /// Active Dar Al-Ifta correction, if the API has contradicted the Survey
  /// table and the table has not caught up yet.
  DarCorrection? get darCorrection => _darCorrection;

  /// Fresh Dar Al-Ifta value for today (if fetched), with its civil date.
  EgyptianHijriDate? get darToday => _darToday;
  String? get darTodayCivilKey => _darTodayCivilKey;
  bool get shouldPromptConfirmation =>
      _pending != null && _deferredOn != civilKey(_pending!.civilDate);

  Future<void> initialize({AssetBundle? bundle}) async {
    _survey = parseJson(await (bundle ?? rootBundle).loadString(assetPath));
    _initialized = true;
    _pending = null;
    _status = 'جدول المساحة المحفوظ؛ جارٍ مراجعة تحديث المصدرين.';
    _error = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final raw = prefs.getString(egyptianHijriStateKey);
      if (raw != null) {
        final state = jsonDecode(raw);
        if (state is Map && state['schemaVersion'] == 2) {
          _survey = Map.unmodifiable({
            ..._survey,
            ...parseDates(state['survey']),
          });
          restoreDarState(state);
        }
      }
      restoreUserConfirmation(prefs);
    } catch (_) {
      /* Keep the bundled table when the cache is unavailable. */
    }
    notifyListeners();
  }

  void restoreUserConfirmation(SharedPreferences prefs) {
    _confirmation = null;
    _deferredOn = prefs.getString(egyptianHijriDeferredKey);
    try {
      final raw = prefs.getString(egyptianHijriConfirmationKey);
      if (raw != null) _confirmation = EgyptianHijriUserConfirmation.parse(raw);
    } catch (_) {
      /* Never display malformed or unbounded manual data. */
    }
  }

  static String civilKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  static DateTime parseCivilKey(String key) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(key)) {
      throw const FormatException('Invalid civil key');
    }
    final date = DateTime.tryParse('${key}T00:00:00');
    if (date == null || civilKey(date) != key) {
      throw const FormatException('Invalid civil date');
    }
    return date;
  }

  static Map<String, EgyptianHijriDate> parseDates(dynamic raw) {
    if (raw is! Map) throw const FormatException('Invalid dates map');
    final result = <String, EgyptianHijriDate>{};
    for (final entry in raw.entries) {
      if (entry.key is! String) {
        throw const FormatException('Invalid civil key');
      }
      parseCivilKey(entry.key);
      final v = entry.value;
      if (v is! Map ||
          v['day'] is! int ||
          v['month'] is! int ||
          v['year'] is! int) {
        throw const FormatException('Invalid Hijri components');
      }
      final d = v['day'] as int, m = v['month'] as int, y = v['year'] as int;
      if (d < 1 || d > 30 || m < 1 || m > 12 || y < 1 || y > 9999) {
        throw const FormatException('Invalid Hijri range');
      }
      result[entry.key] = EgyptianHijriDate(hDay: d, hMonth: m, hYear: y);
    }
    return Map.unmodifiable(result);
  }

  static Map<String, EgyptianHijriDate> parseJson(String raw) {
    final x = jsonDecode(raw);
    if (x is! Map || x['schemaVersion'] != 1) {
      throw const FormatException('Invalid Egyptian calendar schema');
    }
    final s = x['source'];
    if (s is! Map ||
        s['name'] != sourceName ||
        s['url'] != sourceUrl ||
        s['city'] != city ||
        DateTime.tryParse(x['fetchedAt']?.toString() ?? '') == null) {
      throw const FormatException('Invalid Egyptian calendar source');
    }
    return parseDates(x['dates']);
  }

  /// One date for the whole app. Priority: explicit user confirmation >
  /// fresh Dar Al-Ifta value for today > active Dar correction (advanced by
  /// civil days, capped at day 29) > Survey Authority row. Null means no
  /// source has a date — callers must show an "unverified" state.
  EgyptianHijriDate? lookup(DateTime date) {
    final resolved = HijriDateResolver.resolveEgyptian(
      civilDate: date,
      userConfirmed: _confirmation?.lookup(date)?._asDay(),
      darToday: civilKey(date) == _darTodayCivilKey
          ? _darToday?._asDay()
          : null,
      surveyToday: _survey[civilKey(date)]?._asDay(),
      correction: _darCorrection,
    );
    final day = resolved?.date;
    return day == null
        ? null
        : EgyptianHijriDate(hDay: day.day, hMonth: day.month, hYear: day.year);
  }

  /// Provenance of [lookup] for one civil date: 'user_confirmation' |
  /// 'dar_alifta' | 'dar_alifta_correction' | 'survey_authority' | null.
  String? lookupSource(DateTime date) {
    final resolved = HijriDateResolver.resolveEgyptian(
      civilDate: date,
      userConfirmed: _confirmation?.lookup(date)?._asDay(),
      darToday: civilKey(date) == _darTodayCivilKey
          ? _darToday?._asDay()
          : null,
      surveyToday: _survey[civilKey(date)]?._asDay(),
      correction: _darCorrection,
    );
    return resolved?.source;
  }

  /// 'verified' (fresh Dar reading or user confirmation) | 'survey_only'
  /// (Survey table, API not reached today) | 'unverified' (no source).
  String verificationState(DateTime date) {
    switch (lookupSource(date)) {
      case 'dar_alifta':
      case 'user_confirmation':
        return 'verified';
      case 'dar_alifta_correction':
      case 'survey_authority':
        return 'survey_only';
      default:
        return 'unverified';
    }
  }

  String dateSourceLabel(DateTime date) {
    switch (lookupSource(date)) {
      case 'user_confirmation':
        return 'بتأكيد المستخدم';
      case 'dar_alifta':
        return 'دار الإفتاء المصرية';
      case 'dar_alifta_correction':
        return 'دار الإفتاء المصرية (تصحيح مؤقت)';
      case 'survey_authority':
        return sourceName;
      default:
        return 'غير متاح';
    }
  }

  /// Record today's fresh Dar Al-Ifta value (cleared when the civil day
  /// changes; [lookup] only uses it for its own civil date).
  void setDarToday(DateTime civilDate, EgyptianHijriDate value) {
    _darToday = value;
    _darTodayCivilKey = civilKey(civilDate);
    notifyListeners();
  }

  /// Record a Dar correction (API contradicted the Survey table).
  void applyDarCorrection(DarCorrection correction) {
    _darCorrection = correction;
    notifyListeners();
  }

  /// Drop the correction — the Survey table has caught up with the API.
  void clearDarCorrection() {
    if (_darCorrection == null) return;
    _darCorrection = null;
    notifyListeners();
  }

  /// Restore Dar state (today's value + active correction) from a persisted
  /// v2 sync-state map. Malformed entries are ignored, never crash.
  void restoreDarState(Map<dynamic, dynamic> state) {
    _darCorrection = DarCorrection.parse(state['darCorrection']);
    try {
      final key = state['darSuccessDay'];
      final value = state['lastDarValue'];
      if (key is String && value is Map) {
        final parsed = parseDates({key: value})[key];
        if (parsed != null) {
          _darToday = parsed;
          _darTodayCivilKey = key;
        }
      }
    } catch (_) {
      _darToday = null;
      _darTodayCivilKey = null;
    }
  }

  EgyptianHijriDate? choiceForAdjustment(
    DateTime civil,
    EgyptianHijriDate displayed,
    int adjustment,
  ) {
    if (adjustment < -1 || adjustment > 1) return null;
    final day = displayed.hDay + adjustment;
    if (day >= 1 && day <= 30) {
      return EgyptianHijriDate(
        hDay: day,
        hMonth: displayed.hMonth,
        hYear: displayed.hYear,
      );
    }
    // Crossing month/year boundaries requires an actually published adjacent
    // row, not an assumed 29/30-day month or a Hijri conversion library.
    final adjacent =
        _survey[civilKey(
          DateTime(civil.year, civil.month, civil.day + adjustment),
        )];
    if (adjacent == null ||
        adjacent.hMonth == displayed.hMonth &&
            adjacent.hYear == displayed.hYear) {
      return null;
    }
    if (adjustment < 0 && adjacent.hDay >= 29 ||
        adjustment > 0 && adjacent.hDay == 1) {
      return adjacent;
    }
    return null;
  }

  void applyUserConfirmation(EgyptianHijriUserConfirmation confirmation) {
    _confirmation = confirmation;
    _pending = null;
    _deferredOn = null;
    _status = 'تم حفظ تأكيدك للتاريخ؛ نعيد التحقق عند يوم ٢٩.';
    notifyListeners();
  }

  void deferConfirmation(String day) {
    _deferredOn = day;
    notifyListeners();
  }

  void replaceSnapshot(
    Map<String, EgyptianHijriDate> survey, {
    PendingHijriConfirmation? pending,
    String? status,
    String? error,
  }) {
    _survey = Map.unmodifiable(survey);
    _pending = pending;
    _initialized = true;
    _status = status;
    _error = error;
    notifyListeners();
  }

  void resetForTesting() {
    _survey = const {};
    _confirmation = null;
    _pending = null;
    _deferredOn = null;
    _status = null;
    _error = null;
    _darCorrection = null;
    _darToday = null;
    _darTodayCivilKey = null;
    _initialized = false;
    notifyListeners();
  }
}

extension _EgyptianHijriDateAsDay on EgyptianHijriDate {
  HijriDay _asDay() => HijriDay(hDay, hMonth, hYear);
}
