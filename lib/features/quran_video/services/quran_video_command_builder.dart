import 'package:ibad_al_rahmann/features/quran_video/models/quran_video_options.dart';

class QuranVideoCommandBuilder {
  const QuranVideoCommandBuilder._();

  /// Ayah frames are static between verse changes (word highlight moves
  /// at most a few times a second), so 8 fps carries the same picture
  /// as 30 fps at 27% of the frames. Measured 2026-12-21 with the
  /// shipped mpeg4 fallback on a 50 s 1080x1920 static-background
  /// encode: 12 fps + faststart took 22.4 s / 2.50 MB, 8 fps single
  /// pass took 15.5 s / 1.80 MB (~31% faster, ~28% smaller); the 720p
  /// fallback went 20.4 s -> 14.1 s. Resolution/bitrate unchanged.
  static const int frameRate = 8;

  static List<String> build({
    required QuranVideoAudioKind audioKind,
    required String audioInput,
    required int audioClipStartMs,
    required int audioClipEndMs,
    required QuranVideoBackgroundType backgroundType,
    required String backgroundPath,
    required String captionConcatPath,
    required int captionX,
    required int captionY,
    String? brandingPath,
    int brandingX = 0,
    int brandingY = 0,
    required String outputPath,
    required String videoEncoder,
    required QuranVideoExportOptions options,
    required int mediaDurationMs,
  }) {
    final width = options.width;
    final height = options.height;
    final arguments = <String>['-y', '-hide_banner', '-loglevel', 'error'];

    if (audioKind == QuranVideoAudioKind.concatenatedVerses) {
      arguments.addAll(['-f', 'concat', '-safe', '0', '-i', audioInput]);
    } else {
      final inputUri = Uri.tryParse(audioInput);
      if (inputUri != null && inputUri.scheme == 'https') {
        arguments.addAll([
          '-rw_timeout',
          '20000000',
          '-reconnect',
          '1',
          '-reconnect_streamed',
          '1',
          '-reconnect_delay_max',
          '5',
        ]);
      }
      arguments.addAll(['-i', audioInput]);
    }

    if (backgroundType == QuranVideoBackgroundType.image) {
      arguments.addAll([
        '-loop',
        '1',
        '-framerate',
        '$frameRate',
        '-i',
        backgroundPath,
      ]);
    } else {
      // The source video is looped to cover the full recitation. Its audio
      // stream is intentionally never mapped into the output.
      arguments.addAll(['-stream_loop', '-1', '-i', backgroundPath]);
    }

    // Caption images rendered by Flutter (see
    // QuranVideoCaptionOverlayRenderer for why ASS/libass was dropped:
    // ~2.45x too small and word order scrambled by per-word colour
    // tags). One concat input sequenced by cue durations, composited
    // with a single overlay; eof_action=pass drops the caption after
    // the last cue instead of freezing it.
    arguments.addAll(['-f', 'concat', '-safe', '0', '-i', captionConcatPath]);

    // Branding pill (logo + credit) as a still overlay input, present
    // for the whole video incl. gaps between ayah cues.
    if (brandingPath != null) {
      arguments.addAll([
        '-loop',
        '1',
        '-framerate',
        '$frameRate',
        '-i',
        brandingPath,
      ]);
    }

    // Bilinear, not lanczos: this scale runs per-frame on CPU at up to
    // 1080x1920 before the hardware encoder, and lanczos was heavy enough
    // on mid-range phones to starve h264_mediacodec into a timeout
    // (2026-12-17 device report). The background is static or looped under
    // the caption, so the visual difference is negligible.
    // fps first: a 30 fps background video is thinned before the CPU
    // scale/crop/overlay work, so those filters only run on kept
    // frames instead of every source frame.
    final videoFilter =
        '[1:v:0]fps=$frameRate,scale=$width:$height:force_original_aspect_ratio=increase:flags=bilinear,'
        'crop=$width:$height,setsar=1[bg];'
        '[bg][2:v:0]overlay=$captionX:$captionY:eof_action=pass'
        '${brandingPath == null ? '[v]' : '[cap];[cap][3:v:0]overlay=$brandingX:$brandingY:eof_action=pass[v]'}';
    final audioFilter = audioKind == QuranVideoAudioKind.concatenatedVerses
        ? '[0:a:0]aresample=48000:async=1:first_pts=0,asetpts=PTS-STARTPTS[a]'
        : '[0:a:0]atrim=start=${_seconds(audioClipStartMs)}:end=${_seconds(audioClipEndMs)},'
              'asetpts=PTS-STARTPTS[a]';

    arguments.addAll([
      '-filter_complex',
      '$audioFilter;$videoFilter',
      '-map',
      '[v]',
      '-map',
      '[a]',
      '-c:v',
      videoEncoder,
      // Software fallback speed: slice threading + no trellis/motion
      // search extras. At 1080x1920 mpeg4 ran at 0.81x realtime on
      // device; these keep the fallback inside the timeout budget.
      if (videoEncoder == 'mpeg4') ...[
        '-threads',
        '0',
        '-trellis',
        '0',
        '-mbd',
        'simple',
        // No B-frames: cheaper motion search on static frames.
        '-bf',
        '0',
      ],
      '-b:v',
      '${options.videoBitrateKbps}k',
      '-g',
      // 4 s GOP: static frames need few keyframes.
      '${frameRate * 4}',
      '-pix_fmt',
      'yuv420p',
      '-r',
      '$frameRate',
      // avc1 is the H.264 sample-entry tag; the native mpeg4 fallback must
      // keep its default mp4v tag or players reject the stream.
      if (videoEncoder.contains('264')) ...['-tag:v', 'avc1'],
      '-c:a',
      'aac',
      '-b:a',
      '128k',
      '-ar',
      '48000',
      '-ac',
      '2',
      // No +faststart: it rewrites the whole file in a second pass
      // after encoding; the export is a local file for sharing, so
      // moov position does not matter and single pass finishes sooner.
      // Hard output cap at the (probed) recitation length. The looped
      // image/video input is infinite, so '-shortest' was the only
      // bound and it follows the audio stream, not the known duration:
      // on device (2026-12-21) media time reached 138 s against a
      // reported 50.2 s and the encode could only die on the timeout.
      // '-t' bounds the output itself, so every encoder finishes.
      '-t',
      _seconds(mediaDurationMs),
      outputPath,
    ]);
    return arguments;
  }

