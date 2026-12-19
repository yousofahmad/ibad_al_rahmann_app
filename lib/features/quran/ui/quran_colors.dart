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
///   • [paperColor]  – the page background (4 light + 3 dark papers)
abstract final class QuranColors {
  // ── Accent palette ──────────────────────────────────────────────────────
  static const accentBlue = Color(0xFF1565C0);
  static const accentRed = Color(0xFFC62828);
  static const accentCyan = Color(0xFF00838F);
  static const accentGreen = Color(0xFF2E7D32);

  /// Minimum WCAG contrast for body text.
  static const double minimumTextContrast = 4.5;

  // ── Decorative gold inside the Mushaf (item 7, Yousef 2026-12-18) ──
  // One gold family for every small decorative gold inside the reader
  // (hizb chip, fehres stars, verse player, selected-page star,
  // reciter/quality dialogs, wird progress) — the old five shades
  // (D0A871 / FFD54F / D4AF37+B8860B / amber) are gone from the
  // Mushaf. A single hex cannot read on both paper sides (≥4.5:1 on
  // parchment needs luminance ≤0.13, on navy ≥0.23), so the one gold
  // has two documented derivatives of the same hue (~42°), picked by
  // paper side via [mushafGold]. Measured contrast:
  //   onLight 6E5518 — ivory 6.38, cream 6.70, parchment 5.49,
  //     white 7.06; hizb-chip text on its 12% tint over parchment
  //     4.67 (the old D0A871 chip was 1.72–2.09 on light papers).
  //   onDark F0CD7E — black 13.74, warm dark 11.91, navy 10.84;
  //     on the verse player's accent surface 2.96–3.76 (bold label +
  //     icon, close to the old FFD54F's 3.21–4.07).
  // Functional colours are NOT this gold and stay untouched:
  // recitation highlight E5A93C, tajweed colours, warning amber.
  static const mushafGoldOnLight = Color(0xFF6E5518);
  static const mushafGoldOnDark = Color(0xFFF0CD7E);

  /// The decorative Mushaf gold for [paper]'s side. Surfaces that sit
  /// on a dark accent instead of paper (verse player, active fehres
  /// card) use [mushafGoldOnDark] directly.
  static Color mushafGold(Color? paper) =>
      isLightPaper(paper) ? mushafGoldOnLight : mushafGoldOnDark;

  // ── Paper palette ───────────────────────────────────────────────────────
  // The exact options offered by the Mushaf paper picker
  // (`PageActionBar.showColorPalette` in single_tap_menu.dart), plus the
  // default a fresh install starts on. Keep these in sync with that
  // picker; everything paper-derived should start from these values
  // instead of re-typing hexes.
  // Light papers = light mode, dark papers = dark mode (Yousef
  // 2026-12-18: «كانو متقسمين الوان غامقة وفاتحة، الفاتح لايت
  // والغامق دارك... هما تلاتة فاتح وتلاتة غامق»). Light options are
  // warm/comfortable for readers used to the yellow mushaf page,
  // plus pure white restored at Yousef's request («فين الابيض
  // الناصع», 2026-12-18). Measured black-text contrast: white
  // 21:1, ivory 19.0:1, cream 19.9:1, parchment 16.4:1; white
  // text on darks:
  // black 21:1, warm dark 18.2:1, navy 16.6:1.
  static const paperWhite = Color(0xFFFFFFFF); // أبيض ناصع
  static const paperIvory = Color(0xFFFAF3E3); // عاجي
  static const paperCream = Color(0xFFFFF9E5); // كريمي (default)
  static const paperParchment = Color(0xFFF2E2B8); // رقّي أصفر مريح
  static const paperBlack = Color(0xFF000000); // أسود
  static const paperWarmDark = Color(0xFF1C1409); // داكن دافئ
  static const paperNavy = Color(0xFF001F3F); // كحلي

  /// Paper used when nothing is saved yet (QuranCubit's fallback).
  static const defaultPaper = paperCream;

  /// The 4 light papers (light mode), in picker order.
  static const lightPapers = <Color>[
    paperWhite,
    paperIvory,
    paperCream,
    paperParchment,
  ];

