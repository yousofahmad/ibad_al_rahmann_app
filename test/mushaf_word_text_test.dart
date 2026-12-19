import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/core/mushaf_tashkeel_spans.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/core/mushaf_word_text.dart';
import 'package:ibad_al_rahmann/models/mistake_model.dart';

MistakeModel mistakeOf(MistakeType type, {int? letterIndex, int? markIndex}) =>
    MistakeModel(
      surah: 1,
      ayah: 1,
      wordPosition: 1,
      mistakeTypeIndex: type.index,
      contextIndex: MistakeContext.reading.index,
      scopeIndex: MistakeScope.general.index,
      letterIndex: letterIndex,
      markIndex: markIndex,
    );

void main() {
  const baseStyle = TextStyle(height: 1.0, fontSize: 42, color: Colors.black);

  Future<void> pumpWord(
    WidgetTester tester, {
    required String wordText,
    required List<MistakeModel> mistakes,
    bool isUnicodeFont = true,
    bool unicodeWordKnown = true,
    String? unicodeWord,
    bool isWordActive = false,
    bool isVerseHighlighted = false,
    bool isSelectedOrNav = false,
    bool isDarkPaper = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: MushafWordText(
              wordText: wordText,
              baseStyle: baseStyle,
              mistakes: mistakes,
              isUnicodeFont: isUnicodeFont,
              unicodeWordKnown: unicodeWordKnown,
              unicodeWord: unicodeWord,
              isWordActive: isWordActive,
              isVerseHighlighted: isVerseHighlighted,
              isSelectedOrNav: isSelectedOrNav,
              isVisible: true,
              isDarkPaper: isDarkPaper,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// The background colour of the word container (transparent when no
  /// highlight applies).
  Color containerColor(WidgetTester tester) {
    final container = tester.widget<Container>(find.byType(Container).first);
    final decoration = container.decoration! as BoxDecoration;
    return decoration.color!;
  }

  /// The root TextSpan of the rendered word (Text.rich), or null when
  /// the word renders as a plain Text.
  TextSpan? richSpan(WidgetTester tester) {
    final textWidget = tester.widget<Text>(find.byType(Text));
    final span = textWidget.textSpan;
    return span is TextSpan ? span : null;
  }

  group('MushafWordText — tashkeel mistakes', () {
    testWidgets('tashkeel renders red diacritics, no red background', (
      tester,
    ) async {
      await pumpWord(
        tester,
        wordText: 'بِسۡمِ',
        mistakes: [mistakeOf(MistakeType.tashkeel)],
      );

      // No whole-word red background.
      expect(containerColor(tester), Colors.transparent);

      // The word renders as rich text with red diacritic spans.
      final span = richSpan(tester);
      expect(span, isNotNull);
      final children = span!.children!.cast<TextSpan>();
      expect(children.map((s) => s.text).join(), 'بِسۡمِ');
      final redSpans = children
          .where((s) => s.style?.color == kTashkeelDiacriticRed)
          .toList();
      expect(redSpans.length, 3); // kasra, U+06E1, kasra
      expect(
        children
            .where((s) => s.style?.color != kTashkeelDiacriticRed)
            .map((s) => s.text)
            .join(),
        'بسم',
      );
    });

    testWidgets('tashkeel in PUA mode keeps the red background', (
      tester,
    ) async {
      await pumpWord(
        tester,
        wordText: 'بِسۡمِ',
        mistakes: [mistakeOf(MistakeType.tashkeel)],
        isUnicodeFont: false,
      );

      expect(
        containerColor(tester),
        const Color(0xFFE53935).withValues(alpha: 0.55),
      );
      expect(richSpan(tester), isNull);
      expect(tester.widget<Text>(find.byType(Text)).data, 'بِسۡمِ');
    });

    testWidgets('tashkeel with unknown Unicode word keeps red background', (
      tester,
    ) async {
      await pumpWord(
        tester,
        wordText: 'بِسۡمِ',
        mistakes: [mistakeOf(MistakeType.tashkeel)],
        unicodeWordKnown: false,
      );

      expect(
        containerColor(tester),
        const Color(0xFFE53935).withValues(alpha: 0.55),
      );
      expect(richSpan(tester), isNull);
    });

    testWidgets('tashkeel on a mark-less word keeps the red background', (
      tester,
    ) async {
      await pumpWord(
        tester,
        wordText: 'من',
        mistakes: [mistakeOf(MistakeType.tashkeel)],
      );

      expect(
        containerColor(tester),
        const Color(0xFFE53935).withValues(alpha: 0.55),
      );
      expect(richSpan(tester), isNull);
    });

    testWidgets('tashkeel keeps the gold background while playing', (
      tester,
    ) async {
      await pumpWord(
        tester,
        wordText: 'بِسۡمِ',
        mistakes: [mistakeOf(MistakeType.tashkeel)],
        isWordActive: true,
      );

      // Gold playback highlight is untouched; diacritics still red.
      expect(
        containerColor(tester),
        const Color(0xFFE5A93C).withValues(alpha: 0.70),
      );
      expect(richSpan(tester), isNotNull);
    });
  });

  group('MushafWordText — other mistake types', () {
    testWidgets('word swap keeps the whole-word red background', (
      tester,
    ) async {
      await pumpWord(
        tester,
        wordText: 'بِسۡمِ',
        mistakes: [mistakeOf(MistakeType.wordSwap)],
      );

      expect(
        containerColor(tester),
        const Color(0xFFE53935).withValues(alpha: 0.55),
      );
      expect(richSpan(tester), isNull);
      expect(tester.widget<Text>(find.byType(Text)).data, 'بِسۡمِ');
    });

    testWidgets('unmarked word has no background', (tester) async {
      await pumpWord(tester, wordText: 'بِسۡمِ', mistakes: const []);

      expect(containerColor(tester), Colors.transparent);
      expect(richSpan(tester), isNull);
    });

    testWidgets('unmarked playing verse keeps the gold background', (
      tester,
    ) async {
      await pumpWord(
        tester,
        wordText: 'بِسۡمِ',
        mistakes: const [],
        isVerseHighlighted: true,
      );

      expect(
        containerColor(tester),
        const Color(0xFFE5A93C).withValues(alpha: 0.45),
      );
      expect(richSpan(tester), isNull);
    });
  });
  group('MushafWordText — PUA scoped segments', () {
    Finder segmentFinder() => find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('mistake-segment-'),
    );

    testWidgets('PUA tashkeel on one letter: highlight on mark, no bar', (
      tester,
    ) async {
      await pumpWord(
        tester,
        wordText: '\uE000', // PUA page glyph
        mistakes: [
          mistakeOf(MistakeType.tashkeel, letterIndex: 1, markIndex: 0),
        ],
        isUnicodeFont: false,
        unicodeWord: 'بِسۡمِ',
      );
      expect(containerColor(tester), Colors.transparent);
      expect(segmentFinder(), findsOneWidget);
      final wordRect = tester.getRect(find.byType(Text));
      final segmentRect = tester.getRect(segmentFinder());
      // Scoped to the middle letter: narrower than the word, but a
      // full-height highlight ON the mark — never an underline bar
      // (Yousef, 2026-12-19).
      expect(segmentRect.width, lessThan(wordRect.width));
      expect(segmentRect.height, closeTo(wordRect.height, 1));
      expect(segmentRect.top, closeTo(wordRect.top, 1));
    });

    testWidgets('PUA letter mistake: slice only, no background', (
      tester,
    ) async {
      await pumpWord(
        tester,
        wordText: '\uE000',
        mistakes: [mistakeOf(MistakeType.letterSwap, letterIndex: 0)],
        isUnicodeFont: false,
        unicodeWord: 'بِسۡمِ',
      );
      expect(containerColor(tester), Colors.transparent);
      expect(segmentFinder(), findsOneWidget);
      final wordRect = tester.getRect(find.byType(Text));
      final segmentRect = tester.getRect(segmentFinder());
      expect(segmentRect.width, lessThan(wordRect.width));
      // First letter in RTL is the rightmost slice.
      expect(segmentRect.right, closeTo(wordRect.right, 1));
    });

    testWidgets('PUA word swap keeps whole-word red background', (
      tester,
    ) async {
      await pumpWord(
        tester,
        wordText: '\uE000',
        mistakes: [mistakeOf(MistakeType.wordSwap)],
        isUnicodeFont: false,
        unicodeWord: 'بِسۡمِ',
      );
      expect(
        containerColor(tester),
        const Color(0xFFE53935).withValues(alpha: 0.55),
      );
      expect(segmentFinder(), findsNothing);
    });

    testWidgets('PUA split-exception (no Unicode word) keeps background', (
      tester,
    ) async {
      await pumpWord(
        tester,
        wordText: '\uE000',
        mistakes: [mistakeOf(MistakeType.tashkeel, letterIndex: 0)],
        isUnicodeFont: false,
        unicodeWordKnown: false,
      );
      expect(
        containerColor(tester),
        const Color(0xFFE53935).withValues(alpha: 0.55),
      );
      expect(segmentFinder(), findsNothing);
    });
  });
}
