import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/core/mushaf_tashkeel_spans.dart';
import 'package:ibad_al_rahmann/models/mistake_model.dart';

MistakeModel mistakeOf(MistakeType type) => MistakeModel(
  surah: 1,
  ayah: 1,
  wordPosition: 1,
  mistakeTypeIndex: type.index,
  contextIndex: MistakeContext.reading.index,
  scopeIndex: MistakeScope.general.index,
);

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
        expect(isTashkeelMark(rune), isTrue, reason: 'U+${rune.toRadixString(16)}');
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
}
