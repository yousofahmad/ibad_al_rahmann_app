import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('«آية عند فتح القفل» overlay source', () {
    late String overlaySource;
    late String layoutSource;
    late String bgSource;

    setUpAll(() {
      overlaySource = File(
        'android/app/src/main/kotlin/app/ibad_al_rahmann/NekhtemOverlay.kt',
      ).readAsStringSync();
      layoutSource = File('android/app/src/main/res/layout/nekhtem_overlay.xml')
          .readAsStringSync();
      bgSource = File('android/app/src/main/res/drawable/bg_overlay_card.xml')
          .readAsStringSync();
    });

    test('old user-facing name is gone from Dart UI source', () {
      final offenders = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        if (entity.readAsStringSync().contains('نختم')) {
          offenders.add(entity.path);
        }
      }

      expect(offenders, isEmpty);
      expect(overlaySource, isNot(contains('نختم')));
    });

    test('layout: native XML spec (Yousef external description)', () {
      // Root FrameLayout, transparent, clipChildren=false so the
      // semicircle logo dome sits on the card top edge.
      expect(layoutSource, contains('android:clipChildren="false"'));
      expect(layoutSource, contains('android:layout_marginTop="52dp"'));
      expect(layoutSource, contains('android:layout_width="104dp"'));
      // Actual app logo asset, no drawn circle background.
      expect(layoutSource, contains('@drawable/logo_calligraphy"'));
      expect(layoutSource, isNot(contains('nekhtem_logo_bg')));
      expect(layoutSource, contains('android:layout_width="60dp"'));
      expect(layoutSource, contains('android:layout_width="104dp"'));
      expect(layoutSource, contains('@drawable/nekhtem_medallion'));
      expect(layoutSource, contains('@drawable/bg_overlay_card'));
      // Ambient glow: deep black base, soft linear glow melting down
      // from the top, radial vignette at the edges, no inner stroke
      // lines that would read as a second hard frame.
      expect(bgSource, contains('android:color="#0A0906"'));
      expect(bgSource, contains('android:type="linear"'));
      expect(bgSource, contains('android:angle="270"'));
      expect(bgSource, contains('#45A88234'));
      expect(bgSource, contains('#1A6E531E'));
      expect(bgSource, contains('android:centerY="0.38"'));
      expect(bgSource, contains('android:gradientRadius="280dp"'));
      expect(bgSource, contains('android:centerY="0.55"'));
      expect(bgSource, contains('#08A88234'));
      expect(bgSource, contains('#28A88234'));
      expect(bgSource, isNot(contains('#33E6C675')));
      expect(bgSource, isNot(contains('#14E6C675')));
      // Pendant under the logo removed.
      expect(layoutSource, isNot(contains('nekhtem_pendant')));
      expect(layoutSource, contains('@drawable/nekhtem_ornament'));
      // 36dp top controls / 32dp nav, fitCenter + 4dp padding, ripple.
      expect(layoutSource, contains('android:layout_width="36dp"'));
      expect(layoutSource, contains('android:layout_width="32dp"'));
      expect(layoutSource, contains('android:scaleType="fitCenter"'));
      expect(layoutSource, contains('android:padding="4dp"'));
      expect(layoutSource, contains('android:layout_marginLeft="12dp"'));
      expect(
        layoutSource,
        contains('?attr/selectableItemBackgroundBorderless'),
      );
      expect(layoutSource, contains('android:tint="#2ECC71"'));
      expect(layoutSource, isNot(contains('#D4AF37')));
      expect(layoutSource, contains('android:tint="#F0D388"'));
      // Ayah below the reserved controls row, marginTop 10dp, Uthmanic.
      // Line spacing 1.15: 0.8 crushed the tashkeel, 1.55 was too
      // airy (Yousef, 2026-12-31) — the middle keeps marks intact.
      expect(layoutSource, contains('android:layout_marginTop="10dp"'));
      expect(layoutSource, contains('android:lineSpacingMultiplier="1.15"'));
      // Ornament band extends to both far ends, clipped to the
      // card's rounded corners so it never sticks out.
      expect(layoutSource, contains('@drawable/nekhtem_band_clip'));
      expect(layoutSource, contains('android:clipToOutline="true"'));
      expect(layoutSource, contains('android:layout_marginLeft="0dp"'));
      expect(layoutSource, contains('android:layout_marginRight="0dp"'));
      // Kotlin ayah height measurement uses the same 1.15 spacing
      // constant, so the scroll area hugs the text.
      expect(overlaySource, contains('AYAH_LINE_SPACING = 1.15f'));
      expect(overlaySource, contains('ayahTextSizeSp, AYAH_LINE_SPACING'));
      expect(layoutSource, contains('android:layout_marginTop="18dp"'));
      expect(layoutSource, contains('android:textSize="22sp"'));
      expect(layoutSource, contains('android:textSize="13sp"'));
      expect(layoutSource, contains('android:textSize="12sp"'));
      expect(layoutSource, contains('android:fontFamily="@font/uthmanic"'));
      // Nav ids + tafsir scroll; Kotlin inflates the XML.
      expect(layoutSource, contains('@+id/nekhtem_btn_prev'));
      expect(layoutSource, contains('@+id/nekhtem_btn_next'));
      expect(layoutSource, contains('@+id/nekhtem_btn_share'));
      // Arrows reversed vs the old preview: LEFT button is the next
      // ayah (left-pointing icon), RIGHT button is the previous ayah
      // (right-pointing icon); share sits beside next on the left.
      final nextBtnAt = layoutSource.indexOf('@+id/nekhtem_btn_next');
      final shareBtnAt = layoutSource.indexOf('@+id/nekhtem_btn_share');
      final prevBtnAt = layoutSource.indexOf('@+id/nekhtem_btn_prev');
      expect(nextBtnAt, greaterThanOrEqualTo(0));
      expect(shareBtnAt, greaterThan(nextBtnAt));
      expect(prevBtnAt, greaterThan(shareBtnAt));
      expect(
        layoutSource.indexOf('@drawable/ic_nekhtem_next'),
        lessThan(layoutSource.indexOf('@drawable/ic_nekhtem_prev')),
      );
      expect(layoutSource, contains('@+id/nekhtem_tafsir_scroll'));
      expect(overlaySource, contains('R.layout.nekhtem_overlay'));
      expect(overlaySource, contains('dpToPx(dm, 120)'));
      final prevListener = overlaySource.indexOf(
        'prevBtn.setOnClickListener { navigate(context, ref, -1) }',
      );
      final nextListener = overlaySource.indexOf(
        'nextBtn.setOnClickListener { navigate(context, ref, +1) }',
      );
      expect(prevListener, greaterThanOrEqualTo(0));
      expect(nextListener, greaterThan(prevListener));
      expect(overlaySource, contains('جـ \${juzOf(ref)}'));
    });

    test('tafsir hidden by default, question mark toggles it', () {
      expect(layoutSource, contains('android:visibility="gone"'));
      expect(overlaySource, contains('helpBtn.setOnClickListener'));
      expect(
        overlaySource,
        contains(
          'tafsirScroll.visibility = if (show) View.VISIBLE else View.GONE',
        ),
      );
      // No show-tafsir pref gate anymore: Dart always prepares it.
      expect(overlaySource, isNot(contains('KEY_SHOW_TAFSIR')));
    });

    test('read commits immediately once with no undo path', () {
      final readStart = overlaySource.indexOf('private fun onReadPressed');
      final readEnd = overlaySource.indexOf(
        '/** Appends "surah_ayah"',
        readStart,
      );
      expect(readStart, greaterThanOrEqualTo(0));
      expect(readEnd, greaterThan(readStart));

      final readSource = overlaySource.substring(readStart, readEnd);
      expect(readSource, contains('if (readCommitStarted) return'));
      expect(
        readSource.indexOf('readCommitStarted = true'),
        lessThan(readSource.indexOf('onReadCommit(context, ref)')),
      );
      expect(readSource, isNot(contains('postDelayed')));
      expect(overlaySource, isNot(contains('UNDO_WINDOW_MS')));
      expect(overlaySource, isNot(contains('pendingCommit')));
      expect(overlaySource, isNot(contains('onUndoPressed')));
      expect(overlaySource, isNot(contains('تراجع')));
    });
    test('reference label: juz left of parentheses, ayah N of surah total', () {
      // Yousef 2026-12-30: «خلي جزء علي شمال القوسين» and the ayah
      // written as e.g. ١٧ من ٢٨٦ (total ayahs in the surah).
      expect(
        overlaySource,
        contains('val surahAyahTotal = SURAH_AYAH_COUNTS[ref.surah - 1]'),
      );
      final labelStart = overlaySource.indexOf('referenceView.text =');
      expect(labelStart, greaterThanOrEqualTo(0));
      final label = overlaySource.substring(labelStart, labelStart + 220);
      // No brackets at all: they kept flipping under bidi on
      // device (Yousef 2026-12-31), so the label is plain RTL
      // segments and the juz renders leftmost.
      expect(label, contains('سورة \$surahName - آية'));
      expect(label, isNot(contains('(سورة')));
      expect(
        label.indexOf('جـ'),
        greaterThan(label.indexOf('سورة')),
        reason: 'juz last in logical RTL order = leftmost',
      );
      // Western digits flipped the parentheses under bidi (Yousef
      // 2026-12-31), so the label numbers are Arabic-Indic only.
      expect(
        label,
        contains(
          'آية \${arabicIndic(ayahNumber)} '
          'من \${arabicIndic(surahAyahTotal)}',
        ),
      );
      expect(label, isNot(contains('آية \$ayahNumber')));
      expect(overlaySource, contains('private fun arabicIndic(value: Int)'));
      expect(overlaySource, contains('٠١٢٣٤٥٦٧٨٩'));
    });
  });
}
