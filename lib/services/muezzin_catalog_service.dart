import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:ibad_al_rahmann/core/helpers/remote_catalog_cache.dart';

/// Remote muezzin catalog, warmed at startup and cached for offline use.
///
/// The selection screen keeps its bundled defaults as fallback; this service
/// only supplies the remote list/name lookup so other screens (for example
/// prayer times) can resolve newly added muezzins without visiting the
/// selection screen first.
class MuezzinCatalogService {
  MuezzinCatalogService._();

  static const String _url =
      'https://raw.githubusercontent.com/yousofahmad/ibad-alrahman-features/'
      'main/app_config.json';
  static const String _cacheKey = 'remote_catalog_muezzins_main_v1';

  static final ValueNotifier<List<Map<String, dynamic>>> categoriesNotifier =
      ValueNotifier<List<Map<String, dynamic>>>(const []);
  static Future<List<Map<String, dynamic>>>? _request;
  static bool _cachedCatalogLoaded = false;

  static List<Map<String, dynamic>> _parse(dynamic data) {
    final raw = data is List
        ? data
        : data is Map && data['muezzins'] is List
        ? data['muezzins'] as List
        : const [];
    return raw
        .whereType<Map>()
        .map((category) => Map<String, dynamic>.from(category))
        .where((category) => category['muezzins'] is List)
        .toList();
  }

  static void loadCachedCatalog() {
    if (_cachedCatalogLoaded) return;
    _cachedCatalogLoaded = true;
    final categories = _parse(RemoteCatalogCache.cached(_cacheKey));
    if (categories.isNotEmpty) {
      categoriesNotifier.value = List.unmodifiable(categories);
    }
  }

  static Future<List<Map<String, dynamic>>> initializeCatalog({Dio? client}) {
    loadCachedCatalog();
    return fetchCatalog(client: client);
  }

  static Future<List<Map<String, dynamic>>> fetchCatalog({Dio? client}) {
    loadCachedCatalog();
    return _request ??= _fetchCatalog(client: client).whenComplete(() {
      _request = null;
    });
  }

  static Future<List<Map<String, dynamic>>> _fetchCatalog({Dio? client}) async {
    final data = await RemoteCatalogCache.refresh(
      url: _url,
      cacheKey: _cacheKey,
      client: client,
    );
    final categories = _parse(data);
    if (categories.isNotEmpty) {
      categoriesNotifier.value = List.unmodifiable(categories);
    }
    return categoriesNotifier.value;
  }

  static String? nameForId(String id) {
    for (final category in categoriesNotifier.value) {
      final muezzins = category['muezzins'];
      if (muezzins is! List) continue;
      for (final muezzin in muezzins.whereType<Map>()) {
        if (muezzin['id']?.toString() == id) {
          final name = muezzin['name']?.toString().trim();
          if (name != null && name.isNotEmpty) return name;
        }
      }
    }
    return null;
  }

  @visibleForTesting
  static void resetCatalogForTesting() {
    _request = null;
    _cachedCatalogLoaded = false;
    categoriesNotifier.value = const [];
  }
}
