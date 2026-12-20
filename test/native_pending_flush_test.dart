import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 2026-12-20 missed-notification report: background-isolate native
/// calls threw MissingPluginException six minutes before Fajr and the
/// persisted batch only replayed on the next foreground rebuild.
/// Pin the native replay contract so it cannot silently regress.
void main() {
  String read(String path) => File(path).readAsStringSync();
  const kt = 'android/app/src/main/kotlin/app/ibad_al_rahmann';

  test('native flusher schedules persisted batch + rebuilds engine', () {
    final src = read('$kt/PendingNativeWorkFlusher.kt');
    expect(src, contains('flutter.pending_native_alarm_batch_v1'));
    expect(src, contains('flutter.native_rebuild_requested_v1'));
    expect(src, contains('MainActivity.scheduleAlarmInternal'));
    expect(src, contains('NativePrayerScheduler.scheduleToday'));
    expect(src, contains('NativeAzkarScheduler.scheduleAzkar'));
    expect(src, contains('pending_native_work_flushed'));
    expect(src, contains('verifyAdhanAlarms'));
  });

  test('flusher runs without Dart: process, service tick, boot, midnight',
      () {
    expect(read('$kt/MainApplication.kt'),
        contains('PendingNativeWorkFlusher.flush(this, "app_process_start")'));
    expect(read('$kt/PrayerNotificationService.kt'),
        contains('"persistent_service_tick"'));
    final receiver = read('$kt/AlarmReceiver.kt');
    expect(receiver, contains('PendingNativeWorkFlusher.flush(context, "boot")'));
    expect(receiver, contains('"midnight_refresh"'));
  });

  test('rescheduleToday is implemented natively', () {
    expect(read('$kt/BackgroundMethodChannelPlugin.kt'),
        contains('"rescheduleToday" ->'));
  });

  test('Dart flags rebuild request when channel unavailable', () {
    final src = read('lib/services/notification_service.dart');
    expect(src, contains("native_rebuild_requested_v1"));
    expect(src, contains('setBool(_nativeRebuildRequestedKey, true)'));
    expect(src, contains('remove(_nativeRebuildRequestedKey)'));
  });
}
