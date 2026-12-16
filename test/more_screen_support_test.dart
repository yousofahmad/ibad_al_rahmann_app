import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/screens/more_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpMoreScreen(WidgetTester tester) async {
  tester.view.physicalSize = const Size(430, 932);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({'enable_native_logging': true});
  await CacheHelper.init();
  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(430, 932),
      builder: (_, child) => const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: MoreScreen(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('يعرض أدوات والإعدادات والدعم وعن التطبيق منفصلة دون عبادة', (
    tester,
  ) async {
    await _pumpMoreScreen(tester);

    final scrollable = find.byType(Scrollable).first;
    for (final title in [
      'أدوات',
      'المنبه',
      'منشئ فيديو القرآن',
      'بطاقات المشاركة',
      'الدعم',
      'الدعم والمساعدة',
    ]) {
      final finder = find.text(title);
      await tester.scrollUntilVisible(finder, 250, scrollable: scrollable);
      await tester.pumpAndSettle();
      expect(finder, findsOneWidget);
    }

    // دليل المميزات is the FIRST item in المزيد, above أدوات.
    await tester.scrollUntilVisible(find.text('دليل مميزات التطبيق'), -250,
        scrollable: scrollable);
    await tester.pumpAndSettle();
    expect(find.text('دليل مميزات التطبيق'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('دليل مميزات التطبيق')).dy,
      lessThan(tester.getTopLeft(find.text('أدوات')).dy),
    );
    // تنبيهات الصلاة على النبي lives in المزيد (moved from عبادة hub).
    await tester.scrollUntilVisible(
        find.text('تنبيهات الصلاة على النبي'), 250,
        scrollable: scrollable);
    await tester.pumpAndSettle();
    expect(find.text('تنبيهات الصلاة على النبي'), findsOneWidget);
    // Support controls are gathered behind the entry, not spread inline.
    expect(find.text('تفعيل سجل الإشعارات'), findsNothing);

    await tester.tap(find.text('الدعم والمساعدة'));
    await tester.pumpAndSettle();
    for (final title in [
      'الإبلاغ عن مشكلة ومشاركة السجل',
      'سجل الإشعارات',
      'تشخيص دقة أوقات الصلاة',
    ]) {
      expect(find.text(title), findsOneWidget, reason: title);
    }

    // Log controls live in their own gathered screen.
    await tester.tap(find.text('سجل الإشعارات'));
    await tester.pumpAndSettle();
    expect(find.text('تفعيل سجل الإشعارات'), findsOneWidget);
    expect(find.text('عرض سجل الإشعارات'), findsOneWidget);
    expect(find.text('تنظيف السجل'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('مشاركة سجل التطبيق'), findsNothing);
    expect(find.text('المساعدة والدعم'), findsNothing);
    // Worship entries moved to the home عبادة hub.
    for (final moved in [
      'المصحف الشخصي',
      'أيام الصيام',
      'وقت لله',
      'المناسبات',
    ]) {
      expect(find.text(moved), findsNothing, reason: moved);
    }
    expect(tester.takeException(), isNull);
  });
}
