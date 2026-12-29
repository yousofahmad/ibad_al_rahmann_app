import 'dart:async';
import 'dart:io';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ibad_al_rahmann/core/audio/quran_interruption_resume.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/helpers/feature_resource_repository.dart';
import 'package:ibad_al_rahmann/features/quran/data/models/selected_verse_model.dart';
import 'package:ibad_al_rahmann/features/quran/data/services/bookmark_service.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/int_extensions.dart';
import 'package:ibad_al_rahmann/features/quran_reciters/data/models/reciter_model.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:quran/quran.dart';
import 'package:quran/surahs_tashkeel.dart';
part 'verse_player_state.dart';

typedef PairedSurahLoader =
    Future<(Map<int, SurahAudioItem>, Map<String, VerseTiming>)> Function(
      ReciterAudioModel reciter,
    );

/// Resolves the downloaded surah file for a reciter, or null when the surah
/// was not downloaded. The verse player uses it so a paired-surah clip plays
/// from the offline file instead of re-streaming the same recording.
typedef OfflineSurahPathResolver = Future<String?> Function(
  ReciterAudioModel reciter,
  int surahNumber,
);

class VersePlayerCubit extends Cubit<VersePlayerState> {
  VersePlayerCubit({
    AudioPlayer? audioPlayer,
    Future<Map<String, VerseTiming>> Function(ReciterAudioModel)? timingLoader,
    PairedSurahLoader? surahLoader,
    OfflineSurahPathResolver? offlineSurahPath,
    this.loadTimeout = const Duration(seconds: 20),
    this.autoHideDelay = const Duration(seconds: 4),
  }) : player = audioPlayer ?? AudioPlayer(),
       _timingLoader = timingLoader ?? ReciterAudioHelper.getSegments,
       _surahLoader = surahLoader ?? _loadPairedSurahMetadata,
       _offlineSurahPath = offlineSurahPath ?? _defaultOfflineSurahPath,
       super(VersePlayerInitial(showed: false)) {
    ReciterAudioHelper.loadCachedReciters();
    ReciterAudioHelper.availableRecitersNotifier.addListener(
      _onReciterCatalogChanged,
    );
    init();
    verseListener();
    _playbackEventSubscription = player.playbackEventStream.listen(
      (_) {},
      onError: _onPlaybackError,
    );
    // Case 17: pause on adhan focus loss, resume if was playing.
    _interruptionResume.attach(
      isPlaying: () => player.playing,
      pause: () async {
        await _guarded('interruption_pause', player.pause);
        _emitPlayback();
      },
      resume: () async {
        if (isClosed || !_sourceReady || currnetVerse == null) return;
        _play(_loadGeneration);
      },
      log: (event) => AppLogger.log('VersePlayer', event),
    );
  }
  final _interruptionResume = QuranInterruptionResume();

  final AudioPlayer player;
  String? _lastMediaNotificationState;
  final Future<Map<String, VerseTiming>> Function(ReciterAudioModel)
  _timingLoader;
  final PairedSurahLoader _surahLoader;
  final OfflineSurahPathResolver _offlineSurahPath;

  static Future<String?> _defaultOfflineSurahPath(
    ReciterAudioModel reciter,
    int surahNumber,
  ) async {
    try {
      if (!await ReciterAudioHelper.isSurahDownloaded(
        reciter.folderName,
        surahNumber,
      )) {
        return null;
      }
      return await ReciterAudioHelper.getOfflineSurahPath(
        reciter.folderName,
        surahNumber,
      );
    } catch (_) {
      // A filesystem check must never break playback; streaming is the
      // fallback when the offline state cannot be determined.
      return null;
    }
  }

  static Future<(Map<int, SurahAudioItem>, Map<String, VerseTiming>)>
  _loadPairedSurahMetadata(ReciterAudioModel reciter) async {
    final values = await Future.wait<Object>([
      ReciterAudioHelper.getSurahs(reciter),
      ReciterAudioHelper.getSegments(reciter),
    ]);
    return (
      values[0] as Map<int, SurahAudioItem>,
      values[1] as Map<String, VerseTiming>,
    );
  }

  final Duration loadTimeout;
  final Duration autoHideDelay;
  VerseModel? currnetVerse;
  StreamSubscription<PlayerState>? playerStateSubscription;
  StreamSubscription<Duration>? positionSubscription;
  String? reciter;
  double playbackSpeed = 1.0;
  bool isLooping = false;
  bool autoPlayNext = false;
  bool isHighlightWordByWord =
      CacheHelper.prefs.getBool('verse_player_highlight_wbw') ?? true;
  ReciterAudioModel? currentReciterModel;
  Timer? _hideTimer;
  bool _hasAudioSession = false;
  bool _initialAutoHidePending = false;
  int _loadGeneration = 0;
  int _clipStartMs = 0;
  bool _sourceReady = false;
  bool _isChangingVerse = false;
  bool _isSingleWordPlayback = false;
  List<WordSegment> _wordSegments = const [];
  StreamSubscription<PlaybackEvent>? _playbackEventSubscription;

  /// Downloaded file behind the current source, if any. A truncated
  /// download passes the MP3 header check yet fails mid-playback in
  /// ExoPlayer; that error arrives on playbackEventStream, which had
  /// no listener — an unhandled async error that closed the app
  /// (downloaded-audio crash, 2026-12-21). Now it is caught, the bad
  /// file is deleted, and the ayah retries once from the stream.
  String? _activeOfflinePath;
  bool _offlineFallbackUsed = false;

  bool get isPlaying => player.playing;

  /// Runs a player operation so a platform-channel failure (disposed
  /// player, foreground-service start refused, ExoPlayer error) is
  /// logged with its reason instead of escaping as an unhandled async
  /// error that closes the app (2026-12-23 audio Mushaf restarts, where
  /// no playback line reached the log at all).
  Future<bool> _guarded(String action, Future<void> Function() run) async {
    try {
      await run();
      return true;
    } catch (error) {
      AppLogger.logEvent('VersePlayer', 'playback_guard_failed', {
        'action': action,
        'error_type': error.runtimeType.toString(),
        'reason': error.toString(),
        'surah': currnetVerse?.surahNumber,
        'verse': currnetVerse?.verseNumber,
      });
      AppLogger.flushNow();
      return false;
    }
  }

