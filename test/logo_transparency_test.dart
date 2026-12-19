import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

/// Yousef (2026-12-17): the logo is مفرّغ — transparent cut-out in every
/// place, no black inside or outside the ring. Only platform-forced
/// exceptions stay opaque: iOS app icons (Apple rejects alpha) and web
/// maskable icons (spec requires a full background).
void main() {
  group('logo transparency', () {
    Future<({int cornerAlpha, int innerAlpha})> alphas(String path) async {
      final bytes = File(path).readAsBytesSync();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final pixels = data!.buffer.asUint8List();
      int alphaAt(int x, int y) => pixels[(y * image.width + x) * 4 + 3];
      return (
        cornerAlpha: alphaAt(0, 0),
        // Inside the ring, above the calligraphy strokes.
        innerAlpha: alphaAt(image.width ~/ 2, (image.height * 0.25).round()),
      );
    }

    test('logo assets are transparent cut-outs', () async {
      for (final path in [
        'assets/images/logo.png',
        'assets/images/logo_splash.png',
        'android/app/src/main/res/drawable/logo.png',
        'android/app/src/main/res/drawable/splash.png',
        'android/app/src/main/res/drawable/android12splash.png',
        'android/app/src/main/res/mipmap-xxxhdpi/launcher_icon.png',
        'android/app/src/main/res/mipmap-xxxhdpi/launcher_icon_foreground.png',
        'web/favicon.png',
        'web/icons/Icon-512.png',
        'ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage@3x.png',
      ]) {
        final result = await alphas(path);
        expect(result.cornerAlpha, 0, reason: '$path corner must be cut out');
        expect(result.innerAlpha, 0,
            reason: '$path inside the ring must be cut out');
      }
    });

    test('logo.svg has no background rect or black disc', () {
      final svg = File('assets/images/logo.svg').readAsStringSync();
      expect(svg, isNot(contains('<rect')));
      expect(svg.toLowerCase(), isNot(contains('#000000')));
      expect(svg, contains('fill="none"')); // the ring
    });

    test('no adaptive icon layer for launchers to fill black', () {
      // Yousef 2026-12-19: launcher icon still showed a black
      // background. The assets were already transparent; launchers
      // (Samsung) fill a transparent adaptive-icon background with
      // black. Ship only the legacy transparent PNG (icon + roundIcon).
      for (final name in ['ic_launcher', 'launcher_icon']) {
        expect(
          File('android/app/src/main/res/mipmap-anydpi-v26/$name.xml')
              .existsSync(),
          isFalse,
          reason: '$name adaptive layer must not return',
        );
      }
      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('android:icon="@mipmap/launcher_icon"'));
      expect(
          manifest, contains('android:roundIcon="@mipmap/launcher_icon"'));
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, isNot(contains('adaptive_icon_background')));
      // Splash surface is pure black in both modes, never grey/white,
      // so the hollow logo never sits in a contrasting box.
      expect(pubspec, isNot(contains('#121212')));
      expect(pubspec, isNot(contains('color: "#ffffff"')));
      final v31 = File('android/app/src/main/res/values-v31/styles.xml')
          .readAsStringSync();
      expect(v31, contains('windowSplashScreenBackground">#000000'));
    });

    test('share logo toggle shows the full cut-out, uncropped', () {
      final source =
          File('lib/screens/share_setup_screen.dart').readAsStringSync();
      final toggle = source.substring(
        source.indexOf('// Logo toggle'),
        source.indexOf('// ── TabBar'),
      );
      expect(toggle, isNot(contains('ClipOval')));
      expect(toggle, contains('fit: BoxFit.contain'));
    });
  });
}
