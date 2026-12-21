import 'package:ibad_al_rahmann/features/quran_video/models/quran_video_options.dart';

class QuranVideoCommandBuilder {
  const QuranVideoCommandBuilder._();

  /// Ayah frames are static between verse changes, so 12 fps carries the
  /// same picture as 30 fps at 40% of the frames. On Yousef's phone the
  /// 30 fps 1080x1920 encode starved h264_mediacodec and then mpeg4 into
  /// the 171 s timeout for a 50 s video (2026-12-18 device report);
  /// bitrate/resolution are unchanged, so quality is preserved.
  static const int frameRate = 12;

  static List<String> build({
    required QuranVideoAudioKind audioKind,
    required String audioInput,
    required int audioClipStartMs,
    required int audioClipEndMs,
    required QuranVideoBackgroundType backgroundType,
    required String backgroundPath,
    required String subtitlePath,
    required String fontDirectory,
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

    final subtitleFilter =
        "ass=filename='${_escapeFilterValue(subtitlePath)}':fontsdir='${_escapeFilterValue(fontDirectory)}'";
    // Bilinear, not lanczos: this scale runs per-frame on CPU at up to
    // 1080x1920 before the hardware encoder, and lanczos was heavy enough
    // on mid-range phones to starve h264_mediacodec into a timeout
    // (2026-12-17 device report). The background is static or looped under
    // subtitles, so the visual difference is negligible.
    final videoFilter =
        '[1:v:0]scale=$width:$height:force_original_aspect_ratio=increase:flags=bilinear,'
        'crop=$width:$height,setsar=1,fps=$frameRate,$subtitleFilter[v]';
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
      ],
      '-b:v',
      '${options.videoBitrateKbps}k',
      '-g',
      '${frameRate * 2}',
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
      '-movflags',
      '+faststart',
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

  static String _seconds(int milliseconds) =>
      (milliseconds / 1000).toStringAsFixed(3);

  static String _escapeFilterValue(String value) => value
      .replaceAll('\\', r'\\')
      .replaceAll(':', r'\:')
      .replaceAll(',', r'\,')
      .replaceAll("'", r"\'")
      .replaceAll('[', r'\[')
      .replaceAll(']', r'\]');
}
