import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/helpers/remote_catalog_cache.dart';
import 'package:ibad_al_rahmann/core/helpers/tafsir_helper.dart';
import 'package:ibad_al_rahmann/features/quran_reciters/data/models/reciter_model.dart';
import 'package:ibad_al_rahmann/features/share_cards/services/share_cards_service.dart';
import 'package:ibad_al_rahmann/services/muezzin_catalog_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _appConfigFixture() {
  final remoteReciters = <Map<String, dynamic>>[
    for (var i = 1; i <= 72; i++)
      {
        'id': 'qul_ayah_${i.toRadixString(16).padLeft(12, '0')}',
        'name': 'قارئ بعيد $i',
        'style': 'مرتل',
        'folder_name': i == 72
            ? 'qul_ayah_${i.toRadixString(16).padLeft(12, '0')}'
            : 'surah-recitation-qul-$i',
        'has_segments': i <= 10,
        'has_word_timings': i <= 3,
        'has_surah_audio': i != 72,
        'category': 'مشاهير القراء',
      },
  ];
  return {
    'audio_reciters': remoteReciters,
    'tafseer_books': [
      {
        'id': 'remote_tafsir',
        'name': 'تفسير بعيد',
        'author': 'مؤلف',
        'url': 'tafseer/remote-tafsir.zip',
      },
    ],
    'share_cards': [
      {
        'category': 'رمضان',
        'items': [
          {'title': 'بطاقة', 'url': 'images/share_cards/ramadan.png'},
        ],
      },
    ],
    'muezzins': [
      {
        'category': 'جديد',
        'muezzins': [
          {'name': 'مؤذن جديد', 'id': 'new_muezzin'},
        ],
      },
    ],
  };
}

class _CatalogAdapter implements HttpClientAdapter {
  _CatalogAdapter({this.offline = false, this.gate});

  final bool offline;
  final Completer<void>? gate;
  final List<String> requestedPaths = [];

  int requestsFor(String suffix) =>
      requestedPaths.where((path) => path.endsWith(suffix)).length;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requestedPaths.add(options.uri.path);
    if (gate != null) await gate!.future;
    if (offline) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
      );
    }
    final body = options.uri.path.endsWith('/tafseer/tafseer_index.json')
        ? {
            'tafseer_books': [
              {
                'id': 'index_tafsir',
                'name': 'تفسير الفهرس',
                'author': 'مؤلف',
                'url': 'tafseer/index-tafsir.zip',
              },
            ],
          }
        : _appConfigFixture();
    return ResponseBody.fromString(
      json.encode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Dio _client(_CatalogAdapter adapter) => Dio()..httpClientAdapter = adapter;

int _count(ReciterAudioMode mode) => ReciterAudioHelper.availableReciters
    .where((reciter) => reciter.supportsMode(mode))
    .length;

void _expectFullCounts() {
  expect(ReciterAudioHelper.availableReciters, hasLength(113));
  expect(_count(ReciterAudioMode.fullSurah), 112);
  expect(_count(ReciterAudioMode.ayahByAyah), 48);
  expect(_count(ReciterAudioMode.wordByWord), 24);
  for (final id in ['kalbani', 'wadee_yamani', 'noreen_siddiq']) {
    final reciter = ReciterAudioHelper.availableReciters.firstWhere(
      (candidate) => candidate.id == id,
      orElse: () => ReciterAudioHelper.defaultReciters.firstWhere(
        (candidate) => candidate.id.contains(id.split('_').first),
      ),
    );
    expect(reciter.supportsAyahByAyah, isFalse, reason: id);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await CacheHelper.init();
    RemoteCatalogCache.resetForTesting();
    ReciterAudioHelper.resetCatalogForTesting();
    TafsirHelper.resetCatalogForTesting();
    ShareCardsService.resetCatalogForTesting();
    MuezzinCatalogService.resetCatalogForTesting();
  });

  test(
    'startup fetch populates full catalogs without visiting library',
    () async {
      final adapter = _CatalogAdapter();
      final client = _client(adapter);

      await Future.wait([
        ReciterAudioHelper.initializeCatalog(client: client),
        TafsirHelper.fetchRemoteBooks(client: client),
        ShareCardsService(dio: client).fetchShareCards(),
        MuezzinCatalogService.initializeCatalog(client: client),
      ]);

      _expectFullCounts();
      expect(
        TafsirHelper.availableBooks.any((book) => book.id == 'remote_tafsir'),
        isTrue,
      );
      expect(
        TafsirHelper.availableBooks.any((book) => book.id == 'index_tafsir'),
        isTrue,
      );
      expect(ShareCardsService.categoriesNotifier.value, hasLength(1));
      expect(MuezzinCatalogService.nameForId('new_muezzin'), 'مؤذن جديد');
      // Reciters + tafsir + share cards share the import-branch config;
      // muezzins use the separate main-branch config.
      expect(
        adapter.requestsFor('/source/import-qul-resources/app_config.json'),
        1,
      );
      expect(adapter.requestsFor('/main/app_config.json'), 1);
      expect(adapter.requestsFor('/tafseer/tafseer_index.json'), 1);
    },
  );

  test('concurrent startup and screen fetches share one request', () async {
    final gate = Completer<void>();
    final adapter = _CatalogAdapter(gate: gate);
    final client = _client(adapter);
    var notifications = 0;
    void listener() => notifications++;
    ReciterAudioHelper.availableRecitersNotifier.addListener(listener);
    addTearDown(
      () =>
          ReciterAudioHelper.availableRecitersNotifier.removeListener(listener),
    );

    final futures = Future.wait([
      ReciterAudioHelper.initializeCatalog(client: client),
      ReciterAudioHelper.fetchRemoteReciters(client: client),
      ShareCardsService(dio: client).fetchShareCards(),
      TafsirHelper.fetchRemoteBooks(client: client),
    ]);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(adapter.requestsFor('/app_config.json'), 1);
    gate.complete();
    await futures;

    _expectFullCounts();
    expect(notifications, greaterThan(0));
    expect(
      adapter.requestsFor('/source/import-qul-resources/app_config.json'),
      1,
    );
  });

  test('offline without cache falls back to bundled defaults', () async {
    final adapter = _CatalogAdapter(offline: true);

    await ReciterAudioHelper.initializeCatalog(client: _client(adapter));

    expect(ReciterAudioHelper.availableReciters, hasLength(41));
    expect(_count(ReciterAudioMode.ayahByAyah), 38);
    expect(_count(ReciterAudioMode.wordByWord), 21);
  });

  test(
    'cached catalog is available synchronously on relaunch offline',
    () async {
      final online = _CatalogAdapter();
      await ReciterAudioHelper.initializeCatalog(client: _client(online));
      _expectFullCounts();

      // Simulate a new process: clear in-memory state, keep SharedPreferences.
      RemoteCatalogCache.resetForTesting();
      ReciterAudioHelper.resetCatalogForTesting();
      ShareCardsService.resetCatalogForTesting();
      MuezzinCatalogService.resetCatalogForTesting();
      expect(ReciterAudioHelper.availableReciters, hasLength(41));

      ReciterAudioHelper.loadCachedReciters();
      ShareCardsService.loadCachedShareCards();
      _expectFullCounts();
      expect(ShareCardsService.categoriesNotifier.value, hasLength(1));

      final offline = _CatalogAdapter(offline: true);
      await ReciterAudioHelper.initializeCatalog(client: _client(offline));
      _expectFullCounts();
    },
  );
}
