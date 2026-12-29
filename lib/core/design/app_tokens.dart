import 'package:flutter/material.dart';
import '../../core/theme/app_tokens.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';

/// Design tokens for the unified app format (proposal §7, Stage 2c).
///
/// One allowed value per role. Widgets take colours from the active
/// [ColorScheme] (the app has ONE theme family — gold × light/dark;
/// blue/red/cyan/green/custom are Mushaf-only colours) and sizes
/// from here.
/// No raw `Color(0x…)` or ad-hoc font sizes in migrated widgets.
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double page = 16;
  static const double readingCard = 20;
  static const double section = 24;
  static const double xl = 32;
  static const double xxl = 48;
}

abstract final class AppRadii {
  static const double chip = 8;
  static const double input = 12;
  static const double card = 16;
  static const double sheet = 24;

  static BorderRadius get cardRadius => BorderRadius.circular(card);
  static BorderRadius get chipRadius => BorderRadius.circular(chip);
  static BorderRadius get sheetTopRadius =>
      const BorderRadius.vertical(top: Radius.circular(sheet));
  static BorderRadius get stadium => BorderRadius.circular(999);
}

/// Background/surface fills (Yousef, 2026-12-15): dark backgrounds are
/// PURE BLACK — grey background fills are rejected entirely, including
/// #121212-style surfaces and grey surfaceContainer fills. On black,
/// cards/sheets/buttons are distinguished by a border and/or a subtle
/// primary (gold) tint, never by a grey fill. Light mode is unchanged:
/// every getter returns exactly the fill used before this rule.
abstract final class AppSurface {
  static bool _isDark(ColorScheme scheme) =>
      scheme.brightness == Brightness.dark;

  /// Page background: pure black in dark, the theme scaffold in light.
  static Color page(ThemeData theme) => _isDark(theme.colorScheme)
      ? AppTokens.black
      : theme.scaffoldBackgroundColor;

  /// Bottom-sheet background: warm gold surface in both modes, never a
  /// plain black/white slab separate from the gold theme.
  static Color sheet(ColorScheme scheme) => _isDark(scheme)
      ? AppTokens.darkSurfaceWarm
      : AppTokens.goldContainerLight;

  /// Card background: lifted warm inner tone in dark (#171006 —
  /// brighter inner glow per Yousef 2026-12-17, not gloomy pure
  /// black; page backgrounds stay pure black), white in light.
  /// Shared GoldCard adds the full inner gradient + glow.
  static Color card(ColorScheme scheme) =>
      _isDark(scheme) ? AppTokens.darkSurfaceWarm : AppTokens.white;

  /// Tonal fill: warm black #171006 in dark (the container colour,
  /// cream onPrimaryContainer on top), pale gold in light. Never a
  /// flat tan fill (Yousef 2026-12-17).
  static Color tonal(ColorScheme scheme) => scheme.primaryContainer;

  /// Bright metallic-gold border that separates a card/sheet/button
  /// from the page behind it (Yousef 2026-12-17: bright gold frame,
  /// never dark/orange). Solid fallback for the GoldCard gradient
  /// frame (#F7E2A4 → #E9CE85 → #D9B96A dark).
  static BorderSide border(ColorScheme scheme) => BorderSide(
    color: _isDark(scheme) ? AppTokens.goldBright : AppTokens.goldFrame,
    width: 1.5,
  );
}

abstract final class AppDurations {
  static const Duration press = Duration(milliseconds: 150);
  static const Duration ui = Duration(milliseconds: 300);

  /// UI motion, or instant when the user asked for reduced motion.
  static Duration motion(BuildContext context, [Duration base = ui]) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : base;
}

abstract final class AppSizes {
  /// Minimum touch target (M3 48dp wins over the 44px floor).
  static const double touchTarget = 48;
  static const double leadingSlot = 40;
  static const double icon = 24;
  static const double iconSmall = 20;
  static const double counter = 96;
  static const double playButton = 56;
}

/// Typography roles (proposal §7.3). ExpoArabic carries display/title,
/// Cairo carries body/label. Reading text keeps the user-chosen azkar
/// font and is styled at its call site with [reading] size/height.
/// Cairo ships 400/500/700 (Medium is OFL-licensed and registered in
/// pubspec); ExpoArabic stays 400/700 — no licensed Medium was available,
/// so its headings keep Bold and Cairo headings/labels use Medium.
abstract final class AppText {
  static TextStyle displaySmall(Color color) => TextStyle(
    fontFamily: AppConsts.expoArabic,
    fontSize: 36,
    height: 1.25,
    fontWeight: FontWeight.bold,
    color: color,
  );

  static TextStyle headlineSmall(Color color) => TextStyle(
    fontFamily: AppConsts.expoArabic,
    fontSize: 24,
    height: 1.35,
    fontWeight: FontWeight.bold,
    color: color,
  );

  /// The one app-bar / sheet title size.
  static TextStyle titleLarge(Color color) => TextStyle(
    fontFamily: AppConsts.expoArabic,
    fontSize: 20,
    height: 1.4,
    fontWeight: FontWeight.bold,
    color: color,
  );

  static TextStyle titleMedium(Color color) => TextStyle(
    fontFamily: AppConsts.cairo,
    fontSize: 16,
    height: 1.45,
    fontWeight: FontWeight.w500,
    color: color,
  );

  static TextStyle titleSmall(Color color) => TextStyle(
    fontFamily: AppConsts.cairo,
    fontSize: 14,
    height: 1.45,
    fontWeight: FontWeight.w500,
    color: color,
  );

  static TextStyle bodyLarge(Color color) => TextStyle(
    fontFamily: AppConsts.cairo,
    fontSize: 16,
    height: 1.55,
    color: color,
  );

  static TextStyle bodyMedium(Color color) => TextStyle(
    fontFamily: AppConsts.cairo,
    fontSize: 14,
    height: 1.55,
    color: color,
  );

  /// Metadata only — never essential information on its own.
  static TextStyle bodySmall(Color color) => TextStyle(
    fontFamily: AppConsts.cairo,
    fontSize: 12,
    height: 1.5,
    color: color,
  );

  static TextStyle labelLarge(Color color) => TextStyle(
    fontFamily: AppConsts.cairo,
    fontSize: 14,
    height: 1.4,
    fontWeight: FontWeight.w500,
    color: color,
  );

  static TextStyle labelMedium(Color color) => TextStyle(
    fontFamily: AppConsts.cairo,
    fontSize: 12,
    height: 1.4,
    fontWeight: FontWeight.w500,
    color: color,
  );

  /// Dhikr/dua reading text: user font family, 22 default, tall leading
  /// so Arabic diacritics never clip.
  static const double readingDefaultSize = 22;
  static const double readingMinSize = 14;
  static const double readingMaxSize = 40;
  static const double readingStep = 2;
  static const double readingHeight = 1.8;
}