  bool get hasAudioSession => _hasAudioSession;

  /// True when the currently selected reciter ships word-by-word timings
  /// (the 21 reciters with [ReciterAudioModel.hasWordTimings]). The
  /// Mushaf-mistakes "اسمع الكلمة" button is only shown when this is true;
  /// [playSingleWord] falls back to the whole ayah otherwise.
  bool get currentReciterHasWordTimings =>
      currentReciterModel?.hasWordTimings ?? false;

  void _emitPlayback({
    bool? showed,
    bool? loading,
    int? word,
    bool updateWord = false,
    String? error,
    bool clearError = false,
  }) {
    if (isClosed) return;
    emit(
      VersePlayerInitial(
        showed: showed ?? state.showed,
        loading: loading ?? state.loading,
        currentVerse: currnetVerse,
        activeWordIndex: updateWord ? word : state.activeWordIndex,
        errorMessage: clearError ? null : error ?? state.errorMessage,
      ),
    );
  }

  void hideUiOnly() {
    _initialAutoHidePending = false;
    _hideTimer?.cancel();
    _emitPlayback(showed: false);
  }

  void toggleUiOnly() {
    if (!hasAudioSession) return;
    state.showed ? hideUiOnly() : showPlayer();
  }

  void showPlayer() {
    _initialAutoHidePending = false;
    _hideTimer?.cancel();
    if (currnetVerse != null) _emitPlayback(showed: true);
  }

  // Only the initial playback of a session may hide automatically. A manual
  // tap pins visibility until the next tap, regardless of buffering/verse changes.
  void _startHideTimer() {
    if (!_initialAutoHidePending ||
        _hideTimer != null ||
        !player.playing ||
        player.processingState != ProcessingState.ready) {
      return;
    }
    _hideTimer = Timer(autoHideDelay, () {
      _hideTimer = null;
      if (isClosed || !_initialAutoHidePending || !hasAudioSession) return;
      _initialAutoHidePending = false;
      _emitPlayback(showed: false);
    });
  }

  static const Map<String, String> defaultReciters = {
    'ar.alafasy': 'مشاري راشد العفاسي',
    'ar.minshawi': 'محمد صديق المنشاوي (مرتل)',
    'ar.minshawimujawwad': 'محمد صديق المنشاوي (مجود)',
    'ar.abdulbasitmurattal': 'عبد الباسط عبد الصمد (مرتل)',
    'ar.abdulbasitmujawwad': 'عبد الباسط عبد الصمد (مجود)',
    'ar.husary': 'محمود خليل الحصري (مرتل)',
    'ar.husarymuallim': 'محمود خليل الحصري (معلم)',
    'ar.saoodshuraym': 'سعود الشريم',
    'ar.abdurrahmaansudais': 'عبد الرحمن السديس',
    'ar.mahermuaiqly': 'ماهر المعيقلي',
    'ar.yasseraddossari': 'ياسر الدوسري',
    'ar.saadalghamdi': 'سعد الغامدي',
    'ar.ahmedajamy': 'أحمد بن علي العجمي',
    'ar.muhammadjibreel': 'محمد جبريل',
    'ar.muhammadayyoub': 'محمد أيوب',
    'ar.hudhaify': 'علي بن عبد الرحمن الحذيفي',
    'ar.abdullahbasfar': 'عبد الله بصفر',
    'ar.faresabbad': 'فارس عباد',
    'ar.shaatree': 'أبو بكر الشاطري',
    'ar.banna': 'محمود علي البنا',
    'ar.tablawi': 'محمد محمود الطبلاوي',
    'ar.hazzaalbalushi': 'هزاع البلوشي',
    'ar.nasserqatami': 'ناصر القطامي',
    'ar.khaledalqahtani': 'خالد القحطاني',
    'ar.ali_jaber': 'عبد الله علي جابر',
    'ar.aljuhany': 'عبد الله عواد الجهني',
    'ar.aymanswoid': 'أيمن سويد',
    'ar.mustafaismail': 'مصطفى إسماعيل',
    'ar.muhsin_al_qasim': 'محسن القاسم',
    'ar.salahbudair': 'صلاح بدير',
    'ar.salahbukhatir': 'صلاح بو خاطر',
    'ar.abdullahmatroud': 'عبد الله المطرود',
  };

  static const Map<String, String> reciterFolders = {
    'ar.alafasy': 'Alafasy_128kbps',
    'ar.minshawi': 'Minshawy_Murattal_128kbps',
    'ar.minshawimujawwad': 'Minshawy_Mujawwad_192kbps',
    'ar.abdulbasitmurattal': 'Abdul_Basit_Murattal_192kbps',
    'ar.abdulbasitmujawwad': 'Abdul_Basit_Mujawwad_128kbps',
    'ar.husary': 'Husary_128kbps',
    'ar.husarymuallim': 'Husary_Muallim_128kbps',
    'ar.saoodshuraym': 'Saood_ash-Shuraym_128kbps',
    'ar.abdurrahmaansudais': 'Abdurrahmaan_As-Sudais_192kbps',
    'ar.mahermuaiqly': 'Maher_AlMuaiqly_64kbps',
    'ar.yasseraddossari': 'Yasser_Ad-Dussary_128kbps',
    'ar.saadalghamdi': 'Ghamadi_40kbps',
    'ar.ahmedajamy': 'Ahmed_ibn_Ali_al-Ajamy_128kbps_kotSimple',
    'ar.muhammadjibreel': 'Muhammad_Jibreel_128kbps',
    'ar.muhammadayyoub': 'Muhammad_Ayyoub_128kbps',
    'ar.hudhaify': 'Hudhaify_128kbps',
    'ar.abdullahbasfar': 'Abdullah_Basfar_192kbps',
    'ar.faresabbad': 'Fares_Abbad_64kbps',
    'ar.shaatree': 'Abu_Bakr_Ash-Shaatree_128kbps',
    'ar.banna': 'Mahmoud_Ali_Al_Banna_32kbps',
    'ar.tablawi': 'Mohammad_al_Tablaway_128kbps',
    // No EveryAyah folder exists for Hazza Al-Balushi (verified against
    // everyayah.com/data/recitations.js) — entry removed so the player fails
    // fast with a clear error instead of loading a URL that 404s.
    'ar.nasserqatami': 'Nasser_Alqatami_128kbps',
    'ar.khaledalqahtani': 'Khaalid_Abdullaah_al-Qahtaanee_192kbps',
    'ar.ali_jaber': 'Ali_Jaber_64kbps',
    'ar.aljuhany': 'Abdullaah_3awwaad_Al-Juhaynee_128kbps',
    'ar.aymanswoid': 'Ayman_Sowaid_64kbps',
    'ar.mustafaismail': 'Mustafa_Ismail_48kbps',
    'ar.muhsin_al_qasim': 'Muhsin_Al_Qasim_192kbps',
    'ar.salahbudair': 'Salah_Al_Budair_128kbps',
    'ar.salahbukhatir': 'Salaah_AbdulRahman_Bukhatir_128kbps',
    'ar.abdullahmatroud': 'Abdullah_Matroud_128kbps',
  };

