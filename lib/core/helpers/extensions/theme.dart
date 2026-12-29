import 'package:flutter/material.dart';
import '../../../core/theme/app_tokens.dart';

extension ThemeExtensions on BuildContext {
  Color get primaryColor => Theme.of(this).colorScheme.primary;
  Color get accentColor => Theme.of(this).colorScheme.secondary;
  Color get onPrimary => Theme.of(this).colorScheme.onPrimary;
  Color get outline => Theme.of(this).colorScheme.outline;
  Color get secondary => Theme.of(this).colorScheme.secondary;
  Color get onSecondary => Theme.of(this).colorScheme.onSecondary;
  Color get surfaceColor => Theme.of(this).colorScheme.surface;
  Color get onSurfaceColor => Theme.of(this).colorScheme.onSurface;
  Color get onPrimaryContainer => Theme.of(this).colorScheme.onPrimaryContainer;
  Color get primaryContainer => Theme.of(this).colorScheme.primaryContainer;
  Color get secondaryContainer => Theme.of(this).colorScheme.secondaryContainer;
  Color get errorColor => Theme.of(this).colorScheme.error;

  bool get isDarkMode => Theme.of(this).brightness == Brightness.dark;

  /// Readable gold for TEXT/ICONS on the app's own surfaces
  /// (Yousef 2026-12-21, rule 65): bright gold #E9CE85 is 13.6:1 on
  /// black but only ~1.5:1 on white/cream, so light mode uses deep
  /// gold #856404 (hue 45°, 5.5:1 on white, 5.0:1 on cream
  /// #FFF3D6 — Yousef 2026-12-23: darker METALLIC gold, not the
  /// brown-reading hue-38° value it replaced). Every text/icon
  /// colour must be
  /// paired like this — never one fixed gold for both modes.
  /// Bright gold stays correct for frames/glow/gradients and on
  /// fixed dark surfaces.
  Color get goldText =>
      isDarkMode ? AppTokens.goldBright : AppTokens.goldOnLight;

  /// Secondary/muted text that stays readable in both modes.
  Color get mutedText => isDarkMode ? AppTokens.goldCream : AppTokens.mutedGoldOnLight;

  /// Semantic text/icon colours, darkened in light mode so small
  /// text clears 4.5:1 on white/cream (rule 65).
  Color get redText => isDarkMode ? AppTokens.redAccent : AppTokens.redDeep;
  Color get greenText =>
      isDarkMode ? AppTokens.greenBright : AppTokens.greenOnTime;
  Color get orangeText =>
      isDarkMode ? AppTokens.orangeBright : AppTokens.orangeDeep;

  TextStyle get headlineLarge => Theme.of(this).textTheme.headlineLarge!;
  TextStyle get headlineMedium => Theme.of(this).textTheme.headlineMedium!;
  TextStyle get headlineSmall => Theme.of(this).textTheme.headlineSmall!;
  TextStyle get labelMedium => Theme.of(this).textTheme.labelMedium!;
  TextStyle get labelSmall => Theme.of(this).textTheme.labelSmall!;
  TextStyle get titleSmall => Theme.of(this).textTheme.titleSmall!;
  TextStyle get bodySmall => Theme.of(this).textTheme.bodySmall!;
  TextStyle get bodyMedium => Theme.of(this).textTheme.bodyMedium!;
  TextStyle get displayMedium => Theme.of(this).textTheme.displayMedium!;
  TextStyle get displaySmall => Theme.of(this).textTheme.displaySmall!;
}
