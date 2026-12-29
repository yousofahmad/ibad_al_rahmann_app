import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ibad_al_rahmann/features/quran_reciters/data/models/reciter_model.dart';
import 'package:ibad_al_rahmann/core/audio/quran_interruption_resume.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';
import 'package:just_audio/just_audio.dart';

import '../../data/surah_list.dart';
import '../audio_notification_style.dart';

part 'quran_player_state.dart';

class QuranPlayerCubit extends Cubit<QuranPlayerState> {
  QuranPlayerCubit({AudioPlayer? audioPlayer})
    : player = audioPlayer ?? AudioPlayer(),
      super(QuranPlayerInitial()) {
    _initPlayerListener();
    _positionSubscription = player.positionStream.listen(
      _updateActivePlaybackPosition,
      onError: (Object error, StackTrace stackTrace) {
        AppLogger.log(
          "QuranAudio",
          "event=position_stream_error error_type=${error.runtimeType} reason=$error",
        );
      },
    );
    _playbackEventSubscription = player.playbackEventStream.listen(
      (_) {},
      onError: _onPlaybackError,
    );
    // Case 17: pause on adhan focus loss, resume if was playing.
    _interruptionResume.attach(
      isPlaying: () => player.playing,
      pause: () async {
        await _guarded('interruption_pause', player.pause);
        if (!isClosed) emit(QuranBottomSheetShowed());
      },
      resume: () async {
        if (isClosed || _loadedSurah == null) return;
        await _guarded('interruption_resume', player.play);
        if (!isClosed) emit(QuranBottomSheetShowed());
      },
      log: (event) => AppLogger.log('QuranAudio', event),
    );
  }
  final _interruptionResume = QuranInterruptionResume();
  Timer? _loadingTimer;
  final AudioPlayer player;
  StreamSubscription<PlayerState>? _playerStateSubscription;
  String? _lastMediaNotificationState;
  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<PlaybackEvent>? _playbackEventSubscription;

  /// Downloaded file behind the current source, if any. A truncated
  /// download passes the MP3 header check yet fails mid-playback in
  /// ExoPlayer; that error arrives on playbackEventStream, which had
  /// no listener — an unhandled async error that closed the app
  /// (downloaded-audio crash, 2026-12-21). Now it is caught, the bad
  /// file is deleted, and the surah retries once from the stream.
  String? _activeOfflinePath;
  bool _offlineFallbackUsed = false;
  Duration sliderPosition = Duration.zero;
  String? currentReciterName;
  ReciterAudioModel? reciter;
  int? selectedSurah;
  int? activeVerseNumber;
  int? activeWordIndex;
  Map<String, VerseTiming> currentSegments = {};
  double currentSpeed = 1.0;
  bool isLooping = false;
  bool autoPlayNext = true;
  int _playbackRequestId = 0;
  Future<void> _playbackQueue = Future<void>.value();
  bool _isLoadingSource = false;

  /// True while an in-app stop is in flight, so the idle state it
  /// produces is not mistaken for the notification square-stop.
  bool _internalStopInFlight = false;

  /// Runs a player operation so a platform-channel failure (disposed
  /// player, foreground-service start refused, ExoPlayer error) is
  /// logged with its reason instead of escaping as an unhandled async
  /// error that closes the app. Every play/pause/seek/stop/speed/loop
  /// call in this cubit goes through here or an equivalent try/catch.
  Future<bool> _guarded(String action, Future<void> Function() run) async {
    try {
      await run();
      return true;
    } catch (error) {
      AppLogger.log(
        "QuranAudio",
        "event=playback_guard_failed action=$action "
            "error_type=${error.runtimeType} reason=$error "
            "surah=$selectedSurah",
      );
      AppLogger.flushNow();
      return false;
    }
  }

  void _onPlaybackError(Object error, StackTrace stackTrace) {
    if (isClosed) return;
    AppLogger.log(
      "QuranAudio",
      "event=playback_error error_type=${error.runtimeType} reason=$error "
          "source_kind=${_activeOfflinePath != null ? 'downloaded_file' : 'stream'} "
          "surah=$selectedSurah",
    );
    AppLogger.flushNow();
    unawaited(_recoverFromPlaybackError());
  }

