import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Pins the exact Mushaf bar geometry Yousef tuned per form factor
/// (recorded 2026-12-18 before phone/tablet bar unification).
///
/// The bars were unified into shared parameterised widgets
/// (lib/features/quran/ui/layouts/mushaf_bars.dart); unification must
/// change code sharing only, never geometry. If a value here needs to
/// change, that is a deliberate design change — update the parameter,
/// this test, and the dimension table in mushaf_bars.dart together.
void main() {
  final bars = File('lib/features/quran/ui/layouts/mushaf_bars.dart')
      .readAsStringSync();

  String paramsBlock(String start, String end) {
    final from = bars.indexOf(start);
    expect(from, isNonNegative, reason: 'missing $start');
    final to = bars.indexOf(end, from);
    expect(to, isNonNegative, reason: 'missing $end after $start');
    return bars.substring(from, to);
  }

  group('min-layout bottom section dimensions', () {
    test('phone values equal pre-unification geometry', () {
      final mobile = paramsBlock(
        'static const mobile = MinBottomBarParams(',
        'static const tablet = MinBottomBarParams(',
      );
      // Circle 50.h, bookmark icon 35.sp, action icon 30.sp, juz' 19.sp.
      expect(
        mobile,
        contains('circleSize: MushafBarDimension(50, MushafBarUnit.h)'),
      );
      expect(
        mobile,
        contains('bookmarkIconSize: MushafBarDimension(35, MushafBarUnit.sp)'),
      );
      expect(
        mobile,
        contains('actionIconSize: MushafBarDimension(30, MushafBarUnit.sp)'),
      );
      expect(
        mobile,
        contains('juzFontSize: MushafBarDimension(19, MushafBarUnit.sp)'),
      );
      // Hizb chip: gap 2.h, padding 10.w/2.h, radius 8.r, text 11.sp.
      expect(mobile, contains('showHizbChip: true'));
      expect(
        mobile,
        contains('chipGap: MushafBarDimension(2, MushafBarUnit.h)'),
      );
      expect(
        mobile,
        contains(
          'chipHorizontalPadding: MushafBarDimension(10, MushafBarUnit.w)',
        ),
      );
      expect(
        mobile,
        contains('chipVerticalPadding: MushafBarDimension(2, MushafBarUnit.h)'),
      );
      expect(
        mobile,
        contains('chipRadius: MushafBarDimension(8, MushafBarUnit.r)'),
      );
      expect(
        mobile,
        contains('chipFontSize: MushafBarDimension(11, MushafBarUnit.sp)'),
      );
      expect(mobile, contains('fullWidthWrapper: true'));
      expect(mobile, contains('rowMainAxisSizeMin: true'));
      expect(mobile, contains('circlesOnSurface: false'));
      expect(mobile, contains('juzUsesContentColor: true'));
    });

    test('tablet values equal pre-unification geometry', () {
      final tablet = paramsBlock(
        'static const tablet = MinBottomBarParams(',
        '/// Parameters for the min-layout top bar.',
      );
      // Circle 75, bookmark icon 60, action icon 50, juz' 30, no chip.
      expect(
        tablet,
        contains('circleSize: MushafBarDimension(75, MushafBarUnit.raw)'),
      );
      expect(
        tablet,
        contains('bookmarkIconSize: MushafBarDimension(60, MushafBarUnit.raw)'),
      );
      expect(
        tablet,
        contains('actionIconSize: MushafBarDimension(50, MushafBarUnit.raw)'),
      );
      expect(
        tablet,
        contains('juzFontSize: MushafBarDimension(30, MushafBarUnit.raw)'),
      );
      expect(tablet, contains('showHizbChip: false'));
      expect(tablet, contains('fullWidthWrapper: false'));
      expect(tablet, contains('rowMainAxisSizeMin: false'));
      expect(tablet, contains('circlesOnSurface: true'));
      expect(tablet, contains('juzUsesContentColor: false'));
    });
  });

  group('min-layout top bar dimensions', () {
    test('phone values equal pre-unification geometry', () {
      final mobile = paramsBlock(
        'static const mobile = QuranTopBarParams(',
        'static const tablet = QuranTopBarParams(',
      );
      expect(
        mobile,
        contains('topPadding: MushafBarDimension(0, MushafBarUnit.raw)'),
      );
      expect(
        mobile,
        contains('horizontalPadding: MushafBarDimension(2, MushafBarUnit.w)'),
      );
      expect(
        mobile,
        contains('menuIconHeight: MushafBarDimension(30, MushafBarUnit.h)'),
      );
      expect(
        mobile,
        contains('backIconSize: MushafBarDimension(26, MushafBarUnit.w)'),
      );
      expect(
        mobile,
        contains('autoScrollIconSize: MushafBarDimension(28, MushafBarUnit.w)'),
      );
      expect(
        mobile,
        contains('gapBelowRow: MushafBarDimension(5, MushafBarUnit.raw)'),
      );
      expect(mobile, contains('groupTrailing: false'));
      expect(mobile, contains('columnSpaceBetween: false'));
    });

    test('tablet values equal pre-unification geometry', () {
      final tablet = paramsBlock(
        'static const tablet = QuranTopBarParams(',
        '/// Contrast-derived content colour',
      );
      expect(
        tablet,
        contains('topPadding: MushafBarDimension(12, MushafBarUnit.raw)'),
      );
      expect(
        tablet,
        contains(
          'horizontalPadding: MushafBarDimension(16, MushafBarUnit.raw)',
        ),
      );
      expect(
        tablet,
        contains('menuIconHeight: MushafBarDimension(45, MushafBarUnit.raw)'),
      );
      expect(
        tablet,
        contains('backIconSize: MushafBarDimension(32, MushafBarUnit.raw)'),
      );
      // No auto-scroll button on tablet.
      expect(tablet, isNot(contains('autoScrollIconSize:')));
      expect(
        tablet,
        contains('gapBelowRow: MushafBarDimension(0, MushafBarUnit.raw)'),
      );
      expect(tablet, contains('groupTrailing: true'));
      expect(tablet, contains('columnSpaceBetween: true'));
    });
  });

  group('settings entry unification', () {
    test('no standalone Personal Mushaf / flag buttons remain in bars', () {
      // The min-layout flag button and the PageActionBar
      // «المصحف الشخصي» button are removed; the entry lives only as a
      // row inside MushafSettingsPanel.
      expect(bars, isNot(contains('Icons.flag_rounded')));
      expect(bars, contains('MushafSettingsPanel.show(context)'));

      final singleTap = File(
        'lib/features/quran/ui/widgets/menus/single_tap_menu.dart',
      ).readAsStringSync();
      expect(singleTap, isNot(contains("label: 'المصحف الشخصي'")));
      expect(singleTap, isNot(contains("label: 'الألوان'")));
      expect(singleTap, isNot(contains("label: 'تنسيقات المصحف'")));
      expect(singleTap, contains("label: 'الإعدادات'"));
      expect(singleTap, contains('MushafSettingsPanel.show(context)'));
    });

    test('tablet icons are contrast-derived, never fixed white', () {
      expect(bars, contains('QuranColors.onAccent(circleColor)'));
      expect(bars, contains('mushafBarContentColor(context)'));
      expect(bars, isNot(contains('color: Colors.white')));
    });

    test('panel contains all five settings rows', () {
      final panel = File(
        'lib/features/quran/ui/widgets/menus/mushaf_settings_panel.dart',
      ).readAsStringSync();
      for (final row in [
        "'الألوان'",
        "'لون الورق'",
        "'فاتح / غامق'",
        "'تنسيقات المصحف'",
        "'المصحف الشخصي'",
      ]) {
        expect(panel, contains(row), reason: 'missing row $row');
      }
      expect(panel, contains('QuranThemeSelectionDialog'));
      expect(panel, contains('MushafFormatPicker.show'));
      expect(panel, contains('MushafModesScreen'));
      expect(panel, contains('showColorPaletteFor'));
    });
  });
}
