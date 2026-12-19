import 'package:flutter/widgets.dart';
import 'package:ibad_al_rahmann/models/mistake_model.dart';

/// Red colour for tashkeel diacritics (same hue as the whole-word red
/// mistake background, 0xFFE53935, at full opacity so it reads on both
/// light and dark paper).
const Color kTashkeelDiacriticRed = Color(0xFFE53935);

/// Whether [rune] is an Arabic diacritic (tashkeel / Quranic annotation
/// mark) — a non-spacing mark, never a base letter.
///
/// Covered (all Unicode category Mn, verified against the verse text in
/// the `quran` package):
/// * U+064B–U+065F — fathatan/dammatan/kasratan, fatha/damma/kasra,
///   shadda, sukun, maddah, hamza above/below, subscript alef, inverted
///   damma, noon ghunna, …
/// * U+0670 — superscript alef (dagger alef).
/// * U+06D6–U+06DC, U+06DF–U+06E4, U+06E7–U+06E8, U+06EA–0x06ED —
///   Quranic small-high/small-low annotation signs.
///
/// Deliberately NOT diacritics (they stay the base text colour):
/// * U+0640 tatweel (category Lm — a filler, not a mark).
/// * U+0671 alef wasla (category Lo — a base letter).
/// * U+06E5 small waw / U+06E6 small yeh (category Lm — pronounced
///   small letters, same category as tatweel).
/// * U+06DD end of ayah (Cf), U+06DE start of rub el hizb (So),
///   U+06E9 place of sajdah (So) — standalone symbols, not marks.
bool isTashkeelMark(int rune) {
  if (rune >= 0x064B && rune <= 0x065F) return true;
  if (rune == 0x0670) return true;
  if (rune >= 0x06D6 && rune <= 0x06DC) return true;
  if (rune >= 0x06DF && rune <= 0x06E4) return true;
  if (rune >= 0x06E7 && rune <= 0x06E8) return true;
  if (rune >= 0x06EA && rune <= 0x06ED) return true;
  return false;
}

/// One run of a word: [text] that is either all diacritics
/// ([isDiacritic] true) or all base letters.
typedef TashkeelRun = ({String text, bool isDiacritic});

/// Splits a Unicode Arabic [word] into consecutive base-letter and
/// diacritic runs. A diacritic run never stands alone at the start of
/// the returned list without its base letters — runs are kept in
/// order, so `runs.map((r) => r.text).join()` is exactly [word].
///
/// A word with no diacritics returns a single base run.
List<TashkeelRun> splitTashkeelRuns(String word) {
  final runs = <TashkeelRun>[];
  final current = StringBuffer();
  var currentIsDiacritic = false;
  var started = false;
  for (final rune in word.runes) {
    final isMark = isTashkeelMark(rune);
    if (!started) {
      started = true;
      currentIsDiacritic = isMark;
      current.writeCharCode(rune);
      continue;
    }
    if (isMark != currentIsDiacritic) {
      runs.add((text: current.toString(), isDiacritic: currentIsDiacritic));
      current.clear();
      currentIsDiacritic = isMark;
    }
    current.writeCharCode(rune);
  }
  if (started) {
    runs.add((text: current.toString(), isDiacritic: currentIsDiacritic));
  }
  return runs;
}

/// Whether [word] contains at least one diacritic mark.
bool hasTashkeelMarks(String word) {
  for (final rune in word.runes) {
    if (isTashkeelMark(rune)) return true;
  }
  return false;
}

/// Builds the spans that render [word] with ONLY its diacritics in
/// [diacriticColor]; base letters carry no colour override so they
/// inherit the surrounding text style. The spans join back to exactly
/// [word].
List<TextSpan> buildTashkeelSpans(
  String word, {
  Color diacriticColor = kTashkeelDiacriticRed,
}) {
  return splitTashkeelRuns(word)
      .map(
        (run) => TextSpan(
          text: run.text,
          style: run.isDiacritic ? TextStyle(color: diacriticColor) : null,
        ),
      )
      .toList();
}