  Future<void> _recoverFromPlaybackError() async {
    final offlinePath = _activeOfflinePath;
    final surah = selectedSurah;
    _loadedSurah = null;
    try {
      await player.stop();
    } catch (_) {}
    if (isClosed) return;
    if (offlinePath != null && !_offlineFallbackUsed && surah != null) {
      _offlineFallbackUsed = true;
      _activeOfflinePath = null;
      try {
        await File(offlinePath).delete();
      } catch (_) {}
      AppLogger.log(
        "QuranAudio",
        "event=downloaded_audio_deleted action=retry_from_stream surah=$surah",
      );
      final requestId = ++_playbackRequestId;
      final success = await _loadSurah(surah, requestId, forceStream: true);
      if (success && !isClosed) {
        unawaited(_guarded('play_after_recovery', player.play));
      }
      return;
    }
    if (!isClosed) {
      emit(QuranPlayerFailure(errMessage: 'تعذر تشغيل ملف الصوت'));
      emit(QuranBottomSheetShowed());
    }
  }

  void _initPlayerListener() {
    _playerStateSubscription?.cancel();
    _playerStateSubscription = player.playerStateStream.listen((state) {
      if (isClosed) return;
      final mediaState =
          '${state.processingState.name}_${state.playing ? 'playing' : 'paused'}';
      if (mediaState != _lastMediaNotificationState) {
        _lastMediaNotificationState = mediaState;
        AppLogger.logEvent('QuranAudio', 'media_notification_state', {
          'owner': 'surah',
          'state': mediaState,
          'surah': selectedSurah,
          'channel': 'app.ibad_al_rahmann.audio_v2',
          'sourceKind': _activeOfflinePath != null
              ? 'downloaded_file'
              : 'stream',
        });
      }
      if (state.processingState == ProcessingState.idle &&
          !_internalStopInFlight &&
          !_isLoadingSource &&
          selectedSurah != null) {
        // Square stop in the media notification (or any external
        // stop): the handler disposed the platform player and the
        // service removed its notification. Mirror that here so the
        // mini-player and player window do not keep a dead surah.
        AppLogger.logEvent('QuranAudio', 'media_notification_removed', {
          'owner': 'surah',
          'state': mediaState,
          'surah': selectedSurah,
          'reason': 'external_stop',
          'channel': 'app.ibad_al_rahmann.audio_v2',
        });
        selectedSurah = null;
        _loadedSurah = null;
        sliderPosition = Duration.zero;
        emit(QuranBottomSheetUnshowed());
        return;
      }
      if (state.processingState == ProcessingState.completed) {
        AppLogger.logEvent('QuranAudio', 'playback_completed', {
          'owner': 'surah',
          'surah': selectedSurah,
          'nextAction': isLooping
              ? 'loop'
              : autoPlayNext && selectedSurah != null && selectedSurah! < 114
              ? 'auto_advance'
              : 'stop',
          'reason': isLooping
              ? 'loop_enabled'
              : !autoPlayNext
              ? 'auto_play_next_disabled'
              : selectedSurah == 114
              ? 'last_surah'
              : 'auto_advance',
        });
        if (!isLooping &&
            autoPlayNext &&
            selectedSurah != null &&
            selectedSurah! < 114) {
          AppLogger.log(
            "QuranAudio",
            "Auto-advancing to surah ${selectedSurah! + 1}",
          );
          playSurah(selectedSurah! + 1);
        }
      }
      if (selectedSurah != null) {
        emit(QuranBottomSheetShowed());
      }
    }, onError: _onPlaybackError);
  }

  void toggleAutoPlayNext() {
    autoPlayNext = !autoPlayNext;
    AppLogger.log("QuranAudio", "toggleAutoPlayNext: $autoPlayNext");
    emit(QuranBottomSheetShowed());
  }

