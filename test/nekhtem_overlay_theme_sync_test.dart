import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/cache_keys.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/theme/app_themes.dart';
import 'package:ibad_al_rahmann/core/theme/nekhtem_overlay_theme_sync.dart';
import 'package:ibad_al_rahmann/core/theme/theme_manager/theme_cubit.dart';
import 'package:shared_preferences/shared_preferences.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

Future<void> _initPrefs(Map<String, Object> values) async {
  SharedPreferences.setMockInitialValues(values);
  await CacheHelper.init();
}

void main() {
  // AppThemes.goldLight uses .sp, so ScreenUtil must be up before the
  // theme table is touched (same as in the real app).
  Future<void> pumpScreenUtil(WidgetTester tester) async {
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(392.72, 800.72),
        builder: (context, child) => const SizedBox.shrink(),
      ),
    );
  }

  testWidgets('sync writes both gold palettes + mode, ignoring any '
      'legacy selectedTheme pref', (tester) async {
    await pumpScreenUtil(tester);
    await tester.runAsync(
      () => _initPrefs({
        // Legacy value from an old build / restored data: the app is
        // gold-only now, so this must not recolour anything.
        CacheKeys.selectedTheme: 'blue',
        CacheKeys.themeMode: CacheKeys.darkTheme,
      }),
    );

    await tester.runAsync(NekhtemOverlayThemeSync.syncFromPrefs);

    final prefs = CacheHelper.prefs;
    expect(prefs.getString(NekhtemOverlayThemeSync.modeKey), 'dark');
    // Light palette is written too, so a later mode/system flip needs
    // no Dart run before native can resolve it.
    expect(
      prefs.getInt(NekhtemOverlayThemeSync.colorKey('light', 'card_bg')),
      AppThemes.goldLight.colorScheme.surfaceContainerHigh
          .withAlpha(0xEE)
          .toARGB32(),
    );
    // Dark card is pure black (grey backgrounds rejected entirely).
    expect(
      prefs.getInt(NekhtemOverlayThemeSync.colorKey('dark', 'card_bg')),
      Colors.black.withAlpha(0xEE).toARGB32(),
    );
    expect(
      prefs.getInt(NekhtemOverlayThemeSync.colorKey('dark', 'accent')),
      AppThemes.goldDark.colorScheme.primary.toARGB32(),
    );
    expect(
      prefs.getInt(NekhtemOverlayThemeSync.colorKey('dark', 'ayah_text')),
      AppThemes.goldDark.colorScheme.onSurface.toARGB32(),
    );
    for (final brightness in ['light', 'dark']) {
      for (final suffix in NekhtemOverlayThemeSync.colorSuffixes) {
        expect(
          prefs.getInt(NekhtemOverlayThemeSync.colorKey(brightness, suffix)),
          isNotNull,
          reason: '$brightness/$suffix must be written',
        );
      }
    }
  });

  testWidgets('no saved mode means system; garbage legacy pref is ignored', (
    tester,
  ) async {
    await pumpScreenUtil(tester);
    await tester.runAsync(
      () => _initPrefs({CacheKeys.selectedTheme: 'no_such_theme'}),
    );

    await tester.runAsync(NekhtemOverlayThemeSync.syncFromPrefs);

    final prefs = CacheHelper.prefs;
    expect(prefs.getString(NekhtemOverlayThemeSync.modeKey), 'system');
    expect(
      prefs.getInt(NekhtemOverlayThemeSync.colorKey('light', 'accent')),
      AppThemes.goldLight.colorScheme.primary.toARGB32(),
    );
  });

  testWidgets('Mushaf theme keys never recolour the overlay', (tester) async {
    await pumpScreenUtil(tester);
    await tester.runAsync(
      () => _initPrefs({
        CacheKeys.selectedTheme: 'gold',
        CacheKeys.themeMode: CacheKeys.lightTheme,
        // Isolated Quran/Mushaf theme pointing somewhere else entirely.
        CacheKeys.quranSelectedTheme: 'red',
        CacheKeys.quranThemeMode: CacheKeys.darkTheme,
      }),
    );

    await tester.runAsync(NekhtemOverlayThemeSync.syncFromPrefs);

    final prefs = CacheHelper.prefs;
    expect(prefs.getString(NekhtemOverlayThemeSync.modeKey), 'light');
    expect(
      prefs.getInt(NekhtemOverlayThemeSync.colorKey('dark', 'accent')),
      AppThemes.goldDark.colorScheme.primary.toARGB32(),
    );
  });

  testWidgets('gold palette is readable on its card in both modes', (
    tester,
  ) async {
    await pumpScreenUtil(tester);
    final families = <String, (ThemeData, ThemeData)>{
      'gold': (AppThemes.goldLight, AppThemes.goldDark),
    };
    for (final entry in families.entries) {
      for (final theme in [entry.value.$1, entry.value.$2]) {
        final palette = NekhtemOverlayThemeSync.paletteFor(theme);
        final card = palette['card_bg']!;
        expect(
          _contrast(palette['ayah_text']!, card),
          greaterThan(7),
          reason: '${entry.key} ayah text contrast',
        );
        expect(
          _contrast(palette['reference']!, card),
          greaterThan(4.5),
          reason: '${entry.key} reference contrast',
        );
        expect(
          _contrast(palette['on_play']!, palette['play_bg']!),
          greaterThan(4.5),
          reason: '${entry.key} play icon contrast',
        );
      }
    }
  });

  testWidgets('ThemeCubit publishes overlay colours at startup and on change', (
    tester,
  ) async {
    await pumpScreenUtil(tester);
    await tester.runAsync(
      () => _initPrefs({
        CacheKeys.selectedTheme: 'blue',
        CacheKeys.themeMode: CacheKeys.lightTheme,
      }),
    );

    final cubit = ThemeCubit();
    addTearDown(cubit.close);
    await tester.runAsync(pumpEventQueue);

    final prefs = CacheHelper.prefs;
    expect(prefs.getString(NekhtemOverlayThemeSync.modeKey), 'light');
    // Legacy 'blue' pref ignored: app theme and overlay stay gold.
    expect(cubit.state.theme.light, same(AppThemes.goldLight));
    expect(cubit.state.theme.dark, same(AppThemes.goldDark));
    expect(
      prefs.getInt(NekhtemOverlayThemeSync.colorKey('light', 'accent')),
      AppThemes.goldLight.colorScheme.primary.toARGB32(),
    );

    cubit.forceThemeMode(ThemeMode.dark);
    await tester.runAsync(pumpEventQueue);
    expect(prefs.getString(NekhtemOverlayThemeSync.modeKey), 'dark');
  });
}