  /// The 3 dark papers (dark mode), in picker order.
  static const darkPapers = <Color>[paperBlack, paperWarmDark, paperNavy];

  /// All picker papers, light group first, then dark group.
  static const paperOptions = <Color>[...lightPapers, ...darkPapers];

  /// Arabic picker label for a paper colour.
  static String paperName(Color paper) => switch (paper.toARGB32()) {
    0xFFFFFFFF => 'أبيض ناصع',
    0xFFFAF3E3 => 'عاجي',
    0xFFFFF9E5 => 'كريمي',
    0xFFF2E2B8 => 'رقّي',
    0xFF000000 => 'أسود',
    0xFF1C1409 => 'داكن',
    0xFF001F3F => 'كحلي',
    _ => 'مخصص',
  };

  /// Maps a paper saved by an older palette to its closest current
  /// option, preserving light/dark intent per surface: antique →
  /// parchment, neutral dark grey → warm dark. Pure white is a
  /// current option again, so it passes through unchanged.
  /// Current and custom colours pass through unchanged.
  static Color normalizePaper(Color paper) => switch (paper.toARGB32()) {
    0xFFF5F5DC => paperParchment,
    0xFF1E1E1E => paperWarmDark,
    _ => paper,
  };

  /// The ONE light/dark paper threshold for the whole Mushaf.
  ///
  /// Historically different widgets compared paper luminance against
  /// 0.15, 0.4 and 0.5, so the same paper could be "light" in one menu
  /// and "dark" in another. Every paper-brightness decision must go
  /// through [isLightPaper] (which uses this constant) instead of an
  /// inline `computeLuminance()` comparison.
  static const double lightPaperLuminanceThreshold = 0.5;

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

  /// The accent as it should appear on a black (dark-mode) scaffold:
  /// lightened just enough to read as text on black, hue kept.
  /// Blue/red/green need lightening; cyan already clears 4.5:1 and is
  /// returned unchanged.
  static Color darkAccent(Color accent) =>
      adjustedForText(accent, Colors.black);

  /// The accent adjusted so it reads as text/heading on [paper].
  static Color accentForPaper(Color accent, Color paper) =>
      adjustedForText(accent, paper);

  // ── Paper-color helpers ─────────────────────────────────────────────────

  /// `true` when the paper is light.
  ///
  /// The single paper-brightness decision for the Mushaf — see
  /// [lightPaperLuminanceThreshold]. A null paper means "not chosen
  /// yet", which renders on the light default, so it counts as light.
  static bool isLightPaper(Color? paperColor) =>
      paperColor == null ||
      paperColor.computeLuminance() > lightPaperLuminanceThreshold;

  /// Foreground (text / icon) color that contrasts against [paperColor].
  ///
  /// Contrast-derived rather than a luminance threshold, so mid-tone
  /// custom papers get whichever of black/white actually reads better.
  static Color onPaper(Color? paperColor) =>
      paperColor == null ? Colors.black : readableOn(paperColor);

  /// Dialog / menu / bottom-sheet surface derived from the actual
  /// [paper].
  ///
  /// Light papers shift toward white (pure-white paper shifts a step
  /// down instead, so it still separates from the page). Dark papers
  /// stay EXACTLY the paper colour — pure black / warm dark / navy,
  /// never lightened toward white (Yousef 2026-12-19: menus in dark
  /// read grey, «رمادي مش اسود»); separation from the page comes
  /// from the family-colour border every Mushaf dialog carries.
  /// [onPaper] text is guaranteed ≥4.5:1 on the result, including
  /// for mid-tone custom papers. A null paper means the cream
  /// default, never stark white (a lost provider used to turn
  /// bookmarks white in dark mode).
  static Color paperSurface(Color? paper) {
    paper ??= defaultPaper;
    if (!isLightPaper(paper)) return paper;
    final candidate = paper == Colors.white
        ? const Color(0xFFF7F7F7)
        : Color.lerp(paper, Colors.white, 0.55)!;
    return _ensureReadable(candidate, paper);
  }

