import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/design/widgets/app_image_card.dart';
import 'package:ibad_al_rahmann/core/theme/app_images.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/screens/azkar_page.dart';
import 'package:ibad_al_rahmann/screens/muslim_azkar_screen.dart';
import 'package:ibad_al_rahmann/screens/ruqyah_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';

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
  return ScreenUtilInit(
    designSize: const Size(430, 932),
    builder: (_, child) => MaterialApp(
      theme: _theme(brightness),
      home: Directionality(textDirection: TextDirection.rtl, child: home),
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
    rootBundle.clear();
    SharedPreferences.setMockInitialValues({});
    await CacheHelper.init();
  });

  testWidgets('hub: app bar, 48dp tonal actions, 2x2 image grid', (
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
        matching: find.byType(MetallicOutlinedButton),
      );
      expect(button, findsOneWidget, reason: label);
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
    }
    final grid = tester.widget<GridView>(find.byType(GridView));
    final delegate =
        grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
    expect(delegate.crossAxisCount, 2);
    expect(find.byType(AppImageCard), findsNWidgets(4));
    const expectedImages = <String, String>{
      'أذكار الصباح': AppImages.goldAzkarMorning,
      'أذكار المساء': AppImages.goldAzkarEvening,
      'الأذكار بعد الصلاة': AppImages.goldAzkarAfterPrayer,
      'الرقية الشرعية': AppImages.goldAzkarRuqyah,
    };
    for (final entry in expectedImages.entries) {
      final tile = find.byKey(ValueKey('azkar-${entry.key}'));
      expect(tile, findsOneWidget, reason: entry.key);
      expect(
        tester.widget<AppImageCard>(tile).imagePath,
        entry.value,
        reason: entry.key,
      );
      expect(tester.getSize(tile).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(tile).height, greaterThanOrEqualTo(48));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('every azkar image tile navigates to its reader', (tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final destinations = <String, Finder>{
      'أذكار الصباح': find.byType(AzkarPage),
      'أذكار المساء': find.byType(AzkarPage),
      'الأذكار بعد الصلاة': find.byType(AzkarPage),
      'الرقية الشرعية': find.byType(RuqyahScreen),
    };
    for (final entry in destinations.entries) {
      await tester.pumpWidget(_app(const MuslimAzkarScreen()));
      await tester.pumpAndSettle();
      final tile = find.byKey(ValueKey('azkar-${entry.key}'));
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(entry.value, findsOneWidget, reason: entry.key);
      expect(tester.takeException(), isNull, reason: entry.key);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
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
    // Morning, evening, and after-prayer azkar sections.
    expect(find.byType(SegmentedButton<String>), findsNWidgets(3));
    expect(find.text('صوت'), findsNWidgets(3));
    expect(find.text('صامت'), findsNWidgets(3));
    expect(find.text('بدون'), findsNWidgets(3));
    expect(find.text('أذكار بعد الصلاة'), findsOneWidget);
    expect(find.text('بعد 15 دقيقة'), findsOneWidget);
    expect(find.text('حفظ الإعدادات'), findsOneWidget);

    await tester.tap(find.text('صامت').first);
    await tester.pumpAndSettle();
    expect(find.text('تنبيه صامت (إشعار فقط)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('alerts sheet save persists, closes and confirms', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_app(const MuslimAzkarScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('التنبيهات'));
    await tester.pumpAndSettle();
    expect(find.text('تنبيهات الأذكار'), findsOneWidget);

    // Change a setting, then save: the sheet must close with a clear
    // confirmation instead of staying open silently (2026-12-15 bug).
    await tester.tap(find.text('صامت').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('حفظ الإعدادات'));
    await tester.tap(find.text('حفظ الإعدادات'));
    await tester.pumpAndSettle();

    expect(find.text('تنبيهات الأذكار'), findsNothing);
    expect(find.text('تم الحفظ'), findsOneWidget);
    expect(CacheHelper.prefs.getString('azkar_morning_mode'), 'silent_notif');
    expect(CacheHelper.prefs.getString('time_azkar_morning'), isNotNull);
    expect(tester.takeException(), isNull);
    // Let the snackbar timer expire.
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('hub survives 320dp at 2x text scale', (tester) async {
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
  });

  testWidgets('dark hub is pure black, no grey fills', (tester) async {
    await tester.pumpWidget(
      _app(const MuslimAzkarScreen(), brightness: Brightness.dark),
    );
    await tester.pumpAndSettle();
    expect(find.text('الأذكار'), findsOneWidget);
    // Page + app bar backgrounds are pure black in dark (2026-12-15 rule).
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, Colors.black);
    final appBar = tester.widget<AppBar>(find.byType(AppBar));
    expect(appBar.backgroundColor, Colors.black);

    // Alerts sheet is pure black too, not surfaceContainer grey.
    await tester.tap(find.text('التنبيهات'));
    await tester.pumpAndSettle();
    final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
    expect(sheet.backgroundColor, Colors.black);
    expect(find.byType(SegmentedButton<String>), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });

  test('gold scheme role pairs used by azkar clear 4.5:1', () {
    for (final brightness in Brightness.values) {
      final scheme = _theme(brightness).colorScheme;
      final pageBackground = brightness == Brightness.dark
          ? Colors.black
          : const Color(0xFFF8F9FA);
      final pairs = <String, (Color, Color)>{
        'onPrimary/primary (filled)': (scheme.onPrimary, scheme.primary),
        'onPrimaryContainer/primaryContainer (tonal, selected segment)': (
          scheme.onPrimaryContainer,
          scheme.primaryContainer,
        ),
        'onSurface/page background': (scheme.onSurface, pageBackground),
        'onSurfaceVariant/page background': (
          scheme.onSurfaceVariant,
          pageBackground,
        ),
        'primary/page background': (scheme.primary, pageBackground),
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
