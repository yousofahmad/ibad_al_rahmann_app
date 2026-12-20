import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';

/// Rule 65: text/icon visibility in light AND dark, whole app.
/// Bright gold #E9CE85 is ~1.5:1 on light surfaces; foreground colours
/// must be paired by mode and measured.
double _contrast(Color a, Color b) {
  double lum(Color c) {
    double f(double v) => v <= 0.03928
        ? v / 12.92
        : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b);
  }

  final la = lum(a);
  final lb = lum(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  const lightSurfaces = [
    Color(0xFFF8F9FA), // light scaffold
    Color(0xFFFFFFFF), // white card/dialog
    Color(0xFFFFF6E3), // cream card bottom
  ];
  const darkSurfaces = [
    Color(0xFF000000), // pure black scaffold
    Color(0xFF33240E), // GoldCard inner top
    Color(0xFF171006), // dialog / card inner
  ];

  Future<List<Color>> pairs(WidgetTester tester, Brightness b) async {
    late List<Color> ext;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.rtl,
        child: Theme(
          data: b == Brightness.dark ? ThemeData.dark() : ThemeData.light(),
          child: Builder(
            builder: (context) {
              ext = [
                context.goldText,
                context.mutedText,
                context.redText,
                context.greenText,
                context.orangeText,
              ];
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    return ext;
  }

  testWidgets('central colour pairs pass 4.5:1 in both modes', (tester) async {
    final light = await pairs(tester, Brightness.light);
    for (final fg in light) {
      for (final bg in lightSurfaces) {
        expect(
          _contrast(fg, bg),
          greaterThanOrEqualTo(4.5),
          reason: '$fg on light $bg',
        );
      }
    }
    final dark = await pairs(tester, Brightness.dark);
    for (final fg in dark) {
      for (final bg in darkSurfaces) {
        expect(
          _contrast(fg, bg),
          greaterThanOrEqualTo(4.5),
          reason: '$fg on dark $bg',
        );
      }
    }
    // The trap itself: bright gold must never be the light foreground.
    expect(light.first, isNot(const Color(0xFFE9CE85)));
    expect(_contrast(const Color(0xFFE9CE85), Colors.white), lessThan(2.0));
  });

  test(
    'no unconditional bright-gold foreground outside fixed-dark surfaces',
    () {
      // Files whose bright-gold foreground sits on a surface that is dark
      // in both modes (azkar reader, fasting tracker black scaffold,
      // warm-black player pill, dark badge) or is a border/frame.
      const allowlist = {
        'lib/core/theme/app_themes.dart',
        'lib/features/quran_audio/ui/widgets/quran_screen_bottom_sheet.dart',
      'lib/features/share_cards/ui/share_cards_screen.dart',
        'lib/features/wird/ui/khatma_stats_screen.dart',
        'lib/screens/azkar_page.dart',
        'lib/screens/fasting_days_screen.dart',
        'lib/screens/fasting_tracker_screen.dart',
        'lib/screens/hisn_muslim_screen.dart',
        'lib/screens/nawawi_screen.dart',
        'lib/screens/tasbeeh_screen.dart',
      };
      final pattern = RegExp(
        r'(?<!BorderSide\()\bcolor: (const )?Color\(0xFFE9CE85\),',
      );
      final offenders = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final path = entity.path.replaceAll('\\', '/');
        if (allowlist.contains(path)) continue;
        final lines = entity.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          if (!pattern.hasMatch(lines[i])) continue;
          // A dark-branch ternary (`dark ? bright : deep`) is paired.
          final window = lines.sublist(math.max(0, i - 2), i + 1).join(' ');
          if (window.contains('?') && window.contains('Brightness.dark')) {
            continue;
          }
          if (lines[i].contains('BorderSide') || lines[i].contains('Divider')) {
            continue;
          }
          offenders.add('$path:${i + 1}');
        }
      }
      expect(offenders, isEmpty, reason: offenders.join('\n'));
    },
  );
}
