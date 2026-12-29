import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('qibla page uses metallic gold theme in every state', () {
    final compass = File(
      'lib/features/qiblah/qiblah_compass.dart',
    ).readAsStringSync();
    final painter = File(
      'lib/features/qiblah/custom_compass.dart',
    ).readAsStringSync();
    final screen = File(
      'lib/features/qiblah/qiblah_screen.dart',
    ).readAsStringSync();
    final all = '$compass\n$painter\n$screen';

    // No teal/green/grey/white-dial leftovers in any qibla state.
    expect(all.contains('AppColors.green'), isFalse);
    expect(all.contains('Colors.grey'), isFalse);
    expect(all.contains('0xFF4CAF50'), isFalse);
    expect(painter.contains('Colors.white'), isFalse);

    // Permission/unsupported panel: gold card + metallic buttons.
    expect(compass.contains('GoldCard('), isTrue);
    expect(compass.contains('MetallicButton('), isTrue);
    expect(compass.contains('MetallicOutlinedButton('), isTrue);

    // Dial: metallic frame, warm-black/cream face, gold ticks.
    expect(painter.contains('AppTokens.goldPale'), isTrue);
    expect(painter.contains('AppTokens.darkSurfaceWarm'), isTrue);
    expect(painter.contains('AppTokens.cream'), isTrue);

    // Header: metallic gradient, not flat gold.
    expect(screen.contains('MetallicGold.gradient()'), isTrue);
  });
}
