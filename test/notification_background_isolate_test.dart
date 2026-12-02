import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/services/egyptian_hijri_calendar.dart';
import 'package:ibad_al_rahmann/services/notification_service.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';
// Test-only platform fake for the already installed path_provider plugin.
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// FINDING A: the native_notifications channel is registered only in
/// MainActivity.configureFlutterEngine (main isolate). The alarm-manager
/// background isolate has no handler for it, so every invokeMethod there
/// throws MissingPluginException. These tests run scheduleAll with the
/// channel deliberately UNREGISTERED and assert the failure is visible in
/// the AppLogger (not a silent success) and the batch is persisted for a
/// foreground replay instead of being dropped.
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
  const pendingBatchKey = 'pending_native_alarm_batch_v1';
  final calendar = EgyptianHijriCalendar.instance;
  final today = DateTime(2026, 1, 10);
  late PathProviderPlatform originalPaths;

  Map<String, int> hijri(int day, int month) => {
    'day': day,
    'month': month,
    'year': 1447,
  };

  Future<void> configure() async {
    SharedPreferences.setMockInitialValues({
      'hijri_system': 'egyptian',
      'iftar_alarm': true,
      'suhoor_alarm': true,
      'notif_fasting_monday': false,
      'notif_fasting_thursday': false,
      'notif_fasting_white_days': false,
      'notif_jumuah': false,
      'notif_kahf_salawat': false,
    });
    await CacheHelper.init();
    calendar.resetForTesting();
    await calendar.initialize(
      bundle: _FixtureBundle({
        '2026-01-10': hijri(20, 9),
        '2026-01-11': hijri(21, 9),
        '2026-01-12': hijri(22, 9),
        '2026-01-13': hijri(23, 9),
      }),
    );
  }

  /// Runs [action] with debugPrint captured. AppLogger.log writes every
  /// event through debugPrint, so the captured lines are the log file's
  /// contents for these tests (AppLogger is never init()ed here).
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
    // home_widget is mocked; the native_notifications channel is
    // deliberately left WITHOUT a handler: that is the background
    // isolate's state under test.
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

  test(
    'scheduleAll with an unregistered channel logs the failure and persists the batch',
    () async {
      final times = await PrayerService.getPrayerTimesForDateStatic(today);
      expect(times, isNotNull);

      final logged = await captureLog(
        () => NotificationService.scheduleAll(
          times!,
          isUserAction: false,
          nowOverride: today,
        ),
      );

      // The failure must be visible, not a silent success.
      expect(
        logged.any((l) => l.contains('event=native_channel_unavailable')),
        isTrue,
        reason: 'A background isolate has no native_notifications handler.',
      );
      final flushFailures = logged
          .where((l) => l.contains('event=native_batch_flush_failed'))
          .toList();
      expect(flushFailures, hasLength(1));
      final count = RegExp(
        r'alarm_count=(\d+)',
      ).firstMatch(flushFailures.single)?.group(1);
      expect(int.tryParse(count ?? ''), greaterThan(0));
      expect(
        logged.any((l) => l.contains('event=native_batch_flush_succeeded')),
        isFalse,
        reason: 'Nothing was scheduled, so no success may be claimed.',
      );

      // The batch survives the dying isolate for a foreground replay.
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(pendingBatchKey);
      expect(raw, isNotNull);
      final pending = (jsonDecode(raw!) as List)
          .map((a) => Map<String, dynamic>.from(a as Map))
          .toList();
      expect(pending, isNotEmpty);
      expect(pending.every((a) => a['id'] is int), isTrue);
    },
  );

  test(
    'a foreground rebuild replays the persisted batch and clears it',
    () async {
      final times = await PrayerService.getPrayerTimesForDateStatic(today);
      expect(times, isNotNull);

      await captureLog(
        () => NotificationService.scheduleAll(
          times!,
          isUserAction: false,
          nowOverride: today,
        ),
      );
      final prefs = await SharedPreferences.getInstance();
      final pending = (jsonDecode(prefs.getString(pendingBatchKey)!) as List)
          .map((a) => Map<String, dynamic>.from(a as Map))
          .toList();
      final pendingIds = pending.map((a) => a['id'] as int).toSet();
      expect(pendingIds, isNotEmpty);

      // Foreground: the channel exists now.
      final flushed = <Map<String, dynamic>>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(native, (call) async {
            if (call.method == 'scheduleAlarms') {
              flushed.addAll(
                (call.arguments['alarms'] as List).map(
                  (a) => Map<String, dynamic>.from(a as Map),
                ),
              );
            }
            return null;
          });

      final logged = await captureLog(
        () => NotificationService.scheduleAll(
          times!,
          isUserAction: true,
          nowOverride: today,
        ),
      );

      final flushedIds = flushed.map((a) => a['id'] as int).toSet();
      expect(
        flushedIds.containsAll(pendingIds),
        isTrue,
        reason: 'The persisted batch must be delivered, not dropped.',
      );
      expect(
        logged.any((l) => l.contains('event=native_batch_flush_succeeded')),
        isTrue,
      );
      expect(prefs.getString(pendingBatchKey), isNull);
    },
  );
}
