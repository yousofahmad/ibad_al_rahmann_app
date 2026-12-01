import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'egyptian_hijri_calendar.dart';
import 'egyptian_hijri_sources.dart';
import 'hijri_date_resolver.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';

/// Dar Al-Ifta is PRIMARY for Egypt (daily refresh); the Survey Authority
/// table is the BACKUP. When Dar disagrees with the table, Dar wins and the
/// disagreement is recorded as a DarCorrection until the table catches up.
/// A source disagreement never asks the user anymore — the API decides.
class EgyptianHijriSync {
  static const stateKey = egyptianHijriStateKey;
  // An observation gap, not a claim about either site's update schedule.
  static const minConfirmationInterval = Duration(hours: 1);
  static final instance = EgyptianHijriSync();
  final EgyptianHijriSources sources;
  final Future<SharedPreferences> Function() _prefsFactory;
  final DateTime Function() _clock;
  bool _busy = false;
  static bool _zonesReady = false;
  EgyptianHijriSync({
    EgyptianHijriSources? sources,
    Future<SharedPreferences> Function()? prefsFactory,
    DateTime Function()? clock,
  }) : sources = sources ?? EgyptianHijriSources(),
       _prefsFactory = prefsFactory ?? SharedPreferences.getInstance,
       _clock = clock ?? DateTime.now;

  static DateTime cairoToday([DateTime? instant]) {
    if (!_zonesReady) {
      tzdata.initializeTimeZones();
      _zonesReady = true;
    }
    final d = tz.TZDateTime.from(
      instant ?? DateTime.now(),
      tz.getLocation('Africa/Cairo'),
    );
    return DateTime(d.year, d.month, d.day);
  }

  static Map<String, dynamic> _load(SharedPreferences prefs) {
    try {
      final raw = prefs.getString(stateKey);
      if (raw != null) {
        final state = jsonDecode(raw);
        if (state is Map<String, dynamic> && state['schemaVersion'] == 2) {
          EgyptianHijriCalendar.parseDates(state['survey']);
          return state;
        }
      }
    } catch (_) {
      // Corrupt saved state: drop it so every sync stops re-reading (and
      // re-failing on) the same broken JSON. The bundled table remains.
      try {
        prefs.remove(stateKey);
      } catch (_) {}
    }
    return {'schemaVersion': 2, 'survey': <String, dynamic>{}};
  }

  static DateTime _cairoNow([DateTime? instant]) {
    if (!_zonesReady) {
      tzdata.initializeTimeZones();
      _zonesReady = true;
    }
    return tz.TZDateTime.from(
      (instant ?? DateTime.now()).toUtc(),
      tz.getLocation('Africa/Cairo'),
    );
  }

  /// Day shift from [survey] to [dar] for the same civil date, when the two
  /// differ by one day (the only disagreement the policy auto-corrects).
  /// Same month: plain day difference. Month boundary 30 -> 1: +1.
  /// Boundary 1 -> 30: -1. Anything else: 0 (unexpected, still recorded).
  static int _dayDelta(EgyptianHijriDate survey, EgyptianHijriDate dar) {
    if (survey.hYear == dar.hYear && survey.hMonth == dar.hMonth) {
      return dar.hDay - survey.hDay;
    }
    final nextMonth = survey.hMonth == 12 ? 1 : survey.hMonth + 1;
    final nextYear = survey.hMonth == 12 ? survey.hYear + 1 : survey.hYear;
    if (dar.hYear == nextYear && dar.hMonth == nextMonth && dar.hDay == 1) {
      return survey.hDay == 30 ? 1 : 0;
    }
    final prevMonth = dar.hMonth == 12 ? 1 : dar.hMonth + 1;
    final prevYear = dar.hMonth == 12 ? dar.hYear + 1 : dar.hYear;
    if (survey.hYear == prevYear &&
        survey.hMonth == prevMonth &&
        survey.hDay == 1) {
      return dar.hDay == 30 ? -1 : 0;
    }
    return 0;
  }

