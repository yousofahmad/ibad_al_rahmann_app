import 'dart:async';

import 'package:audio_session/audio_session.dart';

/// Case 17: Quran playback pauses when the adhan (or another app
/// sound) takes audio focus, and resumes afterwards ONLY if it was
/// playing when focus was lost.
///
/// just_audio's built-in interruption handling covers the plain
/// pause-type loss, but not every delivery: an `unknown` loss is
/// paused without resume, and a `duck` loss (salawat's
/// MAY_DUCK request) leaves media playing over the app sound.
/// This handler covers all three types explicitly. It coexists
/// with just_audio's handler without double-resuming: whichever
/// handler pauses first wins the resume, because the second one
/// observes `playing == false` and does not mark a resume.
///
/// A manual pause/stop/hide clears the pending resume, so the
/// Quran never restarts after the user deliberately stopped it.
class QuranInterruptionResume {
  StreamSubscription<AudioInterruptionEvent>? _subscription;
  bool _resumeWhenFocusReturns = false;

  bool get resumePending => _resumeWhenFocusReturns;

  void attach({
    required bool Function() isPlaying,
    required Future<void> Function() pause,
    required Future<void> Function() resume,
    required void Function(String event) log,
  }) {
    unawaited(
      AudioSession.instance.then((session) {
        _subscription = session.interruptionEventStream.listen((event) {
          if (event.begin) {
            if (isPlaying()) {
              _resumeWhenFocusReturns = true;
              log('interruption_begin type=${event.type.name} action=pause');
              unawaited(pause());
            } else {
              log(
                'interruption_begin type=${event.type.name} '
                'action=none_not_playing',
              );
            }
          } else {
            if (_resumeWhenFocusReturns) {
              _resumeWhenFocusReturns = false;
              log('interruption_end type=${event.type.name} action=resume');
              unawaited(resume());
            } else {
              log(
                'interruption_end type=${event.type.name} '
                'action=none_no_resume_pending',
              );
            }
          }
        });
      }).catchError((Object _) {
        // No audio session on this platform/test: playback itself
        // must never fail because interruption handling is absent.
      }),
    );
  }

  /// Manual pause/stop/hide/new load: never auto-resume after it.
  void cancelPendingResume() {
    _resumeWhenFocusReturns = false;
  }

  Future<void> dispose() async {
    _resumeWhenFocusReturns = false;
    await _subscription?.cancel();
    _subscription = null;
  }
}
