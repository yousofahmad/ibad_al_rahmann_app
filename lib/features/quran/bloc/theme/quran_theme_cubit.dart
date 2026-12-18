import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/cache_keys.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/theme/app_themes.dart';
import 'package:ibad_al_rahmann/core/theme/custom_theme_model.dart';
import 'package:ibad_al_rahmann/core/theme/theme_manager/theme_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/ui/quran_colors.dart';

class QuranThemeCubit extends ThemeCubit {
  QuranThemeCubit() : super() {
    _init();
  }

  @override
  Future<void> reload() async {
    await _init();
  }

  Future<void> _init() async {
    // Load saved theme using Quran-specific keys (Isolated from main app)
    final savedThemeKey = CacheHelper.prefs.getString(
      CacheKeys.quranSelectedTheme,
    );
    final themeMode = CacheHelper.prefs.getString(CacheKeys.quranThemeMode);

    if (savedThemeKey != null && savedThemeKey.startsWith('custom_')) {
      try {
        final hexString = savedThemeKey.replaceFirst('custom_', '');
        final color = Color(int.parse(hexString, radix: 16));
        _quranThemes[savedThemeKey] = AppThemes.createCustomTheme(color);
      } catch (e) {
        debugPrint('Error parsing color in _init: $e');
      }
    }

    // Default to Blue for Mushaf per user request
    CustomTheme selectedTheme =
        _quranThemes[savedThemeKey] ?? _quranThemes['blue']!;
    ThemeMode mode;

    if (themeMode == CacheKeys.darkTheme) {
      mode = ThemeMode.dark;
    } else if (themeMode == CacheKeys.lightTheme) {
      mode = ThemeMode.light;
    } else {
      // No saved preference, use System Default
      final brightness =
          WidgetsBinding.instance.platformDispatcher.platformBrightness;
      if (brightness == Brightness.dark) {
        mode = ThemeMode.dark;
      } else {
        mode = ThemeMode.light;
      }
    }

    emit(ThemeChanged(theme: selectedTheme, mode: mode));
  }

  /// Mushaf light/dark toggle (isolated from the app mode key).
  void switchTheme() {
    setMode(state.mode == ThemeMode.light ? ThemeMode.dark : ThemeMode.light);
  }

  /// Sets the Mushaf light/dark mode explicitly (the segmented
  /// فاتح/غامق control in the colour-selection dialog). Persists to
  /// the Mushaf-only mode key and keeps the selected colour family.
  /// Paper colour is deliberately NOT touched here: mode and paper
  /// are independent, and the dialog only hints when a bright paper
  /// is paired with dark mode.
  void setMode(ThemeMode mode) {
    // Mushaf mode is explicitly light or dark; system is resolved at
    // init and never persisted.
    if (mode == ThemeMode.system || mode == state.mode) return;
    CacheHelper.prefs.setString(
      CacheKeys.quranThemeMode,
      mode == ThemeMode.dark ? CacheKeys.darkTheme : CacheKeys.lightTheme,
    );
    emit(ThemeChanged(theme: state.theme, mode: mode));
  }

  /// The actual current Mushaf paper colour, for contrast checks and
  /// previews in the colour-selection dialog (which is shown with
  /// only this cubit in scope, not QuranCubit).
  ///
  /// Mirrors QuranCubit's saved value: pref `quran_paper_color`
  /// (-1/absent = unset) with the cream default
  /// [QuranColors.defaultPaper]. Keep the key/default in sync with
  /// QuranCubit if either ever changes.
  Color get currentPaperColor {
    final saved = CacheHelper.prefs.getInt('quran_paper_color');
    if (saved == null || saved == -1) return QuranColors.defaultPaper;
    return Color(saved);
  }

  /// Mushaf colour selection: blue/red/cyan/green/custom only.
  void selectTheme(String themeKey) async {
    if (themeKey.startsWith('custom_')) {
      try {
        final hexString = themeKey.replaceFirst('custom_', '');
        final color = Color(int.parse(hexString, radix: 16));
        _quranThemes[themeKey] = AppThemes.createCustomTheme(color);
      } catch (e) {
        debugPrint('Error parsing color in selectTheme: $e');
      }
    }

    if (_quranThemes.containsKey(themeKey)) {
      final selectedTheme = _quranThemes[themeKey]!;
      await CacheHelper.prefs.setString(CacheKeys.quranSelectedTheme, themeKey);
      emit(ThemeChanged(theme: selectedTheme, mode: state.mode));
    }
  }

  Future<String?> getCurrentThemeKey() async {
    return CacheHelper.prefs.getString(CacheKeys.quranSelectedTheme);
  }
}

// Private map duplicate for Quran-specific themes
final Map<String, CustomTheme> _quranThemes = {
  'blue': CustomTheme(light: AppThemes.mushafBlue, dark: AppThemes.darkBlue),
  'red': CustomTheme(light: AppThemes.red, dark: AppThemes.darkRed),
  'cyan': CustomTheme(light: AppThemes.cyan, dark: AppThemes.darkCyan),
  'green': CustomTheme(light: AppThemes.green, dark: AppThemes.darkGreen),
};
