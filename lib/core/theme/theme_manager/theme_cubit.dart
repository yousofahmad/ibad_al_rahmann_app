import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ibad_al_rahmann/core/cache_keys.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/theme/app_themes.dart';

import '../custom_theme_model.dart';
import '../nekhtem_overlay_theme_sync.dart';

part 'theme_state.dart';

class ThemeCubit extends Cubit<ThemeState> {
  ThemeCubit()
    : super(ThemeInitial(theme: _themes['gold']!, mode: ThemeMode.light)) {
    _init();
  }

  Future<void> reload() async {
    await _init();
  }

  Future<void> _init() async {
    // Load saved theme
    final savedThemeKey = CacheHelper.prefs.getString(CacheKeys.selectedTheme);
    final themeMode = CacheHelper.prefs.getString(CacheKeys.themeMode);

    CustomTheme selectedTheme = _themes[savedThemeKey ?? 'gold']!;
    ThemeMode mode;

    if (savedThemeKey != null && _themes.containsKey(savedThemeKey)) {
      selectedTheme = _themes[savedThemeKey]!;
    }

    if (themeMode == CacheKeys.darkTheme) {
      mode = ThemeMode.dark;
    } else if (themeMode == CacheKeys.lightTheme) {
      mode = ThemeMode.light;
    } else {
      // Default to system theme mode
      mode = ThemeMode.system;
    }

    emit(ThemeChanged(theme: selectedTheme, mode: mode));
    // Nekhtem overlay follows the app theme (Yousef, 2026-12-11):
    // publish both palettes + mode for the native overlay at startup.
    await NekhtemOverlayThemeSync.syncFromPrefs();
  }

  void switchTheme() async {
    if (state.mode == ThemeMode.light) {
      await CacheHelper.prefs.setString(
        CacheKeys.themeMode,
        CacheKeys.darkTheme,
      );
      emit(ThemeChanged(theme: state.theme, mode: ThemeMode.dark));
      await NekhtemOverlayThemeSync.syncFromPrefs();
    } else {
      await CacheHelper.prefs.setString(
        CacheKeys.themeMode,
        CacheKeys.lightTheme,
      );
      emit(ThemeChanged(theme: state.theme, mode: ThemeMode.light));
      await NekhtemOverlayThemeSync.syncFromPrefs();
    }
  }

  void forceThemeMode(ThemeMode mode) async {
    final modeStr = mode == ThemeMode.dark
        ? CacheKeys.darkTheme
        : CacheKeys.lightTheme;
    await CacheHelper.prefs.setString(CacheKeys.themeMode, modeStr);
    emit(ThemeChanged(theme: state.theme, mode: mode));
    await NekhtemOverlayThemeSync.syncFromPrefs();
  }

  void selectTheme(String themeKey) async {
    if (_themes.containsKey(themeKey)) {
      final selectedTheme = _themes[themeKey]!;
      await CacheHelper.prefs.setString(CacheKeys.selectedTheme, themeKey);
      emit(ThemeChanged(theme: selectedTheme, mode: state.mode));
      await NekhtemOverlayThemeSync.syncFromPrefs();
    }
  }

  Future<String?> getCurrentThemeKey() async {
    return CacheHelper.prefs.getString(CacheKeys.selectedTheme);
  }
}

final Map<String, CustomTheme> _themes = {
  'gold': CustomTheme(light: AppThemes.goldLight, dark: AppThemes.goldDark),
  'blue': CustomTheme(light: AppThemes.lightBlue, dark: AppThemes.darkBlue),
  'red': CustomTheme(light: AppThemes.red, dark: AppThemes.darkRed),
  'cyan': CustomTheme(light: AppThemes.cyan, dark: AppThemes.darkCyan),
  'green': CustomTheme(light: AppThemes.green, dark: AppThemes.darkGreen),
};
