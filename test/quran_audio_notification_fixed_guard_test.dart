import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Rule 74: fixed Quran-audio notification customisation, no
/// settings page (Yousef 2026-12-30).
void main() {
  test('no settings section or stored prefs for the audio notification', () {
    expect(
      File(
        'lib/features/quran_audio/ui/widgets/'
        'audio_notification_settings_section.dart',
      ).existsSync(),
      isFalse,
    );
    expect(
      File('lib/features/quran_audio/logic/audio_notification_prefs.dart')
          .existsSync(),
      isFalse,
    );
    final settings = File('lib/screens/settings_screen.dart')
        .readAsStringSync();
    expect(settings, isNot(contains('AudioNotificationSettingsSection')));
    expect(settings, isNot(contains('إشعار تشغيل القرآن')));
  });

  test('fixed style: surah first, artwork, gold icon/accent, stays paused',
      () {
    final style = File(
      'lib/features/quran_audio/logic/audio_notification_style.dart',
    ).readAsStringSync();
    expect(style, contains('keepWhilePaused = true'));
    expect(style, contains("'drawable/ic_stat_audio'"));
    expect(style, contains('AppTokens.goldFrame'));
    expect(style, contains('title: surahTitle'));
    expect(style, contains('artist: reciter'));
    expect(style, contains('gold_notif_audio.webp'));
    expect(style, isNot(contains('CacheHelper')));
  });

  test('both init sites use the fixed style and stop removes it', () {
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, contains('AudioNotificationStyle.keepWhilePaused'));
    expect(main, contains('androidResumeOnClick: false'));
    final init = File('lib/core/helpers/app_initializer.dart')
        .readAsStringSync();
    expect(init, contains('androidStopForegroundOnPause: false'));
    expect(init, contains('androidResumeOnClick: false'));
  });
}
