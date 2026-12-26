import 'dart:io';
import '../../../core/theme/app_tokens.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/features/quran_video/models/quran_video_options.dart';
import 'package:path/path.dart' as p;

/// One timed caption: the ayah's words plus, for word-by-word modes,
/// which word is active during [startMs]..[endMs].
class QuranVideoSubtitleCue {
  const QuranVideoSubtitleCue({
    required this.startMs,
    required this.endMs,
    required this.words,
    this.highlightedWordIndex,
  });

  final int startMs;
  final int endMs;
  final List<String> words;

  /// One-based index, matching the reciter timing metadata.
  final int? highlightedWordIndex;
}

/// Caption images rendered by Flutter's own text engine, one PNG per cue,
/// sequenced for FFmpeg's concat demuxer and composited with a single
/// overlay filter.
///
/// Why not ASS/libass subtitles (the previous pipeline, device report
/// 2026-12-23: ayah tiny at the bottom, words reversed, preview better
/// than the export)?
///
/// * Size: libass interprets the ASS Fontsize as the font's full line
///   height (ascender + descender), not the em size Flutter's preview
///   uses. Amiri Quran's metrics are ascender 1815 / descender -634 on a
///   1000-unit em, so the same number rendered ~2.45x smaller in the
///   export than in the preview — measured locally with ffmpeg/libass:
///   Fontsize 48 at 1080x1920 is unreadable, 118 (= 48 x 2.45) matches
///   the preview.
/// * Order: colouring each word with its own ASS override tag splits the
///   line into separate bidi runs; libass then reorders the words when
///   the line wraps (reproduced locally: a two-line ayah came out with
///   the first line's words scrambled, and an RLE embedding did not fix
///   it). A plain single-run line was correct, but word highlighting
///   needs per-word colours.
///
/// Rendering the caption with the same engine, font, size formula and
/// RTL direction as [QuranVideoCaptionPreview] makes the export match
/// the preview by construction, and the concat+overlay composite is one
/// extra input instead of one overlay filter per cue (measured locally:
/// 60 chained overlays took 12.2 s for a 10 s 720p mpeg4 encode, the
/// concat stream took 0.6 s).
class QuranVideoCaptionOverlay {
  const QuranVideoCaptionOverlay({
    required this.concatPath,
    required this.x,
    required this.y,
    required this.canvasWidth,
    required this.canvasHeight,
    required this.captionCount,
  });

  /// ffconcat script sequencing the caption PNGs (and blank gaps).
  final String concatPath;

  /// Top-left corner of the caption canvas inside the output frame.
  final int x;
  final int y;
  final int canvasWidth;
  final int canvasHeight;

  /// Number of non-blank caption images.
  final int captionCount;
}

/// Logo + «صُنع بواسطة تطبيق عباد الرحمن» pill, rendered once by
/// Flutter and composited as its own FFmpeg overlay input so it stays
/// visible between ayah cues and is pixel-identical in the live
/// preview frame and the export.
class QuranVideoBrandingOverlay {
  const QuranVideoBrandingOverlay({
    required this.path,
    required this.x,
    required this.y,
  });

  final String path;
  final int x;
  final int y;
}

class QuranVideoCaptionOverlayRenderer {
  const QuranVideoCaptionOverlayRenderer._();

  /// Layout proportions copied from the on-screen preview frame so the
  /// exported caption occupies the same fraction of the frame: the
  /// preview pads the frame by 14 logical px and the panel by 12x9 at a
  /// ~360 px short side, i.e. 42 / 36x27 at the 1080 reference short
  /// side the font-size slider is calibrated against.
  static double _unit(QuranVideoExportOptions options) =>
      math.min(options.width, options.height) / 1080;

  static int canvasWidthFor(QuranVideoExportOptions options) =>
      options.width - (84 * _unit(options)).round();

  static double fontSizePxFor(QuranVideoExportOptions options) =>
      options.fontSize * _unit(options);

