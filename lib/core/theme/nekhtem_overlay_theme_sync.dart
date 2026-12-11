import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/cache_keys.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/theme/app_themes.dart';
import 'package:ibad_al_rahmann/core/theme/custom_theme_model.dart';

/// Writes the resolved Nekhtem overlay colours into SharedPreferences so
/// the native overlay (NekhtemOverlay.kt) can follow the app theme
/// (Yousef, 2026-12-11: «خلفية النافذة حسب ثيم البرنامج»).
///
/// Dart is the single source of truth: it derives BOTH the light and the
/// dark palette of the selected theme family from [AppThemes] plus the
/// selected mode, and native only picks between them at show time
/// (resolving "system" via UI_MODE_NIGHT, since the system brightness can
/// flip while the app is closed). The theme table is deliberately NOT
/// copied into Kotlin, where it would drift from app_themes.dart.
///
/// This reads the MAIN app theme keys ([CacheKeys.selectedTheme] /
/// [CacheKeys.themeMode]) only — never the isolated Quran/Mushaf theme
/// keys — so changing the Mushaf theme cannot recolour the overlay.
///
/// If these prefs are absent or incomplete (first run before Dart ever
/// wrote them), native falls back to the fixed dark-gold card; the
/// overlay must never fail because of a theme.
class NekhtemOverlayThemeSync {
  NekhtemOverlayThemeSync._();

  /// "light" | "dark" | "system".
  static const String modeKey = 'nekhtem_overlay_theme_mode';

  static const String _prefix = 'nekhtem_overlay_theme_';

  /// Colour suffixes written per brightness:
  /// `<prefix><light|dark>_<suffix>` as ARGB ints.
  static const List<String> colorSuffixes = [
    'card_bg',
    'ayah_text',
    'muted_text',
    'accent',
    'reference',
    'play_bg',
    'on_play',
    'divider',
    'scrim',
  ];

  static String colorKey(String brightness, String suffix) =>
      '$_prefix${brightness}_$suffix';

  static final Map<String, CustomTheme> _families = {
    'gold': CustomTheme(light: AppThemes.goldLight, dark: AppThemes.goldDark),
    'blue': CustomTheme(light: AppThemes.lightBlue, dark: AppThemes.darkBlue),
    'red': CustomTheme(light: AppThemes.red, dark: AppThemes.darkRed),
    'cyan': CustomTheme(light: AppThemes.cyan, dark: AppThemes.darkCyan),
    'green': CustomTheme(light: AppThemes.green, dark: AppThemes.darkGreen),
  };

  /// Palette for one brightness of a theme family, derived from the
  /// Material colour scheme (seed-derived tones), NOT from the raw
  /// `primaryColor`: for blue/red/cyan/green the raw primary is a
  /// near-black seed (e.g. red 0xFF290000) that would vanish on a dark
  /// card, while `colorScheme.primary` is the readable tone of the same
  /// family in both brightnesses (measured contrast vs the card:
  /// ayah text > 11:1, accent/reference > 5.2:1, every family).
  static Map<String, Color> paletteFor(ThemeData theme) {
    final scheme = theme.colorScheme;
    return {
      // Tinted container of the family (warm gold / blue / red / …),
      // slightly translucent like the previous fixed card (0xEE alpha).
      'card_bg': scheme.surfaceContainerHigh.withAlpha(0xEE),
      'ayah_text': scheme.onSurface,
      'muted_text': scheme.onSurfaceVariant,
      // Border + ✓ ring.
      'accent': scheme.primary,
      // Reference line, chevrons, tafsir book, «لاحقًا» icon, undo text.
      'reference': scheme.primary,
      'play_bg': scheme.primary,
      'on_play': scheme.onPrimary,
      'divider': scheme.outlineVariant,
      // Neutral light dim that suits both brightnesses: it darkens the
      // wallpaper behind the card without tinting it.
      'scrim': const Color(0x5912100E),
    };
  }

  /// Reads the saved main-app theme + mode and writes both palettes and
  /// the mode for native. Never throws: a theme-sync failure must not
  /// break startup or a theme change (native keeps its fallback).
  static Future<void> syncFromPrefs() async {
    try {
      final prefs = CacheHelper.prefs;
      final familyKey = prefs.getString(CacheKeys.selectedTheme);
      final family = _families[familyKey] ?? _families['gold']!;
      final savedMode = prefs.getString(CacheKeys.themeMode);
      final mode = switch (savedMode) {
        CacheKeys.darkTheme => 'dark',
        CacheKeys.lightTheme => 'light',
        _ => 'system',
      };

      final writes = <Future<bool>>[prefs.setString(modeKey, mode)];
      for (final entry in {
        'light': family.light,
        'dark': family.dark,
      }.entries) {
        for (final color in paletteFor(entry.value).entries) {
          writes.add(
            prefs.setInt(
              colorKey(entry.key, color.key),
              color.value.toARGB32(),
            ),
          );
        }
      }
      await Future.wait(writes);
    } catch (e) {
      debugPrint('NekhtemOverlayThemeSync failed (overlay keeps fallback): $e');
    }
  }
}
