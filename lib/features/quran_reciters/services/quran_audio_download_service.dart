import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ibad_al_rahmann/core/data/quran_audio_index.dart';
import 'package:ibad_al_rahmann/core/helpers/background_resource_download_service.dart';
import 'package:ibad_al_rahmann/features/quran_reciters/data/models/reciter_model.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';

enum AudioDownloadState { notDownloaded, downloading, downloaded }

class QuranAudioDownloadService extends ChangeNotifier {
  static final QuranAudioDownloadService _instance =
      QuranAudioDownloadService._internal();
  factory QuranAudioDownloadService() => _instance;
  QuranAudioDownloadService._internal();

  /// Number of surahs in the Quran; a whole-reciter download covers all of
  /// these, in Mushaf order (1..114).
  static const int totalSurahs = 114;

  // Track download states.
  final Map<String, AudioDownloadState> _states = {};
  // Track download progress (0.0 to 1.0).
  final Map<String, double> _progress = {};

  /// Surahs that failed in the most recent [downloadWholeReciter] run
  /// (empty when the last run had no failures). The progress callback
  /// cannot carry a list — its final call reports `done < total` when
  /// anything failed — so the failed list lives here for the caller (the
  /// Nekhtem screen) to show a "retry the failed surahs" action.
  List<int> get lastBulkDownloadFailedSurahs =>
      List.unmodifiable(_lastBulkFailedSurahs);
  final List<int> _lastBulkFailedSurahs = [];

  bool _bulkDownloadRunning = false;

  /// Test seam: when set, [downloadWholeReciter] calls this instead of
  /// [downloadSurah] for each surah. Production code leaves it null.
  @visibleForTesting
  Future<void> Function(String reciterId, int surahNumber)?
  bulkSurahDownloaderOverride;

  String _getKey(String reciterId, int surahNumber) =>
      '${reciterId}_$surahNumber';

  String _downloadId(String reciterId, int surahNumber) =>
      'quran-audio:$reciterId:$surahNumber';

  AudioDownloadState getState(String reciterId, int surahNumber) =>
      _states[_getKey(reciterId, surahNumber)] ??
      AudioDownloadState.notDownloaded;

  double getProgress(String reciterId, int surahNumber) =>
      _progress[_getKey(reciterId, surahNumber)] ?? 0.0;

  Future<String> getOfflineSurahPath(String reciterId, int surahNumber) async {
    final dir = await getApplicationDocumentsDirectory();
    final offlineDir = Directory('${dir.path}/quran_offline/$reciterId');
    if (!await offlineDir.exists()) {
      await offlineDir.create(recursive: true);
    }
    return '${offlineDir.path}/${surahNumber.toString().padLeft(3, '0')}.mp3';
  }

  Future<void> checkState(String reciterId, int surahNumber) async {
    final key = _getKey(reciterId, surahNumber);
    if (_states[key] == AudioDownloadState.downloading) return;

    final path = await getOfflineSurahPath(reciterId, surahNumber);
    final finalFile = File(path);
    if (!await finalFile.exists()) {
      final completedPath = await BackgroundResourceDownloadService.instance
          .completedPathFor(_downloadId(reciterId, surahNumber));
      if (completedPath != null && completedPath != path) {
        try {
          await File(completedPath).rename(path);
          AppLogger.logEvent(
            'QuranAudioDownload',
            'completed_download_adopted',
            {'reciterId': reciterId, 'surah': surahNumber},
          );
        } catch (e, stack) {
          AppLogger.logFailure(
            'QuranAudioDownload',
            'completed_download_adopt_failed',
            e,
            stack,
            {'reciterId': reciterId, 'surah': surahNumber},
          );
        }
      }
    }
    _states[key] =
        await finalFile.exists() &&
            await ReciterAudioHelper.isValidMp3File(finalFile)
        ? AudioDownloadState.downloaded
        : AudioDownloadState.notDownloaded;
    notifyListeners();
  }

