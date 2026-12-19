import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/background_resource_download_service.dart';
import 'package:ibad_al_rahmann/features/quran_video/services/quran_video_audio_cache.dart';

/// Fake downloader: records calls and writes canned bytes to the requested
/// destination, exactly where the real background downloader would.
class _FakeDownloader {
  List<int> bytes = const [0x49, 0x44, 0x33, 1, 2, 3];
  int calls = 0;
  final List<String> destinations = [];

  /// When set, the next call writes [partialBytes] then throws, simulating
  /// a transfer that dies mid-download.
  bool failNextWithPartial = false;
  List<int> partialBytes = const [0x49, 0x44];

  Future<String> call({
    required String id,
    required String url,
    required String destinationPath,
    required String displayName,
    void Function(double progress)? onProgress,
  }) async {
    calls++;
    destinations.add(destinationPath);
    final file = File(destinationPath);
    await file.parent.create(recursive: true);
    if (failNextWithPartial) {
      failNextWithPartial = false;
      await file.writeAsBytes(partialBytes, flush: true);
      throw const BackgroundResourceDownloadException('network died');
    }
    onProgress?.call(0.5);
    await file.writeAsBytes(bytes, flush: true);
    onProgress?.call(1);
    return destinationPath;
  }
}

void main() {
  late Directory root;
  late _FakeDownloader downloader;

  QuranVideoAudioCache cache() => QuranVideoAudioCache(
    downloader: downloader.call,
    rootResolver: () async => root,
  );

  const url = 'https://cdn.example.com/Alafasy_128kbps/001001.mp3';

  Future<QuranVideoCachedAudio> ensureAyah(
    QuranVideoAudioCache audioCache, {
    String reciterId = 'alafasy',
    int surah = 1,
    int ayah = 1,
    String source = url,
    void Function(double)? onProgress,
  }) {
    return audioCache.ensureAyahAudio(
      reciterId: reciterId,
      surahNumber: surah,
      ayahNumber: ayah,
      url: source,
      downloadId: 'quran-video:$reciterId:$surah:$ayah',
      displayName: 'test ayah',
      onProgress: onProgress,
    );
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('quran_video_cache_test_');
    downloader = _FakeDownloader();
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  test('downloads once; retry (new cache instance) reuses the file', () async {
    final first = await ensureAyah(cache());
    expect(first.fromCache, isFalse);
    expect(downloader.calls, 1);
    expect(await first.file.readAsBytes(), downloader.bytes);
    // The download must land in a .part sibling, never directly on the
    // cache path, so a partial transfer cannot poison the cache.
    expect(downloader.destinations.single, '${first.file.path}.part');
    expect(await File('${first.file.path}.part').exists(), isFalse);

    // Simulate export failure + retry after an app restart: a brand-new
    // cache instance over the same persistent root must not redownload.
    final progress = <double>[];
    final retry = await ensureAyah(cache(), onProgress: progress.add);
    expect(retry.fromCache, isTrue);
    expect(retry.file.path, first.file.path);
    expect(downloader.calls, 1);
    expect(progress, [1]);
  });

  test('cache key separates reciter, ayah, and source quality', () async {
    final audioCache = cache();
    await ensureAyah(audioCache);
    await ensureAyah(audioCache, reciterId: 'husary');
    await ensureAyah(audioCache, ayah: 2);
    await ensureAyah(
      audioCache,
      source: 'https://cdn.example.com/Alafasy_64kbps/001001.mp3',
    );
    expect(downloader.calls, 4);

    // Same source with a rotated signed-URL query is the same cache entry.
    final signed = await ensureAyah(audioCache, source: '$url?token=abc123');
    expect(signed.fromCache, isTrue);
    expect(downloader.calls, 4);
  });

  test(
    'partial download failure leaves no cache file; retry succeeds',
    () async {
      downloader.failNextWithPartial = true;
      final audioCache = cache();
      await expectLater(
        ensureAyah(audioCache),
        throwsA(isA<BackgroundResourceDownloadException>()),
      );

      final cacheFile = await audioCache.ayahAudioFile(
        reciterId: 'alafasy',
        surahNumber: 1,
        ayahNumber: 1,
        url: url,
      );
      expect(
        await cacheFile.exists(),
        isFalse,
        reason: 'partial bytes must never appear at the cache path',
      );

      final retry = await ensureAyah(cache());
      expect(retry.fromCache, isFalse);
      expect(await retry.file.readAsBytes(), downloader.bytes);
      expect(downloader.calls, 2);

      // And after the successful retry it is cached for good.
      final third = await ensureAyah(cache());
      expect(third.fromCache, isTrue);
      expect(downloader.calls, 2);
    },
  );

  test('zero-byte and error-page cache entries are replaced', () async {
    final audioCache = cache();
    final cacheFile = await audioCache.ayahAudioFile(
      reciterId: 'alafasy',
      surahNumber: 1,
      ayahNumber: 1,
      url: url,
    );
    await cacheFile.parent.create(recursive: true);

    await cacheFile.writeAsBytes(const []);
    var result = await ensureAyah(audioCache);
    expect(result.fromCache, isFalse);
    expect(downloader.calls, 1);

    await cacheFile.writeAsString('<html><body>404 Not Found</body></html>');
    result = await ensureAyah(cache());
    expect(result.fromCache, isFalse);
    expect(downloader.calls, 2);
    expect(await result.file.readAsBytes(), downloader.bytes);
  });

  test('invalid downloaded content is not renamed into the cache', () async {
    downloader.bytes = '<html>error</html>'.codeUnits;
    final audioCache = cache();
    await expectLater(
      ensureAyah(audioCache),
      throwsA(isA<BackgroundResourceDownloadException>()),
    );
    final cacheFile = await audioCache.ayahAudioFile(
      reciterId: 'alafasy',
      surahNumber: 1,
      ayahNumber: 1,
      url: url,
    );
    expect(await cacheFile.exists(), isFalse);
    expect(await File('${cacheFile.path}.part').exists(), isFalse);

    downloader.bytes = const [0x49, 0x44, 0x33, 9, 9];
    final retry = await ensureAyah(cache());
    expect(retry.fromCache, isFalse);
    expect(await retry.file.readAsBytes(), downloader.bytes);
  });

  test('full-surah audio is cached persistently too', () async {
    Future<QuranVideoCachedAudio> ensureSurah(QuranVideoAudioCache c) {
      return c.ensureFullSurahAudio(
        reciterId: 'alafasy',
        surahNumber: 2,
        url: 'https://cdn.example.com/surah/002.mp3',
        downloadId: 'quran-video:alafasy:2:full-surah',
        displayName: 'test surah',
      );
    }

    final first = await ensureSurah(cache());
    expect(first.fromCache, isFalse);
    final retry = await ensureSurah(cache());
    expect(retry.fromCache, isTrue);
    expect(retry.file.path, first.file.path);
    expect(downloader.calls, 1);
  });

  test('concurrent requests for the same ayah share one download', () async {
    final gate = Completer<void>();
    var calls = 0;
    final audioCache = QuranVideoAudioCache(
      rootResolver: () async => root,
      downloader:
          ({
            required id,
            required url,
            required destinationPath,
            required displayName,
            onProgress,
          }) async {
            calls++;
            await gate.future;
            final file = File(destinationPath);
            await file.parent.create(recursive: true);
            await file.writeAsBytes(const [0x49, 0x44, 0x33], flush: true);
            return destinationPath;
          },
    );

    final first = ensureAyah(audioCache);
    final second = ensureAyah(audioCache);
    gate.complete();
    final results = await Future.wait([first, second]);
    expect(calls, 1);
    expect(results[0].file.path, results[1].file.path);
  });

  test('sourceVariantKey ignores query but keeps quality path', () {
    expect(
      QuranVideoAudioCache.sourceVariantKey('$url?token=x'),
      QuranVideoAudioCache.sourceVariantKey(url),
    );
    expect(
      QuranVideoAudioCache.sourceVariantKey(
        'https://cdn.example.com/Alafasy_64kbps/001001.mp3',
      ),
      isNot(QuranVideoAudioCache.sourceVariantKey(url)),
    );
  });
}
