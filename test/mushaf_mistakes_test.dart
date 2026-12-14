import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/models/mistake_model.dart';
import 'package:ibad_al_rahmann/services/mushaf_mistake_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:quran/quran.dart' as quran;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory hiveDirectory;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await CacheHelper.init();
    hiveDirectory = await Directory.systemTemp.createTemp(
      'mushaf_mistakes_test_',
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

  MistakeModel sampleMistake({
    int surah = 2,
    int ayah = 255,
    int wordPosition = 12,
    MistakeType type = MistakeType.tashkeel,
    MistakeScope scope = MistakeScope.general,
    String? studentId,
    String note = 'ملاحظة اختبار',
  }) {
    return MistakeModel(
      surah: surah,
      ayah: ayah,
      wordPosition: wordPosition,
      wordId: 12345,
      wordText: 'ﭑ',
      wordTextUnicode: 'اللَّهِ',
      mistakeTypeIndex: type.index,
      note: note,
      contextIndex: MistakeContext.recitation.index,
      scopeIndex: scope.index,
      studentId: studentId,
    );
  }

  group('MistakeModel Hive round-trip', () {
    test('save and read back preserves every field', () async {
      final mistake = sampleMistake();
      await MushafMistakeService.saveMistake(mistake);

      final readBack = MushafMistakeService.getMistake(
        surah: 2,
        ayah: 255,
        wordPosition: 12,
        scope: MistakeScope.general,
      );
      expect(readBack, isNotNull);
      expect(readBack!.surah, 2);
      expect(readBack.ayah, 255);
      expect(readBack.wordPosition, 12);
      expect(readBack.wordId, 12345);
      expect(readBack.wordText, 'ﭑ');
      expect(readBack.wordTextUnicode, 'اللَّهِ');
      expect(readBack.mistakeType, MistakeType.tashkeel);
      expect(readBack.note, 'ملاحظة اختبار');
      expect(readBack.context, MistakeContext.recitation);
      expect(readBack.scope, MistakeScope.general);
      expect(readBack.studentId, isNull);
      expect(readBack.uniqueKey, 'g_2_255_12');
    });

    test('JSON round-trip preserves the model (backup format)', () {
      final mistake = sampleMistake(
        scope: MistakeScope.teacher,
        studentId: 'student-1',
      );
      final restored = MistakeModel.fromJson(mistake.toJson());
      expect(restored.uniqueKey, 't_student-1_2_255_12');
      expect(restored.mistakeType, MistakeType.tashkeel);
      expect(restored.scope, MistakeScope.teacher);
      expect(restored.studentId, 'student-1');
    });

    test('per-student mistakes stay separate on the same word', () async {
      final forAhmed = sampleMistake(
        scope: MistakeScope.teacher,
        studentId: 'ahmed',
        note: 'خطأ أحمد',
      );
      final forSara = sampleMistake(
        scope: MistakeScope.teacher,
        studentId: 'sara',
        note: 'خطأ سارة',
      );
      await MushafMistakeService.saveMistake(forAhmed);
      await MushafMistakeService.saveMistake(forSara);

      expect(MushafMistakeService.count, 2);
      expect(
        MushafMistakeService.getMistake(
          surah: 2,
          ayah: 255,
          wordPosition: 12,
          scope: MistakeScope.teacher,
          studentId: 'ahmed',
        )!.note,
        'خطأ أحمد',
      );
      expect(
        MushafMistakeService.getMistake(
          surah: 2,
          ayah: 255,
          wordPosition: 12,
          scope: MistakeScope.teacher,
          studentId: 'sara',
        )!.note,
        'خطأ سارة',
      );
      expect(MushafMistakeService.getMistakesForStudent('ahmed').length, 1);
    });

    test('removing a student deletes only that student mistakes', () async {
      final student = await MushafMistakeService.addStudent('أحمد');
      await MushafMistakeService.saveMistake(
        sampleMistake(scope: MistakeScope.teacher, studentId: student.id),
      );
      await MushafMistakeService.saveMistake(sampleMistake());

      await MushafMistakeService.removeStudent(student.id);

      expect(MushafMistakeService.count, 1);
      expect(MushafMistakeService.getStudents(), isEmpty);
    });
  });

  group('Teacher / Student mutual exclusion', () {
    test('turning Teacher ON turns Student OFF', () async {
      await MushafMistakeService.setStudentMode(true);
      expect(MushafMistakeService.isStudentMode, isTrue);

      await MushafMistakeService.setTeacherMode(true);

      expect(MushafMistakeService.isTeacherMode, isTrue);
      expect(MushafMistakeService.isStudentMode, isFalse);
    });

    test('turning Student ON turns Teacher OFF', () async {
      await MushafMistakeService.setTeacherMode(true);
      expect(MushafMistakeService.isTeacherMode, isTrue);

      await MushafMistakeService.setStudentMode(true);

      expect(MushafMistakeService.isStudentMode, isTrue);
      expect(MushafMistakeService.isTeacherMode, isFalse);
    });

    test('General combines with either mode', () async {
      await MushafMistakeService.setTeacherMode(true);
      await MushafMistakeService.setGeneralMode(true);

      expect(MushafMistakeService.isTeacherMode, isTrue);
      expect(MushafMistakeService.isGeneralMode, isTrue);
      expect(MushafMistakeService.isMarkingEnabled, isTrue);
    });

    test('no mode enabled means no marking UI', () async {
      expect(MushafMistakeService.isMarkingEnabled, isFalse);
      expect(MushafMistakeService.enabledScopes, isEmpty);
    });

    test('turning a mode OFF leaves the other untouched', () async {
      await MushafMistakeService.setTeacherMode(true);
      await MushafMistakeService.setGeneralMode(true);
      await MushafMistakeService.setTeacherMode(false);

      expect(MushafMistakeService.isTeacherMode, isFalse);
      expect(MushafMistakeService.isGeneralMode, isTrue);
    });
  });

  group('Ayah-end ornament exclusion', () {
    test('position == word count + 1 is the ornament, never markable', () {
      // الفاتحة 1:1 — 4 كلمات حقيقية + الزخرفة في الموضع 5.
      expect(MushafMistakeService.realWordCount(1, 1), 4);
      expect(
        MushafMistakeService.isAyahEndOrnament(surah: 1, ayah: 1, position: 5),
        isTrue,
      );
      expect(
        MushafMistakeService.isWordMarkable(surah: 1, ayah: 1, position: 5),
        isFalse,
      );
      expect(
        MushafMistakeService.isWordMarkable(surah: 1, ayah: 1, position: 4),
        isTrue,
      );
      expect(
        MushafMistakeService.isAyahEndOrnament(surah: 1, ayah: 1, position: 4),
        isFalse,
      );
    });

    test('ornament exclusion holds across several surahs', () {
      // آية الكرسي 2:255 — 50 كلمة حقيقية، الزخرفة في الموضع 51.
      final count = MushafMistakeService.realWordCount(2, 255);
      expect(count, greaterThan(0));
      expect(
        MushafMistakeService.isAyahEndOrnament(
          surah: 2,
          ayah: 255,
          position: count + 1,
        ),
        isTrue,
      );
      expect(
        MushafMistakeService.isWordMarkable(
          surah: 2,
          ayah: 255,
          position: count,
        ),
        isTrue,
      );
      // آخر آية في المصحف 114:6.
      final lastCount = MushafMistakeService.realWordCount(114, 6);
      expect(
        MushafMistakeService.isAyahEndOrnament(
          surah: 114,
          ayah: 6,
          position: lastCount + 1,
        ),
        isTrue,
      );
    });

    test('null position is never markable', () {
      expect(
        MushafMistakeService.isWordMarkable(surah: 1, ayah: 1, position: null),
        isFalse,
      );
    });
  });

  group('Unicode word split', () {
    test('split gives the exact words for Al-Fatiha', () {
      expect(MushafMistakeService.unicodeWordFor(1, 1, 1), 'بِسۡمِ');
      expect(MushafMistakeService.unicodeWordFor(1, 1, 2), 'ٱللَّهِ');
      expect(MushafMistakeService.unicodeWordFor(1, 1, 3), 'ٱلرَّحۡمَٰنِ');
      expect(MushafMistakeService.unicodeWordFor(1, 1, 4), 'ٱلرَّحِيمِ');
      expect(MushafMistakeService.unicodeWordFor(1, 1, 5), isNull);
      expect(MushafMistakeService.unicodeWordFor(1, 2, 1), 'ٱلۡحَمۡدُ');
      // تطابق مع تقسيم getVerse نفسه (مصدر الكلمة الواحدة).
      final verse = quran.getVerse(1, 7);
      final words = verse.split(' ');
      expect(MushafMistakeService.unicodeWordFor(1, 7, 1), words[0]);
      expect(MushafMistakeService.unicodeWordFor(1, 7, 9), words[8]);
    });

    test(
      'the six known split-exception ayahs return null, not a wrong word',
      () {
        const exceptions = [
          (15, 7),
          (27, 20),
          (36, 22),
          (37, 130),
          (37, 164),
          (41, 47),
        ];
        for (final (surah, ayah) in exceptions) {
          expect(
            MushafMistakeService.isUnicodeSplitReliable(surah, ayah),
            isFalse,
            reason: '$surah:$ayah must be flagged unreliable',
          );
          expect(
            MushafMistakeService.unicodeWordFor(surah, ayah, 1),
            isNull,
            reason: '$surah:$ayah must not return a shifted word',
          );
          // لكن عدد الكلمات الحقيقي (للاستثناء من الزخرفة) معروف.
          expect(
            MushafMistakeService.realWordCount(surah, ayah),
            greaterThan(0),
          );
        }
      },
    );

    test('out-of-range positions return null', () {
      expect(MushafMistakeService.unicodeWordFor(1, 1, 0), isNull);
      expect(MushafMistakeService.unicodeWordFor(1, 1, 99), isNull);
      expect(MushafMistakeService.unicodeWordFor(999, 1, 1), isNull);
    });
  });

  group('getMistakesForWord', () {
    test('returns the mistake in the enabled scope, empty when none', () async {
      await MushafMistakeService.setGeneralMode(true);
      expect(MushafMistakeService.getMistakesForWord(2, 255, 12), isEmpty);

      await MushafMistakeService.saveMistake(sampleMistake());

      final found = MushafMistakeService.getMistakesForWord(2, 255, 12);
      expect(found.length, 1);
      expect(found.single.mistakeType, MistakeType.tashkeel);
      expect(MushafMistakeService.hasMistake(2, 255, 12), isTrue);
      expect(MushafMistakeService.hasMistake(2, 255, 13), isFalse);
    });

    test('returns mistakes from every enabled scope', () async {
      await MushafMistakeService.setGeneralMode(true);
      await MushafMistakeService.setStudentMode(true);
      await MushafMistakeService.saveMistake(sampleMistake());
      await MushafMistakeService.saveMistake(
        sampleMistake(scope: MistakeScope.student),
      );

      final found = MushafMistakeService.getMistakesForWord(2, 255, 12);
      expect(found.length, 2);
      expect(found.map((m) => m.scope).toSet(), {
        MistakeScope.general,
        MistakeScope.student,
      });
    });

    test('a disabled scope contributes nothing', () async {
      await MushafMistakeService.setGeneralMode(true);
      await MushafMistakeService.saveMistake(sampleMistake());
      // The student-scope mistake exists in the box but its mode is off.
      await MushafMistakeService.saveMistake(
        sampleMistake(scope: MistakeScope.student),
      );

      final found = MushafMistakeService.getMistakesForWord(2, 255, 12);
      expect(found.length, 1);
      expect(found.single.scope, MistakeScope.general);
    });
  });

  group('List stats', () {
    test('most frequent type and top surah', () async {
      await MushafMistakeService.saveMistake(sampleMistake(surah: 2));
      await MushafMistakeService.saveMistake(
        sampleMistake(surah: 2, ayah: 256, wordPosition: 3),
      );
      await MushafMistakeService.saveMistake(
        sampleMistake(
          surah: 3,
          ayah: 1,
          wordPosition: 1,
          type: MistakeType.pronunciation,
        ),
      );

      final all = MushafMistakeService.getAllMistakes();
      expect(MushafMistakeService.mostFrequentType(all), MistakeType.tashkeel);
      expect(MushafMistakeService.surahWithMostMistakes(all), 2);
    });
  });

  group('Per-letter / per-tashkeel fields (2026-12-14)', () {
    MistakeModel letterMistake({int? letterIndex, int? markIndex}) {
      return MistakeModel(
        surah: 1,
        ayah: 1,
        wordPosition: 1,
        wordTextUnicode: 'بِسۡمِ',
        mistakeTypeIndex: MistakeType.tashkeel.index,
        contextIndex: MistakeContext.reading.index,
        scopeIndex: MistakeScope.general.index,
        letterIndex: letterIndex,
        markIndex: markIndex,
      );
    }

    test('Hive round-trip preserves letterIndex and markIndex', () async {
      await MushafMistakeService.saveMistake(
        letterMistake(letterIndex: 2, markIndex: 0),
      );
      final readBack = MushafMistakeService.getMistake(
        surah: 1,
        ayah: 1,
        wordPosition: 1,
        scope: MistakeScope.general,
      );
      expect(readBack, isNotNull);
      expect(readBack!.letterIndex, 2);
      expect(readBack.markIndex, 0);
    });

    test('JSON round-trip preserves letterIndex and markIndex', () {
      final restored = MistakeModel.fromJson(
        letterMistake(letterIndex: 1, markIndex: 0).toJson(),
      );
      expect(restored.letterIndex, 1);
      expect(restored.markIndex, 0);
    });

    test('old backup JSON without the new keys loads as whole word', () {
      // Exactly the pre-2026-12-14 backup shape.
      final oldJson = <String, dynamic>{
        'surah': 2,
        'ayah': 255,
        'wordPosition': 12,
        'wordId': 12345,
        'wordText': '',
        'wordTextUnicode': 'اللَّهِ',
        'mistakeType': 'tashkeel',
        'note': '',
        'context': 'recitation',
        'scope': 'general',
        'studentId': null,
        'createdAt': '2026-12-01T00:00:00.000',
        'updatedAt': '2026-12-01T00:00:00.000',
      };
      final restored = MistakeModel.fromJson(oldJson);
      expect(restored.letterIndex, isNull);
      expect(restored.markIndex, isNull);
      expect(restored.uniqueKey, 'g_2_255_12');
    });

    test('copyWith can set and clear the letter selection', () {
      final base = letterMistake();
      final chosen = base.copyWith(letterIndex: 2, markIndex: 1);
      expect(chosen.letterIndex, 2);
      expect(chosen.markIndex, 1);
      final cleared = chosen.copyWith(
        clearLetterIndex: true,
        clearMarkIndex: true,
      );
      expect(cleared.letterIndex, isNull);
      expect(cleared.markIndex, isNull);
    });
  });
}
