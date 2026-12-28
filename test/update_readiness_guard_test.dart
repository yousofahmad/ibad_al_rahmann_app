import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  String read(String p) => File(p).readAsStringSync();
  test('adhan: flip-to-mute needs explicit flip, alarm stream audible', () {
    final flip = read(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/FlipToMuteManager.kt',
    );
    expect(flip, contains('isFlatFaceDown && wasFaceUp'));
    expect(flip, contains('AdhanSoundService::class.java'));
    final svc = read(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/PrayerNotificationService.kt',
    );
    expect(svc, contains('Adhan alarm-stream was 0'));
    final stopHandler = svc.substring(
      svc.indexOf('private fun handleStopSound'),
      svc.indexOf('private fun promoteThenStop'),
    );
    expect(
      stopHandler,
      contains('stopAudio(reason = "explicit_stop", continueQueue = false)'),
      reason: 'STOP_SOUND must stop playback, not only validate its target',
    );
    expect(
      svc.indexOf('setAudioAttributes'),
      lessThan(svc.indexOf('setDataSource(this@PrayerNotificationService')),
    );
  });
  test('unification: checkbox/radio/iconbutton themes exist', () {
    final t = read('lib/core/theme/app_themes.dart');
    expect(t, contains('_metallicCheckboxTheme(false)'));
    expect(t, contains('_metallicRadioTheme(true)'));
    expect(t, contains('_metallicIconButtonTheme(false)'));
  });
  test('mushaf card inner glow family colour', () {
    final m = read('lib/features/quran/ui/widgets/mushaf_widgets.dart');
    expect(m, contains('Inner glow in the Mushaf family colour'));
  });
  test('wird buttons metallic, no white/red blocks', () {
    final w = read('lib/features/wird/ui/khatma_details_view.dart');
    expect(w, contains('MetallicButton.icon'));
    expect(w, isNot(contains('backgroundColor: Colors.white')));
    expect(w, isNot(contains('Colors.red.shade900')));
  });
}
