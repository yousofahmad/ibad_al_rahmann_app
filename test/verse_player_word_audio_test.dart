import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/verse_player/verse_player_cubit.dart';
import 'package:ibad_al_rahmann/features/quran_reciters/data/models/reciter_model.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TestAudioPlayer extends Fake implements AudioPlayer {
  // Non-sync broadcast controllers: the real player delivers state
  // asynchronously, and the cubit pauses from inside its own state
  // listener when a single-word clip completes — a sync controller
  // would throw "Cannot fire new event" on that re-entrant add.
  final states = StreamController<PlayerState>.broadcast();
  final positions = StreamController<Duration>.broadcast();
  bool active = false;
  ProcessingState processing = ProcessingState.idle;
  Duration currentPosition = Duration.zero;
  AudioSource? source;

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

  void sendState(ProcessingState value, {bool? playing}) {
    processing = value;
    if (playing != null) active = playing;
    states.add(PlayerState(active, processing));
  }

  void sendPosition(int ms) {
    currentPosition = Duration(milliseconds: ms);
    positions.add(currentPosition);
  }

  @override
  Future<Duration?> setAudioSource(
    AudioSource value, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) async {
    source = value;
    currentPosition = Duration.zero;
    sendState(ProcessingState.ready);
    return const Duration(seconds: 10);
  }

  @override
  Future<void> play() async => sendState(ProcessingState.ready, playing: true);
  // Pausing a completed player is a state no-op in just_audio (it stays
  // completed until a seek resets it to ready); re-broadcasting
  // `completed` here would make the cubit handle the completion twice.
  @override
  Future<void> pause() async {
    active = false;
    if (processing != ProcessingState.completed) {
      sendState(processing, playing: false);
    }
  }

  @override
  Future<void> stop() async => sendState(ProcessingState.idle, playing: false);
  @override
  Future<void> seek(Duration? value, {int? index}) async {
    currentPosition = value ?? Duration.zero;
    // A seek after completion resets the player to ready, as in just_audio.
    if (processing == ProcessingState.completed) {
      sendState(ProcessingState.ready, playing: false);
    }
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

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await CacheHelper.init();
  });

  VerseTiming timing(int verse) => VerseTiming(
    surahNumber: 1,
    verseNumber: verse,
    audioUrl: 'https://audio-cdn.tarteel.ai/quran/alnufais/00100$verse.mp3',
    timestampFrom: 0,
    timestampTo: 2500,
    durationMs: 2500,
    segments: [
      WordSegment(wordIndex: 1, startMs: 0, endMs: 500),
      WordSegment(wordIndex: 2, startMs: 800, endMs: 1200),
    ],
  );

  VersePlayerCubit buildNufais(TestAudioPlayer player) {
    final cubit = VersePlayerCubit(
      audioPlayer: player,
      timingLoader: (_) async => {'1:1': timing(1), '1:2': timing(2)},
      autoHideDelay: const Duration(milliseconds: 20),
    );
    cubit.selectReciter(ReciterAudioHelper.getReciterById('ahmad_alnufais'));
    return cubit;
  }

  test(
    'reciter with word timings plays just the requested word clip',
    () async {
      final player = TestAudioPlayer();
      final cubit = buildNufais(player);
      expect(cubit.currentReciterHasWordTimings, isTrue);

      await cubit.playSingleWord(surah: 1, ayah: 1, wordPosition: 2);

      expect(cubit.currnetVerse!.surahNumber, 1);
      expect(cubit.currnetVerse!.verseNumber, 1);
      final source = player.source as ClippingAudioSource;
      expect(source.child.uri.toString(), timing(1).audioUrl);
      expect(source.start, const Duration(milliseconds: 800));
      expect(source.end, const Duration(milliseconds: 1200));
      expect(player.playing, isTrue);
      // The single word is highlighted while its clip plays.
      expect(cubit.state.activeWordIndex, 2);
      await cubit.close();
    },
  );

  test(
    'word clip from a paired surah recording uses absolute timings',
    () async {
      final player = TestAudioPlayer();
      final model = ReciterAudioModel(
        id: 'paired_word_test',
        name: 'paired',
        style: 'مرتل',
        folderName: 'paired-word-test',
        everyAyahFolder: 'EveryAyah',
        hasSegments: true,
        hasWordTimings: true,
        segmentsFileName: 'segments.json',
      );
      final cubit = VersePlayerCubit(
        audioPlayer: player,
        surahLoader: (_) async => (
          <int, SurahAudioItem>{
            1: SurahAudioItem(
              surahNumber: 1,
              audioUrl: 'https://example.test/surah.mp3',
              durationSec: 0,
            ),
          },
          <String, VerseTiming>{
            '1:1': VerseTiming(
              surahNumber: 1,
              verseNumber: 1,
              timestampFrom: 1000,
              timestampTo: 3000,
              durationMs: 2000,
              segments: [
                WordSegment(wordIndex: 1, startMs: 1200, endMs: 1500),
                WordSegment(wordIndex: 2, startMs: 1600, endMs: 2000),
              ],
            ),
          },
        ),
        offlineSurahPath: (_, _) async => null,
        autoHideDelay: const Duration(milliseconds: 20),
      );
      cubit.selectReciter(model);
      expect(cubit.currentReciterHasWordTimings, isTrue);

      await cubit.playSingleWord(surah: 1, ayah: 1, wordPosition: 1);

      final source = player.source as ClippingAudioSource;
      expect(source.child.uri.toString(), 'https://example.test/surah.mp3');
      expect(source.start, const Duration(milliseconds: 1200));
      expect(source.end, const Duration(milliseconds: 1500));
      expect(player.playing, isTrue);
      await cubit.close();
    },
  );

  test('reciter without word timings falls back to the whole ayah', () async {
    final player = TestAudioPlayer();
    final model = ReciterAudioModel(
      id: 'no_timings',
      name: 'no timings',
      style: 'مرتل',
      folderName: 'no-timings',
      everyAyahFolder: 'Alafasy_128kbps',
      hasSegments: false,
      hasWordTimings: false,
    );
    final cubit = VersePlayerCubit(
      audioPlayer: player,
      autoHideDelay: const Duration(milliseconds: 20),
    );
    cubit.selectReciter(model);
    expect(cubit.currentReciterHasWordTimings, isFalse);

    await cubit.playSingleWord(surah: 1, ayah: 1, wordPosition: 2);

    // Whole-ayah fallback: a plain (unclipped) EveryAyah source, playing.
    expect(player.source, isA<UriAudioSource>());
    expect(
      (player.source as UriAudioSource).uri.toString(),
      'https://everyayah.com/data/Alafasy_128kbps/001001.mp3',
    );
    expect(player.playing, isTrue);
    await cubit.close();
  });

  test('missing word timing falls back to the whole ayah', () async {
    final player = TestAudioPlayer();
    final cubit = buildNufais(player);

    await cubit.playSingleWord(surah: 1, ayah: 1, wordPosition: 99);

    expect(player.source, isA<UriAudioSource>());
    expect(
      (player.source as UriAudioSource).uri.toString(),
      timing(1).audioUrl,
    );
    expect(player.playing, isTrue);
    await cubit.close();
  });

  test('a finished single word does not advance to the next ayah', () async {
    final player = TestAudioPlayer();
    final cubit = buildNufais(player);
    cubit.toggleAutoPlayNext();

    await cubit.playSingleWord(surah: 1, ayah: 1, wordPosition: 1);
    expect(cubit.currnetVerse!.verseNumber, 1);
    player.sendState(ProcessingState.completed);
    await Future<void>.delayed(Duration.zero);

    expect(cubit.currnetVerse!.verseNumber, 1);
    expect(player.playing, isFalse);
    await cubit.close();
  });
}
