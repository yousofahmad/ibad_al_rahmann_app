import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/cache_keys.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/theme/app_themes.dart';
import 'package:ibad_al_rahmann/core/theme/theme_manager/theme_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/theme/quran_theme_cubit.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _initPrefs(Map<String, Object> values) async {
  SharedPreferences.setMockInitialValues(values);
  await CacheHelper.init();
}

void main() {
  Future<void> pumpScreenUtil(WidgetTester tester) async {
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(392.72, 800.72),
        builder: (context, child) => const SizedBox.shrink(),
      ),
    );
  }

  for (final legacy in ['blue', 'red', 'cyan', 'green', 'garbage!!', '']) {
    testWidgets('app theme stays gold for legacy selectedTheme=$legacy', (
      tester,
    ) async {
      await pumpScreenUtil(tester);
      await tester.runAsync(
        () => _initPrefs({
          CacheKeys.selectedTheme: legacy,
          CacheKeys.themeMode: CacheKeys.darkTheme,
        }),
      );
      final cubit = ThemeCubit();
      await tester.runAsync(pumpEventQueue);
      expect(cubit.state.theme.light, same(AppThemes.goldLight));
      expect(cubit.state.theme.dark, same(AppThemes.goldDark));
      expect(cubit.state.mode, ThemeMode.dark);
      await tester.runAsync(cubit.close);
    });
  }

  testWidgets('Mushaf colour selection still works and stays isolated', (
    tester,
  ) async {
    await pumpScreenUtil(tester);
    await tester.runAsync(
      () => _initPrefs({
        CacheKeys.quranSelectedTheme: 'blue',
        CacheKeys.quranThemeMode: CacheKeys.darkTheme,
      }),
    );

    final quran = QuranThemeCubit();
    await tester.runAsync(pumpEventQueue);
    expect(quran.state.theme.dark, same(AppThemes.darkBlue));
    expect(await quran.getCurrentThemeKey(), 'blue');

    quran.selectTheme('green');
    await tester.runAsync(pumpEventQueue);
    expect(quran.state.theme.dark, same(AppThemes.darkGreen));
    expect(CacheHelper.prefs.getString(CacheKeys.quranSelectedTheme), 'green');

    quran.selectTheme('custom_FF1565C0');
    await tester.runAsync(pumpEventQueue);
    expect(quran.state.theme.dark.primaryColor, const Color(0xFF1565C0));
    expect(
      CacheHelper.prefs.getString(CacheKeys.quranSelectedTheme),
      'custom_FF1565C0',
    );

    // App cubit is unaffected by Mushaf selection.
    final app = ThemeCubit();
    await tester.runAsync(pumpEventQueue);
    expect(app.state.theme.dark, same(AppThemes.goldDark));
    await tester.runAsync(app.close);
    await tester.runAsync(quran.close);
  });

  testWidgets('gold dark surfaces are pure black, no grey fills', (
    tester,
  ) async {
    await pumpScreenUtil(tester);
    final theme = AppThemes.goldDark;
    final scheme = theme.colorScheme;
    for (final surface in [
      scheme.surface,
      scheme.surfaceDim,
      scheme.surfaceBright,
      scheme.surfaceContainerLowest,
      scheme.surfaceContainerLow,
      scheme.surfaceContainer,
      scheme.surfaceContainerHigh,
      scheme.surfaceContainerHighest,
      theme.scaffoldBackgroundColor,
      theme.cardTheme.color!,
      theme.dialogTheme.backgroundColor!,
      theme.bottomSheetTheme.backgroundColor!,
      theme.drawerTheme.backgroundColor!,
      theme.popupMenuTheme.color!,
      theme.navigationBarTheme.backgroundColor!,
      theme.bottomNavigationBarTheme.backgroundColor!,
      theme.listTileTheme.tileColor!,
      theme.chipTheme.backgroundColor!,
      theme.chipTheme.disabledColor!,
      theme.inputDecorationTheme.fillColor!,
      theme.snackBarTheme.backgroundColor!,
    ]) {
      expect(surface, Colors.black);
    }
    // Tonal/selected fills are gold tint, dividers gold-blend border.
    expect(scheme.secondaryContainer, scheme.primaryContainer);
    expect(scheme.tertiaryContainer, scheme.primaryContainer);
    expect(theme.dividerTheme.color, scheme.outlineVariant);
  });
}
