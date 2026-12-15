import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:ibad_al_rahmann/core/helpers/remote_catalog_cache.dart';
import 'package:ibad_al_rahmann/features/share_cards/models/share_card_model.dart';

class ShareCardsService {
  static const String _baseUrl =
      'https://raw.githubusercontent.com/yousofahmad/ibad-alrahman-features/'
      'source/import-qul-resources/';
  static const String _configPath = 'app_config.json';

  static final ValueNotifier<List<ShareCardCategory>> categoriesNotifier =
      ValueNotifier<List<ShareCardCategory>>(const []);
  static Future<List<ShareCardCategory>>? _request;
  static bool _cachedCatalogLoaded = false;

  final Dio? _dio;

  ShareCardsService({Dio? dio}) : _dio = dio;

  static List<ShareCardCategory> _parse(dynamic data) {
    final cardsJson = data is List
        ? data
        : data is Map && data['share_cards'] is List
        ? data['share_cards'] as List
        : const [];
    return cardsJson
        .whereType<Map>()
        .map((c) => ShareCardCategory.fromJson(Map<String, dynamic>.from(c)))
        .where((category) => category.items.isNotEmpty)
        .toList();
  }

  /// Applies the last successful catalog synchronously at startup.
  static void loadCachedShareCards() {
    if (_cachedCatalogLoaded) return;
    _cachedCatalogLoaded = true;
    final categories = _parse(
      RemoteCatalogCache.cached(RemoteCatalogCache.appConfigCacheKey),
    );
    if (categories.isNotEmpty) {
      categoriesNotifier.value = List.unmodifiable(categories);
    }
  }

  /// Startup entry point: cached cards first, then one background refresh.
  static Future<List<ShareCardCategory>> initializeCatalog() {
    loadCachedShareCards();
    return ShareCardsService().fetchShareCards();
  }

  Future<List<ShareCardCategory>> fetchShareCards() {
    loadCachedShareCards();
    return _request ??= _fetchShareCards().whenComplete(() {
      _request = null;
    });
  }

  Future<List<ShareCardCategory>> _fetchShareCards() async {
    final data = await RemoteCatalogCache.refresh(
      url: '$_baseUrl$_configPath',
      cacheKey: RemoteCatalogCache.appConfigCacheKey,
      client: _dio,
    );
    final categories = _parse(data);
    if (categories.isNotEmpty) {
      categoriesNotifier.value = List.unmodifiable(categories);
    }
    return categoriesNotifier.value;
  }

  String getFullImageUrl(String relativeUrl) {
    if (relativeUrl.startsWith('http')) return relativeUrl;
    return '$_baseUrl$relativeUrl';
  }

  @visibleForTesting
  static void resetCatalogForTesting() {
    _request = null;
    _cachedCatalogLoaded = false;
    categoriesNotifier.value = const [];
  }
}
