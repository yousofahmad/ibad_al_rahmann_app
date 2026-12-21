import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/verse_player/verse_player_cubit.dart';
import 'package:ibad_al_rahmann/features/quran_reciters/data/models/reciter_model.dart';
import 'package:ibad_al_rahmann/services/nekhtem_overlay_handler.dart';
import 'package:ibad_al_rahmann/services/nekhtem_stats_service.dart';
import 'package:just_audio/just_audio.dart';
import 'package:quran/quran.dart' as quran;
import 'package:shared_preferences/shared_preferences.dart';

/// Minimal fake player (same shape as the one in
/// verse_player_session_test.dart): accepts a source, reports ready,
/// never touches a platform channel.
class _FakeOverlayPlayer extends Fake implements AudioPlayer {
  final states = StreamController<PlayerState>.broadcast(sync: true);
  final positions = StreamController<Duration>.broadcast(sync: true);
  bool active = false;
  ProcessingState processing = ProcessingState.idle;
  Duration currentPosition = Duration.zero;
  AudioSource? source;
  var stopCalls = 0;

  @override
  bool get playing => active;
  @override
  ProcessingState get processingState => processing;
  @override
  Duration get position => currentPosition;
  @override
  Stream<PlayerState> get playerStateStream => states.stream;
  @override
  Stream<Duration> get positionStream => positions.stream;
  @override
  Stream<PlaybackEvent> get playbackEventStream => const Stream.empty();

  void _send(ProcessingState value, {bool? playing}) {
    processing = value;
    if (playing != null) active = playing;
    states.add(PlayerState(active, processing));
  }

  @override
  Future<Duration?> setAudioSource(
    AudioSource value, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) async {
    source = value;
    _send(ProcessingState.ready);
    return const Duration(seconds: 10);
  }

  @override
  Future<void> play() async => _send(ProcessingState.ready, playing: true);
  @override
  Future<void> pause() async => _send(processing, playing: false);
  @override
  Future<void> stop() async {
    stopCalls++;
    _send(ProcessingState.idle, playing: false);
  }

  @override
  Future<void> seek(Duration? value, {int? index}) async {
    currentPosition = value ?? Duration.zero;
  }

