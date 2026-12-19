import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

double _contrast(int a, int b) {
  double lum(int c) {
    double f(int v) {
      final x = v / 255;
      return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4).toDouble();
    }
    return 0.2126 * f((c >> 16) & 0xFF) +
        0.7152 * f((c >> 8) & 0xFF) +
        0.0722 * f(c & 0xFF);
  }
  final x = lum(a), y = lum(b);
  return (max(x, y) + 0.05) / (min(x, y) + 0.05);
}

void main() {
  final kt = File(
    'android/app/src/main/kotlin/app/ibad_al_rahmann/PrayerFocusOverlay.kt',
  ).readAsStringSync();
  final modal = File(
    'lib/screens/widgets/prayer_alert_modal.dart',
  ).readAsStringSync();

  test('native صليت metallic + dark text, ذكرني dark secondary', () {
    expect(kt, contains('METALLIC_PRIMARY_BG, METALLIC_ON_GOLD'));
    expect(kt, contains('SECONDARY_DARK_BG, SECONDARY_BRIGHT_GOLD'));
    // The gold-on-gold root cause: shade() must keep alpha.
    expect(kt, contains('Color.argb(Color.alpha(color), r, g, b)'));
    expect(kt, isNot(contains('snoozeBg')));
  });

  test('status colours keep meaning', () {
    expect(kt, contains('0xFF2E7D32'));
    expect(kt, contains('0xFFD84315'));
  });

  test('dart modal ذكرني is the secondary button, not transparent gold', () {
    expect(modal, contains('MetallicOutlinedButton('));
    expect(modal, isNot(contains('Colors.grey : goldColor')));
  });

  test('measured contrast passes 4.5:1 on every stop', () {
    for (final stop in [0xBF953F, 0xFCF6BA, 0xB38728, 0xFBF5B7, 0xAA771C]) {
      expect(_contrast(0x0F1520, stop), greaterThanOrEqualTo(4.5));
    }
    for (final stop in [0x2A1D0B, 0x171006, 0x0A0703, 0x3A2810]) {
      expect(_contrast(0xE9CE85, stop), greaterThanOrEqualTo(4.5));
    }
  });
}
