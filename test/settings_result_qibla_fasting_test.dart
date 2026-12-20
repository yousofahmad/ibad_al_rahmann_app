import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/screens/fasting_days_screen.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';
import 'package:ibad_al_rahmann/services/fasting_logic.dart';

String read(String path) => File(path).readAsStringSync();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await CacheHelper.init();
    await AppLogger.init();
    await initializeDateFormatting('ar');
  });

  test('settings cards: tiles transparent so GoldCard glow shows', () {
    final settings = read('lib/screens/settings_screen.dart');
    final themes = read('lib/core/theme/app_themes.dart');
    expect(settings, contains('tileColor: Colors.transparent'));
    expect(themes, isNot(contains('tileColor: Colors.black')));
    expect(themes, contains('tileColor: Colors.transparent'));
  });

  test('prayer result cards: metallic frame + inner glow', () {
    final src = read('lib/screens/prayer_taqwim_screen.dart');
    expect(src, contains('GoldInnerGlow'));
    expect(src, contains('0xFFFCF6BA'));
    expect(src, contains('Result cards'));
  });

  test('qibla refresh probes a real sensor event before working', () {
    final src = read('lib/features/qiblah/qiblah_compass.dart');
    expect(src, contains('_probeSensor'));
    expect(src, contains('firstWhere((e) => e.heading != null)'));
    expect(src, contains('حساس البوصلة يعمل'));
    expect(src, contains('حساس البوصلة لا يستجيب'));
  });

  test('fasting logic: every month of a year yields days, no crash', () {
    for (var month = 1; month <= 12; month++) {
      final days = FastingLogic.getFastingDaysForMonth(month, 1448);
      expect(days, isNotEmpty, reason: 'month $month');
      for (final d in days) {
        expect(d.hijriDate.hMonth, month);
        expect(d.hijriDate.longMonthName, isNotEmpty);
      }
    }
  });

  testWidgets('fasting screen: flipping months does not white-screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(430, 932),
        builder: (_, _) => const MaterialApp(home: FastingDaysScreen()),
      ),
    );
    await tester.pump();
    expect(find.text('أيام الصيام'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Next month, then previous month twice (non-current months).
    await tester.tap(find.byIcon(Icons.arrow_back_ios).last);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('أيام الصيام'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_forward_ios).last);
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_forward_ios).last);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('أيام الصيام'), findsOneWidget);
  });
}
