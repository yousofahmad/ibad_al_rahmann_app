import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/theme/app_themes.dart';
import 'package:ibad_al_rahmann/core/theme/custom_theme_model.dart';
import 'package:ibad_al_rahmann/core/theme/quran_theme_extension.dart';
import 'package:ibad_al_rahmann/features/quran/ui/quran_colors.dart';

/// Contrast matrix for the Mushaf themes: every colour family
/// (blue/red/cyan/green/custom) × every real paper option ×
/// light/dark must keep its text readable.
///
/// Paper options are the exact picker values from
/// `PageActionBar.showColorPalette`: 4 light (pure white FFFFFF,
/// ivory FAF3E3, cream FFF9E5 default, parchment F2E2B8) + 3 dark
/// (black, warm dark
/// 1C1409, navy 001F3F). Light paper = light mode, dark = dark.
void main() {
  const minimum = QuranColors.minimumTextContrast;

  void expectReadable(Color foreground, Color background, String reason) {
    expect(
      QuranColors.contrastRatio(foreground, background),
      greaterThanOrEqualTo(minimum),
      reason: '$reason (fg $foreground on bg $background)',
    );
  }

  group('paper palette', () {
    test('options are the real picker papers, cream is the default', () {
      expect(QuranColors.lightPapers, const [
        Color(0xFFFFFFFF),
        Color(0xFFFAF3E3),
        Color(0xFFFFF9E5),
        Color(0xFFF2E2B8),
      ]);
      expect(QuranColors.darkPapers, const [
        Color(0xFF000000),
        Color(0xFF1C1409),
        Color(0xFF001F3F),
      ]);
      expect(QuranColors.paperOptions, const [
        Color(0xFFFFFFFF),
        Color(0xFFFAF3E3),
        Color(0xFFFFF9E5),
        Color(0xFFF2E2B8),
        Color(0xFF000000),
        Color(0xFF1C1409),
        Color(0xFF001F3F),
      ]);
      expect(QuranColors.defaultPaper, const Color(0xFFFFF9E5));
    });

    test('one threshold classifies every paper', () {
      expect(QuranColors.isLightPaper(QuranColors.paperWhite), isTrue);
      expect(QuranColors.isLightPaper(QuranColors.paperIvory), isTrue);
      expect(QuranColors.isLightPaper(QuranColors.paperCream), isTrue);
      expect(QuranColors.isLightPaper(QuranColors.paperParchment), isTrue);
      expect(QuranColors.isLightPaper(QuranColors.paperBlack), isFalse);
      expect(QuranColors.isLightPaper(QuranColors.paperWarmDark), isFalse);
      expect(QuranColors.isLightPaper(QuranColors.paperNavy), isFalse);
      expect(QuranColors.isLightPaper(null), isTrue);
    });

    test('paperSurface/paperCard derive from paper and stay readable', () {
      for (final paper in QuranColors.paperOptions) {
        final surface = QuranColors.paperSurface(paper);
        final card = QuranColors.paperCard(paper);
        final onPaper = QuranColors.onPaper(paper);
        expectReadable(onPaper, paper, 'onPaper on $paper');
        expectReadable(onPaper, surface, 'onPaper on surface of $paper');
        expectReadable(onPaper, card, 'onPaper on card of $paper');
        // Light papers shift toward their tint; dark papers stay
        // EXACTLY the paper colour (pure black/warm/navy, never
        // grey-lightened — Yousef 2026-12-19).
        if (QuranColors.isLightPaper(paper)) {
          expect(surface, isNot(paper), reason: 'surface of $paper');
        } else {
          expect(surface, paper, reason: 'dark surface of $paper');
          expect(card, paper, reason: 'dark card of $paper');
        }
        expect(QuranColors.menuBodyBg(paper), surface);
        expect(QuranColors.fehresCardBgForPaper(paper), card);
      }
      // Cream and navy menus keep their tint instead of stark B/W.
      expect(
        QuranColors.paperSurface(QuranColors.paperCream),
        isNot(Colors.white),
      );
      expect(
        QuranColors.paperSurface(QuranColors.paperNavy),
        isNot(Colors.black),
      );
    });
  });

  testWidgets('contrast matrix: 5 families x 6 papers x light/dark', (
    tester,
  ) async {
    // AppThemes text styles use ScreenUtil sizes.
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(392.72, 800.72),
        builder: (context, child) => const SizedBox.shrink(),
      ),
    );

    // A deliberately awkward custom sample: light amber, which needs
    // black onPrimary and heavy adjustment on light papers.
    const customAccent = Color(0xFFFFB300);
    final families = <String, ({Color accent, CustomTheme theme})>{
      'blue': (
        accent: QuranColors.accentBlue,
        theme: CustomTheme(
          light: AppThemes.mushafBlue,
          dark: AppThemes.darkBlue,
        ),
      ),
      'red': (
        accent: QuranColors.accentRed,
        theme: CustomTheme(light: AppThemes.red, dark: AppThemes.darkRed),
      ),
      'cyan': (
        accent: QuranColors.accentCyan,
        theme: CustomTheme(light: AppThemes.cyan, dark: AppThemes.darkCyan),
      ),
      'green': (
        accent: QuranColors.accentGreen,
        theme: CustomTheme(light: AppThemes.green, dark: AppThemes.darkGreen),
      ),
      'custom': (
        accent: customAccent,
        theme: AppThemes.createCustomTheme(customAccent),
      ),
    };

    // Preset light primaries are the vivid selection-circle colours.
    expect(AppThemes.mushafBlue.primaryColor, const Color(0xFF1565C0));
    expect(AppThemes.red.primaryColor, const Color(0xFFC62828));
    expect(AppThemes.cyan.primaryColor, const Color(0xFF00838F));
    expect(AppThemes.green.primaryColor, const Color(0xFF2E7D32));
    // mushafBlue is generated blue now, not the old forced-dark look,
    // and the paper extension survived the replacement.
    expect(AppThemes.mushafBlue.brightness, Brightness.light);
    expect(AppThemes.darkBlue.brightness, Brightness.dark);
    expect(AppThemes.mushafBlue.extension<QuranThemeColors>(), isNotNull);
    expect(AppThemes.darkBlue.extension<QuranThemeColors>(), isNotNull);

    for (final entry in families.entries) {
      final name = entry.key;
      final accent = entry.value.accent;
      for (final dark in [false, true]) {
        final theme = dark ? entry.value.theme.dark : entry.value.theme.light;
        final mode = dark ? 'dark' : 'light';
        final primary = theme.primaryColor;
        final scheme = theme.colorScheme;

        expect(theme.brightness, dark ? Brightness.dark : Brightness.light);
        expect(scheme.primary, primary, reason: '$name/$mode primary pin');
        if (!dark) {
          // Light pins the exact vivid accent.
          expect(primary, accent, reason: '$name light primary');
        } else {
          // Dark primary reads as text on the black scaffold and
          // keeps the family hue.
          expectReadable(primary, Colors.black, '$name dark primary');
          final hueDelta =
              (HSLColor.fromColor(primary).hue - HSLColor.fromColor(accent).hue)
                  .abs();
          expect(
            hueDelta < 12 || hueDelta > 348,
            isTrue,
            reason: '$name dark primary hue drifted ($hueDelta)',
          );
        }
        expectReadable(scheme.onPrimary, primary, '$name/$mode onPrimary');
        expectReadable(
          scheme.onSurface,
          scheme.surface,
          '$name/$mode onSurface',
        );
        expectReadable(
          scheme.onPrimaryContainer,
          scheme.primaryContainer,
          '$name/$mode onPrimaryContainer',
        );

        // Full generated surface set, all family-derived.
        expect(theme.appBarTheme.backgroundColor, primary);
        expect(theme.appBarTheme.foregroundColor, scheme.onPrimary);
        expect(theme.dialogTheme.backgroundColor, scheme.surface);
        expect(theme.bottomSheetTheme.backgroundColor, scheme.surface);
        expect(theme.cardTheme.color, isNotNull);
        expectReadable(
          scheme.onSurface,
          theme.cardTheme.color!,
          '$name/$mode card text',
        );
        final elevated = theme.elevatedButtonTheme.style!;
        expect(elevated.backgroundColor!.resolve({}), primary);
        expect(elevated.foregroundColor!.resolve({}), scheme.onPrimary);
        expect(theme.outlinedButtonTheme.style, isNotNull);
        expectReadable(
          theme.textButtonTheme.style!.foregroundColor!.resolve({})!,
          theme.scaffoldBackgroundColor,
          '$name/$mode text button',
        );
        expect(theme.chipTheme.selectedColor, primary);
        expect(theme.chipTheme.secondaryLabelStyle!.color, scheme.onPrimary);
        expect(
          theme.switchTheme.trackColor!.resolve({WidgetState.selected}),
          primary,
        );
        expect(
          theme.switchTheme.thumbColor!.resolve({WidgetState.selected}),
          scheme.onPrimary,
        );
        expectReadable(
          theme.textTheme.bodyMedium!.color!,
          theme.scaffoldBackgroundColor,
          '$name/$mode body text',
        );
        expectReadable(
          theme.textTheme.bodySmall!.color!,
          theme.scaffoldBackgroundColor,
          '$name/$mode small text',
        );

        for (final paper in QuranColors.paperOptions) {
          // Accent headings/labels on the paper, adjusted, read.
          expectReadable(
            QuranColors.accentForPaper(primary, paper),
            paper,
            '$name/$mode adjusted primary on paper $paper',
          );
          expectReadable(
            QuranColors.accentForPaper(accent, paper),
            paper,
            '$name/$mode adjusted accent on paper $paper',
          );
          // Paper text and paper-derived surfaces read.
          final onPaper = QuranColors.onPaper(paper);
          expectReadable(onPaper, paper, 'onPaper on $paper');
          expectReadable(
            onPaper,
            QuranColors.paperSurface(paper),
            'onPaper on surface of $paper',
          );
          expectReadable(
            onPaper,
            QuranColors.paperCard(paper),
            'onPaper on card of $paper',
          );
        }
      }
    }
  });

  testWidgets('custom white/black accents still generate readable themes', (
    tester,
  ) async {
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(392.72, 800.72),
        builder: (context, child) => const SizedBox.shrink(),
      ),
    );
    for (final accent in [
      Colors.white,
      Colors.black,
      const Color(0xFF777777),
    ]) {
      final theme = AppThemes.createMushafTheme(accent);
      for (final data in [theme.light, theme.dark]) {
        expectReadable(
          data.colorScheme.onPrimary,
          data.primaryColor,
          'onPrimary for custom $accent',
        );
        expectReadable(
          data.colorScheme.onSurface,
          data.colorScheme.surface,
          'onSurface for custom $accent',
        );
      }
      // Dark primary always reads on black, whatever was picked.
      expectReadable(theme.dark.primaryColor, Colors.black, 'dark $accent');
    }
  });

  group('decorative Mushaf gold (item 7)', () {
    test('one gold, two derivatives, readable on every paper', () {
      for (final paper in QuranColors.paperOptions) {
        final gold = QuranColors.mushafGold(paper);
        expectReadable(
          gold,
          paper,
          'mushaf gold on ${QuranColors.paperName(paper)}',
        );
        // Hizb-chip text sits on the gold's own 12% tint over the paper.
        final chipBg = Color.alphaBlend(gold.withValues(alpha: 0.12), paper);
        expectReadable(
          gold,
          chipBg,
          'hizb chip on ${QuranColors.paperName(paper)}',
        );
        // Fehres star sits on the paper card; its number on the gold.
        expectReadable(gold, QuranColors.paperCard(paper), 'fehres star');
        expectReadable(QuranColors.onAccent(gold), gold, 'star number');
      }
      expect(
        QuranColors.mushafGold(QuranColors.paperCream),
        QuranColors.mushafGoldOnLight,
      );
      expect(
        QuranColors.mushafGold(QuranColors.paperNavy),
        QuranColors.mushafGoldOnDark,
      );
      // Dialogs on white / 1E1E1E (reciter picker, quality picker).
      expectReadable(QuranColors.mushafGoldOnLight, Colors.white, 'gold/white');
      expectReadable(
        QuranColors.mushafGoldOnDark,
        const Color(0xFF1E1E1E),
        'gold/dark dialog',
      );
    });

    test('verse-player gold stays visible on every family accent', () {
      // The player pill is a bold label + icon on the accent surface;
      // no gold reaches 4.5:1 there (white itself is 4.52–5.75), so
      // the floor is the old FFD54F's neighbourhood, ≥2.9:1.
      for (final accent in [
        QuranColors.accentBlue,
        QuranColors.accentRed,
        QuranColors.accentCyan,
        QuranColors.accentGreen,
      ]) {
        for (final surface in [accent, QuranColors.darkAccent(accent)]) {
          expect(
            QuranColors.contrastRatio(QuranColors.mushafGoldOnDark, surface),
            greaterThanOrEqualTo(2.9),
            reason: 'player gold on $surface',
          );
        }
      }
    });
  });
}