  static String getAyahAudioUrl(
    int surahNumber,
    int verseNumber,
    String reciterId,
    ReciterAudioModel? currentReciterModel,
  ) {
    final modelFolder = currentReciterModel?.everyAyahFolder;
    final folder = modelFolder != null && modelFolder.isNotEmpty
        ? modelFolder
        : reciterFolders[reciterId];
    if (folder == null) throw StateError('لا يوجد مصدر آيات لهذا القارئ');
    final s = surahNumber.toString().padLeft(3, '0');
    final v = verseNumber.toString().padLeft(3, '0');
    return 'https://everyayah.com/data/$folder/$s$v.mp3';
  }

  static const _legacyIds = {
    'ar.alafasy': 'mishari_alafasy',
    'ar.minshawi': 'minshawi_murattal',
    'ar.minshawimujawwad': 'minshawi_mujawwad',
    'ar.abdulbasitmurattal': 'abdulbasit_murattal',
    'ar.abdulbasitmujawwad': 'abdulbasit_mujawwad',
    'ar.husary': 'mahmoud_husary_murattal',
    'ar.husarymuallim': 'husary_muallim',
    'ar.saoodshuraym': 'shuraim',
    'ar.abdurrahmaansudais': 'sudais',
    'ar.mahermuaiqly': 'muaiqly',
    'ar.yasseraddossari': 'dosari',
    'ar.saadalghamdi': 'ghamdi',
    'ar.muhammadjibreel': 'jibreel',
    'ar.muhammadayyoub': 'ayyoob',
    'ar.hudhaify': 'huthaify',
    'ar.abdullahbasfar': 'basfar',
    'ar.faresabbad': 'fares_abbad',
    'ar.shaatree': 'shatri',
    'ar.banna': 'banna',
    'ar.tablawi': 'tablawi',
    'ar.nasserqatami': 'qatami',
    'ar.ali_jaber': 'ali_jaber',
    'ar.aljuhany': 'juhani',
    'ar.mustafaismail': 'mustafa_ismail',
    'ar.salahbudair': 'budair',
    'ar.salahbukhatir': 'bukhatir',
    'ar.abdullahmatroud': 'matroud',
  };

  ReciterAudioModel? _resolveReciter(String id) {
    final mapped = _legacyIds[id] ?? id;
    for (final model in ReciterAudioHelper.availableReciters) {
      if (model.id == mapped) return model;
    }
    return null;
  }

  Map<String, String> get reciters => defaultReciters;
  static List<ReciterAudioModel> get allReciters =>
      ReciterAudioHelper.availableReciters;
  bool get supportsWordByWord =>
      currentReciterModel?.supportsWordByWord ?? false;

  void _onReciterCatalogChanged() {
    if (isClosed || reciter == null) return;
    final resolved = _resolveReciter(reciter!);
    if (resolved == null || identical(resolved, currentReciterModel)) return;
    currentReciterModel = resolved;
    if (!supportsWordByWord && isHighlightWordByWord) {
      isHighlightWordByWord = false;
      CacheHelper.prefs.setBool('verse_player_highlight_wbw', false);
    }
    _emitPlayback();
  }

  void init() {
    reciter =
        CacheHelper.prefs.getString('verse_player_reciter') ??
        CacheHelper.prefs.getString('reciter') ??
        defaultReciters.keys.first;
    autoPlayNext = CacheHelper.prefs.getBool('verse_player_auto_play') ?? false;
    currentReciterModel = _resolveReciter(reciter!);
    if (currentReciterModel != null && !supportsWordByWord) {
      isHighlightWordByWord = false;
      CacheHelper.prefs.setBool('verse_player_highlight_wbw', false);
    }
  }

  void changeReciter(String value) {
    reciter = value;
    currentReciterModel = _resolveReciter(value);
    if (!supportsWordByWord) setHighlightMode(false);
    CacheHelper.prefs.setString('verse_player_reciter', value);
    if (currnetVerse != null) unawaited(initVerse(autoPlay: player.playing));
  }

  void selectReciter(ReciterAudioModel model, {ReciterAudioMode? mode}) {
    reciter = model.id;
    currentReciterModel = model;
    if (mode != null) {
      setHighlightMode(
        mode == ReciterAudioMode.wordByWord && model.supportsWordByWord,
      );
    } else if (!supportsWordByWord) {
      setHighlightMode(false);
    }
    CacheHelper.prefs.setString('verse_player_reciter', model.id);
    if (currnetVerse != null) unawaited(initVerse(autoPlay: player.playing));
  }

  void changePlaybackSpeed(double speed) {
    playbackSpeed = speed;
    unawaited(_guarded('set_speed', () => player.setSpeed(speed)));
    _emitPlayback();
  }

  void toggleLoop() {
    isLooping = !isLooping;
    unawaited(
      _guarded(
        'set_loop_mode',
        () => player.setLoopMode(isLooping ? LoopMode.one : LoopMode.off),
      ),
    );
    _emitPlayback();
  }

  void setHighlightMode(bool wordByWord) {
    final supportedMode = wordByWord && supportsWordByWord;
    isHighlightWordByWord = supportedMode;
    CacheHelper.prefs.setBool('verse_player_highlight_wbw', supportedMode);
    _updatePosition(player.position);
    _emitPlayback();
  }

  void toggleHighlightMode() {
    if (!supportsWordByWord) return;
    setHighlightMode(!isHighlightWordByWord);
  }

  void toggleAutoPlayNext() {
    autoPlayNext = !autoPlayNext;
    CacheHelper.prefs.setBool('verse_player_auto_play', autoPlayNext);
    _emitPlayback();
  }

