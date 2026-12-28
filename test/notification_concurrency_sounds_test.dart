import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String read(String path) => File(path).readAsStringSync();
const kt = 'android/app/src/main/kotlin/app/ibad_al_rahmann';

void main() {
  group('overlay concurrency (Salati / ayah / salawat)', () {
    test('ayah above Salati with transparent scrim, no parking queue', () {
      // Cases 29/30 (2026-12-27): the unlock ayah sits ABOVE
      // صلاتي; the parking queue is gone.
      final coord = read('$kt/OverlayCoordinator.kt');
      expect(coord, contains('onSalatiClosed'));
      expect(coord, contains('onSalatiWindowAdded'));
      expect(coord, contains('NekhtemOverlay.bringAboveSalati'));
      expect(coord, contains('setScrimTransparentForSalati'));
      expect(coord, isNot(contains('NekhtemOverlay.showOnUnlock')));
      final nekhtem = read('$kt/NekhtemOverlay.kt');
      expect(nekhtem, contains('PrayerFocusOverlay.isShowing()'));
      expect(nekhtem, isNot(contains('OverlayCoordinator.markAyahPending')));
      final salati = read('$kt/PrayerFocusOverlay.kt');
      expect(salati, contains('fun isShowing()'));
      expect(salati, contains('OverlayCoordinator.onSalatiShowing'));
      expect(salati, contains('OverlayCoordinator.onSalatiClosed'));
    });

    test('salawat defers instead of overlapping adhan/Salati', () {
      final unlock = read('$kt/ScreenUnlockReceiver.kt');
      expect(unlock, contains('NotificationQueueManager.isAudioPlaying'));
      expect(unlock, contains('scheduleDeferredSalawat'));
    });
  });

  group('notification sound queue', () {
    test('non-adhan queued, adhan preempts and re-queues interrupted', () {
      final q = read('$kt/NotificationQueueManager.kt');
      expect(q, contains('enqueueLocked(context, request)'));
      expect(q, contains('enqueueLocked(context, current.copy(timestamp = System.currentTimeMillis()))'));
      expect(q, contains('10 * 60 * 1000L')); // stale expiry
      // No separate STOP racing the adhan PLAY.
      expect(q, isNot(contains('stopCurrentAudio')));
    });
  });

  group('non-adhan sounds stay original / custom, adhan separate', () {
    test('policy sanitizes muezzin ids to the original sound', () {
      final policy = read('$kt/NonAdhanSoundPolicy.kt');
      expect(policy, contains('"pre_fajr"'));
      expect(policy, contains('"iqama"'));
      expect(policy, contains('CUSTOM_PREFIX'));
      expect(policy, isNot(contains('"nafis"')));
      final receiver = read('$kt/AlarmReceiver.kt');
      expect(receiver, contains('NonAdhanSoundPolicy.sanitize'));
      final scheduler = read('$kt/NativePrayerScheduler.kt');
      expect(scheduler, contains('NonAdhanSoundPolicy.sanitize(preSoundRaw'));
      expect(scheduler, contains('NonAdhanSoundPolicy.sanitize(iqamaSoundRaw'));
      expect(scheduler, contains('_custom_path'));
    });

    test('pre/iqama picker is non-adhan with add-my-sound, adhan muezzin', () {
      final alarms = read('lib/screens/prayer_alarms_screen.dart');
      expect(alarms, contains('_openNonAdhanSoundPicker'));
      expect(alarms, contains("_openSoundPicker('adhan_sound_"));
      final picker = read('lib/screens/non_adhan_sound_picker_screen.dart');
      expect(picker, contains('إضافة صوت من عندي'));
      expect(picker, contains('custom_sounds'));
      expect(picker, contains('_custom_path'));
      expect(picker, isNot(contains('MuezzinSelectionScreen')));
    });
  });

  group('voice-note earpiece interruption', () {
    test('prayer sounds pin speaker+headset and settle focus', () {
      final svc = read('$kt/PrayerNotificationService.kt');
      expect(svc, contains('routeSpeakerAndHeadset = forceSpeaker || isPrayerAdhanSound'));
      expect(svc, contains('MODE_IN_COMMUNICATION'));
      expect(svc, contains('Audio start settling for voice-communication route'));
      expect(svc, contains('AUDIOFOCUS_LOSS_TRANSIENT'));
      expect(svc, contains('AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK'));
      expect(svc, contains('Audio focus gained'));
      expect(svc, contains('speakerphone restored'));
    });
  });
}
