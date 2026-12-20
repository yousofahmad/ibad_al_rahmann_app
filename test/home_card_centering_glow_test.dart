import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('home grid content expands full width and centres', () {
    final s = File('lib/screens/home_screen.dart').readAsStringSync();
    expect(s, contains('child: SizedBox.expand('));
    expect(s, contains('crossAxisAlignment: CrossAxisAlignment.center'));
  });
  test('GoldCard glow mostly inside, faint outer shadow', () {
    final s = File('lib/core/design/widgets/gold_card.dart').readAsStringSync();
    expect(s, contains('alpha: 0.10'));
    expect(s, isNot(contains('alpha: 0.34')));
    expect(s, contains('GoldInnerGlow'));
  });
  test('home late warning glows same red, not gold', () {
    final home = File('lib/screens/home_screen.dart').readAsStringSync();
    expect(home, contains('color: isDelayed ? Colors.redAccent : null'));
    final glow = File(
      'lib/core/design/widgets/gold_card.dart',
    ).readAsStringSync();
    expect(glow, contains('final Color? color;'));
    expect(glow, contains('glow.withValues'));
  });
  test('More menu buttons use GoldCard like home/settings', () {
    final s = File('lib/screens/more_screen.dart').readAsStringSync();
    expect(s, contains('return GoldCard('));
  });
}