  void setVerse({
    required int surahNumber,
    required int verseNumber,
    required String fontFamily,
    required String verse,
    String? label,
  }) {
    // Invalidate late metadata and positions from the previous verse immediately.
    _loadGeneration++;
    positionSubscription?.cancel();
    positionSubscription = null;
    _wordSegments = const [];
    _clipStartMs = 0;
    _sourceReady = false;
    _isSingleWordPlayback = false;
    currnetVerse = VerseModel(
      surahNumber: surahNumber,
      verseNumber: verseNumber,
      verse: verse,
      fontFamily: fontFamily,
      label: label,
    );
    _emitPlayback(loading: false, updateWord: true, clearError: true);
  }

  Future<void> initVerse({
    bool autoPlay = false,
    bool forceStream = false,
  }) async {
    final verse = currnetVerse;
    if (verse == null || isClosed) return;
    final generation = ++_loadGeneration;
    final model = currentReciterModel;
    final activeReciter = reciter ?? defaultReciters.keys.first;
    final newSession = !_hasAudioSession;
    _hasAudioSession = true;
    if (newSession) _initialAutoHidePending = true;
    _sourceReady = false;
    if (!forceStream) _offlineFallbackUsed = false;
    _wordSegments = const [];
    await positionSubscription?.cancel();
    positionSubscription = null;
    if (!_isCurrent(generation)) return;
    _emitPlayback(
      showed: newSession ? true : null,
      loading: true,
      updateWord: true,
      clearError: true,
    );
    final sourceStarted = DateTime.now().toUtc();
    final sourceWatch = Stopwatch()..start();
    var sourceKind = model?.zipFileName != null
        ? 'per_ayah_archive'
        : 'ayah_or_surah';
    String? sourceFailureReason;
    AppLogger.logEvent('VersePlayer', 'source_load_started', {
      'source': 'selected_reciter_audio',
      'trigger': 'ayah_init',
      'source_kind': sourceKind,
      'operation': generation,
      'actual_start': sourceStarted.toIso8601String(),
    });
    try {
      await player.stop();
      if (!_isCurrent(generation)) return;
      VerseTiming? timing;
      SurahAudioItem? pairedSurah;
      var usePairedClip = false;
      // ZIP metadata contains the authoritative per-ayah audio URL. Its timing
      // must be used with that exact recording, not another reciter/CDN take.
      if (model?.zipFileName != null) {
        final timings = await _timingLoader(model!).timeout(loadTimeout);
        if (!_isCurrent(generation)) return;
        timing = timings['${verse.surahNumber}:${verse.verseNumber}'];
        if (timing?.audioUrl == null || timing!.audioUrl!.isEmpty) {
          throw StateError('تعذر العثور على تسجيل الآية لهذا القارئ');
        }
      } else if (model != null &&
          model.hasSegments &&
          model.segmentsFileName != null) {
        final started = DateTime.now().toUtc();
        final watch = Stopwatch()..start();
        AppLogger.logEvent('VersePlayer', 'paired_source_load_started', {
          'trigger': 'ayah_init',
          'source_kind': 'paired_surah_clip',
          'actual_start': started.toIso8601String(),
        });
        try {
          final paired = await _surahLoader(model).timeout(loadTimeout);
          if (!_isCurrent(generation)) return;
          pairedSurah = paired.$1[verse.surahNumber];
          timing = paired.$2['${verse.surahNumber}:${verse.verseNumber}'];
          final audioUri = pairedSurah == null
              ? null
              : Uri.tryParse(pairedSurah.audioUrl);
          final approvedSource =
              audioUri != null &&
              (model.localOnly
                  ? await FeatureResourceRepository.configured.containsFileUri(
                      audioUri,
                    )
                  : audioUri.scheme == 'https' &&
                        audioUri.host.isNotEmpty &&
                        audioUri.userInfo.isEmpty);
          if (!_isCurrent(generation)) return;
          usePairedClip =
              pairedSurah != null &&
              pairedSurah.surahNumber == verse.surahNumber &&
              approvedSource &&
              timing != null &&
              timing.surahNumber == verse.surahNumber &&
              timing.verseNumber == verse.verseNumber &&
              timing.timestampFrom >= 0 &&
              timing.timestampTo > timing.timestampFrom;
          AppLogger.logEvent('VersePlayer', 'paired_source_load_finished', {
            'trigger': 'ayah_init',
            'source_kind': 'paired_surah_clip',
            'actual_start': started.toIso8601String(),
            'actual_finish': DateTime.now().toUtc().toIso8601String(),
            'duration_ms': watch.elapsedMilliseconds,
            'outcome': usePairedClip ? 'verified' : 'fallback_unverified',
            'reason': usePairedClip
                ? 'matched_and_bounded'
                : 'missing_or_invalid_metadata',
          });
          if (!usePairedClip) timing = null;
        } catch (_) {
          AppLogger.logEvent('VersePlayer', 'paired_source_load_finished', {
            'trigger': 'ayah_init',
            'source_kind': 'paired_surah_clip',
            'actual_start': started.toIso8601String(),
            'actual_finish': DateTime.now().toUtc().toIso8601String(),
            'duration_ms': watch.elapsedMilliseconds,
            'outcome': 'fallback_unverified',
            'reason': 'metadata_load_failed',
          });
        }
      }
      // A downloaded surah is the same recording the clip timings were made
      // against, so play the clip from the offline file when it exists
      // instead of re-streaming it.
      String? offlinePath;
      if (usePairedClip && model != null && !forceStream) {
        offlinePath = await _offlineSurahPath(model, verse.surahNumber);
        if (!_isCurrent(generation)) return;
      }
      final ayahUrl = usePairedClip
          ? offlinePath ?? pairedSurah!.audioUrl
          : timing?.audioUrl ??
                getAyahAudioUrl(
                  verse.surahNumber,
                  verse.verseNumber,
                  activeReciter,
                  model,
                );
      sourceKind = usePairedClip
          ? offlinePath != null
                ? 'paired_surah_clip_offline'
                : 'paired_surah_clip'
          : model?.zipFileName != null
          ? 'per_ayah_archive'
          : 'every_ayah';
      final tag = MediaItem(
        artUri: Uri.parse('asset:///assets/images/gold_notif_audio.webp'),
        id: ayahUrl,
        title: 'سورة ${surahArabicTashkel[verse.surahNumber - 1]}',
        artist: 'الآية ${verse.verseNumber.toArabicNums}',
        album: model?.displayName ?? defaultReciters[activeReciter] ?? 'القارئ',
      );
      final uriSource = offlinePath != null
          ? AudioSource.file(offlinePath, tag: tag)
          : AudioSource.uri(Uri.parse(ayahUrl), tag: tag);
      final source = usePairedClip
          ? ClippingAudioSource(
              child: uriSource,
              start: Duration(milliseconds: timing!.timestampFrom),
              end: Duration(milliseconds: timing.timestampTo),
              tag: tag,
              duration: Duration(
                milliseconds: timing.timestampTo - timing.timestampFrom,
              ),
            )
          : uriSource;
      _activeOfflinePath = offlinePath;
      await player.setAudioSource(source, preload: true).timeout(loadTimeout);
      if (!_isCurrent(generation)) return;
      await player.setSpeed(playbackSpeed);
      await player.setLoopMode(isLooping ? LoopMode.one : LoopMode.off);
      if (!_isCurrent(generation)) return;
      _sourceReady = true;
      _clipStartMs = usePairedClip ? timing!.timestampFrom : 0;
      _emitPlayback(loading: false, clearError: true);
      if (timing != null) {
        _listenToSegments(timing, generation, clipStartMs: _clipStartMs);
      } else if (model != null &&
          model.hasSegments &&
          model.segmentsFileName == null) {
        unawaited(_loadSegmentsAsync(model, verse, generation, ayahUrl));
      }
      if (autoPlay) _play(generation);
    } catch (e) {
      sourceFailureReason = e.runtimeType.toString();
      if (!_isCurrent(generation)) return;
      if (_activeOfflinePath != null && !_offlineFallbackUsed) {
        // Downloaded file failed to load at all: delete it and retry
        // the same ayah from the stream instead of erroring out.
        _offlineFallbackUsed = true;
        final badPath = _activeOfflinePath!;
        _activeOfflinePath = null;
        try {
          await File(badPath).delete();
        } catch (_) {}
        AppLogger.logEvent('VersePlayer', 'downloaded_audio_deleted', {
          'action': 'load_failed_retry_from_stream',
          'error_type': e.runtimeType.toString(),
          'surah': verse.surahNumber,
        });
        await initVerse(autoPlay: autoPlay, forceStream: true);
        return;
      }
      AppLogger.logEvent('VersePlayer', 'source_load_failed', {
        'trigger': 'ayah_init',
        'error_type': e.runtimeType.toString(),
        'reason': e.toString(),
      });
      AppLogger.flushNow();
      // Abort a timed-out native load so it cannot start later on its own.
      await _guarded('abort_failed_load', player.stop);
      if (!_isCurrent(generation)) return;
      _emitPlayback(
        loading: false,
        error: 'تعذر تحميل التلاوة. اضغط تشغيل للمحاولة مرة أخرى.',
      );
    } finally {
      AppLogger.logEvent('VersePlayer', 'source_load_finished', {
        'source': 'selected_reciter_audio',
        'trigger': 'ayah_init',
        'source_kind': sourceKind,
        'operation': generation,
        'actual_start': sourceStarted.toIso8601String(),
        'actual_finish': DateTime.now().toUtc().toIso8601String(),
        'duration_ms': sourceWatch.elapsedMilliseconds,
        'outcome': !_isCurrent(generation)
            ? 'superseded'
            : _sourceReady
            ? 'success'
            : 'failed',
        'reason': sourceFailureReason,
      });
    }
  }

