import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('«آية عند فتح الهاتف» overlay source', () {
    late String overlaySource;
    late String layoutSource;

    setUpAll(() {
      overlaySource = File(
        'android/app/src/main/kotlin/app/ibad_al_rahmann/NekhtemOverlay.kt',
      ).readAsStringSync();
      layoutSource = File(
        'android/app/src/main/res/layout/nekhtem_overlay.xml',
      ).readAsStringSync();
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
      // 80dp circular logo protrudes half above the card.
      expect(layoutSource, contains('android:clipChildren="false"'));
      expect(layoutSource, contains('android:layout_marginTop="44dp"'));
      expect(layoutSource, contains('android:layout_width="88dp"'));
      // Actual app logo asset, no drawn circle background.
      expect(layoutSource, contains('@drawable/logo_calligraphy"'));
      expect(layoutSource, isNot(contains('nekhtem_logo_bg')));
      expect(layoutSource, contains('android:layout_width="64dp"'));
      expect(layoutSource, contains('@drawable/nekhtem_medallion'));
      expect(layoutSource, contains('@drawable/bg_overlay_card'));
      expect(layoutSource, contains('@drawable/nekhtem_ornament'));
      // 32dp controls, borderless ripple, done green, rest gold.
      expect(layoutSource, contains('android:layout_width="32dp"'));
      expect(
        layoutSource,
        contains('?attr/selectableItemBackgroundBorderless'),
      );
      expect(layoutSource, contains('android:tint="#2ECC71"'));
      expect(layoutSource, isNot(contains('#D4AF37')));
      expect(layoutSource, contains('android:tint="#F0D388"'));
      // Ayah marginTop 48dp, Uthmanic font.
      expect(layoutSource, contains('android:layout_marginTop="70dp"'));
      expect(layoutSource, contains('android:textSize="22sp"'));
      expect(layoutSource, contains('android:layout_width="28dp"'));
      expect(layoutSource, contains('android:textSize="13sp"'));
      expect(layoutSource, contains('android:textSize="12sp"'));
      expect(layoutSource, contains('android:fontFamily="@font/uthmanic"'));
      // Nav ids + tafsir scroll; Kotlin inflates the XML.
      expect(layoutSource, contains('@+id/nekhtem_btn_prev'));
      expect(layoutSource, contains('@+id/nekhtem_btn_next'));
      expect(layoutSource, contains('@+id/nekhtem_btn_share'));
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
        contains('tafsirScroll.visibility = if (show) View.VISIBLE else View.GONE'),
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
  });
}
