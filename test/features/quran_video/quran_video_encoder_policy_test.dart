import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/features/quran_video/services/quran_video_encoder_policy.dart';

void main() {
  group('QuranVideoEncoderPolicy', () {
    test(
      'retries after a timeout even if the session has no final return code',
      () {
        expect(
          QuranVideoEncoderPolicy.decide(
            timedOut: true,
            succeeded: false,
            cancelled: false,
          ),
          QuranVideoEncoderAttemptDisposition.retry,
        );
      },
    );

    test('accepts a completed successful encoder attempt', () {
      expect(
        QuranVideoEncoderPolicy.decide(
          timedOut: false,
          succeeded: true,
          cancelled: false,
        ),
        QuranVideoEncoderAttemptDisposition.succeeded,
      );
    });

    test('does not retry an explicitly cancelled encoder attempt', () {
      expect(
        QuranVideoEncoderPolicy.decide(
          timedOut: false,
          succeeded: false,
          cancelled: true,
        ),
        QuranVideoEncoderAttemptDisposition.cancelled,
      );
    });

    test('hang watchdog fires after 12s without progress', () {
      final start = DateTime(2026, 12, 18, 15);
      expect(
        QuranVideoEncoderPolicy.isHung(
          lastProgressAt: start,
          now: start.add(const Duration(seconds: 11)),
        ),
        isFalse,
      );
      expect(
        QuranVideoEncoderPolicy.isHung(
          lastProgressAt: start,
          now: start.add(const Duration(seconds: 12)),
        ),
        isTrue,
      );
      expect(
        QuranVideoEncoderPolicy.hangThreshold,
        const Duration(seconds: 12),
      );
    });

    test(
      'falls back after encoder startup failure unless export was cancelled',
      () {
        expect(
          QuranVideoEncoderPolicy.shouldRetryAfterStartupFailure(
            cancelled: false,
          ),
          isTrue,
        );
        expect(
          QuranVideoEncoderPolicy.shouldRetryAfterStartupFailure(
            cancelled: true,
          ),
          isFalse,
        );
      },
    );
  });
}
