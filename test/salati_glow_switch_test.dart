import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Salati cards share GoldCard glow and switch uses theme', () {
    final source = File(
      'lib/screens/prayer_focus_screen.dart',
    ).readAsStringSync();

    // Warning, midnight status, feature, today, calendar, weekly
    // completion, consistency, delay analysis and month stats.
    expect('return GoldCard('.allMatches(source).length, 9);
    expect(source, isNot(contains('0xFFD0A871')));
    expect(source, isNot(contains('activeThumbColor')));
  });

  test('achievement popup uses GoldCard glow in Dart and native', () {
    final modal = File(
      'lib/screens/widgets/prayer_alert_modal.dart',
    ).readAsStringSync();
    final achievement = modal.substring(
      modal.indexOf('Widget _buildAchievementStep'),
    );
    expect('GoldCard('.allMatches(achievement).length, 2);
    expect(achievement, contains('emphasized: true'));

    final native = File(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/PrayerFocusOverlay.kt',
    ).readAsStringSync();
    final showAchievement = native.substring(
      native.indexOf('private fun showAchievementScreen'),
      native.indexOf('private fun onSnooze'),
    );
    expect('goldCardBackground('.allMatches(showAchievement).length, 2);
    expect(showAchievement, contains('emphasized = true'));
    expect(native, contains('RADIAL_GRADIENT'));
    expect(native, contains('setGradientCenter(0.5f, -0.12f)'));
    expect(native, contains('0xFF4A3608'));
  });
}
