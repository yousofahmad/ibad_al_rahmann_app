import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:quran/quran.dart' as quran;

import 'package:ibad_al_rahmann/features/quran/bloc/verse_player/verse_player_cubit.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';
import 'package:ibad_al_rahmann/services/nekhtem_stats_service.dart';

/// Dart side of the native ayah overlay (NekhtemOverlay.kt).
///
/// The overlay talks to Dart on channel
/// `app.ibad_al_rahmann/native_notifications` in two ways:
/// * live method calls while the Flutter engine is alive —
///   `nekhtem_overlay_play` / `nekhtem_overlay_stop` /
///   `nekhtem_overlay_navigate` / `nekhtem_overlay_advanced` —
///   dispatched from [NotificationService._handleMethodCall] via
///   [handleMethodCall];
/// * queued payload strings when the engine was dead, delivered as
///   `onPayloadReceived` and routed by [handleGlobalNavigation] —
///   `nekhtem:<surah>_<ayah>` and `nekhtem_play:<surah>_<ayah>` —
///   handled by [handleNavigationPayload].
///
/// The «الحفظ والتسميع» screen was deleted (2026-12-11): Nekhtem is
/// the overlay only, so `nekhtem_play:` now plays the ayah WITHOUT
/// navigating anywhere (the app home is already showing).
///
/// Play-state forwarding (2026-12-11 safety package): while an overlay
/// play is active, player state is forwarded back to native via
/// `nekhtemOverlayPlayState` {state: loading|playing|idle|error} so
/// the overlay button shows a spinner / pause icon / error instead of
/// failing silently (live silent failure 2026-12-10 12:17).
///
/// The overlay itself owns the position pref while it is up; Dart's job
/// here is only to (re)write the position prefs from the local `quran`
/// package (the native side has no Quran text source) and to play
/// audio through the existing verse player. The overlay ✓ press is
/// recorded by the native side into `nekhtem_overlay_read_queue`,
/// which [NekhtemStatsService] drains on the next stats read — this
/// handler deliberately does NOT drain it (draining would advance the
/// position a second time past the ayah the overlay already advanced
/// to).
class NekhtemOverlayHandler {
  static final NekhtemStatsService _stats = NekhtemStatsService();

  static const MethodChannel _channel = MethodChannel(
    'app.ibad_al_rahmann/native_notifications',
  );

  /// The verse player used for overlay ▶ playback. Lazily created:
  /// the overlay plays while the app is backgrounded, when no screen
  /// owns a [VersePlayerCubit]. It uses the saved reciter
  /// (`verse_player_reciter`), exactly like the in-app player.
  static VersePlayerCubit? _overlayPlayer;

  static StreamSubscription<VersePlayerState>? _stateSubscription;
  static StreamSubscription<PlayerState>? _playerSubscription;
  static String? _lastForwardedState;

  @visibleForTesting
  static VersePlayerCubit get overlayPlayerForTest =>
      _overlayPlayer ??= VersePlayerCubit();

  @visibleForTesting
  static Future<void> resetForTest() async {
    await _cancelStateForwarding();
    final player = _overlayPlayer;
    _overlayPlayer = null;
    if (player != null) await player.close();
  }

  /// Parses a `"surah_ayah"` position (e.g. `"2_255"`). Returns null
  /// for malformed or out-of-range values — never throws.
  static (int surah, int ayah)? parsePosition(String position) {
    final parts = position.split('_');
    if (parts.length != 2) return null;
    final surah = int.tryParse(parts[0]);
    final ayah = int.tryParse(parts[1]);
    if (surah == null || ayah == null) return null;
    if (surah < 1 || surah > 114) return null;
    if (ayah < 1 || ayah > quran.getVerseCount(surah)) return null;
    return (surah, ayah);
  }