  /// Renders every cue into [outputDirectory] and writes the concat
  /// script. All images share one canvas (the tallest cue's height) so
  /// the overlay position never moves between cues; the text is centred
  /// vertically inside the canvas, and the canvas centre sits at
  /// [QuranVideoExportOptions.position] of the frame height — the same
  /// anchor the preview's Align uses.
  static Future<QuranVideoCaptionOverlay> render({
    required List<QuranVideoSubtitleCue> cues,
    required QuranVideoExportOptions options,
    required Directory outputDirectory,
  }) async {
    await outputDirectory.create(recursive: true);
    final unit = _unit(options);
    final canvasWidth = canvasWidthFor(options);
    final panelPaddingH = options.panelPadding.clamp(0, 96) * unit;
    final panelPaddingV = panelPaddingH * 0.75;
    final textWidth = canvasWidth - 2 * panelPaddingH;

    final paragraphs = <ui.Paragraph?>[
      for (final cue in cues) _buildParagraph(cue, options, textWidth),
    ];
    var canvasHeight = 1;
    for (final paragraph in paragraphs) {
      if (paragraph == null) continue;
      canvasHeight = math.max(
        canvasHeight,
        (paragraph.height + 2 * panelPaddingV).ceil(),
      );
    }
    canvasHeight = math.min(canvasHeight, options.height);

    final blankPath = p.join(outputDirectory.path, 'caption_blank.png');
    await _writePng(blankPath, canvasWidth, canvasHeight, (canvas) {});

    final entries = <({String path, int durationMs})>[];
    var cursorMs = 0;
    var captionCount = 0;
    final sorted = List.generate(cues.length, (i) => i)
      ..sort((a, b) => cues[a].startMs.compareTo(cues[b].startMs));
    for (final index in sorted) {
      final cue = cues[index];
      if (cue.endMs <= cursorMs) continue;
      if (cue.startMs > cursorMs) {
        entries.add((path: blankPath, durationMs: cue.startMs - cursorMs));
        cursorMs = cue.startMs;
      }
      final paragraph = paragraphs[index];
      final durationMs = cue.endMs - cursorMs;
      if (paragraph == null) {
        entries.add((path: blankPath, durationMs: durationMs));
      } else {
        final path = p.join(
          outputDirectory.path,
          'caption_${captionCount.toString().padLeft(4, '0')}.png',
        );
        await _writePng(path, canvasWidth, canvasHeight, (canvas) {
          if (options.panelVisible) {
            final panelHeight = paragraph.height + 2 * panelPaddingV;
            final panelTop = (canvasHeight - panelHeight) / 2;
            // Fit-to-text: hug the longest shaped line (longestLine is
            // the widest line after RTL wrapping) plus padding, centred;
            // otherwise span the whole caption canvas as before.
            final panelWidth = options.panelFitToText
                ? math.min(
                    canvasWidth.toDouble(),
                    paragraph.longestLine + 2 * panelPaddingH,
                  )
                : canvasWidth.toDouble();
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromLTWH(
                  (canvasWidth - panelWidth) / 2,
                  panelTop,
                  panelWidth,
                  panelHeight,
                ),
                Radius.circular(36 * unit),
              ),
              Paint()
                ..color = options.panelColor.withValues(
                  alpha: options.panelOpacity.clamp(0, 1),
                ),
            );
          }
          canvas.drawParagraph(
            paragraph,
            Offset(panelPaddingH, (canvasHeight - paragraph.height) / 2),
          );
        });
        entries.add((path: path, durationMs: durationMs));
        captionCount++;
      }
      cursorMs = cue.endMs;
    }
    if (entries.isEmpty) {
      entries.add((path: blankPath, durationMs: 1000));
    }

    final concatPath = p.join(outputDirectory.path, 'captions.ffconcat');
    final script = StringBuffer('ffconcat version 1.0\n');
    for (final entry in entries) {
      script
        ..writeln("file '${entry.path.replaceAll("'", r"'\''")}'")
        ..writeln('duration ${(entry.durationMs / 1000).toStringAsFixed(3)}');
    }
    // The concat demuxer needs the last file repeated to honour its
    // duration; the overlay's eof_action=pass then drops the caption
    // instead of freezing the last ayah on screen.
    script.writeln("file '${entries.last.path.replaceAll("'", r"'\''")}'");
    await File(concatPath).writeAsString(script.toString(), flush: true);

    final centerY = (options.height * options.position).round();
    return QuranVideoCaptionOverlay(
      concatPath: concatPath,
      x: (options.width - canvasWidth) ~/ 2,
      y: (centerY - canvasHeight ~/ 2).clamp(0, options.height - canvasHeight),
      canvasWidth: canvasWidth,
      canvasHeight: canvasHeight,
      captionCount: captionCount,
    );
  }

  /// Classy bottom-centre pill: translucent warm-black fill, thin
  /// metallic-gold frame, the hollow gold logo, then the credit in
  /// bright gold. Proportions are at the 1080 reference short side,
  /// scaled by the same unit as the caption, so the widget preview,
  /// the live preview frame and the export all agree.
  static const String brandingText = 'صُنع بواسطة تطبيق عباد الرحمن';
  static const double brandingFontSize = 30;
  static const double brandingLogoSize = 52;
  static const double brandingPaddingH = 26;
  static const double brandingPaddingV = 14;
  static const double brandingBottomMargin = 44;

  static Future<QuranVideoBrandingOverlay?> renderBranding({
    required QuranVideoExportOptions options,
    required Directory outputDirectory,
  }) async {
    if (!options.showBranding) return null;
    await outputDirectory.create(recursive: true);
    final unit = _unit(options);
    final fontSize = brandingFontSize * unit;
    final paragraph =
        (ui.ParagraphBuilder(
                ui.ParagraphStyle(
                  textAlign: TextAlign.center,
                  textDirection: TextDirection.rtl,
                  fontFamily: AppConsts.expoArabic,
                  fontSize: fontSize,
                  height: 1.3,
                ),
              )
              ..pushStyle(
                ui.TextStyle(
                  color: AppTokens.goldLight,
                  fontFamily: AppConsts.expoArabic,
                  fontSize: fontSize,
                  fontWeight: FontWeight.w600,
                  height: 1.3,
                ),
              )
              ..addText(brandingText))
            .build()
          ..layout(ui.ParagraphConstraints(width: options.width.toDouble()));
    // Re-layout at the shaped line's own width: with the frame width
    // the centred text would start ~(frame-text)/2 into the pill and
    // clip (seen in the render proof).
    paragraph.layout(
      ui.ParagraphConstraints(width: paragraph.longestLine.ceilToDouble()),
    );
    final logoSize = brandingLogoSize * unit;
    final gap = 14 * unit;
    final paddingH = brandingPaddingH * unit;
    final paddingV = brandingPaddingV * unit;
    final contentHeight = math.max(logoSize, paragraph.height);
    final pillWidth = (paddingH * 2 + logoSize + gap + paragraph.longestLine)
        .ceil();
    final pillHeight = (paddingV * 2 + contentHeight).ceil();

    ui.Image? logo;
    try {
      final data = await rootBundle.load('assets/images/logo.png');
      final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(),
        targetWidth: (logoSize * 2).ceil(),
        targetHeight: (logoSize * 2).ceil(),
      );
      logo = (await codec.getNextFrame()).image;
    } catch (_) {
      logo = null; // Credit text alone still brands the video.
    }
    final path = p.join(outputDirectory.path, 'branding.png');
    try {
      await _writePng(path, pillWidth, pillHeight, (canvas) {
        final rect = Rect.fromLTWH(
          0,
          0,
          pillWidth.toDouble(),
          pillHeight.toDouble(),
        );
        final rrect = RRect.fromRectAndRadius(
          rect.deflate(1.5 * unit),
          Radius.circular(pillHeight / 2),
        );
        canvas.drawRRect(
          rrect,
          Paint()..color = AppTokens.warmBlack.withValues(alpha: 0.55),
        );
        canvas.drawRRect(
          rrect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(1, 2 * unit)
            ..color = AppTokens.goldFrame.withValues(alpha: 0.85),
        );
        // RTL reading order: logo first at the right, credit to its left.
        final logoTop = (pillHeight - logoSize) / 2;
        if (logo != null) {
          canvas.drawImageRect(
            logo,
            Rect.fromLTWH(0, 0, logo.width.toDouble(), logo.height.toDouble()),
            Rect.fromLTWH(
              pillWidth - paddingH - logoSize,
              logoTop,
              logoSize,
              logoSize,
            ),
            Paint()..filterQuality = FilterQuality.high,
          );
        }
        canvas.drawParagraph(
          paragraph,
          Offset(paddingH, (pillHeight - paragraph.height) / 2),
        );
      });
    } finally {
      logo?.dispose();
    }
    return QuranVideoBrandingOverlay(
      path: path,
      x: (options.width - pillWidth) ~/ 2,
      y: options.height - (brandingBottomMargin * unit).round() - pillHeight,
    );
  }

  static ui.Paragraph? _buildParagraph(
    QuranVideoSubtitleCue cue,
    QuranVideoExportOptions options,
    double textWidth,
  ) {
    if (cue.words.isEmpty) return null;
    final fontSize = fontSizePxFor(options);
    final builder = ui.ParagraphBuilder(
      ui.ParagraphStyle(
        textAlign: TextAlign.center,
        textDirection: TextDirection.rtl,
        fontFamily: AppConsts.amiri,
        fontSize: fontSize,
        height: 1.25,
      ),
    );

    void addWord(String word, Color color, {required bool trailingSpace}) {
      builder.pushStyle(
        ui.TextStyle(
          color: color,
          fontFamily: AppConsts.amiri,
          fontSize: fontSize,
          height: 1.25,
          shadows: options.panelVisible
              ? null
              : [
                  ui.Shadow(
                    color: AppTokens.black.withValues(alpha: 0.87),
                    blurRadius: fontSize * 0.08,
                    offset: const Offset(0, 1),
                  ),
                ],
        ),
      );
      builder.addText(trailingSpace ? '$word ' : word);
      builder.pop();
    }

    switch (options.displayMode) {
      case QuranVideoDisplayMode.wordReveal:
        final index = cue.highlightedWordIndex;
        if (index == null || index < 1 || index > cue.words.length) {
          return null;
        }
        addWord(
          cue.words[index - 1],
          options.showHighlight ? options.highlightColor : options.textColor,
          trailingSpace: false,
        );
      case QuranVideoDisplayMode.ayahByAyah:
        final color = options.showHighlight
            ? options.highlightColor
            : options.textColor;
        for (var i = 0; i < cue.words.length; i++) {
          addWord(cue.words[i], color, trailingSpace: i < cue.words.length - 1);
        }
      case QuranVideoDisplayMode.wordHighlight:
        for (var i = 0; i < cue.words.length; i++) {
          final highlighted =
              options.showHighlight && cue.highlightedWordIndex == i + 1;
          addWord(
            cue.words[i],
            highlighted ? options.highlightColor : options.textColor,
            trailingSpace: i < cue.words.length - 1,
          );
        }
    }
    return builder.build()..layout(ui.ParagraphConstraints(width: textWidth));
  }

  static Future<void> _writePng(
    String path,
    int width,
    int height,
    void Function(Canvas canvas) draw,
  ) async {
    final recorder = ui.PictureRecorder();
    draw(Canvas(recorder));
    final image = await recorder.endRecording().toImage(width, height);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) {
        throw StateError('caption_png_encode_failed');
      }
      await File(path).writeAsBytes(bytes.buffer.asUint8List(), flush: true);
    } finally {
      image.dispose();
    }
  }
}
