import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('notification small icons', () {
    const kotlinDir = 'android/app/src/main/kotlin/app/ibad_al_rahmann';
    const drawableDir = 'android/app/src/main/res/drawable';
    const goldDir = 'android/app/src/main/res/drawable-xxxhdpi';

    test('only the persistent bar uses the launcher icon as small icon', () {
      final hijri =
          File('$kotlinDir/HijriSyncWorker.kt').readAsStringSync();
      expect(hijri, isNot(contains('setSmallIcon(R.mipmap.launcher_icon)')),
          reason: 'Hijri uses its coloured gold ic_stat_hijri image');
      final service =
          File('$kotlinDir/PrayerNotificationService.kt').readAsStringSync();
      expect(
          '.setSmallIcon(R.mipmap.launcher_icon)'.allMatches(service).length,
          1,
          reason: 'launcher PNG only for the persistent bar');
      final backup =
          File('lib/services/backup_service.dart').readAsStringSync();
      expect(backup, contains("'@drawable/ic_stat_drive'"));
      expect(backup, isNot(contains('@mipmap/launcher_icon')));
    });

    test('every ic_stat drawable referenced exists as a coloured gold PNG', () {
      final referenced = <String>{};
      for (final path in [
        '$kotlinDir/PrayerNotificationService.kt',
        '$kotlinDir/HijriSyncWorker.kt',
        'android/app/src/main/AndroidManifest.xml',
        'lib/services/backup_service.dart',
        'lib/main.dart',
        'lib/core/helpers/app_initializer.dart',
      ]) {
        final source = File(path).readAsStringSync();
        for (final match
            in RegExp(r'ic_stat_[a-z_]+').allMatches(source)) {
          referenced.add(match.group(0)!);
        }
      }
      expect(referenced.length, greaterThanOrEqualTo(20));
      for (final name in referenced) {
        // Yousef 2026-12-20: coloured gold images for every type,
        // not alpha silhouettes (Samsung showed those white).
        final file = File('$goldDir/$name.png');
        expect(file.existsSync(), isTrue, reason: '$name.png missing');
        expect(File('$drawableDir/$name.xml').existsSync(), isFalse,
            reason: '$name silhouette vector must be gone');
        final bytes = file.readAsBytesSync();
        expect(bytes.length, greaterThan(1000), reason: '$name is a real image');
        expect(bytes.sublist(1, 4), [0x50, 0x4E, 0x47], reason: '$name PNG');
      }
    });

    test('salawat small icon is calligraphy, not a bell', () {
      final service =
          File('$kotlinDir/PrayerNotificationService.kt').readAsStringSync();
      expect(service, contains('R.drawable.ic_stat_salawat'));
      expect(File('$goldDir/ic_stat_salawat.png').existsSync(), isTrue,
          reason: 'salawat gold calligraphy image, never a bell');
    });

    test('small icons carry the metallic-gold accent', () {
      // Yousef 2026-12-19: gold, not white. setColor tints the shade
      // header icon; the status-bar glyph stays system monochrome.
      final service =
          File('$kotlinDir/PrayerNotificationService.kt').readAsStringSync();
      expect(service, contains('const val NOTIFICATION_GOLD'));
      expect('setColor(NOTIFICATION_GOLD)'.allMatches(service).length, 4,
          reason: 'persistent, group, general and foreground builders');
      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest,
          contains('com.google.firebase.messaging.default_notification_color'));
      expect(manifest, contains('@color/notification_gold'));
      final color =
          File('android/app/src/main/res/values/notification_color.xml')
              .readAsStringSync();
      expect(color, contains('#C9A84C'));
    });

    test('FCM default icon and audio icon are wired', () {
      final manifest =
          File('android/app/src/main/AndroidManifest.xml')
              .readAsStringSync();
      expect(
        manifest,
        contains('com.google.firebase.messaging.default_notification_icon'),
      );
      expect(manifest, contains('@drawable/ic_stat_fcm'));
      for (final path in ['lib/main.dart', 'lib/core/helpers/app_initializer.dart']) {
        expect(
          File(path).readAsStringSync(),
          contains("androidNotificationIcon: 'drawable/ic_stat_audio'"),
        );
      }
    });

    test('large notification image mapping is unchanged', () {
      final service =
          File('$kotlinDir/PrayerNotificationService.kt').readAsStringSync();
      for (final large in [
        '"ic_sabah"',
        '"ic_masaa"',
        '"ic_fasting"',
        '"ic_wird"',
        '"ic_salawat"',
        '"ic_jumuah"',
        '"ic_fajr"',
        '"ic_dhuhr"',
        '"ic_asr"',
        '"ic_maghrib"',
        '"ic_isha"',
        '"ic_jumuah_prayer"',
      ]) {
        expect(service, contains(large), reason: 'large icon $large kept');
      }
    });
    test('persistent/general/FCM/group small icons are the app logo', () {
      final service =
          File('$kotlinDir/PrayerNotificationService.kt').readAsStringSync();
      // Group summary always carries the logo icon, prayer group included.
      expect(service, contains('.setSmallIcon(R.drawable.ic_stat_general)'));
      expect(
        service,
        isNot(contains('isPrayerGroup) R.drawable.ic_stat_prayer')),
      );
      List<int>? logoBytes;
      for (final name in ['persistent', 'general', 'fcm']) {
        final bytes = File('$goldDir/ic_stat_$name.png').readAsBytesSync();
        logoBytes ??= bytes;
        expect(bytes, logoBytes, reason: '$name shares the gold logo image');
      }
    });

  });
}