import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String read(String path) => File(path).readAsStringSync();

void main() {
  group('always-on bounded diagnostics (Dec 19 2026)', () {
    test('native logging has no disable gate and is size-bounded', () {
      final logger = read(
        'android/app/src/main/kotlin/app/ibad_al_rahmann/NativeLogger.kt',
      );
      expect(logger, isNot(contains('enable_native_logging')));
      expect(logger, contains('MAX_SIZE'));
      expect(logger, contains('MAX_ARCHIVES'));
      expect(logger, contains('MAX_LINE_CHARS'));
      expect(logger, contains('fun logFailure'));
      expect(logger, contains('location=[redacted]'));
      // path_provider documents = getDir("flutter") on disk as
      // app_flutter/ (Android adds the app_ prefix). getDir(
      // "app_flutter") double-prefixes to app_app_flutter/ — the
      // sibling file behind the repeated zero-native-lines reports.
      expect(logger, contains('context.getDir("flutter"'));
      expect(logger, contains('wrongPathLogFiles'));
      expect(
        logger,
        isNot(contains('val dir = File(context.filesDir, "app_flutter")')),
      );

      expect(logger, contains('fun diagnostics'));
    });

    test('more screen offers no logging toggle', () {
      final more = read('lib/screens/more_screen.dart');
      expect(more, isNot(contains('enable_native_logging')));
      expect(more, contains('مفعّل دائمًا'));
    });

    test('global errors and lifecycle are recorded', () {
      final logger = read('lib/services/app_logger.dart');
      expect(logger, contains('installGlobalErrorHandlers'));
      expect(logger, contains('uncaught_flutter_error'));
      expect(logger, contains('uncaught_platform_error'));
      expect(logger, contains('app_open'));
      expect(logger, contains('_maxArchives'));
      final main = read('lib/main.dart');
      expect(main, contains('AppLogger.installGlobalErrorHandlers()'));
      expect(logger, contains('_nativeProbeAndStats'));
      expect(logger, contains('nativeLinesInSharedLog'));
      expect(logger, contains('diagnosticSnapshotSchema=2'));
    });

    test('boot reschedule result and permission results are recorded', () {
      final receiver = read(
        'android/app/src/main/kotlin/app/ibad_al_rahmann/AlarmReceiver.kt',
      );
      expect(receiver, contains('boot_reschedule_finished'));
      expect(receiver, contains('boot_reschedule_step_failed'));
      expect(receiver, contains('device_shutdown'));
      expect(receiver, contains('exact_alarm_permission_changed'));
      final permissions = read('lib/screens/permissions_screen.dart');
      expect(permissions, contains('permission_request_result'));
      final overlay = read('lib/services/overlay_permission_service.dart');
      expect(overlay, contains('permission_settings_open_failed'));
    });

    test('unlock ayah does not depend on USER_PRESENT alone', () {
      final receiver = read(
        'android/app/src/main/kotlin/app/ibad_al_rahmann/'
        'ScreenUnlockReceiver.kt',
      );
      expect(receiver, contains('isKeyguardLocked'));
      expect(receiver, contains('screen_on_recheck'));
      expect(receiver, contains('unlock_signal'));
    });

    test('native uncaught exceptions are recorded before delegating', () {
      final app = read(
        'android/app/src/main/kotlin/app/ibad_al_rahmann/MainApplication.kt',
      );
      expect(app, contains('uncaught_native_exception'));
      expect(app, contains('app_process_started'));
    });
  });
}
