import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String read(String path) => File(path).readAsStringSync();

void main() {
  test('Android SDK floor and permission model stay explicit', () {
    final gradle = read('android/app/build.gradle.kts');
    final manifest = read('android/app/src/main/AndroidManifest.xml');
    expect(gradle, contains('minSdk = 24'));
    expect(gradle, contains('targetSdk = 37'));
    expect(manifest, contains('SCHEDULE_EXACT_ALARM'));
    expect(manifest, contains('android:maxSdkVersion="32"'));
    expect(manifest, contains('USE_EXACT_ALARM'));
    expect(manifest, isNot(contains('FOREGROUND_SERVICE_DATA_SYNC')));
    expect(manifest, contains('enableOnBackInvokedCallback'));
    expect(manifest, contains('.PrayerWidgetProvider'));
  });

  test('unlock receivers are not exported and FSI is checked', () {
    // Case 35: ONE unlock-receiver owner — MainApplication only.
    const appPath =
        'android/app/src/main/kotlin/app/ibad_al_rahmann/MainApplication.kt';
    expect(read(appPath), contains('RECEIVER_NOT_EXPORTED'), reason: appPath);
    expect(
      read(appPath),
      isNot(contains('RECEIVER_EXPORTED')),
      reason: appPath,
    );
    for (final path in [
      'android/app/src/main/kotlin/app/ibad_al_rahmann/PrayerNotificationService.kt',
      'android/app/src/main/kotlin/app/ibad_al_rahmann/ScreenUnlockService.kt',
    ]) {
      expect(
        read(path),
        isNot(contains('registerReceiver')),
        reason: '$path must not register its own unlock receiver',
      );
    }
    final plugin = read(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/BackgroundMethodChannelPlugin.kt',
    );
    expect(plugin, contains('canUseFullScreenIntent'));
    expect(plugin, contains('ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT'));
  });

  test('FileProvider paths stay narrow', () {
    final paths = read('android/app/src/main/res/xml/file_paths.xml');
    expect(paths, isNot(contains('external-path')));
    expect(paths, contains('cache-path'));
  });
}
