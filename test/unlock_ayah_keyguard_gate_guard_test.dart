import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('unlock ayah keyguard gate (2026-12-30)', () {
    late String receiver;
    late String overlay;

    setUpAll(() {
      receiver = File(
        'android/app/src/main/kotlin/app/ibad_al_rahmann/'
        'ScreenUnlockReceiver.kt',
      ).readAsStringSync();
      overlay = File(
        'android/app/src/main/kotlin/app/ibad_al_rahmann/'
        'NekhtemOverlay.kt',
      ).readAsStringSync();
    });

    test('SCREEN_ON never shows directly, only a gated recheck', () {
      expect(receiver, contains('screen_on_waiting_unlock'));
      expect(receiver, contains('scheduleUnlockRecheck'));
      expect(receiver, contains('outcome=still_locked'));
      expect(receiver, isNot(contains('ACTION_SCREEN_ON && !keyguardLocked')));
    });

    test('gate is keyguard-showing, not isKeyguardLocked alone', () {
      for (final source in [receiver, overlay]) {
        expect(source, contains('inKeyguardRestrictedInputMode'));
        expect(source, contains('isDeviceLocked'));
        expect(source, contains('keyguard_showing'));
      }
    });

    test('overlay window never draws over the lock screen', () {
      expect(
        overlay,
        isNot(contains('LayoutParams.FLAG_SHOW_WHEN_LOCKED')),
      );
      expect(overlay, contains('hidden_for_keyguard'));
      expect(overlay, contains('reason=keyguard_not_dismissed'));
    });
  });
}
