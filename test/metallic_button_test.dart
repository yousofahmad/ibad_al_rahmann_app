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
    // Dark bold text on the gradient; the label is cloned
    // one-line with its colour forced to onGold.
    final text = tester.widget<Text>(find.text('ابدأ'));
    expect(text.style!.color, MetallicGold.onGold);
    expect(text.maxLines, 1);
    expect(text.softWrap, isFalse);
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
      expect(theme.chipTheme.selectedColor, MetallicGold.brightGold);
    }
    // Mushaf themes untouched by the metallic recipe: their button
    // theme is the family blue, never gold (items 2/6, 2026-12-18).
    expect(AppThemes.mushafBlue.primaryColor, const Color(0xFF1565C0));
    final mushafBtn = AppThemes.mushafBlue.elevatedButtonTheme.style!;
    expect(
      mushafBtn.backgroundColor!.resolve(<WidgetState>{}),
      const Color(0xFF1565C0),
    );
  });

  // Regression (Yousef screenshot 2026-12-17): in the wird share
  // dialog «مشاركة» wrapped into مشارك/ة inside a half-dialog-width
  // metallic button, the selected «صيغة بسيطة» chip was flat tan,
  // and the toggle thumb was tan on tan.
  testWidgets('«مشاركة» stays one line at half-dialog width, large text', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        SizedBox(
          width: 300,
          child: Row(
            children: [
              Expanded(
                child: MetallicOutlinedButton.icon(
                  onPressed: () {},
                  icon: const Icon(Icons.copy_outlined, size: 16),
                  label: const Text('نسخ'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: MetallicButton.icon(
                  onPressed: () {},
                  icon: const Icon(Icons.share_outlined, size: 16),
                  label: const Text('مشاركة'),
                ),
              ),
            ],
          ),
        ),
        textScale: 1.6,
      ),
    );
    expect(tester.takeException(), isNull);
    final label = tester.widget<Text>(find.text('مشاركة'));
    expect(label.maxLines, 1);
    expect(label.softWrap, isFalse);
    // One line: label height is a single line box, and the button
    // does not grow to the two-line height from the screenshot.
    final buttonSize = tester.getSize(find.byType(MetallicButton));
    final labelSize = tester.getSize(find.text('مشاركة'));
    expect(labelSize.height, lessThan(buttonSize.height));
    expect(buttonSize.height, lessThan(90));
    // Icon + label group centred in the button.
    final button = tester.getCenter(find.byType(MetallicButton));
    final iconRect = tester.getRect(find.byIcon(Icons.share_outlined));
    final labelRect = tester.getRect(find.text('مشاركة'));
    final group = Rect.fromLTRB(
      iconRect.left < labelRect.left ? iconRect.left : labelRect.left,
      iconRect.top,
      iconRect.right > labelRect.right ? iconRect.right : labelRect.right,
      iconRect.bottom,
    );
    expect(group.center.dx, closeTo(button.dx, 1));
  });

  testWidgets('selected chip is metallic gradient, unselected outlined', (
    tester,
  ) async {
    var selected = 0;
    await tester.pumpWidget(
      _host(
        StatefulBuilder(
          builder: (context, setState) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 100,
                child: MetallicChip(
                  selected: selected == 0,
                  onSelected: (_) => setState(() => selected = 0),
                  vertical: true,
                  icon: const Icon(Icons.flash_on_outlined, size: 20),
                  label: const Text('صيغة بسيطة'),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 100,
                child: MetallicChip(
                  selected: selected == 1,
                  onSelected: (_) => setState(() => selected = 1),
                  vertical: true,
                  icon: const Icon(Icons.format_list_bulleted, size: 20),
                  label: const Text('صيغة مفصلة'),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    BoxDecoration chipDecoration(int i) {
      final container = tester.widget<AnimatedContainer>(
        find
            .descendant(
              of: find.byType(MetallicChip).at(i),
              matching: find.byType(AnimatedContainer),
            )
            .first,
      );
      return container.decoration! as BoxDecoration;
    }

    final sel = chipDecoration(0);
    expect((sel.gradient! as LinearGradient).colors, MetallicGold.stops);
    expect(sel.color, isNull); // gradient, never a flat tan fill
    final selLabel = tester.widget<Text>(find.text('صيغة بسيطة'));
    expect(selLabel.style!.color, MetallicGold.onGold);
    expect(selLabel.maxLines, 1);
    expect(selLabel.softWrap, isFalse);

    final unsel = chipDecoration(1);
    expect(unsel.gradient, isNull);
    expect(unsel.color, Colors.black);
    expect(unsel.border!.top.color, MetallicGold.brightGold);
    final unselLabel = tester.widget<Text>(find.text('صيغة مفصلة'));
    expect(unselLabel.style!.color, MetallicGold.cream);

    await tester.tap(find.text('صيغة مفصلة'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      (chipDecoration(1).gradient! as LinearGradient).colors,
      MetallicGold.stops,
    );
  });

  testWidgets('segmented: selected metallic, labels one line', (tester) async {
    var mode = 'ramadan';
    await tester.pumpWidget(
      _host(
        SizedBox(
          width: 300,
          child: StatefulBuilder(
            builder: (context, setState) => MetallicSegmentedButton<String>(
              segments: const [
                ButtonSegment(
                  value: 'ramadan',
                  label: Text('رمضان فقط'),
                  icon: Icon(Icons.nights_stay, size: 14),
                ),
                ButtonSegment(
                  value: 'all_year',
                  label: Text('طوال العام'),
                  icon: Icon(Icons.calendar_month, size: 14),
                ),
              ],
              selected: {mode},
              onSelectionChanged: (s) => setState(() => mode = s.first),
            ),
          ),
        ),
      ),
    );
    final containers = tester
        .widgetList<AnimatedContainer>(
          find.descendant(
            of: find.byType(MetallicSegmentedButton<String>),
            matching: find.byType(AnimatedContainer),
          ),
        )
        .toList();
    final decorations = containers
        .map((c) => c.decoration! as BoxDecoration)
        .toList();
    expect(
      decorations.where((d) => d.gradient != null).length,
      1,
      reason: 'exactly the selected segment is metallic',
    );
    final gradient =
        decorations.firstWhere((d) => d.gradient != null).gradient!
            as LinearGradient;
    expect(gradient.colors, MetallicGold.stops);
    await tester.tap(find.text('طوال العام'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(mode, 'all_year');
  });

  test('dark theme: warm-black containers, gold-track/dark-thumb switch', () {
    final scheme = AppThemes.goldDark.colorScheme;
    expect(scheme.primaryContainer, MetallicGold.warmBlack);
    expect(scheme.secondaryContainer, MetallicGold.warmBlack);
    expect(scheme.tertiaryContainer, MetallicGold.warmBlack);
    expect(scheme.onPrimaryContainer, MetallicGold.cream);
    expect(scheme.onSecondaryContainer, MetallicGold.cream);
    expect(scheme.primary, MetallicGold.border);
    expect(scheme.onPrimary, MetallicGold.onGold);

    for (final theme in [AppThemes.goldDark, AppThemes.goldLight]) {
      final sw = theme.switchTheme;
      expect(
        sw.trackColor!.resolve({WidgetState.selected}),
        MetallicGold.border,
      );
      expect(
        sw.thumbColor!.resolve({WidgetState.selected}),
        MetallicGold.onGold,
      );
      expect(theme.chipTheme.selectedColor, MetallicGold.brightGold);
      expect(
        theme.segmentedButtonTheme.style!.backgroundColor!.resolve({
          WidgetState.selected,
        }),
        MetallicGold.brightGold,
      );
    }
    // Unselected dark switch: warm-black track, gold thumb
    // (preview approved by Yousef, 2026-12-19).
    final darkSwitch = AppThemes.goldDark.switchTheme;
    expect(darkSwitch.trackColor!.resolve({}), MetallicGold.warmBlack);
    expect(darkSwitch.thumbColor!.resolve({}), MetallicGold.brightGold);
  });

  test('button labels centred; disabled readable and distinct', () {
    final label = oneLineLabel(
      const Text('ذكرني', textAlign: TextAlign.start),
      Colors.black,
    ) as Text;
    expect(label.textAlign, TextAlign.center);
    for (final theme in [AppThemes.goldDark, AppThemes.goldLight]) {
      expect(
        theme.elevatedButtonTheme.style!.alignment,
        Alignment.center,
      );
      expect(
        theme.outlinedButtonTheme.style!.alignment,
        Alignment.center,
      );
      expect(
        theme.segmentedButtonTheme.style!.alignment,
        Alignment.center,
      );
      final disabledBg = theme.elevatedButtonTheme.style!.backgroundColor!
          .resolve({WidgetState.disabled})!;
      final disabledFg = theme.elevatedButtonTheme.style!.foregroundColor!
          .resolve({WidgetState.disabled})!;
      expect(disabledBg, isNot(MetallicGold.border));
      expect(_contrast(disabledFg, disabledBg), greaterThanOrEqualTo(4.5));
    }
  });
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}
