import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/scroll/easy_page_scroll_physics.dart';
import 'package:ibad_al_rahmann/core/theme/app_themes.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';

void main() {
  // AppThemes text styles use ScreenUtil (.sp); initialise it the
  // same way the app does before touching the themes.
  testWidgets('initialise ScreenUtil for theme access', (tester) async {
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(392.72, 800.72),
        builder: (context, child) => const SizedBox.shrink(),
      ),
    );
  });

  group('gold date/time pickers (rule 64)', () {
    for (final name in ['light', 'dark']) {
      test('$name picker themes are gold-framed with centred buttons', () {
        final theme = name == 'light'
            ? AppThemes.goldLight
            : AppThemes.goldDark;
        final date = theme.datePickerTheme;
        final time = theme.timePickerTheme;
        expect(date.shape, isNotNull);
        expect(date.headerBackgroundColor, MetallicGold.border);
        expect(date.headerForegroundColor, MetallicGold.onGold);
        expect(
          date.dayBackgroundColor!.resolve({WidgetState.selected}),
          MetallicGold.border,
        );
        expect(
          date.dayForegroundColor!.resolve({WidgetState.selected}),
          MetallicGold.onGold,
        );
        expect(date.cancelButtonStyle!.alignment, Alignment.center);
        expect(date.confirmButtonStyle!.alignment, Alignment.center);
        expect(time.shape, isNotNull);
        expect(time.dialHandColor,
            name == 'light' ? MetallicGold.frameTextLight : MetallicGold.border);
        expect(
          WidgetStateProperty.resolveAs<Color>(time.hourMinuteColor!, {
            WidgetState.selected,
          }),
          MetallicGold.border,
        );
        expect(
          WidgetStateProperty.resolveAs<Color>(time.hourMinuteTextColor!, {
            WidgetState.selected,
          }),
          MetallicGold.onGold,
        );
        expect(time.cancelButtonStyle!.alignment, Alignment.center);
        expect(time.confirmButtonStyle!.alignment, Alignment.center);
      });
    }

    test('no picker call site overrides the theme with a local builder', () {
      final offenders = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final source = entity.readAsStringSync();
        for (final match in RegExp(
          r'show(?:Date|Time)Picker\s*\(',
        ).allMatches(source)) {
          final window = source.substring(
            match.start,
            (match.start + 900).clamp(0, source.length),
          );
          if (window.contains('builder:') &&
              (window.contains('colorScheme') ||
                  window.contains('ColorScheme.light'))) {
            offenders.add(entity.path);
          }
        }
      }
      expect(
        offenders,
        isEmpty,
        reason: 'picker builder overrides: $offenders',
      );
    });
  });

  group('share/export surfaces (rule 64)', () {
    String read(String path) => File(path).readAsStringSync();

    test('fasting monthly table has all columns + white-day highlight', () {
      final source = read('lib/screens/fasting_days_screen.dart');
      for (final label in [
        'جدول الصيام الشهري',
        'التاريخ الهجري',
        'اليوم',
        'التاريخ الميلادي',
        'نوع الصيام',
        'تابعت؟',
        'الأيام البيض',
        '_isTableShareLayout',
      ]) {
        expect(source, contains(label), reason: label);
      }
      expect(source, contains('day.hijriDate.hDay >= 13'));
      expect(source, contains('day.hijriDate.hDay <= 15'));
    });

    test('khatm dua image: no clipping titles, no empty-black preview', () {
      final source = read('lib/features/wird/ui/khatm_quran_duaa_screen.dart');
      expect(source, contains('forceStrutHeight: true'));
      expect(source, contains('Flexible('));
      expect(source, isNot(contains('width: 360.w')));
    });

    test('dropdowns/popup menus are gold-framed and centred', () {
      for (final theme in [AppThemes.goldLight, AppThemes.goldDark]) {
        expect(theme.popupMenuTheme.shape, isNotNull);
        expect(theme.popupMenuTheme.elevation, 16);
        expect(theme.menuTheme.style?.alignment, AlignmentDirectional.center);
        expect(theme.canvasColor, isNotNull);
      }
      final offenders = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        if (entity.readAsStringSync().contains('dropdownColor:')) {
          offenders.add(entity.path);
        }
      }
      expect(offenders, isEmpty, reason: 'local dropdownColor: $offenders');
    });

    test('mushaf swipe: slow needs the middle, fast turns from edge', () {
      const physics = EasyPageScrollPhysics();
      expect(EasyPageScrollPhysics.fastFlingVelocity, 700);
      expect(physics.minFlingVelocity, 50);
    });

    test('share cards: labelled share/save, readable light gold', () {
      final source = read(
        'lib/features/share_cards/ui/share_cards_screen.dart',
      );
      expect(source, contains("'مشاركة'"));
      expect(source, contains("'حفظ'"));
      expect(source, contains('AppTokens.goldOnLight'));
      expect(source, isNot(contains('Colors.grey[300]')));
    });
  });
}
