import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Yousef 2026-12-20: every card anywhere gets the luxurious gold
/// frame + inner glow (GoldCard), except Mushaf-theme cards which
/// keep their family colour. Plain Material Card may therefore only
/// remain in Mushaf/personal-Mushaf surfaces.
void main() {
  test('plain Card only in Mushaf surfaces, GoldCard everywhere else', () {
    const mushafAllowlist = {
      'lib/features/quran/ui/widgets/menus/mushaf_settings_panel.dart',
      'lib/screens/mistakes_list_screen.dart',
      'lib/screens/mushaf_modes_screen.dart',
      'lib/screens/widgets/mistakes_share_actions.dart',
    };
    final offenders = <String>[];
    var goldCards = 0;
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll('\\', '/');
      final source = entity.readAsStringSync();
      goldCards += RegExp(r'\bGoldCard\(').allMatches(source).length;
      if (mushafAllowlist.contains(path)) continue;
      if (RegExp(r'(?<![A-Za-z])Card\(').hasMatch(source)) {
        offenders.add(path);
      }
    }
    expect(offenders, isEmpty,
        reason: 'Convert these to GoldCard: $offenders');
    expect(goldCards, greaterThanOrEqualTo(35));
  });
}
