import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:ibad_al_rahmann/core/helpers/background_resource_download_service.dart';

/// Downloads [url] to [destinationPath] and returns the downloaded path.
/// Matches [BackgroundResourceDownloadService.downloadToPath]; injectable so
/// cache behaviour can be tested without the native downloader.
typedef QuranVideoAudioDownloader =
    Future<String> Function({
      required String id,
      required String url,
      required String destinationPath,
      required String displayName,
      void Function(double progress)? onProgress,
    });

/// Resolves the persistent cache root directory. Injectable for tests.
typedef QuranVideoAudioCacheRootResolver = Future<Directory> Function();

class QuranVideoCachedAudio {
  const QuranVideoCachedAudio({required this.file, required this.fromCache});

  final File file;

  /// True when an already-downloaded file was reused and nothing was
  /// fetched over the network.
  final bool fromCache;
}

/// Persistent on-disk cache for the recitation audio Quran video export
/// downloads.
///
/// Audio is downloaded once and kept in the application-support directory
/// (which, unlike the temporary directory, the OS does not purge), keyed by
/// reciter + surah + ayah (or full surah) + a hash of the source URL, so a
/// retry after a failed export — or any later export of the same ayahs with
/// the same reciter — reuses the files instead of downloading them again.
/// The URL hash covers scheme/host/path, which is where quality variants
/// live (e.g. `Alafasy_64kbps` vs `Alafasy_128kbps`); the query string is
/// ignored so rotating signed-URL tokens do not defeat the cache.
///
/// Downloads land in a sibling `<file>.part` first and are renamed onto the
/// cache path only after the transfer completes and the result validates,
/// so a partial or failed download can never poison the cache: the cache
/// path only ever holds a complete file. The deterministic `.part` path
/// also lets the background downloader resume an interrupted transfer.
class QuranVideoAudioCache {
  QuranVideoAudioCache({
    QuranVideoAudioDownloader? downloader,
    QuranVideoAudioCacheRootResolver? rootResolver,
  }) : _downloader = downloader ?? _backgroundDownload,
       _rootResolver = rootResolver ?? _defaultRoot;

  final QuranVideoAudioDownloader _downloader;
  final QuranVideoAudioCacheRootResolver _rootResolver;

  /// In-flight downloads by cache path, so concurrent requests for the same
  /// ayah share one transfer instead of racing on the same `.part` file.
  final Map<String, Future<QuranVideoCachedAudio>> _inFlight = {};

  static Future<String> _backgroundDownload({
    required String id,
    required String url,
    required String destinationPath,
    required String displayName,
    void Function(double progress)? onProgress,
  }) {
    return BackgroundResourceDownloadService.instance.downloadToPath(
      id: id,
      url: url,
      destinationPath: destinationPath,
      displayName: displayName,
      onProgress: onProgress,
    );
  }

  static Future<Directory> _defaultRoot() async {
    final supportDirectory = await getApplicationSupportDirectory();
    return Directory(p.join(supportDirectory.path, 'quran_video_audio_cache'));
  }

  /// The cache file for one ayah's audio. Pure path computation (plus
  /// resolving the cache root); does not touch the network or create files.
  Future<File> ayahAudioFile({
    required String reciterId,
    required int surahNumber,
    required int ayahNumber,
    required String url,
  }) async {
    final directory = await _reciterSurahDirectory(reciterId, surahNumber);
    final name =
        'ayah_${_pad3(surahNumber)}_${_pad3(ayahNumber)}'
        '_${sourceVariantKey(url)}${_extensionFor(url)}';
    return File(p.join(directory.path, name));
  }

  /// The cache file for a full-surah recording. See [ayahAudioFile].
  Future<File> fullSurahAudioFile({
    required String reciterId,
    required int surahNumber,
    required String url,
  }) async {
    final directory = await _reciterSurahDirectory(reciterId, surahNumber);
    final name = 'full_surah_${sourceVariantKey(url)}${_extensionFor(url)}';
    return File(p.join(directory.path, name));
  }

  /// Returns the cached ayah audio, downloading it first only when no valid
  /// cached file exists.
  Future<QuranVideoCachedAudio> ensureAyahAudio({
    required String reciterId,
    required int surahNumber,
    required int ayahNumber,
    required String url,
    required String downloadId,
    required String displayName,
    void Function(double progress)? onProgress,
  }) async {
    final file = await ayahAudioFile(
      reciterId: reciterId,
      surahNumber: surahNumber,
      ayahNumber: ayahNumber,
      url: url,
    );
    return _ensure(
      file: file,
      url: url,
      downloadId: downloadId,
      displayName: displayName,
      onProgress: onProgress,
    );
  }

  /// Returns the cached full-surah audio, downloading it first only when no
  /// valid cached file exists.
  Future<QuranVideoCachedAudio> ensureFullSurahAudio({
    required String reciterId,
    required int surahNumber,
    required String url,
    required String downloadId,
    required String displayName,
    void Function(double progress)? onProgress,
  }) async {
    final file = await fullSurahAudioFile(
      reciterId: reciterId,
      surahNumber: surahNumber,
      url: url,
    );
    return _ensure(
      file: file,
      url: url,
      downloadId: downloadId,
      displayName: displayName,
      onProgress: onProgress,
    );
  }

