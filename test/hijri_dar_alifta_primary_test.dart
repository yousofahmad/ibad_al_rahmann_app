import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hijri/hijri_calendar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';
import 'package:ibad_al_rahmann/services/egyptian_hijri_calendar.dart';
import 'package:ibad_al_rahmann/services/egyptian_hijri_sources.dart';
import 'package:ibad_al_rahmann/services/egyptian_hijri_sync.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';

/// Tests for Yousef's Dar Al-Ifta-primary policy (2026-11-29):
/// Dar Al-Ifta is PRIMARY for Egypt (daily refresh), the Survey Authority
/// table is the BACKUP, a day-29 night check decides 30 vs 1st of the next
/// month, and non-Egypt uses the ready-made `hijri` library.

const _darPageUrl = 'https://www.dar-alifta.org/ar/services/details/12/date';
final _now = DateTime.utc(2026, 10, 19, 12); // 15:00 Cairo — past 00:30.
final _today = DateTime(2026, 10, 19);
final _tomorrow = DateTime(2026, 10, 20);
final _dayAfter = DateTime(2026, 10, 21);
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

/// Full 2026 Survey year with explicit rows for the day-29 scenario:
/// 2026-10-18 was Hijri day 29 (month 7), 2026-10-19 is [todaySurveyDay].
Map<String, Map<String, int>> _day29Year({required int todaySurveyDay}) {
  final year = _fullYear(2026);
  year[_key(DateTime(2026, 10, 18))] = {'day': 29, 'month': 7, 'year': 1448};
  year[_key(_today)] = {'day': todaySurveyDay, 'month': 7, 'year': 1448};
  return year;
}

class DarPrimarySources extends EgyptianHijriSources {
  DarPrimarySources({
    this.darDay = 7,
    this.darMonth = 7,
    this.annualDay = 8,
    this.monthDay = 8,
    this.failDar = false,
  });
  int darDay, darMonth, annualDay, monthDay, darCalls = 0, monthCalls = 0;
  bool failDar;

  @override
  Future<DarIftaSnapshot> fetchDarIfta(DateTime date) async {
    darCalls++;
    if (failDar) throw StateError('network down');
    return DarIftaSnapshot(
      civilDate: date,
      hijri: OfficialHijriValue(darDay, darMonth, 1448),
      sourceUrl: _darPageUrl,
    );
  }

  @override
  Future<Map<String, Map<String, int>>> fetchSurveyYear(int year) async {
    return _fullYear(year, currentDay: annualDay);
  }