  void unShowBottomSheet() {
    emit(QuranBottomSheetUnshowed());
  }

  Future<String> getSurahUrl(int surahNum, {bool forceStream = false}) async {
    if (reciter != null) {
      final isOffline =
          !forceStream &&
          await ReciterAudioHelper.isSurahDownloaded(
            reciter!.folderName,
            surahNum,
          );
      if (isOffline) {
        final offlinePath = await ReciterAudioHelper.getOfflineSurahPath(
          reciter!.folderName,
          surahNum,
        );
        AppLogger.log(
          "QuranAudio",
          "getSurahUrl: using offline file for surah $surahNum: $offlinePath",
        );
        return offlinePath;
      }
      final surahs = await ReciterAudioHelper.getSurahs(reciter!);
      if (surahs.containsKey(surahNum) &&
          surahs[surahNum]!.audioUrl.trim().isNotEmpty) {
        final url = surahs[surahNum]!.audioUrl;
        AppLogger.log(
          "QuranAudio",
          "getSurahUrl: using metadata url for surah $surahNum: $url",
        );
        return url;
      }
      // No fabricated fallback: a folder name is never a valid tarteel slug,
      // so the old URL always 404d and the player only failed after a
      // wasted load attempt. Return empty so the caller shows the
      // "audio file not found" error immediately.
      AppLogger.log(
        "QuranAudio",
        "getSurahUrl: no audio URL for surah $surahNum (reciter '${reciter!.name}')",
      );
      return '';
    }
    return '';
  }

  Future<void> playNextSurah(BuildContext context) async {
    try {
      if (selectedSurah == null || selectedSurah! >= 114) {
        emit(QuranPlayerFailure(errMessage: 'لا توجد سورة بعد سورة الناس'));
        emit(QuranBottomSheetShowed());
        return;
      }
      final nextSurah = selectedSurah! + 1;
      AppLogger.log("QuranAudio", "playNextSurah: $nextSurah");
      await playSurah(nextSurah);
    } catch (e) {
      AppLogger.log("QuranAudio", "playNextSurah error: $e");
      if (!isClosed) {
        emit(
          QuranPlayerFailure(errMessage: 'حدث خطأ أثناء تشغيل السورة التالية'),
        );
      }
    }
  }

  Future<void> playPreviousSurah(BuildContext context) async {
    try {
      if (selectedSurah == null || selectedSurah! <= 1) {
        emit(QuranPlayerFailure(errMessage: 'لا توجد سورة قبل سورة الفاتحة'));
        emit(QuranBottomSheetShowed());
        return;
      }
      final previousSurah = selectedSurah! - 1;
      AppLogger.log("QuranAudio", "playPreviousSurah: $previousSurah");
      await playSurah(previousSurah);
    } catch (e) {
      AppLogger.log("QuranAudio", "playPreviousSurah error: $e");
      if (!isClosed) {
        emit(
          QuranPlayerFailure(errMessage: 'حدث خطأ أثناء تشغيل السورة السابقة'),
        );
      }
    }
  }

  Future<bool> init(int surahNum, {int? requestId}) {
    if (requestId != null) return _loadSurah(surahNum, requestId);
    final id = ++_playbackRequestId;
    final operation = _playbackQueue.then((_) async {
      try {
        return await _loadSurah(surahNum, id);
      } catch (error) {
        AppLogger.log(
          "QuranAudio",
          "event=load_failed surah=$surahNum "
              "error_type=${error.runtimeType} reason=$error",
        );
        AppLogger.flushNow();
        return false;
      }
    });
    _playbackQueue = operation.then<void>((_) {});
    return operation;
  }

  int? _loadedSurah;

