import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/models/mistake_model.dart';
import 'package:ibad_al_rahmann/services/mistakes_share_service.dart';
import 'package:ibad_al_rahmann/services/mushaf_mistake_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory hiveDirectory;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await CacheHelper.init();
    hiveDirectory = await Directory.systemTemp.createTemp(
      'mistakes_share_test_',
    );
    Hive.init(hiveDirectory.path);
    if (!Hive.isAdapterRegistered(1)) {
      Hive.registerAdapter(MistakeModelAdapter());
    }
    await MushafMistakeService.init();
  });

  tearDown(() async {
    await MushafMistakeService.box.clear();
    await MushafMistakeService.studentsBox.clear();
    await Hive.close();
    await hiveDirectory.delete(recursive: true);
  });

  MistakeModel sample({
    int surah = 2,
    int ayah = 255,
    int wordPosition = 12,
    MistakeType type = MistakeType.tashkeel,
    MistakeScope scope = MistakeScope.teacher,
    String? studentId = 'student-1',
    int? letterIndex,
    int? markIndex,
    String note = 'ملاحظة',
  }) {
    return MistakeModel(
      surah: surah,
      ayah: ayah,
      wordPosition: wordPosition,
      wordId: 999,
      wordText: 'ﭑ',
      wordTextUnicode: 'اللَّهِ',
      mistakeTypeIndex: type.index,
      note: note,
      contextIndex: MistakeContext.recitation.index,
      scopeIndex: scope.index,
      studentId: studentId,
      letterIndex: letterIndex,
      markIndex: markIndex,
    );
  }

  group('export -> import round-trip', () {
    test('preserves mistakes, student name, date and versions', () {
      final exportedAt = DateTime(2026, 12, 16, 12, 30);
      final json = MistakesShareService.buildExportJson(
        mistakes: [
          sample(letterIndex: 2, markIndex: 0),
          sample(wordPosition: 13, type: MistakeType.omission),
        ],
        studentName: 'أحمد',
        scope: MistakeScope.teacher,
        appVersion: '1.2.0',
        exportedAt: exportedAt,
      );

      final decoded = jsonDecode(json) as Map<String, dynamic>;
      expect(decoded['format'], MistakesShareService.formatMarker);
      expect(
        decoded['formatVersion'],
        MistakesShareService.currentFormatVersion,
      );
      expect(decoded['appVersion'], '1.2.0');
      expect(decoded['studentName'], 'أحمد');

      final parsed = MistakesShareService.parseAndValidate(json);
      expect(parsed.studentName, 'أحمد');
      expect(parsed.exportedAt, exportedAt);
      expect(parsed.mistakes, hasLength(2));
      final first = parsed.mistakes.first;
      expect(first.surah, 2);
      expect(first.ayah, 255);
      expect(first.wordPosition, 12);
      expect(first.mistakeType, MistakeType.tashkeel);
      expect(first.letterIndex, 2);
      expect(first.markIndex, 0);
      expect(first.note, 'ملاحظة');
      // Scope/student are NOT trusted from the file — set at merge time.
      expect(first.scope, MistakeScope.general);
      expect(first.studentId, isNull);
    });

    test('merged mistakes land in the chosen student only', () async {
      final json = MistakesShareService.buildExportJson(
        mistakes: [sample()],
        studentName: 'أحمد',
        scope: MistakeScope.teacher,
        appVersion: '1.2.0',
      );
      final parsed = MistakesShareService.parseAndValidate(json);
      final result = await MistakesShareService.mergeInto(
        file: parsed,
        targetScope: MistakeScope.teacher,
        targetStudentId: 'student-9',
      );
      expect(result.added, 1);
      expect(result.skipped, 0);
      expect(
        MushafMistakeService.getMistakesForStudent('student-9'),
        hasLength(1),
      );
      expect(MushafMistakeService.getMistakesForStudent('student-1'), isEmpty);
    });

    test('export file name is safe and dated', () {
      expect(
        MistakesShareService.exportFileName(
          studentName: 'أحمد محمد',
          exportedAt: DateTime(2026, 12, 16),
        ),
        'ibad-mistakes-أحمد-محمد-2026-12-16.json',
      );
    });
  });

  group('merge dedupe', () {
    test('existing word is skipped, never replaced; counts reported', () async {
      // Existing mistake on the same word, different type/note.
      await MushafMistakeService.saveMistake(
        sample(type: MistakeType.wordSwap, note: 'القديم', studentId: 's1'),
      );
      final incoming = MistakesShareService.parseAndValidate(
        MistakesShareService.buildExportJson(
          mistakes: [
            sample(note: 'الجديد'),
            sample(wordPosition: 13, type: MistakeType.addition),
            // Duplicate of the previous one inside the same file.
            sample(wordPosition: 13, type: MistakeType.omission),
          ],
          studentName: 'أحمد',
          scope: MistakeScope.teacher,
          appVersion: '1.2.0',
        ),
      );
      final result = await MistakesShareService.mergeInto(
        file: incoming,
        targetScope: MistakeScope.teacher,
        targetStudentId: 's1',
      );
      expect(result.added, 1);
      expect(result.skipped, 2);

      final kept = MushafMistakeService.getMistake(
        surah: 2,
        ayah: 255,
        wordPosition: 12,
        scope: MistakeScope.teacher,
        studentId: 's1',
      );
      expect(kept, isNotNull);
      expect(kept!.note, 'القديم');
      expect(kept.mistakeType, MistakeType.wordSwap);
    });

    test('re-importing the same file adds nothing the second time', () async {
      final parsed = MistakesShareService.parseAndValidate(
        MistakesShareService.buildExportJson(
          mistakes: [sample(), sample(wordPosition: 13)],
          studentName: 'أحمد',
          scope: MistakeScope.teacher,
          appVersion: '1.2.0',
        ),
      );
      final first = await MistakesShareService.mergeInto(
        file: parsed,
        targetScope: MistakeScope.student,
      );
      final second = await MistakesShareService.mergeInto(
        file: parsed,
        targetScope: MistakeScope.student,
      );
      expect(first.added, 2);
      expect(second.added, 0);
      expect(second.skipped, 2);
    });
  });

  group('corrupt / foreign rejection (no partial writes)', () {
    Future<void> expectRejected(String content) async {
      final before = MushafMistakeService.count;
      expect(
        () => MistakesShareService.parseAndValidate(content),
        throwsA(isA<MistakesShareException>()),
      );
      expect(MushafMistakeService.count, before);
    }

    test('empty, non-JSON and foreign JSON are rejected', () async {
      await expectRejected('');
      await expectRejected('not json at all');
      await expectRejected('{"hello": "world"}');
      await expectRejected('[1,2,3]');
      await expectRejected(
        '{"format":"other_app","formatVersion":1,"mistakes":[]}',
      );
    });

    test('newer format version is rejected with an update message', () async {
      final json = jsonEncode({
        'format': MistakesShareService.formatMarker,
        'formatVersion': MistakesShareService.currentFormatVersion + 1,
        'mistakes': [],
      });
      expect(
        () => MistakesShareService.parseAndValidate(json),
        throwsA(
          isA<MistakesShareException>().having(
            (e) => e.message,
            'message',
            contains('حدّث التطبيق'),
          ),
        ),
      );
    });

    test('one bad record rejects the whole file', () async {
      final good = sample().toJson();
      final badSurah = {...sample(wordPosition: 13).toJson(), 'surah': 999};
      final badAyah = {...sample(wordPosition: 14).toJson(), 'ayah': 9999};
      final badWord = {
        ...sample(wordPosition: 15).toJson(),
        'wordPosition': 9999,
      };
      final badType = {
        ...sample(wordPosition: 16).toJson(),
        'mistakeType': 'unknownType',
      };
      for (final bad in [badSurah, badAyah, badWord, badType]) {
        final json = jsonEncode({
          'format': MistakesShareService.formatMarker,
          'formatVersion': 1,
          'studentName': 'أحمد',
          'mistakes': [good, bad],
        });
        await expectRejected(json);
      }
    });
  });

  group('marking availability per surface (shared renderer contract)', () {
    // Every reading surface (full/min layouts, tablet, landscape,
    // wird/Kahf, isolated wird, auto-scroll) renders pages through
    // SelectedMushafPageWidget -> WbwPageWidget/OptionalMushafPageWidget,
    // both of which gate marking on these exact service predicates.
    test('marking requires a mode; ornament is never markable', () async {
      expect(MushafMistakeService.isMarkingEnabled, isFalse);
      await MushafMistakeService.setGeneralMode(true);
      expect(MushafMistakeService.isMarkingEnabled, isTrue);

      // 2:255 has 50 words; position 51 is the ayah-end ornament.
      expect(
        MushafMistakeService.isWordMarkable(surah: 2, ayah: 255, position: 50),
        isTrue,
      );
      expect(
        MushafMistakeService.isWordMarkable(surah: 2, ayah: 255, position: 51),
        isFalse,
      );
    });

    test('teacher/student mutual exclusion still holds', () async {
      await MushafMistakeService.setTeacherMode(true);
      await MushafMistakeService.setStudentMode(true);
      expect(MushafMistakeService.isTeacherMode, isFalse);
      expect(MushafMistakeService.isStudentMode, isTrue);
    });
  });
}