  /// Parses the overlay method-call args. The native side sends
  /// `{"from": "<from position>", "surah": int, "ayah": int,
  /// "position": "<to position>"}` (see `notifyDart` in
  /// NekhtemOverlay.kt); `surah`/`ayah` may also arrive as numeric
  /// strings, and a bare `"position"` string is accepted as fallback.
  /// Returns null when no valid target ayah can be read — never throws.
  static (int surah, int ayah)? parseMethodArgs(Object? args) {
    if (args is Map) {
      int? asInt(Object? value) {
        if (value is int) return value;
        if (value is String) return int.tryParse(value);
        return null;
      }

      final surah = asInt(args['surah']);
      final ayah = asInt(args['ayah']);
      if (surah != null && ayah != null) {
        if (surah < 1 || surah > 114) return null;
        if (ayah < 1 || ayah > quran.getVerseCount(surah)) return null;
        return (surah, ayah);
      }
      final position = args['position'];
      if (position is String) return parsePosition(position);
      return null;
    }
    if (args is String) return parsePosition(args);
    return null;
  }

  /// Forwards one play state to the native overlay button. Fire and
  /// forget: a missing native handler (tests, engine teardown) must
  /// never break playback.
  static void _forwardPlayState(String state) {
    if (_lastForwardedState == state) return;
    _lastForwardedState = state;
    unawaited(
      _channel
          .invokeMethod('nekhtemOverlayPlayState', {'state': state})
          .catchError((Object _) => null),
    );
  }

  static Future<void> _cancelStateForwarding() async {
    await _stateSubscription?.cancel();
    await _playerSubscription?.cancel();
    _stateSubscription = null;
    _playerSubscription = null;
    _lastForwardedState = null;
  }

  /// Watches [cubit] and forwards loading / playing / idle / error to
  /// the overlay. Play once and stop is the cubit's default; repeat
  /// only happens when the user explicitly enabled loop / auto-next.
  static void _watchPlayState(VersePlayerCubit cubit) {
    unawaited(_cancelStateForwarding());
    _forwardPlayState('loading');
    _stateSubscription = cubit.stream.listen((state) {
      if (state.errorMessage != null) {
        _forwardPlayState('error');
      } else if (state.loading) {
        _forwardPlayState('loading');
      }
    });
    _playerSubscription = cubit.player.playerStateStream.listen((
      playerState,
    ) {
      if (playerState.processingState == ProcessingState.completed) {
        // Once-and-stop finished (loop/auto-next handle themselves in
        // the cubit and keep reporting playing/loading).
        if (!cubit.isLooping && !cubit.autoPlayNext) {
          _forwardPlayState('idle');
        }
      } else if (playerState.playing) {
        _forwardPlayState('playing');
      } else if (playerState.processingState == ProcessingState.ready &&
          _lastForwardedState == 'playing') {
        _forwardPlayState('idle');
      }
    });
  }

  static Future<void> _playAyah(
    VersePlayerCubit cubit,
    int surah,
    int ayah,
  ) async {
    _watchPlayState(cubit);
    cubit.setVerse(
      surahNumber: surah,
      verseNumber: ayah,
      fontFamily: 'UthmanicHafs',
      verse: quran.getVerse(surah, ayah),
    );
    cubit.showPlayer();
    await cubit.initVerse(autoPlay: true);
    // initVerse reports load/play failures via state.errorMessage,
    // which _watchPlayState forwards as the error state. If it
    // finished without playing and without an error (e.g. source
    // ready but paused), settle back to idle rather than spinning.
    if (cubit.state.errorMessage == null &&
        !cubit.isPlaying &&
        !cubit.state.loading) {
      _forwardPlayState('idle');
    }
  }

