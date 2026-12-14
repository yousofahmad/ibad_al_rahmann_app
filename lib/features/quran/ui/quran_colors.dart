import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Central color-decision helper for the Quran reader.
///
/// All components that need to adapt colors to the current paper or accent
/// should call these helpers instead of duplicating luminance checks inline.
///
/// Two independent systems:
///   • [accentColor] – the Mushaf primary color (blue/red/cyan/green/custom;
///     gold belongs to the app theme and is deliberately not a Mushaf option)
///   • [paperColor]  – the page background (white/cream/antique/black/dark/navy)
abstract final class QuranColors {
  // ── Accent palette ──────────────────────────────────────────────────────
  static const accentBlue = Color(0xFF1565C0);
  static const accentRed = Color(0xFFC62828);
  static const accentCyan = Color(0xFF00838F);
  static const accentGreen = Color(0xFF2E7D32);

  /// Minimum WCAG contrast for body text.
  static const double minimumTextContrast = 4.5;

  /// Returns the accent [Color] for a stored theme key.
  ///
  /// Unknown keys — including a legacy `gold` value, should one ever be
  /// present in Mushaf prefs — fall back to blue, the Mushaf default.
  static Color accentFromKey(String? key) {
    if (key != null && key.startsWith('custom_')) {
      final parsed = int.tryParse(key.substring('custom_'.length), radix: 16);
      if (parsed != null) return Color(parsed);
    }
    return switch (key) {
      'red' => accentRed,
      'cyan' => accentCyan,
      'green' => accentGreen,
      _ => accentBlue,
    };
  }

  // ── Contrast ────────────────────────────────────────────────────────────

  /// WCAG contrast ratio between two opaque colours (1.0–21.0).
  static double contrastRatio(Color a, Color b) {
    final luminanceA = a.computeLuminance();
    final luminanceB = b.computeLuminance();
    final lighter = math.max(luminanceA, luminanceB);
    final darker = math.min(luminanceA, luminanceB);
    return (lighter + 0.05) / (darker + 0.05);
  }

  static bool hasReadableContrast(
    Color foreground,
    Color background, {
    double minimum = minimumTextContrast,
  }) => contrastRatio(foreground, background) >= minimum;

  /// The more readable of pure black / pure white on [background].
  ///
  /// One of the two always reaches at least ~4.58:1, so body text placed
  /// on any user-chosen paper colour stays readable.
  static Color readableOn(Color background) =>
      contrastRatio(Colors.black, background) >=
          contrastRatio(Colors.white, background)
      ? Colors.black
      : Colors.white;

  /// Adjusts [color] toward black or white — whichever needs the smaller
  /// change — until it is readable as text on [background].
  ///
  /// Returns [color] unchanged when it already meets [minimum]. This is
  /// how accent-coloured Mushaf headings/labels follow a user-chosen
  /// colour without becoming unreadable on the chosen paper.
  static Color adjustedForText(
    Color color,
    Color background, {
    double minimum = minimumTextContrast,
  }) {
    if (hasReadableContrast(color, background, minimum: minimum)) {
      return color;
    }
    for (var step = 1; step <= 100; step++) {
      final t = step / 100;
      final towardBlack = Color.lerp(color, Colors.black, t)!;
      if (hasReadableContrast(towardBlack, background, minimum: minimum)) {
        return towardBlack;
      }
      final towardWhite = Color.lerp(color, Colors.white, t)!;
      if (hasReadableContrast(towardWhite, background, minimum: minimum)) {
        return towardWhite;
      }
    }
    return readableOn(background);
  }

  /// Whether the pickers should warn about this accent/paper pairing.
  ///
  /// Warn-only, never blocking: the exact accent is hard to read either
  /// as text on [paper] or with white text on top of it (Mushaf headers),
  /// even though font colours are auto-adjusted where they are derived.
  static bool needsContrastWarning({
    required Color accent,
    required Color paper,
  }) =>
      !hasReadableContrast(accent, paper) ||
      !hasReadableContrast(Colors.white, accent);

  // ── Paper-color helpers ─────────────────────────────────────────────────

  /// `true` when the paper is light (luminance > 0.5).
  static bool isLightPaper(Color? paperColor) =>
      paperColor == null || paperColor.computeLuminance() > 0.5;

  /// Foreground (text / icon) color that contrasts against [paperColor].
  ///
  /// Contrast-derived rather than a luminance threshold, so mid-tone
  /// custom papers get whichever of black/white actually reads better.
  static Color onPaper(Color? paperColor) =>
      paperColor == null ? Colors.black : readableOn(paperColor);

  // ── Overlay backgrounds ─────────────────────────────────────────────────

  /// Background for single-tap, long-tap, and colors menus.
  /// User requested: "يبقي الهيدر بتاع الحاجات دي او الخلفية ... نفس لون الثيم بتاع الوضع المصغر ... وباقي القايمة تكون ... ابيض لو فاتح واسود لو غامق"
  /// We will return the accent color for headers/tap bars.
  static Color tapBarBg(Color? paperColor, Color accentColor) => accentColor;

  /// Foreground for text/icons on an accent-coloured header or tap bar.
  static Color onAccent(Color accentColor) => readableOn(accentColor);

  /// Background for the *rest* of the menu (e.g. bottom sheet content body).
  static Color menuBodyBg(Color? paperColor) =>
      isLightPaper(paperColor) ? Colors.white : Colors.black;

  /// [AutoScrollControlOverlay] card background.
  static Color autoScrollBg(Color? paperColor) => isLightPaper(paperColor)
      ? Colors.white.withValues(alpha: 0.93)
      : Colors.black.withValues(alpha: 0.93);

  /// [AutoScrollControlOverlay] content color.
  static Color autoScrollContent(Color? paperColor) => onPaper(paperColor);

  // ── Scaffold / page ─────────────────────────────────────────────────────

  /// Quran [Scaffold] background — uses the actual paper color, never binary
  /// white/black from the app theme brightness.
  static Color scaffoldBg(Color? paperColor, bool isDark) =>
      paperColor ?? (isDark ? Colors.black : Colors.white);

  // ── Fehres dialog ───────────────────────────────────────────────────────

  /// Individual Juz/Hizb/Rub' card background in [QuranFehresDialog].
  static Color fehresCardBg({required bool isLightBg}) =>
      isLightBg ? Colors.white : Colors.black;

  /// Juz group-header tinted band background.
  static Color juzHeaderTint(Color accent, {required bool isLightBg}) =>
      accent.withValues(alpha: isLightBg ? 0.08 : 0.18);

  /// Juz group-header foreground text color, adjusted so an accent that
  /// is too light/dark for the paper still reads as a heading.
  static Color juzHeaderText(Color accent, {Color background = Colors.white}) =>
      adjustedForText(accent, background);
}
