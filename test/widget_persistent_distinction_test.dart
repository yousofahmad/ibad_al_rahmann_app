import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

/// Distinction + readability guards (Yousef 2026-12-19, Rule 55):
/// CURRENT prayer = filled metallic gold + dark text, NEXT = glow +
/// frame + bright text, rest cream on black — in every widget and
/// the expanded persistent bar. A gold frame around the same colour
/// was explicitly rejected as unclear. م/ص derives from the epoch.
void main() {
  const kotlinDir = 'android/app/src/main/kotlin/app/ibad_al_rahmann';
  const layoutDir = 'android/app/src/main/res/layout';
  const drawableDir = 'android/app/src/main/res/drawable';

  String read(String path) => File(path).readAsStringSync();
  String readXml(String path) =>
      read(path).replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');

  double luminance(int rgb) {
    double channel(int v) {
      final c = v / 255;
      return c <= 0.03928
          ? c / 12.92
          : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
    }

    return 0.2126 * channel((rgb >> 16) & 0xFF) +
        0.7152 * channel((rgb >> 8) & 0xFF) +
        0.0722 * channel(rgb & 0xFF);
  }

  double contrast(int a, int b) {
    final la = luminance(a), lb = luminance(b);
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
  }

  test('current cell is filled metallic gold, next is glow+frame', () {
    for (final name in ['widget_gold_box_active', 'notification_cell_active']) {
      final xml = readXml('$drawableDir/$name.xml');
      // Filled gradient (opaque stops), not a translucent tint.
      expect(xml, contains('#BF953F'), reason: name);
      expect(xml, contains('#FCF6BA'), reason: name);
      expect(xml, contains('#AA771C'), reason: name);
      expect(xml, isNot(contains('#4DC9A84C')), reason: name);
    }
    for (final name in ['widget_gold_box_next', 'notification_cell_next']) {
      final xml = readXml('$drawableDir/$name.xml');
      expect(xml, contains('#FFD95E'), reason: name);
      expect(xml, isNot(contains('#FCF6BA')), reason: name);
    }
  });

  test('every surface distinguishes current vs next vs rest', () {
    final large = read('$kotlinDir/PrayerWidgetLargeProvider.kt');
    final wide = read('$kotlinDir/PrayerWidgetWideProvider.kt');
    final main = read('$kotlinDir/PrayerWidgetProvider.kt');
    final bar = read('$kotlinDir/PrayerNotificationService.kt');
    for (final src in [large, wide, main]) {
      expect(src, contains('widget_gold_box_active'));
      // NEXT cell goes through NativeThemeMode (dark/light variants).
      expect(src, contains('NativeThemeMode.nextCellDrawable('));
      expect(src, contains('#201500')); // dark text on filled gold
      expect(src, contains('amPmMarker')); // م/ص from epoch
    }
    // Large image widget is ONE fixed shape (Yousef 2026-12-20): always
    // the dark palette, never follows app light/dark. Small widgets and
    // the persistent bar follow the theme.
    expect(large, contains('NativeThemeMode.nextCellDrawable(true)'));
    expect(large, isNot(contains('NativeThemeMode.isDark')));
    expect(wide, contains('NativeThemeMode.nextCellDrawable(darkMode)'));
    expect(main, contains('NativeThemeMode.nextCellDrawable(darkMode)'));
    final theme = read('$kotlinDir/NativeThemeMode.kt');
    expect(theme, contains('R.drawable.widget_gold_box_next'));
    expect(theme, contains('R.drawable.widget_gold_box_next_light'));
    expect(theme, contains('R.drawable.notification_cell_next'));
    expect(theme, contains('R.drawable.notification_cell_next_light'));
    expect(bar, contains('notification_cell_active'));
    expect(bar,
        contains('NativeThemeMode.nextNotificationCellDrawable(darkMode)'));
    expect(bar, contains('active && isCountUp'));
  });

  test('no unreadable text colours remain in these surfaces', () {
    final colors = readXml('android/app/src/main/res/values/colors.xml');
    expect(colors, isNot(contains('#1A1A1A')));
    expect(colors, isNot(contains('#888888')));
    expect(colors, isNot(contains('#D0A871')));
    for (final layout in [
      'prayer_widget.xml',
      'widget_wide.xml',
      'widget_large_golden.xml',
      'custom_notification.xml',
    ]) {
      final xml = readXml('$layoutDir/$layout');
      expect(xml, isNot(contains('#A0A0A0')), reason: layout);
      expect(xml, isNot(contains('#D0A871')), reason: layout);
    }
    // م/ص marker sizes: persistent 13sp, large widget 14sp.
    expect(readXml('$layoutDir/custom_notification.xml'),
        isNot(contains('android:textSize="11sp"')));
  });

  test('all text/background pairs measure at least 4.5:1', () {
    const dark = 0x201500, cream = 0xFFF6E3, black = 0x000000;
    // Dark text on every filled-gold gradient stop.
    for (final stop in [0xBF953F, 0xFCF6BA, 0xAA771C]) {
      expect(contrast(dark, stop), greaterThanOrEqualTo(4.5),
          reason: 'dark on ${stop.toRadixString(16)}');
    }
    // Rest/next text on black.
    for (final fg in [cream, 0xE8C766, 0xE0BE6A, 0xF7E2A4, 0xFFE9A8]) {
      expect(contrast(fg, black), greaterThanOrEqualTo(4.5),
          reason: '${fg.toRadixString(16)} on black');
    }
    // Header dark text on the gold image tones.
    expect(contrast(0x4A3B00, 0xE8C766), greaterThanOrEqualTo(4.5));
    expect(contrast(dark, 0xE8C766), greaterThanOrEqualTo(4.5));
  });
}
