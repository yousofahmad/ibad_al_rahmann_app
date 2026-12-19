import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Salati cards share GoldCard glow and switch uses theme', () {
    final source = File(
      'lib/screens/prayer_focus_screen.dart',
    ).readAsStringSync();

    // Warning, midnight status, feature, today, calendar, weekly
    // completion, consistency, delay analysis and month stats.
    expect('return GoldCard('.allMatches(source).length, 9);
    expect(source, isNot(contains('0xFFD0A871')));
    expect(source, isNot(contains('activeThumbColor')));
  });
}
