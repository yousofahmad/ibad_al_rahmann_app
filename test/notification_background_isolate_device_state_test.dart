import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/services/egyptian_hijri_calendar.dart';
import 'package:ibad_al_rahmann/services/notification_service.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Regression for the 2026-12-07 device report
/// (ibad_issue_report_2026_12_07_014418.txt): on the user's real device,
/// every background refresh logged
/// `event=schedule_all_failed error_type=_TypeError` (171x in one day).
/// Root cause: rescheduleWird()'s SharedPreferences fallback iterated
/// every `khatma_*` key — including the alarm-slot bookkeeping keys
/// (`khatma_alarm_slot_<id>`, ints) — and getString on an int throws
/// _TypeError, aborting the whole rebuild before the batch flush. This
/// test mirrors the device state (active daily khatma + Salawat + the
/// slot key) and asserts scheduleAll completes the background path
/// (batch flush failed, persisted) WITHOUT a schedule_all_failed.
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

class _Paths extends PathProviderPlatform {
  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
  @override
  Future<String?> getApplicationSupportPath() async =>
      Directory.systemTemp.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const native = MethodChannel('app.ibad_al_rahmann/native_notifications');
  final calendar = EgyptianHijriCalendar.instance;
  final today = DateTime(2026, 12, 6);
  late PathProviderPlatform originalPaths;

  Map<String, int> hijri(int day, int month) => {
    'day': day,
    'month': month,
    'year': 1448,
  };

  String khatmaJson() {
    final wird = {
      'wirdIndex': 68,
      'startSurahName': 'البقرة',
      'startAyah': 1,
      'endSurahName': 'البقرة',
      'endAyah': 20,
      'startPage': 1,
      'endPage': 20,
      'isCompleted': false,
      'isPartial': false,
      'startSuraNumber': 2,
      'endSuraNumber': 2,
    };
    return jsonEncode({
      'id': '1790811981372',
      'name': 'الختمة السنوية',
      'wirds': [wird],
      'currentWirdIndex': 68,
      'notificationType': 'daily',
      'enableNotifications': true,
      'startDate': '2026-09-25T00:00:00.000',
      'days': 365,
      'pagesPerWird': 20,
      'dailyTime': '17:30',
      'notificationOffsetMinutes': 30,
      'notificationOffsetMinutesMap': null,
      'startPrayerOffset': 0,
      'accountabilityLabel': '',
    });
  }

  Future<void> configure() async {
    SharedPreferences.setMockInitialValues({
      'hijri_system': 'egyptian',
      'iftar_alarm': true,
      'suhoor_alarm': true,
      'notif_fasting_monday': true,
      'notif_fasting_thursday': true,
      'notif_fasting_white_days': false,
      'notif_jumuah': true,
      'notif_kahf_salawat': true,
      'notif_takbeerat': false,
      'eid_fitr_takbeer': false,
      'salawat_reminder_enabled': true,
      'salawat_reminder_minutes': 60,
      'salawat_reminder_days': ['5'],
      'khatma_1790811981372': khatmaJson(),
      'khatma_alarm_slot_1790811981372': 0,
    });
    await CacheHelper.init();
    calendar.resetForTesting();
    await calendar.initialize(
      bundle: _FixtureBundle({
        '2026-12-06': hijri(26, 6),
        '2026-12-07': hijri(27, 6),
        '2026-12-08': hijri(28, 6),
        '2026-12-09': hijri(29, 6),
        '2026-12-10': hijri(30, 6),
      }),
    );
  }

  Future<List<String>> captureLog(Future<void> Function() action) async {
    final logged = <String>[];
    final previousDebugPrint = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null) logged.add(message);
    };
    try {
      await action();
    } finally {
      debugPrint = previousDebugPrint;
    }
    return logged;
  }

  setUp(() async {
    originalPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('home_widget'),
          (_) async => true,
        );
    await configure();
  });

  tearDown(() {
    calendar.resetForTesting();
    PathProviderPlatform.instance = originalPaths;
    for (final channel in [native, const MethodChannel('home_widget')]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    }
  });

  Future<List<String>> runAt(DateTime now) async {
    final times = await PrayerService.getPrayerTimesForDateStatic(
      DateTime(now.year, now.month, now.day),
    );
    expect(times, isNotNull);
    return captureLog(
      () => NotificationService.scheduleAll(
        times!,
        isUserAction: false,
        nowOverride: now,
      ),
    );
  }

  void expectNoFailure(List<String> logged, String label) {
    final failures = logged
        .where((l) => l.contains('event=schedule_all_failed'))
        .toList();
    if (failures.isNotEmpty) {
      for (final l in logged) {
        // ignore: avoid_print
        print('LOG[$label]: $l');
      }
    }
    expect(failures, isEmpty, reason: label);
  }

  test('evening run (17:14, burst time) must not throw', () async {
    final logged = await runAt(DateTime(2026, 12, 6, 17, 14));
    expectNoFailure(logged, 'evening');
  });

  test('midnight run (00:01) must not throw', () async {
    final logged = await runAt(DateTime(2026, 12, 7, 0, 1));
    expectNoFailure(logged, 'midnight');
  });

  test('morning run (06:05) must not throw', () async {
    final logged = await runAt(DateTime(2026, 12, 6, 6, 5));
    expectNoFailure(logged, 'morning');
  });

  test('two overlapping background runs must not throw', () async {
    final times = await PrayerService.getPrayerTimesForDateStatic(today);
    expect(times, isNotNull);
    final logged = await captureLog(() async {
      await Future.wait([
        NotificationService.scheduleAll(
          times!,
          isUserAction: false,
          nowOverride: DateTime(2026, 12, 6, 17, 14),
        ),
        NotificationService.scheduleAll(
          times,
          isUserAction: false,
          nowOverride: DateTime(2026, 12, 6, 17, 14),
        ),
      ]);
    });
    expectNoFailure(logged, 'concurrent');
  });
}
