import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Source-level guard for countdown sign parity between the prayer home
/// widgets and the persistent notification bar (Yousef, 2026-12-17):
/// minus while time remains before the prayer («متبقي على»), plus once it
/// has elapsed («مضى على»). The small and large widgets had lost the minus
/// (format "%s"); the wide widget already carried it in a separate sign
/// view and must not gain a second one in its Chronometer format.
void main() {
  const kotlinDir = 'android/app/src/main/kotlin/app/ibad_al_rahmann';
  const layoutDir = 'android/app/src/main/res/layout';

  String readKotlin(String name) =>
      File('$kotlinDir/$name').readAsStringSync();
  String readLayout(String name) =>
      File('$layoutDir/$name').readAsStringSync();

  /// The XML block of the view carrying [id], from its opening tag to '/>'.
  String viewBlock(String xml, String id) {
    final idIndex = xml.indexOf('android:id="@+id/$id"');
    expect(idIndex, isNonNegative, reason: '$id missing');
    final start = xml.lastIndexOf('<', idIndex);
    final end = xml.indexOf('/>', idIndex);
    return xml.substring(start, end);
  }

  test('notification bar keeps the signed format the widgets mirror', () {
    final service = readKotlin('PrayerNotificationService.kt');
    expect(service, contains('if (isCountUp) "+%s" else "-%s"'));
  });

  for (final provider in [
    'PrayerWidgetProvider.kt',
    'PrayerWidgetLargeProvider.kt',
  ]) {
    test('$provider chronometer format is signed both ways', () {
      final source = readKotlin(provider);
      expect(source, contains('if (isCountingUp) "+%s" else "-%s"'));
      // The unsigned remaining format is the bug this guards against.
      expect(source, isNot(contains('else "%s"')));
    });
  }

  test('wide widget signs via its sign view only, never doubled', () {
    final source = readKotlin('PrayerWidgetWideProvider.kt');
    expect(source, contains('val signStr = if (isCountUp) "+" else "-"'));
    expect(source, contains('R.id.tv_widget_wide_status_sign, signStr'));
    expect(source, isNot(contains('"-%s"')));
    expect(source, isNot(contains('"+%s"')));
  });

  // RTL must never flip the sign to the far side of the digits: every
  // widget Chronometer (and the wide sign view) forces LTR text, exactly
  // like the bar's countdown.
  for (final (layout, ids) in [
    ('prayer_widget.xml', ['tv_countdown']),
    ('widget_large_golden.xml', ['tv_large_chronometer']),
    (
      'widget_wide.xml',
      ['tv_widget_wide_status_sign', 'tv_widget_wide_countdown'],
    ),
  ]) {
    test('$layout countdown views force LTR', () {
      final xml = readLayout(layout);
      for (final id in ids) {
        expect(
          viewBlock(xml, id),
          contains('android:textDirection="ltr"'),
          reason: id,
        );
      }
    });
  }
}
