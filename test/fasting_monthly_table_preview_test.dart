import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hijri/hijri_calendar.dart';
import 'package:ibad_al_rahmann/models/fasting_day.dart';
import 'package:ibad_al_rahmann/screens/fasting_days_screen.dart';
import 'package:intl/date_symbol_data_local.dart';

/// Renders the monthly fasting-table share design to a golden PNG so
/// the preview image can be shown to Yousef exactly as exported.
void main() {
  testWidgets('monthly fasting table preview', (tester) async {
    await initializeDateFormatting('ar');
    // Load the app fonts so the preview renders real Arabic, not tofu.
    await tester.runAsync(() async {
      for (final (family, path) in [
        ('Cairo', 'assets/fonts/Cairo-Bold.ttf'),
        ('NotoNastaliqUrdu', 'assets/fonts/NotoNastaliqUrdu-Regular.ttf'),
        ('AmiriQuran', 'assets/fonts/AmiriQuran-Regular.ttf'),
        ('ExpoArabic', 'assets/fonts/ExpoArabic-Bold.ttf'),
      ]) {
        final bytes = await File(path).readAsBytes();
        final loader = FontLoader(family)
          ..addFont(Future.value(ByteData.view(bytes.buffer)));
        await loader.load();
      }
    });
    HijriCalendar.setLocal('ar');
    FastingDay day(int hijriDay, DateTime date, String title) => FastingDay(
      title: title,
      date: date,
      hijriDate: HijriCalendar.fromDate(date)..hDate(1447, 7, hijriDay),
      type: FastingType.monday,
    );
    final days = [
      day(3, DateTime(2026, 12, 21), 'صيام الإثنين'),
      day(6, DateTime(2026, 12, 24), 'صيام الخميس'),
      day(10, DateTime(2026, 12, 28), 'صيام الإثنين'),
      day(13, DateTime(2026, 12, 31), 'الأيام البيض'),
      day(14, DateTime(2027, 1, 1), 'الأيام البيض'),
      day(15, DateTime(2027, 1, 2), 'الأيام البيض'),
      day(17, DateTime(2027, 1, 4), 'صيام الإثنين'),
      day(20, DateTime(2027, 1, 7), 'صيام الخميس'),
    ];
    tester.view.physicalSize = const Size(1080, 2150);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          backgroundColor: const Color(0xFF000000),
          body: Center(
            child: FastingShareDesign(
              selectedDays: days,
              hijriMonthName: 'رجب',
              primaryColor: const Color(0xFFE9CE85),
              backgroundColor: const Color(0xFF000000),
              isTableLayout: true,
              isStoryMode: false,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await expectLater(
      find.byType(FastingShareDesign),
      matchesGoldenFile('goldens/fasting_monthly_table.png'),
    );
  });
}
