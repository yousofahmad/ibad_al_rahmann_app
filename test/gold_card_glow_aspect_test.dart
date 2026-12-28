import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';

void main() {
  test('normal and large cards keep the single centre-top glow', () {
    expect(GoldInnerGlow.spreadForAspect(0.8), 0);
    expect(GoldInnerGlow.spreadForAspect(1.5), 0);
    expect(GoldInnerGlow.spreadForAspect(1.8), 0);
    expect(GoldInnerGlow.spreadForAspect(double.nan), 0);
    expect(GoldInnerGlow.spreadForAspect(double.infinity), 0);
  });

  test('thin wide cards spread the glow toward both ends', () {
    final medium = GoldInnerGlow.spreadForAspect(2.5);
    final thin = GoldInnerGlow.spreadForAspect(4);
    final veryThin = GoldInnerGlow.spreadForAspect(8);
    expect(medium, greaterThan(0));
    expect(thin, greaterThan(medium));
    expect(veryThin, closeTo(0.62, 0.001));
  });

  testWidgets('wide card renders three glow centres, large card one', (
    tester,
  ) async {
    Future<int> glowLayers(Size size) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: size.width,
                height: size.height,
                child: const GoldCard(child: SizedBox.expand()),
              ),
            ),
          ),
        ),
      );
      return find
          .descendant(
            of: find.byType(GoldInnerGlow),
            matching: find.byType(DecoratedBox),
          )
          .evaluate()
          .length;
    }

    expect(await glowLayers(const Size(360, 64)), 3);
    expect(await glowLayers(const Size(320, 240)), 1);
  });
}
