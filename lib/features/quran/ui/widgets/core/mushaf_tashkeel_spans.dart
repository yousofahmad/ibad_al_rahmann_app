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
          style: run.isDiacritic
              ? TextStyle(color: diacriticColor)
              : null,
        ),
      )
      .toList();
}

/// Whether a word marked with [mistakes] should render with red
/// diacritics only (no whole-word red background).
///
/// All of these must hold:
/// * every mistake on the word is a tashkeel mistake (any other type
///   keeps the red background);
/// * the Mushaf is rendered with a Unicode font ([isUnicodeFont]) —
///   in PUA (page-glyph) mode the word is a single glyph code point
///   with no diacritic code points to colour, so the background stays;
/// * the Unicode word is known ([unicodeWordKnown], i.e.
///   `MushafMistakeService.unicodeWordFor(...) != null`) — in the six
///   split-exception ayahs the Unicode word is unreliable, so the
///   background stays;
/// * the rendered word text actually contains a diacritic — a tashkeel
///   mistake on a mark-less word keeps the red background so the
///   mistake stays visible instead of disappearing.
bool shouldShowTashkeelDiacritics({
  required List<MistakeModel> mistakes,
  required bool isUnicodeFont,
  required bool unicodeWordKnown,
  required String wordText,
}) {
  if (mistakes.isEmpty) return false;
  if (!mistakes.every((m) => m.mistakeType == MistakeType.tashkeel)) {
    return false;
  }
  if (!isUnicodeFont) return false;
  if (!unicodeWordKnown) return false;
  return hasTashkeelMarks(wordText);
}
