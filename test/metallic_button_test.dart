import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/theme/app_themes.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';

Widget _host(
  Widget child, {
  bool dark = true,
  double textScale = 1,
  TextDirection direction = TextDirection.rtl,
}) {
  return ScreenUtilInit(
    designSize: const Size(392.72, 800.72),
    builder: (context, _) => MaterialApp(
      theme: AppThemes.goldLight,
      darkTheme: AppThemes.goldDark,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Directionality(
          textDirection: direction,
          child: Scaffold(body: Center(child: child)),
        ),
      ),
    ),
  );
}

BoxDecoration _decoration(WidgetTester tester, Finder finder) {
  final container = tester.widget<AnimatedContainer>(
    find.descendant(of: finder, matching: find.byType(AnimatedContainer)),
  );
  return container.decoration! as BoxDecoration;
}

void main() {
  testWidgets('primary renders Laz2a gradient and fires on tap', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      _host(MetallicButton(onPressed: () => taps++, child: const Text('ابدأ'))),
    );
    final decoration = _decoration(tester, find.byType(MetallicButton));
    final gradient = decoration.gradient! as LinearGradient;
    expect(gradient.colors, MetallicGold.stops);
    expect(gradient.begin, Alignment.topLeft);
    expect(gradient.end, Alignment.bottomRight);
    expect(decoration.border!.top.color, MetallicGold.border);
    // Dark bold text on the gradient.
    final text = tester.widget<Text>(find.text('ابدأ'));
    expect(text.style, isNull); // colour comes from DefaultTextStyle
    final defaultStyle = tester.widget<DefaultTextStyle>(
      find
          .descendant(
            of: find.byType(MetallicButton),
            matching: find.byType(DefaultTextStyle),
          )
          .last,
    );
    expect(defaultStyle.style.color, MetallicGold.onGold);
    expect(defaultStyle.style.fontWeight, FontWeight.w800);

    await tester.tap(find.byType(MetallicButton));
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('pressed shifts gradient and glows', (tester) async {
    await tester.pumpWidget(
      _host(MetallicButton(onPressed: () {}, child: const Text('تأكيد'))),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(MetallicButton)),
    );
    await tester.pump(const Duration(milliseconds: 200));
    final decoration = _decoration(tester, find.byType(MetallicButton));
    final gradient = decoration.gradient! as LinearGradient;
    expect(gradient.begin, isNot(Alignment.topLeft));
    expect(decoration.boxShadow!.single.color, MetallicGold.glow);
    await gesture.up();
    await tester.pump();
  });

  testWidgets('disabled is muted and does not fire', (tester) async {
    await tester.pumpWidget(
      _host(const MetallicButton(onPressed: null, child: Text('معطّل'))),
    );
    final decoration = _decoration(tester, find.byType(MetallicButton));
    expect(decoration.gradient, isNull);
    expect(decoration.color, const Color(0xFF3A352C)); // dark muted
    final inkWell = tester.widget<InkWell>(
      find.descendant(
        of: find.byType(MetallicButton),
        matching: find.byType(InkWell),
      ),
    );
    expect(inkWell.onTap, isNull);
  });

  testWidgets('icon variant renders icon + label, style size honoured', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        MetallicButton.icon(
          onPressed: () {},
          style: ElevatedButton.styleFrom(
            minimumSize: const Size(220, 56),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(30),
            ),
          ),
          icon: const Icon(Icons.home),
          label: const Text('العودة للصفحة الرئيسية'),
        ),
      ),
    );
    expect(find.byIcon(Icons.home), findsOneWidget);
    final size = tester.getSize(find.byType(MetallicButton));
    expect(size.width, greaterThanOrEqualTo(220));
    expect(size.height, greaterThanOrEqualTo(56));
  });

  testWidgets('secondary is black fill in metallic frame (dark)', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      _host(
        MetallicOutlinedButton(
          onPressed: () => taps++,
          child: const Text('إلغاء'),
        ),
      ),
    );
    final frame = _decoration(tester, find.byType(MetallicOutlinedButton));
    expect((frame.gradient! as LinearGradient).colors, MetallicGold.stops);
    final material = tester.widget<Material>(
      find.descendant(
        of: find.byType(MetallicOutlinedButton),
        matching: find.byType(Material),
      ),
    );
    expect(material.color, const Color(0xFF0B0803));
    await tester.tap(find.byType(MetallicOutlinedButton));
    expect(taps, 1);
  });

  testWidgets('no overflow at 320dp width and 2.0x text scale', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _host(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MetallicButton.icon(
              onPressed: () {},
              icon: const Icon(Icons.play_arrow),
              label: const Text('ابدأ أذكار الصباح الآن'),
            ),
            const SizedBox(height: 12),
            MetallicOutlinedButton(
              onPressed: () {},
              child: const Text('إلغاء والعودة'),
            ),
          ],
        ),
        textScale: 2,
      ),
    );
    expect(tester.takeException(), isNull);
  });

  // Regression (Yousef 2026-12-17): labels sat shifted right, not
  // centred, on most metallic buttons. The label centre must equal
  // the button centre in RTL and LTR, wide or narrow, whatever
  // padding the migrated style carries.
  for (final direction in TextDirection.values) {
    testWidgets('primary label exactly centred ($direction, wide)', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 320,
            child: MetallicButton(
              onPressed: () {},
              child: const Text('ابدأ الأذكار'),
            ),
          ),
          direction: direction,
        ),
      );
      final button = tester.getCenter(find.byType(MetallicButton));
      final label = tester.getCenter(find.text('ابدأ الأذكار'));
      expect(label.dx, closeTo(button.dx, 0.5));
      expect(label.dy, closeTo(button.dy, 0.5));
    });

    testWidgets('outlined label exactly centred ($direction, wide)', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 320,
            child: MetallicOutlinedButton(
              onPressed: () {},
              child: const Text('إلغاء'),
            ),
          ),
          direction: direction,
        ),
      );
      final button = tester.getCenter(find.byType(MetallicOutlinedButton));
      final label = tester.getCenter(find.text('إلغاء'));
      expect(label.dx, closeTo(button.dx, 0.5));
      expect(label.dy, closeTo(button.dy, 0.5));
    });
  }

  testWidgets('icon + label group exactly centred (RTL, wide)', (tester) async {
    await tester.pumpWidget(
      _host(
        SizedBox(
          width: 320,
          child: MetallicButton.icon(
            onPressed: () {},
            icon: const Icon(Icons.play_arrow),
            label: const Text('ابدأ'),
          ),
        ),
      ),
    );
    final button = tester.getCenter(find.byType(MetallicButton));
    final iconRect = tester.getRect(find.byIcon(Icons.play_arrow));
    final labelRect = tester.getRect(find.text('ابدأ'));
    final groupCentre =
        (iconRect.left < labelRect.left
                ? Rect.fromLTRB(
                    iconRect.left,
                    iconRect.top,
                    labelRect.right,
                    labelRect.bottom,
                  )
                : Rect.fromLTRB(
                    labelRect.left,
                    labelRect.top,
                    iconRect.right,
                    iconRect.bottom,
                  ))
            .center;
    expect(groupCentre.dx, closeTo(button.dx, 0.5));
  });

  testWidgets('asymmetric style padding does not shift label (RTL)', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 320,
              child: MetallicButton(
                onPressed: () {},
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.only(
                    left: 4,
                    right: 64,
                    top: 12,
                    bottom: 12,
                  ),
                ),
                child: const Text('تأكيد'),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: 320,
              child: MetallicOutlinedButton(
                onPressed: () {},
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.only(
                    left: 64,
                    right: 4,
                    top: 12,
                    bottom: 12,
                  ),
                ),
                child: const Text('إلغاء'),
              ),
            ),
          ],
        ),
      ),
    );
    expect(
      tester.getCenter(find.text('تأكيد')).dx,
      closeTo(tester.getCenter(find.byType(MetallicButton)).dx, 0.5),
    );
    expect(
      tester.getCenter(find.text('إلغاء')).dx,
      closeTo(tester.getCenter(find.byType(MetallicOutlinedButton)).dx, 0.5),
    );
  });

  testWidgets('minimumSize wide button label centred (RTL)', (tester) async {
    await tester.pumpWidget(
      _host(
        MetallicButton(
          onPressed: () {},
          style: ElevatedButton.styleFrom(minimumSize: const Size(300, 56)),
          child: const Text('حفظ'),
        ),
      ),
    );
    expect(
      tester.getCenter(find.text('حفظ')).dx,
      closeTo(tester.getCenter(find.byType(MetallicButton)).dx, 0.5),
    );
  });

  testWidgets('theme fallback: unmigrated buttons get flat Laz2a gold', (
    tester,
  ) async {
    await tester.pumpWidget(_host(const SizedBox.shrink()));
    for (final theme in [AppThemes.goldLight, AppThemes.goldDark]) {
      final style = theme.elevatedButtonTheme.style!;
      expect(
        style.backgroundColor!.resolve(<WidgetState>{}),
        MetallicGold.border,
      );
      expect(
        style.foregroundColor!.resolve(<WidgetState>{}),
        MetallicGold.onGold,
      );
      expect(
        theme.floatingActionButtonTheme.backgroundColor,
        MetallicGold.border,
      );
      expect(theme.chipTheme.selectedColor, MetallicGold.border);
    }
    // Mushaf themes untouched by the metallic recipe.
    expect(AppThemes.mushafBlue.elevatedButtonTheme.style, isNull);
  });
}
