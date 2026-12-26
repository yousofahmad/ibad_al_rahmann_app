import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/design/widgets/app_image_card.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:ibad_al_rahmann/core/theme/app_themes.dart';

double _contrast(Color a, Color b) {
  double lum(Color c) {
    double f(double v) => v <= 0.03928
        ? v / 12.92
        : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b);
  }

  final la = lum(a);
  final lb = lum(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

Widget _host(ThemeData theme, Widget child, {double width = 320}) {
  return ScreenUtilInit(
    designSize: const Size(392.72, 800.72),
    builder: (context, _) => MaterialApp(
      theme: theme,
      home: Scaffold(
        body: Center(
          child: SizedBox(width: width, child: child),
        ),
      ),
    ),
  );
}

Future<void> _initScreenUtil(WidgetTester tester) async {
  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(392.72, 800.72),
      builder: (context, child) => const SizedBox.shrink(),
    ),
  );
}

void main() {
  group('bright gold card theme (Yousef 2026-12-17)', () {
    testWidgets('dark scheme has no orange/dark-brown tones left', (
      tester,
    ) async {
      await _initScreenUtil(tester);
      final scheme = AppThemes.goldDark.colorScheme;
      expect(scheme.outlineVariant, const Color(0xFFD9B96A));
      // Containers are warm black, not flat tan/gold fills
      // (Yousef 2026-12-17); selected states use the metallic
      // gradient widgets instead.
      expect(scheme.primaryContainer, const Color(0xFF171006));
      expect(scheme.secondaryContainer, const Color(0xFF171006));
      expect(scheme.tertiaryContainer, const Color(0xFF171006));
      expect(
        _contrast(scheme.onSecondaryContainer, scheme.secondaryContainer),
        greaterThanOrEqualTo(4.5),
      );
      // Page stays pure black; card surface is the lifted warm tone.
      expect(AppThemes.goldDark.scaffoldBackgroundColor, Colors.black);
      expect(AppThemes.goldDark.cardTheme.color, const Color(0xFF171006));
    });

    testWidgets('light frame is deeper than dark but still bright gold', (
      tester,
    ) async {
      await _initScreenUtil(tester);
      final scheme = AppThemes.goldLight.colorScheme;
      expect(scheme.outlineVariant, const Color(0xFFC9A84C));
      expect(
        _contrast(scheme.onSecondaryContainer, scheme.secondaryContainer),
        greaterThanOrEqualTo(4.5),
      );
    });

    test('dark inner glow brightest stop keeps text contrast', () {
      final brightest = GoldCardStyle.darkInner.first;
      expect(brightest, const Color(0xFF4A3608));
      expect(GoldCardStyle.frameWidth, 1.8);
      expect(_contrast(Colors.white, brightest), greaterThanOrEqualTo(4.5));
      expect(
        _contrast(AppImageCard.subtitleColor, brightest),
        greaterThanOrEqualTo(4.5),
      );
    });
  });

  group('GoldCard rendering', () {
    for (final name in ['dark', 'light']) {
      testWidgets('$name: gradient frame, inner glow, tap, no overflow', (
        tester,
      ) async {
        await _initScreenUtil(tester);
        final theme = name == 'dark' ? AppThemes.goldDark : AppThemes.goldLight;
        var taps = 0;
        await tester.pumpWidget(
          _host(
            theme,
            GoldCard(
              onTap: () => taps++,
              child: const Padding(
                padding: EdgeInsets.all(16),
                child: Text('خانة تجريبية'),
              ),
            ),
          ),
        );
        expect(find.text('خانة تجريبية'), findsOneWidget);
        expect(find.byType(ClipRRect), findsWidgets);
        await tester.tap(find.byType(GoldCard));
        expect(taps, 1);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('image card corners clipped, 320dp at 2.0x text', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _initScreenUtil(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppThemes.goldDark,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 640),
              textScaler: TextScaler.linear(2),
            ),
            child: Scaffold(
              body: SizedBox(
                width: 150,
                height: 320,
                child: AppImageCard(
                  imagePath: 'assets/images/gold_azkar_morning.webp',
                  title: 'أذكار الصباح',
                  subtitle: '٢٧ ذكرًا',
                  onTap: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('أذكار الصباح'), findsOneWidget);
      // Content (incl. title panel) is clipped to the card radius so
      // the frame corners stay complete.
      expect(
        find.descendant(
          of: find.byType(GoldCard),
          matching: find.byType(ClipRRect),
        ),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
