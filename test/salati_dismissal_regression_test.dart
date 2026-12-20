import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Regression guard (2026-12-20): Salati dismissal behaviour must stay
/// exactly as before the notification-persistence fix — «صليت» cancels
/// this prayer's notifications, «ذكرني» dismisses the overlay and
/// re-arms it after the snooze without cancelling notifications.
void main() {
  late String source;

  setUpAll(() {
    source = File(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/PrayerFocusOverlay.kt',
    ).readAsStringSync();
  });

  String bodyOf(String startMarker, String endMarker) {
    final start = source.indexOf(startMarker);
    expect(start, greaterThanOrEqualTo(0), reason: startMarker);
    final end = source.indexOf(endMarker, start);
    expect(end, greaterThan(start), reason: endMarker);
    return source.substring(start, end);
  }

  test('prayed: confirmation then cancels prayer notifications', () {
    expect(source, contains('showConfirmationButtons(context, controlsLayout'));
    final onPrayed = bodyOf('private fun onPrayed(', 'private fun showAchievementScreen(');
    expect(onPrayed, contains('cancelSnooze(context)'));
    expect(onPrayed, contains('clearPendingOverlay(context)'));
    for (final id in [
      'cancelAndTrack(100 + prayerIndex)',
      'cancelAndTrack(3000 + prayerIndex)',
      'cancelAndTrack(5000 + prayerIndex)',
      'cancelAndTrack(110 + prayerIndex)',
    ]) {
      expect(onPrayed, contains(id));
    }
    expect(onPrayed, contains('cleanupEmptyGroupSummaries'));
    // Achievement screen dismisses the overlay window.
    final achievement = bodyOf(
      'private fun showAchievementScreen(',
      'private fun onSnooze(',
    );
    expect(achievement, contains('dismiss(context)'));
    // Streak popup: metallic gold edge + inner glow gradient.
    expect(achievement, contains('Streak popup: metallic gold edge frame'));
    expect(achievement, contains('0xFFE9CE85'));
  });

  test('remind: dismisses overlay, re-arms snooze, keeps notifications', () {
    expect(source, contains('onSnooze(context, prayerName, alarmId, snoozeMins)'));
    final onSnooze = bodyOf('private fun onSnooze(', '\n    private fun ');
    expect(onSnooze, contains('dismiss(context)'));
    expect(onSnooze, contains('clearPendingOverlay(context)'));
    expect(onSnooze, contains('persistSnooze(context, prayerName, alarmId, triggerAtMillis)'));
    expect(onSnooze, contains('setAlarmClock'));
    // Snooze must NOT cancel the prayer notifications.
    expect(onSnooze, isNot(contains('nm.cancel')));
    expect(onSnooze, isNot(contains('cancelAndTrack')));
  });
}