  Future<bool> _loadSurah(
    int surahNum,
    int activeRequestId, {
    bool forceStream = false,
  }) async {
    if (isClosed || activeRequestId != _playbackRequestId) return false;
    _loadedSurah = null;
    currentReciterName = reciter?.name;
    _isLoadingSource = true;
    _interruptionResume.cancelPendingResume();
    // Case 31: a load that hangs (dead network/CDN) must not spin
    // forever — after 45s (inside the 30-60s window) stop it and
    // show a retry message. The request id is invalidated so a
    // late completion cannot start playback on its own.
    _loadingTimer?.cancel();
    _loadingTimer = Timer(const Duration(seconds: 45), () {
      if (isClosed || activeRequestId != _playbackRequestId) return;
      if (!_isLoadingSource) return;
      AppLogger.log(
        'QuranAudio',
        'event=load_timeout surah=$surahNum after_seconds=45 action=retry_message',
      );
      AppLogger.flushNow();
      ++_playbackRequestId;
      _loadedSurah = null;
      unawaited(_guarded('load_timeout_stop', player.stop));
      emit(
        QuranPlayerFailure(
          errMessage: 'التحميل أخد وقت طويل. تحقق من الإنترنت واضغط تشغيل للمحاولة مرة أخرى.',
        ),
      );
      emit(QuranBottomSheetShowed());
    });
    try {
      selectedSurah = surahNum;
      currentSegments = {};
      activeVerseNumber = null;
      activeWordIndex = null;
      if (!forceStream) _offlineFallbackUsed = false;
      final url = await getSurahUrl(surahNum, forceStream: forceStream);
      if (isClosed || activeRequestId != _playbackRequestId) return false;
      if (url.trim().isEmpty) {
        if (!isClosed && activeRequestId == _playbackRequestId) {
          emit(QuranPlayerFailure(errMessage: 'تعذر العثور على ملف الصوت'));
        }
        return false;
      }

      final surahTitle = (surahNum >= 1 && surahNum <= quranSurahs.length)
          ? quranSurahs[surahNum - 1]
          : 'سورة $surahNum';

      AppLogger.log(
        "QuranAudio",
        "init: surah $surahNum ($surahTitle) with reciter '${reciter?.name}' -> $url",
      );

      if (url.startsWith('http')) {
        _activeOfflinePath = null;
        await player.setAudioSource(
          AudioSource.uri(
            Uri.parse(url),
            tag: AudioNotificationStyle.mediaItem(
              surahTitle: surahTitle,
              reciterName: reciter?.name,
            ),
          ),
          preload: true,
        );
      } else {
        _activeOfflinePath = url;
        await player.setAudioSource(
          AudioSource.file(
            url,
            tag: AudioNotificationStyle.mediaItem(
              surahTitle: surahTitle,
              reciterName: reciter?.name,
            ),
          ),
        );
      }

      if (isClosed || activeRequestId != _playbackRequestId) return false;
      _loadedSurah = surahNum;

      // Load segments asynchronously in background without blocking audio playback
      if (reciter != null && reciter!.hasSegments) {
        _loadSegmentsBackground(reciter!, activeRequestId);
      }

      emit(QuranBottomSheetShowed());
      return true;
    } catch (e) {
      AppLogger.log(
        "QuranAudio",
        "event=load_failed surah=$surahNum error_type=${e.runtimeType} reason=$e",
      );
      AppLogger.flushNow();
      if (_activeOfflinePath != null &&
          !_offlineFallbackUsed &&
          !isClosed &&
          activeRequestId == _playbackRequestId) {
        // Downloaded file failed to load at all: delete it and retry
        // the same surah from the stream instead of erroring out.
        _offlineFallbackUsed = true;
        final badPath = _activeOfflinePath!;
        _activeOfflinePath = null;
        try {
          await File(badPath).delete();
        } catch (_) {}
        AppLogger.log(
          "QuranAudio",
          "event=downloaded_audio_deleted "
              "action=load_failed_retry_from_stream surah=$surahNum",
        );
        return _loadSurah(surahNum, activeRequestId, forceStream: true);
      }
      if (!isClosed && activeRequestId == _playbackRequestId) {
        emit(QuranPlayerFailure(errMessage: 'تعذر تحميل ملف الصوت'));
      }
      return false;
    } finally {
      _loadingTimer?.cancel();
      _loadingTimer = null;
      _isLoadingSource = false;
    }
  }