  /// Resolves the streaming/download URL for one surah. The bundled index
  /// covers the 41 built-in reciters; remote reciters merged from the
  /// features-repo catalog resolve through the same metadata the player uses
  /// (features-repo surah.json, cached locally after first load).
  Future<String?> _resolveSurahAudioUrl(
    String reciterId,
    int surahNumber,
  ) async {
    if (QuranAudioIndex.surahData.containsKey(reciterId)) {
      final data = QuranAudioIndex.surahData[reciterId]!;
      final entry = data[surahNumber.toString()];
      final url = entry?['audio_url']?.toString();
      if (url != null && url.isNotEmpty) return url;
    }
    ReciterAudioModel? model;
    for (final candidate in ReciterAudioHelper.availableReciters) {
      if (candidate.folderName == reciterId) {
        model = candidate;
        break;
      }
    }
    if (model == null) {
      AppLogger.logEvent('QuranAudioDownload', 'audio_url_unresolved', {
        'reciterId': reciterId,
        'surah': surahNumber,
        'reason': 'reciter_not_in_catalog',
      });
      return null;
    }
    try {
      final surahs = await ReciterAudioHelper.getSurahs(model)
          .timeout(const Duration(seconds: 15));
      final url = surahs[surahNumber]?.audioUrl;
      if (url == null || url.isEmpty) {
        AppLogger.logEvent('QuranAudioDownload', 'audio_url_unresolved', {
          'reciterId': reciterId,
          'surah': surahNumber,
          'reason': 'catalog_entry_missing',
        });
        return null;
      }
      return url;
    } catch (e, stack) {
      AppLogger.logFailure(
        'QuranAudioDownload',
        'audio_url_resolve_failed',
        e,
        stack,
        {'reciterId': reciterId, 'surah': surahNumber},
      );
      return null;
    }
  }

  Future<void> downloadSurah(String reciterId, int surahNumber) async {
    final key = _getKey(reciterId, surahNumber);
    if (_states[key] == AudioDownloadState.downloading ||
        _states[key] == AudioDownloadState.downloaded) {
      return;
    }

    final audioUrl = await _resolveSurahAudioUrl(reciterId, surahNumber);
    if (audioUrl == null || audioUrl.isEmpty) {
      // No known source for this reciter/surah. Fail fast instead of
      // fabricating a tarteel URL: a folder name is never a valid tarteel
      // slug, so the old fallback always 404d after a wasted download
      // attempt (and remote reciters could never download at all).
      AppLogger.logEvent('QuranAudioDownload', 'surah_download_skipped', {
        'reciterId': reciterId,
        'surah': surahNumber,
        'reason': 'no_audio_url',
      });
      return;
    }

    _states[key] = AudioDownloadState.downloading;
    _progress[key] = 0.0;
    notifyListeners();
    AppLogger.logEvent('QuranAudioDownload', 'surah_download_started', {
      'reciterId': reciterId,
      'surah': surahNumber,
    });

    final path = await getOfflineSurahPath(reciterId, surahNumber);
    final tempPath = '$path.tmp';
    try {
      final downloadedPath = await BackgroundResourceDownloadService.instance
          .downloadToPath(
            id: _downloadId(reciterId, surahNumber),
            url: audioUrl,
            destinationPath: tempPath,
            displayName: 'تلاوة السورة $surahNumber',
            onProgress: (progress) {
              _progress[key] = progress;
              notifyListeners();
            },
          );
      final tempFile = File(downloadedPath);
      if (!await tempFile.exists() ||
          !await ReciterAudioHelper.isValidMp3File(tempFile)) {
        throw StateError('empty_audio_download');
      }
      await tempFile.rename(path);

      _states[key] = AudioDownloadState.downloaded;
      _progress.remove(key);
      notifyListeners();
      AppLogger.logEvent('QuranAudioDownload', 'surah_download_finished', {
        'reciterId': reciterId,
        'surah': surahNumber,
        'outcome': 'downloaded',
      });
    } catch (error, stack) {
      AppLogger.logFailure(
        'QuranAudioDownload',
        'surah_download_failed',
        error,
        stack,
        {'reciterId': reciterId, 'surah': surahNumber},
      );
      _states[key] = AudioDownloadState.notDownloaded;
      _progress.remove(key);
      try {
        if (await File(tempPath).exists()) await File(tempPath).delete();
      } catch (e, cleanupStack) {
        AppLogger.logFailure(
          'QuranAudioDownload',
          'surah_download_cleanup_failed',
          e,
          cleanupStack,
          {'reciterId': reciterId, 'surah': surahNumber},
        );
      }
      notifyListeners();
    }
  }

  Future<void> deleteSurah(String reciterId, int surahNumber) async {
    final key = _getKey(reciterId, surahNumber);
    try {
      await BackgroundResourceDownloadService.instance.cancel(
        _downloadId(reciterId, surahNumber),
      );
      final path = await getOfflineSurahPath(reciterId, surahNumber);
      var deleted = 0;
      for (final candidate in [path, '$path.tmp']) {
        final file = File(candidate);
        if (await file.exists()) {
          await file.delete();
          deleted++;
        }
      }
      _states[key] = AudioDownloadState.notDownloaded;
      _progress.remove(key);
      notifyListeners();
      AppLogger.logEvent('QuranAudioDownload', 'surah_download_deleted', {
        'reciterId': reciterId,
        'surah': surahNumber,
        'filesDeleted': deleted,
      });
    } catch (e, stack) {
      AppLogger.logFailure(
        'QuranAudioDownload',
        'surah_download_delete_failed',
        e,
        stack,
        {'reciterId': reciterId, 'surah': surahNumber},
      );
      rethrow;
    }
  }

