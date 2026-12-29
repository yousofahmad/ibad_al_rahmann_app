import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String read(String path) => File(path).readAsStringSync();
const kt = 'android/app/src/main/kotlin/app/ibad_al_rahmann';

void main() {
  group('gentle single vibration (Yousef 2026-12-29)', () {
    test('central pattern is one short low-amplitude pulse, no repeat', () {
      final manager = read('$kt/AudioVibrationManager.kt');
      expect(manager, contains('GENTLE_VIBRATION_MS = 220L'));
      expect(manager, contains('GENTLE_VIBRATION_AMPLITUDE = 110'));
      expect(manager, contains('createOneShot('));
      expect(manager, contains('"gentle_single"'));
      expect(manager, isNot(contains('500, 300, 500')));
      expect(manager, isNot(contains('createWaveform')));
      // Vibrate-mode rules untouched: silent/DND-none never vibrate.
      expect(manager, contains('SilentModePolicy.vibrationAllowed'));
      expect(manager, contains('RINGER_MODE_VIBRATE'));
    });

    test('channels with vibration use the gentle pattern', () {
      final main = read('$kt/MainActivity.kt');
      final hijri = read('$kt/HijriSyncWorker.kt');
      final manifest = read('android/app/src/main/AndroidManifest.xml');
      expect(main, contains('announcements_channel_v2'));
      expect(main, contains('AudioVibrationManager.GENTLE_VIBRATION_PATTERN'));
      expect(manifest, contains('announcements_channel_v2'));
      expect(hijri, contains('egyptian_hijri_sync_v2'));
      expect(hijri, contains('AudioVibrationManager.GENTLE_VIBRATION_PATTERN'));
    });

    test('in-app vibration is gentle too', () {
      final plugin = read('$kt/BackgroundMethodChannelPlugin.kt');
      expect(plugin, contains('GENTLE_VIBRATION_AMPLITUDE'));
      expect(plugin, isNot(contains('DEFAULT_AMPLITUDE')));
      expect(
        read('lib/screens/time_for_allah_screen.dart'),
        contains('Vibration.vibrate(duration: 350, amplitude: 110)'),
      );
      expect(
        read('lib/features/qiblah/qiblah_compass.dart'),
        contains('Vibration.vibrate(duration: 220, amplitude: 110)'),
      );
    });
  });
}
