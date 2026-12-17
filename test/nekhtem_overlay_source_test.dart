import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('«آية عند فتح الهاتف» overlay source', () {
    late String overlaySource;

    setUpAll(() {
      overlaySource = File(
        'android/app/src/main/kotlin/app/ibad_al_rahmann/NekhtemOverlay.kt',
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

    test('screenshot layout: medallion, top icons, bottom arrows', () {
      // Ornate frame + lattice + medallion drawn as vector paths.
      expect(overlaySource, contains('OrnateFrameView'));
      expect(overlaySource, contains('Lattice band'));
      expect(overlaySource, contains('logoView'));
      // Medallion interior transparent: ring only, no disc fill.
      expect(overlaySource, contains('Medallion interior is TRANSPARENT'));
      expect(overlaySource, isNot(contains('medallionFill')));
      // Top row physical positions: check far left, clock next,
      // help and play on the right.
      expect(overlaySource, contains('Gravity.LEFT or Gravity.CENTER_VERTICAL'));
      expect(overlaySource, contains('ic_nekhtem_clock'));
      expect(overlaySource, contains('ic_nekhtem_help'));
      expect(overlaySource, contains('ic_nekhtem_play'));
      // Bottom row: RIGHT arrow = previous, LEFT arrow = next.
      expect(overlaySource, contains('ic_nekhtem_prev'));
      expect(overlaySource, contains('ic_nekhtem_next'));
      expect(overlaySource, contains('ic_nekhtem_share'));
      final prevListener = overlaySource.indexOf(
        'prevBtn.setOnClickListener { navigate(context, ref, -1) }',
      );
      final nextListener = overlaySource.indexOf(
        'nextBtn.setOnClickListener { navigate(context, ref, +1) }',
      );
      expect(prevListener, greaterThanOrEqualTo(0));
      expect(nextListener, greaterThan(prevListener));
      // Reference label carries surah, ayah and juz.
      expect(overlaySource, contains('جـ \${juzOf(ref)}'));
    });

    test('tafsir hidden by default, question mark toggles it', () {
      expect(overlaySource, contains('visibility = View.GONE'));
      expect(overlaySource, contains('helpBtn.setOnClickListener'));
      expect(
        overlaySource,
        contains('tafsirSection.visibility = if (show) View.VISIBLE else View.GONE'),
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