  /// One composited frame through the exact export filter chain
  /// (background scale/crop + caption overlay at the export position),
  /// for the live preview shown before and during rendering. What the
  /// user sees here is pixel-identical to the exported frame, unlike
  /// the widget preview it complements.
  static List<String> buildPreviewFrame({
    required QuranVideoBackgroundType backgroundType,
    required String backgroundPath,
    required String captionConcatPath,
    required int captionX,
    required int captionY,
    String? brandingPath,
    int brandingX = 0,
    int brandingY = 0,
    required String outputPath,
    required QuranVideoExportOptions options,
  }) {
    final width = options.width;
    final height = options.height;
    return [
      '-y',
      '-hide_banner',
      '-loglevel',
      'error',
      '-i',
      backgroundPath,
      '-f',
      'concat',
      '-safe',
      '0',
      '-i',
      captionConcatPath,
      if (brandingPath != null) ...['-i', brandingPath],
      '-filter_complex',
      '[0:v:0]scale=$width:$height:force_original_aspect_ratio=increase:flags=bilinear,'
          'crop=$width:$height,setsar=1[bg];'
          '[bg][1:v:0]overlay=$captionX:$captionY:eof_action=pass'
          '${brandingPath == null ? '[v]' : '[cap];[cap][2:v:0]overlay=$brandingX:$brandingY:eof_action=pass[v]'}',
      '-map',
      '[v]',
      '-frames:v',
      '1',
      outputPath,
    ];
  }

  static String _seconds(int milliseconds) =>
      (milliseconds / 1000).toStringAsFixed(3);
}