  bool _isCurrent(int generation) => !isClosed && generation == _loadGeneration;

  Future<void> _loadSegmentsAsync(
    ReciterAudioModel model,
    VerseModel verse,
    int generation,
    String expectedAudioUrl,
  ) async {
    final started = DateTime.now().toUtc();
    final watch = Stopwatch()..start();
    var outcome = 'unmatched';
    String? reason;
    AppLogger.logEvent('VersePlayer', 'timing_load_started', {
      'source': 'selected_ayah_metadata',
      'trigger': 'ayah_playback',
      'actual_start': started.toIso8601String(),
    });
    try {
      final timings = await _timingLoader(model).timeout(loadTimeout);
      if (!_isCurrent(generation)) {
        outcome = 'superseded';
        return;
      }
      final timing = timings['${verse.surahNumber}:${verse.verseNumber}'];
      if (timing != null && timing.audioUrl == expectedAudioUrl) {
        _listenToSegments(timing, generation, clipStartMs: _clipStartMs);
        outcome = 'verified';
      }
    } catch (e) {
      outcome = 'failed';
      reason = e.runtimeType.toString();
    } finally {
      AppLogger.logEvent('VersePlayer', 'timing_load_finished', {
        'source': 'selected_ayah_metadata',
        'trigger': 'ayah_playback',
        'actual_start': started.toIso8601String(),
        'actual_finish': DateTime.now().toUtc().toIso8601String(),
        'duration_ms': watch.elapsedMilliseconds,
        'outcome': outcome,
        'reason': reason,
      });
    }
  }

  void _listenToSegments(
    VerseTiming timing,
    int generation, {
    int clipStartMs = 0,
  }) {
    if (!_isCurrent(generation)) return;
    _wordSegments = timing.segments;
    _clipStartMs = clipStartMs;
    _updatePosition(player.position);
    positionSubscription?.cancel();
    positionSubscription = player.positionStream.listen(
      (position) {
        if (_isCurrent(generation)) _updatePosition(position);
      },
      onError: (Object error, StackTrace stackTrace) {
        AppLogger.logEvent('VersePlayer', 'position_stream_error', {
          'error_type': error.runtimeType.toString(),
          'reason': error.toString(),
        });
      },
    );
  }

  void _updatePosition(Duration position) {
    int? word;
    if (isHighlightWordByWord) {
      final offset =
          _wordSegments.isNotEmpty && _wordSegments.first.wordIndex == 0
          ? 1
          : 0;
      final ms = position.inMilliseconds + _clipStartMs;
      for (final segment in _wordSegments) {
        if (ms >= segment.startMs && ms < segment.endMs) {
          word = segment.wordIndex + offset;
          break;
        }
      }
    }
    if (word != state.activeWordIndex) {
      _emitPlayback(word: word, updateWord: true);
    }
  }

