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
/// red background (Yousef, 2026-12-17): in Unicode font mode the
/// letter/mark itself is coloured (see [buildMistakeSpans]); in PUA
/// (page-glyph) mode, where the word is one glyph with nothing to
/// colour, a precisely-scoped overlay segment marks only that
/// letter's slice (letter types) or a thin bar under it (تشكيل) —
/// see [mistakeMarkSegments]. The whole-word red background is kept
/// only for تبديل كلمة, letter types with no chosen letter, the six
/// split-exception ayahs (Unicode word unknown), and mark-less
/// targets.
class MushafWordText extends StatelessWidget {
  const MushafWordText({
    super.key,
    required this.wordText,
    required this.baseStyle,
    required this.mistakes,
    required this.isUnicodeFont,
    required this.unicodeWordKnown,
    this.unicodeWord,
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

  /// The Unicode word for this position (null in the six
  /// split-exception ayahs). Gates the PUA scoped-segment overlay:
  /// letter positions are measured on this word.
  final String? unicodeWord;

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
    // PUA mode: scoped overlay segments instead of the whole-word
    // red background, whenever the Unicode word is known and every
    // mistake targets a specific letter/mark.
    final segments =
        !showTashkeelDiacritics &&
            unicodeWord != null &&
            mistakesUseScopedSegments(unicodeWord!, mistakes)
        ? mistakeMarkSegments(unicodeWord!, mistakes)
        : const <MistakeMarkSegment>[];
    final isMarkedMistake = mistakes.isNotEmpty;
    final scopedOnly = showTashkeelDiacritics || segments.isNotEmpty;

    final showHighlight =
        (isWordActive ||
            isVerseHighlighted ||
            isSelectedOrNav ||
            (isMarkedMistake && !scopedOnly)) &&
        isVisible;

    final Color highlightColor = isWordActive
        ? const Color(0xFFE5A93C).withValues(alpha: isDarkPaper ? 0.85 : 0.70)
        : isMarkedMistake && !scopedOnly
        ? const Color(0xFFE53935).withValues(alpha: isDarkPaper ? 0.75 : 0.55)
        : const Color(0xFFE5A93C).withValues(alpha: isDarkPaper ? 0.55 : 0.45);

    final text = showTashkeelDiacritics
        ? Text.rich(
            TextSpan(
              style: baseStyle,
              children: buildMistakeSpans(wordText, mistakes),
            ),
          )
        : Text(wordText, style: baseStyle);

    return Container(
      decoration: BoxDecoration(
        color: showHighlight ? highlightColor : Colors.transparent,
        borderRadius: BorderRadius.circular(4),
      ),
      child: segments.isEmpty || !isVisible
          ? text
          : Stack(
              clipBehavior: Clip.none,
              children: [
                text,
                Positioned.fill(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final width = constraints.maxWidth;
                      final height = constraints.maxHeight;
                      final fontSize = baseStyle.fontSize ?? height;
                      return Stack(
                        clipBehavior: Clip.none,
                        children: [
                          for (final segment in segments)
                            Positioned(
                              key: ValueKey(
                                'mistake-segment-${segment.kind.name}-'
                                '${segment.leftFraction}-'
                                '${segment.rightFraction}',
                              ),
                              left: segment.leftFraction * width,
                              width:
                                  (segment.rightFraction -
                                      segment.leftFraction) *
                                  width,
                              top: segment.kind == MistakeMarkKind.letter
                                  ? 0
                                  : null,
                              bottom: segment.kind == MistakeMarkKind.tashkeel
                                  ? 0
                                  : null,
                              height: segment.kind == MistakeMarkKind.letter
                                  ? height
                                  : (fontSize * 0.09).clamp(2.0, 14.0),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: segment.kind == MistakeMarkKind.letter
                                      ? const Color(0xFFE53935).withValues(
                                          alpha: isDarkPaper ? 0.55 : 0.40,
                                        )
                                      : kTashkeelDiacriticRed,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }
}