/// One letter of a word with its diacritics: [base] is the base
/// letter (a single rune, except a leading run of marks with an empty
/// base), [marks] are its diacritic runes in order. `base + marks`
/// over all graphemes rejoins to exactly the word.
///
/// Tatweel (U+0640) attaches to the PREVIOUS letter's marks: it is a
/// stretch of that letter, not a letter of its own to select. ZWNJ /
/// ZWJ (U+200C/U+200D) attach the same way. Small waw/yeh
/// (U+06E5/U+06E6) and alef wasla (U+0671) are base letters.
typedef WordGrapheme = ({String base, List<int> marks});

bool _attachesToPrevious(int rune) =>
    isTashkeelMark(rune) || rune == 0x0640 || rune == 0x200C || rune == 0x200D;

/// Splits a Unicode Arabic [word] into letters-with-their-tashkeel,
/// in reading order. This is the indexing [MistakeModel.letterIndex]
/// refers to (0-based) and what the marking sheet offers as tappable
/// letters.
List<WordGrapheme> splitWordGraphemes(String word) {
  final graphemes = <WordGrapheme>[];
  for (final rune in word.runes) {
    if (_attachesToPrevious(rune) && graphemes.isNotEmpty) {
      graphemes.last.marks.add(rune);
    } else if (_attachesToPrevious(rune)) {
      // Word starts with a mark (should not happen in Quran text):
      // keep it as a base-less grapheme so nothing is lost.
      graphemes.add((base: '', marks: [rune]));
    } else {
      graphemes.add((base: String.fromCharCode(rune), marks: <int>[]));
    }
  }
  return graphemes;
}

/// The grapheme as displayed text (base + its marks).
String graphemeText(WordGrapheme grapheme) =>
    grapheme.base + String.fromCharCodes(grapheme.marks);

/// Whether [mistake] can be shown by colouring part of the word's
/// TEXT red (no whole-word background), given the word's [graphemes]:
///
/// * تشكيل — always: whole word (letterIndex null, legacy) colours
///   every mark; a chosen letter colours only its marks (or the one
///   chosen mark). Needs at least one mark in the targeted scope, or
///   the mistake would be invisible.
/// * نطق / تبديل حرف / حذف / زيادة with a chosen letter — that letter
///   (base + its marks) red.
/// * تبديل كلمة, and letter types without a chosen letter — whole
///   word, so the red background stays.
bool mistakeColorsTextOnly(MistakeModel mistake, List<WordGrapheme> graphemes) {
  final letterIndex = mistake.letterIndex;
  final letterInRange =
      letterIndex != null && letterIndex >= 0 && letterIndex < graphemes.length;
  switch (mistake.mistakeType) {
    case MistakeType.tashkeel:
      if (letterIndex == null) {
        return graphemes.any((g) => g.marks.any(isTashkeelMark));
      }
      if (!letterInRange) return false;
      final marks = graphemes[letterIndex].marks;
      final markIndex = mistake.markIndex;
      if (markIndex == null) return marks.any(isTashkeelMark);
      return markIndex >= 0 &&
          markIndex < marks.length &&
          isTashkeelMark(marks[markIndex]);
    case MistakeType.pronunciation:
    case MistakeType.letterSwap:
    case MistakeType.omission:
    case MistakeType.addition:
      return letterInRange;
    case MistakeType.wordSwap:
      return false;
  }
}

