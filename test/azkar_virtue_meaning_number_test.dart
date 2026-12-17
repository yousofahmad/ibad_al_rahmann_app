import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/screens/azkar_page.dart';

/// Raddid #4 (virtue + meaning) + #8 (print-edition numbers).
/// Guards the azkar JSON assets: a malformed file or a missing/duplicate
/// number breaks the azkar screens at runtime.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<List<dynamic>> loadList(String file) async {
    final raw = await rootBundle.loadString('assets/data/$file');
    return json.decode(raw) as List<dynamic>;
  }

  Future<Map<String, dynamic>> loadMap(String file) async {
    final raw = await rootBundle.loadString('assets/data/$file');
    return json.decode(raw) as Map<String, dynamic>;
  }

  group('morning/evening azkar', () {
    for (final file in ['morning.json', 'evening.json']) {
      test('$file: virtue/meaning/number coverage', () async {
        final items = await loadList(file);
        expect(items.length, file == 'morning.json' ? 28 : 29);

        // Intro card (index 0) and closing card (last) are app framing,
        // not part of the Hisn al-Muslim chapter: no number/virtue/meaning.
        for (final edge in [0, items.length - 1]) {
          final item = items[edge] as Map<String, dynamic>;
          expect(item['number'], isNull, reason: '$file[$edge] is framing');
          expect(item['virtue'], isNull, reason: '$file[$edge] is framing');
          expect(item['meaning'], isNull, reason: '$file[$edge] is framing');
        }

        // Real adhkar: sequential numbers 1..N, meaning on every item,
        // virtue present-but-optional (only where sourced).
        var expectedNumber = 1;
        for (var i = 1; i < items.length - 1; i++) {
          final item = items[i] as Map<String, dynamic>;
          expect(item['number'], expectedNumber, reason: '$file[$i] number');
          expectedNumber++;
          final meaning = item['meaning'] as String?;
          expect(meaning, isNotNull, reason: '$file[$i] meaning');
          expect(meaning!.trim().isNotEmpty, isTrue);
          // Every meaning is a sourced شرح paraphrase, never an
          // unattributed agent paraphrase: citation is mandatory.
          final meaningSource = item['meaning_source'] as String?;
          expect(meaningSource, isNotNull,
              reason: '$file[$i] meaning_source');
          expect(meaningSource!.trim().isNotEmpty, isTrue);
          final virtue = item['virtue'] as String?;
          if (virtue != null) expect(virtue.trim().isNotEmpty, isTrue);
          // ZekrData parses the new fields without throwing.
          final zekr = ZekrData.fromJson(item);
          expect(zekr.number, expectedNumber - 1);
          expect(zekr.meaning, meaning);
          expect(zekr.virtue, virtue);
        }
      });
    }
  });

  group('hisn.json chapters', () {
    test('chapter numbers 1..133 in book order; المقدمة unnumbered', () async {
      final chapters = await loadMap('hisn.json');
      expect(chapters.length, 134);
      final keys = chapters.keys.toList();
      expect(keys.first, 'المقدمة');

      var expectedNumber = 1;
      for (final title in keys) {
        final ch = chapters[title] as Map<String, dynamic>;
        if (title == 'المقدمة') {
          expect(ch['number'], isNull, reason: 'المقدمة is unnumbered');
          expect(ch['virtue'], isNull);
          expect(ch['meaning'], isNull);
          continue;
        }
        expect(ch['number'], expectedNumber, reason: '$title number');
        expectedNumber++;
        // Chapter meaning is optional: only chapters with a verified
        // شرح source carry one (with its citation); the rest keep
        // virtue only instead of an unattributed paraphrase. The UI
        // hides the meaning section when it is absent/empty.
        final meaning = ch['meaning'] as String?;
        final meaningSource = ch['meaning_source'] as String?;
        if (meaning != null) {
          expect(meaning.trim().isNotEmpty, isTrue, reason: '$title meaning');
          expect(meaningSource, isNotNull, reason: '$title meaning_source');
          expect(meaningSource!.trim().isNotEmpty, isTrue);
        } else {
          expect(meaningSource, isNull, reason: '$title meaning_source');
        }
        final virtue = ch['virtue'] as String?;
        if (virtue != null) expect(virtue.trim().isNotEmpty, isTrue);
        expect((ch['text'] as List).isNotEmpty, isTrue);
      }
      expect(expectedNumber, 134); // 133 numbered chapters
    });
  });
}
