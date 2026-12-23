import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/screens/app_features_guide_screen.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/widgets/whats_new_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

ThemeData _theme(Brightness brightness) => ThemeData(
  useMaterial3: true,
  brightness: brightness,
  scaffoldBackgroundColor: brightness == Brightness.dark
      ? Colors.black
      : const Color(0xFFF8F9FA),
  colorScheme: ColorScheme.fromSeed(
    seedColor: const Color(0xFFD0A871),
    brightness: brightness,
    surface: brightness == Brightness.dark ? Colors.black : null,
  ),
);

Widget _app(
  Widget home, {
  Brightness brightness = Brightness.light,
  double textScale = 1,
}) {
  return ScreenUtilInit(
    designSize: const Size(390, 844),
    builder: (context, child) => MaterialApp(
      theme: _theme(brightness),
      home: MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: Directionality(textDirection: TextDirection.rtl, child: home),
      ),
    ),
  );
}

Widget _launcher() {
  return Builder(
    builder: (context) => Scaffold(
      body: Center(
        child: FilledButton(
          onPressed: () => WhatsNewDialog.checkAndShow(context),
          child: const Text('افتح ما الجديد'),
        ),
      ),
    ),
  );
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await CacheHelper.init();
  });

  testWidgets('renders five groups and scrolls to the last group', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_app(const Scaffold(body: WhatsNewDialog())));
    await tester.pumpAndSettle();

    expect(find.text('ما الجديد في هذا التحديث'), findsOneWidget);
    expect(find.text('الإصدار 1.2.0'), findsOneWidget);
    expect(
      find.text('المكتبة الصوتية الشاملة الموحدة (112 قارئاً) وتظليل الكلمات'),
      findsOneWidget,
    );

    final scrollable = find.descendant(
      of: find.byKey(const ValueKey('whats_new_scroll_view')),
      matching: find.byType(Scrollable),
    );
    for (final group in [
      'المصحف والورد وآية عند فتح القفل',
      'صلاتي والإشعارات',
      'الأذكار والعبادة',
      'حاسب نفسك والتاريخ والمزامنة',
      'التصميم والمشاركة',
    ]) {
      await tester.scrollUntilVisible(
        find.text(group),
        240,
        scrollable: scrollable,
      );
      expect(find.text(group), findsOneWidget, reason: group);
    }

    await tester.scrollUntilVisible(
      find.text('بداية توحيد شكل التطبيق'),
      240,
      scrollable: scrollable,
    );
    expect(find.text('بداية توحيد شكل التطبيق'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('continue dismisses and saves the 1.2.0 version key', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_app(_launcher()));
    await tester.tap(find.text('افتح ما الجديد'));
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();

    final continueButton = find.ancestor(
      of: find.text('متابعة واستخدام التطبيق'),
      matching: find.byType(MetallicButton),
    );
    expect(continueButton, findsOneWidget);
    expect(tester.getSize(continueButton).height, greaterThanOrEqualTo(48));

    await tester.tap(continueButton);
    await tester.pumpAndSettle();

    expect(find.byType(WhatsNewDialog), findsNothing);
    expect(CacheHelper.prefs.getString('last_seen_whats_new_version'), '1.2.0');
    expect(tester.takeException(), isNull);
  });

  testWidgets('guide button opens the features guide and saves version', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_app(_launcher()));
    await tester.tap(find.text('افتح ما الجديد'));
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();

    final guideButton = find.ancestor(
      of: find.text('استكشف دليل مميزات التطبيق الشامل'),
      matching: find.byType(MetallicOutlinedButton),
    );
    expect(guideButton, findsOneWidget);
    expect(tester.getSize(guideButton).height, greaterThanOrEqualTo(48));

    await tester.tap(guideButton);
    await tester.pumpAndSettle();

    expect(find.byType(WhatsNewDialog), findsNothing);
    expect(find.byType(AppFeaturesGuideScreen), findsOneWidget);
    expect(CacheHelper.prefs.getString('last_seen_whats_new_version'), '1.2.0');
    expect(tester.takeException(), isNull);
  });

  testWidgets('dark dialog uses warm lifted card surface on pure-black page '
      'and survives 320dp at 2x text', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _app(
        const Scaffold(body: WhatsNewDialog()),
        brightness: Brightness.dark,
        textScale: 2,
      ),
    );
    await tester.pumpAndSettle();

    final dialog = tester.widget<Dialog>(find.byType(Dialog));
    // Cards theme (5213a985): dialog/card surface is the warm lifted
    // tone with a bright gold frame; page backgrounds stay pure black.
    expect(dialog.backgroundColor, const Color(0xFF171006));
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.theme!.scaffoldBackgroundColor, Colors.black);
    expect(find.text('ما الجديد في هذا التحديث'), findsOneWidget);
    expect(find.text('استكشف دليل مميزات التطبيق الشامل'), findsOneWidget);
    expect(find.text('متابعة واستخدام التطبيق'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('gold scheme pairs used by the dialog clear 4.5:1', () {
    for (final brightness in Brightness.values) {
      final scheme = _theme(brightness).colorScheme;
      // Dialog surface: warm lifted card tone in dark (cards theme),
      // not the pure-black page behind it.
      final background = brightness == Brightness.dark
          ? const Color(0xFF171006)
          : scheme.surfaceContainerLowest;
      final pairs = <String, (Color, Color)>{
        'primary/background': (scheme.primary, background),
        'onSurface/background': (scheme.onSurface, background),
        'onSurfaceVariant/background': (scheme.onSurfaceVariant, background),
        'onPrimaryContainer/primaryContainer': (
          scheme.onPrimaryContainer,
          scheme.primaryContainer,
        ),
        'onPrimary/primary': (scheme.onPrimary, scheme.primary),
      };
      pairs.forEach((name, pair) {
        expect(
          _contrast(pair.$1, pair.$2),
          greaterThanOrEqualTo(4.5),
          reason: '$brightness $name',
        );
      });
    }
  });
}
