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

    test('(a) circular ring around logo in semicircular notch, empty behind', () {
      // Not the full logo (it carries its own ring -> double ring,
      // tiny calligraphy).
      expect(overlaySource, contains('R.drawable.logo_calligraphy'));
      expect(overlaySource, isNot(contains('R.drawable.logo)')));
      final artwork = File(
        'android/app/src/main/res/drawable/logo_calligraphy.png',
      );
      expect(artwork.existsSync(), isTrue);
      expect(artwork.lengthSync(), greaterThan(0));
      // Yousef 2026-12-20/21: no flying flourishes or shapes; the
      // frame ornament curves in a SEMICIRCLE under the logo and a
      // circular gold frame ring around the logo itself sits
      // inside it, tangent to (connected with) the semicircle,
      // empty behind the logo.
      expect(overlaySource, isNot(contains('Side flourishes')));
      expect(overlaySource, isNot(contains('Pendant diamond')));
      expect(
        overlaySource,
        contains('One circular ring around the logo only'),
      );
      // Ring geometry: radius 34, centre dropped by notchR-ringR
      // below frameTop, so ring bottom = frameTop+notchR exactly
      // on the notch arc (tangent/connected, never floating).
      expect(overlaySource, contains('val logoRingR = 34f * d'));
      expect(
        overlaySource,
        contains('val logoRingCenterY = frameTop + (notchR - logoRingR)'),
      );
      expect(
        overlaySource,
        contains('canvas.drawCircle(cx, logoRingCenterY, logoRingR, logoRing)'),
      );
      // Stroke only: interior behind the logo stays empty (the
      // ring paint is never a fill).
      expect(overlaySource, contains('val logoRing = Paint'));
      expect(
        overlaySource,
        contains('Semicircular notch under the centred logo'),
      );
      expect(overlaySource, contains('val notchR = 44f * d'));
      expect(overlaySource, contains('val step = 7.5f * d'));
      expect(overlaySource, contains('Inner hairline frame'));
      // Arc from (cx-notchR, frameTop) through the bottom point
      // (cx, frameTop+notchR) back to the start: 180 -> 90 -> 0.
      expect(overlaySource, contains('180f, -180f'));
      expect(
        overlaySource,
        contains(
          'RectF(cx - notchR, frameTop - notchR, cx + notchR, frameTop + notchR)',
        ),
      );
      // Fill/glow/stroke share the notched path: no straight fill
      // edge or band line crosses behind the logo, and the three
      // flying diamonds that sat behind it are gone.
      expect(overlaySource, contains('canvas.drawPath(framePath, fill)'));
      expect(overlaySource, contains('canvas.clipPath(framePath)'));
      expect(overlaySource, contains('bandLineHalf'));
      expect(
        overlaySource,
        isNot(
          contains('canvas.drawLine(rect.left, frameTop + bandH, rect.right'),
        ),
      );
      expect(overlaySource, isNot(contains('three small diamonds')));
      expect(overlaySource, isNot(contains('logoGapHalf')));
      // Logo 60x25 centred on the ring centre (34dp from the view
      // top = frameTop 24 + notchR 44 - ringR 34), corners inside
      // the ring: sqrt(30^2+12.5^2)=32.5 < 34.
      expect(overlaySource, contains('dpToPx(dm, 60), dpToPx(dm, 25)'));
      expect(overlaySource, contains('topMargin = dpToPx(dm, 22)'));
      expect(overlaySource, isNot(contains('dpToPx(dm, 88), dpToPx(dm, 36)')));
      expect(overlaySource, contains('val frameTop = 24f * d'));
      // Yousef 2026-12-21: the ornament itself curves rounded
      // around the logo — lattice through the crescent between
      // the ring and the notch arc, within 2dp of the ring on
      // both sides, never inside the ring behind the logo.
      expect(overlaySource, contains('Rounded ornament around the logo'));
      expect(overlaySource, contains('canvas.clipPath(crescent)'));
      expect(
        overlaySource,
        contains('addCircle(cx, logoRingCenterY, logoRingR + 2f * d'),
      );
      expect(overlaySource, contains('canvas.clipOutPath(ringClear)'));
    });

    test('(b) card draws its own frame; tafsir panel above bottom row', () {
      // Regression 2026-12-19: a frame child measuring 0x0 is laid
      // out at 0x0 by FrameLayout, so frame/background never drew.
      expect(overlaySource, contains('class OrnateCardLayout'));
      expect(overlaySource, contains('setWillNotDraw(false)'));
      expect(overlaySource, isNot(contains('setMeasuredDimension(0, 0)')));
      // Tafsir panel is added before the bottom buttons row.
      final tafsirAdd = overlaySource.indexOf(
        'mainContent.addView(tafsirScroll)',
      );
      final bottomAdd = overlaySource.indexOf(
        'mainContent.addView(\n                    bottomRow,',
      );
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
      expect(File('assets/fonts/AmiriQuran-Regular.ttf').existsSync(), isTrue);
      expect(overlaySource, contains('Typeface.createFromAsset('));
      expect(
        overlaySource,
        contains('"flutter_assets/assets/fonts/AmiriQuran-Regular.ttf"'),
      );
      // Applied to the ayah view and to its height measurement.
      expect(overlaySource, contains('typeface = ayahFont'));
      expect(overlaySource, contains('dm, ayahFont,'));
      expect(overlaySource, contains('setLineSpacing(0f, 1.2f)'));
      // Height measurement uses the SAME 1.2 as the view —
      // measuring at 1.45 left empty space under the ayah.
      expect(overlaySource, contains('ayahTextSizeSp, 1.2f, contentWidthPx'));
      expect(overlaySource, isNot(contains('1.45f, contentWidthPx')));
      // Failure falls back to the system font, never crashes.
      expect(overlaySource, contains('ayahTypefaceLoadFailed'));
      expect(overlaySource, contains('return Typeface.DEFAULT'));
    });

    test('(d) bottom row: share beside label, arrows physical, bidi safe', () {
      // LinearLayout row: next (left), weighted centre, prev (right).
      expect(overlaySource, contains('val centreGroup = LinearLayout'));
      expect(
        overlaySource,
        contains(
          'LinearLayout.LayoutParams(0, '
          'LinearLayout.LayoutParams.WRAP_CONTENT, 1f)',
        ),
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
      expect(
        overlaySource,
        contains('textDirection = View.TEXT_DIRECTION_RTL'),
      );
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

    test('(e) compact spacing (Yousef 2026-12-21: still too large)', () {
      // Card content padding tightened; measured ayah width synced
      // to the same side padding so wrap/height stay truthful.
      expect(
        overlaySource,
        contains(
          'setPadding(dpToPx(dm, 14), dpToPx(dm, 27), '
          'dpToPx(dm, 14), dpToPx(dm, 4))',
        ),
      );
      expect(overlaySource, contains('2 * dpToPx(dm, 14)'));
      expect(overlaySource, isNot(contains('dpToPx(dm, 38)')));
      // Ayah padding zero, scroll height adds nothing.
      expect(overlaySource, contains('setPadding(0, 0, 0, 0)'));
      // Tafsir measure matches its view spacing (1.4, was 1.65).
      expect(overlaySource, contains('tafsirText, 15f, 1.4f, contentWidthPx'));
      expect(overlaySource, isNot(contains('1.65f, contentWidthPx')));
    });
  });
}
