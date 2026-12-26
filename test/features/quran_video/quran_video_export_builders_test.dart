import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/features/quran_video/models/quran_video_options.dart';
import 'package:ibad_al_rahmann/features/quran_video/services/quran_video_caption_overlay.dart';
import 'package:ibad_al_rahmann/features/quran_video/services/quran_video_command_builder.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('QuranVideoCaptionOverlayRenderer', () {
    test(
      'renders caption PNGs at preview size/position with cue timing',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          'caption_overlay_test',
        );
        addTearDown(() => directory.delete(recursive: true));
        const options = QuranVideoExportOptions(
          displayMode: QuranVideoDisplayMode.wordHighlight,
          position: 0.75,
        );
        final overlay = await QuranVideoCaptionOverlayRenderer.render(
          cues: const [
            QuranVideoSubtitleCue(
              startMs: 500,
              endMs: 1750,
              words: ['بِسْمِ', 'اللَّهِ', 'الرَّحْمَٰنِ', 'الرَّحِيمِ'],
              highlightedWordIndex: 2,
            ),
            QuranVideoSubtitleCue(
              startMs: 2000,
              endMs: 3000,
              words: ['الْحَمْدُ', 'لِلَّهِ'],
              highlightedWordIndex: 1,
            ),
          ],
          options: options,
          outputDirectory: directory,
        );

        // 1080 wide frame, 42px preview-proportional margin each side.
        expect(overlay.canvasWidth, 996);
        expect(overlay.x, 42);
        // Canvas centre anchored at 75% of 1920.
        expect(overlay.y + overlay.canvasHeight ~/ 2, closeTo(1440, 1));
        expect(overlay.captionCount, 2);
        // Font size is the em size the preview uses (48 at the 1080
        // reference), not libass line-height units (~2.45x smaller).
        expect(QuranVideoCaptionOverlayRenderer.fontSizePxFor(options), 48);
        expect(
          QuranVideoCaptionOverlayRenderer.fontSizePxFor(
            options.copyWith(resolution: QuranVideoResolution.hd720),
          ),
          32,
        );

        final script = await File(overlay.concatPath).readAsString();
        // Leading gap, cue durations and the inter-cue gap are all
        // sequenced; the last file repeats for the concat demuxer.
        expect(script, contains('caption_blank.png'));
        expect(script, contains('duration 0.500'));
        expect(script, contains('duration 1.250'));
        expect(script, contains('duration 0.250'));
        expect(script, contains('duration 1.000'));
        for (final name in ['caption_0000.png', 'caption_0001.png']) {
          final file = File('${directory.path}/$name');
          expect(await file.exists(), isTrue);
          expect(await file.length(), greaterThan(0));
        }
      },
    );

    test('word-reveal cue without a valid index renders blank', () async {
      final directory = await Directory.systemTemp.createTemp(
        'caption_overlay_blank_test',
      );
      addTearDown(() => directory.delete(recursive: true));
      final overlay = await QuranVideoCaptionOverlayRenderer.render(
        cues: const [
          QuranVideoSubtitleCue(startMs: 0, endMs: 400, words: ['آية']),
        ],
        options: const QuranVideoExportOptions(
          displayMode: QuranVideoDisplayMode.wordReveal,
        ),
        outputDirectory: directory,
      );
      expect(overlay.captionCount, 0);
      final script = await File(overlay.concatPath).readAsString();
      expect(script, contains('caption_blank.png'));
      expect(script, contains('duration 0.400'));
    });
  });

  group('QuranVideoCommandBuilder', () {
    test(
      'maps Quran audio and filtered video only, never source-video audio',
      () {
        final args = QuranVideoCommandBuilder.build(
          audioKind: QuranVideoAudioKind.concatenatedVerses,
          audioInput: '/tmp/audio.ffconcat',
          audioClipStartMs: 0,
          audioClipEndMs: 5000,
          backgroundType: QuranVideoBackgroundType.video,
          backgroundPath: '/tmp/background.mp4',
          captionConcatPath: '/tmp/captions.ffconcat',
          captionX: 42,
          captionY: 1400,
          outputPath: '/tmp/output.mp4',
          videoEncoder: 'h264_mediacodec',
          options: const QuranVideoExportOptions(),
          mediaDurationMs: 50200,
        );

        expect(args, containsAllInOrder(['-f', 'concat', '-safe', '0']));
        expect(args, containsAllInOrder(['-stream_loop', '-1', '-i']));
        expect(args, containsAllInOrder(['-map', '[v]', '-map', '[a]']));
        expect(args, contains('h264_mediacodec'));
        expect(args, contains('aac'));
        expect(args, isNot(contains('+faststart')));
        expect(args, isNot(contains('1:a:0')));
        expect(args, isNot(contains('-map 1:a')));
        // Captions are Flutter-rendered images composited with one
        // overlay; ASS/libass rendered ~2.45x too small and scrambled
        // word order with per-word colour tags (2026-12-23 report).
        expect(args, contains('/tmp/captions.ffconcat'));
        expect(args.join(' '), contains('overlay=42:1400:eof_action=pass'));
        expect(args.join(' '), isNot(contains('ass=filename')));
        // Hard cap: -shortest never stopped the looped background behind
        // filter_complex on device (media 138s for a 50.2s recitation).
        expect(args, containsAllInOrder(['-t', '50.200', '/tmp/output.mp4']));
        expect(args, isNot(contains('-shortest')));
        expect(args.last, '/tmp/output.mp4');
      },
    );

    test('trims a full-surah source to the selected synchronized range', () {
      final args = QuranVideoCommandBuilder.build(
        audioKind: QuranVideoAudioKind.fullSurah,
        audioInput: 'https://example.org/recitation.mp3',
        audioClipStartMs: 1234,
        audioClipEndMs: 5678,
        backgroundType: QuranVideoBackgroundType.image,
        backgroundPath: '/tmp/background.jpg',
        captionConcatPath: '/tmp/captions.ffconcat',
        captionX: 42,
        captionY: 500,
        outputPath: '/tmp/output.mp4',
        videoEncoder: 'h264_videotoolbox',
        options: const QuranVideoExportOptions(
          aspectRatio: QuranVideoAspectRatio.landscape,
          resolution: QuranVideoResolution.hd720,
        ),
        mediaDurationMs: 4444,
      );
      final filterGraph = args[args.indexOf('-filter_complex') + 1];

      expect(args, contains('h264_videotoolbox'));
      expect(args, containsAllInOrder(['-loop', '1', '-framerate', '8']));
      expect(filterGraph, contains('atrim=start=1.234:end=5.678'));
      expect(filterGraph, contains('scale=1280:720'));
      expect(filterGraph, isNot(contains('aresample')));
      expect(args, contains('2400k'));
      // Static ayah frames: 8 fps everywhere, bitrate unchanged.
      expect(filterGraph, contains('fps=8'));
      expect(args, containsAllInOrder(['-r', '8']));
      expect(args, containsAllInOrder(['-g', '32']));
    });

    test(
      'software fallback is fast: threaded, no trellis, hard duration cap',
      () {
        final args = QuranVideoCommandBuilder.build(
          audioKind: QuranVideoAudioKind.concatenatedVerses,
          audioInput: '/tmp/audio.ffconcat',
          audioClipStartMs: 0,
          audioClipEndMs: 5000,
          backgroundType: QuranVideoBackgroundType.image,
          backgroundPath: '/tmp/background.jpg',
          captionConcatPath: '/tmp/captions.ffconcat',
          captionX: 42,
          captionY: 1400,
          outputPath: '/tmp/output.mp4',
          videoEncoder: 'mpeg4',
          options: const QuranVideoExportOptions(
            resolution: QuranVideoResolution.hd720,
          ),
          mediaDurationMs: 50200,
        );

        // The shipped ffmpeg-kit _video variant has no libx264 (GPL-only);
        // the fallback is FFmpeg's native mpeg4 and must not carry the
        // H.264 avc1 tag.
        expect(args, containsAllInOrder(['-c:v', 'mpeg4']));
        expect(args, isNot(contains('libx264')));
        expect(args, isNot(contains('avc1')));
        final filterGraph = args[args.indexOf('-filter_complex') + 1];
        expect(filterGraph, contains('flags=bilinear'));
        expect(filterGraph, isNot(contains('lanczos')));
        // Export service steps the fallback to 720p; builder honours it.
        expect(args, contains('2400k'));
        expect(args, containsAllInOrder(['-threads', '0']));
        expect(args, containsAllInOrder(['-trellis', '0']));
        final filterGraph2 = filterGraph;
        expect(filterGraph2, contains('scale=720:1280'));
        expect(args, containsAllInOrder(['-map', '[v]', '-map', '[a]']));
        expect(args, contains('aac'));
        expect(args, isNot(contains('1:a:0')));
      },
    );
    test('live preview frame uses the export filter chain', () {
      final args = QuranVideoCommandBuilder.buildPreviewFrame(
        backgroundType: QuranVideoBackgroundType.image,
        backgroundPath: '/tmp/background.jpg',
        captionConcatPath: '/tmp/captions.ffconcat',
        captionX: 42,
        captionY: 1400,
        outputPath: '/tmp/frame.png',
        options: const QuranVideoExportOptions(),
      );
      final filterGraph = args[args.indexOf('-filter_complex') + 1];
      expect(filterGraph, contains('scale=1080:1920'));
      expect(filterGraph, contains('overlay=42:1400:eof_action=pass'));
      expect(args, containsAllInOrder(['-frames:v', '1', '/tmp/frame.png']));
      expect(args.last, '/tmp/frame.png');
    });
  });

  group('ayah background + branding (Dec 25 editor)', () {
    Future<ui.Image> decode(File file) async {
      final codec = await ui.instantiateImageCodec(await file.readAsBytes());
      return (await codec.getNextFrame()).image;
    }

    Future<int> pixelAt(File file, int x, int y) async {
      final image = await decode(file);
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final offset = (y * image.width + x) * 4;
      final bytes = data!.buffer.asUint8List();
      return (bytes[offset + 3] << 24) |
          (bytes[offset] << 16) |
          (bytes[offset + 1] << 8) |
          bytes[offset + 2];
    }

    test('panelVisible needs toggle on and opacity above none', () {
      expect(const QuranVideoExportOptions().panelVisible, isTrue);
      expect(
        const QuranVideoExportOptions(panelOpacity: 0).panelVisible,
        isFalse,
      );
      expect(
        const QuranVideoExportOptions(
          showTextPanel: false,
          panelOpacity: 1,
        ).panelVisible,
        isFalse,
      );
      final options = const QuranVideoExportOptions().copyWith(
        panelColor: const Color(0xFF123456),
        panelFitToText: false,
        panelPadding: 10,
        showBranding: false,
      );
      expect(options.panelColor, const Color(0xFF123456));
      expect(options.panelFitToText, isFalse);
      expect(options.panelPadding, 10);
      expect(options.showBranding, isFalse);
    });

    test('fit-to-text panel hugs a short ayah; full width spans canvas; '
        'opacity 0 and custom colour honoured', () async {
      Future<File> renderCaption(QuranVideoExportOptions options) async {
        final directory = await Directory.systemTemp.createTemp(
          'caption_panel_test',
        );
        addTearDown(() => directory.delete(recursive: true));
        await QuranVideoCaptionOverlayRenderer.render(
          cues: const [
            QuranVideoSubtitleCue(
              startMs: 0,
              endMs: 1000,
              words: ['الْحَمْدُ'],
            ),
          ],
          options: options,
          outputDirectory: directory,
        );
        return File('${directory.path}/caption_0000.png');
      }

      const red = Color(0xFFFF0000);
      final fit = await renderCaption(
        const QuranVideoExportOptions(panelColor: red, panelOpacity: 1),
      );
      final fitImage = await decode(fit);
      final midY = fitImage.height ~/ 2;
      // Near the canvas edge: outside the fitted panel -> transparent.
      expect(await pixelAt(fit, 8, midY) >> 24, 0);
      // Just inside the panel edge (left of the centred word): red.
      var foundRed = false;
      for (var x = 0; x < fitImage.width ~/ 2; x++) {
        if (await pixelAt(fit, x, midY) == 0xFFFF0000) {
          foundRed = true;
          expect(x, greaterThan(100));
          break;
        }
      }
      expect(foundRed, isTrue);

      final full = await renderCaption(
        const QuranVideoExportOptions(
          panelColor: red,
          panelOpacity: 1,
          panelFitToText: false,
        ),
      );
      expect(await pixelAt(full, 8, midY), 0xFFFF0000);

      final none = await renderCaption(
        const QuranVideoExportOptions(panelColor: red, panelOpacity: 0),
      );
      expect(await pixelAt(none, 8, midY) >> 24, 0);
    });

    test('branding pill renders bottom-centre and toggles off', () async {
      final directory = await Directory.systemTemp.createTemp('branding_test');
      addTearDown(() => directory.delete(recursive: true));
      const options = QuranVideoExportOptions();
      final branding = await QuranVideoCaptionOverlayRenderer.renderBranding(
        options: options,
        outputDirectory: directory,
      );
      expect(branding, isNotNull);
      final image = await decode(File(branding!.path));
      expect(image.width, greaterThan(300));
      expect(branding.x, (options.width - image.width) ~/ 2);
      expect(
        branding.y + image.height,
        options.height -
            QuranVideoCaptionOverlayRenderer.brandingBottomMargin.round(),
      );
      expect(
        await QuranVideoCaptionOverlayRenderer.renderBranding(
          options: options.copyWith(showBranding: false),
          outputDirectory: directory,
        ),
        isNull,
      );
    });

    test('branding is an extra overlay input in export and preview', () {
      final args = QuranVideoCommandBuilder.build(
        audioKind: QuranVideoAudioKind.concatenatedVerses,
        audioInput: '/tmp/audio.ffconcat',
        audioClipStartMs: 0,
        audioClipEndMs: 5000,
        backgroundType: QuranVideoBackgroundType.image,
        backgroundPath: '/tmp/background.jpg',
        captionConcatPath: '/tmp/captions.ffconcat',
        captionX: 42,
        captionY: 1400,
        brandingPath: '/tmp/branding.png',
        brandingX: 300,
        brandingY: 1800,
        outputPath: '/tmp/output.mp4',
        videoEncoder: 'h264_mediacodec',
        options: const QuranVideoExportOptions(),
        mediaDurationMs: 50200,
      );
      expect(args, containsAllInOrder(['-i', '/tmp/branding.png']));
      final filter = args[args.indexOf('-filter_complex') + 1];
      expect(filter, contains('[cap][3:v:0]overlay=300:1800'));

      final preview = QuranVideoCommandBuilder.buildPreviewFrame(
        backgroundType: QuranVideoBackgroundType.image,
        backgroundPath: '/tmp/background.jpg',
        captionConcatPath: '/tmp/captions.ffconcat',
        captionX: 42,
        captionY: 1400,
        brandingPath: '/tmp/branding.png',
        brandingX: 300,
        brandingY: 1800,
        outputPath: '/tmp/frame.png',
        options: const QuranVideoExportOptions(),
      );
      final previewFilter = preview[preview.indexOf('-filter_complex') + 1];
      expect(previewFilter, contains('[cap][2:v:0]overlay=300:1800'));
    });
  });
}
