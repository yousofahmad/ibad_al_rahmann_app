import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/features/quran_reciters/services/quran_audio_download_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory documents;
  final service = QuranAudioDownloadService();

  setUp(() async {
    documents = await Directory.systemTemp.createTemp('bulk_download_');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getApplicationDocumentsDirectory') {
            return documents.path;
          }
          return null;
        });
  });

  tearDown(() async {
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    service.bulkSurahDownloaderOverride = null;
    if (await documents.exists()) {
      await documents.delete(recursive: true);
    }
  });

  String surahPath(String reciterId, int surah) =>
      '${documents.path}/quran_offline/$reciterId/${surah.toString().padLeft(3, '0')}.mp3';

  Future<void> writeSurah(String reciterId, int surah) async {
    final file = File(surahPath(reciterId, surah));
    await file.parent.create(recursive: true);
    await file.writeAsString('audio $surah');
  }

  test('downloadedSurahCount counts only non-empty offline files', () async {
    const reciterId = 'count_test';
    await writeSurah(reciterId, 1);
    await writeSurah(reciterId, 2);
    // A 0-byte file is a failed download, not a downloaded surah.
    final empty = File(surahPath(reciterId, 3));
    await empty.parent.create(recursive: true);
    await empty.writeAsString('');

    expect(await service.downloadedSurahCount(reciterId), 2);
    expect(await service.downloadedSurahCount('nobody'), 0);
  });

  test(
    'downloadWholeReciter skips already-downloaded surahs and reports progress',
    () async {
      const reciterId = 'skip_test';
      await writeSurah(reciterId, 1);
      await writeSurah(reciterId, 3);
      final attempted = <int>[];
      service.bulkSurahDownloaderOverride = (id, surah) async {
        attempted.add(surah);
        await writeSurah(id, surah);
      };
      final progress = <(int, int)>[];

      await service.downloadWholeReciter(
        reciterId: reciterId,
        onProgress: (done, total) => progress.add((done, total)),
        isCancelled: () async => false,
      );

      expect(attempted, hasLength(112));
      expect(attempted, isNot(contains(1)));
      expect(attempted, isNot(contains(3)));
      expect(progress.last, (114, 114));
      expect(progress.length, 114);
      expect(service.lastBulkDownloadFailedSurahs, isEmpty);
      expect(await service.downloadedSurahCount(reciterId), 114);
    },
  );

  test('downloadWholeReciter continues past a single failed surah', () async {
    const reciterId = 'failure_test';
    service.bulkSurahDownloaderOverride = (id, surah) async {
      if (surah == 2) throw StateError('network down');
      await writeSurah(id, surah);
    };
    final progress = <(int, int)>[];

    await service.downloadWholeReciter(
      reciterId: reciterId,
      onProgress: (done, total) => progress.add((done, total)),
      isCancelled: () async => false,
    );

    expect(progress.last, (113, 114));
    expect(service.lastBulkDownloadFailedSurahs, [2]);
    expect(await service.downloadedSurahCount(reciterId), 113);
    expect(File(surahPath(reciterId, 2)).existsSync(), isFalse);
  });

  test('downloadWholeReciter stops promptly when cancelled', () async {
    const reciterId = 'cancel_test';
    var attempted = 0;
    service.bulkSurahDownloaderOverride = (id, surah) async {
      attempted++;
      await writeSurah(id, surah);
    };
    final progress = <(int, int)>[];

    await service.downloadWholeReciter(
      reciterId: reciterId,
      onProgress: (done, total) => progress.add((done, total)),
      isCancelled: () async => attempted >= 3,
    );

    expect(attempted, 3);
    expect(progress.last, (3, 114));
    expect(await service.downloadedSurahCount(reciterId), 3);
  });

  test('a second bulk download while one runs is rejected', () async {
    const reciterId = 'concurrent_test';
    final gate = Completer<void>();
    var started = 0;
    service.bulkSurahDownloaderOverride = (id, surah) async {
      started++;
      await gate.future;
      await writeSurah(id, surah);
    };

    final first = service.downloadWholeReciter(
      reciterId: reciterId,
      onProgress: (_, _) {},
      isCancelled: () async => false,
    );
    // Let the first run reach the first surah download (path lookups
    // take several microtasks through the mocked channel).
    for (var i = 0; i < 200 && started == 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(started, 1);
    await expectLater(
      service.downloadWholeReciter(
        reciterId: reciterId,
        onProgress: (_, _) {},
        isCancelled: () async => false,
      ),
      throwsStateError,
    );
    gate.complete();
    await first;
  });
}
