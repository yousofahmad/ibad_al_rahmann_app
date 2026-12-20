import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';

void main() {
  test('plain AlertDialog only in Mushaf-theme surfaces', () {
    bool mushaf(String p) =>
        p.startsWith('lib/features/quran/') ||
        p == 'lib/screens/mushaf_modes_screen.dart' ||
        p == 'lib/screens/widgets/mistakes_share_actions.dart';
    final offenders = <String>[];
    var gold = 0;
    var mushafCount = 0;
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll('\\', '/');
      final source = entity.readAsStringSync();
      gold += RegExp(r'\bGoldAlertDialog\(').allMatches(source).length;
      final plain =
          RegExp(r'(?<![A-Za-z])AlertDialog\(').allMatches(source).length;
      if (mushaf(path)) {
        mushafCount += plain;
      } else if (plain > 0) {
        offenders.add(path);
      }
    }
    expect(offenders, isEmpty,
        reason: 'Convert to GoldAlertDialog: $offenders');
    expect(gold, greaterThanOrEqualTo(37));
    expect(mushafCount, 15);
  });

  testWidgets('GoldAlertDialog preserves title content and actions',
      (tester) async {
    var pressed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => GoldAlertDialog(
                title: const Text('عنوان'),
                content: const Text('محتوى'),
                actions: [
                  TextButton(
                    onPressed: () {
                      pressed++;
                      Navigator.of(context).pop();
                    },
                    child: const Text('تأكيد'),
                  ),
                ],
              ),
            ),
            child: const Text('افتح'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('افتح'));
    await tester.pumpAndSettle();
    expect(find.text('عنوان'), findsOneWidget);
    expect(find.text('محتوى'), findsOneWidget);
    await tester.tap(find.text('تأكيد'));
    await tester.pumpAndSettle();
    expect(pressed, 1);
    expect(find.text('عنوان'), findsNothing);
  });
}
