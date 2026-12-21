enum QuranVideoEncoderAttemptDisposition { succeeded, cancelled, retry }

class QuranVideoEncoderPolicy {
  const QuranVideoEncoderPolicy._();

  static QuranVideoEncoderAttemptDisposition decide({
    required bool timedOut,
    required bool succeeded,
    required bool cancelled,
  }) {
    if (!timedOut && succeeded) {
      return QuranVideoEncoderAttemptDisposition.succeeded;
    }
    if (!timedOut && cancelled) {
      return QuranVideoEncoderAttemptDisposition.cancelled;
    }
    return QuranVideoEncoderAttemptDisposition.retry;
  }

  static bool shouldRetryAfterStartupFailure({required bool cancelled}) =>
      !cancelled;

  /// No statistics progress for this long means the encoder is hung
  /// (h264_mediacodec on Yousef's phone, 2026-12-18 and again
  /// 2026-12-21, stuck at frame 0 / media 768 ms): cancel the attempt
  /// and fall back instead of waiting out the whole encode timeout.
  static const Duration hangThreshold = Duration(seconds: 12);

  static bool isHung({
    required DateTime lastProgressAt,
    required DateTime now,
    Duration threshold = hangThreshold,
  }) => now.difference(lastProgressAt) >= threshold;
}
