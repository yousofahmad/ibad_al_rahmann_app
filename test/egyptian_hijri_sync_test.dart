import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ibad_al_rahmann/services/egyptian_hijri_calendar.dart';
import 'package:ibad_al_rahmann/services/egyptian_hijri_sources.dart';
import 'package:ibad_al_rahmann/services/egyptian_hijri_sync.dart';

const _darUrl = 'https://www.dar-alifta.org/ar/services/details/12/date';
final _now = DateTime.utc(2026, 10, 19, 12);
String _key(DateTime d) => EgyptianHijriCalendar.civilKey(d);

Map<String, Map<String, int>> _fullYear(int year, {int currentDay = 8}) {
  final result = <String, Map<String, int>>{};
  for (
    var d = DateTime(year);
    d.year == year;
    d = DateTime(d.year, d.month, d.day + 1)
  ) {
    final day = d.year == 2026 && d.month == 10 && d.day == 19
        ? currentDay
        : ((d.difference(DateTime(year)).inDays) % 30) + 1;
    result[_key(d)] = {'day': day, 'month': 7, 'year': 1448};
  }
  return result;
}

Map<String, Map<String, int>> _fullMonth(
  int year,
  int month, {
  int currentDay = 8,
}) {
  final result = <String, Map<String, int>>{};
  for (
    var d = DateTime(year, month);
    d.month == month;
    d = DateTime(d.year, d.month, d.day + 1)
  ) {
    result[_key(d)] = {
      'day': d.day == 19 ? currentDay : ((d.day - 1) % 30) + 1,
      'month': 7,
      'year': 1448,
    };
  }
  return result;
}

class FakeSources extends EgyptianHijriSources {
  FakeSources({
    this.darDay = 7,
    this.annualDay = 8,
    this.monthDay = 8,
    this.failDar = false,
    this.failAnnual = false,
    this.failMonth = false,
    this.stale = false,
  });
  int darDay,
      annualDay,
      monthDay,
      darCalls = 0,
      annualCalls = 0,
      monthCalls = 0;
  bool failDar, failAnnual, failMonth, stale;

  @override
  Future<DarIftaSnapshot> fetchDarIfta(DateTime date) async {
    darCalls++;
    if (failDar) throw StateError('network down');
    return DarIftaSnapshot(
      civilDate: stale ? date.subtract(const Duration(days: 1)) : date,
      hijri: OfficialHijriValue(darDay, 7, 1448),
      sourceUrl: _darUrl,
    );
  }

  @override
  Future<Map<String, Map<String, int>>> fetchSurveyYear(int year) async {
    annualCalls++;
    if (failAnnual) throw StateError('annual down');
    return _fullYear(year, currentDay: annualDay);
  }

  @override
  Future<Map<String, Map<String, int>>> fetchSurveyMonth(
    int month,
    int year,
  ) async {
    monthCalls++;
    if (failMonth) throw StateError('month down');
    return _fullMonth(year, month, currentDay: monthDay);
  }
}

class WrongYearSources extends FakeSources {
  @override
  Future<Map<String, Map<String, int>>> fetchSurveyYear(int year) async {
    annualCalls++;
    return _fullYear(year - 1);
  }
}

class BlockingSources extends FakeSources {
  final started = Completer<void>();
  final release = Completer<void>();
  @override
  Future<Map<String, Map<String, int>>> fetchSurveyYear(int year) async {
    annualCalls++;
    started.complete();
    await release.future;
    return _fullYear(year, currentDay: annualDay);
  }
}

class ChangingMonthSources extends FakeSources {
  ChangingMonthSources({
    required this.firstMonthDay,
    required this.secondMonthDay,
  }) : super(
         annualDay: firstMonthDay,
         monthDay: secondMonthDay,
         darDay: secondMonthDay,
       );
  final int firstMonthDay;
  final int secondMonthDay;

  @override
  Future<Map<String, Map<String, int>>> fetchSurveyYear(int year) async {
    annualCalls++;
    return _fullYear(year, currentDay: firstMonthDay);
  }

