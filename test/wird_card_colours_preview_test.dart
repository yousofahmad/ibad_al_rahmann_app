import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:ibad_al_rahmann/core/theme/app_themes.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';

void main() {
  test('wird card is black/cream with gold edges, not gold background', () {
    final src = File(
      'lib/features/wird/ui/khatma_details_view.dart',
    ).readAsStringSync();
    final start = src.indexOf('GoldCard(\n                emphasized: true,');
    final end = src.indexOf('const SizedBox(height: 30)', start);
    final card = src.substring(start, end);
    expect(card, isNot(contains('Color(0xFFE9CE85), Color(0xFFB58B54)')));
    expect(src, contains('secondaryButtonFg = isDark'));
    expect(src, contains('MetallicGold.brightGold'));
    expect(src, contains('Color(0xFF5C3D00)'));
    expect(card, contains('color: secondaryButtonFg'));
    expect(card, contains('color: primaryButtonFg'));
  });

  testWidgets('wird card preview dark/light', (tester) async {
    await tester.runAsync(() async {
      for (final entry in {
        'Cairo': 'assets/fonts/Cairo-Bold.ttf',
        'MaterialIcons':
            '/home/hatch/flutter/bin/cache/artifacts/material_fonts/'
            'MaterialIcons-Regular.otf',
      }.entries) {
        final bytes = await File(entry.value).readAsBytes();
        final loader = FontLoader(entry.key)
          ..addFont(Future.value(ByteData.view(bytes.buffer)));
        await loader.load();
      }
    });
    tester.view.physicalSize = const Size(900, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Widget panel(bool dark) {
      final secondary = dark
          ? MetallicGold.brightGold
          : const Color(0xFF5C3D00);
      return Expanded(
        child: Theme(
          data: dark ? AppThemes.goldDark : AppThemes.goldLight,
          child: Material(
            color: dark ? Colors.black : Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                children: [
                  Text(
                    dark ? 'دارك' : 'لايت',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: dark ? MetallicGold.cream : Colors.black,
                    ),
                  ),
                  const SizedBox(height: 14),
                  GoldCard(
                    emphasized: true,
                    borderRadius: BorderRadius.circular(20),
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        Text(
                          'الختمة السنوية',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: dark
                                ? MetallicGold.cream
                                : const Color(0xFF201500),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            Expanded(
                              child: MetallicButton.icon(
                                icon: const Icon(
                                  Icons.menu_book,
                                  color: MetallicGold.onGold,
                                ),
                                label: const Text(
                                  'أكمل القراءة',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.bold,
                                    color: MetallicGold.onGold,
                                  ),
                                ),
                                onPressed: () {},
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: MetallicOutlinedButton.icon(
                                icon: Icon(Icons.check, color: secondary),
                                label: Text(
                                  'أتممت القراءة',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.bold,
                                    color: secondary,
                                  ),
                                ),
                                style: OutlinedButton.styleFrom(
                                  side: BorderSide(color: secondary, width: 2),
                                ),
                                onPressed: () {},
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: MetallicOutlinedButton.icon(
                                icon: Icon(Icons.share, color: secondary),
                                label: Text(
                                  'مشاركة الورد',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.bold,
                                    color: secondary,
                                  ),
                                ),
                                onPressed: () {},
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: MetallicOutlinedButton.icon(
                                icon: Icon(Icons.download, color: secondary),
                                label: Text(
                                  'حفظ صور الورد',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.bold,
                                    color: secondary,
                                  ),
                                ),
                                onPressed: () {},
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(392.72, 800.72),
        builder: (context, child) => MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(body: Row(children: [panel(true), panel(false)])),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/wird_card_colours_preview.png'),
    );
  });
}