  @override
  Future<void> setSpeed(double value) async {}
  @override
  Future<void> setLoopMode(LoopMode value) async {}
  @override
  Future<void> dispose() async {
    await states.close();
    await positions.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await CacheHelper.init();
    // Tafsir/download helpers read path_provider; point it at a temp
    // dir in tests.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (MethodCall call) async => '/tmp/nekhtem_test',
        );
  });

  setUp(() async {
    await CacheHelper.prefs.clear();
  });

  tearDown(() async {
    await NekhtemOverlayHandler.resetForTest();
  });

  group('parsePosition', () {
    test('accepts valid positions', () {
      expect(NekhtemOverlayHandler.parsePosition('1_1'), (1, 1));
      expect(NekhtemOverlayHandler.parsePosition('2_255'), (2, 255));
      expect(NekhtemOverlayHandler.parsePosition('114_6'), (114, 6));
    });

    test('rejects malformed and out-of-range positions', () {
      expect(NekhtemOverlayHandler.parsePosition(''), isNull);
      expect(NekhtemOverlayHandler.parsePosition('2'), isNull);
      expect(NekhtemOverlayHandler.parsePosition('2_255_1'), isNull);
      expect(NekhtemOverlayHandler.parsePosition('0_1'), isNull);
      expect(NekhtemOverlayHandler.parsePosition('115_1'), isNull);
      expect(NekhtemOverlayHandler.parsePosition('2_0'), isNull);
      expect(NekhtemOverlayHandler.parsePosition('2_287'), isNull);
      expect(NekhtemOverlayHandler.parsePosition('x_y'), isNull);
    });
  });

  group('parseMethodArgs', () {
    test('reads int surah/ayah from the native map', () {
      expect(
        NekhtemOverlayHandler.parseMethodArgs({
          'from': '2_254',
          'surah': 2,
          'ayah': 255,
          'position': '2_255',
        }),
        (2, 255),
      );
    });

    test('reads numeric-string surah/ayah', () {
      expect(
        NekhtemOverlayHandler.parseMethodArgs({'surah': '2', 'ayah': '255'}),
        (2, 255),
      );
    });

    test('falls back to the position string', () {
      expect(NekhtemOverlayHandler.parseMethodArgs({'position': '114_6'}), (
        114,
        6,
      ));
    });

    test('returns null for invalid args', () {
      expect(NekhtemOverlayHandler.parseMethodArgs(null), isNull);
      expect(NekhtemOverlayHandler.parseMethodArgs({}), isNull);
      expect(
        NekhtemOverlayHandler.parseMethodArgs({'surah': 2, 'ayah': 999}),
        isNull,
      );
      expect(
        NekhtemOverlayHandler.parseMethodArgs({'position': 'bogus'}),
        isNull,
      );
    });
  });

  group('handleMethodCall', () {
    test('navigate rewrites all four position prefs', () async {
      final handled = await NekhtemOverlayHandler.handleMethodCall(
        const MethodCall('nekhtem_overlay_navigate', {
          'from': '2_254',
          'surah': 2,
          'ayah': 255,
          'position': '2_255',
        }),
      );
      expect(handled, isTrue);
      final prefs = CacheHelper.prefs;
      expect(prefs.getString(NekhtemStatsService.positionKey), '2_255');
      expect(
        prefs.getString(NekhtemStatsService.ayahTextKey),
        quran.getVerse(2, 255),
      );
      expect(
        prefs.getString(NekhtemStatsService.surahNameKey),
        quran.getSurahNameArabic(2),
      );
      expect(prefs.getInt(NekhtemStatsService.ayahNumberKey), 255);
    });

    test('advanced refreshes the text prefs for the NEW position', () async {
      // Overlay already advanced the position pref itself and cleared
      // the stale text fields; Dart rewrites them.
      await CacheHelper.prefs.setString(
        NekhtemStatsService.positionKey,
        '2_255',
      );
      final handled = await NekhtemOverlayHandler.handleMethodCall(
        const MethodCall('nekhtem_overlay_advanced', {
          'from': '2_254',
          'surah': 2,
          'ayah': 255,
          'position': '2_255',
        }),
      );
      expect(handled, isTrue);
      expect(
        CacheHelper.prefs.getString(NekhtemStatsService.ayahTextKey),
        quran.getVerse(2, 255),
      );
      expect(
        CacheHelper.prefs.getString(NekhtemStatsService.surahNameKey),
        quran.getSurahNameArabic(2),
      );
    });

    test(
      'play selects the ayah on the verse player without navigating',
      () async {
        final player = _FakeOverlayPlayer();
        final cubit = VersePlayerCubit(
          audioPlayer: player,
          timingLoader: (_) async => const {},
          surahLoader: (_) async =>
              (<int, SurahAudioItem>{}, <String, VerseTiming>{}),
          offlineSurahPath: (_, _) async => null,
          loadTimeout: const Duration(seconds: 5),
        );
        addTearDown(cubit.close);
        final handled = await NekhtemOverlayHandler.handleMethodCall(
          const MethodCall('nekhtem_overlay_play', {
            'surah': 2,
            'ayah': 255,
            'position': '2_255',
          }),
          player: cubit,
        );
        expect(handled, isTrue);
        expect(cubit.currnetVerse?.surahNumber, 2);
        expect(cubit.currnetVerse?.verseNumber, 255);
        // initVerse engaged the player (stop + source load attempted).
        expect(player.stopCalls, greaterThanOrEqualTo(1));
      },
    );

    test('stop stops playback and forwards idle state', () async {
      final forwarded = <Object?>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('app.ibad_al_rahmann/native_notifications'),
            (MethodCall call) async {
              if (call.method == 'nekhtemOverlayPlayState') {
                forwarded.add((call.arguments as Map)['state']);
              }
              return null;
            },
          );
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('app.ibad_al_rahmann/native_notifications'),
              null,
            );
      });
      final player = _FakeOverlayPlayer();
      final cubit = VersePlayerCubit(
        audioPlayer: player,
        timingLoader: (_) async => const {},
        surahLoader: (_) async =>
            (<int, SurahAudioItem>{}, <String, VerseTiming>{}),
        offlineSurahPath: (_, _) async => null,
        loadTimeout: const Duration(seconds: 5),
      );
      addTearDown(cubit.close);
      await NekhtemOverlayHandler.handleMethodCall(
        const MethodCall('nekhtem_overlay_play', {
          'surah': 1,
          'ayah': 1,
          'position': '1_1',
        }),
        player: cubit,
      );
      // Loading is forwarded first so the overlay button never sits
      // silent while audio loads.
      expect(forwarded, contains('loading'));
      final handled = await NekhtemOverlayHandler.handleMethodCall(
        const MethodCall('nekhtem_overlay_stop', {'position': '1_1'}),
        player: cubit,
      );
      expect(handled, isTrue);
      expect(player.playing, isFalse);
      expect(forwarded.last, 'idle');
    });

    test('unknown methods are not handled', () async {
      expect(
        await NekhtemOverlayHandler.handleMethodCall(
          const MethodCall('onPayloadReceived', 'home'),
        ),
        isFalse,
      );
    });

    test('invalid play args are swallowed, not thrown', () async {
      expect(
        await NekhtemOverlayHandler.handleMethodCall(
          const MethodCall('nekhtem_overlay_play', {'surah': 999}),
        ),
        isTrue,
      );
    });
  });

  group('handleNavigationPayload', () {
    Future<({NavigatorState nav, GlobalKey<NavigatorState> key})> pumpApp(
      WidgetTester tester,
    ) async {
      final key = GlobalKey<NavigatorState>();
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(430, 932),
          builder: (_, child) => MaterialApp(
            navigatorKey: key,
            home: const Scaffold(body: Text('home')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return (nav: key.currentState!, key: key);
    }

    testWidgets('nekhtem: persists the position without opening a screen', (
      tester,
    ) async {
      final (:nav, :key) = await pumpApp(tester);
      expect(
        await NekhtemOverlayHandler.handleNavigationPayload(
          'nekhtem:2_255',
          nav,
        ),
        isTrue,
      );
      expect(
        CacheHelper.prefs.getString(NekhtemStatsService.positionKey),
        '2_255',
      );
      expect(
        CacheHelper.prefs.getString(NekhtemStatsService.ayahTextKey),
        quran.getVerse(2, 255),
      );
      // Still on the home screen — no route was pushed.
      expect(find.text('home'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'nekhtem_play: plays the ayah without navigating (screen deleted)',
      (tester) async {
        final (:nav, :key) = await pumpApp(tester);
        final player = _FakeOverlayPlayer();
        final cubit = VersePlayerCubit(
          audioPlayer: player,
          timingLoader: (_) async => const {},
          surahLoader: (_) async =>
              (<int, SurahAudioItem>{}, <String, VerseTiming>{}),
          offlineSurahPath: (_, _) async => null,
          loadTimeout: const Duration(seconds: 5),
        );
        addTearDown(cubit.close);
        expect(
          await NekhtemOverlayHandler.handleNavigationPayload(
            'nekhtem_play:2_255',
            nav,
            player: cubit,
          ),
          isTrue,
        );
        await tester.pump();
        // No navigation: home is still showing, the ayah plays in place.
        expect(find.text('home'), findsOneWidget);
        expect(cubit.currnetVerse?.surahNumber, 2);
        expect(cubit.currnetVerse?.verseNumber, 255);
        expect(
          CacheHelper.prefs.getString(NekhtemStatsService.positionKey),
          '2_255',
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('unrelated payloads are not handled', (tester) async {
      final (:nav, :key) = await pumpApp(tester);
      expect(
        await NekhtemOverlayHandler.handleNavigationPayload('home', nav),
        isFalse,
      );
      expect(find.text('home'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