  /// Handles one overlay method call. Returns true when the method was
  /// a known `nekhtem_overlay_*` call (even if its args were invalid),
  /// false otherwise.
  ///
  /// * `nekhtem_overlay_play` — plays the ayah via the existing verse
  ///   player. Does NOT open the app — the overlay stays up and its
  ///   button reflects loading/playing/error.
  /// * `nekhtem_overlay_stop` — tap-while-playing: stops playback.
  /// * `nekhtem_overlay_navigate` — the overlay's ‹/› chevrons changed
  ///   position: rewrites the position prefs for the new ayah.
  /// * `nekhtem_overlay_advanced` — fired after a ✓ commit on the
  ///   overlay (the overlay already advanced the position and queued
  ///   the read): rewrites the position prefs for the NEW position so
  ///   the next overlay show has the right text.
  static Future<bool> handleMethodCall(
    MethodCall call, {
    VersePlayerCubit? player,
  }) async {
    try {
      switch (call.method) {
        case 'nekhtem_overlay_play':
          final ref = parseMethodArgs(call.arguments);
          if (ref == null) {
            AppLogger.logEvent('NekhtemOverlay', 'play_invalid_args', {
              'arguments': call.arguments.toString(),
            });
            _forwardPlayState('error');
            return true;
          }
          final (surah, ayah) = ref;
          final cubit = player ?? (_overlayPlayer ??= VersePlayerCubit());
          await _playAyah(cubit, surah, ayah);
          AppLogger.logEvent('NekhtemOverlay', 'play', {
            'position': '${surah}_$ayah',
          });
          return true;

        case 'nekhtem_overlay_stop':
          final cubit = player ?? _overlayPlayer;
          if (cubit != null) await cubit.stopPlayback();
          _forwardPlayState('idle');
          AppLogger.logEvent('NekhtemOverlay', 'stop', {});
          return true;

        case 'nekhtem_overlay_navigate':
        case 'nekhtem_overlay_advanced':
          final ref = parseMethodArgs(call.arguments);
          if (ref == null) {
            AppLogger.logEvent('NekhtemOverlay', 'navigate_invalid_args', {
              'method': call.method,
              'arguments': call.arguments.toString(),
            });
            return true;
          }
          final (surah, ayah) = ref;
          // Rewrites nekhtem_current_position + ayah text + surah name
          // + ayah number (+ tafsir when enabled) from the local quran
          // package, so the overlay can re-show with the correct text.
          await _stats.savePosition(surah: surah, ayah: ayah);
          AppLogger.logEvent('NekhtemOverlay', call.method, {
            'position': '${surah}_$ayah',
          });
          return true;

        default:
          return false;
      }
    } catch (e) {
      // A failed overlay refresh must never crash the app or break
      // the notification handler: log and let the overlay fall back
      // (it skips showing when the text prefs are missing). A failed
      // play still surfaces as the error state — never silent.
      AppLogger.logEvent('NekhtemOverlay', 'handler_error', {
        'method': call.method,
        'error_type': e.runtimeType.toString(),
      });
      if (call.method == 'nekhtem_overlay_play') {
        _forwardPlayState('error');
      }
      return true;
    }
  }

  /// Handles a queued `nekhtem:*` payload (delivered via
  /// `onPayloadReceived` when the engine was dead). Returns true when
  /// the payload was a `nekhtem:*` one, false otherwise.
  ///
  /// * `nekhtem:<surah>_<ayah>` — navigation queued while the engine
  ///   was dead: persist the new position + text prefs. No screen is
  ///   opened.
  /// * `nekhtem_play:<surah>_<ayah>` — the overlay's play fallback
  ///   opened the app home: persist the position and play the ayah
  ///   once, WITHOUT navigating (the old screen is deleted).
  static Future<bool> handleNavigationPayload(
    String payload,
    NavigatorState nav, {
    VersePlayerCubit? player,
  }) async {
    try {
      if (payload.startsWith('nekhtem_play:')) {
        final ref = parsePosition(payload.substring('nekhtem_play:'.length));
        if (ref == null) return true;
        final (surah, ayah) = ref;
        await _stats.savePosition(surah: surah, ayah: ayah);
        final cubit = player ?? (_overlayPlayer ??= VersePlayerCubit());
        await _playAyah(cubit, surah, ayah);
        AppLogger.logEvent('NekhtemOverlay', 'payload_play', {
          'position': '${surah}_$ayah',
        });
        return true;
      }
      if (payload.startsWith('nekhtem:')) {
        final ref = parsePosition(payload.substring('nekhtem:'.length));
        if (ref == null) return true;
        final (surah, ayah) = ref;
        await _stats.savePosition(surah: surah, ayah: ayah);
        return true;
      }
      return false;
    } catch (e) {
      AppLogger.logEvent('NekhtemOverlay', 'payload_error', {
        'payload': payload,
        'error_type': e.runtimeType.toString(),
      });
      return true;
    }
  }
}
