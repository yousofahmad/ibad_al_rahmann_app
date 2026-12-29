import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:ibad_al_rahmann/core/theme/app_themes.dart';
import 'package:ibad_al_rahmann/core/theme/app_tokens.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_bottom_nav.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_dropdown_button.dart';
import 'package:ibad_al_rahmann/core/widgets/system_navigation_inset.dart';

void main() {
  testWidgets('initialise ScreenUtil for theme access', (tester) async {
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(392.72, 800.72),
        builder: (context, child) => const SizedBox.shrink(),
      ),
    );
  });

  testWidgets('3-button viewPadding lifts bottom bar and body', (tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding.zero;
    tester.view.viewPadding = const FakeViewPadding(bottom: 48);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppThemes.goldDark,
        builder: (context, child) =>
            SystemNavigationInset(child: child ?? const SizedBox.shrink()),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: const Align(
              alignment: Alignment.bottomCenter,
              child: SizedBox(key: ValueKey('body-bottom'), height: 20),
            ),
            bottomNavigationBar: GoldBottomNav(
              currentIndex: 0,
              onTap: (_) {},
              items: const [
                GoldBottomNavItem(icon: Icon(Icons.home), label: 'الرئيسية'),
                GoldBottomNavItem(icon: Icon(Icons.schedule), label: 'مواقيت'),
                GoldBottomNavItem(
                  icon: Icon(Icons.book),
                  label: 'الورد اليومي',
                ),
                GoldBottomNavItem(icon: Icon(Icons.explore), label: 'القبلة'),
                GoldBottomNavItem(
                  icon: Icon(Icons.nightlight_round),
                  label: 'رمضان',
                ),
                GoldBottomNavItem(
                  icon: Icon(Icons.more_horiz),
                  label: 'المزيد',
                ),
              ],
            ),
          ),
        ),
      ),
    );

    // GoldBottomNav keeps its own 10dp float above the reserved system
    // area; the body bottom is above the whole bottom-bar column.
    expect(tester.getRect(find.byType(GoldBottomNav)).bottom, 932 - 48);
    expect(
      tester.getRect(find.byKey(const ValueKey('body-bottom'))).bottom,
      lessThan(932 - 48),
    );
  });

  testWidgets('immersive Mushaf keeps full height, no reserved strip', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding.zero;
    tester.view.viewPadding = const FakeViewPadding(bottom: 48);
    addTearDown(tester.view.reset);
    addTearDown(() => SystemUiModeGate.immersive.value = false);
    SystemUiModeGate.immersive.value = true;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppThemes.goldDark,
        builder: (context, child) =>
            SystemNavigationInset(child: child ?? const SizedBox.shrink()),
        home: const Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(key: ValueKey('page-bottom'), height: 20),
          ),
        ),
      ),
    );
    expect(
      tester.getRect(find.byKey(const ValueKey('page-bottom'))).bottom,
      932,
    );

    // Leaving immersive (overlays shown) reserves the bar again.
    SystemUiModeGate.immersive.value = false;
    await tester.pump();
    expect(
      tester.getRect(find.byKey(const ValueKey('page-bottom'))).bottom,
      932 - 48,
    );
  });

  test('gesture inset is reserved and keyboard replaces nav inset', () {
    expect(
      SystemNavigationInset.bottomInset(
        const MediaQueryData(viewPadding: EdgeInsets.only(bottom: 24)),
      ),
      24,
    );
    expect(
      SystemNavigationInset.bottomInset(
        const MediaQueryData(
          viewPadding: EdgeInsets.only(bottom: 48),
          viewInsets: EdgeInsets.only(bottom: 300),
        ),
      ),
      0,
    );
  });

  testWidgets('gold dropdown opens framed sheet and returns selection', (
    tester,
  ) async {
    int? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppThemes.goldDark,
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: Center(
              child: GoldDropdownButton<int>(
                value: 1,
                isExpanded: true,
                items: const [
                  DropdownMenuItem(value: 1, child: Text('الأول')),
                  DropdownMenuItem(value: 2, child: Text('الثاني')),
                ],
                onChanged: (value) => picked = value,
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('الأول'));
    await tester.pumpAndSettle();
    expect(find.byType(GoldCard), findsWidgets);
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    await tester.tap(find.text('الثاني').last);
    await tester.pumpAndSettle();
    expect(picked, 2);
  });

  testWidgets('gold dropdown null filter item is a real selection', (
    tester,
  ) async {
    var picked = 'unset';
    await tester.pumpWidget(
      MaterialApp(
        theme: AppThemes.goldLight,
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: Center(
              child: GoldDropdownButton<String>(
                value: 'x',
                isExpanded: true,
                items: const [
                  DropdownMenuItem(value: null, child: Text('الكل')),
                  DropdownMenuItem(value: 'x', child: Text('واحد')),
                ],
                onChanged: (value) => picked = value ?? 'null-picked',
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('واحد'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الكل').last);
    await tester.pumpAndSettle();
    expect(picked, 'null-picked');
  });

  test('plain dropdowns and primary buttons stay out outside Mushaf', () {
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll('\\', '/');
      if (path.contains('lib/features/quran/') ||
          path.endsWith('isolated_wird_screen.dart') ||
          path.endsWith('gold_dropdown_button.dart')) {
        continue;
      }
      final source = entity.readAsStringSync();
      final plainOutlined =
          RegExp(r'(^|[^A-Za-z])OutlinedButton(\.icon)?\(').hasMatch(source) &&
          !path.endsWith('mistakes_list_screen.dart');
      if (RegExp(
            r'(^|[^A-Za-z])DropdownButton(FormField)?<',
          ).hasMatch(source) ||
          RegExp(
            r'\b(ElevatedButton|FilledButton)(\.icon)?\(',
          ).hasMatch(source) ||
          plainOutlined ||
          source.contains('dropdownColor:') ||
          source.contains(
            'backgroundColor: isDark ? AppTokens.black : AppTokens.white',
          ) ||
          (source.contains('SystemChrome.setEnabledSystemUIMode') &&
              !path.endsWith('system_navigation_inset.dart'))) {
        offenders.add(path);
      }
    }
    expect(offenders, isEmpty);
  });

  test('salawat footer uses GoldCard surface, not plain black or white', () {
    final source = File('lib/screens/more_screen.dart').readAsStringSync();
    final footer = source.substring(source.indexOf('salawat-dialog-footer'));
    expect(footer, contains('GoldCardStyle.innerGradient(isDark)'));
    expect(footer, isNot(contains('AppTokens.black : AppTokens.white')));
    expect(footer, contains('MetallicOutlinedButton'));
    expect(footer, contains('MetallicButton'));
  });

  test('menu themes use warm gold surfaces with gold frame', () {
    for (final theme in [AppThemes.goldLight, AppThemes.goldDark]) {
      expect(theme.popupMenuTheme.color, isNot(AppTokens.black));
      expect(theme.popupMenuTheme.color, isNot(AppTokens.white));
      expect(theme.canvasColor, isNot(AppTokens.black));
      expect(theme.canvasColor, isNot(AppTokens.white));
      final shape = theme.popupMenuTheme.shape! as RoundedRectangleBorder;
      expect(shape.side.width, 1.8);
    }
  });
}
