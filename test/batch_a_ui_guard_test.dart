import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hijri/hijri_calendar.dart';
import 'package:ibad_al_rahmann/features/quran/ui/quran_colors.dart';
import 'package:ibad_al_rahmann/models/fasting_day.dart';
import 'package:ibad_al_rahmann/screens/fasting_days_screen.dart';
import 'package:intl/date_symbol_data_local.dart';

/// Batch A UI guards (Yousef 2026-12-21):
/// 1 fasting intentions dialog in the new gold shape,
/// 3 monthly fasting-table image spacing/design,
/// 4 Mushaf fehres cards readable on every paper,
/// 5 wird prev/next text truly centred, new-khatma/delete buttons
///   back to their old colours (delete red), late warning triangle
///   yellow/red with a red glow like home.
String _read(String path) => File(path).readAsStringSync();

String _segment(String source, String start, String end) {
  final from = source.indexOf(start);
  expect(from, isNonNegative, reason: 'missing $start');
  final to = source.indexOf(end, from);
  expect(to, greaterThan(from), reason: 'missing $end after $start');
  return source.substring(from, to);
}

void main() {
  group('4 fehres cards readable on every Mushaf paper', () {
    const accents = [
      QuranColors.accentBlue,
      QuranColors.accentRed,
      QuranColors.accentCyan,
      QuranColors.accentGreen,
    ];

    test('card text + secondary clear 4.5:1, incl. theme glow', () {
      for (final paper in QuranColors.paperOptions) {
        final card = QuranColors.paperCard(paper);
        final text = QuranColors.onPaper(paper);
        expect(
          QuranColors.contrastRatio(text, card),
          greaterThanOrEqualTo(4.5),
          reason: 'text on card for paper $paper',
        );
        // The exact secondary construction the fehres cards use.
        final secondary = QuranColors.adjustedForText(
          Color.alphaBlend(text.withValues(alpha: 0.78), card),
          card,
        );
        expect(
          QuranColors.contrastRatio(secondary, card),
          greaterThanOrEqualTo(4.5),
          reason: 'secondary on card for paper $paper',
        );
        for (final accent in accents) {
          // MushafCard inner glow peaks at 0.38 alpha of the theme
          // colour over the card; text must survive that zone too.
          final glowZone = Color.alphaBlend(
            accent.withValues(alpha: 0.38),
            card,
          );
          expect(
            QuranColors.contrastRatio(text, glowZone),
            greaterThanOrEqualTo(4.5),
            reason: 'text over $accent glow on paper $paper',
          );
          expect(
            QuranColors.contrastRatio(secondary, glowZone),
            greaterThanOrEqualTo(4.5),
            reason: 'secondary over $accent glow on paper $paper',
          );
          // Marker label: accent adjusted against the card.
          final marker = QuranColors.adjustedForText(accent, card);
          expect(
            QuranColors.contrastRatio(marker, card),
            greaterThanOrEqualTo(4.5),
            reason: 'marker $accent on paper $paper',
          );
          // Active card: full-opacity onAccent secondary (alpha
          // secondary text dropped cyan to ~3.2:1).
          expect(
            QuranColors.contrastRatio(QuranColors.onAccent(accent), accent),
            greaterThanOrEqualTo(4.5),
            reason: 'active text on $accent',
          );
        }
      }
    });

    test('surah list receives and forwards the paper colour', () {
      final list = _read(
        'lib/features/quran/ui/widgets/fehres/fehres_items_list_view.dart',
      );
      // The bug: MushafCard without paperColor = cream card always,
      // white text on it in dark Mushaf mode.
      expect(list, contains('paperColor: paperColor'));
      expect(list, contains('QuranColors.onPaper(paperColor)'));
      final dialog = _read(
        'lib/features/quran/ui/widgets/fehres/quran_fehres_dialog.dart',
      );
      expect(dialog, contains('paperColor: paperColor'));
      // No alpha-dimmed secondary text left in the fehres.
      for (final source in [list, dialog]) {
        // Alpha-dimmed secondary TEXT (the avatar tint at 0.2 is a
        // background, measured separately above).
        expect(
          source,
          isNot(contains('activeTextColor.withValues(alpha: 0.7')),
        );
        expect(
          source,
          isNot(contains('activeTextColor.withValues(alpha: 0.8')),
        );
        expect(source, isNot(contains('onSurface.withAlpha')));
        expect(source, isNot(contains('alpha: 0.65')));
        expect(source, isNot(contains('alpha: 0.6)')));
      }
    });
  });

  group('1 fasting intentions dialog new gold shape', () {
    test('gold frame + medallion, no plain white/black dialog', () {
      final source = _read('lib/screens/fasting_days_screen.dart');
      final dialog = _segment(
        source,
        'void _showIntentionsDialog()',
        'void _showCustomizationSheet()',
      );
      expect(dialog, contains('GoldCard('));
      expect(dialog, contains('GoldMedallion('));
      expect(dialog, contains('backgroundColor: Colors.transparent'));
      expect(dialog, isNot(contains('Colors.black : Colors.white')));
      expect(dialog, contains('color: bodyColor'));
    });

    test('dialog text pairs clear 4.5:1 in both modes', () {
      // Dark: cream body + bright-gold title on the GoldCard inner.
      for (final bg in const [Color(0xFF33240E), Color(0xFF171006)]) {
        expect(
          QuranColors.contrastRatio(const Color(0xFFFFF6E3), bg),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          QuranColors.contrastRatio(const Color(0xFFE9CE85), bg),
          greaterThanOrEqualTo(4.5),
        );
      }
      // Light: deep-brown body + deep-gold title on the cream inner.
      for (final bg in const [Color(0xFFFFFFFF), Color(0xFFFFF6E3)]) {
        expect(
          QuranColors.contrastRatio(const Color(0xFF2A1D0B), bg),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          QuranColors.contrastRatio(const Color(0xFF856404), bg),
          greaterThanOrEqualTo(4.5),
        );
      }
    });
  });

  group('3 monthly fasting table spacing/design', () {
    test('centred cells, roomier rows, no duplicate white-day badge', () {
      final source = _read('lib/screens/fasting_days_screen.dart');
      final table = _segment(
        source,
        'Widget _buildMonthlyTable({',
        'Widget _buildDayItem(',
      );
      expect(
        table,
        contains('defaultVerticalAlignment: TableCellVerticalAlignment.middle'),
      );
      expect(table, contains('double verticalPadding = 20'));
      // Title already says الأيام البيض; a second identical badge
      // made white-day rows taller than every other row.
      expect(table, isNot(contains("'الأيام البيض'")));
    });

    test('table text pairs clear 4.5:1', () {
      const headerText = Color(0xFF0F1520);
      for (final stop in const [
        Color(0xFFE9CE85),
        Color(0xFFC9A84C),
        Color(0xFFB38728),
      ]) {
        expect(
          QuranColors.contrastRatio(headerText, stop),
          greaterThanOrEqualTo(4.5),
          reason: 'header text on $stop',
        );
      }
      // White-day row.
      expect(
        QuranColors.contrastRatio(headerText, const Color(0xFFE9CE85)),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        QuranColors.contrastRatio(
          const Color(0xFF3A2A05),
          const Color(0xFFE9CE85),
        ),
        greaterThanOrEqualTo(4.5),
      );
      // Light Gregorian date on the alternating gold tint.
      final tinted = Color.alphaBlend(
        const Color(0xFF856404).withValues(alpha: 0.14),
        Colors.white,
      );
      expect(
        QuranColors.contrastRatio(const Color(0xFF5D4037), tinted),
        greaterThanOrEqualTo(4.5),
      );
    });

    testWidgets('white-day title appears once, not title + badge', (
      tester,
    ) async {
      await initializeDateFormatting('ar');
      HijriCalendar.setLocal('ar');
      FastingDay day(int hijriDay, DateTime date, String title) => FastingDay(
        title: title,
        date: date,
        hijriDate: HijriCalendar.fromDate(date)..hDate(1447, 7, hijriDay),
        type: FastingType.monday,
      );
      tester.view.physicalSize = const Size(1080, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: FastingShareDesign(
                selectedDays: [
                  day(3, DateTime(2026, 12, 21), 'صيام الإثنين'),
                  day(13, DateTime(2026, 12, 31), 'الأيام البيض'),
                ],
                hijriMonthName: 'رجب',
                primaryColor: const Color(0xFFE9CE85),
                backgroundColor: const Color(0xFF000000),
                isTableLayout: true,
                isStoryMode: false,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('الأيام البيض'), findsOneWidget);
      expect(find.byType(Table), findsOneWidget);
    });
  });

  group('5 wird buttons + late warning', () {
    test('prev/next nav text is truly centred in the card', () {
      final source = _read('lib/features/wird/ui/khatma_details_view.dart');
      final nav = _segment(
        source,
        'Widget _buildNavButton(',
        '// ─── Text Share helpers',
      );
      // Full-width column: a shrink-wrapped Column was parked at
      // the start edge by GoldCard's Stack.
      expect(nav, contains('width: double.infinity'));
      expect(nav, contains('crossAxisAlignment: CrossAxisAlignment.center'));
      expect(nav, contains('textAlign: TextAlign.center'));
    });

    test('delete metallic red, new khatma metallic gold, both readable', () {
      final source = _read('lib/features/wird/ui/wird_dashboard_screen.dart');
      // Yousef 2026-12-23: delete is metallic too — red meaning kept
      // via MetallicButtonVariant.red, not flat red, not gold/black.
      final deleteFab = _segment(
        source,
        'MetallicButtonVariant.red',
        'New-khatma is metallic gold',
      );
      expect(deleteFab, isNot(contains('warmBlack')));
      expect(deleteFab, isNot(contains('brightGold')));
      expect(
        QuranColors.contrastRatio(
          const Color(0xFF200404),
          const Color(0xFFE53935), // worst MetallicRed stop
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        QuranColors.contrastRatio(
          const Color(0xFF201500),
          const Color(0xFFD0A871),
        ),
        greaterThanOrEqualTo(4.5),
      );
    });

    test('late warning: yellow/red triangle + red glow like home', () {
      final source = _read('lib/features/wird/ui/khatma_details_view.dart');
      final late = _segment(
        source,
        'if (daysLate > 0)',
        'else if (daysLate < 0)',
      );
      expect(late, contains('FontAwesomeIcons.triangleExclamation'));
      expect(late, contains('0xFFFFC107')); // yellow triangle (dark)
      expect(late, contains('0xFFFFD54F')); // yellow triangle (light)
      expect(late, contains('color: context.redText')); // red edge/!/glow
      expect(late, contains('GoldInnerGlow('));
      expect(late, isNot(contains('"⚠')));
      // Red text on the red-tinted card, both modes.
      final lightBg = Color.alphaBlend(
        Colors.red.withValues(alpha: 0.10),
        Colors.white,
      );
      expect(
        QuranColors.contrastRatio(const Color(0xFFC62828), lightBg),
        greaterThanOrEqualTo(4.5),
      );
      final darkBg = Color.alphaBlend(
        Colors.red.withValues(alpha: 0.15),
        Colors.black,
      );
      expect(
        QuranColors.contrastRatio(const Color(0xFFFF5252), darkBg),
        greaterThanOrEqualTo(4.5),
      );
    });
  });
}
