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

    test('adaptive icon background stays transparent', () {
      final bg = File('android/app/src/main/res/values/ic_launcher_background.xml')
          .readAsStringSync();
      expect(bg, contains('#00000000'));
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('adaptive_icon_background: "#00000000"'));
      // Dark splash surface is pure black, never grey.
      expect(pubspec, isNot(contains('#121212')));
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
