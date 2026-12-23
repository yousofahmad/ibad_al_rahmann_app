import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_switch.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/theme/theme_manager/theme_cubit.dart';
import 'package:ibad_al_rahmann/screens/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpSettings(
  WidgetTester tester, {
  Size size = const Size(430, 932),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({
    'persistent_notification_enabled': true,
    'auto_sync_drive': false,
  });
  await CacheHelper.init();
  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(430, 932),
      builder: (_, child) => BlocProvider(
        create: (_) => ThemeCubit(),
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
            child: const Directionality(
              textDirection: TextDirection.rtl,
              child: SettingsScreen(),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

Future<void> _openTile(WidgetTester tester, String title) async {
  final finder = find.text(title);
  await tester.scrollUntilVisible(
    finder,
    250,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('الإعدادات خانات مجمعة قصيرة بدل كل شيء مفرود', (tester) async {
    await _pumpSettings(tester);

    for (final title in [
      'التاريخ الهجري',
      'المظهر والخطوط',
      'طريقة الحساب والمذهب',
      'التنبيهات والأذان',
      'إعدادات متقدمة للتنبيهات',
      'النسخ الاحتياطي والمزامنة',
      'تواصل معنا',
    ]) {
      final finder = find.text(title);
      await tester.scrollUntilVisible(
        finder,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(finder, findsOneWidget, reason: title);
    }

    // Spread-out controls are NOT inline on the main list anymore.
    expect(find.text('تحقق من النسخة'), findsNothing);
    expect(find.text('المزامنة التلقائية يومياً'), findsNothing);
    expect(find.text('إظهار آية عند فتح القفل'), findsNothing);
    // Removed from Settings entirely (2026-12-16) — lives in الورد only.
    expect(find.textContaining('نختم'), findsNothing);
    expect(find.text('آية عند فتح القفل'), findsNothing);
    // دليل المميزات moved out of Settings (first item in المزيد).
    expect(find.text('دليل مميزات التطبيق'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('خانة النسخ الاحتياطي تفتح عناصر المزامنة كلها', (tester) async {
    await _pumpSettings(tester);
    await _openTile(tester, 'النسخ الاحتياطي والمزامنة');

    for (final title in [
      'تصدير البيانات',
      'استيراد البيانات',
      'نسخ احتياطي إلى جوجل درايف',
      'استعادة من جوجل درايف',
      'تحقق من النسخة',
      'المزامنة التلقائية يومياً',
      'تشخيص المزامنة',
    ]) {
      final finder = find.text(title);
      await tester.scrollUntilVisible(
        finder,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(finder, findsOneWidget, reason: title);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('خانة التنبيهات تفتح عناصرها ومفاتيحها تعمل', (tester) async {
    await _pumpSettings(tester);
    await _openTile(tester, 'التنبيهات والأذان');

    expect(find.text('إمالة الهاتف للصمت'), findsOneWidget);
    expect(find.text('الإشعار الثابت'), findsOneWidget);
    expect(find.text('صوت الأذان'), findsOneWidget);
    expect(find.text('إشعارات الصلوات والأذان'), findsOneWidget);

    // Flip-to-mute switch still writes its pref from the sub-screen.
    final flipTile = find.ancestor(
      of: find.text('إمالة الهاتف للصمت'),
      matching: find.byType(ListTile),
    );
    await tester.tap(
      find.descendant(of: flipTile, matching: find.byType(MetallicSwitch)),
    );
    await tester.pumpAndSettle();
    expect(CacheHelper.prefs.getBool('flip_to_mute'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('لا فيض عند 320 وتكبير نص ×2', (tester) async {
    await _pumpSettings(tester, size: const Size(320, 640), textScale: 2);
    expect(tester.takeException(), isNull);

    await _openTile(tester, 'النسخ الاحتياطي والمزامنة');
    expect(tester.takeException(), isNull);
  });
}
