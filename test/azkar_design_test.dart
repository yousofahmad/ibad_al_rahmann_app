import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/design/widgets/app_components.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/screens/azkar_page.dart';
import 'package:ibad_al_rahmann/screens/muslim_azkar_screen.dart';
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

Widget _app(Widget home, {Brightness brightness = Brightness.light}) {
  return MaterialApp(
    theme: _theme(brightness),
    home: Directionality(textDirection: TextDirection.rtl, child: home),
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
    rootBundle.clear();
    SharedPreferences.setMockInitialValues({});
    await CacheHelper.init();
  });

  testWidgets('hub: app bar, 48dp tonal actions, list-tile categories', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_app(const MuslimAzkarScreen()));
    await tester.pumpAndSettle();

    expect(find.text('الأذكار'), findsOneWidget);
    for (final label in ['الإحصائيات', 'التنبيهات']) {
      final button = find.ancestor(
        of: find.text(label),
        matching: find.byType(FilledButton),
      );
      expect(button, findsOneWidget, reason: label);
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
    }
    for (final title in [
      'أذكار الصباح',
      'أذكار المساء',
      'الأذكار بعد الصلاة',
      'الرقية الشرعية',
    ]) {
      final tile = find.ancestor(
        of: find.text(title),
        matching: find.byType(AppListTile),
      );
      expect(tile, findsOneWidget, reason: title);
      expect(tester.getSize(tile).height, greaterThanOrEqualTo(56));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('hub alerts sheet uses SegmentedButton modes', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_app(const MuslimAzkarScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('التنبيهات'));
    await tester.pumpAndSettle();

    expect(find.text('تنبيهات الأذكار'), findsOneWidget);
    expect(find.byType(SegmentedButton<String>), findsNWidgets(2));
    expect(find.text('صوت'), findsNWidgets(2));
    expect(find.text('صامت'), findsNWidgets(2));
    expect(find.text('بدون'), findsNWidgets(2));
    expect(find.text('حفظ الإعدادات'), findsOneWidget);

    await tester.tap(find.text('صامت').first);
    await tester.pumpAndSettle();
    expect(find.text('تنبيه صامت (إشعار فقط)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reader: progress text, counter semantics, font persists', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _app(
        const AzkarPage(
          title: 'الأذكار بعد الصلاة',
          jsonFile: 'prayer.json',
          image: 'assets/images/mosque.jpg',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('الذكر 1 من 15'), findsOneWidget);
    expect(find.text('التكرار: 3'), findsOneWidget);
    final counter = find.bySemanticsLabel('عدّاد الذكر، تبقّى 3 من 3');
    expect(counter, findsOneWidget);
    expect(tester.getSize(counter), const Size(96, 96));

    // Footer icon targets are 48dp with tooltips.
    for (final tooltip in ['نسخ الذكر', 'مشاركة الذكر']) {
      final button = find.ancestor(
        of: find.byTooltip(tooltip),
        matching: find.byType(IconButton),
      );
      expect(tester.getSize(button), const Size(48, 48), reason: tooltip);
    }

    await tester.tap(counter);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('عدّاد الذكر، تبقّى 2 من 3'), findsOneWidget);

    await tester.tap(find.byTooltip('تكبير الخط (الحالي 22)'));
    await tester.pumpAndSettle();
    expect(CacheHelper.prefs.getDouble('azkar_font_size'), 24);
    expect(find.byTooltip('تكبير الخط (الحالي 24)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reader load failure is an error state, not empty', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const AzkarPage(
          title: 'أذكار',
          jsonFile: 'does_not_exist.json',
          image: 'assets/images/mosque.jpg',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('تعذّر تحميل الأذكار'), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(find.text('لا توجد أذكار متاحة'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hub and reader survive 320dp at 2x text scale', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Widget scaled(Widget home) => MediaQuery(
      data: const MediaQueryData(textScaler: TextScaler.linear(2)),
      child: _app(home),
    );

    await tester.pumpWidget(scaled(const MuslimAzkarScreen()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      scaled(
        const AzkarPage(
          title: 'الأذكار بعد الصلاة',
          jsonFile: 'prayer.json',
          image: 'assets/images/mosque.jpg',
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    expect(find.text('الذكر 1 من 15'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reader audio bar: 48dp controls, 56dp play, speed chip', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _app(
        const AzkarPage(
          title: 'أذكار الصباح',
          jsonFile: 'morning.json',
          image: 'assets/images/morning.jpg',
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();

    expect(find.text('الاستماع للذكر'), findsOneWidget);
    expect(find.text('الذكر 1 من 28'), findsOneWidget);
    final play = find.ancestor(
      of: find.byTooltip('تشغيل'),
      matching: find.byType(IconButton),
    );
    expect(tester.getSize(play), const Size(56, 56));
    for (final tooltip in ['رجوع 10 ثوانٍ', 'تقديم 10 ثوانٍ']) {
      final button = find.ancestor(
        of: find.byTooltip(tooltip),
        matching: find.byType(IconButton),
      );
      expect(tester.getSize(button), const Size(48, 48), reason: tooltip);
    }
    final speed = find.ancestor(
      of: find.text('1.0x'),
      matching: find.byType(OutlinedButton),
    );
    expect(tester.getSize(speed).height, greaterThanOrEqualTo(48));
    await tester.tap(speed);
    await tester.pumpAndSettle();
    expect(find.text('1.5x'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dark hub renders without exception', (tester) async {
    await tester.pumpWidget(
      _app(const MuslimAzkarScreen(), brightness: Brightness.dark),
    );
    await tester.pumpAndSettle();
    expect(find.text('الأذكار'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('gold scheme role pairs used by azkar clear 4.5:1', () {
    for (final brightness in Brightness.values) {
      final scheme = _theme(brightness).colorScheme;
      final pairs = <String, (Color, Color)>{
        'onPrimary/primary (counter, filled)': (
          scheme.onPrimary,
          scheme.primary,
        ),
        'onPrimaryContainer/primaryContainer (chip, tonal, band)': (
          scheme.onPrimaryContainer,
          scheme.primaryContainer,
        ),
        'onSurface/surfaceContainerLowest (dhikr card)': (
          scheme.onSurface,
          scheme.surfaceContainerLowest,
        ),
        'onSurfaceVariant/scaffold (progress label)': (
          scheme.onSurfaceVariant,
          brightness == Brightness.dark
              ? Colors.black
              : const Color(0xFFF8F9FA),
        ),
        'primary/surfaceContainerLow (info heading, footer icons)': (
          scheme.primary,
          scheme.surfaceContainerLow,
        ),
        'onSurface/surfaceContainer (audio bar)': (
          scheme.onSurface,
          scheme.surfaceContainer,
        ),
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