  /// How many of the 114 surahs are already offline for [reciterId].
  /// Ground truth is the downloaded file itself: a surah counts only when
  /// its offline file exists and is non-empty (a 0-byte file is a failed
  /// download, not a downloaded surah).
  Future<int> downloadedSurahCount(String reciterId) async {
    final dir = await getApplicationDocumentsDirectory();
    var count = 0;
    for (var surah = 1; surah <= totalSurahs; surah++) {
      final file = File(
        '${dir.path}/quran_offline/$reciterId/${surah.toString().padLeft(3, '0')}.mp3',
      );
      if (await file.exists() && await file.length() > 0) count++;
    }
    return count;
  }

  /// Estimates the remaining whole-reciter download for [reciterId]:
  /// how many surahs are still missing and approximately how many
  /// bytes they will take. Shown to the user with a confirmation
  /// before a bulk download starts (a whole reciter is hundreds of
  /// MB; it must never start silently).
  ///
  /// The estimate is measured, not invented: up to three missing
  /// surahs (preferring long ones, for a stable ratio) are HEAD-
  /// requested and their real Content-Length is scaled by the bundled
  /// index durations of all missing surahs. When HEAD is unavailable
  /// it falls back to the average size of already-downloaded surahs.
  /// `estimatedBytes` is null only when neither measurement worked —
  /// the caller must then say the size is unknown, not guess.
  Future<({int remaining, int? estimatedBytes})> estimateWholeReciterDownload(
    String reciterId,
  ) async {
    final dir = await getApplicationDocumentsDirectory();
    final missing = <int>[];
    var downloadedBytes = 0;
    var downloadedCount = 0;
    for (var surah = 1; surah <= totalSurahs; surah++) {
      final file = File(
        '${dir.path}/quran_offline/$reciterId/${surah.toString().padLeft(3, '0')}.mp3',
      );
      if (await file.exists() && await file.length() > 0) {
        downloadedBytes += await file.length();
        downloadedCount++;
      } else {
        missing.add(surah);
      }
    }
    if (missing.isEmpty) return (remaining: 0, estimatedBytes: 0);

    // Durations from the bundled index (built-in reciters). Remote
    // reciters have no index durations; the per-surah average below
    // covers them.
    final index = QuranAudioIndex.surahData[reciterId];
    int durationOf(int surah) {
      final raw = index?[surah.toString()]?['duration'];
      return raw is num ? raw.toInt() : 0;
    }

    final missingDuration = missing.fold<int>(
      0,
      (sum, surah) => sum + durationOf(surah),
    );

    // Sample HEAD requests on the longest missing surahs.
    if (missingDuration > 0) {
      final byDuration = [...missing]
        ..sort((a, b) => durationOf(b).compareTo(durationOf(a)));
      var sampledBytes = 0;
      var sampledDuration = 0;
      for (final surah in byDuration.take(3)) {
        final url = await _resolveSurahAudioUrl(reciterId, surah);
        if (url == null) continue;
        final length = await _headContentLength(url);
        if (length != null && length > 0 && durationOf(surah) > 0) {
          sampledBytes += length;
          sampledDuration += durationOf(surah);
        }
      }
      if (sampledBytes > 0 && sampledDuration > 0) {
        final bytesPerSecond = sampledBytes / sampledDuration;
        return (
          remaining: missing.length,
          estimatedBytes: (bytesPerSecond * missingDuration).round(),
        );
      }
    }

    // Fallback: average size of the surahs already on disk.
    if (downloadedCount > 0) {
      final average = downloadedBytes / downloadedCount;
      return (
        remaining: missing.length,
        estimatedBytes: (average * missing.length).round(),
      );
    }

    return (remaining: missing.length, estimatedBytes: null);
  }

