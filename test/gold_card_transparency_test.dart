import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

/// Yousef (2026-12-18): card artwork backgrounds are transparent so the
/// GoldCard inner glow shows through; the glow itself stays on all cards.
/// Large notification images are full backgrounds and stay opaque.
void main() {
  test('gold card artwork corners are transparent', () async {
    for (final name in [
      'gold_worship',
      'gold_mushaf',
      'gold_azkar_morning',
      'gold_azkar_evening',
      'gold_azkar_after_prayer',
      'gold_azkar_ruqyah',
      'gold_hub_azkar',
      'gold_hub_fasting',
      'gold_hub_time_for_allah',
      'gold_hub_occasions',
      'gold_hub_salawat',
    ]) {
      final bytes = File('assets/images/$name.webp').readAsBytesSync();
      final codec = await ui.instantiateImageCodec(bytes);
      final image = (await codec.getNextFrame()).image;
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final px = data!.buffer.asUint8List();
      int alphaAt(int x, int y) => px[(y * image.width + x) * 4 + 3];
      for (final (x, y) in [
        (2, 2),
        (image.width - 3, 2),
        (2, image.height - 3),
        (image.width - 3, image.height - 3),
      ]) {
        expect(alphaAt(x, y), lessThan(10), reason: '$name corner $x,$y');
      }
    }
  });
}
