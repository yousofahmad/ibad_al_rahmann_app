import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Yousef 2026-12-25 + 2026-12-29: every screen linked to ONE unified
/// theme file. No hardcoded colours, no renamed legacy palette, no
/// seed-generated grey/brown scheme roles, no raw Card/AlertDialog
/// outside the Mushaf's own theme (lib/features/quran + the personal
/// Mushaf surfaces). Semantic Salati green/orange/red are preserved.
void main() {
  String norm(String p) => p.replaceAll('\\', '/');
  bool mushaf(String p) =>
      p.contains('lib/features/quran/') ||
      p.endsWith('lib/screens/mushaf_modes_screen.dart') ||
      p.endsWith('lib/screens/mistakes_list_screen.dart') ||
      p.endsWith('lib/screens/widgets/mistakes_share_actions.dart');

  List<File> dartFiles() => Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList();

  test('every screen file is inventoried', () {
    final screens = dartFiles()
        .where((f) => norm(f.path).contains('screen'))
        .length;
    // 60 *screen*.dart at the 2026-12-29 audit; never silently fewer.
    expect(screens, greaterThanOrEqualTo(60));
  });

  test('no hardcoded colours outside unified tokens (Mushaf excepted)', () {
    final offenders = <String>[];
    // Multiline-aware: catches Color(\n 0x…) the old line guard missed.
    final pattern = RegExp(
      r'Color\s*\(\s*0x|Color\.fromARGB|Color\.fromRGBO|(?<![A-Za-z_])Colors\.[a-zA-Z]',
    );
    for (final entity in dartFiles()) {
      final path = norm(entity.path);
      if (mushaf(path)) continue;
      if (path.endsWith('lib/core/theme/app_tokens.dart')) continue;
      final text = entity.readAsStringSync();
      for (final m in pattern.allMatches(text)) {
        final lineStart = text.lastIndexOf('\n', m.start) + 1;
        final line = text.substring(lineStart, m.end);
        if (line.contains('//')) continue;
        offenders.add('$path: ${m.group(0)}');
      }
    }
    expect(offenders, isEmpty, reason: offenders.take(20).join('\n'));
  });

  test('token file holds no renamed legacy palette', () {
    final tokens = File('lib/core/theme/app_tokens.dart').readAsStringSync();
    // No hex-named tokens (cFF…), no grey/blue/purple/yellow chrome.
    expect(
      RegExp(r'static const Color c[0-9A-F]{8}\b').hasMatch(tokens),
      isFalse,
    );
    for (final banned in [
      'Color grey', 'blueGrey', 'Color blue', 'Color purple', 'Color yellow',
      '0xFFD0A871', // beige, eliminated 2026-12-19
      '0xFF856404', // rejected brown light gold
      '0xFF7A5A00', '0xFFF5F5F5', '0xFF9E9E9E', '0xFF607D8B',
    ]) {
      expect(tokens, isNot(contains(banned)), reason: banned);
    }
    // User-chosen export presets are the only non-gold hues, named so.
    expect(tokens, contains('sharePresetBlue'));
    expect(tokens, contains('goldOnLight = Color(0xFF96690A)'));
  });

  test('app schemes are explicit; fromSeed only for Mushaf theme', () {
    for (final entity in dartFiles()) {
      final path = norm(entity.path);
      if (mushaf(path)) continue;
      final text = entity.readAsStringSync();
      final code = text
          .split('\n')
          .where((l) => !l.trimLeft().startsWith('//'))
          .join('\n');
      if (!code.contains('ColorScheme.fromSeed')) continue;
      // The single allowed site builds the Mushaf family theme.
      expect(path, endsWith('lib/core/theme/app_themes.dart'));
      expect('ColorScheme.fromSeed'.allMatches(code).length, 1);
      expect(
        code.indexOf('QuranColors'),
        lessThan(code.indexOf('ColorScheme.fromSeed')),
      );
    }
  });

  test('no raw AlertDialog/Card outside Mushaf (Gold* unified)', () {
    final offenders = <String>[];
    final pattern = RegExp(
      r'(?<![A-Za-z])AlertDialog\s*\(|(?<![A-Za-z])Card\s*\(|(?<![A-Za-z])ChoiceChip\s*\(|(?<![A-Za-z])SimpleDialog\s*\(',
    );
    for (final entity in dartFiles()) {
      final path = norm(entity.path);
      if (mushaf(path)) continue;
      final text = entity.readAsStringSync();
      for (final m in pattern.allMatches(text)) {
        final lineStart = text.lastIndexOf('\n', m.start) + 1;
        if (text.substring(lineStart, m.end).contains('//')) continue;
        offenders.add('$path: ${m.group(0)}');
      }
    }
    expect(offenders, isEmpty, reason: offenders.take(20).join('\n'));
  });

  test('native XML/Kotlin carry no banned grey/brown/beige/pale', () {
    const banned = [
      '#D0A871',
      '#E8C766',
      '#E0BE6A',
      '#7A5A00',
      '#8A6D1F',
      '#FFD95E',
      '#F7E8C3',
      '#E6C675',
      '#F0D388',
      '#B8964A',
      '#E0E0E0',
      '#4A3B00',
      '#F5F5F5',
      '#1E1C1A',
      '#CCCCCC',
      '#CBB894',
      '#E2BA84',
      '#9E6E2E',
      '0xEE1E1C1A',
      '0xFFFFB300',
      '?android:colorBackground',
    ];
    final offenders = <String>[];
    for (final entity in Directory(
      'android/app/src/main',
    ).listSync(recursive: true)) {
      if (entity is! File) continue;
      final path = norm(entity.path);
      if (!path.endsWith('.xml') && !path.endsWith('.kt')) continue;
      final text = entity.readAsStringSync();
      for (final b in banned) {
        if (text.toUpperCase().contains(b.toUpperCase())) {
          offenders.add('$path: $b');
        }
      }
    }
    expect(offenders, isEmpty, reason: offenders.take(20).join('\n'));
  });

  test('wide widget follows app theme, not system night', () {
    final provider = File(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/'
      'PrayerWidgetWideProvider.kt',
    ).readAsStringSync();
    expect(provider, contains('R.drawable.widget_bg_black_gold'));
    expect(provider, contains('R.drawable.widget_inner_bg_dark'));
    final layout = File(
      'android/app/src/main/res/layout/widget_wide.xml',
    ).readAsStringSync();
    expect(layout, isNot(contains('widget_bg_premium')));
  });
}
