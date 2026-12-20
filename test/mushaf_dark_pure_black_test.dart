import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/theme/app_themes.dart';

/// Yousef 2026-12-20: Mushaf dark theme background is PURE BLACK,
/// never grey («اتأكد في المصحف ان خلفية الثيم الدارك اسود مش رمادي»).
/// Measured on every generated family + a custom accent: scaffold,
/// surface, card and every surface-container role are 0xFF000000.
void main() {
  testWidgets('mushaf dark backgrounds are pure black in every family', (
    tester,
  ) async {
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(392.72, 800.72),
        builder: (context, child) => const SizedBox.shrink(),
      ),
    );
    final themes = <String, ThemeData>{
      'blue': AppThemes.darkBlue,
      'red': AppThemes.darkRed,
      'cyan': AppThemes.darkCyan,
      'green': AppThemes.darkGreen,
      'custom': AppThemes.createCustomTheme(const Color(0xFF7B1FA2)).dark,
    };
    for (final entry in themes.entries) {
      final t = entry.value;
      final roles = <String, Color?>{
        'scaffold': t.scaffoldBackgroundColor,
        'surface': t.colorScheme.surface,
        'primaryContainer': t.colorScheme.primaryContainer,
        'surfaceContainerLowest': t.colorScheme.surfaceContainerLowest,
        'surfaceContainerLow': t.colorScheme.surfaceContainerLow,
        'surfaceContainer': t.colorScheme.surfaceContainer,
        'surfaceContainerHigh': t.colorScheme.surfaceContainerHigh,
        'surfaceContainerHighest': t.colorScheme.surfaceContainerHighest,
        'card': t.cardTheme.color,
        'dialog': t.dialogTheme.backgroundColor,
      };
      for (final role in roles.entries) {
        expect(
          role.value,
          const Color(0xFF000000),
          reason:
              '${entry.key} ${role.key} must be pure black, '
              'got ${role.value}',
        );
      }
    }
  });
}