  void _play(int generation) {
    AppLogger.logEvent('VersePlayer', 'play_requested', {
      'surah': currnetVerse?.surahNumber,
      'verse': currnetVerse?.verseNumber,
      'source_kind': _activeOfflinePath != null ? 'downloaded_file' : 'stream',
    });
    // Must reach disk before the native player starts: if starting
    // playback kills the process, this line is the evidence.
    AppLogger.flushNow();
    unawaited(
      _guarded('play', player.play).then((started) {
        if (started && _isCurrent(generation)) {
          AppLogger.logEvent('VersePlayer', 'play_started', {
            'owner': 'verse',
            'surah': currnetVerse?.surahNumber,
            'verse': currnetVerse?.verseNumber,
          });
        }
        if (!started && _isCurrent(generation)) {
          _emitPlayback(
            loading: false,
            error: 'تعذر تشغيل التلاوة. حاول مرة أخرى.',
          );
        }
      }),
    );
  }

  void _onPlaybackError(Object error, StackTrace stackTrace) {
    if (isClosed) return;
    AppLogger.logEvent('VersePlayer', 'playback_error', {
      'error_type': error.runtimeType.toString(),
      'reason': error.toString(),
      'source_kind': _activeOfflinePath != null ? 'downloaded_file' : 'stream',
      'surah': currnetVerse?.surahNumber,
      'verse': currnetVerse?.verseNumber,
    });
    AppLogger.flushNow();
    unawaited(_recoverFromPlaybackError());
  }

  Future<void> _recoverFromPlaybackError() async {
    final offlinePath = _activeOfflinePath;
    _sourceReady = false;
    try {
      await player.stop();
    } catch (_) {}
    if (isClosed) return;
    if (offlinePath != null && !_offlineFallbackUsed) {
      _offlineFallbackUsed = true;
      _activeOfflinePath = null;
      try {
        await File(offlinePath).delete();
      } catch (_) {}
      AppLogger.logEvent('VersePlayer', 'downloaded_audio_deleted', {
        'action': 'retry_from_stream',
        'surah': currnetVerse?.surahNumber,
      });
      if (currnetVerse != null) {
        await initVerse(autoPlay: true, forceStream: true);
        return;
      }
    }
    _emitPlayback(
      loading: false,
      error: 'تعذر تشغيل التلاوة. اضغط تشغيل للمحاولة مرة أخرى.',
    );
  }

  void verseListener() {
    playerStateSubscription?.cancel();
    playerStateSubscription = player.playerStateStream.listen((playerState) {
      if (isClosed || !hasAudioSession) return;
      final processing = playerState.processingState;
      final mediaState =
          '${processing.name}_${playerState.playing ? 'playing' : 'paused'}';
      if (mediaState != _lastMediaNotificationState) {
        _lastMediaNotificationState = mediaState;
        AppLogger.logEvent('VersePlayer', 'media_notification_state', {
          'owner': 'verse',
          'state': mediaState,
          'surah': currnetVerse?.surahNumber,
          'verse': currnetVerse?.verseNumber,
          'channel': 'app.ibad_al_rahmann.audio_v2',
          'prefsApplied': false,
          'reason': 'verse_player_fixed_tag',
        });
      }
      if (processing == ProcessingState.ready && playerState.playing) {
        _startHideTimer();
      }
      if (processing == ProcessingState.completed && _sourceReady) {
        AppLogger.logEvent('VersePlayer', 'playback_completed', {
          'owner': 'verse',
          'surah': currnetVerse?.surahNumber,
          'verse': currnetVerse?.verseNumber,
          'nextAction': _isSingleWordPlayback
              ? 'pause_rewind'
              : autoPlayNext && !isLooping
              ? 'auto_advance'
              : 'pause_rewind',
          'reason': _isSingleWordPlayback
              ? 'single_word'
              : isLooping
              ? 'loop_enabled'
              : !autoPlayNext
              ? 'auto_play_next_disabled'
              : 'auto_advance',
        });
        _sourceReady =
            false; // Consume completion once, before the next async load.
        if (_isSingleWordPlayback) {
          // A single word must not advance to the next ayah when it ends,
          // even when auto-play-next is on: rewind it and stop there.
          _isSingleWordPlayback = false;
          unawaited(_guarded('pause_completed', player.pause));
          unawaited(
            _guarded('rewind_completed', () => player.seek(Duration.zero)),
          );
          _sourceReady = true;
          _emitPlayback(loading: false);
        } else if (autoPlayNext && !isLooping) {
          unawaited(playNextVerse());
        } else {
          unawaited(_guarded('pause_completed', player.pause));
          unawaited(
            _guarded('rewind_completed', () => player.seek(Duration.zero)),
          );
          _sourceReady = true;
          _emitPlayback(loading: false);
        }
      } else if (processing == ProcessingState.buffering ||
          processing == ProcessingState.loading) {
        _emitPlayback(loading: true);
      } else if (processing == ProcessingState.ready) {
        _emitPlayback(loading: false);
      } else {
        _emitPlayback();
      }
    }, onError: _onPlaybackError);
  }

  Future<void> playNextVerse() async {
    if (_isChangingVerse || currnetVerse == null) return;
    _isChangingVerse = true;
    try {
      var surah = currnetVerse!.surahNumber;
      var verse = currnetVerse!.verseNumber + 1;
      if (verse > getVerseCount(surah)) {
        if (surah == 114) {
          await _guarded('pause_at_end', player.pause);
          _emitPlayback(loading: false);
          return;
        }
        surah++;
        verse = 1;
      }
      setVerse(
        surahNumber: surah,
        verseNumber: verse,
        fontFamily: 'UthmanicHafs',
        verse: getVerse(surah, verse),
      );
      await initVerse(autoPlay: true);
    } finally {
      _isChangingVerse = false;
    }
  }

  Future<void> playPreviousVerse() async {
    if (_isChangingVerse || currnetVerse == null) return;
    _isChangingVerse = true;
    try {
      var surah = currnetVerse!.surahNumber;
      var verse = currnetVerse!.verseNumber - 1;
      if (verse < 1) {
        if (surah == 1) return;
        surah--;
        verse = getVerseCount(surah);
      }
      setVerse(
        surahNumber: surah,
        verseNumber: verse,
        fontFamily: 'UthmanicHafs',
        verse: getVerse(surah, verse),
      );
      await initVerse(autoPlay: true);
    } finally {
      _isChangingVerse = false;
    }
  }

