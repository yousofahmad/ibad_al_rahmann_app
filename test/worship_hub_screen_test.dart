import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/design/widgets/app_image_card.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/theme/app_images.dart';
import 'package:ibad_al_rahmann/screens/fasting_days_screen.dart';
import 'package:ibad_al_rahmann/screens/more_screen.dart'
    show SalawatReminderDialog;
import 'package:ibad_al_rahmann/screens/muslim_azkar_screen.dart';
import 'package:ibad_al_rahmann/screens/occasions_screen.dart';
import 'package:ibad_al_rahmann/screens/tasbeeh_screen.dart';
import 'package:ibad_al_rahmann/screens/time_for_allah_screen.dart';
import 'package:ibad_al_rahmann/screens/worship_hub_screen.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _app({double textScale = 1, Brightness brightness = Brightness.dark}) {
  return ScreenUtilInit(
    designSize: const Size(430, 932),
    builder: (_, child) => MaterialApp(
      theme: ThemeData(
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
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: Directionality(textDirection: TextDirection.rtl, child: child!),
      ),
      home: const WorshipHubScreen(),
    ),
  );
}

void _setView(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initializeDateFormatting('ar', null);
    // Real app fonts: the default test font is far wider than Cairo and
    // makes destination screens overflow for reasons unrelated to this
    // grid.
    final cairo = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Medium.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    final expo = FontLoader('ExpoArabic')
      ..addFont(rootBundle.load('assets/fonts/ExpoArabic-Book.ttf'))
      ..addFont(rootBundle.load('assets/fonts/ExpoArabic-Bold.ttf'));
    await Future.wait([cairo.load(), expo.load()]);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await CacheHelper.init();
  });

  testWidgets('عبادة is a six-tile image grid without personal mushaf', (
    tester,
  ) async {
    _setView(tester, const Size(430, 932));
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.text('عبادة'), findsOneWidget);
    expect(find.byType(GridView), findsOneWidget);
    final grid = tester.widget<GridView>(find.byType(GridView));
    final delegate =
        grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
    expect(delegate.crossAxisCount, 2);

    const expectedImages = <String, String>{
      'الأذكار': AppImages.goldHubAzkar,
      'السبحة': AppImages.existingTasbih,
      'أيام الصيام': AppImages.goldHubFasting,
      'وقت لله': AppImages.goldHubTimeForAllah,
      'المناسبات': AppImages.goldHubOccasions,
      'تنبيهات الصلاة على النبي': AppImages.goldHubSalawat,
    };
    expect(find.byType(AppImageCard), findsNWidgets(6));
    for (final entry in expectedImages.entries) {
      final cardFinder = find.byKey(ValueKey('worship-${entry.key}'));
      await tester.scrollUntilVisible(cardFinder, 200);
      await tester.pumpAndSettle();
      final card = tester.widget<AppImageCard>(cardFinder);
      expect(card.imagePath, entry.value, reason: entry.key);
      expect(tester.getSize(cardFinder).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(cardFinder).height, greaterThanOrEqualTo(48));
    }
    expect(find.text('المصحف الشخصي'), findsNothing);
    expect(find.text('الحفظ والتسميع'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('every عبادة tile navigates to its unchanged destination', (
    tester,
  ) async {
    _setView(tester, const Size(430, 932));
    final destinations = <String, Finder>{
      'الأذكار': find.byType(MuslimAzkarScreen),
      'السبحة': find.byType(TasbeehScreen),
      'أيام الصيام': find.byType(FastingDaysScreen),
      'وقت لله': find.byType(TimeForAllahScreen),
      'المناسبات': find.byType(OccasionsScreen),
      'تنبيهات الصلاة على النبي': find.byType(SalawatReminderDialog),
    };

    for (final entry in destinations.entries) {
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();
      final card = find.byKey(ValueKey('worship-${entry.key}'));
      await tester.scrollUntilVisible(card, 200);
      await tester.pumpAndSettle();
      await tester.tap(card);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(entry.value, findsOneWidget, reason: entry.key);
      expect(tester.takeException(), isNull, reason: entry.key);
      // Dispose destination timers/players before the next fresh app.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
  });

  testWidgets('عبادة grid survives 320dp at 2x text scale', (tester) async {
    _setView(tester, const Size(320, 640));
    await tester.pumpWidget(_app(textScale: 2));
    await tester.pumpAndSettle();
    expect(find.byType(AppImageCard), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  test('personal mushaf entry remains inside the mushaf surfaces', () {
    final actionBar = File(
      'lib/features/quran/ui/widgets/menus/single_tap_menu.dart',
    ).readAsStringSync();
    final minMobile = File(
      'lib/features/quran/ui/layouts/mobile_min_quran_bottom_section.dart',
    ).readAsStringSync();
    final minTablet = File(
      'lib/features/quran/ui/layouts/tablet_min_quran_bottom_section.dart',
    ).readAsStringSync();

    expect(actionBar, contains("label: 'المصحف الشخصي'"));
    expect(actionBar, contains('MushafModesScreen'));
    expect(minMobile, contains('المصحف الشخصي — تعليم الأخطاء'));
    expect(minMobile, contains('MushafModesScreen'));
    expect(minTablet, contains('المصحف الشخصي — تعليم الأخطاء'));
    expect(minTablet, contains('MushafModesScreen'));
  });
}
