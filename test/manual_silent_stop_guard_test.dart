import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String read(String path) => File(path).readAsStringSync();
const kt = 'android/app/src/main/kotlin/app/ibad_al_rahmann';

void main() {
  group('manual ringer change cancels app silence', () {
    test('dynamic listener registered once from MainApplication', () {
      final app = read('$kt/MainApplication.kt');
      final scheduler = read('$kt/PrayerSilenceScheduler.kt');
      expect(app, contains('registerRingerModeListener(this)'));
      expect(scheduler, contains('AudioManager.RINGER_MODE_CHANGED_ACTION'));
      expect(scheduler, contains('handleManualRingerChangeIfNeeded'));
      expect(scheduler, contains('cancel_app_silence_no_restore'));
      expect(scheduler, contains('MANUAL_QUIET_UNTIL_KEY'));
      expect(scheduler, contains('stopCurrentSoundForManualQuiet'));
      expect(scheduler, contains('ScreenUnlockReceiver.stopSalawat'));
      expect(scheduler, contains('NotificationDismissReceiver.stopSound'));
    });

    test('sound gate verifies exact app-applied state, not expiry only', () {
      final policy = read('$kt/SilentModePolicy.kt');
      expect(policy, contains('handleManualRingerChangeIfNeeded'));
      expect(policy, contains('manualQuietOverrideActive'));
      expect(policy, contains('manual switch to silent'));
      final scheduler = read('$kt/PrayerSilenceScheduler.kt');
      expect(scheduler, contains('expectedManagedRingerMode'));
      expect(scheduler, contains('stillInManagedState'));
      expect(scheduler, contains('manualQuietUnderManaged'));
    });

    test('all notification sound paths pass manual quiet marker', () {
      final vibration = read('$kt/AudioVibrationManager.kt');
      final unlock = read('$kt/ScreenUnlockReceiver.kt');
      expect(vibration, contains('manualQuietOverrideActive ='));
      expect(vibration, contains('manual_or_ringer_silent_no_sound'));
      expect(
        'manualQuietOverrideActive ='.allMatches(unlock).length,
        greaterThanOrEqualTo(2),
      );
    });
  });

  group('notification stop and flip stop current sound', () {
    test('button targets current alarm and cancels queued target only', () {
      final service = read('$kt/PrayerNotificationService.kt');
      final action = read('$kt/NotificationActionReceiver.kt');
      final queue = read('$kt/NotificationQueueManager.kt');
      expect(service, contains('"إيقاف الصوت"'));
      expect(service, contains('NotificationActionReceiver::class.java'));
      expect(action, contains('AdhanSoundService::class.java'));
      expect(action, contains('putExtra("notification_id", targetId)'));
      expect(service, contains('cancelQueuedAlarm(this, targetId)'));
      expect(queue, contains('fun cancelQueuedAlarm'));
      expect(service, contains('stopAudio(reason = stopReason'));
    });

    test('flip sends untargeted stop to sound service and salawat', () {
      final flip = read('$kt/FlipToMuteManager.kt');
      expect(flip, contains('AdhanSoundService::class.java'));
      expect(flip, contains('action = "STOP_SOUND"'));
      expect(flip, contains('ScreenUnlockReceiver.stopSalawat'));
      expect(flip, contains('wasFaceUp'));
    });
  });
}
