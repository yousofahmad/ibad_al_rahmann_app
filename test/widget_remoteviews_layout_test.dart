import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Source-level guards for the home-screen widgets (2026-12-17):
///
/// 1. The dhikr-of-the-day widget showed the launcher's
///    «يتعذّر تحميل الأداة» error card. Root cause: its layout used a
///    plain `<View>` divider — RemoteViews only inflates a fixed set
///    of classes (LinearLayout, TextView, Chronometer, ...), so the
///    LAUNCHER failed to inflate the layout even though the provider
///    itself never threw. No widget/notification RemoteViews layout
///    may contain a bare `<View>` again.
/// 2. Tasbih/dhikr small widgets: pure black + warm inner glow +
///    bright gold frame/text (was flat tan #D0A871).
/// 3. Large golden widget: next-prayer cell bright metallic frame +
///    cream/gold text; the old 30%-white fill (flat grey over navy)
///    must not return. (The navy cell interiors baked into
///    widget_bg_gold.webp were recoloured to pure black with a warm
///    glow in the image itself.)
/// 4. Every widget-refresh enumeration (midnight above all) includes
///    the tasbih + dhikr providers, so dhikr-of-the-day rolls over.
void main() {
  const kotlinDir = 'android/app/src/main/kotlin/app/ibad_al_rahmann';
  const layoutDir = 'android/app/src/main/res/layout';
  const drawableDir = 'android/app/src/main/res/drawable';

  String read(String path) => File(path).readAsStringSync();

  /// [read] with XML comments removed, so hex codes mentioned in the
  /// warning comments documenting the old colours don't trip checks.
  String readXml(String path) => read(path)
      .replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');

  test('no bare <View> in any RemoteViews layout', () {
    final layouts = Directory(layoutDir)
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.xml'));
    expect(layouts, isNotEmpty);
    for (final file in layouts) {
      // Strip comments first: several layouts mention <View> in the
      // warning comment that documents this very bug.
      final xml = file
          .readAsStringSync()
          .replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');
      expect(RegExp(r'<View[\s>]').hasMatch(xml), isFalse,
          reason: '${file.path} contains a plain <View>, which '
              'RemoteViews cannot inflate (launcher error card)');
    }
  });

  test('tasbih + dhikr use black/gold background and text', () {
    for (final layout in ['widget_tasbih.xml', 'widget_dhikr.xml']) {
      final xml = readXml('$layoutDir/$layout');
      expect(xml, contains('@drawable/widget_bg_black_gold'),
          reason: layout);
      expect(xml, isNot(contains('widget_bg_gold_plain')), reason: layout);
      expect(xml, isNot(contains('#D0A871')), reason: layout);
      expect(xml, isNot(contains('#665300')), reason: layout);
      expect(xml, contains('#FFF6E3'), reason: '$layout cream text');
      expect(xml, contains('#E8C766'), reason: '$layout gold text');
    }
    final bg = readXml('$drawableDir/widget_bg_black_gold.xml');
    expect(bg, contains('#000000')); // pure black
    expect(bg, contains('#2A1D0B')); // warm inner glow
    expect(bg, contains('#C9A84C')); // gold frame
  });

  test('providers fall back to widget_fallback instead of error card', () {
    final fallback = read('$layoutDir/widget_fallback.xml');
    expect(fallback, contains('@drawable/widget_bg_black_gold'));
    for (final provider in [
      'DhikrWidgetProvider.kt',
      'TasbihWidgetProvider.kt',
      'PrayerWidgetLargeProvider.kt',
    ]) {
      expect(read('$kotlinDir/$provider'),
          contains('R.layout.widget_fallback'),
          reason: provider);
    }
  });

  test('large widget active cell: metallic frame, no white/grey fill', () {
    final drawable = readXml('$drawableDir/widget_gold_box_active.xml');
    expect(drawable, isNot(contains('#4DFFFFFF')));
    expect(drawable, contains('#FFD95E')); // bright metallic frame
    expect(drawable, contains('E8C766')); // warm glow fill (alpha-prefixed)
    final provider = read('$kotlinDir/PrayerWidgetLargeProvider.kt');
    expect(provider, contains('parseColor("#FFE9A8")')); // active name
    expect(provider, contains('parseColor("#FFF6E3")')); // cream time
    expect(provider, isNot(contains('Color.WHITE')));
    final layout = readXml('$layoutDir/widget_large_golden.xml');
    // Dark bold text on the gold header/footer; no grey am/pm.
    expect(layout, contains('#201500'));
    expect(layout, isNot(contains('#E0E0E0')));
    expect(layout, isNot(contains('#3B2A00')));
  });

  test('refresh enumerations include tasbih + dhikr providers', () {
    for (final file in [
      'WidgetUpdateHelper.kt', // midnight refresh path (alarm 9999)
      'AlarmReceiver.kt',
      'HijriSyncWorker.kt',
      'PrayerNotificationService.kt',
      'WidgetTasbihHelper.kt',
    ]) {
      final source = read('$kotlinDir/$file');
      expect(source, contains('TasbihWidgetProvider::class.java'),
          reason: file);
      expect(source, contains('DhikrWidgetProvider::class.java'),
          reason: file);
    }
  });

  test('all four widget providers registered in the manifest', () {
    final manifest = read('android/app/src/main/AndroidManifest.xml');
    for (final provider in [
      '.PrayerWidgetLargeProvider',
      '.PrayerWidgetWideProvider',
      '.TasbihWidgetProvider',
      '.DhikrWidgetProvider',
    ]) {
      expect(manifest, contains('android:name="$provider"'),
          reason: provider);
    }
  });
}
