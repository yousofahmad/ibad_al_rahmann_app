import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_bottom_nav.dart';
import 'package:ibad_al_rahmann/screens/widgets/prayer_ring_widget.dart';

void main() {
  testWidgets('bottom nav labels fully visible at narrow width', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            bottomNavigationBar: GoldBottomNav(
              currentIndex: 0,
              onTap: (_) {},
              items: const [
                GoldBottomNavItem(icon: Icon(Icons.home), label: 'الرئيسية'),
                GoldBottomNavItem(icon: Icon(Icons.schedule), label: 'مواقيت'),
                GoldBottomNavItem(
                  icon: Icon(Icons.menu_book),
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
      ),
    );
    for (final label in [
      'الرئيسية',
      'مواقيت',
      'الورد اليومي',
      'القبلة',
      'رمضان',
      'المزيد',
    ]) {
      expect(find.text(label), findsOneWidget);
      final text = t.widget<Text>(find.text(label));
      expect(text.overflow, isNot(TextOverflow.ellipsis));
    }
    expect(find.byType(FittedBox), findsNWidgets(6));

    // The two longest labels must sit inside the selection pill with a
    // clear margin, not spill into its curved corners.
    for (final selected in [0, 2]) {
      await t.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              bottomNavigationBar: GoldBottomNav(
                currentIndex: selected,
                onTap: (_) {},
                items: const [
                  GoldBottomNavItem(icon: Icon(Icons.home), label: 'الرئيسية'),
                  GoldBottomNavItem(
                    icon: Icon(Icons.schedule),
                    label: 'مواقيت',
                  ),
                  GoldBottomNavItem(
                    icon: Icon(Icons.menu_book),
                    label: 'الورد اليومي',
                  ),
                  GoldBottomNavItem(icon: Icon(Icons.explore), label: 'القبلة'),
                  GoldBottomNavItem(
                    icon: Icon(Icons.nightlight),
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
      await t.pumpAndSettle();
      final pill = t.getRect(
        find.byKey(const ValueKey('gold-bottom-nav-pill')),
      );
      final label = selected == 0 ? 'الرئيسية' : 'الورد اليومي';
      final textRect = t.getRect(find.text(label));
      expect(textRect.left, greaterThan(pill.left + 4), reason: label);
      expect(textRect.right, lessThan(pill.right - 4), reason: label);
    }
  });

  test('ring uses metallic stops, home azkar fortress, tan gone', () {
    expect(PrayerRingWidget.metallicStops, contains(const Color(0xFFFCF6BA)));
    final home = File('lib/screens/home_screen.dart').readAsStringSync();
    expect(home, contains('AppImages.goldHubAzkar'));
    expect(home, isNot(contains('sectionsAzkar')));
    // Flat tan eliminated outside exempt surfaces.
    final exempt = {
      'lib/screens/azkar_page.dart',
      'lib/screens/prayer_focus_screen.dart',
    };
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      if (exempt.contains(f.path) || f.path.startsWith('lib/features/quran/')) {
        continue;
      }
      expect(
        f.readAsStringSync(),
        isNot(contains('0xFFD0A871')),
        reason: f.path,
      );
    }
  });
}
