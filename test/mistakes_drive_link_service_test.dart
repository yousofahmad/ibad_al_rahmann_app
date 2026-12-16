import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/models/mistake_model.dart';
import 'package:ibad_al_rahmann/services/mistakes_drive_link_service.dart';
import 'package:ibad_al_rahmann/services/mistakes_share_service.dart';
import 'package:ibad_al_rahmann/services/mushaf_mistake_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeDriveClient implements MistakesDriveClient {
  final Map<String, String> files = {};
  final Set<String> anyoneEditor = {};
  int _counter = 0;
  bool failDownload404 = false;

  @override
  Future<String> createFile({
    required String name,
    required String content,
  }) async {
    final id = 'fake-file-id-${++_counter}-abcdefghij';
    files[id] = content;
    return id;
  }

  @override
  Future<void> makeAnyoneEditor(String fileId) async {
    anyoneEditor.add(fileId);
  }

  @override
  Future<String> download(String fileId) async {
    if (failDownload404 || !files.containsKey(fileId)) {
      throw const MistakesDriveException(
        'ملف الأخطاء على درايف غير موجود — ربما حُذف أو أُلغي رابطه. '
        'أخطاؤك عندك لم تتغير.',
      );
    }
    return files[fileId]!;
  }

  @override
  Future<void> upload(String fileId, String content) async {
    if (!files.containsKey(fileId)) {
      throw const MistakesDriveException('غير موجود');
    }
    files[fileId] = content;
  }

  @override
  Future<void> revokeAnyone(String fileId) async {
    anyoneEditor.remove(fileId);
  }

  @override
  void close() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory hiveDirectory;
  late FakeDriveClient fake;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await CacheHelper.init();
    hiveDirectory = await Directory.systemTemp.createTemp(
      'mistakes_drive_link_test_',
    );
    Hive.init(hiveDirectory.path);
    if (!Hive.isAdapterRegistered(1)) {
      Hive.registerAdapter(MistakeModelAdapter());
    }
    await MushafMistakeService.init();
    fake = FakeDriveClient();
    MistakesDriveLinkService.clientFactoryOverride =
        ({required prompt}) async => fake;
  });

  tearDown(() async {
    MistakesDriveLinkService.clientFactoryOverride = null;
    await MushafMistakeService.box.clear();
    await MushafMistakeService.studentsBox.clear();
    await Hive.close();
    await hiveDirectory.delete(recursive: true);
  });

  MistakeModel sample({
    int wordPosition = 12,
    MistakeScope scope = MistakeScope.teacher,
    String? studentId = 'student-1',
  }) {
    return MistakeModel(
      surah: 2,
      ayah: 255,
      wordPosition: wordPosition,
      wordTextUnicode: 'اللَّهِ',
      mistakeTypeIndex: MistakeType.tashkeel.index,
      contextIndex: MistakeContext.recitation.index,
      scopeIndex: scope.index,
      studentId: studentId,
    );
  }

  group('parseDriveFileId', () {
    test('accepts common Drive link forms and raw id', () {
      const id = '1AbC_dEf-GhIjKlMnOpQrStUvWxYz0123';
      expect(
        MistakesDriveLinkService.parseDriveFileId(
          'https://drive.google.com/file/d/$id/view?usp=sharing',
        ),
        id,
      );
      expect(
        MistakesDriveLinkService.parseDriveFileId(
          'https://drive.google.com/open?id=$id',
        ),
        id,
      );
      expect(
        MistakesDriveLinkService.parseDriveFileId(
          'https://drive.google.com/uc?id=$id&export=download',
        ),
        id,
      );
      expect(MistakesDriveLinkService.parseDriveFileId(id), id);
    });

    test('rejects garbage', () {
      expect(MistakesDriveLinkService.parseDriveFileId(''), isNull);
      expect(MistakesDriveLinkService.parseDriveFileId('مش لينك خالص'), isNull);
      expect(
        MistakesDriveLinkService.parseDriveFileId('https://example.com/hello'),
        isNull,
      );
    });
  });

  test(
    'createLink uploads current mistakes and shares anyone-editor',
    () async {
      await MushafMistakeService.saveMistake(sample());
      final binding = await MistakesDriveLinkService.createLink(
        scope: MistakeScope.teacher,
        studentId: 'student-1',
        studentName: 'أحمد',
      );
      expect(binding.isOwner, isTrue);
      expect(fake.anyoneEditor, contains(binding.fileId));
      final parsed = MistakesShareService.parseAndValidate(
        fake.files[binding.fileId]!,
      );
      expect(parsed.mistakes, hasLength(1));
      expect(MistakesDriveLinkService.bindings(), hasLength(1));
      expect(binding.shareLink, contains(binding.fileId));
    },
  );

  test('joinLink pastes once, merges, and uploads union back', () async {
    // ملف المعلم على درايف فيه خطأ، وعند الطالب خطأ آخر محلي.
    final teacherJson = MistakesShareService.buildExportJson(
      mistakes: [sample(wordPosition: 12)],
      studentName: 'أحمد',
      scope: MistakeScope.teacher,
      appVersion: '1.2.0',
    );
    fake.files['shared-file-id-abcdefghijklmnop'] = teacherJson;
    await MushafMistakeService.saveMistake(
      sample(wordPosition: 13, scope: MistakeScope.student, studentId: null),
    );

    final result = await MistakesDriveLinkService.joinLink(
      link:
          'https://drive.google.com/file/d/shared-file-id-abcdefghijklmnop/view?usp=sharing',
      scope: MistakeScope.student,
      studentName: 'أخطائي كطالب',
    );
    expect(result.merge.added, 1);
    expect(result.binding.isOwner, isFalse);
    // الاتحاد رُفع على نفس الملف: خطأ المعلم + خطأ الطالب.
    final uploaded = MistakesShareService.parseAndValidate(
      fake.files['shared-file-id-abcdefghijklmnop']!,
    );
    expect(uploaded.mistakes, hasLength(2));
  });

  test('syncBinding dedupes and never wipes local mistakes', () async {
    await MushafMistakeService.saveMistake(
      sample(scope: MistakeScope.student, studentId: null),
    );
    final binding = const MistakesDriveBinding(
      fileId: 'shared-file-id-abcdefghijklmnop',
      scope: MistakeScope.student,
      studentId: null,
      studentName: 'أخطائي كطالب',
      isOwner: false,
    );
    fake.files[binding.fileId] = MistakesShareService.buildExportJson(
      mistakes: [
        sample(scope: MistakeScope.student, studentId: null),
        sample(wordPosition: 14, scope: MistakeScope.student, studentId: null),
      ],
      studentName: 'أحمد',
      scope: MistakeScope.teacher,
      appVersion: '1.2.0',
    );
    final merge = await MistakesDriveLinkService.syncBinding(binding);
    expect(merge.added, 1);
    expect(merge.skipped, 1);
    expect(
      MistakesShareService.mistakesForTarget(scope: MistakeScope.student),
      hasLength(2),
    );
  });

  test('corrupt remote content rejected, local untouched', () async {
    await MushafMistakeService.saveMistake(
      sample(scope: MistakeScope.student, studentId: null),
    );
    fake.files['shared-file-id-abcdefghijklmnop'] = '{"format":"other"}';
    final binding = const MistakesDriveBinding(
      fileId: 'shared-file-id-abcdefghijklmnop',
      scope: MistakeScope.student,
      studentId: null,
      studentName: 'أخطائي كطالب',
      isOwner: false,
    );
    await expectLater(
      MistakesDriveLinkService.syncBinding(binding),
      throwsA(isA<MistakesDriveException>()),
    );
    expect(
      MistakesShareService.mistakesForTarget(scope: MistakeScope.student),
      hasLength(1),
    );
  });

  test('deleted/revoked file surfaces Arabic error, local untouched', () async {
    await MushafMistakeService.saveMistake(
      sample(scope: MistakeScope.student, studentId: null),
    );
    fake.failDownload404 = true;
    final binding = const MistakesDriveBinding(
      fileId: 'shared-file-id-abcdefghijklmnop',
      scope: MistakeScope.student,
      studentId: null,
      studentName: 'أخطائي كطالب',
      isOwner: false,
    );
    await expectLater(
      MistakesDriveLinkService.syncBinding(binding),
      throwsA(
        isA<MistakesDriveException>().having(
          (e) => e.message,
          'message',
          contains('غير موجود'),
        ),
      ),
    );
    expect(
      MistakesShareService.mistakesForTarget(scope: MistakeScope.student),
      hasLength(1),
    );
  });

  test(
    'unlink removes binding and owner revoke drops anyone permission',
    () async {
      await MushafMistakeService.saveMistake(sample());
      final binding = await MistakesDriveLinkService.createLink(
        scope: MistakeScope.teacher,
        studentId: 'student-1',
        studentName: 'أحمد',
      );
      await MistakesDriveLinkService.unlink(binding, revokeLink: true);
      expect(MistakesDriveLinkService.bindings(), isEmpty);
      expect(fake.anyoneEditor, isNot(contains(binding.fileId)));
      // الأخطاء المحلية باقية بعد فك الربط.
      expect(MushafMistakeService.box.length, 1);
    },
  );
}
