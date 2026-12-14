import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/features/quran/ui/quran_colors.dart';

void main() {
  group('QuranColors contrast', () {
    test('black on white is 21:1 and identical colours are 1:1', () {
      expect(
        QuranColors.contrastRatio(Colors.black, Colors.white),
        closeTo(21, 0.01),
      );
      expect(
        QuranColors.contrastRatio(Colors.blue, Colors.blue),
        closeTo(1, 0.001),
      );
    });

    test('readableOn picks black for light paper and white for dark paper', () {
      expect(QuranColors.readableOn(const Color(0xFFFFF9E5)), Colors.black);
      expect(QuranColors.readableOn(const Color(0xFF001F3F)), Colors.white);
      expect(QuranColors.onPaper(null), Colors.black);
    });

    test('readableOn stays at or above 4.5:1 for mid-tone papers', () {
      for (final paper in const [
        Color(0xFF777777),
        Color(0xFF8A8A8A),
        Color(0xFFD0A871),
        Color(0xFF00838F),
      ]) {
        final font = QuranColors.readableOn(paper);
        expect(
          QuranColors.contrastRatio(font, paper),
          greaterThanOrEqualTo(QuranColors.minimumTextContrast),
          reason: 'paper $paper with font $font',
        );
      }
    });

    test('adjustedForText darkens a light accent on white paper', () {
      const gold = Color(0xFFD0A871);
      final adjusted = QuranColors.adjustedForText(gold, Colors.white);
      expect(adjusted, isNot(gold));
      expect(
        QuranColors.contrastRatio(adjusted, Colors.white),
        greaterThanOrEqualTo(QuranColors.minimumTextContrast),
      );
    });

    test('adjustedForText lightens a dark accent on black paper', () {
      const navy = Color(0xFF001F3F);
      final adjusted = QuranColors.adjustedForText(navy, Colors.black);
      expect(adjusted, isNot(navy));
      expect(
        QuranColors.contrastRatio(adjusted, Colors.black),
        greaterThanOrEqualTo(QuranColors.minimumTextContrast),
      );
    });

    test('adjustedForText leaves an already readable accent unchanged', () {
      expect(
        QuranColors.adjustedForText(QuranColors.accentBlue, Colors.white),
        QuranColors.accentBlue,
      );
    });

    test('warning triggers for a hard-to-read custom accent only', () {
      expect(
        QuranColors.needsContrastWarning(
          accent: const Color(0xFFFFEB3B),
          paper: Colors.white,
        ),
        isTrue,
      );
      expect(
        QuranColors.needsContrastWarning(
          accent: QuranColors.accentBlue,
          paper: Colors.white,
        ),
        isFalse,
      );
      expect(
        QuranColors.needsContrastWarning(
          accent: QuranColors.accentBlue,
          paper: QuranColors.accentBlue,
        ),
        isTrue,
      );
    });

    test('gold is not a Mushaf accent and falls back to blue', () {
      expect(QuranColors.accentFromKey('gold'), QuranColors.accentBlue);
      expect(QuranColors.accentFromKey(null), QuranColors.accentBlue);
      expect(
        QuranColors.accentFromKey('custom_ff123456'),
        const Color(0xFF123456),
      );
    });
  });
}
