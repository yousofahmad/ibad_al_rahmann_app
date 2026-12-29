import 'package:flutter/material.dart';
import 'package:just_audio_background/just_audio_background.dart';

import '../../../core/theme/app_tokens.dart';

/// Fixed Quran-audio playback notification customisation
/// (Yousef 2026-12-30: «انا مطلبتش صفحة انا طلبتك تعمل تخصيص كويس
/// ثابت مش صفحة للبرنامج»).
///
/// One good fixed look, applied internally — no settings page and no
/// stored user choices to drift: surah first, reciter under it, the
/// gold artwork beside the title, the gold audio status icon, gold
/// accent, and the notification stays while paused (stop still
/// removes it completely — androidResumeOnClick stays false).
///
/// Action buttons and the seek bar are derived by Android from the
/// media session; just_audio_background cannot add, remove or
/// reorder them, so nothing here fakes that.
abstract final class AudioNotificationStyle {
  static const bool keepWhilePaused = true;
  static const String iconDrawable = 'drawable/ic_stat_audio';
  static const Color color = AppTokens.goldFrame;

  /// MediaItem for one surah in the fixed format.
  static MediaItem mediaItem({
    required String surahTitle,
    required String? reciterName,
  }) {
    final reciter = (reciterName == null || reciterName.isEmpty)
        ? 'القارئ'
        : reciterName;
    return MediaItem(
      id: '$reciter - $surahTitle',
      title: surahTitle,
      artist: reciter,
      album: 'عباد الرحمن',
      artUri: Uri.parse('asset:///assets/images/gold_notif_audio.webp'),
    );
  }
}
