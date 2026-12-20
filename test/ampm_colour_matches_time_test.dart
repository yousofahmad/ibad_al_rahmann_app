import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Yousef (2026-12-20): the ص/م marker must be exactly the same
/// colour as the time in every widget and the persistent bar, in
/// every state (current / next / rest, dark / light).
void main() {
  String read(String path) => File(path).readAsStringSync();
  const kt = 'android/app/src/main/kotlin/app/ibad_al_rahmann';

  test('large widget: ampm view gets the time colour in all states', () {
    final src = read('$kt/PrayerWidgetLargeProvider.kt');
    for (final colour in [
      'dark',
      'NativeThemeMode.nextTimeText(true)',
      'NativeThemeMode.primaryText(true)',
    ]) {
      expect(src, contains('views.setTextColor(timeIds[i], $colour)'));
      expect(src, contains('views.setTextColor(ampmIds[i], $colour)'));
    }
  });

  test('basic and wide widgets: marker inside the time TextView', () {
    for (final file in [
      'PrayerWidgetProvider.kt',
      'PrayerWidgetWideProvider.kt',
    ]) {
      final src = read('$kt/$file');
      // Marker appended to the time string itself, so one
      // setTextColor colours both — they cannot diverge.
      expect(src, contains('"\$baseTime \$marker"'), reason: file);
      expect(src, isNot(contains('ampmIds')), reason: file);
    }
  });

  test('persistent bar: ampm gets the time colour in all states', () {
    final src = read('$kt/PrayerNotificationService.kt');
    for (final colour in ['dark', 'activeGold', 'cream']) {
      expect(src, contains('expandedView.setTextColor(tIds[i], $colour)'));
      expect(src, contains('expandedView.setTextColor(aIds[i], $colour)'));
    }
  });
}
