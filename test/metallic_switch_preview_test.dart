import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/theme/app_themes.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_switch.dart';

void main() {
  testWidgets('metallic switch preview on/off dark/light', (tester) async {
    await tester.runAsync(() async {
      final bytes = await File('assets/fonts/Cairo-Bold.ttf').readAsBytes();
      final loader = FontLoader('Cairo')
        ..addFont(Future.value(ByteData.view(bytes.buffer)));
      await loader.load();
      final icons = await File(
        '/home/hatch/flutter/bin/cache/artifacts/material_fonts/'
        'MaterialIcons-Regular.otf',
      ).readAsBytes();
      final iconLoader = FontLoader('MaterialIcons')
        ..addFont(Future.value(ByteData.view(icons.buffer)));
      await iconLoader.load();
    });
    tester.view.physicalSize = const Size(760, 620);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    Widget panel(ThemeData theme, String title, Color bg, Color fg) {
      return Expanded(
        child: Theme(
          data: theme,
          child: Material(
            color: bg,
            child: Container(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: fg,
                    ),
                  ),
                  const SizedBox(height: 28),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'مفعّل',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: fg,
                        ),
                      ),
                      const SizedBox(width: 16),
                      MetallicSwitch(value: true, onChanged: (_) {}),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'مقفول',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: fg,
                        ),
                      ),
                      const SizedBox(width: 16),
                      MetallicSwitch(value: false, onChanged: (_) {}),
                    ],
                  ),
                  const SizedBox(height: 18),
                  MetallicSwitchListTile(
                    value: true,
                    onChanged: (_) {},
                    title: Text(
                      'صف مفعّل',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        color: fg,
                      ),
                    ),
                  ),
                  MetallicSwitchListTile(
                    value: false,
                    onChanged: (_) {},
                    title: Text(
                      'صف مقفول',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        color: fg,
                      ),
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
          home: Scaffold(
            body: Row(
              children: [
                panel(
                  AppThemes.goldDark,
                  'دارك',
                  Colors.black,
                  const Color(0xFFFFF6E3),
                ),
                panel(
                  AppThemes.goldLight,
                  'لايت',
                  const Color(0xFFFFF9EC),
                  const Color(0xFF201500),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/metallic_switch_preview.png'),
    );
  });
}