  /// Plays just one word of one ayah with the currently selected reciter.
  ///
  /// [wordPosition] is the 1-based position of the word inside the ayah,
  /// the same numbering the Mushaf page uses for highlighting. Only
  /// possible for the reciters with word timings
  /// ([currentReciterHasWordTimings]); for any other reciter — or when the
  /// word has no timing for the current reciter — this falls back to
  /// playing the whole ayah and returns normally, never throwing.
  Future<void> playSingleWord({
    required int surah,
    required int ayah,
    required int wordPosition,
  }) async {
    if (isClosed) return;
    if (surah < 1 || surah > 114 || ayah < 1) return;
    String verseText;
    try {
      if (ayah > getVerseCount(surah)) return;
      verseText = getVerse(surah, ayah);
    } catch (_) {
      return;
    }
    setVerse(
      surahNumber: surah,
      verseNumber: ayah,
      fontFamily: 'UthmanicHafs',
      verse: verseText,
    );
    final requestedGeneration = _loadGeneration;
    if (!currentReciterHasWordTimings) {
      await initVerse(autoPlay: true);
      return;
    }
    final clip = await _resolveWordClip(surah, ayah, wordPosition);
    if (!_isCurrent(requestedGeneration)) return;
    if (clip == null) {
      // No timing for this word with this reciter: whole ayah instead.
      await initVerse(autoPlay: true);
      return;
    }
    final generation = ++_loadGeneration;
    final newSession = !_hasAudioSession;
    _hasAudioSession = true;
    if (newSession) _initialAutoHidePending = true;
    _sourceReady = false;
    _offlineFallbackUsed = false;
    _wordSegments = const [];
    await positionSubscription?.cancel();
    positionSubscription = null;
    if (!_isCurrent(generation)) return;
    _emitPlayback(
      showed: newSession ? true : null,
      loading: true,
      updateWord: true,
      clearError: true,
    );
    try {
      await player.stop();
      if (!_isCurrent(generation)) return;
      await player
          .setAudioSource(clip.source, preload: true)
          .timeout(loadTimeout);
      if (!_isCurrent(generation)) return;
      await player.setSpeed(playbackSpeed);
      await player.setLoopMode(isLooping ? LoopMode.one : LoopMode.off);
      if (!_isCurrent(generation)) return;
      _sourceReady = true;
      _isSingleWordPlayback = true;
      _emitPlayback(loading: false, clearError: true);
      // Highlight the single word while its clip plays: the clip position
      // starts at 0, so the segment's absolute start is the clip offset.
      _listenToSegments(
        VerseTiming(
          surahNumber: surah,
          verseNumber: ayah,
          timestampFrom: clip.segment.startMs,
          timestampTo: clip.segment.endMs,
          durationMs: clip.segment.endMs - clip.segment.startMs,
          segments: [clip.segment],
        ),
        generation,
        clipStartMs: clip.segment.startMs,
      );
      _play(generation);
    } catch (error) {
      if (!_isCurrent(generation)) return;
      AppLogger.logEvent('VersePlayer', 'word_playback_failed', {
        'error_type': error.runtimeType.toString(),
        'reason': error.toString(),
        'surah': surah,
        'verse': ayah,
      });
      AppLogger.flushNow();
      await _guarded('abort_word_load', player.stop);
      if (!_isCurrent(generation)) return;
      _emitPlayback(loading: false, error: 'تعذر تشغيل الكلمة. حاول مرة أخرى.');
    }
  }

  /// Finds the [WordSegment] for [wordPosition] inside [timing], using the
  /// same 0-based/1-based numbering the highlighter uses (see
  /// [_updatePosition]): segments whose first wordIndex is 0 are 0-based.
  WordSegment? _wordSegmentFor(VerseTiming? timing, int wordPosition) {
    final segments = timing?.segments;
    if (segments == null || segments.isEmpty) return null;
    final offset = segments.first.wordIndex == 0 ? 1 : 0;
    for (final segment in segments) {
      if (segment.wordIndex + offset == wordPosition &&
          segment.startMs >= 0 &&
          segment.endMs > segment.startMs) {
        return segment;
      }
    }
    return null;
  }

  MediaItem _wordClipTag(int surah, int ayah, int wordPosition) {
    final model = currentReciterModel;
    final activeReciter = reciter ?? defaultReciters.keys.first;
    return MediaItem(
      artUri: Uri.parse('asset:///assets/images/gold_notif_audio.webp'),
      id: '$surah:$ayah:$wordPosition',
      title: 'سورة ${surahArabicTashkel[surah - 1]}',
      artist: 'الآية ${ayah.toArabicNums}',
      album: model?.displayName ?? defaultReciters[activeReciter] ?? 'القارئ',
    );
  }

