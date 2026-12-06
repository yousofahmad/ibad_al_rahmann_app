import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:quran/quran.dart' as quran;

import 'package:ibad_al_rahmann/features/quran/bloc/verse_player/verse_player_cubit.dart';
import 'package:ibad_al_rahmann/screens/nekhtem_screen.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';
import 'package:ibad_al_rahmann/services/nekhtem_stats_service.dart';

/// Dart side of the native ayah overlay (NekhtemOverlay.kt).
///
/// The overlay talks to Dart on channel
/// `app.ibad_al_rahmann/native_notifications` in two ways:
/// * live method calls while the Flutter engine is alive —
///   `nekhtem_overlay_play` / `nekhtem_overlay_navigate` /
///   `nekhtem_overlay_advanced` — dispatched from
///   [NotificationService._handleMethodCall] via [handleMethodCall];
/// * queued payload strings when the engine was dead, delivered as
///   `onPayloadReceived` and routed by [handleGlobalNavigation] —
///   `nekhtem:<surah>_<ayah>` and `nekhtem_play:<surah>_<ayah>` —
///   handled by [handleNavigationPayload].
///
/// The overlay itself owns the position pref while it is up; Dart's job
/// here is only to (re)write the four position prefs from the local
/// `quran` package (the native side has no Quran text source) and to
/// play audio through the existing verse player. The overlay ✓ press
/// is recorded by the native side into `nekhtem_overlay_read_queue`,
/// which [NekhtemStatsService] drains on the next stats read — this
/// handler deliberately does NOT drain it (draining would advance the
/// position a second time past the ayah the overlay already advanced
/// to).
class NekhtemOverlayHandler {
  static final NekhtemStatsService _stats = NekhtemStatsService();

  /// The verse player used for overlay ▶ playback. Lazily created:
  /// the overlay plays while the app is backgrounded, when no screen
  /// owns a [VersePlayerCubit]. It uses the saved reciter
  /// (`verse_player_reciter`), exactly like the in-app player.
  static VersePlayerCubit? _overlayPlayer;

  @visibleForTesting
  static VersePlayerCubit get overlayPlayerForTest =>
      _overlayPlayer ??= VersePlayerCubit();

  @visibleForTesting
  static Future<void> resetForTest() async {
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

  /// Handles one overlay method call. Returns true when the method was
  /// a known `nekhtem_overlay_*` call (even if its args were invalid),
  /// false otherwise.
  ///
  /// * `nekhtem_overlay_play` — plays the ayah via the existing verse
  ///   player ([VersePlayerCubit.setVerse] + `initVerse`, selected
  ///   reciter). Does NOT open the app — the overlay stays up.
  /// * `nekhtem_overlay_navigate` — the overlay's ←/→ arrows changed
  ///   position: rewrites the four position prefs for the new ayah.
  /// * `nekhtem_overlay_advanced` — fired after a ✓ on the overlay
  ///   (the overlay already advanced the position and queued the read):
  ///   rewrites the four position prefs for the NEW position so the
  ///   next overlay show has the right text.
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
            return true;
          }
          final (surah, ayah) = ref;
          final cubit = player ?? (_overlayPlayer ??= VersePlayerCubit());
          cubit.setVerse(
            surahNumber: surah,
            verseNumber: ayah,
            fontFamily: 'UthmanicHafs',
            verse: quran.getVerse(surah, ayah),
          );
          cubit.showPlayer();
          await cubit.initVerse(autoPlay: true);
          AppLogger.logEvent('NekhtemOverlay', 'play', {
            'position': '${surah}_$ayah',
          });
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
          // + ayah number from the local quran package, so the overlay
          // can re-show with the correct text.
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
      // (it skips showing when the text prefs are missing).
      AppLogger.logEvent('NekhtemOverlay', 'handler_error', {
        'method': call.method,
        'error_type': e.runtimeType.toString(),
      });
      return true;
    }
  }

  /// Handles a queued `nekhtem:*` payload (delivered via
  /// `onPayloadReceived` when the engine was dead). Returns true when
  /// the payload was a `nekhtem:*` one, false otherwise.
  ///
  /// * `nekhtem:<surah>_<ayah>` — navigation queued while the engine
  ///   was dead: persist the new position + text prefs (same refresh
  ///   as `nekhtem_overlay_navigate`). No screen is opened.
  /// * `nekhtem_play:<surah>_<ayah>` — open the Nekhtem screen at
  ///   that ayah and play it.
  static Future<bool> handleNavigationPayload(
    String payload,
    NavigatorState nav,
  ) async {
    try {
      if (payload.startsWith('nekhtem_play:')) {
        final ref = parsePosition(
          payload.substring('nekhtem_play:'.length),
        );
        if (ref == null) return true;
        final (surah, ayah) = ref;
        await _stats.savePosition(surah: surah, ayah: ayah);
        nav.push(
          MaterialPageRoute(
            builder: (_) => NekhtemScreen(
              initialSurah: surah,
              initialAyah: ayah,
              autoPlay: true,
            ),
          ),
        );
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
