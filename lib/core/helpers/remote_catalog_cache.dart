import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../services/app_logger.dart';
import 'cache_helper.dart';

/// Shared persistent cache for small remote JSON catalogs.
///
/// Several features read different sections of the same `app_config.json`.
/// This cache makes those reads share one in-flight request, keeps the last
/// successful response for offline launches, and lets startup warm every
/// catalog without making any screen responsible for being visited first.
class RemoteCatalogCache {
  RemoteCatalogCache._();

  static const appConfigUrl =
      'https://raw.githubusercontent.com/yousofahmad/ibad-alrahman-features/'
      'source/import-qul-resources/app_config.json';
  static const appConfigCacheKey = 'remote_catalog_app_config_import_v1';

  static final Map<String, dynamic> _memory = {};
  static final Map<String, Future<dynamic>> _inFlight = {};

  /// Offline negative cache: without it every startup/feature touch
  /// retried the same raw-GitHub catalog seconds apart while offline
  /// (2026-12-29 log). Failures back off exponentially (15m -> 6h
  /// cap), persisted so background isolates/process restarts honour
  /// it too; a success clears it immediately.
  static const Duration initialFailureBackoff = Duration(minutes: 15);
  static const Duration maxFailureBackoff = Duration(hours: 6);

  @visibleForTesting
  static Duration failureBackoffFor(int consecutiveFailures) {
    var minutes = initialFailureBackoff.inMinutes;
    for (
      var i = 1;
      i < consecutiveFailures && minutes < maxFailureBackoff.inMinutes;
      i++
    ) {
      minutes *= 2;
    }
    return Duration(
      minutes: minutes > maxFailureBackoff.inMinutes
          ? maxFailureBackoff.inMinutes
          : minutes,
    );
  }

  static String _failureKey(String cacheKey) =>
      'remote_catalog_failure_$cacheKey';

  static bool _inFailureBackoff(String cacheKey) {
    try {
      final raw = CacheHelper.prefs.getString(_failureKey(cacheKey));
      if (raw == null) return false;
      final parts = raw.split('|');
      final failedAtMs = int.tryParse(parts.first) ?? 0;
      final failures = parts.length > 1 ? int.tryParse(parts[1]) ?? 1 : 1;
      final retryAt = DateTime.fromMillisecondsSinceEpoch(failedAtMs)
          .add(failureBackoffFor(failures));
      return DateTime.now().isBefore(retryAt);
    } catch (_) {
      return false;
    }
  }

  static Future<void> _recordFailure(String cacheKey) async {
    try {
      final raw = CacheHelper.prefs.getString(_failureKey(cacheKey));
      final previous = raw == null
          ? 0
          : int.tryParse(raw.split('|').elementAtOrNull(1) ?? '') ?? 0;
      await CacheHelper.prefs.setString(
        _failureKey(cacheKey),
        '${DateTime.now().millisecondsSinceEpoch}|${previous + 1}',
      );
    } catch (_) {}
  }

  static Future<void> _clearFailure(String cacheKey) async {
    try {
      await CacheHelper.prefs.remove(_failureKey(cacheKey));
    } catch (_) {}
  }

  /// Returns the last successful decoded catalog, if one is cached.
  ///
  /// This is synchronous because [CacheHelper] is initialized before the
  /// first frame; it therefore makes full catalogs available immediately on
  /// subsequent launches, including offline launches.
  static dynamic cached(String cacheKey) {
    if (_memory.containsKey(cacheKey)) return _memory[cacheKey];
    try {
      final raw = CacheHelper.prefs.getString(cacheKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = json.decode(raw);
      if (decoded is! Map && decoded is! List) {
        AppLogger.logEvent('Catalog', 'catalog_cache_rejected', {
          'cache_key': cacheKey,
          'reason': 'invalid_payload',
        });
        return null;
      }
      _memory[cacheKey] = decoded;
      return decoded;
    } catch (e, stack) {
      AppLogger.logFailure('Catalog', 'catalog_cache_read_failed', e, stack, {
        'cache_key': cacheKey,
      });
      return null;
    }
  }

  /// Refreshes [url], sharing one request between concurrent callers.
  ///
  /// A failed/invalid refresh returns the cached value (or null) instead of
  /// throwing, so catalog warming can safely run fire-and-forget at startup.
  static Future<dynamic> refresh({
    required String url,
    required String cacheKey,
    Dio? client,
    bool force = false,
  }) {
    final existing = _inFlight[url];
    if (existing != null) return existing;
    if (!force && _inFailureBackoff(cacheKey)) {
      AppLogger.logEvent('Catalog', 'catalog_refresh_skipped', {
        'cache_key': cacheKey,
        'reason': 'offline_failure_backoff',
        'fallback': cached(cacheKey) != null ? 'cache' : 'defaults',
      });
      return Future.value(cached(cacheKey));
    }

    late final Future<dynamic> request;
    request = _refresh(url: url, cacheKey: cacheKey, client: client)
        .whenComplete(() {
          if (identical(_inFlight[url], request)) {
            _inFlight.remove(url);
          }
        });
    _inFlight[url] = request;
    return request;
  }

  static Future<dynamic> _refresh({
    required String url,
    required String cacheKey,
    Dio? client,
  }) async {
    try {
      final dio =
          client ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 15),
            ),
          );
      final response = await dio.get<dynamic>(url);
      if (response.statusCode != 200) {
        await _recordFailure(cacheKey);
        AppLogger.logEvent('Catalog', 'catalog_refresh_failed', {
          'cache_key': cacheKey,
          'reason': 'http_${response.statusCode}',
          'fallback': cached(cacheKey) != null ? 'cache' : 'defaults',
        });
        return cached(cacheKey);
      }

      final decoded = response.data is String
          ? json.decode(response.data as String)
          : response.data;
      if (decoded is! Map && decoded is! List) {
        await _recordFailure(cacheKey);
        AppLogger.logEvent('Catalog', 'catalog_refresh_failed', {
          'cache_key': cacheKey,
          'reason': 'invalid_payload',
          'fallback': cached(cacheKey) != null ? 'cache' : 'defaults',
        });
        return cached(cacheKey);
      }

      await _clearFailure(cacheKey);
      _memory[cacheKey] = decoded;
      try {
        await CacheHelper.prefs.setString(cacheKey, json.encode(decoded));
      } catch (e, stack) {
        // The in-memory catalog is still usable for this launch.
        AppLogger.logFailure(
          'Catalog',
          'catalog_cache_write_failed',
          e,
          stack,
          {'cache_key': cacheKey},
        );
      }
      return decoded;
    } catch (e, stack) {
      await _recordFailure(cacheKey);
      AppLogger.logFailure('Catalog', 'catalog_refresh_failed', e, stack, {
        'cache_key': cacheKey,
        'fallback': cached(cacheKey) != null ? 'cache' : 'defaults',
      });
      return cached(cacheKey);
    }
  }

  @visibleForTesting
  static void resetForTesting() {
    _memory.clear();
    _inFlight.clear();
  }
}