/// Builds the spans that render [word] with ONLY the mistaken
/// letter/tashkeel in [redColor] (Yousef, 2026-12-14: each tashkeel
/// and each letter selectable on its own, only that part red — never
/// the whole word when a letter was chosen).
///
/// Per mistake: تشكيل colours the targeted marks only (whole word /
/// one letter / one mark); letter types with a chosen letter colour
/// that letter with its marks. Mistakes that need the background
/// (see [mistakeColorsTextOnly]) contribute nothing here — the caller
/// paints the background for those. Spans join back to exactly
/// [word]; adjacent same-colour runs are merged.
List<TextSpan> buildMistakeSpans(
  String word,
  List<MistakeModel> mistakes, {
  Color redColor = kTashkeelDiacriticRed,
}) {
  final graphemes = splitWordGraphemes(word);
  // Per-rune red flags, parallel to word.runes.
  final red = List<bool>.filled(word.runes.length, false);
  // Rune offset of each grapheme's base and of each of its marks.
  final baseOffsets = <int>[];
  final markOffsets = <List<int>>[];
  var offset = 0;
  for (final grapheme in graphemes) {
    baseOffsets.add(offset);
    offset += grapheme.base.runes.length;
    final offsets = <int>[];
    for (final _ in grapheme.marks) {
      offsets.add(offset);
      offset += 1;
    }
    markOffsets.add(offsets);
  }

  for (final mistake in mistakes) {
    if (!mistakeColorsTextOnly(mistake, graphemes)) continue;
    final letterIndex = mistake.letterIndex;
    if (mistake.mistakeType == MistakeType.tashkeel) {
      if (letterIndex == null) {
        for (var g = 0; g < graphemes.length; g++) {
          for (var m = 0; m < graphemes[g].marks.length; m++) {
            if (isTashkeelMark(graphemes[g].marks[m])) {
              red[markOffsets[g][m]] = true;
            }
          }
        }
      } else if (mistake.markIndex == null) {
        for (var m = 0; m < graphemes[letterIndex].marks.length; m++) {
          if (isTashkeelMark(graphemes[letterIndex].marks[m])) {
            red[markOffsets[letterIndex][m]] = true;
          }
        }
      } else {
        red[markOffsets[letterIndex][mistake.markIndex!]] = true;
      }
    } else {
      // Letter type with a chosen letter: base + its marks.
      final g = letterIndex!;
      if (graphemes[g].base.isNotEmpty) red[baseOffsets[g]] = true;
      for (final markOffset in markOffsets[g]) {
        red[markOffset] = true;
      }
    }
  }

  final spans = <TextSpan>[];
  final runes = word.runes.toList();
  var start = 0;
  while (start < runes.length) {
    var end = start + 1;
    while (end < runes.length && red[end] == red[start]) {
      end++;
    }
    spans.add(
      TextSpan(
        text: String.fromCharCodes(runes.sublist(start, end)),
        style: red[start] ? TextStyle(color: redColor) : null,
      ),
    );
    start = end;
  }
  return spans;
}

/// Kind of a [MistakeMarkSegment]: both kinds paint a translucent
/// red highlight over the letter's slice; a tashkeel mistake's
/// highlight sits ON the mark itself (the mark cannot be recoloured
/// inside a PUA page glyph, and Yousef rejected an underline bar
/// under it, 2026-12-19).
enum MistakeMarkKind { letter, tashkeel }

/// One precisely-scoped red mark over a rendered word, as physical
/// horizontal fractions of the word's width (0 = left edge,
/// 1 = right edge). Used in PUA (page-glyph) mode, where the word
/// is a single glyph with no letter/diacritic code points to colour
/// (Yousef, 2026-12-17: «التشكيل يعلم تشكيل بس والحرف يعلم الحرف ده
/// بس مش كلو» — never the whole word when a letter/mark was chosen).
typedef MistakeMarkSegment = ({
  double leftFraction,
  double rightFraction,
  MistakeMarkKind kind,
});

final Map<String, List<double>> _graphemeBoundaryCache = {};

/// Physical x-fractions of each grapheme boundary of [word], in
/// reading order (boundary 0 is the right edge in RTL, the last
/// boundary is the left edge). Measured with caret offsets on the
/// Unicode word in AmiriQuran, whose letter proportions track the
/// Madina page glyph closely; falls back to equal grapheme slices
/// when measurement is degenerate (e.g. font not loaded in tests).
List<double> graphemeBoundaryFractions(String word) {
  final cached = _graphemeBoundaryCache[word];
  if (cached != null) return cached;
  final graphemes = splitWordGraphemes(word);
  List<double> fractions;
  try {
    final painter = TextPainter(
      text: TextSpan(
        text: word,
        style: const TextStyle(fontFamily: 'AmiriQuran', fontSize: 100),
      ),
      textDirection: TextDirection.rtl,
    )..layout();
    final width = painter.width;
    final offsets = <int>[0];
    var offset = 0;
    for (final grapheme in graphemes) {
      offset += grapheme.base.length + grapheme.marks.length;
      offsets.add(offset);
    }
    final carets = offsets
        .map(
          (o) =>
              painter.getOffsetForCaret(TextPosition(offset: o), Rect.zero).dx,
        )
        .toList();
    var monotonic = width > 0;
    for (var i = 1; i < carets.length; i++) {
      if (carets[i] > carets[i - 1] + 0.01) monotonic = false;
    }
    fractions = monotonic
        ? carets.map((dx) => (dx / width).clamp(0.0, 1.0)).toList()
        : List.generate(
            graphemes.length + 1,
            (i) => 1.0 - i / graphemes.length,
          );
  } catch (_) {
    fractions = List.generate(
      graphemes.length + 1,
      (i) => 1.0 - i / graphemes.length,
    );
  }
  _graphemeBoundaryCache[word] = fractions;
  return fractions;
}

