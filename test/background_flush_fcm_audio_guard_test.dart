import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String read(String path) => File(path).readAsStringSync();

void main() {
  test('background batch flushes immediately via prefs listener', () {
    final app = read(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/MainApplication.kt',
    );
    expect(app, contains('registerOnSharedPreferenceChangeListener'));
    expect(app, contains('PendingNativeWorkFlusher.REBUILD_REQUESTED_KEY'));
    expect(app, contains('PendingNativeWorkFlusher.PENDING_BATCH_KEY'));
    expect(app, contains('"prefs_flag_changed"'));
    // Crash reason survives even when the uncaught handler never ran.
    expect(app, contains('getHistoricalProcessExitReasons'));
    expect(app, contains('previous_process_exit'));
  });

  test('missing channel is logged once per isolate, not per call', () {
    final service = read('lib/services/notification_service.dart');
    expect(service, contains('_nativeUnavailableLogged'));
    expect(service, contains('further_calls_suppressed'));
  });

  test('FCM initializes Firebase before touching messaging', () {
    final fcm = read('lib/services/fcm_service.dart');
    final initAt = fcm.indexOf('Firebase.initializeApp');
    final messagingAt = fcm.indexOf('FirebaseMessaging.onBackgroundMessage');
    expect(initAt, greaterThan(-1));
    expect(initAt, lessThan(messagingAt));
  });

  test('background audio initializes before runApp creates players', () {
    final main = read('lib/main.dart');
    final audioAt = main.indexOf('JustAudioBackground.init');
    final runAppAt = main.indexOf('QuranPlayerCubit()');
    expect(audioAt, greaterThan(-1));
    expect(audioAt, lessThan(runAppAt));
    final manifest = read('android/app/src/main/AndroidManifest.xml');
    expect(manifest, contains('FOREGROUND_SERVICE_MEDIA_PLAYBACK'));
  });

  test('per-second routine logs do not flood the unified log', () {
    final prayer = read('lib/services/prayer_service.dart');
    expect(prayer, isNot(contains('"getHijriWithOffset() [')));
    final khatma = read('lib/features/wird/bloc/khatma_cubit.dart');
    expect(khatma, isNot(contains('"getDaysLate(')));
  });

  test('silence scheduler always leaves a log line', () {
    final silence = read(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/PrayerSilenceScheduler.kt',
    );
    expect(silence, contains('event=silence_not_scheduled'));
    expect(silence, contains('event=silence_scheduled'));
  });
}