  /// Card surface inside a paper-derived dialog/menu. Light papers
  /// step back toward the paper tint; dark papers stay exactly the
  /// paper colour (no grey step-up — see [paperSurface]), separated
  /// by their family-colour border. [onPaper] text stays ≥4.5:1.
  static Color paperCard(Color? paper) {
    paper ??= defaultPaper;
    if (!isLightPaper(paper)) return paper;
    final surface = paperSurface(paper);
    final candidate = Color.lerp(surface, paper, 0.65)!;
    return _ensureReadable(candidate, paper);
  }

  /// Pulls [candidate] away from the [onPaper] text colour until that
  /// text reads on it at ≥[minimumTextContrast]. A no-op for the
  /// built-in papers; it only bites for mid-tone custom papers, where
  /// a naive lightening step could wash white text out.
  static Color _ensureReadable(Color candidate, Color paper) {
    final text = onPaper(paper);
    if (hasReadableContrast(text, candidate)) return candidate;
    final away = text == Colors.white ? Colors.black : Colors.white;
    for (var step = 1; step <= 100; step++) {
      final shifted = Color.lerp(candidate, away, step / 100)!;
      if (hasReadableContrast(text, shifted)) return shifted;
    }
    return away;
  }

  // ── Overlay backgrounds ─────────────────────────────────────────────────

  /// Background for single-tap, long-tap, and colors menus.
  /// User requested: "يبقي الهيدر بتاع الحاجات دي او الخلفية ... نفس لون الثيم بتاع الوضع المصغر ... وباقي القايمة تكون ... ابيض لو فاتح واسود لو غامق"
  /// We will return the accent color for headers/tap bars.
  static Color tapBarBg(Color? paperColor, Color accentColor) => accentColor;

  /// Foreground for text/icons on an accent-coloured header or tap bar.
  ///
  /// White is preferred whenever it already reads (≥4.5:1) — Mushaf
  /// headers have always carried white text, and the preset accents
  /// (including their dark-mode lightened variants) are tuned so white
  /// clears the floor. Only a genuinely light custom accent flips the
  /// header text to black.
  static Color onAccent(Color accentColor) =>
      hasReadableContrast(Colors.white, accentColor)
      ? Colors.white
      : Colors.black;

  /// Background for the *rest* of the menu (e.g. bottom sheet content
  /// body): derived from the actual paper via [paperSurface] when the
  /// paper is known, so a cream page gets a cream-tinted menu and a
  /// navy page a navy-tinted one instead of stark white/black.
  static Color menuBodyBg(Color? paperColor) => paperSurface(paperColor);

  /// [AutoScrollControlOverlay] card background: the paper-derived
  /// surface at 93% opacity.
  static Color autoScrollBg(Color? paperColor) =>
      paperSurface(paperColor).withValues(alpha: 0.93);

  /// [AutoScrollControlOverlay] content color.
  static Color autoScrollContent(Color? paperColor) => onPaper(paperColor);

  // ── Scaffold / page ─────────────────────────────────────────────────────

  /// Quran [Scaffold] background — uses the actual paper color, never binary
  /// white/black from the app theme brightness.
  static Color scaffoldBg(Color? paperColor, bool isDark) =>
      paperColor ?? (isDark ? Colors.black : Colors.white);

  // ── Fehres dialog ───────────────────────────────────────────────────────

  /// Individual Juz/Hizb/Rub' card background in [QuranFehresDialog].
  ///
  /// Legacy boolean form kept for existing callers; new code that
  /// knows the actual paper should use [fehresCardBgForPaper] so the
  /// card follows the page tint.
  static Color fehresCardBg({required bool isLightBg}) =>
      isLightBg ? Colors.white : Colors.black;

  /// Paper-derived form of [fehresCardBg]: the card step from the
  /// paper surface (see [paperCard]).
  static Color fehresCardBgForPaper(Color? paperColor) => paperCard(paperColor);

  /// Juz group-header tinted band background.
  static Color juzHeaderTint(Color accent, {required bool isLightBg}) =>
      accent.withValues(alpha: isLightBg ? 0.08 : 0.18);

  /// Juz group-header foreground text color, adjusted so an accent that
  /// is too light/dark for the paper still reads as a heading.
  static Color juzHeaderText(Color accent, {Color background = Colors.white}) =>
      adjustedForText(accent, background);
}