  void _loadSegmentsBackground(
    ReciterAudioModel reciterModel,
    int requestId,
  ) async {
    try {
      final segments = await ReciterAudioHelper.getSegments(reciterModel)
          .timeout(const Duration(seconds: 8));
      if (isClosed || requestId != _playbackRequestId) return;
      currentSegments = segments;
      _updateActivePlaybackPosition(player.position);
      AppLogger.log(
        "QuranAudio",
        "Loaded ${segments.length} segment timestamps for ${reciterModel.name}",
      );
    } catch (e) {
      AppLogger.log(
        "QuranAudio",
        "Segment timestamps not available for ${reciterModel.name}: $e",
      );
    }
  }

  void _updateActivePlaybackPosition(Duration position) {
    final surahNumber = selectedSurah;
    final positionMs = position.inMilliseconds;
    VerseTiming? timing;

    if (surahNumber != null) {
      for (final candidate in currentSegments.values) {
        if (candidate.surahNumber == surahNumber &&
            positionMs >= candidate.timestampFrom &&
            positionMs <= candidate.timestampTo) {
          timing = candidate;
          break;
        }
      }
    }

    int? wordIndex;
    if (timing != null && timing.segments.isNotEmpty) {
      final firstSegmentStart = timing.segments.first.startMs;
      final lastSegmentEnd = timing.segments.last.endMs;
      final segmentsUseSurahClock =
          timing.timestampFrom > 0 &&
          firstSegmentStart >= timing.timestampFrom &&
          lastSegmentEnd <= timing.timestampTo;
      final segmentPositionMs = segmentsUseSurahClock
          ? positionMs
          : positionMs - timing.timestampFrom;

      for (final segment in timing.segments) {
        if (segmentPositionMs >= segment.startMs &&
            segmentPositionMs <= segment.endMs) {
          wordIndex = segment.wordIndex;
          break;
        }
      }
    }

    final verseNumber = timing?.verseNumber;
    if (verseNumber == activeVerseNumber && wordIndex == activeWordIndex) {
      return;
    }

    activeVerseNumber = verseNumber;
    activeWordIndex = wordIndex;
    if (!isClosed && selectedSurah != null) {
      emit(QuranBottomSheetShowed());
    }
  }

  void setSpeed(double speed) {
    currentSpeed = speed;
    unawaited(_guarded('set_speed', () => player.setSpeed(speed)));
    AppLogger.log("QuranAudio", "setSpeed: $speed");
    emit(QuranBottomSheetShowed());
  }

  void toggleLoop() {
    isLooping = !isLooping;
    unawaited(
      _guarded(
        'set_loop_mode',
        () => player.setLoopMode(isLooping ? LoopMode.one : LoopMode.off),
      ),
    );
    AppLogger.log("QuranAudio", "toggleLoop: $isLooping");
    emit(QuranBottomSheetShowed());
  }

  void handlePlayPause() {
    unawaited(
      _guarded('play_pause', () async {
        if (player.playing) {
          _interruptionResume.cancelPendingResume();
          AppLogger.log("QuranAudio", "Paused surah $selectedSurah");
          await player.pause();
        } else {
          AppLogger.log(
            "QuranAudio",
            "event=play_requested trigger=resume surah=$selectedSurah "
                "source_kind=${_activeOfflinePath != null ? 'downloaded_file' : 'stream'}",
          );
          AppLogger.flushNow();
          if (player.processingState == ProcessingState.completed) {
            await player.seek(Duration.zero);
          }
          await player.play();
          AppLogger.logEvent('QuranAudio', 'play_started', {
            'owner': 'surah',
            'trigger': 'resume',
            'surah': selectedSurah,
          });
        }
        if (!isClosed) emit(QuranBottomSheetShowed());
      }),
    );
  }

  Future<void> playSurah(int surah) {
    final requestId = ++_playbackRequestId;
    // Callers fire-and-forget this future; it must complete normally
    // even when the platform player throws, or the error is unhandled.
    final operation = _playbackQueue.then(
      (_) => _guarded('play_surah', () => _playSurah(surah, requestId)),
    );
    _playbackQueue = operation;
    return operation;
  }

