import 'package:flutter/material.dart';
import 'package:just_audio_background/just_audio_background.dart';

import '../../../core/helpers/cache_helper.dart';
import '../../../core/theme/app_tokens.dart';

/// User customisation for the Quran-audio playback notification
/// (Yousef 2026-12-25), limited to what just_audio_background /
/// audio_service actually expose:
///
/// Real, implemented here:
///  * notification title format (MediaItem title/artist),
///  * artwork shown or hidden (MediaItem artUri),
///  * status-bar icon choice among the app's existing gold stat
///    icons (read once at JustAudioBackground.init — restart to apply),
///  * keep-notification-while-paused (androidNotificationOngoing +
///    androidStopForegroundOnPause — restart to apply),
///  * notification accent colour (notificationColor — restart).
///
/// NOT supported by the plugin (documented, not faked): adding,
/// removing or reordering action buttons (play/pause/stop and the
/// seek bar are derived by Android from the media session), hiding
/// the seek bar, and skip next/previous buttons (those need a
/// multi-item queue; the player loads one surah at a time).
abstract final class AudioNotificationPrefs {
  static const String _titleFormatKey = 'audio_notif_title_format';
  static const String _artworkKey = 'audio_notif_show_artwork';
  static const String _iconKey = 'audio_notif_icon';
  static const String _keepWhilePausedKey = 'audio_notif_keep_while_paused';
  static const String _colorKey = 'audio_notif_color';

  /// 'surah' (سورة X / reciter), 'reciter' (reciter / سورة X),
  /// 'combined' (سورة X — reciter / عباد الرحمن).
  static String get titleFormat =>
      CacheHelper.prefs.getString(_titleFormatKey) ?? 'surah';
  static Future<void> setTitleFormat(String value) =>
      CacheHelper.prefs.setString(_titleFormatKey, value);

  static bool get showArtwork => CacheHelper.prefs.getBool(_artworkKey) ?? true;
  static Future<void> setShowArtwork(bool value) =>
      CacheHelper.prefs.setBool(_artworkKey, value);

  /// Existing drawable stat icons only (no android/ changes needed).
  static const Map<String, String> iconDrawables = {
    'audio': 'drawable/ic_stat_audio',
    'wird': 'drawable/ic_stat_wird',
    'general': 'drawable/ic_stat_general',
  };
  static String get icon => CacheHelper.prefs.getString(_iconKey) ?? 'audio';
  static Future<void> setIcon(String value) =>
      CacheHelper.prefs.setString(_iconKey, value);
  static String get iconDrawable =>
      iconDrawables[icon] ?? iconDrawables['audio']!;

  static bool get keepWhilePaused =>
      CacheHelper.prefs.getBool(_keepWhilePausedKey) ?? true;
  static Future<void> setKeepWhilePaused(bool value) =>
      CacheHelper.prefs.setBool(_keepWhilePausedKey, value);

  static const Map<String, Color> colors = {
    'gold': AppTokens.goldFrame,
    'brightGold': AppTokens.goldBright,
    'black': AppTokens.black,
  };
  static String get colorName =>
      CacheHelper.prefs.getString(_colorKey) ?? 'gold';
  static Future<void> setColorName(String value) =>
      CacheHelper.prefs.setString(_colorKey, value);
  static Color get color => colors[colorName] ?? AppTokens.goldFrame;

  /// MediaItem for one surah, honouring title format + artwork.
  /// Applied from the next surah load (the current source's tag is
  /// fixed once set on the player).
  static MediaItem mediaItem({
    required String surahTitle,
    required String? reciterName,
  }) {
    final reciter = (reciterName == null || reciterName.isEmpty)
        ? 'القارئ'
        : reciterName;
    final (title, artist) = switch (titleFormat) {
      'reciter' => (reciter, surahTitle),
      'combined' => ('$surahTitle — $reciter', 'عباد الرحمن'),
      _ => (surahTitle, reciter),
    };
    return MediaItem(
      id: '$reciter - $surahTitle',
      title: title,
      artist: artist,
      album: 'عباد الرحمن',
      artUri: showArtwork
          ? Uri.parse('asset:///assets/images/gold_notif_audio.webp')
          : null,
    );
  }
}
