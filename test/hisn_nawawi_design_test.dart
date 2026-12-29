import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Hisn al-Muslim + Arba'in Nawawi redesign (Yousef 2026-12-20):
// metallic header, GoldCard inner glow per title card, filled
// number badge, readable deep gold on light.
void main() {
  for (final path in [
    'lib/screens/hisn_muslim_screen.dart',
    'lib/screens/nawawi_screen.dart',
  ]) {
    test('$path metallic header + glowing cards', () {
      final src = File(path).readAsStringSync();
      expect(src, contains('AppTokens.goldMetal1')); // metallic stops
      expect(src, contains('AppTokens.goldMetal2'));
      expect(src, contains('GoldCard('));
      expect(src, isNot(contains('return Card(')));
      // Filled badge with dark text, not pale-on-transparent.
      expect(src, contains('AppTokens.goldBright'));
      expect(src, contains('AppTokens.warmBlack'));
      // Readable gold on light.
      expect(src, contains('AppTokens.goldOnLight'));
      // Old flat header gradient gone.
      expect(src, isNot(contains('0xFF7A5A00')));
    });
  }
}
