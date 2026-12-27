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

  test('flusher runs without Dart: process, service tick, boot, midnight', () {
    expect(
      read('$kt/MainApplication.kt'),
      contains('PendingNativeWorkFlusher.flush(this, "app_process_start")'),
    );
    expect(
      read('$kt/PrayerNotificationService.kt'),
      contains('"persistent_service_tick"'),
    );
    final receiver = read('$kt/AlarmReceiver.kt');
    expect(
      receiver,
      contains('PendingNativeWorkFlusher.flush(context, "boot")'),
    );
    expect(receiver, contains('"midnight_refresh"'));
  });

  test('rescheduleToday is implemented natively', () {
    expect(
      read('$kt/BackgroundMethodChannelPlugin.kt'),
      contains('"rescheduleToday" ->'),
    );
  });

  test('Dart persists rebuild and native applies it (case 38)', () {
    final src = read('lib/services/notification_service.dart');
    expect(src, contains("native_rebuild_requested_v1"));
    expect(src, contains('setBool(_nativeRebuildRequestedKey, true)'));
    // Native is the sole applier: Dart persists cancels+batch and
    // invokes applyPendingNativeWork; no direct scheduleAlarms
    // flush racing the native cancel pass.
    expect(src, contains('applyPendingNativeWork'));
    expect(src, contains('_deferredCancelIds'));
  });

  test('nonce + pending cancels make the watcher fire and apply', () {
    // 2026-12-23: flag already true + identical batch JSON meant the
    // SharedPreferences listener never fired; salawat 501-id cancel
    // failed on every rebuild and was never applied.
    final dart = read('lib/services/notification_service.dart');
    expect(dart, contains('native_work_nonce_v1'));
    expect(dart, contains('_bumpNativeWorkNonce'));
    expect(dart, contains('pending_cancel_alarm_ids_v1'));
    expect(dart, contains('_persistPendingCancels'));
    expect(dart, contains('salawat_legacy_cancel_done_v1'));
    final flusher = read('$kt/PendingNativeWorkFlusher.kt');
    expect(flusher, contains('flutter.pending_cancel_alarm_ids_v1'));
    expect(flusher, contains('flutter.native_work_nonce_v1'));
    expect(flusher, contains('cancelled_count'));
    final app = read('$kt/MainApplication.kt');
    expect(app, contains('NATIVE_WORK_NONCE_KEY'));
    expect(app, contains('pending_work_poll'));
  });
}
