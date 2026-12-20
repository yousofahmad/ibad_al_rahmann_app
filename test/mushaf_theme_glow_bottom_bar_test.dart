import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

String read(String p) => File(p).readAsStringSync();

void main() {
  test('Mushaf cards glow inside in Mushaf theme colour', () {
    final s = read('lib/features/quran/ui/widgets/mushaf_widgets.dart');
    expect(s, contains('final glow = borderColor ?? primary;'));
    expect(s, contains('glow.withValues(alpha: 0.28)'));
    expect(s, contains('glow.withValues(alpha: 0.06)'));
  });

  test('formats + tajweed guide run under Mushaf theme', () {
    final picker = read(
      'lib/features/quran/ui/widgets/menus/mushaf_format_picker.dart',
    );
    expect(picker, contains('mushafTheme'));
    expect(picker, contains('data: mushafTheme'));
    final legend = read(
      'lib/features/quran/ui/widgets/menus/tajweed_color_legend.dart',
    );
    expect(legend, contains('data: mushafTheme'));
    final panel = read(
      'lib/features/quran/ui/widgets/menus/mushaf_settings_panel.dart',
    );
    expect(panel, contains('mushafTheme: widget.callerTheme'));
    expect(panel, contains('MushafCard('));
  });

  test('audio/settings action bar at bottom, no repeated top gear', () {
    final menu = read(
      'lib/features/quran/ui/widgets/menus/single_tap_menu.dart',
    );
    expect(menu, contains("label: 'المصحف الصوتي'"));
    expect(menu, contains('alignment: Alignment.bottomCenter'));
    final bars = read('lib/features/quran/ui/layouts/mushaf_bars.dart');
    expect(bars, isNot(contains('AppAssets.svgsSettings')));
    expect(bars, contains('Icons.settings_rounded'));
  });
}
