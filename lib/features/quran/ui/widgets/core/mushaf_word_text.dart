import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/core/mushaf_tashkeel_spans.dart';
import 'package:ibad_al_rahmann/models/mistake_model.dart';

/// One rendered Mushaf word: background highlight + text.
///
/// Extracted from `OptionalMushafPageWidget` so the Personal Mushaf
/// mistake rendering is unit/widget-testable without pumping a whole
/// Mushaf page (which needs the word database, fonts and player cubit).
///
/// Highlight priority (same as the page widget always used):
/// active playing word (strong gold) > marked mistake (red) > playing
/// verse / selected / navigation word (gold). A mistake that targets
/// a letter or its tashkeel renders with ONLY that part red and NO
/// red background (see [shouldShowTashkeelDiacritics] /
/// [buildMistakeSpans]); the red background is kept for whole-word
/// mistakes (تبديل كلمة, letter types with no chosen letter), for PUA
/// (page-glyph) mode, for the six split-exception ayahs, and for
/// mark-less targets.
class MushafWordText extends StatelessWidget {
  const MushafWordText({
    super.key,
    required this.wordText,
    required this.baseStyle,
    required this.mistakes,
    required this.isUnicodeFont,
    required this.unicodeWordKnown,
    required this.isWordActive,
    required this.isVerseHighlighted,
    required this.isSelectedOrNav,
    required this.isVisible,
    required this.isDarkPaper,
  });

  /// The word as rendered (PUA glyph in page-glyph mode, Unicode text
  /// in `unicode_single` mode).
  final String wordText;

  /// Full text style (font family, size, colour, weight, height 1.0).
  final TextStyle baseStyle;

  /// Mistakes on this word in the currently enabled scopes (empty when
  /// the word is not marked).
  final List<MistakeModel> mistakes;

  /// True when the Mushaf font mode is `unicode_single`.
  final bool isUnicodeFont;

  /// True when `MushafMistakeService.unicodeWordFor(surah, ayah,
  /// position)` is non-null (false in the six split-exception ayahs).
  final bool unicodeWordKnown;

  /// This individual word is currently playing in word-by-word mode.
  final bool isWordActive;

  /// Its whole verse is highlighted (playing, not word-by-word mode).
  final bool isVerseHighlighted;

  /// The word is the selected / navigation target.
  final bool isSelectedOrNav;

  /// The word is inside the requested surah/ayah range.
  final bool isVisible;

  /// Dark paper (affects highlight alpha).
  final bool isDarkPaper;

  @override
  Widget build(BuildContext context) {
    final showTashkeelDiacritics = shouldShowTashkeelDiacritics(
      mistakes: mistakes,
      isUnicodeFont: isUnicodeFont,
      unicodeWordKnown: unicodeWordKnown,
      wordText: wordText,
    );
    final isMarkedMistake = mistakes.isNotEmpty;

    final showHighlight =
        (isWordActive ||
            isVerseHighlighted ||
            isSelectedOrNav ||
            (isMarkedMistake && !showTashkeelDiacritics)) &&
        isVisible;

    final Color highlightColor = isWordActive
        ? const Color(0xFFE5A93C).withValues(alpha: isDarkPaper ? 0.85 : 0.70)
        : isMarkedMistake
        ? const Color(0xFFE53935).withValues(alpha: isDarkPaper ? 0.75 : 0.55)
        : const Color(0xFFE5A93C).withValues(alpha: isDarkPaper ? 0.55 : 0.45);

    return Container(
      decoration: BoxDecoration(
        color: showHighlight ? highlightColor : Colors.transparent,
        borderRadius: BorderRadius.circular(4),
      ),
      child: showTashkeelDiacritics
          ? Text.rich(
              TextSpan(
                style: baseStyle,
                children: buildMistakeSpans(wordText, mistakes),
              ),
            )
          : Text(wordText, style: baseStyle),
    );
  }
}
