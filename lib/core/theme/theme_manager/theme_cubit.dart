import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ibad_al_rahmann/core/cache_keys.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/theme/app_themes.dart';

import '../custom_theme_model.dart';
import '../nekhtem_overlay_theme_sync.dart';

part 'theme_state.dart';

/// Main-app theme: ONE fixed family — gold — in light/dark mode
/// (Yousef, 2026-12-15). There is no app colour picker; blue/red/
/// cyan/green/custom are Mushaf-only colours (QuranThemeCubit).
/// Any legacy `selectedTheme` pref value is ignored, so restored or
/// old-build data can never silently recolour the app or crash init.
class ThemeCubit extends Cubit<ThemeState> {
  ThemeCubit() : super(ThemeInitial(theme: _goldTheme, mode: ThemeMode.light)) {
    _init();
  }

  static final CustomTheme _goldTheme = CustomTheme(
    light: AppThemes.goldLight,
    dark: AppThemes.goldDark,
  );

  Future<void> reload() async {
    await _init();
  }

  Future<void> _init() async {
    final themeMode = CacheHelper.prefs.getString(CacheKeys.themeMode);

    final ThemeMode mode;
    if (themeMode == CacheKeys.darkTheme) {
      mode = ThemeMode.dark;
    } else if (themeMode == CacheKeys.lightTheme) {
      mode = ThemeMode.light;
    } else {
      // Default to system theme mode
      mode = ThemeMode.system;
    }

    emit(ThemeChanged(theme: _goldTheme, mode: mode));
    // Nekhtem overlay follows the app theme (Yousef, 2026-12-11):
    // publish both gold palettes + mode for the native overlay.
    await NekhtemOverlayThemeSync.syncFromPrefs();
  }

  void forceThemeMode(ThemeMode mode) async {
    final modeStr = mode == ThemeMode.dark
        ? CacheKeys.darkTheme
        : CacheKeys.lightTheme;
    await CacheHelper.prefs.setString(CacheKeys.themeMode, modeStr);
    emit(ThemeChanged(theme: state.theme, mode: mode));
    await NekhtemOverlayThemeSync.syncFromPrefs();
  }
}
