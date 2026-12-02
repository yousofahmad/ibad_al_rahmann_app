import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/services/egyptian_hijri_calendar.dart';
import 'package:ibad_al_rahmann/services/egyptian_hijri_sources.dart';
import 'package:ibad_al_rahmann/services/egyptian_hijri_sync.dart';
import 'package:ibad_al_rahmann/services/egyptian_hijri_sync_runner.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The fixed night update (00:30, retry 01:30): it refreshes BOTH sources —
/// Dar Al-Ifta and the Survey Authority — for the new civil day, so the
/// midnight notification scheduling sees fresh values. The 01:30 retry runs
/// when the 00:30 run failed or no fresh Dar value exists for the new day
/// (Dar updates with the natural day, sometimes ~01:00). The fetched Dar
/// value decides day 30 vs the new month (no 30-day assumption); the annual
/// Survey fetch is the path that lands a newly published 2027 table.

Map<String, int> _hijri(int day, int month, [int year = 1448]) => {
  'day': day,
  'month': month,
  'year': year,
};

String _key(DateTime d) => EgyptianHijriCalendar.civilKey(d);

class _FixtureBundle extends CachingAssetBundle {
  final Map<String, Map<String, int>> dates;
  _FixtureBundle(this.dates);
  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(
    Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          'schemaVersion': 1,
          'source': {
            'name': EgyptianHijriCalendar.sourceName,
            'url': EgyptianHijriCalendar.sourceUrl,
            'city': EgyptianHijriCalendar.city,
          },
          'fetchedAt': '2026-01-01T00:00:00Z',
          'dates': dates,
        }),
      ),
    ),
  );
}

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

