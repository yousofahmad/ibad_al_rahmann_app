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

    test('alert channels carry no system sound or vibration', () {
      // Yousef 2026-12-31: harsh vibration on every notification
      // and the sound twice — the old v14/v1 channels already on
      // the phone kept their system alert (existing channels
      // never change in place), firing on the foreground post
      // and the full re-post beside the MediaPlayer sound.
      final service = read('$kt/PrayerNotificationService.kt');
      expect(
        service,
        contains('SOUND_CHANNEL_ID = "prayer_sound_channel_v15"'),
      );
      expect(
        service,
        contains('SILENT_CHANNEL_ID = "prayer_silent_channel_v2"'),
      );
      expect(
        service,
        contains('deleteNotificationChannel("prayer_sound_channel_v14")'),
      );
      expect(
        service,
        contains('deleteNotificationChannel("prayer_silent_channel_v1")'),
      );
      expect(service, contains('channelHasSound='));
      expect(service, contains('channelShouldVibrate='));
      // Foreground post, placeholder and full notification are
      // all silent: only the player sounds, only the gentle
      // pulse vibrates.
      expect(
        '.setSilent(true)'.allMatches(service).length,
        greaterThanOrEqualTo(3),
      );
      expect(
        '.setVibrate(null)'.allMatches(service).length,
        greaterThanOrEqualTo(3),
      );
      final unlock = read('$kt/ScreenUnlockReceiver.kt');
      expect(unlock, contains('PrayerNotificationService.SILENT_CHANNEL_ID'));
      expect(unlock, isNot(contains('prayer_silent_channel_v1')));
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
