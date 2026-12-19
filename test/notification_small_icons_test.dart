import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('notification small icons', () {
    const kotlinDir = 'android/app/src/main/kotlin/app/ibad_al_rahmann';
    const drawableDir = 'android/app/src/main/res/drawable';

    test('no notification builder uses the launcher icon as small icon', () {
      for (final name in [
        'PrayerNotificationService.kt',
        'HijriSyncWorker.kt',
      ]) {
        final source = File('$kotlinDir/$name').readAsStringSync();
        expect(
          source,
          isNot(contains('setSmallIcon(R.mipmap.launcher_icon)')),
          reason: '$name must use an ic_stat_* silhouette',
        );
      }
      final backup =
          File('lib/services/backup_service.dart').readAsStringSync();
      expect(backup, contains("'@drawable/ic_stat_drive'"));
      expect(backup, isNot(contains('@mipmap/launcher_icon')));
    });

    test('every ic_stat drawable referenced exists as a vector', () {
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
        final file = File('$drawableDir/$name.xml');
        expect(file.existsSync(), isTrue, reason: '$name.xml missing');
        final xml = file.readAsStringSync();
        expect(xml, contains('<vector'), reason: '$name must be a vector');
        expect(xml, contains('android:width="24dp"'));
      }
    });

    test('salawat small icon is calligraphy, not a bell', () {
      final service =
          File('$kotlinDir/PrayerNotificationService.kt').readAsStringSync();
      expect(service, contains('R.drawable.ic_stat_salawat'));
      final salawat = File('$drawableDir/ic_stat_salawat.xml')
          .readAsStringSync();
      expect(salawat, contains('صلى الله عليه وسلم'));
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
      String? logoXml;
      for (final name in ['persistent', 'general', 'fcm']) {
        final xml = File('$drawableDir/ic_stat_$name.xml').readAsStringSync();
        expect(xml, contains('عباد الرحمن'), reason: '$name is the logo');
        expect(xml, contains('android:width="24dp"'));
        logoXml ??= xml;
        expect(xml, logoXml, reason: '$name shares the logo silhouette');
      }
    });

  });
}