  @override
  Future<Map<String, Map<String, int>>> fetchSurveyMonth(
    int month,
    int year,
  ) async {
    monthCalls++;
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

Future<void> _seed(Map<String, dynamic> state) async {
  SharedPreferences.setMockInitialValues({
    EgyptianHijriSync.stateKey: jsonEncode(state),
  });
  EgyptianHijriCalendar.instance.resetForTesting();
}

Future<Map<String, dynamic>> _savedState() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  final raw = prefs.getString(EgyptianHijriSync.stateKey);
  return jsonDecode(raw!) as Map<String, dynamic>;
}

Future<EgyptianHijriSync> _refreshAt(
  DarPrimarySources source,
  DateTime at, {
  bool force = false,
}) async {
  final engine = EgyptianHijriSync(sources: source, clock: () => at);
  await engine.refresh(force: force);
  return engine;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await CacheHelper.init();
    await AppLogger.init();
    EgyptianHijriCalendar.instance.resetForTesting();
  });

  group('non-Egypt library path', () {
    test('country OTHER uses the hijri library, not the Egyptian table',
        () async {
      final date = DateTime(2026, 10, 19);
      await PrayerService.setCountry(PrayerService.countryOther);
      expect(PrayerService.country, PrayerService.countryOther);
      expect(PrayerService.isEgyptianSystem, isFalse);

      // The local Egyptian offset must be ignored in Umm mode, and the
      // manual adjustment must shift the library conversion by one day.
      await CacheHelper.prefs.setInt('local_hijri_offset', -1);
      await CacheHelper.prefs.setInt('manual_day_adjustment', 0);
      final library = HijriCalendar.fromDate(date);
      final plain = PrayerService.getHijriWithOffset(0, date);
      expect(
        (plain.hDay, plain.hMonth, plain.hYear),
        (library.hDay, library.hMonth, library.hYear),
      );

      await CacheHelper.prefs.setInt('manual_day_adjustment', 1);
      final shifted = PrayerService.getHijriWithOffset(0, date);
      final libraryNext = HijriCalendar.fromDate(
        date.add(const Duration(days: 1)),
      );
      expect(
        (shifted.hDay, shifted.hMonth, shifted.hYear),
        (libraryNext.hDay, libraryNext.hMonth, libraryNext.hYear),
      );

      // Switching the country back to Egypt re-enables the Egyptian engine
      // (keys only here — setCountry('EG') would run a live sync).
      await CacheHelper.prefs.setString(
        PrayerService.keyCountry,
        PrayerService.countryEgypt,
      );
      await CacheHelper.prefs.setString(
        PrayerService.keyHijriSystem,
        PrayerService.systemEgyptian,
      );
      expect(PrayerService.country, PrayerService.countryEgypt);
      expect(PrayerService.isEgyptianSystem, isTrue);
    });
  });

  group('day-29 night check', () {
    test('Dar says day 30: date applied, month recorded as checked',
        () async {
      await _seed(
        _state(
          survey: _day29Year(todaySurveyDay: 30),
          annualYear: 2026,
          annualSuccess: '2026-10-18T00:00:00.000Z',
        ),
      );
      final sources = DarPrimarySources(
        darDay: 30,
        darMonth: 7,
        monthDay: 30,
      );
      final engine = await _refreshAt(sources, _now);
      expect(engine, isNotNull);

      final calendar = EgyptianHijriCalendar.instance;
      final resolved = calendar.lookup(_today);
      expect(resolved?.hDay, 30);
      expect(resolved?.hMonth, 7);
      expect(resolved?.hYear, 1448);
      expect(calendar.lookupSource(_today), 'dar_alifta');
      expect(calendar.verificationState(_today), 'verified');
      expect(sources.darCalls, 1);

      final state = await _savedState();
      expect(state['day29CheckedMonth'], '1448-7');
      expect(state['day29Check']?['resultDay'], 30);
      expect(state['day29Check']?['source'], 'dar_alifta');
    });

    test('Dar says day 1 of the next month: correction recorded, advances',
        () async {
      await _seed(
        _state(
          survey: _day29Year(todaySurveyDay: 30),
          annualYear: 2026,
          annualSuccess: '2026-10-18T00:00:00.000Z',
        ),
      );
      // Survey says today is 30/7; Dar says the new month already started.
      final sources = DarPrimarySources(
        darDay: 1,
        darMonth: 8,
        monthDay: 30,
      );
      await _refreshAt(sources, _now);

      final calendar = EgyptianHijriCalendar.instance;
      final resolved = calendar.lookup(_today);
      expect((resolved?.hDay, resolved?.hMonth, resolved?.hYear), (1, 8, 1448));
      expect(calendar.lookupSource(_today), 'dar_alifta');
      var state = await _savedState();
      expect(state['day29CheckedMonth'], '1448-7');
      final correction = state['darCorrection'] as Map<String, dynamic>;
      expect(correction['anchorCivil'], '2026-10-19');
      expect(correction['delta'], 1);
      expect(
        (correction['day'], correction['month'], correction['year']),
        (1, 8, 1448),
      );

      // Next day the API is unreachable: the correction advances by civil
      // days (2/8) instead of guessing 30 vs 1.
      sources.failDar = true;
      await _refreshAt(sources, DateTime.utc(2026, 10, 20, 12));
      final advanced = calendar.lookup(_tomorrow);
      expect(
        (advanced?.hDay, advanced?.hMonth, advanced?.hYear),
        (2, 8, 1448),
      );
      expect(calendar.lookupSource(_tomorrow), 'dar_alifta_correction');
      state = await _savedState();
      expect(state['darCorrection'], isNotNull);
    });
  });

  group('API vs Survey disagreement', () {
    test('Dar wins, correction applied, lapses on Survey re-sync', () async {
      await _seed(
        _state(
          survey: _fullYear(2026, currentDay: 8),
          annualYear: 2026,
          annualSuccess: '2026-10-18T00:00:00.000Z',
        ),
      );
      // Survey says 8/7, Dar says 7/7.
      final sources = DarPrimarySources(
        darDay: 7,
        darMonth: 7,
        annualDay: 8,
        monthDay: 8,
      );
      await _refreshAt(sources, _now);

      final calendar = EgyptianHijriCalendar.instance;
      var resolved = calendar.lookup(_today);
      expect((resolved?.hDay, resolved?.hMonth, resolved?.hYear), (7, 7, 1448));
      expect(calendar.lookupSource(_today), 'dar_alifta');
      expect(calendar.verificationState(_today), 'verified');
      var state = await _savedState();
      final correction = state['darCorrection'] as Map<String, dynamic>;
      expect(correction['anchorCivil'], '2026-10-19');
      expect(correction['delta'], -1);
      expect(
        (correction['day'], correction['month'], correction['year']),
        (7, 7, 1448),
      );

      // Next day, API unreachable: correction advances (8/7), Survey row
      // (which still says 8/7 for today) is NOT silently shown as the
      // source — the provenance stays the Dar correction.
      sources.failDar = true;
      await _refreshAt(sources, DateTime.utc(2026, 10, 20, 12));
      resolved = calendar.lookup(_tomorrow);
      expect((resolved?.hDay, resolved?.hMonth, resolved?.hYear), (8, 7, 1448));
      expect(calendar.lookupSource(_tomorrow), 'dar_alifta_correction');
      state = await _savedState();
      expect(state['darCorrection'], isNotNull);

      // Day after, the Survey table catches up (its 10-19 row now agrees
      // with the anchored Dar value 7/7): the correction lapses and the
      // table is the source again.
      sources.monthDay = 7;
      await _refreshAt(sources, DateTime.utc(2026, 10, 21, 12));
      state = await _savedState();
      expect(state['darCorrection'], isNull);
      resolved = calendar.lookup(_dayAfter);
      expect(calendar.lookupSource(_dayAfter), 'survey_authority');
    });
  });

  group('API unreachable -> Survey fallback', () {
    test('Survey table is shown, marked survey_only, no correction',
        () async {
      await _seed(
        _state(
          survey: _fullYear(2026, currentDay: 8),
          annualYear: 2026,
          annualSuccess: '2026-10-18T00:00:00.000Z',
        ),
      );
      final sources = DarPrimarySources(failDar: true, annualDay: 8);
      final engine = await _refreshAt(sources, _now);
      expect(engine, isNotNull);
      expect(sources.darCalls, 1); // The API was attempted, not skipped.

      final calendar = EgyptianHijriCalendar.instance;
      final resolved = calendar.lookup(_today);
      expect((resolved?.hDay, resolved?.hMonth, resolved?.hYear), (8, 7, 1448));
      expect(calendar.lookupSource(_today), 'survey_authority');
      expect(calendar.verificationState(_today), 'survey_only');
      expect(calendar.dateSourceLabel(_today), EgyptianHijriCalendar.sourceName);

      final state = await _savedState();
      expect(state['darCorrection'], isNull);
      expect(state['day29CheckedMonth'], isNull);
    });
  });
}
