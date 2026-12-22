import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Gold large notification images approved by Yousef 2026-12-17 («ادمج»)
/// for the types that used to fall back to the generic logo. Prayer
/// large images stay untouched.
void main() {
  group('notification large images', () {
    const kotlinDir = 'android/app/src/main/kotlin/app/ibad_al_rahmann';
    const drawableDir = 'android/app/src/main/res/drawable';

    const newImages = [
      'ic_ruqyah',
      'ic_qadaa',
      'ic_takbeerat',
      'ic_qiyam',
      'ic_shurouq',
      'ic_duha',
      'ic_custom_reminder',
      'ic_hijri',
      'ic_drive',
      'ic_fcm',
      'ic_quran_audio',
    ];

    test('every approved large image exists as a webp drawable', () {
      for (final name in newImages) {
        final file = File('$drawableDir/$name.webp');
        expect(file.existsSync(), isTrue, reason: '$name.webp missing');
        expect(file.lengthSync(), greaterThan(10000),
            reason: '$name.webp suspiciously small');
      }
    });

    test('gold large images are transparent, no black background', () {
      // Yousef 2026-12-22: shurouq/duha backgrounds were black, not
      // transparent; every gold sibling measured the same and was
      // fixed (ruqyah already was). A WebP with an alpha channel
      // carries an ALPH chunk; opaque black-background files do not.
      for (final name in [...newImages, 'ic_azkar_after_prayer']) {
        final bytes = File('$drawableDir/$name.webp').readAsBytesSync();
        expect(String.fromCharCodes(bytes), contains('ALPH'),
            reason: '$name.webp has no alpha channel');
      }
      final art =
          File('assets/images/gold_notif_audio.webp').readAsBytesSync();
      expect(String.fromCharCodes(art), contains('ALPH'),
          reason: 'gold_notif_audio.webp has no alpha channel');
    });

    test('alarm mapping wires each type to its image, logo fallback kept',
        () {
      final service =
          File('$kotlinDir/PrayerNotificationService.kt').readAsStringSync();
      for (final name in [
        'ic_ruqyah',
        'ic_qadaa',
        'ic_takbeerat',
        'ic_qiyam',
        'ic_shurouq',
        'ic_duha',
        'ic_custom_reminder',
        'ic_fcm',
      ]) {
        expect(service, contains('"$name"'), reason: '$name not mapped');
      }
      // Takbeerat (9000..9199) must be matched before the wide salawat
      // range (8000..9500) that used to swallow it.
      expect(
        service.indexOf('"ic_takbeerat"'),
        lessThan(service.indexOf('"ic_salawat"')),
      );
      // Unknown types still fall back to the logo.
      expect(service, contains('else -> "logo"'));
      // Prayer large images unchanged.
      for (final name in [
        'ic_fajr',
        'ic_dhuhr',
        'ic_asr',
        'ic_maghrib',
        'ic_isha',
        'ic_jumuah_prayer',
      ]) {
        expect(service, contains('"$name"'), reason: '$name kept');
      }
    });

    test('hijri, drive and quran audio carry their large image', () {
      final hijri =
          File('$kotlinDir/HijriSyncWorker.kt').readAsStringSync();
      expect(hijri, contains('setLargeIcon'));
      expect(hijri, contains('R.drawable.ic_hijri'));

      final backup =
          File('lib/services/backup_service.dart').readAsStringSync();
      expect(
        backup,
        contains("DrawableResourceAndroidBitmap('@drawable/ic_drive')"),
      );

      const art = "artUri: Uri.parse('asset:///assets/images/"
          "gold_notif_audio.webp')";
      for (final path in [
        'lib/features/quran_audio/logic/quran_player/quran_player_cubit.dart',
        'lib/features/quran/bloc/verse_player/verse_player_cubit.dart',
      ]) {
        expect(File(path).readAsStringSync(), contains(art),
            reason: '$path MediaItem art');
      }
      expect(
        File('assets/images/gold_notif_audio.webp').existsSync(),
        isTrue,
      );
    });
  });
}