  Future<void> _playSurah(int surah, int requestId) async {
    if (isClosed || requestId != _playbackRequestId) return;
    AppLogger.log(
      "QuranAudio",
      "playSurah: $surah requested (current: $selectedSurah, playing: ${player.playing})",
    );
    if (selectedSurah == surah && _loadedSurah == surah) {
      if (_isLoadingSource) return;
      handlePlayPause();
      return;
    }

    if (player.playing) {
      await player.stop();
      if (isClosed || requestId != _playbackRequestId) return;
      sliderPosition = Duration.zero;
    }

    if (isClosed || requestId != _playbackRequestId) return;
    selectedSurah = surah;
    if (!isClosed) emit(QuranBottomSheetShowed());

    final success = await init(surah, requestId: requestId);
    if (!success || isClosed || requestId != _playbackRequestId) {
      return;
    }

    AppLogger.log(
      "QuranAudio",
      "event=play_requested trigger=play_surah surah=$surah "
          "source_kind=${_activeOfflinePath != null ? 'downloaded_file' : 'stream'}",
    );
    AppLogger.flushNow();
    unawaited(
      _guarded('play', player.play).then((started) {
        if (started) {
          AppLogger.logEvent('QuranAudio', 'play_started', {
            'owner': 'surah',
            'trigger': 'play_surah',
            'surah': surah,
          });
        }
      }),
    );
  }

  void seekToVerse(int verseNumber) {
    if (selectedSurah != null) {
      final key = '$selectedSurah:$verseNumber';
      final timing = currentSegments[key];
      if (timing != null) {
        AppLogger.log(
          "QuranAudio",
          "seekToVerse: $key -> ${timing.timestampFrom}ms",
        );
        unawaited(
          _guarded(
            'seek_to_verse',
            () => player.seek(Duration(milliseconds: timing.timestampFrom)),
          ),
        );
      } else {
        AppLogger.log("QuranAudio", "seekToVerse: no timing found for $key");
      }
    }
  }

  Future<void> changeReciter(ReciterAudioModel newReciter) async {
    AppLogger.log("QuranAudio", "changeReciter: '${newReciter.name}'");
    reciter = newReciter;
    currentReciterName = newReciter.name;
    if (selectedSurah != null) {
      await _guarded('change_reciter', () async {
        final wasPlaying = player.playing;
        if (wasPlaying) {
          await player.stop();
        }
        final success = await init(selectedSurah!);
        if (success && wasPlaying) {
          await player.play();
        }
      });
    }
  }

  /// Stop playback and clear the current surah (mini-player / player
  /// close button). Emits unshowed so every player surface hides.
  Future<void> stopAndClear() async {
    _interruptionResume.cancelPendingResume();
    _loadingTimer?.cancel();
    ++_playbackRequestId;
    _internalStopInFlight = true;
    final stopped = await _guarded('stop_and_clear', player.stop);
    _internalStopInFlight = false;
    AppLogger.logEvent('QuranAudio', 'media_notification_removed', {
      'owner': 'surah',
      'state': 'idle_paused',
      'surah': selectedSurah,
      'reason': stopped ? 'in_app_stop' : 'in_app_stop_failed',
      'channel': 'app.ibad_al_rahmann.audio_v2',
    });
    selectedSurah = null;
    _loadedSurah = null;
    sliderPosition = Duration.zero;
    if (!isClosed) emit(QuranBottomSheetUnshowed());
  }

  @override
  Future<void> close() async {
    AppLogger.log("QuranAudio", "Closing QuranPlayerCubit");
    ++_playbackRequestId;
    _loadingTimer?.cancel();
    await _interruptionResume.dispose();
    _playerStateSubscription?.cancel();
    _positionSubscription?.cancel();
    _playbackEventSubscription?.cancel();
    await _guarded('close_stop', player.stop);
    await _guarded('close_dispose', player.dispose);
    return super.close();
  }
}