  Future<int?> _headContentLength(String url) async {
    final client = HttpClient();
    try {
      final request = await client
          .headUrl(Uri.parse(url))
          .timeout(const Duration(seconds: 10));
      final response = await request.close().timeout(
        const Duration(seconds: 10),
      );
      await response.drain<void>();
      final length = response.contentLength;
      return length > 0 ? length : null;
    } catch (e, stack) {
      AppLogger.logFailure(
        'QuranAudioDownload',
        'audio_size_probe_failed',
        e,
        stack,
      );
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Downloads all 114 surahs for [reciterId], sequentially, reusing the
  /// existing per-surah download ([downloadSurah] + the background
  /// download service, so each surah keeps its own notification and the
  /// batch survives the app going to the background).
  ///
  /// Behaviour:
  /// * Surahs already downloaded are skipped and counted as done — nothing
  ///   is re-downloaded, so resuming a partial batch costs no bandwidth.
  /// * If one surah fails (no audio URL, network error, disk-full write,
  ///   …) it is recorded in [lastBulkDownloadFailedSurahs] and the batch
  ///   continues with the rest; one failure never aborts the whole batch.
  /// * [onProgress] is called after every surah with the running count of
  ///   surahs done (skipped + newly downloaded), and once more with the
  ///   count reached if the run is cancelled. A finished run therefore
  ///   ends with `onProgress(done, 114)` where `done < 114` means
  ///   `114 - done` surahs failed — see [lastBulkDownloadFailedSurahs].
  /// * [isCancelled] is checked before every surah, so cancellation stops
  ///   the batch promptly between surahs; a surah already in flight is
  ///   allowed to finish (its file, if complete, counts as done).
  /// * Only one bulk download may run at a time; a second call while one
  ///   is running throws [StateError]. Nothing is downloaded that the
  ///   user did not ask for — this downloads exactly this reciter's 114
  ///   surahs, nothing else.
  Future<void> downloadWholeReciter({
    required String reciterId,
    required void Function(int done, int total) onProgress,
    required Future<bool> Function() isCancelled,
  }) async {
    if (_bulkDownloadRunning) {
      AppLogger.logEvent('QuranAudioDownload', 'bulk_download_skipped', {
        'reciterId': reciterId,
        'reason': 'already_running',
      });
      throw StateError('A whole-reciter download is already running.');
    }
    _bulkDownloadRunning = true;
    _lastBulkFailedSurahs.clear();
    var done = 0;
    AppLogger.logEvent('QuranAudioDownload', 'bulk_download_started', {
      'reciterId': reciterId,
      'total': totalSurahs,
    });
    try {
      for (var surah = 1; surah <= totalSurahs; surah++) {
        if (await isCancelled()) {
          onProgress(done, totalSurahs);
          AppLogger.logEvent('QuranAudioDownload', 'bulk_download_cancelled', {
            'reciterId': reciterId,
            'done': done,
            'failed': _lastBulkFailedSurahs.length,
          });
          return;
        }
        final path = await getOfflineSurahPath(reciterId, surah);
        if (await _isValidOfflineFile(path)) {
          done++;
          _states[_getKey(reciterId, surah)] = AudioDownloadState.downloaded;
        } else {
          try {
            await _downloadOneSurahForBulk(reciterId, surah);
          } catch (e, stack) {
            AppLogger.logFailure(
              'QuranAudioDownload',
              'bulk_surah_download_failed',
              e,
              stack,
              {'reciterId': reciterId, 'surah': surah},
            );
          }
          if (await _isValidOfflineFile(path)) {
            done++;
            _states[_getKey(reciterId, surah)] = AudioDownloadState.downloaded;
          } else {
            _states[_getKey(reciterId, surah)] =
                AudioDownloadState.notDownloaded;
            _lastBulkFailedSurahs.add(surah);
          }
        }
        notifyListeners();
        onProgress(done, totalSurahs);
        if (await isCancelled()) {
          AppLogger.logEvent('QuranAudioDownload', 'bulk_download_cancelled', {
            'reciterId': reciterId,
            'done': done,
            'failed': _lastBulkFailedSurahs.length,
          });
          return;
        }
      }
      AppLogger.logEvent('QuranAudioDownload', 'bulk_download_finished', {
        'reciterId': reciterId,
        'done': done,
        'failed': _lastBulkFailedSurahs.length,
        'failedSurahs': _lastBulkFailedSurahs.join(','),
      });
    } finally {
      _bulkDownloadRunning = false;
    }
  }

  Future<bool> _isValidOfflineFile(String path) async {
    final file = File(path);
    return await file.exists() && await file.length() > 0;
  }

  Future<void> _downloadOneSurahForBulk(
    String reciterId,
    int surahNumber,
  ) async {
    final override = bulkSurahDownloaderOverride;
    if (override != null) {
      await override(reciterId, surahNumber);
      return;
    }
    // Clear a stale in-memory 'downloaded' state when the file is gone,
    // otherwise downloadSurah would no-op and the surah would be missed.
    final key = _getKey(reciterId, surahNumber);
    if (_states[key] == AudioDownloadState.downloaded) {
      _states[key] = AudioDownloadState.notDownloaded;
    }
    await downloadSurah(reciterId, surahNumber);
  }
}
