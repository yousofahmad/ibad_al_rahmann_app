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

    test('action buttons are compact and added at the top of the card', () {
      expect(overlaySource, contains('ACTION_BUTTON_SIZE_DP = 40'));
      expect(overlaySource, contains('READ_BUTTON_SIZE_DP = 44'));

      final buttonsAdded = overlaySource.indexOf(
        'mainContent.addView(\n                    buttonsRow',
      );
      final logoAdded = overlaySource.indexOf(
        'mainContent.addView(\n                    logoView',
      );
      final referenceAdded = overlaySource.indexOf(
        'mainContent.addView(\n                    referenceRow',
      );
      final scrollAdded = overlaySource.indexOf(
        'mainContent.addView(\n                    scrollView',
      );

      expect(buttonsAdded, greaterThanOrEqualTo(0));
      expect(buttonsAdded, lessThan(logoAdded));
      expect(logoAdded, lessThan(referenceAdded));
      expect(referenceAdded, lessThan(scrollAdded));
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
