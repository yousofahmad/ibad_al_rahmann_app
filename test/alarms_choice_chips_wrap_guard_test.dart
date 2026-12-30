import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('alarms choice chips wrap instead of overflowing the card side', () {
    final source = File('lib/screens/alarms_screen.dart').readAsStringSync();

    // The takbeer range chips have long labels; a Row pushed the
    // 'عشر أيام فقط' chip into the card edge (Yousef 2026-12-30).
    // Both _choiceChip groups must sit in a Wrap so a chip that does
    // not fit drops to the next line instead of clipping.
    final takbeerRange = source.substring(
      source.indexOf("'نطاق التكبير'"),
      source.indexOf("'takbeerat_range', 'thirteen'"),
    );
    expect(takbeerRange, contains('Wrap('));
    expect(takbeerRange, contains('runSpacing'));
    expect(takbeerRange, isNot(contains('Row(')));

    final monThu = source.substring(
      source.indexOf("'معاً'") - 200,
      source.indexOf("'كل واحد لوحده'"),
    );
    expect(monThu, contains('Wrap('));
  });
}
