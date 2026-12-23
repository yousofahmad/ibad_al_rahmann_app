import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/verse_player/verse_player_cubit.dart';
import 'package:ibad_al_rahmann/features/quran_audio/logic/quran_player/quran_player_cubit.dart';
import 'package:ibad_al_rahmann/features/quran_reciters/data/models/reciter_model.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Player whose every operation fails the way a platform-channel /
/// foreground-service failure does. Playback errors must be logged and
/// swallowed by the cubits, never escape as unhandled async errors
/// that close the app (2026-12-23 audio Mushaf restarts at 07:00,
/// with no playback line in the log).
class _ThrowingPlayer extends Fake implements AudioPlayer {
  bool failLoad = false;
  final bool _playing = false;
  ProcessingState processing = ProcessingState.completed;

  @override
  Stream<PlayerState> get playerStateStream => const Stream.empty();
  @override
  Stream<Duration> get positionStream => const Stream.empty();
  @override
  Stream<PlaybackEvent> get playbackEventStream => const Stream.empty();
  @override
  bool get playing => _playing;
  @override
  ProcessingState get processingState => processing;
  @override
  Duration get position => Duration.zero;

  Never _fail(String action) => throw StateError('platform failure in $action');

  @override
  Future<Duration?> setAudioSource(
    AudioSource source, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) async {
    if (failLoad) _fail('setAudioSource');
    return const Duration(minutes: 3);
  }

  @override
  Future<void> play() async => _fail('play');
  @override
  Future<void> pause() async => _fail('pause');
  @override
  Future<void> stop() async => _fail('stop');
  @override
  Future<void> seek(Duration? position, {int? index}) async => _fail('seek');
  @override
  Future<void> setSpeed(double speed) async => _fail('setSpeed');
  @override
  Future<void> setLoopMode(LoopMode mode) async => _fail('setLoopMode');
  @override
  Future<void> dispose() async => _fail('dispose');
}

class _TestQuranPlayerCubit extends QuranPlayerCubit {
  _TestQuranPlayerCubit(_ThrowingPlayer player) : super(audioPlayer: player);
  @override
  Future<String> getSurahUrl(int surahNum, {bool forceStream = false}) =>
      Future.value('https://example.invalid/$surahNum.mp3');
}

/// Builds a synthetic MPEG1 Layer III stream: 128 kbps, 44.1 kHz,
/// 417-byte frames (144 * 128000 / 44100 = 417.95, floored by the
/// frame-length formula the validator uses).
List<int> _mp3Bytes({required int frames, bool id3 = false}) {
  final bytes = <int>[];
  if (id3) {
    // ID3v2 header with a 20-byte tag body.
    bytes.addAll([0x49, 0x44, 0x33, 0x03, 0x00, 0x00, 0, 0, 0, 20]);
    bytes.addAll(List.filled(20, 0));
  }
  for (var i = 0; i < frames; i++) {
    bytes.addAll([0xFF, 0xFB, 0x90, 0x00]);
    bytes.addAll(List.filled(413, 0x55));
  }
  return bytes;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await CacheHelper.init();
  });

  group('QuranPlayerCubit hardening', () {
    test('playSurah completes normally when play() throws', () async {
      final cubit = _TestQuranPlayerCubit(_ThrowingPlayer());
      await cubit.playSurah(1).timeout(const Duration(seconds: 2));
      await cubit.close();
    });

    test('handlePlayPause, seek, speed, loop and close never throw', () async {
      final player = _ThrowingPlayer()..processing = ProcessingState.ready;
      final cubit = _TestQuranPlayerCubit(player);
      cubit.selectedSurah = 1;
      cubit.handlePlayPause(); // resume path: seek + play both throw
      cubit.seekToVerse(1);
      cubit.setSpeed(1.5);
      cubit.toggleLoop();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await cubit.close(); // stop + dispose throw
    });

    test('changeReciter never throws when stop/play throw', () async {
      final player = _ThrowingPlayer();
      final cubit = _TestQuranPlayerCubit(player);
      cubit.selectedSurah = 2;
      final reciter = ReciterAudioHelper.availableReciters.isNotEmpty
          ? ReciterAudioHelper.availableReciters.first
          : ReciterAudioHelper.getReciterById('ahmad_alnufais');
      await cubit.changeReciter(reciter);
      await cubit.close();
    });
  });

  group('VersePlayerCubit hardening', () {
    test('speed, loop, pause, stop, hide and close never throw', () async {
      final player = _ThrowingPlayer();
      final cubit = VersePlayerCubit(audioPlayer: player);
      cubit.setVerse(
        surahNumber: 1,
        verseNumber: 1,
        fontFamily: 'UthmanicHafs',
        verse: 'بسم الله',
      );
      cubit.changePlaybackSpeed(1.25);
      cubit.toggleLoop();
      cubit.handlePlayPause(); // not ready -> initVerse -> load fails
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await cubit.stopPlayback();
      cubit.hide();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await cubit.close();
    });
  });

  group('isValidMp3File', () {
    late Directory directory;
    setUp(() async {
      directory = await Directory.systemTemp.createTemp('mp3_valid_test');
    });
    tearDown(() => directory.delete(recursive: true));

    Future<File> write(String name, List<int> bytes) async {
      final file = File('${directory.path}/$name');
      await file.writeAsBytes(bytes, flush: true);
      return file;
    }

    test('accepts a complete frame stream, with and without ID3', () async {
      expect(
        await ReciterAudioHelper.isValidMp3File(
          await write('plain.mp3', _mp3Bytes(frames: 100)),
        ),
        isTrue,
      );
      expect(
        await ReciterAudioHelper.isValidMp3File(
          await write('tagged.mp3', _mp3Bytes(frames: 100, id3: true)),
        ),
        isTrue,
      );
    });

    test('rejects a truncated download whose ID3 tag is intact', () async {
      final full = _mp3Bytes(frames: 100, id3: true);
      final truncated = full.sublist(0, full.length - 200);
      expect(
        await ReciterAudioHelper.isValidMp3File(
          await write('truncated.mp3', truncated),
        ),
        isFalse,
      );
    });

    test('rejects an HTML error page saved as .mp3', () async {
      final html = List.filled(40000, 0x3C); // '<<<<...'
      expect(
        await ReciterAudioHelper.isValidMp3File(await write('error.mp3', html)),
        isFalse,
      );
    });
  });
}
