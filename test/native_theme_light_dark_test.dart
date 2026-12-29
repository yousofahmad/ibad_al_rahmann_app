import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String read(String path) => File(path).readAsStringSync();

void main() {
  test('native theme reads Dart persisted mode, system fallback', () {
    final src = read(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/NativeThemeMode.kt',
    );
    expect(src, contains('flutter.themeMode'));
    expect(src, contains('"darkTheme"'));
    expect(src, contains('"lightTheme"'));
    expect(src, contains('UI_MODE_NIGHT_YES'));
    // Light text palette is deep gold / dark, never bright gold on cream.
    expect(src, contains('#201500'));
    expect(src, contains('#96690A'));
  });

  test('persistent bar and widgets switch backgrounds by mode', () {
    final bar = read(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/PrayerNotificationService.kt',
    );
    expect(bar, contains('NativeThemeMode.isDark'));
    expect(bar, contains('bg_notification_rounded_light'));
    expect(bar, contains('notification_table_bg_light'));
    for (final f in [
      'PrayerWidgetProvider.kt',
      'PrayerWidgetWideProvider.kt',
      'DhikrWidgetProvider.kt',
      'TasbihWidgetProvider.kt',
    ]) {
      final src = read('android/app/src/main/kotlin/app/ibad_al_rahmann/$f');
      expect(src, contains('NativeThemeMode.isDark'), reason: f);
      expect(src, contains('widget_bg_light'), reason: f);
    }
    for (final d in [
      'bg_notification_rounded_light.xml',
      'notification_cell_next_light.xml',
      'widget_bg_light.xml',
      'widget_gold_box_next_light.xml',
    ]) {
      expect(
        File('android/app/src/main/res/drawable/$d').existsSync(),
        isTrue,
        reason: d,
      );
    }
  });

  test('large image widget is one fixed shape, no dark/light', () {
    // Yousef 2026-12-20: the large widget with the image is one
    // shape only; only the persistent bar (and small widgets)
    // follow light/dark. The cream version may become a separate
    // option later, never a replacement.
    final src = read(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/'
      'PrayerWidgetLargeProvider.kt',
    );
    expect(src, isNot(contains('NativeThemeMode.isDark')));
    expect(src, isNot(contains('widget_bg_light')));
    final layout = read(
      'android/app/src/main/res/layout/widget_large_golden.xml',
    );
    expect(layout, contains('@drawable/widget_bg_gold'));
    expect(layout, isNot(contains('widget_bg_light')));
    // ص/م marker defaults to the exact time colour in the layout.
    expect(layout, isNot(contains('#E0BE6A')));
  });
}