  /// Reconcile the active Dar correction against the freshest Survey
  /// table: clear it when the table has caught up (either the table now
  /// agrees with the anchored Dar value, or today's table row agrees with
  /// today's Dar value); otherwise recompute its delta from the fresh
  /// anchor row, so the displayed date keeps matching Dar when the table
  /// is revised after the correction was recorded (e.g. 8 -> 9 while Dar
  /// still says 7 must move the delta from -1 to -2, not keep showing 8).
  static void _reconcileCorrection(
    Map<String, dynamic> state,
    Map<String, EgyptianHijriDate> survey,
    EgyptianHijriDate? darToday,
    String todayKey,
  ) {
    final correction = DarCorrection.parse(state['darCorrection']);
    if (correction == null) return;
    final anchorSurvey = survey[correction.anchorCivil];
    final anchorAgrees =
        anchorSurvey != null &&
        HijriDay(
              anchorSurvey.hDay,
              anchorSurvey.hMonth,
              anchorSurvey.hYear,
            ) ==
            correction.dar;
    final todayAgrees =
        darToday != null &&
        survey[todayKey] != null &&
        survey[todayKey] == darToday;
    if (anchorAgrees || todayAgrees) {
      state.remove('darCorrection');
      EgyptianHijriCalendar.instance.clearDarCorrection();
      AppLogger.logEvent('EgyptianHijriSync', 'dar_correction_lapsed', {
        'civilDate': todayKey,
        'reason': anchorAgrees
            ? 'survey_agrees_with_anchor'
            : 'survey_agrees_today',
      });
      return;
    }
    if (anchorSurvey == null) return;
    final anchorDar = EgyptianHijriDate(
      hDay: correction.dar.day,
      hMonth: correction.dar.month,
      hYear: correction.dar.year,
    );
    final newDelta = _dayDelta(anchorSurvey, anchorDar);
    if (newDelta == correction.delta) return;
    final updated = DarCorrection(
      anchorCivil: correction.anchorCivil,
      dar: correction.dar,
      appliedAt: correction.appliedAt,
      delta: newDelta,
    );
    state['darCorrection'] = updated.toJson();
    EgyptianHijriCalendar.instance.applyDarCorrection(updated);
    AppLogger.logEvent('EgyptianHijriSync', 'dar_correction_recomputed', {
      'civilDate': todayKey,
      'anchorCivil': correction.anchorCivil,
      'oldDelta': correction.delta,
      'newDelta': newDelta,
    });
  }

