import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Yousef 2026-12-20: wird/Kahf must not be completable manually from
/// حاسب نفسك — tapping shows a GoldPopup explaining and a button to
/// their own window. Guards against the manual toggles coming back.
void main() {
  final src = File('lib/screens/accountability_screen.dart').readAsStringSync();

  test('no manual wird/kahf toggle writes from accountability', () {
    expect(src.contains('_toggleDynamicWird'), isFalse);
    expect(src.contains('_toggleKahf'), isFalse);
    expect(src.contains('setWirdDone'), isFalse);
    expect(src.contains('setKahfDone'), isFalse);
  });

  test('wird and kahf taps show blocking popup to own window', () {
    expect(src.contains('_showWirdBlockedPopup'), isTrue);
    expect(src.contains('_showKahfBlockedPopup'), isTrue);
    expect(src.contains('GoldPopup.confirm'), isTrue);
    expect(src.contains('IsolatedWirdScreen(isWirdMode: true)'), isTrue);
    expect(src.contains('IsolatedWirdScreen(isKahfMode: true)'), isTrue);
    // The default manual item is blocked too, not just dynamic wirds.
    expect(src.contains("key == 'ورد التلاوة'"), isTrue);
  });

  test('mini reader page sits between the bars', () {
    final reader = File(
      'lib/features/wird/ui/isolated_wird_screen.dart',
    ).readAsStringSync();
    expect(reader.contains('AnimatedPositioned'), isTrue);
    expect(reader.contains('60.h'), isTrue);
    expect(reader.contains('120.h'), isTrue);
  });
}
