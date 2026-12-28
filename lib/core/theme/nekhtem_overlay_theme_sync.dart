import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';

import '../../core/theme/app_tokens.dart';

import 'package:ibad_al_rahmann/core/cache_keys.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/theme/app_themes.dart';
import 'package:ibad_al_rahmann/core/theme/custom_theme_model.dart';

/// Writes the resolved Nekhtem overlay colours into SharedPreferences so
/// the native overlay (NekhtemOverlay.kt) can follow the app theme
/// (Yousef, 2026-12-11: «خلفية النافذة حسب ثيم البرنامج»).
///
/// Dart is the single source of truth: it derives BOTH the light and the
/// dark palette of the one fixed app theme family — gold — from
/// [AppThemes] plus the selected mode, and native only picks between
/// them at show time (resolving "system" via UI_MODE_NIGHT, since the
/// system brightness can flip while the app is closed). The theme table
/// is deliberately NOT copied into Kotlin, where it would drift from
/// app_themes.dart.
///
/// This reads the MAIN app mode key ([CacheKeys.themeMode]) only —
/// never the isolated Quran/Mushaf theme keys — so changing the Mushaf
/// colour (blue/red/cyan/green/custom) cannot recolour the overlay.
/// Any legacy `selectedTheme` pref is ignored: the app is gold-only.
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

  /// Palette for one brightness of the gold app theme, derived from
  /// the Material colour scheme (seed-derived tones), NOT from the raw
  /// `primaryColor`: `colorScheme.primary` is the readable gold tone
  /// in both brightnesses (measured contrast vs the card: ayah text
  /// > 11:1, accent/reference > 5.2:1). In dark the card itself is
  /// pure black (surfaceContainerHigh is pinned black in goldDark).
  static Map<String, Color> paletteFor(ThemeData theme) {
    final scheme = theme.colorScheme;
    return {
      // Card fill (warm tint in light, pure black in dark), slightly
      // translucent like the previous fixed card (0xEE alpha).
      'card_bg': scheme.surfaceContainerHigh.withAlpha(0xEE),
      'ayah_text': scheme.onSurface,
      'muted_text': scheme.onSurfaceVariant,
      // Border + ✓ ring.
      'accent': scheme.primary,
      // Reference line, chevrons, tafsir book and «لاحقًا» icon.
      'reference': scheme.primary,
      'play_bg': scheme.primary,
      'on_play': scheme.onPrimary,
      'divider': scheme.outlineVariant,
      // Neutral light dim that suits both brightnesses: it darkens the
      // wallpaper behind the card without tinting it.
      'scrim': AppTokens.c5912100E,
    };
  }

  /// Reads the saved main-app mode and writes both gold palettes and
  /// the mode for native. Never throws: a theme-sync failure must not
  /// break startup or a mode change (native keeps its fallback).
  static Future<void> syncFromPrefs() async {
    try {
      final prefs = CacheHelper.prefs;
      final family = CustomTheme(
        light: AppThemes.goldLight,
        dark: AppThemes.goldDark,
      );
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
    } catch (e, stack) {
      AppLogger.logFailure(
        'NekhtemOverlay',
        'overlay_theme_sync_failed',
        e,
        stack,
        {'fallback': 'overlay_default_theme'},
      );
    }
  }
}