/// Precisely-scoped red segments for [mistakes] on the Unicode
/// [word], for overlaying on a PUA page glyph:
///
/// * تشكيل with a chosen letter/mark — one tashkeel highlight over
///   that letter's slice only. Legacy whole-word تشكيل (no letter
///   chosen) — a highlight over every letter that carries a mark.
/// * نطق/تبديل حرف/حذف/زيادة with a chosen letter — that letter's
///   slice only.
/// * تبديل كلمة, letter types with no chosen letter, and targets
///   with nothing to mark (mark-less tashkeel) — no segment; the
///   caller keeps the whole-word red background for those.
List<MistakeMarkSegment> mistakeMarkSegments(
  String word,
  List<MistakeModel> mistakes,
) {
  final graphemes = splitWordGraphemes(word);
  if (graphemes.isEmpty) return const [];
  final boundaries = graphemeBoundaryFractions(word);
  MistakeMarkSegment segment(int graphemeIndex, MistakeMarkKind kind) {
    final right = boundaries[graphemeIndex];
    final left = boundaries[graphemeIndex + 1];
    return (
      leftFraction: left < right ? left : right,
      rightFraction: left < right ? right : left,
      kind: kind,
    );
  }

  final segments = <MistakeMarkSegment>[];
  for (final mistake in mistakes) {
    if (!mistakeColorsTextOnly(mistake, graphemes)) continue;
    if (mistake.mistakeType == MistakeType.tashkeel) {
      final letterIndex = mistake.letterIndex;
      if (letterIndex == null) {
        for (var g = 0; g < graphemes.length; g++) {
          if (graphemes[g].marks.any(isTashkeelMark)) {
            segments.add(segment(g, MistakeMarkKind.tashkeel));
          }
        }
      } else {
        segments.add(segment(letterIndex, MistakeMarkKind.tashkeel));
      }
    } else {
      segments.add(segment(mistake.letterIndex!, MistakeMarkKind.letter));
    }
  }
  return segments;
}

/// Whether every mistake in [mistakes] can be shown with precisely
/// scoped segments on the Unicode [word] (no whole-word background).
bool mistakesUseScopedSegments(String word, List<MistakeModel> mistakes) {
  if (mistakes.isEmpty) return false;
  final graphemes = splitWordGraphemes(word);
  return mistakes.every((m) => mistakeColorsTextOnly(m, graphemes));
}

/// Whether a word marked with [mistakes] should render by colouring
/// only the mistaken letter/tashkeel red (no whole-word red
/// background) — see [buildMistakeSpans].
///
/// All of these must hold:
/// * every mistake on the word can be shown by text colour alone
///   ([mistakeColorsTextOnly]: tashkeel, or a letter type with a
///   chosen letter; تبديل كلمة and letter-less letter types keep the
///   red background);
/// * the Mushaf is rendered with a Unicode font ([isUnicodeFont]) —
///   in PUA (page-glyph) mode the word is a single glyph code point
///   with no letter/diacritic code points to colour, so the
///   background stays;
/// * the Unicode word is known ([unicodeWordKnown], i.e.
///   `MushafMistakeService.unicodeWordFor(...) != null`) — in the six
///   split-exception ayahs the Unicode word is unreliable, so the
///   background stays;
/// * the targeted scope actually contains something to colour — a
///   tashkeel mistake on a mark-less word/letter keeps the red
///   background so the mistake stays visible instead of disappearing.
bool shouldShowTashkeelDiacritics({
  required List<MistakeModel> mistakes,
  required bool isUnicodeFont,
  required bool unicodeWordKnown,
  required String wordText,
}) {
  if (mistakes.isEmpty) return false;
  if (!isUnicodeFont) return false;
  if (!unicodeWordKnown) return false;
  final graphemes = splitWordGraphemes(wordText);
  return mistakes.every((m) => mistakeColorsTextOnly(m, graphemes));
}
