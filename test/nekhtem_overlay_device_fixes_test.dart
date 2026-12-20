import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Device-defect fixes for the «آية عند فتح الهاتف» overlay
/// (screenshot 2026-12-17): tiny logo calligraphy in a huge empty
/// ring, card stretched full-screen, detached tashkeel, and the
/// share icon overlapping the «جـ N» label.
void main() {
  group('unlock-ayah overlay device fixes', () {
    late String overlaySource;
    late String pubspec;

    setUpAll(() {
      overlaySource = File(
        'android/app/src/main/kotlin/app/ibad_al_rahmann/NekhtemOverlay.kt',
      ).readAsStringSync();
      pubspec = File('pubspec.yaml').readAsStringSync();
    });

    test('(a) logo clean centred, no circles/flourishes/pendant',
        () {
      // Not the full logo (it carries its own ring -> double ring,
      // tiny calligraphy).
      expect(overlaySource, contains('R.drawable.logo_calligraphy'));
      expect(overlaySource, isNot(contains('R.drawable.logo)')));
      final artwork = File(
        'android/app/src/main/res/drawable/logo_calligraphy.png',
      );
      expect(artwork.existsSync(), isTrue);
      expect(artwork.lengthSync(), greaterThan(0));
      // Yousef 2026-12-20: no two circles, no flying flourishes,
      // no ornament under the logo; empty lattice gap behind it.
      expect(overlaySource, isNot(contains('Side flourishes')));
      expect(overlaySource, isNot(contains('Pendant diamond')));
      expect(overlaySource, contains('no circles, no flourishes, no pendant'));
      expect(overlaySource, contains('logoGapHalf'));
      // Logo 88x36 centred on the frame top edge (26dp).
      expect(overlaySource, contains('dpToPx(dm, 88), dpToPx(dm, 36)'));
      expect(overlaySource, contains('topMargin = dpToPx(dm, 8)'));
      expect(overlaySource, contains('val frameTop = 26f * d'));
    });

    test('(b) card draws its own frame; tafsir panel above bottom row', () {
      // Regression 2026-12-19: a frame child measuring 0x0 is laid
      // out at 0x0 by FrameLayout, so frame/background never drew.
      expect(overlaySource, contains('class OrnateCardLayout'));
      expect(overlaySource, contains('setWillNotDraw(false)'));
      expect(overlaySource, isNot(contains('setMeasuredDimension(0, 0)')));
      // Tafsir panel is added before the bottom buttons row.
      final tafsirAdd = overlaySource.indexOf('mainContent.addView(tafsirScroll)');
      final bottomAdd = overlaySource.indexOf('mainContent.addView(\n                    bottomRow,');
      expect(tafsirAdd, greaterThanOrEqualTo(0));
      expect(bottomAdd, greaterThan(tafsirAdd));
      // Ayah auto-fit: sane base, shrink loop with 18sp floor.
      expect(overlaySource, contains('ayahText.length <= 90 -> 27f'));
      expect(overlaySource, contains('while (ayahTextSizeSp > 18f'));
      // Window still wrap-content height, centred vertically.
      expect(
        overlaySource,
        contains('WindowManager.LayoutParams.WRAP_CONTENT'),
      );
      expect(overlaySource, contains('gravity = Gravity.CENTER'));
    });

    test('(c) ayah uses bundled AmiriQuran from Flutter assets', () {
      // The font is declared as a Flutter asset, so it ships in the
      // APK under flutter_assets/ at this exact path.
      expect(pubspec, contains('assets/fonts/AmiriQuran-Regular.ttf'));
      expect(
        File('assets/fonts/AmiriQuran-Regular.ttf').existsSync(),
        isTrue,
      );
      expect(
        overlaySource,
        contains(
          'Typeface.createFromAsset(',
        ),
      );
      expect(
        overlaySource,
        contains('"flutter_assets/assets/fonts/AmiriQuran-Regular.ttf"'),
      );
      // Applied to the ayah view and to its height measurement.
      expect(overlaySource, contains('typeface = ayahFont'));
      expect(overlaySource, contains('dm, ayahFont,'));
      expect(overlaySource, contains('setLineSpacing(0f, 1.45f)'));
      // Failure falls back to the system font, never crashes.
      expect(overlaySource, contains('ayahTypefaceLoadFailed'));
      expect(overlaySource, contains('return Typeface.DEFAULT'));
    });

    test('(d) bottom row: share beside label, arrows physical, bidi safe',
        () {
      // LinearLayout row: next (left), weighted centre, prev (right).
      expect(overlaySource, contains('val centreGroup = LinearLayout'));
      expect(
        overlaySource,
        contains('LinearLayout.LayoutParams(0, '
            'LinearLayout.LayoutParams.WRAP_CONTENT, 1f)'),
      );
      final nextAdd = overlaySource.indexOf('bottomRow.addView(nextBtn');
      final centreAdd = overlaySource.indexOf('centreGroup,');
      final prevAdd = overlaySource.indexOf('bottomRow.addView(prevBtn');
      expect(nextAdd, greaterThanOrEqualTo(0));
      expect(centreAdd, greaterThan(nextAdd));
      expect(prevAdd, greaterThan(centreAdd));
      // Share sits inside the centre group, beside the label — no
      // fixed FrameLayout offset that can overlap it.
      final shareAdd = overlaySource.indexOf('addView(shareBtn');
      final labelAdd = overlaySource.indexOf('referenceView,', shareAdd);
      expect(shareAdd, greaterThanOrEqualTo(0));
      expect(labelAdd, greaterThan(shareAdd));
      expect(
        overlaySource,
        isNot(contains('bottomRow.addView(shareBtn, FrameLayout')),
      );
      // Label parts isolated + RTL paragraph direction.
      expect(overlaySource, contains(r'\u2067(سورة $surahName'));
      expect(overlaySource, contains('textDirection = View.TEXT_DIRECTION_RTL'));
      // Arrow semantics unchanged: right = prev, left = next.
      expect(
        overlaySource,
        contains('prevBtn.setOnClickListener { navigate(context, ref, -1) }'),
      );
      expect(
        overlaySource,
        contains('nextBtn.setOnClickListener { navigate(context, ref, +1) }'),
      );
    });
  });
}