  /// Resolves the clip for one word, reusing the same timing sources
  /// [initVerse] uses: the per-ayah archive (ZIP reciters, timings from
  /// [_timingLoader]) or the paired-surah recording (timings + surah audio
  /// from [_surahLoader], played from the downloaded file when present).
  /// Returns null when no word clip can be built, so the caller falls back
  /// to the whole ayah.
  Future<({AudioSource source, WordSegment segment})?> _resolveWordClip(
    int surah,
    int ayah,
    int wordPosition,
  ) async {
    final model = currentReciterModel;
    if (model == null) return null;
    final tag = _wordClipTag(surah, ayah, wordPosition);
    if (model.zipFileName != null) {
      Map<String, VerseTiming> timings;
      try {
        timings = await _timingLoader(model).timeout(loadTimeout);
      } catch (_) {
        return null;
      }
      final timing = timings['$surah:$ayah'];
      final segment = _wordSegmentFor(timing, wordPosition);
      final audioUrl = timing?.audioUrl;
      if (segment == null || audioUrl == null || audioUrl.isEmpty) {
        return null;
      }
      return (
        source: ClippingAudioSource(
          child: AudioSource.uri(Uri.parse(audioUrl), tag: tag),
          start: Duration(milliseconds: segment.startMs),
          end: Duration(milliseconds: segment.endMs),
          tag: tag,
          duration: Duration(milliseconds: segment.endMs - segment.startMs),
        ),
        segment: segment,
      );
    }
    if (model.hasSegments && model.segmentsFileName != null) {
      (Map<int, SurahAudioItem>, Map<String, VerseTiming>) paired;
      try {
        paired = await _surahLoader(model).timeout(loadTimeout);
      } catch (_) {
        return null;
      }
      final pairedSurah = paired.$1[surah];
      final timing = paired.$2['$surah:$ayah'];
      final segment = _wordSegmentFor(timing, wordPosition);
      if (pairedSurah == null || timing == null || segment == null) {
        return null;
      }
      final audioUri = Uri.tryParse(pairedSurah.audioUrl);
      var approvedSource = false;
      try {
        approvedSource =
            audioUri != null &&
            (model.localOnly
                ? await FeatureResourceRepository.configured.containsFileUri(
                    audioUri,
                  )
                : audioUri.scheme == 'https' &&
                      audioUri.host.isNotEmpty &&
                      audioUri.userInfo.isEmpty);
      } catch (_) {
        approvedSource = false;
      }
      if (!approvedSource ||
          timing.surahNumber != surah ||
          timing.verseNumber != ayah ||
          timing.timestampFrom < 0 ||
          timing.timestampTo <= timing.timestampFrom ||
          segment.startMs < timing.timestampFrom ||
          segment.endMs > timing.timestampTo) {
        return null;
      }
      // A downloaded surah is the same recording the timings were made
      // against, so clip the word from the offline file when it exists.
      String? offlinePath;
      try {
        offlinePath = await _offlineSurahPath(model, surah);
      } catch (_) {
        offlinePath = null;
      }
      final uriSource = offlinePath != null
          ? AudioSource.file(offlinePath, tag: tag)
          : AudioSource.uri(Uri.parse(pairedSurah.audioUrl), tag: tag);
      return (
        source: ClippingAudioSource(
          child: uriSource,
          start: Duration(milliseconds: segment.startMs),
          end: Duration(milliseconds: segment.endMs),
          tag: tag,
          duration: Duration(milliseconds: segment.endMs - segment.startMs),
        ),
        segment: segment,
      );
    }
    return null;
  }

  void handlePlayPause() {
    if (state.loading || currnetVerse == null) return;
    if (!_sourceReady || state.errorMessage != null) {
      unawaited(initVerse(autoPlay: true));
    } else if (player.playing) {
      _interruptionResume.cancelPendingResume();
      unawaited(_guarded('pause', player.pause));
    } else {
      _play(_loadGeneration);
    }
    _emitPlayback();
  }

  /// Stops playback outright (Nekhtem overlay tap-while-playing).
  /// Unlike [hide], keeps the session and current verse so the overlay
  /// player can play again without a full teardown.
  Future<void> stopPlayback() async {
    _interruptionResume.cancelPendingResume();
    _loadGeneration++;
    final stopped = await _guarded('stop_playback', player.stop);
    AppLogger.logEvent('VersePlayer', 'media_notification_removed', {
      'owner': 'verse',
      'state': 'idle_paused',
      'surah': currnetVerse?.surahNumber,
      'verse': currnetVerse?.verseNumber,
      'reason': stopped ? 'in_app_stop' : 'in_app_stop_failed',
      'channel': 'app.ibad_al_rahmann.audio_v2',
    });
    _emitPlayback(loading: false, clearError: true);
  }

  void show() => showPlayer();

  void hide() {
    _interruptionResume.cancelPendingResume();
    _loadGeneration++;
    _hideTimer?.cancel();
    _hideTimer = null;
    _hasAudioSession = false;
    _initialAutoHidePending = false;
    _sourceReady = false;
    _isSingleWordPlayback = false;
    _activeOfflinePath = null;
    _wordSegments = const [];
    positionSubscription?.cancel();
    positionSubscription = null;
    final hiddenSurah = currnetVerse?.surahNumber;
    final hiddenVerse = currnetVerse?.verseNumber;
    currnetVerse = null;
    unawaited(
      _guarded('hide_stop', player.stop).then((stopped) {
        AppLogger.logEvent('VersePlayer', 'media_notification_removed', {
          'owner': 'verse',
          'state': 'idle_paused',
          'surah': hiddenSurah,
          'verse': hiddenVerse,
          'reason': stopped ? 'in_app_hide' : 'in_app_hide_failed',
          'channel': 'app.ibad_al_rahmann.audio_v2',
        });
      }),
    );
    _emitPlayback(
      showed: false,
      loading: false,
      updateWord: true,
      clearError: true,
    );
  }

  /// Toggle bookmark for current verse with optional label
  Future<bool> toggleBookmark({String? label}) async {
    if (currnetVerse != null) {
      // Create a new VerseModel to ensure the label is correctly captured.
      final verseToBookmark = VerseModel(
        surahNumber: currnetVerse!.surahNumber,
        verseNumber: currnetVerse!.verseNumber,
        verse: currnetVerse!.verse,
        fontFamily: currnetVerse!.fontFamily,
        label: label, // Use the new label passed to this method.
      );

      final isBookmarked = await BookmarkService.toggleBookmark(
        verseToBookmark,
      );

      // Emit state to refresh UI icons immediately
      _emitPlayback();

      return isBookmarked;
    }
    return false;
  }

  /// Check if current verse is bookmarked
  bool isCurrentVerseBookmarked() {
    if (currnetVerse != null) {
      return BookmarkService.isBookmarked(currnetVerse!);
    }
    return false;
  }

  /// Get all bookmarked verses
  List<VerseModel> getAllBookmarks() {
    return BookmarkService.getAllBookmarks();
  }

  /// Get bookmarked verses sorted by date
  List<VerseModel> getBookmarksSortedByDate() {
    return BookmarkService.getBookmarksSortedByDate();
  }

  @override
  Future<void> close() async {
    ReciterAudioHelper.availableRecitersNotifier.removeListener(
      _onReciterCatalogChanged,
    );
    _loadGeneration++;
    _hideTimer?.cancel();
    await _interruptionResume.dispose();
    await playerStateSubscription?.cancel();
    await positionSubscription?.cancel();
    await _playbackEventSubscription?.cancel();
    await _guarded('close_stop', player.stop);
    await _guarded('close_dispose', player.dispose);
    return super.close();
  }
}
