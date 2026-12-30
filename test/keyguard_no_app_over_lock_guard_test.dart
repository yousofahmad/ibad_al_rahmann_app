import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('nothing draws over the keyguard (2026-12-30)', () {
    late String manifest;
    late String mainActivity;
    late String salati;
    late String ayah;
    late String notificationService;

    setUpAll(() {
      String read(String path) => File(path).readAsStringSync();
      manifest = read('android/app/src/main/AndroidManifest.xml');
      mainActivity = read(
        'android/app/src/main/kotlin/app/ibad_al_rahmann/MainActivity.kt',
      );
      salati = read(
        'android/app/src/main/kotlin/app/ibad_al_rahmann/'
        'PrayerFocusOverlay.kt',
      );
      ayah = read(
        'android/app/src/main/kotlin/app/ibad_al_rahmann/NekhtemOverlay.kt',
      );
      notificationService = read(
        'android/app/src/main/kotlin/app/ibad_al_rahmann/'
        'PrayerNotificationService.kt',
      );
    });

    test('MainActivity never shows when locked or turns screen on', () {
      expect(manifest, contains('android:showWhenLocked="false"'));
      expect(manifest, contains('android:turnScreenOn="false"'));
      expect(manifest, isNot(contains('android:showWhenLocked="true"')));
      expect(manifest, isNot(contains('android:turnScreenOn="true"')));
      expect(mainActivity, contains('setShowWhenLocked(false)'));
      expect(mainActivity, contains('setTurnScreenOn(false)'));
    });

    test('overlay windows carry no show-when-locked flag', () {
      for (final source in [salati, ayah]) {
        expect(source, isNot(contains('LayoutParams.FLAG_SHOW_WHEN_LOCKED')));
        expect(source, contains('inKeyguardRestrictedInputMode'));
        expect(source, contains('isDeviceLocked'));
      }
    });

    test('adhan full-screen intent is gated on keyguard showing', () {
      expect(
        notificationService,
        contains('keyguard_showing_no_app_over_lock'),
      );
      expect(notificationService, contains('inKeyguardRestrictedInputMode'));
    });
  });
}
