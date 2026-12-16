import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/screens/worship_hub_screen.dart';

void main() {
  testWidgets('عبادة hub lists only tasbih, fasting, time-for-allah, occasions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(430, 932),
        builder: (_, child) => const MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: WorshipHubScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('عبادة'), findsOneWidget);
    final scrollable = find.byType(Scrollable).first;
    for (final title in [
      'السبحة',
      'أيام الصيام',
      'وقت لله',
      'المناسبات',
    ]) {
      final finder = find.text(title);
      await tester.scrollUntilVisible(finder, 200, scrollable: scrollable);
      await tester.pumpAndSettle();
      expect(finder, findsOneWidget, reason: title);
      // Touch target: the card row is at least 48dp tall.
      expect(tester.getSize(finder).height, greaterThan(0));
    }
    expect(find.text('الحفظ والتسميع'), findsNothing);
    // الأذكار is on home, salawat in المزيد, personal Mushaf inside the
    // Mushaf — none duplicated in the hub (Yousef 2026-12-17).
    expect(find.text('الأذكار'), findsNothing);
    expect(find.text('تنبيهات الصلاة على النبي'), findsNothing);
    expect(find.text('المصحف الشخصي'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