  @override
  Future<Map<String, Map<String, int>>> fetchSurveyMonth(
    int month,
    int year,
  ) async {
    monthCalls++;
    return _fullMonth(year, month, currentDay: secondMonthDay);
  }
}

class NextYearSources extends FakeSources {
  NextYearSources({this.mode = 'published'}) : super(darDay: 20);
  // published | notPublished | offline
  String mode;
  final annualYears = <int>[];
  @override
  Future<Map<String, Map<String, int>>> fetchSurveyYear(int year) async {
    annualYears.add(year);
    if (mode == 'notPublished') {
      throw EsaTableNotPublishedException(
        requestedYear: year,
        servedYear: year - 1,
      );
    }
    if (mode == 'offline') {
      throw Exception('Failed host lookup: www.esa.gov.eg');
    }
    return _fullYear(year);
  }
}

Map<String, dynamic> _state({
  Map<String, dynamic>? survey,
  String? annualYear,
  String? annualSuccess,
  Map<String, dynamic>? extra,
}) => {
  'schemaVersion': 2,
  'survey': survey ?? <String, dynamic>{},
  if (annualYear != null) 'annualYear': int.parse(annualYear),
  if (annualSuccess != null) 'annualSuccess': annualSuccess,
  ...?extra,
};

Future<void> _seed(Map<String, dynamic> state) async {
  SharedPreferences.setMockInitialValues({
    EgyptianHijriSync.stateKey: jsonEncode(state),
  });
  EgyptianHijriCalendar.instance.resetForTesting();
}

Future<EgyptianHijriSync> _refresh(
  FakeSources source, {
  DateTime Function()? clock,
}) async {
  final engine = EgyptianHijriSync(sources: source, clock: clock ?? () => _now);
  await engine.refresh();
  return engine;
}

Future<EgyptianHijriSync> _refreshAt(
  FakeSources source,
  DateTime at, {
  bool force = false,
}) async {
  final engine = EgyptianHijriSync(sources: source, clock: () => at);
  await engine.refresh(force: force);
  return engine;
}

Future<Map<String, dynamic>> _savedState() async {
  final prefs = await SharedPreferences.getInstance();
  return jsonDecode(prefs.getString(EgyptianHijriSync.stateKey)!)
      as Map<String, dynamic>;
}

