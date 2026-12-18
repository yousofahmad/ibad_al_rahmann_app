import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:ibad_al_rahmann/core/theme/app_themes.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_bottom_nav.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/core/widgets/press_animation.dart';
import 'package:ibad_al_rahmann/core/widgets/salati_status_button.dart';

double _scaleOf(WidgetTester tester) {
  final transform = tester.widget<Transform>(
    find.descendant(
      of: find.byType(PressAnimation),
      matching: find.byType(Transform),
    ),
  );
  return transform.transform.storage[0];
}

void main() {
  testWidgets('press scales down clearly and springs back', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: MetallicButton(
              onPressed: () => taps++,
              child: const Text('اضغط'),
            ),
          ),
        ),
      ),
    );
    expect(_scaleOf(tester), 1);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(MetallicButton)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    // Clearly visible press depth, not subtle-to-invisible.
    expect(_scaleOf(tester), lessThan(0.965));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(taps, 1);
    expect(_scaleOf(tester), closeTo(1, 0.001));
  });

  testWidgets('reduce motion disables scale animation', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: Center(
              child: PressAnimation(
                child: SizedBox(width: 120, height: 52, child: Text('x')),
              ),
            ),
          ),
        ),
      ),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(PressAnimation)),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(_scaleOf(tester), 1);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('shared buttons carry no dotted ripple', (tester) async {
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(392.72, 800.72),
        builder: (context, _) => MaterialApp(
          theme: AppThemes.goldDark,
          home: Scaffold(
            body: Column(
              children: [
                MetallicButton(onPressed: () {}, child: const Text('أ')),
                MetallicOutlinedButton(
                  onPressed: () {},
                  child: const Text('ب'),
                ),
                SalatiStatusButton(
                  status: SalatiStatus.onTime,
                  label: 'في وقتها',
                  onPressed: () {},
                ),
                GoldCard(onTap: () {}, child: const Text('كارت')),
              ],
            ),
          ),
        ),
      ),
    );
    for (final ink in tester.widgetList<InkWell>(find.byType(InkWell))) {
      expect(ink.splashColor, Colors.transparent);
      expect(ink.highlightColor, Colors.transparent);
    }
    expect(find.byType(PressAnimation), findsNWidgets(4));
  });

  testWidgets('themes use the sheen splash factory, never the ripple', (
    tester,
  ) async {
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(392.72, 800.72),
        builder: (context, _) => const MaterialApp(home: SizedBox()),
      ),
    );
    expect(AppThemes.goldDark.splashFactory, isA<SheenSplashFactory>());
    expect(AppThemes.goldLight.splashFactory, isA<SheenSplashFactory>());
    expect(AppThemes.darkBlue.splashFactory, isA<SheenSplashFactory>());
    expect(AppThemes.mushafBlue.splashFactory, isA<SheenSplashFactory>());
  });

  testWidgets(
    'bottom nav: all-gold bar, black pill selected, six items, taps',
    (tester) async {
      var tapped = -1;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            bottomNavigationBar: GoldBottomNav(
              currentIndex: 2,
              onTap: (i) => tapped = i,
              items: const [
                GoldBottomNavItem(icon: Icon(Icons.home), label: 'الرئيسية'),
                GoldBottomNavItem(icon: Icon(Icons.schedule), label: 'مواقيت'),
                GoldBottomNavItem(
                  icon: Icon(Icons.book),
                  label: 'الورد اليومي',
                ),
                GoldBottomNavItem(icon: Icon(Icons.explore), label: 'القبلة'),
                GoldBottomNavItem(icon: Icon(Icons.nightlight), label: 'رمضان'),
                GoldBottomNavItem(
                  icon: Icon(Icons.more_horiz),
                  label: 'المزيد',
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.byType(PressAnimation), findsNWidgets(6));
      final selected = tester.widget<Text>(find.text('الورد اليومي'));
      expect(selected.style!.color, GoldBottomNav.selectedLabelColor);
      expect(selected.style!.fontWeight, FontWeight.bold);
      final unselected = tester.widget<Text>(find.text('الرئيسية'));
      expect(unselected.style!.color, GoldBottomNav.unselectedColor);
      expect(GoldBottomNav.selectedPill, const Color(0xFF0A0703));
      expect(find.byType(AnimatedPositioned), findsOneWidget);
      // Fully rounded floating ends (Yousef: «أطرافه مدورة مش حادة»):
      // radius = half the bar height on every corner, side margins so
      // the page background shows at the corners.
      final bar = tester.widget<Container>(
        find.descendant(
          of: find.byType(GoldBottomNav),
          matching: find.byType(Container),
        ).first,
      );
      final decoration = bar.decoration! as BoxDecoration;
      expect(
        decoration.borderRadius,
        BorderRadius.circular(GoldBottomNav.cornerRadius),
      );
      expect(GoldBottomNav.cornerRadius, 32);
      final outerPadding = tester.widget<Padding>(
        find.descendant(
          of: find.byType(GoldBottomNav),
          matching: find.byType(Padding),
        ).first,
      );
      expect(outerPadding.padding, const EdgeInsets.fromLTRB(12, 0, 12, 10));
      await tester.tap(find.text('القبلة'));
      expect(tapped, 3);
    },
  );
}
