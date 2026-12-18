import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/features/wird/ui/delayed_completion_button.dart';

void main() {
  testWidgets('«أتممت القراءة» hidden before 90s, appears at 90s, '
      'press completes', (tester) async {
    var presses = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DelayedCompletionButton(onPressed: () => presses++),
        ),
      ),
    );
    expect(find.text('أتممت القراءة'), findsNothing);

    await tester.pump(const Duration(seconds: 89));
    expect(find.text('أتممت القراءة'), findsNothing);

    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('أتممت القراءة'), findsOneWidget);

    await tester.tap(find.text('أتممت القراءة'));
    expect(presses, 1);
  });

  testWidgets('leaving before 90s cancels the timer', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DelayedCompletionButton(onPressed: () {}),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump(const Duration(seconds: 120));
    expect(find.text('أتممت القراءة'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