Future<void> _makeDisagreement(FakeSources source) async {
  // Two observations one hour apart. Since Dec 9 2026 (Yousef's decision)
  // a source disagreement no longer raises a confirmation prompt — Dar
  // Al-Ifta already applies — so this only records the disagreement.
  await _seed(_state());
  await _refreshAt(source, _now);
  await _refreshAt(source, _now.add(EgyptianHijriSync.minConfirmationInterval));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() {
    EgyptianHijriCalendar.instance.resetForTesting();
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'first Dar=7 vs ESA=8 observation applies Dar at once, no prompt',
    () async {
      final source = FakeSources();
      await _seed(_state());
      await _refresh(source);
      final calendar = EgyptianHijriCalendar.instance;
      expect(calendar.lookup(_now)?.hDay, 7);
      expect(
        calendar.dateSourceLabel(_now),
        EgyptianHijriCalendar.darSourceName,
      );
      expect(calendar.pendingConfirmation, isNull);
      expect(calendar.shouldPromptConfirmation, isFalse);
      expect((await _savedState())['disagreement']['checks'], 1);
    },
  );

  test(
    'confirm displayed 7 with adjustment 0 stores 7 and manual lookup wins',
    () async {
      final source = FakeSources();
      await _makeDisagreement(source);
      final engine = EgyptianHijriSync(
        sources: source,
        clock: () => _now.add(EgyptianHijriSync.minConfirmationInterval),
      );
      final calendar = EgyptianHijriCalendar.instance;
      await engine.confirmDate(
        civilDate: _now,
        displayedDate: calendar.lookup(_now)!,
        adjustment: 0,
      );
      expect(calendar.lookup(_now)?.hDay, 7);
      expect(calendar.dateSourceLabel(_now), 'بتأكيد المستخدم');
      expect(calendar.userConfirmation, isNotNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(egyptianHijriConfirmationKey), isNotNull);
      expect(prefs.getString(egyptianHijriDeferredKey), isNull);
    },
  );

  test(
    'adjustments -1/+1 choose 6/8, but manual continuation stops at 29',
    () async {
      final source = FakeSources();
      await _makeDisagreement(source);
      final engine = EgyptianHijriSync(
        sources: source,
        clock: () => _now.add(EgyptianHijriSync.minConfirmationInterval),
      );
      final c = EgyptianHijriCalendar.instance;
      final displayed = c.lookup(_now)!;
      expect(c.choiceForAdjustment(_now, displayed, -1)!.hDay, 6);
      expect(c.choiceForAdjustment(_now, displayed, 1)!.hDay, 8);
      await engine.confirmDate(
        civilDate: _now,
        displayedDate: displayed,
        adjustment: 0,
      );
      expect(c.userConfirmation!.lookup(DateTime.utc(2026, 11, 9))!.hDay, 28);
      expect(c.userConfirmation!.lookup(DateTime.utc(2026, 11, 10))!.hDay, 29);
      expect(c.userConfirmation!.lookup(DateTime.utc(2026, 11, 11)), isNull);
    },
  );

  test(
    'day 29 manual confirmation holds until expiry; recheck follows persistent disagreement',
    () async {
      final source = FakeSources(annualDay: 29, darDay: 28, monthDay: 29);
      await _seed(_state());
      await _refreshAt(source, _now);
      final engine = await _refreshAt(
        source,
        _now.add(EgyptianHijriSync.minConfirmationInterval),
      );
      final c = EgyptianHijriCalendar.instance;
      // Dar (28) already applies; no prompt is raised for the disagreement.
      expect(c.lookup(_now)?.hDay, 28);
      expect(c.pendingConfirmation, isNull);
      await engine.confirmDate(
        civilDate: _now,
        displayedDate: c.lookup(_now)!,
        adjustment: 0,
      );
      expect(c.pendingConfirmation, isNull);
      await _refresh(FakeSources(annualDay: 29, darDay: 29, monthDay: 29));
      expect(c.pendingConfirmation, isNull);
      final tomorrow = DateTime.utc(2026, 10, 20);
      final tomorrowSource = FakeSources(
        annualDay: 30,
        darDay: 30,
        monthDay: 30,
      );
      await _refreshAt(tomorrowSource, tomorrow.add(const Duration(hours: 12)));
      expect(c.lookup(tomorrow), isNotNull);
      expect(c.pendingConfirmation, isNull);
      await _refreshAt(tomorrowSource, tomorrow.add(const Duration(hours: 13)));
      expect(c.pendingConfirmation?.reason, 'manual_recheck');
    },
  );

  test(
    'choice at month boundary requires a published adjacent row, never guesses 29/30',
    () async {
      await _seed(
        _state(
          survey: {
            _key(_now): {'day': 30, 'month': 7, 'year': 1448},
          },
        ),
      );
      await _refresh(FakeSources(annualDay: 30, darDay: 30));
      final c = EgyptianHijriCalendar.instance;
      final displayed = c.lookup(_now)!;
      expect(c.choiceForAdjustment(_now, displayed, 1), isNull);
      expect(c.choiceForAdjustment(_now, displayed, -1)!.hDay, 29);
    },
  );

  test(
    'stale Dar is rejected; prior ESA remains, and metadata Dar is accepted only for current header pair',
    () async {
      await _seed(
        _state(
          survey: {
            _key(_now): {'day': 8, 'month': 7, 'year': 1448},
          },
        ),
      );
      final source = FakeSources(stale: true);
      await _refresh(source);
      expect(EgyptianHijriCalendar.instance.lookup(_now)?.hDay, 8);
      expect(EgyptianHijriCalendar.instance.pendingConfirmation, isNull);
      expect(EgyptianHijriCalendar.instance.lastError, contains('Stale Dar'));
    },
  );

  test(
    'forced refresh reloads a successful annual ESA table; Dar still decides the displayed day',
    () async {
      await _seed(
        _state(
          survey: _fullYear(2026, currentDay: 8),
          annualYear: '2026',
          annualSuccess: _now.toIso8601String(),
        ),
      );
      final source = FakeSources(annualDay: 9, darDay: 7);
      await _refreshAt(source, _now.add(const Duration(hours: 2)), force: true);
      expect(source.annualCalls, 1);
      expect(EgyptianHijriCalendar.instance.lookup(_now)?.hDay, 7);
      expect(
        EgyptianHijriCalendar.instance.dateSourceLabel(_now),
        EgyptianHijriCalendar.darSourceName,
      );
      expect(EgyptianHijriCalendar.instance.pendingConfirmation, isNull);
      expect((await _savedState())['survey'].length, 365);
    },
  );

  test(
    'annual successful once per year, new Gregorian year downloads, and wrong-year data preserves old survey',
    () async {
      final source = FakeSources();
      await _seed(_state());
      await _refresh(source);
      await _refresh(source);
      expect(source.annualCalls, 1);
      await _seed(
        _state(
          survey: _fullYear(2026),
          annualYear: '2026',
          annualSuccess: _now.toIso8601String(),
        ),
      );
      final next = FakeSources();
      await _refresh(next, clock: () => DateTime.utc(2027, 1, 1, 12));
      expect(next.annualCalls, 1);
      expect(
        EgyptianHijriCalendar.instance.lookup(DateTime.utc(2026, 10, 19)),
        isNotNull,
      );
      await _seed(
        _state(
          survey: {
            _key(_now): {'day': 8, 'month': 7, 'year': 1448},
          },
          annualYear: '2025',
          annualSuccess: _now.toIso8601String(),
        ),
      );
      await _refresh(WrongYearSources());
      expect(EgyptianHijriCalendar.instance.surveyDates[_key(_now)]?.hDay, 8);
    },
  );

  test(
    'network failure retries after 15 minutes and cached data remains available',
    () async {
      await _seed(_state(extra: {'darAttempt': _now.toIso8601String()}));
      final blocked = FakeSources(failDar: true);
      await _refresh(blocked);
      expect(blocked.darCalls, 0);
      await _seed(
        _state(
          extra: {
            'darAttempt': DateTime.utc(2026, 10, 19, 10).toIso8601String(),
          },
        ),
      );
      final retry = FakeSources(failDar: true);
      await _refresh(retry);
      expect(retry.darCalls, 1);
    },
  );

  test(
    'confirmation survives restart before network and annual state cannot overwrite independent manual key',
    () async {
      final source = FakeSources();
      await _makeDisagreement(source);
      final first = EgyptianHijriSync(
        sources: source,
        clock: () => _now.add(EgyptianHijriSync.minConfirmationInterval),
      );
      final c = EgyptianHijriCalendar.instance;
      await first.confirmDate(
        civilDate: _now,
        displayedDate: c.lookup(_now)!,
        adjustment: 0,
      );
      c.resetForTesting();
      await c.initialize();
      expect(c.userConfirmation, isNotNull);
      final prefs = await SharedPreferences.getInstance();
      final state =
          jsonDecode(prefs.getString(EgyptianHijriSync.stateKey)!)
              as Map<String, dynamic>;
      state['annualYear'] = 2025;
      await prefs.setString(EgyptianHijriSync.stateKey, jsonEncode(state));
      await _refresh(FakeSources());
      expect(c.lookup(_now)?.hDay, 7);
    },
  );

  test(
    'manual recheck pending can be deferred; defer persists the civil date',
    () async {
      // Build a manual confirmation, then advance to its day-29 recheck.
      final source = FakeSources(annualDay: 29, darDay: 28, monthDay: 29);
      await _seed(_state());
      await _refreshAt(source, _now);
      final engine = EgyptianHijriSync(
        sources: source,
        clock: () => _now.add(EgyptianHijriSync.minConfirmationInterval),
      );
      final c = EgyptianHijriCalendar.instance;
      await engine.confirmDate(
        civilDate: _now,
        displayedDate: c.lookup(_now)!,
        adjustment: 0,
      );
      final tomorrow = DateTime.utc(2026, 10, 20);
      final tomorrowSource = FakeSources(
        annualDay: 30,
        darDay: 30,
        monthDay: 30,
      );
      await _refreshAt(tomorrowSource, tomorrow.add(const Duration(hours: 12)));
      await _refreshAt(tomorrowSource, tomorrow.add(const Duration(hours: 13)));
      expect(c.pendingConfirmation?.reason, 'manual_recheck');
      final deferEngine = EgyptianHijriSync(
        sources: tomorrowSource,
        clock: () => tomorrow.add(const Duration(hours: 13)),
      );
      await deferEngine.deferConfirmation();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(egyptianHijriDeferredKey), _key(tomorrow));
      expect(c.shouldPromptConfirmation, isFalse);
    },
  );
  test(
    'same disagreement still needs two fresh observations, but Dar already applies and no prompt appears',
    () async {
      final source = FakeSources();
      await _seed(_state());
      await _refreshAt(source, _now);
      expect((await _savedState())['disagreement']['checks'], 1);
      expect(EgyptianHijriCalendar.instance.lookup(_now)?.hDay, 7);
      await _refreshAt(
        source,
        _now.add(const Duration(minutes: 59)),
        force: true,
      );
      expect((await _savedState())['disagreement']['checks'], 1);
      await _refreshAt(source, _now.add(const Duration(hours: 1)), force: true);
      final state = await _savedState();
      expect(state['disagreement']['checks'], 2);
      expect(EgyptianHijriCalendar.instance.pendingConfirmation, isNull);
      expect(EgyptianHijriCalendar.instance.lookup(_now)?.hDay, 7);
    },
  );

  test(
    'cached reload and repeated force under one hour do not count',
    () async {
      final source = FakeSources();
      await _seed(_state());
      await _refreshAt(source, _now);
      final calls = source.darCalls;
      await _refreshAt(
        source,
        _now.add(const Duration(minutes: 30)),
        force: true,
      );
      await _refreshAt(
        source,
        _now.add(const Duration(minutes: 45)),
        force: true,
      );
      expect(source.darCalls, calls + 2);
      expect((await _savedState())['disagreement']['checks'], 1);
      expect(EgyptianHijriCalendar.instance.pendingConfirmation, isNull);
      EgyptianHijriCalendar.instance.resetForTesting();
      await EgyptianHijriCalendar.instance.initialize();
      await _refreshAt(source, _now.add(const Duration(minutes: 50)));
      expect((await _savedState())['disagreement']['checks'], 1);
    },
  );

  test('failed Dar or ESA second observation does not count', () async {
    final source = FakeSources();
    await _seed(_state());
    await _refreshAt(source, _now);
    source.failDar = true;
    source.failAnnual = true;
    source.failMonth = true;
    await _refreshAt(source, _now.add(const Duration(hours: 1)), force: true);
    expect((await _savedState())['disagreement']['checks'], 1);
    expect(EgyptianHijriCalendar.instance.pendingConfirmation, isNull);
  });

  test('changing civil day or date pair resets disagreement period', () async {
    final source = FakeSources();
    await _seed(_state());
    await _refreshAt(source, _now);
    await _refreshAt(source, _now.add(const Duration(days: 1)));
    expect((await _savedState())['disagreement']['checks'], 1);
    final changed = FakeSources(darDay: 6, annualDay: 8, monthDay: 8);
    await _refreshAt(
      changed,
      _now.add(const Duration(days: 1, hours: 1)),
      force: true,
    );
    final record = (await _savedState())['disagreement'];
    expect(record['checks'], 1);
    expect(record['dar']['day'], 6);
  });

  test(
    'Dar catches up from 7 to 8: no dialog and no stored correction',
    () async {
      final source = FakeSources();
      await _seed(_state());
      await _refreshAt(source, _now);
      expect((await _savedState())['disagreement']['checks'], 1);
      source.darDay = 8;
      await _refreshAt(source, _now.add(const Duration(hours: 1)));
      final calendar = EgyptianHijriCalendar.instance;
      expect(calendar.lookup(_now)?.hDay, 8);
      expect(calendar.pendingConfirmation, isNull);
      expect(calendar.userConfirmation, isNull);
      expect((await _savedState())['disagreement'], isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(egyptianHijriConfirmationKey), isNull);
    },
  );

  for (final failedSource in ['dar', 'esa']) {
    test(
      'failure of only $failedSource cannot confirm a disagreement',
      () async {
        final source = FakeSources();
        await _seed(_state());
        await _refreshAt(source, _now);
        source.failDar = failedSource == 'dar';
        source.failMonth = failedSource == 'esa';
        await _refreshAt(source, _now.add(const Duration(hours: 1)));
        expect((await _savedState())['disagreement']['checks'], 1);
        expect(EgyptianHijriCalendar.instance.pendingConfirmation, isNull);
      },
    );
  }

  test(
    'day 29 and expiry do not ask when both official sources agree',
    () async {
      await _seed(_state());
      final engine = await _refresh(
        FakeSources(annualDay: 29, darDay: 29, monthDay: 29),
      );
      final calendar = EgyptianHijriCalendar.instance;
      await engine.confirmDate(
        civilDate: _now,
        displayedDate: calendar.lookup(_now)!,
        adjustment: 0,
      );
      await _refreshAt(
        FakeSources(annualDay: 29, darDay: 29, monthDay: 29),
        _now.add(const Duration(hours: 1)),
      );
      expect(calendar.pendingConfirmation, isNull);
      final tomorrow = _now.add(const Duration(days: 1));
      await _refreshAt(FakeSources(darDay: 20), tomorrow);
      expect(calendar.userConfirmation!.lookup(tomorrow), isNull);
      expect(calendar.pendingConfirmation, isNull);
      // Dar was fetched for tomorrow and wins even on agreement.
      expect(
        calendar.dateSourceLabel(tomorrow),
        EgyptianHijriCalendar.darSourceName,
      );
    },
  );

  test(
    'restart does not publish old confirmed disagreement before a fresh match',
    () async {
      final source = FakeSources();
      await _makeDisagreement(source);
      final calendar = EgyptianHijriCalendar.instance;
      calendar.resetForTesting();
      await calendar.initialize();
      final notifications = <PendingHijriConfirmation?>[];
      void listener() => notifications.add(calendar.pendingConfirmation);
      calendar.addListener(listener);
      source.darDay = 8;
      try {
        await _refreshAt(source, _now.add(const Duration(hours: 2)));
      } finally {
        calendar.removeListener(listener);
      }
      expect(notifications.whereType<PendingHijriConfirmation>(), isEmpty);
      expect((await _savedState())['disagreement'], isNull);
    },
  );

  test(
    'late ESA month match prevents an intermediate pending notification',
    () async {
      await _seed(_state());
      final source = ChangingMonthSources(firstMonthDay: 8, secondMonthDay: 7);
      await _refreshAt(source, _now, force: true);
      expect((await _savedState())['disagreement']['checks'], 1);
      final calendar = EgyptianHijriCalendar.instance;
      final notifications = <PendingHijriConfirmation?>[];
      void listener() => notifications.add(calendar.pendingConfirmation);
      calendar.addListener(listener);
      try {
        await _refreshAt(source, _now.add(const Duration(hours: 1)));
      } finally {
        calendar.removeListener(listener);
      }
      expect(source.monthCalls, 1);
      expect(notifications.whereType<PendingHijriConfirmation>(), isEmpty);
      expect(EgyptianHijriCalendar.instance.pendingConfirmation, isNull);
      expect((await _savedState())['disagreement'], isNull);
    },
  );

  test(
    'Dar equal to Survey still wins: label is Dar, survey is fallback only',
    () async {
      final source = FakeSources(darDay: 8, annualDay: 8, monthDay: 8);
      await _seed(
        _state(
          survey: _fullYear(2026, currentDay: 8),
          annualYear: '2026',
          annualSuccess: _now.toIso8601String(),
          extra: {
            'darSuccessDay': _key(_now),
            'lastDarValue': {'day': 8, 'month': 7, 'year': 1448},
            'lastDarSourceUrl': _darUrl,
            'lastDarVerifiedAt': _now
                .subtract(const Duration(hours: 1))
                .toIso8601String(),
            'darAttempt': _now
                .subtract(const Duration(hours: 1))
                .toIso8601String(),
          },
        ),
      );
      await _refresh(source);
      final calendar = EgyptianHijriCalendar.instance;
      expect(calendar.lookup(_now)?.hDay, 8);
      expect(
        calendar.dateSourceLabel(_now),
        EgyptianHijriCalendar.darSourceName,
      );
    },
  );

  test('Dar verified over 6 hours ago is re-fetched the same day', () async {
    final source = FakeSources(darDay: 8, annualDay: 8, monthDay: 8);
    await _seed(
      _state(
        survey: _fullYear(2026, currentDay: 8),
        annualYear: '2026',
        annualSuccess: _now.toIso8601String(),
        extra: {
          'darSuccessDay': _key(_now),
          'lastDarValue': {'day': 8, 'month': 7, 'year': 1448},
          'lastDarSourceUrl': _darUrl,
          'lastDarVerifiedAt': _now
              .subtract(const Duration(hours: 7))
              .toIso8601String(),
          'darAttempt': _now
              .subtract(const Duration(hours: 7))
              .toIso8601String(),
        },
      ),
    );
    await _refresh(source);
    expect(source.darCalls, 1);
  });

  test('missing Dar retries 16 minutes after a failed attempt', () async {
    await _seed(
      _state(
        extra: {
          'darAttempt': _now
              .subtract(const Duration(minutes: 16))
              .toIso8601String(),
        },
      ),
    );
    final source = FakeSources();
    await _refresh(source);
    expect(source.darCalls, 1);
    await _seed(
      _state(
        extra: {
          'darAttempt': _now
              .subtract(const Duration(minutes: 10))
              .toIso8601String(),
        },
      ),
    );
    final blocked = FakeSources();
    await _refresh(blocked);
    expect(blocked.darCalls, 0);
  });

  test(
    'December prefetches and caches next-year ESA table; Dar still wins daily',
    () async {
      await _seed(
        _state(
          survey: _fullYear(2026),
          annualYear: '2026',
          annualSuccess: DateTime.utc(2026, 1, 2).toIso8601String(),
        ),
      );
      final source = NextYearSources();
      final dec10 = DateTime.utc(2026, 12, 10, 12);
      await _refreshAt(source, dec10);
      expect(source.annualYears, [2027]);
      final saved = await _savedState();
      expect(saved['nextYearAnnualYear'], 2027);
      expect((saved['survey'] as Map).length, 365 + 365);
      // Dar (20) overrides the Survey row for today.
      expect(EgyptianHijriCalendar.instance.lookup(dec10)?.hDay, 20);
      expect(
        EgyptianHijriCalendar.instance.dateSourceLabel(dec10),
        EgyptianHijriCalendar.darSourceName,
      );
      // January needs no new annual download: the cache already has it.
      await _refreshAt(source, DateTime.utc(2027, 1, 1, 12));
      expect(source.annualYears, [2027]);
    },
  );

  test(
    'December unpublished next-year table retries daily, never an error',
    () async {
      await _seed(
        _state(
          survey: _fullYear(2026),
          annualYear: '2026',
          annualSuccess: DateTime.utc(2026, 1, 2).toIso8601String(),
        ),
      );
      final source = NextYearSources(mode: 'notPublished');
      final notices = <int>[];
      Future<void> run(DateTime at) => EgyptianHijriSync(
        sources: source,
        clock: () => at,
        esaInternetNotice: (year) async => notices.add(year),
      ).refresh();
      await run(DateTime.utc(2026, 12, 10, 12));
      await run(DateTime.utc(2026, 12, 10, 18));
      expect(source.annualYears, [2027]); // retry interval not reached
      await run(DateTime.utc(2026, 12, 11, 12));
      expect(source.annualYears, [2027, 2027]); // daily retry
      expect(notices, isEmpty); // unpublished is not offline
      expect(EgyptianHijriCalendar.instance.lastError, isNull);
    },
  );

  test(
    'offline annual pull notifies needs-internet once, then weekly at most',
    () async {
      await _seed(
        _state(
          survey: _fullYear(2026),
          annualYear: '2026',
          annualSuccess: DateTime.utc(2026, 1, 2).toIso8601String(),
        ),
      );
      final source = NextYearSources(mode: 'offline');
      final notices = <int>[];
      Future<void> run(DateTime at) => EgyptianHijriSync(
        sources: source,
        clock: () => at,
        esaInternetNotice: (year) async => notices.add(year),
      ).refresh();
      await run(DateTime.utc(2026, 12, 10, 12));
      expect(notices, [2027]);
      await run(DateTime.utc(2026, 12, 11, 12));
      await run(DateTime.utc(2026, 12, 16, 12));
      expect(notices, [2027]); // anti-spam inside the week
      await run(DateTime.utc(2026, 12, 18, 12));
      expect(notices, [2027, 2027]); // weekly reminder while still missing
    },
  );

  test(
    'Dar value unchanged from yesterday is not updated: rejected, ESA shows',
    () async {
      // Yesterday (Oct 18) was 7 Rajab; Dar still serves 7 on Oct 19
      // while ESA says 8. The unchanged value must not be stored as
      // today's Dar value nor override the Survey row.
      await _seed(
        _state(
          survey: {
            '2026-10-18': {'day': 7, 'month': 7, 'year': 1448},
            '2026-10-19': {'day': 8, 'month': 7, 'year': 1448},
          },
        ),
      );
      final source = FakeSources(darDay: 7, annualDay: 8, monthDay: 8);
      final engine = EgyptianHijriSync(sources: source, clock: () => _now);
      final ok = await engine.refresh(trigger: 'night_update_0030');
      expect(ok, isFalse);
      expect(source.darCalls, 1);
      expect((await _savedState())['darSuccessDay'], isNull);
      expect(EgyptianHijriCalendar.instance.lookup(_now)?.hDay, 8);
      expect(
        EgyptianHijriSync.isDarValueUnchanged(
          const EgyptianHijriDate(hDay: 7, hMonth: 7, hYear: 1448),
          const EgyptianHijriDate(hDay: 7, hMonth: 7, hYear: 1448),
        ),
        isTrue,
      );
      expect(
        EgyptianHijriSync.isMonthEndRisk(
          today: const EgyptianHijriDate(hDay: 29, hMonth: 7, hYear: 1448),
        ),
        isTrue,
      );
    },
  );

  test(
    'app start loads a missing ESA table immediately despite today attempt',
    () async {
      await _seed(
        _state(
          extra: {
            'annualAttemptDay': '2026-10-19',
            'annualAttemptAt': _now
                .subtract(const Duration(hours: 1))
                .toIso8601String(),
          },
        ),
      );
      final source = FakeSources();
      final engine = EgyptianHijriSync(sources: source, clock: () => _now);
      await engine.refresh(trigger: 'app_start');
      expect(source.annualCalls, 1);
      expect((await _savedState())['annualYear'], 2026);
    },
  );

  test(
    'month-end Dar failure notifies the user once per civil day',
    () async {
      await _seed(_state());
      final source = FakeSources(
        annualDay: 30,
        monthDay: 30,
        failDar: true,
      );
      final notices = <String>[];
      Future<void> run() => EgyptianHijriSync(
        sources: source,
        clock: () => _now,
        monthEndFailureNotice: (civilDate, hijriDay) async =>
            notices.add('$civilDate:$hijriDay'),
      ).refresh(trigger: 'night_update_0030');
      await run();
      await run();
      expect(notices, ['2026-10-19:30']);
    },
  );

  test('legacy annual day-marker without timestamp retries at once', () async {
    await _seed(
      _state(
        survey: _fullYear(2026),
        annualYear: '2026',
        annualSuccess: DateTime.utc(2026, 1, 2).toIso8601String(),
        extra: {'nextYearAnnualAttemptDay': '2026-12-30'},
      ),
    );
    final source = NextYearSources();
    await _refreshAt(source, DateTime.utc(2026, 12, 30, 12));
    expect(source.annualYears, [2027]);
    expect((await _savedState())['nextYearAnnualYear'], 2027);
  });
}