  /// Cheap local check (no network): is the day-29 night check due right
  /// now? Returns true only when yesterday's effective Hijri day was 29,
  /// this Hijri month has not been checked yet, and it is past 00:30 Cairo
  /// time. Used by the facade's day-29 entry point so a not-due call
  /// returns immediately instead of doing network work.
  static Future<bool> isDay29CheckDue({DateTime? now}) async {
    final instant = now ?? DateTime.now();
    final today = cairoToday(instant);
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    final calendar = EgyptianHijriCalendar.instance;
    if (!calendar.isInitialized) {
      try {
        await calendar.initialize();
      } catch (_) {
        return false;
      }
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final state = _load(prefs);
    final yesterdayKey = EgyptianHijriCalendar.civilKey(yesterday);
    final yesterdaySurvey =
        calendar.surveyDates[yesterdayKey] ??
        EgyptianHijriCalendar.parseDates(state['survey'])[yesterdayKey];
    final yesterdayDar = calendar.lookup(yesterday);
    final yesterdayEffective = yesterdayDar ?? yesterdaySurvey;
    final yesterdayDay = yesterdayEffective == null
        ? null
        : HijriDay(
            yesterdayEffective.hDay,
            yesterdayEffective.hMonth,
            yesterdayEffective.hYear,
          );
    return Day29Check.isDue(
      cairoNow: _cairoNow(instant),
      yesterdayEffective: yesterdayDay,
      alreadyCheckedMonthKey: state['day29CheckedMonth'] as String?,
    );
  }

  /// Run the day-29 night check if it is due, otherwise return true
  /// immediately (nothing to do). Returns false only when the check was due
  /// and the month was not actually checked (API unreachable, no usable
  /// date) — the 01:30 retry and the next app open try again.
  static Future<bool> runDay29CheckIfDue({DateTime? now}) async {
    final instant = now ?? DateTime.now();
    final today = cairoToday(instant);
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    final calendar = EgyptianHijriCalendar.instance;
    if (!calendar.isInitialized) {
      try {
        await calendar.initialize();
      } catch (_) {
        return false;
      }
    }
    final yesterdayEffective =
        calendar.lookup(yesterday) ??
        calendar.surveyDates[EgyptianHijriCalendar.civilKey(yesterday)];
    if (yesterdayEffective == null || yesterdayEffective.hDay != 29) {
      return true;
    }
    final monthKey =
        '${yesterdayEffective.hYear}-${yesterdayEffective.hMonth}';
    if (!await isDay29CheckDue(now: now)) return true;
    await EgyptianHijriSync().refresh(trigger: 'day29_check');
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final state = _load(prefs);
    return state['day29CheckedMonth'] == monthKey;
  }

  static bool _due(dynamic stamp, DateTime now, Duration backoff) {
    final previous = DateTime.tryParse(stamp?.toString() ?? '');
    return previous == null ||
        now.toUtc().difference(previous.toUtc()) >= backoff;
  }

  static void _validateSpan(
    Map<String, EgyptianHijriDate> data,
    DateTime start,
    DateTime end,
  ) {
    final expected = <String>{};
    for (
      var d = start;
      d.isBefore(end);
      d = DateTime(d.year, d.month, d.day + 1)
    ) {
      expected.add(EgyptianHijriCalendar.civilKey(d));
    }
    if (data.length != expected.length ||
        !data.keys.toSet().containsAll(expected)) {
      throw const FormatException('Incomplete or wrong-year ESA calendar');
    }
  }

  static bool _hasCompleteYear(
    Map<String, EgyptianHijriDate> data,
    int year,
  ) {
    try {
      final yearPrefix = '$year-';
      final yearData = Map<String, EgyptianHijriDate>.fromEntries(
        data.entries.where((entry) => entry.key.startsWith(yearPrefix)),
      );
      _validateSpan(yearData, DateTime(year), DateTime(year + 1));
      return true;
    } catch (_) {
      return false;
    }
  }

  static EgyptianHijriDate? _cachedDar(Map<String, dynamic> state, String day) {
    try {
      if (state['darSuccessDay'] != day) return null;
      final uri = Uri.parse(state['lastDarSourceUrl'] as String);
      if (!['http', 'https'].contains(uri.scheme) ||
          !(uri.host == 'dar-alifta.org' ||
              uri.host.endsWith('.dar-alifta.org')) ||
          DateTime.tryParse(state['lastDarVerifiedAt'] as String) == null) {
        return null;
      }
      return EgyptianHijriCalendar.parseDates({
        day: state['lastDarValue'],
      })[day];
    } catch (_) {
      return null;
    }
  }

  static bool _sameDisagreement(
    dynamic record,
    String day,
    EgyptianHijriDate? survey,
    EgyptianHijriDate? dar,
  ) {
    if (record is! Map ||
        survey == null ||
        dar == null ||
        survey == dar ||
        record['civilDate'] != day) {
      return false;
    }
    try {
      return EgyptianHijriCalendar.parseDates({day: record['survey']})[day] ==
              survey &&
          EgyptianHijriCalendar.parseDates({day: record['dar']})[day] == dar;
    } catch (_) {
      return false;
    }
  }

  static void _observeDisagreement(
    Map<String, dynamic> state,
    String day,
    EgyptianHijriDate? survey,
    EgyptianHijriDate? dar,
    DateTime now, {
    required bool freshPair,
  }) {
    final previous = state['disagreement'];
    final same = _sameDisagreement(previous, day, survey, dar);
    if (!same) state.remove('disagreement');
    if (!freshPair || survey == null || dar == null || survey == dar) return;
    final first = same
        ? DateTime.tryParse(previous['firstSeenAt']?.toString() ?? '')
        : null;
    final last = same
        ? DateTime.tryParse(previous['lastSeenAt']?.toString() ?? '')
        : null;
    if (first == null ||
        last == null ||
        first.isAfter(now) ||
        last.isAfter(now) ||
        EgyptianHijriCalendar.civilKey(cairoToday(first)) != day) {
      state['disagreement'] = {
        'civilDate': day,
        'survey': survey.toJson(),
        'dar': dar.toJson(),
        'firstSeenAt': now.toIso8601String(),
        'lastSeenAt': now.toIso8601String(),
        'checks': 1,
      };
    } else if (now.difference(first) >= minConfirmationInterval &&
        now.difference(last) >= minConfirmationInterval) {
      state['disagreement'] = {
        ...Map<String, dynamic>.from(previous as Map),
        'lastSeenAt': now.toIso8601String(),
        'checks': 2,
      };
    }
  }

  Future<bool> refresh({
    bool force = false,
    String trigger = 'unspecified',
  }) async {
    if (_busy) {
      AppLogger.logEvent('EgyptianHijriSync', 'sync_skipped', {
        'trigger': trigger,
        'reason': 'another_sync_in_progress',
      });
      return false;
    }
    _busy = true;
    final startedAt = _clock().toUtc();
    final stopwatch = Stopwatch()..start();
    var outcome = 'exception';
    var completionReason = 'unexpected_termination';
    var civilDateKey = 'unknown';
    AppLogger.logEvent('EgyptianHijriSync', 'sync_started', {
      'trigger': trigger,
      'force': force,
      'startedAt': startedAt.toIso8601String(),
    });
    final calendar = EgyptianHijriCalendar.instance;
    try {
      final now = _clock().toUtc(), today = cairoToday(_clock());
      final key = EgyptianHijriCalendar.civilKey(today),
          stamp = now.toIso8601String();
      civilDateKey = key;
      final prefs = await _prefsFactory();
      await prefs.reload();
      if (!calendar.isInitialized) {
        try {
          await calendar.initialize();
        } catch (_) {
          /* A live source may still work. */
        }
      }
      final state = _load(prefs);
      // Another isolate may have recorded a Dar correction while this
      // instance was alive; pick it up before resolving anything.
      calendar.restoreDarState(state);
      final survey = <String, EgyptianHijriDate>{
        ...calendar.surveyDates,
        ...EgyptianHijriCalendar.parseDates(state['survey']),
      };
      calendar.restoreUserConfirmation(prefs);
      var dar = _cachedDar(state, key);
      var conflict = dar != null && survey[key] != null
          ? survey[key] != dar
          : state['conflictActive'] == true;
      var attempted = false;
      var freshDar = false, freshSurvey = false;
      var canPrompt = false;
      final errors = <String>[];

      PendingHijriConfirmation? pending() {
        // A Dar-vs-Survey disagreement never prompts anymore: Dar Al-Ifta
        // decides automatically (see the correction below). Only a manual
        // user confirmation whose recheck is due can prompt.
        if (!canPrompt) return null;
        final user = calendar.userConfirmation;
        final manual = user?.lookup(today);
        final baseline = manual ?? survey[key] ?? dar;
        if (baseline == null) return null;
        final recheck = user?.recheckDue(today) ?? false;
        if (manual == null || !recheck) return null;
        return PendingHijriConfirmation(
          civilDate: today,
          displayedDate: baseline,
          surveyDate: survey[key],
          darDate: dar,
          reason: 'manual_recheck',
        );
      }

      String status() {
        final manual = calendar.userConfirmation?.lookup(today);
        if (pending() != null) {
          return 'بلغ تأكيدك يوم ٢٩؛ نراجع المصدرين مجددًا دون طلب تعديل بسبب قراءة واحدة.';
        }
        if (manual != null) {
          return calendar.userConfirmation!.recheckDue(today)
              ? 'بلغ تأكيدك يوم ٢٩؛ نراجع المصدرين مجددًا دون طلب تعديل بسبب قراءة واحدة.'
              : 'نعمل بتأكيدك للتاريخ حتى يوم ٢٩؛ اختلاف المصدرين لا يغيّره تلقائيًا.';
        }
        if (dar != null && survey[key] == dar) {
          return 'تاريخ اليوم من دار الإفتاء ومطابق لجدول المساحة.';
        }
        if (dar != null && survey[key] != null && survey[key] != dar) {
          return 'تاريخ اليوم من دار الإفتاء؛ جدول المساحة متأخر وسيُصحَّح عند تحديثه.';
        }
        if (dar != null) {
          return 'تاريخ اليوم من دار الإفتاء؛ لا يوجد صف مساحة لهذا اليوم.';
        }
        if (survey[key] != null) {
          return 'تعذّر الوصول لدار الإفتاء اليوم؛ نعرض جدول المساحة كاحتياطي.';
        }
        return 'لا يوجد تاريخ رسمي متاح لهذا اليوم؛ تحقق من الاتصال وحاول مجددًا.';
      }

      void publish() => calendar.replaceSnapshot(
        survey,
        pending: pending(),
        status: status(),
        error: errors.isNotEmpty
            ? errors.join('; ')
            : (attempted
                  ? null
                  : (state['lastError'] is String
                        ? state['lastError'] as String
                        : null)),
      );
      Future<void> save() async {
        state['survey'] = {
          for (final e in survey.entries) e.key: e.value.toJson(),
        };
        state['conflictActive'] = conflict;
        if (attempted) {
          state['lastError'] = errors.isEmpty ? null : errors.join('; ');
        }
        if (!await prefs.setString(stateKey, jsonEncode(state))) {
          throw StateError('Could not save calendar observation state');
        }
      }

      publish(); // Restore the user's decision / due review before any network wait.
      // Day-29 night check: yesterday was Hijri day 29, so the API now
      // tells us whether today is day 30 or day 1 of the next month.
      final yesterday = DateTime(today.year, today.month, today.day - 1);
      final yesterdayKey = EgyptianHijriCalendar.civilKey(yesterday);
      final yesterdayEffective =
          calendar.lookup(yesterday) ?? survey[yesterdayKey];
      final yesterdayDay = yesterdayEffective == null
          ? null
          : HijriDay(
              yesterdayEffective.hDay,
              yesterdayEffective.hMonth,
              yesterdayEffective.hYear,
            );
      final isDay29Morning = Day29Check.isDue(
        cairoNow: _cairoNow(_clock()),
        yesterdayEffective: yesterdayDay,
        alreadyCheckedMonthKey: state['day29CheckedMonth'] as String?,
      );
      // Daily Dar refresh: one attempt per civil day (retry after an hour
      // within the day when it failed). The day-29 check bypasses the
      // hourly backoff (at most once per 30 minutes) because the month
      // boundary must be decided tonight.
      final darDue =
          force ||
          (dar == null &&
              _due(state['darAttempt'], now, const Duration(hours: 1))) ||
          (isDay29Morning &&
              _due(
                state['day29CheckAttempt'],
                now,
                const Duration(minutes: 30),
              ));
      if (darDue) {
        attempted = true;
        state['darAttempt'] = stamp;
        if (isDay29Morning) state['day29CheckAttempt'] = stamp;
        final sourceStartedAt = _clock().toUtc();
        final sourceStopwatch = Stopwatch()..start();
        AppLogger.logEvent('EgyptianHijriSync', 'source_fetch_started', {
          'source': 'dar_alifta',
          'trigger': trigger,
          'civilDate': key,
          'reason': force ? 'manual_force' : 'missing_or_conflicting_value',
          'startedAt': sourceStartedAt.toIso8601String(),
        });
        try {
          final snap = await sources.fetchDarIfta(today);
          if (EgyptianHijriCalendar.civilKey(snap.civilDate) != key) {
            throw const FormatException('Stale Dar Ifta snapshot');
          }
          final candidate = EgyptianHijriCalendar.parseDates({
            key: snap.hijri.toJson(),
          })[key]!;
          state['darSuccessDay'] = key;
          state['lastDarValue'] = candidate.toJson();
          state['lastDarSourceUrl'] = snap.sourceUrl;
          state['lastDarVerifiedAt'] = stamp;
          dar = _cachedDar(state, key);
          if (dar == null) {
            throw const FormatException(
              'Invalid Dar Ifta observation provenance',
            );
          }
          freshDar = true;
          conflict = survey[key] != null && survey[key] != dar;
          // Null was already rejected above; keep a non-null alias because
          // `dar` is captured by the pending()/status() closures.
          final darValue = dar;
          calendar.setDarToday(today, darValue);
          if (conflict) {
            // Dar Al-Ifta decides: record the correction and show Dar's
            // date. The Survey table stays the backup; the correction
            // lapses when the table catches up (see _reconcileCorrection).
            final correction = DarCorrection(
              anchorCivil: key,
              dar: HijriDay(darValue.hDay, darValue.hMonth, darValue.hYear),
              appliedAt: stamp,
              delta: _dayDelta(survey[key]!, darValue),
            );
            state['darCorrection'] = correction.toJson();
            calendar.applyDarCorrection(correction);
            AppLogger.logEvent('EgyptianHijriSync', 'dar_correction_applied', {
              'civilDate': key,
              'surveyDate': survey[key]!.toJson(),
              'darDate': darValue.toJson(),
              'delta': correction.delta,
            });
          } else {
            _reconcileCorrection(state, survey, darValue, key);
          }
          if (isDay29Morning && yesterdayDay != null) {
            state['day29CheckedMonth'] = Day29Check.monthKey(yesterdayDay);
            state['day29Check'] = {
              'hijriMonth': Day29Check.monthKey(yesterdayDay),
              'civilDate': key,
              'resultDay': darValue.hDay,
              'resultMonth': darValue.hMonth,
              'resultYear': darValue.hYear,
              'source': 'dar_alifta',
              'at': stamp,
            };
            // Home day-29 banner contract: the check for today is done.
            try {
              await prefs.setString('local_hijri_confirmed_date', key);
            } catch (_) {}
          }
          AppLogger.logEvent('EgyptianHijriSync', 'source_fetch_finished', {
            'source': 'dar_alifta',
            'outcome': 'success',
            'civilDate': key,
            'finishedAt': _clock().toUtc().toIso8601String(),
            'durationMs': sourceStopwatch.elapsedMilliseconds,
          });
        } catch (error) {
          errors.add('Dar Ifta: $error');
          AppLogger.logEvent('EgyptianHijriSync', 'source_fetch_failed', {
            'source': 'dar_alifta',
            'trigger': trigger,
            'civilDate': key,
            'reason': 'exception_${error.runtimeType}',
            'retryAfter': _clock()
                .toUtc()
                .add(const Duration(hours: 1))
                .toIso8601String(),
            'finishedAt': _clock().toUtc().toIso8601String(),
            'durationMs': sourceStopwatch.elapsedMilliseconds,
          });
        }
        // Do not open a new dialog before ESA has also had a chance to catch up.
        await save();
      }

      final annualDue =
          force ||
          state['annualYear'] != today.year ||
          state['annualSuccess'] == null ||
          !_hasCompleteYear(survey, today.year);
      var downloadedToday = false;
      if (annualDue &&
          (force ||
              _due(state['annualAttempt'], now, const Duration(days: 1)))) {
        attempted = true;
        state['annualAttempt'] = stamp;
        final sourceStartedAt = _clock().toUtc();
        final sourceStopwatch = Stopwatch()..start();
        AppLogger.logEvent('EgyptianHijriSync', 'source_fetch_started', {
          'source': 'survey_authority_annual_calendar',
          'trigger': trigger,
          'year': today.year,
          'reason': force ? 'manual_force' : 'annual_calendar_due',
          'startedAt': sourceStartedAt.toIso8601String(),
        });
        try {
          final data = EgyptianHijriCalendar.parseDates(
            await sources.fetchSurveyYear(today.year),
          );
          _validateSpan(data, DateTime(today.year), DateTime(today.year + 1));
          survey.addAll(data);
          state['annualYear'] = today.year;
          state['annualSuccess'] = stamp;
          state['surveySuccessDay'] = key;
          downloadedToday = true;
          freshSurvey = true;
          if (dar != null) conflict = survey[key] != dar;
          _reconcileCorrection(state, survey, dar, key);
          AppLogger.logEvent('EgyptianHijriSync', 'source_fetch_finished', {
            'source': 'survey_authority_annual_calendar',
            'trigger': trigger,
            'outcome': 'success',
            'daysReceived': data.length,
            'finishedAt': _clock().toUtc().toIso8601String(),
            'durationMs': sourceStopwatch.elapsedMilliseconds,
          });
        } catch (error) {
          errors.add('ESA year: $error');
          AppLogger.logEvent('EgyptianHijriSync', 'source_fetch_failed', {
            'source': 'survey_authority_annual_calendar',
            'trigger': trigger,
            'year': today.year,
            'reason': 'exception_${error.runtimeType}',
            'retryAfter': _clock()
                .toUtc()
                .add(const Duration(days: 1))
                .toIso8601String(),
            'finishedAt': _clock().toUtc().toIso8601String(),
            'durationMs': sourceStopwatch.elapsedMilliseconds,
          });
        }
      }
      final effective = calendar.lookup(today);
      final boundary =
          effective == null ||
          effective.hDay >= 29 ||
          effective.hDay <= 3 ||
          (survey[key]?.hDay ?? 0) >= 29 ||
          (survey[key]?.hDay ?? 0) <= 3 ||
          (calendar.userConfirmation?.recheckDue(today) ?? false);
      if (!downloadedToday &&
          (force || conflict || boundary) &&
          (force ||
              (conflict || state['surveySuccessDay'] != key) &&
                  _due(
                    state['surveyAttempt'],
                    now,
                    const Duration(hours: 1),
                  ))) {
        attempted = true;
        state['surveyAttempt'] = stamp;
        final sourceStartedAt = _clock().toUtc();
        final sourceStopwatch = Stopwatch()..start();
        AppLogger.logEvent('EgyptianHijriSync', 'source_fetch_started', {
          'source': 'survey_authority_month_calendar',
          'trigger': trigger,
          'year': today.year,
          'month': today.month,
          'reason': force
              ? 'manual_force'
              : conflict
              ? 'sources_disagree'
              : 'boundary_review',
          'startedAt': sourceStartedAt.toIso8601String(),
        });
        try {
          final data = EgyptianHijriCalendar.parseDates(
            await sources.fetchSurveyMonth(today.month, today.year),
          );
          _validateSpan(
            data,
            DateTime(today.year, today.month),
            DateTime(today.year, today.month + 1),
          );
          survey.addAll(data);
          state['surveySuccessDay'] = key;
          freshSurvey = true;
          if (dar != null) conflict = survey[key] != dar;
          _reconcileCorrection(state, survey, dar, key);
          AppLogger.logEvent('EgyptianHijriSync', 'source_fetch_finished', {
            'source': 'survey_authority_month_calendar',
            'trigger': trigger,
            'outcome': 'success',
            'daysReceived': data.length,
            'finishedAt': _clock().toUtc().toIso8601String(),
            'durationMs': sourceStopwatch.elapsedMilliseconds,
          });
        } catch (error) {
          errors.add('ESA month: $error');
          AppLogger.logEvent('EgyptianHijriSync', 'source_fetch_failed', {
            'source': 'survey_authority_month_calendar',
            'trigger': trigger,
            'year': today.year,
            'month': today.month,
            'reason': 'exception_${error.runtimeType}',
            'retryAfter': _clock()
                .toUtc()
                .add(const Duration(hours: 1))
                .toIso8601String(),
            'finishedAt': _clock().toUtc().toIso8601String(),
            'durationMs': sourceStopwatch.elapsedMilliseconds,
          });
        }
      }
      _observeDisagreement(
        state,
        key,
        survey[key],
        dar,
        now,
        freshPair: freshDar && freshSurvey,
      );
      // A disagreement is only a diagnostic record now: Dar decides, the
      // user is never asked to arbitrate between the two sources.
      canPrompt = calendar.userConfirmation?.recheckDue(today) ?? false;
      state['lastAttempt'] = attempted ? stamp : state['lastAttempt'];
      publish();
      await save();
      outcome = errors.isEmpty
          ? (attempted ? 'success' : 'skipped')
          : (attempted ? 'partial_failure' : 'failure');
      completionReason = errors.isEmpty
          ? (attempted ? 'source_checks_completed' : 'no_source_due')
          : 'source_errors_${errors.length}';
      final resolvedToday = calendar.lookup(today);
      AppLogger.logEvent('EgyptianHijriSync', 'sync_decision', {
        'civilDate': key,
        'outcome': outcome,
        'reason': completionReason,
        'selectedSource': switch (calendar.lookupSource(today)) {
          'user_confirmation' => 'user_confirmation',
          'dar_alifta' => 'dar_alifta',
          'dar_alifta_correction' => 'dar_alifta_correction',
          'survey_authority' => 'survey_authority_annual_calendar',
          _ => 'unavailable',
        },
        if (resolvedToday != null) 'selectedDate': resolvedToday.toJson(),
        'attemptedSources': attempted,
        'darAvailable': dar != null,
        'surveyAvailable': survey[key] != null,
        'sourcesDisagree': conflict,
        'darCorrectionActive': calendar.darCorrection != null,
        'errorCount': errors.length,
        'confirmationPending': pending() != null,
      });
      // Success means "the app has a usable date for today" — the Survey
      // backup counts when the API is unreachable (its normal state).
      return resolvedToday != null;
    } catch (error) {
      outcome = 'failed';
      completionReason = 'exception_${error.runtimeType}';
      AppLogger.logEvent('EgyptianHijriSync', 'sync_error', {
        'civilDate': civilDateKey,
        'reason': completionReason,
      });
      calendar.replaceSnapshot(
        calendar.surveyDates,
        pending: calendar.pendingConfirmation,
        status: 'تعذر إكمال المراجعة؛ يبقى تأكيدك أو آخر جدول مساحة متاح.',
        error: error.toString(),
      );
      return false;
    } finally {
      _busy = false;
      AppLogger.logEvent('EgyptianHijriSync', 'sync_finished', {
        'trigger': trigger,
        'civilDate': civilDateKey,
        'outcome': outcome,
        'reason': completionReason,
        'startedAt': startedAt.toIso8601String(),
        'finishedAt': _clock().toUtc().toIso8601String(),
        'durationMs': stopwatch.elapsedMilliseconds,
      });
    }
  }

  /// Independent storage avoids a background observation overwriting a choice
  /// while the annual download is still running. Never requires the network.
  Future<void> confirmDate({
    required DateTime civilDate,
    required EgyptianHijriDate displayedDate,
    required int adjustment,
  }) async {
    final calendar = EgyptianHijriCalendar.instance;
    if (EgyptianHijriCalendar.civilKey(civilDate) !=
        EgyptianHijriCalendar.civilKey(cairoToday(_clock()))) {
      throw StateError('تغير اليوم؛ أعد فتح تأكيد التاريخ.');
    }
    final current =
        calendar.pendingConfirmation?.displayedDate ??
        calendar.lookup(civilDate);
    if (current != displayedDate) {
      throw StateError('تغيرت بيانات التاريخ؛ أعد فتح التأكيد.');
    }
    final chosen = calendar.choiceForAdjustment(
      civilDate,
      displayedDate,
      adjustment,
    );
    if (chosen == null) {
      throw StateError(
        'لا تتوفر بيانات موثقة لحد الشهر المطلوب؛ لا نحسبه افتراضيًا.',
      );
    }
    final confirmation = EgyptianHijriUserConfirmation(
      anchorDate: DateTime(civilDate.year, civilDate.month, civilDate.day),
      hijri: chosen,
      confirmedAt: _clock().toUtc().toIso8601String(),
    );
    final prefs = await _prefsFactory();
    if (!await prefs.setString(
      egyptianHijriConfirmationKey,
      jsonEncode(confirmation.toJson()),
    )) {
      throw StateError('تعذر حفظ تأكيد التاريخ.');
    }
    await prefs.remove(egyptianHijriDeferredKey);
    calendar.applyUserConfirmation(confirmation);
  }

  Future<void> deferConfirmation() async {
    final calendar = EgyptianHijriCalendar.instance,
        pending = EgyptianHijriCalendar.instance.pendingConfirmation;
    if (pending == null) return;
    final day = EgyptianHijriCalendar.civilKey(pending.civilDate),
        prefs = await _prefsFactory();
    if (!await prefs.setString(egyptianHijriDeferredKey, day)) {
      throw StateError('تعذر حفظ التأجيل.');
    }
    calendar.deferConfirmation(day);
  }

  void close() => sources.close();
}