  Future<QuranVideoCachedAudio> _ensure({
    required File file,
    required String url,
    required String downloadId,
    required String displayName,
    void Function(double progress)? onProgress,
  }) {
    final pending = _inFlight[file.path];
    if (pending != null) {
      return pending.then((result) {
        onProgress?.call(1);
        return result;
      });
    }
    final future = _ensureInternal(
      file: file,
      url: url,
      downloadId: downloadId,
      displayName: displayName,
      onProgress: onProgress,
    );
    _inFlight[file.path] = future;
    return future.whenComplete(() {
      if (identical(_inFlight[file.path], future)) {
        _inFlight.remove(file.path);
      }
    });
  }

  Future<QuranVideoCachedAudio> _ensureInternal({
    required File file,
    required String url,
    required String downloadId,
    required String displayName,
    void Function(double progress)? onProgress,
  }) async {
    if (await isValidCachedAudioFile(file)) {
      onProgress?.call(1);
      return QuranVideoCachedAudio(file: file, fromCache: true);
    }
    // A zero-byte or otherwise invalid file at the cache path is poison
    // (e.g. an error page saved by an older build); remove it so the fresh
    // download can be renamed into place and later retries stay clean.
    await _deleteQuietly(file);
    await file.parent.create(recursive: true);

    final partFile = File('${file.path}.part');
    // On transfer failure the .part file is deliberately left behind: it is
    // not at the cache path, so it cannot be mistaken for complete audio,
    // and the background downloader can resume from it on the next attempt.
    final downloadedPath = await _downloader(
      id: downloadId,
      url: url,
      destinationPath: partFile.path,
      displayName: displayName,
      onProgress: onProgress,
    );
    final downloaded = File(downloadedPath);
    if (!await isValidCachedAudioFile(downloaded)) {
      await _deleteQuietly(downloaded);
      await _deleteQuietly(partFile);
      throw const BackgroundResourceDownloadException(
        'اكتمل التنزيل دون إنشاء ملف صوتي صالح.',
      );
    }
    if (p.normalize(downloaded.path) != p.normalize(file.path)) {
      try {
        // Same directory, so this rename is atomic: the cache path appears
        // only once the complete file is in place.
        await downloaded.rename(file.path);
      } on FileSystemException {
        // Another writer may have populated the cache meanwhile; prefer a
        // valid file already at the cache path over failing the export.
        if (!await isValidCachedAudioFile(file)) rethrow;
        await _deleteQuietly(downloaded);
        onProgress?.call(1);
        return QuranVideoCachedAudio(file: file, fromCache: true);
      }
    }
    onProgress?.call(1);
    return QuranVideoCachedAudio(file: file, fromCache: false);
  }

  /// A cached file is reusable when it exists, is non-empty, and does not
  /// start like a text error page (HTML/JSON) saved in place of audio.
  /// Audio containers never start with `<`, `{`, or `[`, so this rejects
  /// poisoned entries without risking valid recordings.
  static Future<bool> isValidCachedAudioFile(File file) async {
    try {
      if (!await file.exists() || await file.length() == 0) return false;
      final handle = await file.open();
      try {
        final header = await handle.read(64);
        for (final byte in header) {
          // Skip a UTF-8 BOM and leading whitespace before sniffing.
          if (byte == 0xEF || byte == 0xBB || byte == 0xBF) continue;
          if (byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D) {
            continue;
          }
          return byte != 0x3C && byte != 0x7B && byte != 0x5B; // < { [
        }
        return false;
      } finally {
        await handle.close();
      }
    } catch (_) {
      return false;
    }
  }

  /// Stable key for the source/quality variant of [url]: scheme, host, and
  /// path (query and fragment ignored, see class doc).
  static String sourceVariantKey(String url) {
    final uri = Uri.tryParse(url.trim());
    final identity = uri == null
        ? url.trim()
        : '${uri.scheme}://${uri.host}${uri.path}';
    return sha256.convert(utf8.encode(identity)).toString().substring(0, 16);
  }

  Future<Directory> _reciterSurahDirectory(
    String reciterId,
    int surahNumber,
  ) async {
    final root = await _rootResolver();
    return Directory(
      p.join(root.path, _sanitizeSegment(reciterId), _pad3(surahNumber)),
    );
  }

  static String _pad3(int value) => value.toString().padLeft(3, '0');

  static String _sanitizeSegment(String value) {
    final sanitized = value.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return sanitized.isEmpty ? 'unknown-reciter' : sanitized;
  }

  static String _extensionFor(String url) {
    final uri = Uri.tryParse(url.trim());
    final extension = p.extension(uri?.path ?? '').toLowerCase();
    const supported = {'.mp3', '.m4a', '.aac', '.ogg', '.opus', '.wav'};
    return supported.contains(extension) ? extension : '.mp3';
  }

  static Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Best effort; a leftover invalid file is re-checked next attempt.
    }
  }
}
