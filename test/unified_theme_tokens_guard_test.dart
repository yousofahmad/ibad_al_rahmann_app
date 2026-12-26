import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Yousef 2026-12-25: every screen linked to ONE unified theme file.
/// No hardcoded colours outside lib/core/theme/app_tokens.dart,
/// except the Mushaf's own theme (lib/features/quran).
void main() {
  test('no hardcoded colours outside unified tokens (Mushaf excepted)', () {
    final offenders = <String>[];
    final pattern = RegExp(
      r'Color\(0x|Color\.fromARGB|Color\.fromRGBO|Colors\.(white|black|grey|red|green|amber|orange|blue|purple|yellow|transparent|deepOrange|blueGrey|redAccent|greenAccent)[0-9]*\b',
    );
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll('\\', '/');
      if (path.contains('lib/features/quran/')) continue;
      if (path.endsWith('lib/core/theme/app_tokens.dart')) continue;
      for (final line in entity.readAsLinesSync()) {
        if (!line.trimLeft().startsWith('//') && pattern.hasMatch(line)) {
          offenders.add('$path: ${line.trim()}');
        }
      }
    }
    expect(offenders, isEmpty, reason: offenders.take(20).join('\n'));
  });

  test('light gold is saturated metallic, not brown, contrast >= 4.5', () {
    // #96690A on cream #FFF9EC = 4.63:1, hue 41, saturation .93.
    final tokens = File('lib/core/theme/app_tokens.dart').readAsStringSync();
    expect(tokens, contains('goldOnLight = Color(0xFF96690A)'));
    expect(tokens, isNot(contains('0xFF856404')));
  });
}
