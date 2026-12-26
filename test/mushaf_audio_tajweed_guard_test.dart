import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('audio Mushaf only in mini mode, never single-tap (2026-12-27)', () {
    final bars = File(
      'lib/features/quran/ui/layouts/mushaf_bars.dart',
    ).readAsStringSync();
    expect(bars, contains("semanticsLabel: 'المصحف الصوتي'"));
    final singleTap = File(
      'lib/features/quran/ui/widgets/menus/single_tap_menu.dart',
    ).readAsStringSync();
    expect(singleTap, isNot(contains('QuranReadersScreen')));
    expect(singleTap, isNot(contains('headphones')));
  });

  test('tajweed colours is first format item, no separate button', () {
    final picker = File(
      'lib/features/quran/ui/widgets/menus/mushaf_format_picker.dart',
    ).readAsStringSync();
    expect(picker, contains('_buildTajweedColoursTile'));
    expect(picker, contains('hasTajweedFormat && index == 0'));
    expect(picker, isNot(contains("label: 'دليل ألوان التجويد'")));
  });
}
