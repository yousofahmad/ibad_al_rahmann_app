import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'egyptian_hijri_calendar.dart';
import 'egyptian_hijri_sources.dart';

import 'package:ibad_al_rahmann/services/app_logger.dart';

/// Dar Al-Ifta issues the crescent sighting, so for the Egyptian system a
/// fresh Dar value for the civil day is authoritative: when it differs from
/// the precomputed Survey row, the displayed date follows Dar (Yousef,
/// Dec 9 2026). The Survey table is the backup when Dar is unavailable.
/// Only an explicit user confirmation outranks Dar, until day 29.
///
/// Result of one fixed night-update run (00:30, retry 01:30): whether the
/// 01:30 retry is still needed. [needsRetry] is true when no fresh Dar
/// Al-Ifta value exists for the new civil day or no Survey Authority row
/// exists for it.
class NightUpdateOutcome {
  const NightUpdateOutcome({
    required this.civilDate,
    required this.darFresh,
    required this.surveyAvailable,
    required this.refreshOk,
  });

  /// Civil day (yyyy-MM-dd, Cairo) the run refreshed.
  final String civilDate;

  /// A Dar Al-Ifta value verified for [civilDate] is stored.
  final bool darFresh;

  /// A Survey Authority row exists for [civilDate].
  final bool surveyAvailable;

  /// The underlying refresh reported no source errors.
  final bool refreshOk;

  bool get needsRetry => !darFresh || !surveyAvailable;
}

class EgyptianHijriSync {
  static const stateKey = egyptianHijriStateKey;
  // An observation gap, not a claim about either site's update schedule.
  static const minConfirmationInterval = Duration(hours: 1);
  // Dar Al-Ifta is fetched EVERY civil day (not only near day 29): a
  // missing/conflicting value retries after 15 minutes (a night timeout
  // must not suppress Dar for the whole morning), and a value verified
  // more than 6 hours ago is re-verified the same day.
  static const darRetryBackoff = Duration(minutes: 15);
  static const darReverifyInterval = Duration(hours: 6);
  static final instance = EgyptianHijriSync();
  final EgyptianHijriSources sources;
  final Future<SharedPreferences> Function() _prefsFactory;
  final DateTime Function() _clock;

  /// Wired by the runner (foreground + background entry points) to post
  /// the "needs internet to update the new-year ESA table" notice.
  /// Anti-spam gating lives here, not in the callback: at most once per
  /// target year, then at most once every [esaInternetNoticeInterval]
  /// while the table is still missing.
  Future<void> Function(int targetYear)? esaInternetNotice;
  static const esaInternetNoticeInterval = Duration(days: 7);

  /// Wired by the runner to warn the user when the Hijri month is ending
  /// (day 29/30, or the day after a day-29) and today's Dar Al-Ifta value
  /// could not be verified, so day 30 vs the new month is unconfirmed.
  /// Anti-spam gating lives here: at most once per civil day.
  Future<void> Function(String civilDate, int? hijriDay)? monthEndFailureNotice;

  /// A Dar value identical to yesterday's Hijri date has not been updated
  /// for the new civil day: the Hijri date advances every civil day, so an
  /// unchanged value is stale however fresh its HTTP response looks. It
  /// must never be stored as today's value or override the Survey row.
  static bool isDarValueUnchanged(
    EgyptianHijriDate candidate,
    EgyptianHijriDate? yesterday,
  ) => yesterday != null && candidate == yesterday;

  /// Month-end risk: today (or yesterday, when today is unresolved) is
  /// day 29/30, so a failed update leaves the month boundary unconfirmed.
  static bool isMonthEndRisk({
    EgyptianHijriDate? today,
    EgyptianHijriDate? yesterday,
  }) => (today?.hDay ?? 0) >= 29 || (yesterday?.hDay ?? 0) >= 29;
  bool _busy = false;
  static bool _zonesReady = false;
  EgyptianHijriSync({
    EgyptianHijriSources? sources,
    Future<SharedPreferences> Function()? prefsFactory,
    DateTime Function()? clock,
    this.esaInternetNotice,
    this.monthEndFailureNotice,
  }) : sources = sources ?? EgyptianHijriSources(),
       _prefsFactory = prefsFactory ?? SharedPreferences.getInstance,
       _clock = clock ?? DateTime.now;

