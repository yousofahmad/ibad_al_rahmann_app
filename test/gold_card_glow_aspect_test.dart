import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';

void main() {
  test('normal and large cards keep the single centre-top glow', () {
    expect(GoldInnerGlow.usesEllipticalGlow(const Size(240, 300)), isFalse);
    expect(GoldInnerGlow.usesEllipticalGlow(const Size(300, 200)), isFalse);
    expect(GoldInnerGlow.usesEllipticalGlow(const Size(360, 200)), isFalse);
    expect(
        GoldInnerGlow.usesEllipticalGlow(const Size(double.nan, 64)), isFalse);
    expect(GoldInnerGlow.usesEllipticalGlow(const Size(double.infinity, 64)),
        isFalse);
  });

  test('thin wide glow is one ellipse distributed across the width', () {
    const size = Size(360, 64);
    final radii = GoldInnerGlow.ellipticalRadiiForSize(size);
    expect(GoldInnerGlow.usesEllipticalGlow(size), isTrue);
    expect(radii.width, greaterThan(size.width / 2));
    expect(radii.width, greaterThan(radii.height * 2));
    expect(radii.height, greaterThan(size.height));
    final source =
        File('lib/core/design/widgets/gold_card.dart').readAsStringSync();
    expect(source, contains('_GoldEllipticalGlowPainter'));
    expect(source, contains('canvas.drawCircle'));
    expect(source, isNot(contains('spreadForAspect')));
    expect(source, isNot(contains('layer(-spread')));
    expect(source, isNot(contains('layer(spread')));
  });

  testWidgets('wide card renders one elliptical layer, large card one circle',
      (tester) async {
    Future<({int customPaints, int decoratedBoxes})> glowLayers(
        Size size) async {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
            body: Center(
                child: SizedBox(
          width: size.width,
          height: size.height,
          child: const GoldCard(child: SizedBox.expand()),
        ))),
      ));
      final glow = find.byType(GoldInnerGlow);
      return (
        customPaints: find
            .descendant(of: glow, matching: find.byType(CustomPaint))
            .evaluate()
            .length,
        decoratedBoxes: find
            .descendant(of: glow, matching: find.byType(DecoratedBox))
            .evaluate()
            .length,
      );
    }

    final wide = await glowLayers(const Size(360, 64));
    expect(wide.customPaints, 1);
    expect(wide.decoratedBoxes, 0);
    final large = await glowLayers(const Size(320, 240));
    expect(large.customPaints, 0);
    expect(large.decoratedBoxes, 1);
  });
}
