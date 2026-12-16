import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/core/mushaf_tashkeel_spans.dart';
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

/// The red text of [spans], concatenated.
String redTextOf(List<dynamic> spans) => spans
    .where((s) => s.style?.color == kTashkeelDiacriticRed)
    .map((s) => s.text as String)
    .join();

void main() {
  group('isTashkeelMark', () {
    test('harakat, shadda and sukun are marks', () {
      for (final rune in <int>[
        0x064B, // fathatan
        0x064C, // dammatan
        0x064D, // kasratan
        0x064E, // fatha
        0x064F, // damma
        0x0650, // kasra
        0x0651, // shadda
        0x0652, // sukun
        0x0653, // maddah
        0x0654, // hamza above
        0x0655, // hamza below
      ]) {
        expect(
          isTashkeelMark(rune),
          isTrue,
          reason: 'U+${rune.toRadixString(16)}',
        );
      }
    });

    test('dagger alef and Quranic small-high marks are marks', () {
      expect(isTashkeelMark(0x0670), isTrue); // superscript alef
      expect(isTashkeelMark(0x0656), isTrue); // subscript alef
      expect(isTashkeelMark(0x0657), isTrue); // inverted damma
      expect(isTashkeelMark(0x06D6), isTrue); // small-high ligature
      expect(isTashkeelMark(0x06DC), isTrue); // small-high seen
      expect(isTashkeelMark(0x06E1), isTrue); // small-high dotless khah
      expect(isTashkeelMark(0x06ED), isTrue); // small-low meem
    });

    test('tatweel, alef wasla and small waw/yeh are NOT marks', () {
      expect(isTashkeelMark(0x0640), isFalse); // tatweel — stays base
      expect(isTashkeelMark(0x0671), isFalse); // alef wasla — a letter
      expect(isTashkeelMark(0x06E5), isFalse); // small waw — a letter
      expect(isTashkeelMark(0x06E6), isFalse); // small yeh — a letter
      expect(isTashkeelMark(0x0628), isFalse); // baa — a letter
      expect(isTashkeelMark(0x06DD), isFalse); // end-of-ayah sign
      expect(isTashkeelMark(0x06DE), isFalse); // rub el hizb sign
    });
  });

  group('splitTashkeelRuns', () {
    test('bismillah splits into base and mark runs, rejoining exactly', () {
      // بِسۡمِ — ba+kasra, seen+U+06E1, meem+kasra.
      const word = 'بِسۡمِ';
      final runs = splitTashkeelRuns(word);
      expect(runs.map((r) => r.text).join(), word);
      expect(runs.map((r) => r.isDiacritic), [
        false,
        true,
        false,
        true,
        false,
        true,
      ]);
      expect(runs.map((r) => r.text), ['ب', 'ِ', 'س', 'ۡ', 'م', 'ِ']);
    });

    test('dagger alef is a mark run', () {
      // ٱلرَّحْمَٰنِ — the dagger alef (U+0670) after meem is a mark.
      const word = 'ٱلرَّحْمَٰنِ';
      final runs = splitTashkeelRuns(word);
      expect(runs.map((r) => r.text).join(), word);
      final markTexts = runs
          .where((r) => r.isDiacritic)
          .map((r) => r.text)
          .toList();
      // The dagger alef merges with the preceding fatha into one mark
      // run ('َٰ'), so check containment, not a lone run.
      expect(markTexts.any((t) => t.contains('ٰ')), isTrue);
    });

    test('a word with no marks is a single base run', () {
      final runs = splitTashkeelRuns('من');
      expect(runs.length, 1);
      expect(runs.single.isDiacritic, isFalse);
      expect(runs.single.text, 'من');
    });

    test('tatweel stays in a base run', () {
      // كِتَـابٌ — tatweel (U+0640) between ta and alef is base.
      const word = 'كِتَـابٌ';
      final runs = splitTashkeelRuns(word);
      expect(runs.map((r) => r.text).join(), word);
      final baseText = runs
          .where((r) => !r.isDiacritic)
          .map((r) => r.text)
          .join();
      expect(baseText, contains('ـ'));
      expect(
        runs.where((r) => r.isDiacritic).map((r) => r.text).join(),
        isNot(contains('ـ')),
      );
    });

    test('empty word returns no runs', () {
      expect(splitTashkeelRuns(''), isEmpty);
    });
  });

  group('buildTashkeelSpans', () {
    test('only diacritic spans carry the red colour', () {
      const word = 'بِسۡمِ';
      final spans = buildTashkeelSpans(word);
      expect(spans.map((s) => s.text).join(), word);
      for (final span in spans) {
        final isMark = span.text!.runes.every(isTashkeelMark);
        if (isMark) {
          expect(span.style?.color, kTashkeelDiacriticRed);
        } else {
          expect(span.style?.color, isNull);
        }
      }
      // Three red spans (kasra, U+06E1, kasra) and three base spans.
      expect(
        spans.where((s) => s.style?.color == kTashkeelDiacriticRed).length,
        3,
      );
    });

    test('a mark-less word has no red spans', () {
      final spans = buildTashkeelSpans('من');
      expect(spans.length, 1);
      expect(spans.single.style?.color, isNull);
    });
  });

  group('shouldShowTashkeelDiacritics', () {
    test('tashkeel + unicode + known word + marks shows diacritics', () {
      expect(
        shouldShowTashkeelDiacritics(
          mistakes: [mistakeOf(MistakeType.tashkeel)],
          isUnicodeFont: true,
          unicodeWordKnown: true,
          wordText: 'بِسۡمِ',
        ),
        isTrue,
      );
    });

    test('a non-tashkeel mistake keeps the red background', () {
      for (final type in [
        MistakeType.pronunciation,
        MistakeType.letterSwap,
        MistakeType.wordSwap,
        MistakeType.omission,
        MistakeType.addition,
      ]) {
        expect(
          shouldShowTashkeelDiacritics(
            mistakes: [mistakeOf(type)],
            isUnicodeFont: true,
            unicodeWordKnown: true,
            wordText: 'بِسۡمِ',
          ),
          isFalse,
          reason: '$type must keep the background',
        );
      }
    });

    test('mixed tashkeel + non-tashkeel keeps the red background', () {
      expect(
        shouldShowTashkeelDiacritics(
          mistakes: [
            mistakeOf(MistakeType.tashkeel),
            mistakeOf(MistakeType.wordSwap),
          ],
          isUnicodeFont: true,
          unicodeWordKnown: true,
          wordText: 'بِسۡمِ',
        ),
        isFalse,
      );
    });

    test('PUA mode falls back to the red background', () {
      expect(
        shouldShowTashkeelDiacritics(
          mistakes: [mistakeOf(MistakeType.tashkeel)],
          isUnicodeFont: false,
          unicodeWordKnown: true,
          wordText: 'بِسۡمِ',
        ),
        isFalse,
      );
    });

    test('unknown Unicode word (split-exception ayah) falls back', () {
      expect(
        shouldShowTashkeelDiacritics(
          mistakes: [mistakeOf(MistakeType.tashkeel)],
          isUnicodeFont: true,
          unicodeWordKnown: false,
          wordText: 'بِسۡمِ',
        ),
        isFalse,
      );
    });

    test('a mark-less word keeps the red background', () {
      expect(
        shouldShowTashkeelDiacritics(
          mistakes: [mistakeOf(MistakeType.tashkeel)],
          isUnicodeFont: true,
          unicodeWordKnown: true,
          wordText: 'من',
        ),
        isFalse,
      );
    });

    test('no mistakes never shows diacritics', () {
      expect(
        shouldShowTashkeelDiacritics(
          mistakes: const [],
          isUnicodeFont: true,
          unicodeWordKnown: true,
          wordText: 'بِسۡمِ',
        ),
        isFalse,
      );
    });
  });

  group('splitWordGraphemes (per-letter selection indexing)', () {
    test('bismillah: 3 letters, each with its mark', () {
      // بِسۡمِ — ba+kasra, seen+U+06E1, meem+kasra.
      const word = 'بِسۡمِ';
      final graphemes = splitWordGraphemes(word);
      expect(graphemes.length, 3);
      expect(graphemes.map((g) => g.base), ['ب', 'س', 'م']);
      expect(graphemes.map(graphemeText).join(), word);
      expect(graphemes[0].marks, [0x0650]);
      expect(graphemes[1].marks, [0x06E1]);
    });

    test('shadda + fatha stay on their letter', () {
      // ٱلرَّحْمَٰنِ — ra carries shadda + fatha; meem fatha +
      // dagger alef.
      const word = 'ٱلرَّحْمَٰنِ';
      final graphemes = splitWordGraphemes(word);
      expect(graphemes.map(graphemeText).join(), word);
      final ra = graphemes.firstWhere((g) => g.base == 'ر');
      // Shadda + fatha, in the word's own code-point order.
      expect(ra.marks.toSet(), {0x0651, 0x064E});
      final meem = graphemes.firstWhere((g) => g.base == 'م');
      expect(meem.marks, contains(0x0670)); // dagger alef
    });

    test('tatweel attaches to the previous letter, not its own', () {
      // كِتَـابٌ — tatweel stretches the ta.
      const word = 'كِتَـابٌ';
      final graphemes = splitWordGraphemes(word);
      expect(graphemes.map(graphemeText).join(), word);
      expect(graphemes.map((g) => g.base), ['ك', 'ت', 'ا', 'ب']);
      expect(graphemes[1].marks, contains(0x0640));
    });

    test('small waw is its own letter', () {
      // لَهُۥ — ha+damma, small waw.
      const word = 'لَهُۥ';
      final graphemes = splitWordGraphemes(word);
      expect(graphemes.map(graphemeText).join(), word);
      expect(graphemes.last.base, 'ۥ');
    });

    test('empty word returns no graphemes', () {
      expect(splitWordGraphemes(''), isEmpty);
    });
  });

  group('buildMistakeSpans (only the chosen part is red)', () {
    const word = 'بِسۡمِ'; // ba+kasra seen+mark meem+kasra

    test('tashkeel on one letter colours only that letter marks', () {
      final spans = buildMistakeSpans(word, [
        mistakeOf(MistakeType.tashkeel, letterIndex: 2),
      ]);
      expect(spans.map((s) => s.text).join(), word);
      expect(redTextOf(spans), 'ِ'); // meem's kasra only
    });

    test('tashkeel whole word (legacy) colours every mark', () {
      final spans = buildMistakeSpans(word, [mistakeOf(MistakeType.tashkeel)]);
      expect(redTextOf(spans), 'ِِۡ');
    });

    test('one chosen mark: shadda red, fatha not', () {
      // ٱلرَّحْمَٰنِ — ra is grapheme index 2 (wasla, lam, ra...),
      // its marks are [shadda, fatha].
      const rahman = 'ٱلرَّحْمَٰنِ';
      final graphemes = splitWordGraphemes(rahman);
      final raIndex = graphemes.indexWhere((g) => g.base == 'ر');
      final shaddaIndex = graphemes[raIndex].marks.indexOf(0x0651);
      final spans = buildMistakeSpans(rahman, [
        mistakeOf(
          MistakeType.tashkeel,
          letterIndex: raIndex,
          markIndex: shaddaIndex,
        ),
      ]);
      expect(spans.map((s) => s.text).join(), rahman);
      expect(redTextOf(spans), 'ّ'); // shadda only
    });

    test('letter type on one letter colours that letter with marks', () {
      final spans = buildMistakeSpans(word, [
        mistakeOf(MistakeType.letterSwap, letterIndex: 1),
      ]);
      expect(spans.map((s) => s.text).join(), word);
      expect(redTextOf(spans), 'سۡ'); // seen + its mark
    });

    test('wordSwap and letter-less letter types colour nothing here', () {
      for (final type in [
        MistakeType.wordSwap,
        MistakeType.pronunciation,
        MistakeType.omission,
        MistakeType.addition,
      ]) {
        final spans = buildMistakeSpans(word, [mistakeOf(type)]);
        expect(redTextOf(spans), '', reason: '$type keeps background');
      }
    });

    test('out-of-range letter index colours nothing (no crash)', () {
      final spans = buildMistakeSpans(word, [
        mistakeOf(MistakeType.tashkeel, letterIndex: 99),
      ]);
      expect(spans.map((s) => s.text).join(), word);
      expect(redTextOf(spans), '');
    });
  });

  group('shouldShowTashkeelDiacritics per-letter', () {
    const word = 'بِسۡمِ';

    test('letter type WITH a chosen letter shows text-only red', () {
      for (final type in [
        MistakeType.pronunciation,
        MistakeType.letterSwap,
        MistakeType.omission,
        MistakeType.addition,
      ]) {
        expect(
          shouldShowTashkeelDiacritics(
            mistakes: [mistakeOf(type, letterIndex: 0)],
            isUnicodeFont: true,
            unicodeWordKnown: true,
            wordText: word,
          ),
          isTrue,
          reason: '$type with letterIndex',
        );
      }
    });

    test('wordSwap keeps background even with a letter index', () {
      expect(
        shouldShowTashkeelDiacritics(
          mistakes: [mistakeOf(MistakeType.wordSwap, letterIndex: 0)],
          isUnicodeFont: true,
          unicodeWordKnown: true,
          wordText: word,
        ),
        isFalse,
      );
    });

    test('tashkeel on a mark-less letter keeps the background', () {
      // من — no marks at all.
      expect(
        shouldShowTashkeelDiacritics(
          mistakes: [mistakeOf(MistakeType.tashkeel, letterIndex: 0)],
          isUnicodeFont: true,
          unicodeWordKnown: true,
          wordText: 'من',
        ),
        isFalse,
      );
    });

    test('PUA mode keeps background even with a chosen letter', () {
      expect(
        shouldShowTashkeelDiacritics(
          mistakes: [mistakeOf(MistakeType.letterSwap, letterIndex: 0)],
          isUnicodeFont: false,
          unicodeWordKnown: true,
          wordText: word,
        ),
        isFalse,
      );
    });
  });
  group('mistakeMarkSegments (PUA scoped overlay)', () {
    const word = 'بِسۡمِ'; // ب س م — 3 graphemes, RTL: ب rightmost

    test('tashkeel on one letter marks only that letter slice', () {
      final segments = mistakeMarkSegments(word, [
        mistakeOf(MistakeType.tashkeel, letterIndex: 1, markIndex: 0),
      ]);
      expect(segments, hasLength(1));
      expect(segments.single.kind, MistakeMarkKind.tashkeel);
      // Middle letter: neither edge of the word is touched.
      expect(segments.single.leftFraction, greaterThan(0));
      expect(segments.single.rightFraction, lessThan(1));
      expect(
        segments.single.rightFraction - segments.single.leftFraction,
        lessThan(0.6),
      );
    });

    test('letter mistake marks only that letter slice', () {
      final first = mistakeMarkSegments(word, [
        mistakeOf(MistakeType.letterSwap, letterIndex: 0),
      ]).single;
      final last = mistakeMarkSegments(word, [
        mistakeOf(MistakeType.pronunciation, letterIndex: 2),
      ]).single;
      expect(first.kind, MistakeMarkKind.letter);
      // RTL: first letter is the rightmost slice, last is leftmost.
      expect(first.rightFraction, closeTo(1, 0.05));
      expect(last.leftFraction, closeTo(0, 0.05));
      expect(first.leftFraction, greaterThan(last.rightFraction - 0.05));
    });

    test('legacy whole-word tashkeel bars each marked letter only', () {
      final segments = mistakeMarkSegments(word, [
        mistakeOf(MistakeType.tashkeel),
      ]);
      expect(segments, hasLength(3));
      expect(segments.every((s) => s.kind == MistakeMarkKind.tashkeel), isTrue);
    });

    test('word swap and letter-less types get no segment', () {
      expect(
        mistakeMarkSegments(word, [mistakeOf(MistakeType.wordSwap)]),
        isEmpty,
      );
      expect(
        mistakeMarkSegments(word, [mistakeOf(MistakeType.omission)]),
        isEmpty,
      );
      expect(
        mistakesUseScopedSegments(word, [mistakeOf(MistakeType.wordSwap)]),
        isFalse,
      );
    });

    test('mark-less tashkeel target gets no segment', () {
      expect(
        mistakeMarkSegments('من', [
          mistakeOf(MistakeType.tashkeel, letterIndex: 0),
        ]),
        isEmpty,
      );
    });
  });
}