/// Full year where 1 January is the chosen day/month (the day-29 anchor):
/// the Survey row for the new year disagrees with Dar on purpose.
Map<String, Map<String, int>> _yearWithJan1(
  int year, {
  required int jan1Day,
  required int jan1Month,
}) {
  final result = _fullYear(year);
  result[_key(DateTime(year, 1, 1))] = {
    'day': jan1Day,
    'month': jan1Month,
    'year': 1448,
  };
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

class NightFakeSources extends EgyptianHijriSources {
  NightFakeSources({
    this.darDay = 8,
    this.darMonth = 7,
    this.annualJan1Day = 8,
    this.annualJan1Month = 7,
    this.monthDay = 8,
    this.failDar = false,
    this.failAnnual = false,
    this.failMonth = false,
  });

  int darDay, darMonth, annualJan1Day, annualJan1Month, monthDay;
  int darCalls = 0, annualCalls = 0, monthCalls = 0;
  bool failDar, failAnnual, failMonth;

  @override
  Future<DarIftaSnapshot> fetchDarIfta(DateTime date) async {
    darCalls++;
    if (failDar) throw StateError('network down');
    return DarIftaSnapshot(
      civilDate: date,
      hijri: OfficialHijriValue(darDay, darMonth, 1448),
      sourceUrl: EgyptianHijriSources.darIftaHttpsApiUrl,
    );
  }

  @override
  Future<Map<String, Map<String, int>>> fetchSurveyYear(int year) async {
    annualCalls++;
    if (failAnnual) throw StateError('annual down');
    return _yearWithJan1(
      year,
      jan1Day: annualJan1Day,
      jan1Month: annualJan1Month,
    );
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

Map<String, dynamic> _state({
  Map<String, dynamic>? survey,
  int? annualYear,
  String? annualSuccess,
}) => {
  'schemaVersion': 2,
  'survey': survey ?? <String, dynamic>{},
  if (annualYear != null) 'annualYear': annualYear,
  if (annualSuccess != null) 'annualSuccess': annualSuccess,
};

Future<Map<String, dynamic>> _savedState() async {
  final prefs = await SharedPreferences.getInstance();
  return jsonDecode(prefs.getString(EgyptianHijriSync.stateKey)!)
      as Map<String, dynamic>;
}

/// Runs [body] with debugPrint captured (async version of the
/// notification_hijri_2027_fallback_test helper). AppLogger.log writes
/// every event through debugPrint, so the captured lines are the log
/// file's contents for these tests (AppLogger is never init()ed here).
Future<List<String>> captureLogAsync(Future<void> Function() body) async {
  final lines = <String>[];
  final previousDebugPrint = debugPrint;
  debugPrint = (String? message, {int? wrapWidth}) {
    if (message != null) lines.add(message);
  };
  try {
    await body();
  } finally {
    debugPrint = previousDebugPrint;
  }
  return lines;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> configure({
    Map<String, Map<String, int>>? dates,
    Map<String, dynamic>? state,
  }) async {
    SharedPreferences.setMockInitialValues({
      'hijri_system': 'egyptian',
      if (state != null) EgyptianHijriSync.stateKey: jsonEncode(state),
    });
    await CacheHelper.init();
    EgyptianHijriCalendar.instance.resetForTesting();
    PrayerService.resetNotificationHijriFallbackForTesting();
    await EgyptianHijriCalendar.instance.initialize(
      bundle: _FixtureBundle(
        dates ??
            {
              '2026-12-30': _hijri(21, 6),
              '2026-12-31': _hijri(22, 6),
            },
      ),
    );
  }

  tearDown(() {
    EgyptianHijriCalendar.instance.resetForTesting();
    PrayerService.resetNotificationHijriFallbackForTesting();
    SharedPreferences.setMockInitialValues({});
  });

  test(
    '00:30 night update fetches both Dar and Survey for the new day',
    () async {
      await configure();
      DateTime now = DateTime.utc(2026, 12, 31, 22, 30); // 00:30 Cairo
      final fake = NightFakeSources(
        darDay: 23,
        darMonth: 7,
        annualJan1Day: 23,
        annualJan1Month: 7,
      );
      final engine = EgyptianHijriSync(sources: fake, clock: () => now);
      late NightUpdateOutcome outcome;
      final lines = await captureLogAsync(() async {
        outcome = await engine.runNightUpdate(trigger: 'night_update_0030');
      });
      expect(outcome.civilDate, '2027-01-01');
      expect(outcome.darFresh, isTrue);
      expect(outcome.surveyAvailable, isTrue);
      expect(outcome.refreshOk, isTrue);
      expect(outcome.needsRetry, isFalse);
      expect(fake.darCalls, 1);
      expect(fake.annualCalls, 1);
      expect(fake.monthCalls, 0); // the annual fetch covered the month
      final state = await _savedState();
      expect(state['darSuccessDay'], '2027-01-01');
      expect(state['annualYear'], 2027);
      final survey = EgyptianHijriCalendar.parseDates(state['survey']);
      expect(survey['2027-01-01']?.hDay, 23);
      expect(
        lines.any((line) => line.contains('night_update_started')),
        isTrue,
      );
      expect(
        lines.any((line) => line.contains('night_update_finished')),
        isTrue,
      );
    },
  );

  test(
    '01:30 retry runs after a failed 00:30 Dar fetch, then completes',
    () async {
      await configure();
      DateTime now = DateTime.utc(2026, 12, 31, 22, 30); // 00:30 Cairo
      final fake = NightFakeSources(
        darDay: 23,
        annualJan1Day: 23,
        annualJan1Month: 7,
        failDar: true,
      );
      final engine = EgyptianHijriSync(sources: fake, clock: () => now);
      final first = await engine.runNightUpdate(trigger: 'night_update_0030');
      expect(first.darFresh, isFalse);
      expect(first.surveyAvailable, isTrue);
      expect(first.needsRetry, isTrue);
      expect(fake.darCalls, 1);

      // Dar comes back up by 01:30.
      fake.failDar = false;
      now = DateTime.utc(2026, 12, 31, 23, 30); // 01:30 Cairo
      final second = await engine.runNightUpdateRetryIfNeeded();
      expect(second, isNotNull);
      expect(second?.darFresh, isTrue);
      expect(second?.needsRetry, isFalse);
      expect(fake.darCalls, 2);

      // Already complete: the retry is skipped, no extra fetch.
      final third = await engine.runNightUpdateRetryIfNeeded();
      expect(third, isNull);
      expect(fake.darCalls, 2);
    },
  );

  test(
    'day-29 decision: Dar says day 30, notifications follow Dar',
    () async {
      await configure(dates: {'2026-12-31': _hijri(29, 6)});
      DateTime now = DateTime.utc(2026, 12, 31, 22, 30); // 00:30 Cairo
      final fake = NightFakeSources(
        darDay: 30,
        darMonth: 6,
        annualJan1Day: 1,
        annualJan1Month: 7,
      );
      final engine = EgyptianHijriSync(sources: fake, clock: () => now);
      final outcome = await engine.runNightUpdate(trigger: 'night_update_0030');
      expect(outcome.darFresh, isTrue);
      final lookup = PrayerService.getNotificationHijriForDate(
        DateTime(2027, 1, 1),
      );
      expect(lookup, isNotNull);
      expect(lookup!.hDay, 30);
      expect(lookup.hMonth, 6);
    },
  );

  test(
    'day-29 decision: Dar says new month day 1',
    () async {
      await configure(dates: {'2026-12-31': _hijri(29, 6)});
      DateTime now = DateTime.utc(2026, 12, 31, 22, 30); // 00:30 Cairo
      final fake = NightFakeSources(
        darDay: 1,
        darMonth: 7,
        annualJan1Day: 30,
        annualJan1Month: 6,
      );
      final engine = EgyptianHijriSync(sources: fake, clock: () => now);
      final outcome = await engine.runNightUpdate(trigger: 'night_update_0030');
      expect(outcome.darFresh, isTrue);
      final lookup = PrayerService.getNotificationHijriForDate(
        DateTime(2027, 1, 1),
      );
      expect(lookup, isNotNull);
      expect(lookup!.hDay, 1);
      expect(lookup.hMonth, 7);
    },
  );

  test(
    'Survey annual fetch lands when 2027 publishes (Dar down)',
    () async {
      await configure();
      DateTime now = DateTime.utc(2026, 12, 31, 22, 30); // 00:30 Cairo
      final fake = NightFakeSources(
        darDay: 23,
        annualJan1Day: 23,
        annualJan1Month: 7,
        failDar: true,
      );
      final engine = EgyptianHijriSync(sources: fake, clock: () => now);
      final outcome = await engine.runNightUpdate(trigger: 'night_update_0030');
      expect(fake.annualCalls, 1);
      expect(outcome.surveyAvailable, isTrue);
      expect(outcome.darFresh, isFalse);
      expect(outcome.needsRetry, isTrue);
      final state = await _savedState();
      expect(state['annualYear'], 2027);
      final survey = EgyptianHijriCalendar.parseDates(state['survey']);
      expect(survey['2027-01-01']?.hDay, 23);
      // With Dar down, the Survey row still feeds the notification lookup.
      final lookup = PrayerService.getNotificationHijriForDate(
        DateTime(2027, 1, 1),
      );
      expect(lookup, isNotNull);
      expect(lookup!.hDay, 23);
      expect(lookup.hMonth, 7);
    },
  );

  test(
    'monthly Survey fetch runs on a normal night when the year is complete',
    () async {
      await configure(
        dates: _fullYear(2026),
        state: _state(
          annualYear: 2026,
          annualSuccess: '2026-01-01T00:00:00Z',
        ),
      );
      DateTime now = DateTime.utc(2026, 10, 18, 22, 30); // 00:30 Cairo
      final fake = NightFakeSources(darDay: 8, monthDay: 8);
      final engine = EgyptianHijriSync(sources: fake, clock: () => now);
      final outcome = await engine.runNightUpdate(trigger: 'night_update_0030');
      expect(outcome.civilDate, '2026-10-19');
      expect(outcome.darFresh, isTrue);
      expect(outcome.surveyAvailable, isTrue);
      expect(outcome.needsRetry, isFalse);
      expect(fake.darCalls, 1);
      expect(fake.annualCalls, 0); // year already complete: not re-fetched
      expect(fake.monthCalls, 1);
      final state = await _savedState();
      final survey = EgyptianHijriCalendar.parseDates(state['survey']);
      expect(survey['2026-10-19']?.hDay, 8);
    },
  );

  test('next night-update times are the coming 00:30 and 01:30 Cairo', () {
    // 2026-12-02 12:00 Cairo = 10:00 UTC: both slots are tomorrow.
    var times = EgyptianHijriSyncRunner.nextNightUpdateTimes(
      now: DateTime.utc(2026, 12, 2, 10, 0),
    );
    expect(
      times.at0030.millisecondsSinceEpoch,
      DateTime.utc(2026, 12, 2, 22, 30).millisecondsSinceEpoch,
    );
    expect(
      times.at0130.millisecondsSinceEpoch,
      DateTime.utc(2026, 12, 2, 23, 30).millisecondsSinceEpoch,
    );

    // 2026-12-02 00:15 Cairo = 2026-12-01 22:15 UTC: both slots today.
    times = EgyptianHijriSyncRunner.nextNightUpdateTimes(
      now: DateTime.utc(2026, 12, 1, 22, 15),
    );
    expect(
      times.at0030.millisecondsSinceEpoch,
      DateTime.utc(2026, 12, 1, 22, 30).millisecondsSinceEpoch,
    );
    expect(
      times.at0130.millisecondsSinceEpoch,
      DateTime.utc(2026, 12, 1, 23, 30).millisecondsSinceEpoch,
    );

    // Exactly 00:30 Cairo: the 00:30 slot rolls to tomorrow, 01:30 today.
    times = EgyptianHijriSyncRunner.nextNightUpdateTimes(
      now: DateTime.utc(2026, 12, 1, 22, 30),
    );
    expect(
      times.at0030.millisecondsSinceEpoch,
      DateTime.utc(2026, 12, 2, 22, 30).millisecondsSinceEpoch,
    );
    expect(
      times.at0130.millisecondsSinceEpoch,
      DateTime.utc(2026, 12, 1, 23, 30).millisecondsSinceEpoch,
    );
  });
}
