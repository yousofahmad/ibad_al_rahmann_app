import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Play Console performance alerts (2026-12-28): notification artwork
/// stays full quality at Yousef's instruction, R8 full mode stays
/// pinned, and the Android 15 deprecated bar-colour APIs stay out.
void main() {
  test('BitmapFactory only decodes through the full-quality helper', () {
    final kotlin = Directory('android/app/src/main/kotlin')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.kt'));
    for (final file in kotlin) {
      if (file.path.endsWith('BitmapDecode.kt')) continue;
      expect(
        file.readAsStringSync().contains('BitmapFactory'),
        isFalse,
        reason: '${file.path} must use BitmapDecode',
      );
    }
    final helper = File(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/BitmapDecode.kt',
    ).readAsStringSync();
    expect(helper, contains('decodeResourceFullQuality'));
    expect(helper, contains('inJustDecodeBounds'));
    expect(helper.contains('inSampleSize'), isFalse);
    expect(helper.contains('LARGE_ICON_MAX_PX'), isFalse);
    expect(helper.contains('Downsampled'), isFalse);
  });

  test('R8 full mode and resource shrinking stay enabled', () {
    final props = File('android/gradle.properties').readAsStringSync();
    expect(props, contains('android.enableR8.fullMode=true'));
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    expect(gradle, contains('isMinifyEnabled = true'));
    expect(gradle, contains('isShrinkResources = true'));
    final proguard = File('android/app/proguard-rules.pro').readAsStringSync();
    expect(proguard.contains('-keep class io.flutter.**'), isFalse);
  });

  test('no deprecated Android 15 bar colours in Dart', () {
    final dart = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final file in dart) {
      final source = file.readAsStringSync();
      expect(source.contains('statusBarColor:'), isFalse, reason: file.path);
      expect(
        source.contains('systemNavigationBarColor:'),
        isFalse,
        reason: file.path,
      );
    }
  });
}