  /// True when [error] looks like "no internet" rather than a broken
  /// payload or an unpublished table. Type-name/message based so this
  /// file needs no dart:io import.
  static bool isOfflineError(Object error) {
    const offlineTypes = {
      'SocketException',
      'ClientException',
      'TimeoutException',
      'HandshakeException',
    };
    if (offlineTypes.contains(error.runtimeType.toString())) return true;
    final text = error.toString().toLowerCase();
    return text.contains('failed host lookup') ||
        text.contains('network is unreachable') ||
        text.contains('connection refused') ||
        text.contains('connection reset') ||
        text.contains('connection timed out') ||
        text.contains('no address associated with hostname');
  }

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
        AppLogger.logEvent('EgyptianHijriSync', 'persisted_state_rejected', {
          'reason': 'schema_mismatch',
        });
      }
    } catch (e, stack) {
      /* Retain the bundle when persisted data is malformed. */
      AppLogger.logFailure(
        'EgyptianHijriSync',
        'persisted_state_rejected',
        e,
        stack,
        {'reason': 'malformed'},
      );
    }
    return {'schemaVersion': 2, 'survey': <String, dynamic>{}};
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

  static bool _hasCompleteYear(Map<String, EgyptianHijriDate> data, int year) {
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
        AppLogger.logEvent('EgyptianHijriSync', 'cached_dar_rejected', {
          'reason': 'bad_provenance',
        });
        return null;
      }
      return EgyptianHijriCalendar.parseDates({
        day: state['lastDarValue'],
      })[day];
    } catch (e, stack) {
      AppLogger.logFailure(
        'EgyptianHijriSync',
        'cached_dar_rejected',
        e,
        stack,
        {'reason': 'bad_value'},
      );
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

  static bool _confirmedDisagreement(
    dynamic record,
    String day,
    EgyptianHijriDate? survey,
    EgyptianHijriDate? dar,
    DateTime now,
  ) {
    if (!_sameDisagreement(record, day, survey, dar) || record['checks'] != 2) {
      return false;
    }
    final first = DateTime.tryParse(record['firstSeenAt']?.toString() ?? '');
    final last = DateTime.tryParse(record['lastSeenAt']?.toString() ?? '');
    return first != null &&
        last != null &&
        !last.isAfter(now) &&
        last.difference(first) >= minConfirmationInterval &&
        EgyptianHijriCalendar.civilKey(cairoToday(first)) == day &&
        EgyptianHijriCalendar.civilKey(cairoToday(last)) == day;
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

  /// Refreshes both sources for the current Cairo day. [force] re-runs
  /// every fetch unconditionally; [nightUpdate] is the fixed 00:30/01:30
  /// run: it bypasses only the 1h/1d backoffs (so a 23:45 app open cannot
  /// suppress the new-day fetch) while the annual fetch still only runs
  /// when the year is actually incomplete.
  Future<bool> refresh({
    bool force = false,
    bool nightUpdate = false,
    bool patient = false,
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
    sources.patient = patient;
    AppLogger.logEvent('EgyptianHijriSync', 'sync_started', {
      'trigger': trigger,
      'force': force,
      'patient': patient,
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
      final survey = <String, EgyptianHijriDate>{
        ...calendar.surveyDates,
        ...EgyptianHijriCalendar.parseDates(state['survey']),
      };
      calendar.restoreUserConfirmation(prefs);
      // Yesterday's Hijri date (Survey row, else yesterday's verified Dar
      // value): the reference that exposes a not-yet-updated Dar value.
      final yesterdayKey = EgyptianHijriCalendar.civilKey(
        DateTime(today.year, today.month, today.day - 1),
      );
      final yesterdayHijri =
          survey[yesterdayKey] ??
          (state['darSuccessDay'] == yesterdayKey
              ? EgyptianHijriCalendar.parseDates({
                  yesterdayKey: state['lastDarValue'],
                })[yesterdayKey]
              : null);
      var dar = _cachedDar(state, key);
      if (dar != null && isDarValueUnchanged(dar, yesterdayHijri)) {
        // Stored earlier today before this guard existed (or by another
        // path): an unchanged value is not today's date. Drop it so the
        // Survey row shows and the hourly retry keeps checking Dar.
        AppLogger.logEvent('EgyptianHijriSync', 'dar_unchanged_not_updated', {
          'source': 'dar_alifta',
          'trigger': trigger,
          'civilDate': key,
          'reason': 'cached_value_equals_yesterday',
          'retryAfter': now.add(const Duration(hours: 1)).toIso8601String(),
        });
        dar = null;
        state.remove('darSuccessDay');
      }
      var conflict = dar != null && survey[key] != null
          ? survey[key] != dar
          : state['conflictActive'] == true;
      var attempted = false;
      var freshDar = false, freshSurvey = false;
      var canPrompt = false;
      final errors = <String>[];

      PendingHijriConfirmation? pending() {
        if (!canPrompt) return null;
        final user = calendar.userConfirmation;
        final manual = user?.lookup(today);
        final baseline = manual ?? survey[key] ?? dar;
        if (baseline == null) return null;
        final recheck = user?.recheckDue(today) ?? false;
        if (manual != null && !recheck) return null;
        // Dar Al-Ifta already wins a source disagreement (Yousef, Dec 9
        // 2026), so a prompt is only ever raised to re-check a manual
        // confirmation at day 29 — never to ask which source is right.
        if (!recheck) return null;
        if (!_confirmedDisagreement(
          state['disagreement'],
          key,
          survey[key],
          dar,
          now,
        )) {
          return null;
        }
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
          return 'استمر اختلاف المصدرين بعد إعادة التحقق؛ نحتاج تأكيدك للتاريخ.';
        }
        if (manual != null) {
          return calendar.userConfirmation!.recheckDue(today)
              ? 'بلغ تأكيدك يوم ٢٩؛ نراجع المصدرين مجددًا دون طلب تعديل بسبب قراءة واحدة.'
              : 'نعمل بتأكيدك للتاريخ حتى يوم ٢٩؛ اختلاف المصدرين لا يغيّره تلقائيًا.';
        }
        if (dar != null && survey[key] == dar) {
          return 'تاريخ المساحة مطابق لآخر قراءة اليوم من دار الإفتاء.';
        }
        if (dar != null && survey[key] != null && survey[key] != dar) {
          return 'تاريخ دار الإفتاء هو المعتمد؛ جدول المساحة يختلف عنه اليوم.';
        }
        return 'جدول المساحة محفوظ؛ لم تكتمل مراجعة المصدر الآخر لهذا اليوم.';
      }

      // Dar wins whenever a value for today exists — even when it equals
      // the Survey row (selectedSource must say dar_alifta, not survey;
      // log 2026-12-23: darAvailable=true yet selectedSource=survey).
      // Survey is fallback only when no Dar value exists for today.
      var darOverrides = <String, EgyptianHijriDate>{if (dar != null) key: dar};
      void publish() => calendar.replaceSnapshot(
        survey,
        pending: pending(),
        status: status(),
        darOverrides: darOverrides,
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
      final darVerifiedAt = DateTime.tryParse(
        state['lastDarVerifiedAt']?.toString() ?? '',
      );
      final darStale =
          dar == null ||
          conflict ||
          darVerifiedAt == null ||
          now.difference(darVerifiedAt.toUtc()) >= darReverifyInterval;
      if (force ||
          nightUpdate ||
          darStale && _due(state['darAttempt'], now, darRetryBackoff)) {
        attempted = true;
        state['darAttempt'] = stamp;
        final sourceStartedAt = _clock().toUtc();
        final sourceStopwatch = Stopwatch()..start();
        AppLogger.logEvent('EgyptianHijriSync', 'source_fetch_started', {
          'source': 'dar_alifta',
          'trigger': trigger,
          'civilDate': key,
          'reason': force
              ? 'manual_force'
              : nightUpdate
              ? 'night_update_daily'
              : dar == null
              ? 'missing_today_value'
              : conflict
              ? 'sources_disagree'
              : 'daily_reverify_stale',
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
          if (isDarValueUnchanged(candidate, yesterdayHijri)) {
            // Dar has not rolled over to the new civil day yet (daily
            // 00:00-01:00 check): keep the Survey row, retry hourly.
            AppLogger.logEvent(
              'EgyptianHijriSync',
              'dar_unchanged_not_updated',
              {
                'source': 'dar_alifta',
                'trigger': trigger,
                'civilDate': key,
                'reason': 'fetched_value_equals_yesterday',
                'retryAfter': _clock()
                    .toUtc()
                    .add(const Duration(hours: 1))
                    .toIso8601String(),
              },
            );
            throw const FormatException(
              'Dar Ifta value unchanged from yesterday; not updated yet',
            );
          }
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
            'error': error.toString(),
            'retryAfter': _clock()
                .toUtc()
                .add(darRetryBackoff)
                .toIso8601String(),
            'finishedAt': _clock().toUtc().toIso8601String(),
            'durationMs': sourceStopwatch.elapsedMilliseconds,
          });
        }
        // Do not open a new dialog before ESA has also had a chance to catch up.
        await save();
      }

      // Annual ESA table: the current year when incomplete, and from
      // Dec 1 the NEXT year too, retried until ESA publishes it (the
      // form has no year selector, so December probes return the old
      // year until the switch). One failed/not-yet-published attempt
      // must not block the whole day (2026-12-30 log: a single early
      // attempt left esaAnnualCachedYears=[2026] and every later
      // open skipped already_attempted_today while ESA already
      // served 2027): retry after an hour in the last December days
      // (and on manual/night runs), otherwise once per Cairo day. A
      // legacy day-marker with no attempt timestamp/outcome is due
      // immediately so an updated build recovers the same day.
      // A not-yet-published
      // table is logged, never an error; Dar Al-Ifta still wins daily
      // and the calculated fallback covers a missing table meanwhile.
      // Fetched years merge into [survey] and persist in the state
      // cache, so January starts with the table already on device.
      final annualTargets = <int>[
        // Never force-fetch a complete current year: once ESA has
        // switched to next year's table that fetch can only throw
        // not-published (served year is newer) and pollute the run.
        // A complete year (bundled or cached) is NEVER a target on a
        // state marker alone: Dec 31 2026 the bundled 2026+2027 table
        // was complete yet a missing annualYear marker re-fetched
        // 2026 at night, ESA already served 2027, and the offline
        // notice woke the user at 3am for a table already on device.
        if (!_hasCompleteYear(survey, today.year) ||
            (force &&
                !(today.month == 12 &&
                    !_hasCompleteYear(survey, today.year + 1))))
          today.year,
        if (today.month == 12 && !_hasCompleteYear(survey, today.year + 1))
          today.year + 1,
      ];
      var downloadedToday = false;
      for (final targetYear in annualTargets) {
        final isNextYear = targetYear > today.year;
        final attemptDayKey = isNextYear
            ? 'nextYearAnnualAttemptDay'
            : 'annualAttemptDay';
        final attemptAtKey = isNextYear
            ? 'nextYearAnnualAttemptAt'
            : 'annualAttemptAt';
        final lastAttemptAt = DateTime.tryParse(
          state[attemptAtKey]?.toString() ?? '',
        );
        final retryInterval = today.month == 12 && today.day >= 28
            ? const Duration(hours: 1)
            : const Duration(days: 1);
        // App start loads a missing/stale table immediately (Yousef,
        // Dec 30 2026): a failed attempt earlier today (e.g. offline in
        // the morning) must not block the reopened app until tomorrow.
        // Targets above are already only incomplete years, so a complete
        // table is never re-fetched on app start.
        final attemptDue =
            force ||
            nightUpdate ||
            trigger == 'app_start' ||
            lastAttemptAt == null ||
            now.difference(lastAttemptAt.toUtc()) >= retryInterval;
        if (!attemptDue) {
          AppLogger.logEvent('EgyptianHijriSync', 'esa_annual_skipped', {
            'source': 'survey_authority_annual_calendar',
            'trigger': trigger,
            'year': targetYear,
            'reason': 'already_attempted_today',
            'civilDate': key,
            'lastAttemptAt': lastAttemptAt.toIso8601String(),
            'retryAfter': lastAttemptAt
                .toUtc()
                .add(retryInterval)
                .toIso8601String(),
          });
          continue;
        }
        attempted = true;
        state[attemptDayKey] = key;
        state[attemptAtKey] = stamp;
        state['annualAttempt'] = stamp;
        final sourceStartedAt = _clock().toUtc();
        final sourceStopwatch = Stopwatch()..start();
        AppLogger.logEvent('EgyptianHijriSync', 'source_fetch_started', {
          'source': 'survey_authority_annual_calendar',
          'trigger': trigger,
          'year': targetYear,
          'reason': force
              ? 'manual_force'
              : trigger == 'app_start'
              ? 'app_start_missing_or_stale_table'
              : isNextYear
              ? 'december_next_year_prefetch'
              : 'annual_calendar_due',
          'startedAt': sourceStartedAt.toIso8601String(),
        });
        try {
          final data = EgyptianHijriCalendar.parseDates(
            await sources.fetchSurveyYear(targetYear),
          );
          _validateSpan(data, DateTime(targetYear), DateTime(targetYear + 1));
          survey.addAll(data);
          if (!isNextYear) {
            state['annualYear'] = targetYear;
            state['annualSuccess'] = stamp;
          } else {
            state['nextYearAnnualYear'] = targetYear;
            state['nextYearAnnualSuccess'] = stamp;
            state.remove('esaInternetNoticeYear');
            state.remove('esaInternetNoticeAt');
          }
          state['surveySuccessDay'] = key;
          downloadedToday = true;
          freshSurvey = true;
          if (dar != null) conflict = survey[key] != dar;
          AppLogger.logEvent('EgyptianHijriSync', 'source_fetch_finished', {
            'source': 'survey_authority_annual_calendar',
            'trigger': trigger,
            'outcome': 'success',
            'year': targetYear,
            'daysReceived': data.length,
            'cached': true,
            'finishedAt': _clock().toUtc().toIso8601String(),
            'durationMs': sourceStopwatch.elapsedMilliseconds,
          });
        } on EsaTableNotPublishedException catch (error) {
          AppLogger.logEvent('EgyptianHijriSync', 'esa_table_not_published', {
            'source': 'survey_authority_annual_calendar',
            'trigger': trigger,
            'year': targetYear,
            'servedYear': error.servedYear,
            'reason': 'not_published_yet_retry_tomorrow',
            'fallback': 'dar_alifta_daily_or_calculated',
            'finishedAt': _clock().toUtc().toIso8601String(),
            'durationMs': sourceStopwatch.elapsedMilliseconds,
          });
        } catch (error) {
          errors.add('ESA year $targetYear: $error');
          final offline = isOfflineError(error);
          AppLogger.logEvent('EgyptianHijriSync', 'source_fetch_failed', {
            'source': 'survey_authority_annual_calendar',
            'trigger': trigger,
            'year': targetYear,
            'reason': 'exception_${error.runtimeType}',
            'error': error.toString(),
            'offline': offline,
            'fallback': 'dar_alifta_daily_or_calculated',
            'retryAfter': _clock()
                .toUtc()
                .add(
                  today.month == 12 && today.day >= 28
                      ? const Duration(hours: 1)
                      : const Duration(days: 1),
                )
                .toIso8601String(),
            'finishedAt': _clock().toUtc().toIso8601String(),
            'durationMs': sourceStopwatch.elapsedMilliseconds,
          });
          if (offline) {
            final noticeYear = state['esaInternetNoticeYear'];
            final noticeAt = DateTime.tryParse(
              state['esaInternetNoticeAt']?.toString() ?? '',
            );
            // Never wake the user at night for a missing table:
            // the night run defers the notice (unstamped, so the
            // next daytime run can still send it).
            final noticeDue =
                !nightUpdate &&
                (noticeYear != targetYear ||
                    noticeAt == null ||
                    now.difference(noticeAt.toUtc()) >=
                        esaInternetNoticeInterval);
            AppLogger.logEvent(
              'EgyptianHijriSync',
              noticeDue
                  ? 'esa_internet_notice_due'
                  : 'esa_internet_notice_suppressed',
              {
                'source': 'survey_authority_annual_calendar',
                'year': targetYear,
                'reason': noticeDue
                    ? 'offline_annual_table_missing'
                    : nightUpdate
                    ? 'deferred_night_no_wake'
                    : 'anti_spam_interval',
              },
            );
            if (noticeDue) {
              state['esaInternetNoticeYear'] = targetYear;
              state['esaInternetNoticeAt'] = stamp;
              final notice = esaInternetNotice;
              if (notice != null) {
                try {
                  await notice(targetYear);
                } catch (noticeError) {
                  AppLogger.logEvent(
                    'EgyptianHijriSync',
                    'esa_internet_notice_failed',
                    {
                      'year': targetYear,
                      'reason': 'exception_${noticeError.runtimeType}',
                      'error': noticeError.toString(),
                    },
                  );
                }
              }
            }
          }
        }
      }
      final effective =
          calendar.userConfirmation?.lookup(today) ?? survey[key] ?? dar;
      final boundary =
          effective == null ||
          effective.hDay >= 29 ||
          effective.hDay <= 3 ||
          (survey[key]?.hDay ?? 0) >= 29 ||
          (survey[key]?.hDay ?? 0) <= 3 ||
          (calendar.userConfirmation?.recheckDue(today) ?? false);
      // Once next year's table is cached ESA has switched tables:
      // asking it for this December returns next December, so the
      // month fetch can only fail wrong-year. The cached December
      // row already covers today; Dar still wins daily.
      final esaServesNextYear =
          today.month == 12 && _hasCompleteYear(survey, today.year + 1);
      if (esaServesNextYear && !downloadedToday) {
        AppLogger.logEvent('EgyptianHijriSync', 'esa_month_skipped', {
          'source': 'survey_authority_month_calendar',
          'trigger': trigger,
          'year': today.year,
          'month': today.month,
          'reason': 'esa_serves_next_year_table',
          'civilDate': key,
        });
      }
      if (!downloadedToday &&
          !esaServesNextYear &&
          (force || nightUpdate || conflict || boundary) &&
          (force ||
              nightUpdate ||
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
            'error': error.toString(),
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
      // Dar Al-Ifta is authoritative for the Egyptian system (Yousef,
      // Dec 9 2026): a fresh Dar value for today overrides the Survey row
      // for display. The disagreement is still observed above (diagnostics
      // and the manual-confirmation recheck), but it no longer prompts.
      // The Survey table itself is never rewritten; the override lives in
      // the calendar snapshot and is re-derived on every sync.
      final darOverride = dar != null;
      if (darOverride) darOverrides = {key: dar};
      canPrompt =
          freshDar && freshSurvey ||
          !attempted &&
              _confirmedDisagreement(
                state['disagreement'],
                key,
                survey[key],
                dar,
                now,
              ) &&
              !_due(
                (state['disagreement'] as Map)['lastSeenAt'],
                now,
                minConfirmationInterval,
              );
      state['lastAttempt'] = attempted ? stamp : state['lastAttempt'];
      publish();
      await save();
      // Mirror the actually selected source/date into the legacy
      // keys the diagnostic snapshot reads. Without this the
      // snapshot kept saying survey_authority_annual_calendar while
      // sync_decision selected dar_alifta (2026-12-29 log).
      final mirrorDate =
          calendar.userConfirmation?.lookup(today) ??
          darOverrides[key] ??
          survey[key];
      if (mirrorDate != null) {
        final mirrorSource = calendar.userConfirmation?.lookup(today) != null
            ? 'manual'
            : dar != null
            ? 'dar_alifta'
            : 'survey_authority_annual_calendar';
        await prefs.setInt('local_hijri_official_day', mirrorDate.hDay);
        await prefs.setInt('local_hijri_official_month', mirrorDate.hMonth);
        await prefs.setInt('local_hijri_official_year', mirrorDate.hYear);
        await prefs.setString('local_hijri_anchor_civil_date', key);
        await prefs.setString('local_hijri_date_source', mirrorSource);
        await prefs.setString(
          'local_hijri_confirmed_source_$key',
          mirrorSource,
        );
      }
      // End of the Hijri month + no verified Dar value for today: the
      // day-30 vs new-month boundary is unconfirmed, so tell the user
      // (once per civil day) instead of failing silently. The Survey
      // row / calculated fallback stays displayed meanwhile and the
      // hourly retry keeps checking.
      final monthEndRisk = isMonthEndRisk(
        today: survey[key] ?? dar,
        yesterday: yesterdayHijri,
      );
      if (monthEndRisk && dar == null) {
        // Shared with the native worker so Dart + native never both
        // notify for the same civil day.
        final noticeDue =
            state['monthEndNoticeDay'] != key &&
            prefs.getString('local_hijri_month_end_notice_day') != key;
        AppLogger.logEvent(
          'EgyptianHijriSync',
          noticeDue
              ? 'hijri_month_end_notice_due'
              : 'hijri_month_end_notice_suppressed',
          {
            'trigger': trigger,
            'civilDate': key,
            'hijriDay': (survey[key] ?? yesterdayHijri)?.hDay,
            'reason': noticeDue
                ? 'month_end_dar_not_verified'
                : 'already_notified_today',
            'surveyAvailable': survey[key] != null,
            'errorCount': errors.length,
          },
        );
        if (noticeDue) {
          state['monthEndNoticeDay'] = key;
          await prefs.setString('local_hijri_month_end_notice_day', key);
          await save();
          final notice = monthEndFailureNotice;
          if (notice != null) {
            try {
              await notice(key, (survey[key] ?? yesterdayHijri)?.hDay);
            } catch (noticeError) {
              AppLogger.logEvent(
                'EgyptianHijriSync',
                'hijri_month_end_notice_failed',
                {
                  'civilDate': key,
                  'reason': 'exception_${noticeError.runtimeType}',
                  'error': noticeError.toString(),
                },
              );
            }
          }
        }
      }
      outcome = errors.isEmpty
          ? (attempted ? 'success' : 'skipped')
          : (attempted ? 'partial_failure' : 'failure');
      completionReason = errors.isEmpty
          ? (attempted ? 'source_checks_completed' : 'no_source_due')
          : 'source_errors_${errors.length}';
      // The date actually displayed after this refresh.
      final effectiveDate =
          calendar.userConfirmation?.lookup(today) ??
          darOverrides[key] ??
          survey[key];
      AppLogger.logEvent('EgyptianHijriSync', 'sync_decision', {
        'civilDate': key,
        'outcome': outcome,
        'reason': completionReason,
        'selectedSource': calendar.userConfirmation?.lookup(today) != null
            ? 'user_confirmation'
            : dar != null
            ? 'dar_alifta'
            : survey[key] != null
            ? 'survey_authority_annual_calendar'
            : 'unavailable',
        if (effectiveDate != null) 'selectedDate': effectiveDate.toJson(),
        'attemptedSources': attempted,
        'darAvailable': dar != null,
        'surveyAvailable': survey[key] != null,
        'esaAnnualCachedYears': [
          for (final y in [today.year, today.year + 1])
            if (_hasCompleteYear(survey, y)) y,
        ],
        if (dar == null && survey[key] == null) 'fallback': 'calculated_hijri',
        'sourcesDisagree': conflict,
        'errorCount': errors.length,
        'errors': errors,
        'confirmationPending': pending() != null,
        'monthEndRisk': monthEndRisk,
        'darUnchangedGuard': yesterdayHijri != null,
      });
      return errors.isEmpty && survey[key] != null && dar != null;
    } catch (error) {
      outcome = 'failed';
      completionReason = 'exception_${error.runtimeType}';
      AppLogger.logEvent('EgyptianHijriSync', 'sync_error', {
        'civilDate': civilDateKey,
        'reason': completionReason,
        'error': error.toString(),
        'trigger': trigger,
      });
      calendar.replaceSnapshot(
        calendar.surveyDates,
        pending: calendar.pendingConfirmation,
        status: 'تعذر إكمال المراجعة؛ يبقى تأكيدك أو آخر جدول مساحة متاح.',
        error: error.toString(),
      );
      return false;
    } finally {
      sources.patient = false;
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

  /// The fixed night update (00:30, retry 01:30): refreshes BOTH sources —
  /// Dar Al-Ifta and the Survey Authority — for the new civil day, so the
  /// midnight notification scheduling sees fresh values. Runs [refresh]
  /// with [nightUpdate] so the 1h/1d backoffs cannot suppress the new-day
  /// fetch (the app may have been opened at 23:45 and the backoff would
  /// otherwise block the 00:30 fetch), while the annual fetch still only
  /// runs when the year is actually incomplete. The fetched Dar value for
  /// the new day decides day 30 vs the new month (no 30-day assumption —
  /// see the bridge rules in PrayerService.getNotificationHijriForDate).
  Future<NightUpdateOutcome> runNightUpdate({required String trigger}) async {
    final today = cairoToday(_clock());
    final key = EgyptianHijriCalendar.civilKey(today);
    AppLogger.logEvent('EgyptianHijriSync', 'night_update_started', {
      'trigger': trigger,
      'civilDate': key,
    });
    final ok = await refresh(nightUpdate: true, trigger: trigger);
    final prefs = await _prefsFactory();
    await prefs.reload();
    final state = _load(prefs);
    final darFresh = _cachedDar(state, key) != null;
    final survey = <String, EgyptianHijriDate>{
      ...EgyptianHijriCalendar.instance.surveyDates,
      ...EgyptianHijriCalendar.parseDates(state['survey']),
    };
    final surveyAvailable = survey[key] != null;
    final outcome = NightUpdateOutcome(
      civilDate: key,
      darFresh: darFresh,
      surveyAvailable: surveyAvailable,
      refreshOk: ok,
    );
    AppLogger.logEvent('EgyptianHijriSync', 'night_update_finished', {
      'trigger': trigger,
      'civilDate': key,
      'outcome': outcome.needsRetry ? 'needs_retry' : 'complete',
      'darFresh': darFresh,
      'surveyAvailable': surveyAvailable,
      'refreshOk': ok,
    });
    return outcome;
  }

  /// Cheap state check (no network): is the night update already complete
  /// for the current Cairo day — a fresh Dar value AND a Survey row exist?
  /// Used by the 01:30 retry so a Dar value fetched by another path (e.g.
  /// an app open at 01:00) skips the retry.
  Future<bool> isNightUpdateCompleteForToday() async {
    final key = EgyptianHijriCalendar.civilKey(cairoToday(_clock()));
    final prefs = await _prefsFactory();
    await prefs.reload();
    final state = _load(prefs);
    if (_cachedDar(state, key) == null) return false;
    final calendar = EgyptianHijriCalendar.instance;
    if (!calendar.isInitialized) {
      try {
        await calendar.initialize();
      } catch (_) {
        return false;
      }
    }
    final survey = <String, EgyptianHijriDate>{
      ...calendar.surveyDates,
      ...EgyptianHijriCalendar.parseDates(state['survey']),
    };
    return survey[key] != null;
  }

  /// 01:30 retry: runs the night update only when it is still needed.
  /// Returns null when a fresh Dar value and a Survey row already exist
  /// for today (the caller logs the skip).
  Future<NightUpdateOutcome?> runNightUpdateRetryIfNeeded() async {
    if (await isNightUpdateCompleteForToday()) return null;
    return runNightUpdate(trigger: 'night_update_0130_retry');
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
    AppLogger.logEvent('EgyptianHijriSync', 'confirmation_saved', {});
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
    AppLogger.logEvent('EgyptianHijriSync', 'confirmation_deferred', {});
  }

  void close() => sources.close();
}
