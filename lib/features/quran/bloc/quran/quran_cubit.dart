import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/helpers/mushaf_format_repository.dart';
import 'package:ibad_al_rahmann/core/helpers/mushaf_pagination.dart';
import 'package:ibad_al_rahmann/core/services/intro_service.dart';
import 'package:ibad_al_rahmann/features/quran/data/repo/quran_repo.dart';
import 'package:ibad_al_rahmann/features/quran/ui/quran_colors.dart';
import 'package:ibad_al_rahmann/features/quran/data/quran_word.dart';
import 'package:ibad_al_rahmann/features/quran/data/db_helper.dart'; // Ensure db helper import
import 'package:ibad_al_rahmann/services/daily_tracker_service.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';
import 'package:ibad_al_rahmann/features/accountability/accountability_sync_service.dart';
import 'package:quran/quran.dart';

part 'quran_state.dart';

class QuranCubit extends Cubit<QuranState> {
  final bool isWirdMode;
  final bool isKahfMode;
  final String? khatmaId;
  final int? wirdStartPage;
  final int? targetEndPage;
  final int? wirdIndex;
  final Map<int, List<QuranWord>> pageCache = {};
  final Map<int, int> _pageCacheRevisions = {};

  /// Keys for RepaintBoundary per page – used for HD page capture.
  /// Categorized by context (e.g. 'mushaf', 'wird') to avoid GlobalKey collisions.
  final Map<String, GlobalKey> pageKeys = {};

  /// Returns (or creates) a GlobalKey for the given [pageNumber] and [contextPrefix].
  GlobalKey getPageKey(int pageNumber, {String contextPrefix = 'mushaf'}) {
    final key = '${contextPrefix}_$pageNumber';
    return pageKeys.putIfAbsent(key, () => GlobalKey());
  }

  /// Explicit zero-based page to open on (e.g. jump-to-mistake from the
  /// mistakes list). When set, it wins over the saved last-read page:
  /// _loadLastPage used to emit the saved page regardless, so the
  /// body handed the WRONG page to the min/full layout — the jump
  /// landed on the last-read page or teleported there on the next
  /// layout switch (2026-12-14).
  final int? initialPageIndex;

  QuranCubit(
    this._repo, {
    this.isWirdMode = false,
    this.isKahfMode = false,
    this.khatmaId,
    this.wirdStartPage,
    this.targetEndPage,
    this.wirdIndex,
    this.initialPageIndex,
  }) : super(
         QuranState(
           layout: QuranLayout.min,
           juzNumber: 1,
           isWirdMode: isWirdMode,
           isKahfMode: isKahfMode,
           khatmaId: khatmaId,
           wirdStartPage: wirdStartPage,
           targetEndPage: targetEndPage,
           wirdIndex: wirdIndex,
         ),
       ) {
    MushafFormatRepository.instance.selectionRevision.addListener(
      _onMushafFormatChanged,
    );
    _initializeCache();
  }

  void _onMushafFormatChanged() {
    // Capture the reading anchor before consulting the newly activated mapping.
    // The pagination facade retains the prior mapping for this transition.
    final oldPage = (state.currentPage ?? 0) + 1;
    int? surah;
    int? ayah;
    if (state.highlightedSurah != null && state.highlightedAyah != null) {
      surah = state.highlightedSurah;
      ayah = state.highlightedAyah;
    } else {
      final oldData = MushafPagination.previousPageData(oldPage);
      if (oldData.isNotEmpty) {
        surah = oldData.first['surah'] as int?;
        ayah = oldData.first['start'] as int?;
      }
    }
    final newPage = surah != null && ayah != null
        ? MushafPagination.pageForAyah(surah, ayah)
        : oldPage.clamp(1, MushafPagination.pageCount);
    // Keep old entries for callers/tests, but make them ineligible for the new
    // format so an asynchronous old-format load can never overwrite new data.
    _pageCacheRevisions.removeWhere(
      (page, revision) => revision != MushafPagination.revision,
    );
    if (!isClosed) {
      emit(state.copyWith(currentPage: newPage - 1));
    }
  }

  int getCurrentJuzNumber({
    required int surahNumber,
    required int verseNumber,
  }) {
    return getJuzNumber(surahNumber, verseNumber);
  }

  final QuranRepo _repo;

  static const String _lastPageKey = 'last_quran_page';
  static const String _lastWirdPageKey = 'last_wird_page';
  static const String _lastLayoutKey = 'last_quran_layout';
  // CRITICAL independence rule (Yousef 2026-12-18): main Mushaf,
  // wird Mushaf and Kahf paper colours are three SEPARATE keys —
  // changing one must NEVER affect the others. Do not merge.
  static const String _quranColorKey = 'quran_paper_color';
  static const String _wirdColorKey = 'wird_paper_color';
  static const String _kahfColorKey = 'kahf_paper_color';
  static const String _quranMarginKey = 'quran_page_margin';
  static const String _autoScrollSecondsKey = 'auto_scroll_seconds_per_page';

  /// Initialize cache and load the last page
  Future<void> _initializeCache() async {
    try {
      await MushafFormatRepository.instance.initialize();
    } catch (e) {
      // A format-repository failure (e.g. documents dir unavailable)
      // must not block loading the page: pagination falls back to
      // the builtin index and the reader still opens.
      AppLogger.log(
        'Quran',
        'Mushaf format initialize failed, continuing builtin: $e',
      );
    }
    await CacheHelper.init();
    await _loadLastPage();
  }

  /// Load the last page from cache and set it as initial page
  Future<void> _loadLastPage() async {
    int? lastPage;

    if (initialPageIndex != null) {
      // Explicit navigation target (jump-to-mistake): never override
      // it with the saved last-read page. Colors/layout below still
      // load normally.
      lastPage = initialPageIndex!.clamp(0, MushafPagination.pageCount - 1);
    } else if (isKahfMode) {
      lastPage = await DailyTrackerService.getKahfProgress();
    } else if (isWirdMode && khatmaId != null && wirdIndex != null) {
      final int relative =
          CacheHelper.prefs.getInt(
            'wird_${khatmaId}_${wirdIndex}_current_page',
          ) ??
          0;
      lastPage = (wirdStartPage ?? 1) - 1 + relative;
    } else if (isWirdMode) {
      lastPage = CacheHelper.prefs.getInt(_lastWirdPageKey);
    } else {
      lastPage = CacheHelper.prefs.getInt(_lastPageKey);
    }

    final String? lastLayoutString = CacheHelper.prefs.getString(
      _lastLayoutKey,
    );
    // Load saved paper colors from cache (-1 means not set)
    final int? quranColorVal = CacheHelper.prefs.getInt(_quranColorKey);
    final int? wirdColorVal = CacheHelper.prefs.getInt(_wirdColorKey);
    final int? kahfColorVal = CacheHelper.prefs.getInt(_kahfColorKey);

    final double savedMargin =
        (CacheHelper.prefs.getDouble(_quranMarginKey) ?? 16.0).clamp(0.0, 40.0);
    final double savedAutoScrollSeconds =
        (CacheHelper.prefs.getDouble(_autoScrollSecondsKey) ?? 45.0).clamp(
          3.0,
          90.0,
        );
    final Color? qColorSaved = (quranColorVal != null && quranColorVal != -1)
        ? QuranColors.normalizePaper(Color(quranColorVal))
        : null;
    final Color? wColorSaved = (wirdColorVal != null && wirdColorVal != -1)
        ? QuranColors.normalizePaper(Color(wirdColorVal))
        : null;
    final Color? kColorSaved = (kahfColorVal != null && kahfColorVal != -1)
        ? QuranColors.normalizePaper(Color(kahfColorVal))
        : null;

    // The Mushaf has 'special treatment' and does not strictly follow the app's
    // global theme or system brightness for its paper background.
    // Single source for the default (traditional cream) paper colour.
    const Color fallbackColor = QuranColors.defaultPaper;

    final Color qColor = qColorSaved ?? fallbackColor;
    final Color wColor = wColorSaved ?? fallbackColor;
    final Color kColor = kColorSaved ?? fallbackColor;

    final bool initialIsWird = isWirdMode || isKahfMode;
    final QuranLayout initialLayout = initialIsWird
        ? QuranLayout.full
        : (lastLayoutString == 'full' ? QuranLayout.full : QuranLayout.min);

    if (lastPage != null) {
      final int pageNumber = lastPage + 1;
      final pageData = MushafPagination.pageData(pageNumber);
      int juzNum = getCurrentJuzNumber(
        surahNumber: pageData[0]['surah'],
        verseNumber: pageData[0]['start'],
      );
      emit(
        state.copyWith(
          layout: initialLayout,
          juzNumber: juzNum,
          currentPage: lastPage,
          quranPaperColor: qColor,
          wirdPaperColor: wColor,
          kahfPaperColor: kColor,
          quranPageMargin: savedMargin,
          autoScrollSecondsPerPage: savedAutoScrollSeconds,
        ),
      );
    } else {
      // No saved page — still apply color defaults so menus are correct.
      emit(
        state.copyWith(
          layout: initialLayout,
          quranPaperColor: qColor,
          wirdPaperColor: wColor,
          kahfPaperColor: kColor,
          quranPageMargin: savedMargin,
          autoScrollSecondsPerPage: savedAutoScrollSeconds,
        ),
      );
    }
  }

  /// Save the current page to cache
  Future<void> _saveCurrentPage(int pageIndex) async {
    if (state.isKahfMode) {
      await DailyTrackerService.saveKahfProgress(pageIndex);
      // Kahf ends on page 304 (index 303)
      if (pageIndex >= 303) {
        // P3-8 (Rule 22): only count the completion inside the
        // Thu-Maghrib → Fri-Maghrib window. Reading Kahf to the end on a
        // non-Friday (e.g. a stale Friday notification opened late) must
        // not pre-check Friday's checkbox. When prayer times are
        // unavailable the window is unknown — keep the old behaviour.
        if (PrayerService().isKahfTimeOrNull() != false) {
          await DailyTrackerService.markKahfDone();
          // Reflect immediately in حاسب نفسك stats / achievement list.
          await AccountabilitySyncService.syncAndSaveTodayStats();
        } else {
          AppLogger.log(
            'QuranCubit',
            'Kahf finished outside the Kahf window — not marking done',
          );
        }
      }
      return;
    }

    if (state.isWirdMode && state.khatmaId != null && state.wirdIndex != null) {
      final int startPage = state.wirdStartPage ?? 1;
      final int relativeIndex = (pageIndex - (startPage - 1)).clamp(
        0,
        MushafPagination.pageCount,
      );

      await CacheHelper.prefs.setInt(
        'wird_${state.khatmaId}_${state.wirdIndex}_current_page',
        relativeIndex,
      );
      // Also update the global last_wird_page for fallback
      await CacheHelper.prefs.setInt(_lastWirdPageKey, pageIndex);
      return;
    }

    const key = _lastPageKey;
    await CacheHelper.prefs.setInt(key, pageIndex);
  }

  /// Save the current layout to cache
  Future<void> _saveCurrentLayout(QuranLayout layout) async {
    await CacheHelper.prefs.setString(_lastLayoutKey, layout.name);
  }

  PageController get pagesController => _repo.pagesController;
  PageController get surahsController => _repo.surahsController;
  PageController get minQuranController => _repo.minQuranController;
  PageController get fullQuranController => _repo.fullQuranController;

  int get currentSurahIndex =>
      surahsController.hasClients ? (surahsController.page?.round() ?? 0) : 0;

  // Called when Pages list PageView changes (zero-based index)
  void onPagesListChanged(int pageIndex) async {
    await _repo.onPagesListChanged(pageIndex);
  }

  // Jumps immediate without animation for performance optimization
  void jumpToPage(int pageIndex) async {
    await _repo.jumpToPage(pageIndex);
  }

  // Navigate Quran main pager to the given zero-based page index
  Timer? _highlightTimer;

  /// Target page of an in-flight explicit navigation (fehres / search /
  /// bookmark), with a generation so overlapping navigations do not
  /// clear each other's guard. While set, [onQuranPageChanged] ignores
  /// intermediate pages the pager passes through on its way to the
  /// target: the target was already published by [_beginNavigation],
  /// and re-publishing an intermediate page would move
  /// state.currentPage backwards (2026-12-15).
  int? _pendingNavigationPage;
  int _navigationGeneration = 0;

  /// Publish an explicit navigation target BEFORE moving any
  /// controller. The old flow relied on the PageView's onPageChanged
  /// round-trip to update state.currentPage — during auto-scroll the
  /// PageView is replaced by a ListView, the controller jump has no
  /// clients, onPageChanged never fires, and fehres navigation
  /// silently did nothing while the ticker kept the old page
  /// (2026-12-15). Publishing first also preserves the 2026-12-14
  /// ping-pong invariant: every later emit (highlight included)
  /// already carries the target page, never a stale one.
  ({int generation, int target}) _beginNavigation(int pageIndex) {
    final target = pageIndex.clamp(0, MushafPagination.pageCount - 1);
    final generation = ++_navigationGeneration;
    _pendingNavigationPage = target;
    final pageData = MushafPagination.pageData(target + 1);
    final juzNum = getCurrentJuzNumber(
      surahNumber: pageData[0]['surah'],
      verseNumber: pageData[0]['start'],
    );
    AppLogger.log('Quran', 'Navigating to page ${target + 1} (Juz $juzNum)');
    emit(state.copyWith(juzNumber: juzNum, currentPage: target));
    return (generation: generation, target: target);
  }

  void _endNavigation(int generation) {
    if (generation == _navigationGeneration) {
      _pendingNavigationPage = null;
    }
  }

  Future<void> navigateToPage(int pageIndex, {String? highligthedVerse}) async {
    final nav = _beginNavigation(pageIndex);
    try {
      await _repo.navigateToPage(nav.target);
    } finally {
      _endNavigation(nav.generation);
    }

    if (highligthedVerse != null) {
      // Cancel any previous auto-clear timer
      _highlightTimer?.cancel();

      emit(
        state.copyWith(
          highligthedVerse:
              '${highligthedVerse.substring(0, 1)}\u200A${highligthedVerse.substring(1)}',
        ),
      );

      // Auto-clear highlight after 10 seconds
      _highlightTimer = Timer(const Duration(seconds: 10), () {
        clearHighlightedVerse();
      });
    }
  }

  // Clear the transient highlighted verse (e.g., after navigation/scroll)
  void clearHighlightedVerse() {
    _highlightTimer?.cancel();
    if (state.highligthedVerse != null || state.highlightedSurah != null) {
      emit(state.copyWith(clearHighligthedVerse: true));
    }
  }

  Timer? _pageChangeDebounce;

  // Called when Quran PageView page changes (zero-based index)
  Future<void> onQuranPageChanged(int pageIndex) async {
    // Intermediate pages passed through during an explicit navigation
    // must not move state.currentPage backwards from the published
    // target (see _beginNavigation). The target page itself is let
    // through so the repo sync and last-page save still run for it.
    final pendingTarget = _pendingNavigationPage;
    if (pendingTarget != null && pageIndex != pendingTarget) return;

    // Publish the visible page FIRST, before the repo sync below:
    // that sync is queued behind 300-400ms controller animations, so
    // emitting after it left state.currentPage lagging the page on
    // screen — a min/full layout switch in that window reopened the
    // PREVIOUS page (2026-12-14).
    final pageNumber = pageIndex + 1;
    final pageData = MushafPagination.pageData(pageNumber);
    int juzNum = getCurrentJuzNumber(
      surahNumber: pageData[0]['surah'],
      verseNumber: pageData[0]['start'],
    );

    AppLogger.log('Quran', 'Page changed to $pageNumber (Juz $juzNum)');
    emit(state.copyWith(juzNumber: juzNum, currentPage: pageIndex));
    clearHighlightedVerse();

    await _repo.onQuranPageChanged(pageIndex);

    // Stop auto scrolling if manually changed or if new page requires pausing
    if (!state.isAutoScrolling) {
      // if it wasn't auto scrolling, nothing to do here.
    } else {
      // Actually let's stop auto scrolling when user manually swipes
      // If the timer is what triggered it, it's fine. But wait, we can't tell easily.
      // It's better to stop auto scrolling inside the GestureDetector in the UI.
    }

    // Debounce heavy background tasks (I/O) to avoid stuttering during fast scrolls
    _pageChangeDebounce?.cancel();
    _pageChangeDebounce = Timer(const Duration(milliseconds: 500), () async {
      await _saveCurrentPage(pageIndex);
      _preCacheNeighbors(pageNumber);
    });
  }

  Future<void> _preCacheNeighbors(int pageNumber) async {
    // Current page is already being loaded/shown, pre-cache next and previous
    if (pageNumber < MushafPagination.pageCount) {
      _cachePage(pageNumber + 1);
    }
    if (pageNumber > 1) {
      _cachePage(pageNumber - 1);
    }
    // Also next-next
    if (pageNumber < MushafPagination.pageCount - 1) {
      _cachePage(pageNumber + 2);
    }
  }

  Future<void> _cachePage(int pageNumber) async {
    if (pageCache.containsKey(pageNumber) &&
        _pageCacheRevisions[pageNumber] == MushafPagination.revision) {
      return;
    }
    try {
      final revision = MushafPagination.revision;
      final words = await _repo.getPageWords(pageNumber);
      if (revision != MushafPagination.revision) return;
      pageCache[pageNumber] = words;
      _pageCacheRevisions[pageNumber] = revision;
    } catch (e) {
      // debugPrint('Error pre-caching page $pageNumber: $e');
    }
  }

  Future<List<QuranWord>> getOrLoadPageWords(int pageNumber) async {
    if (pageCache.containsKey(pageNumber) &&
        _pageCacheRevisions[pageNumber] == MushafPagination.revision) {
      return pageCache[pageNumber]!;
    }
    final words = await _repo.getPageWords(pageNumber);
    pageCache[pageNumber] = words;
    return words;
  }

  void navigateToSurah(int surahNumber) async {
    await _repo.navigateToSurah(surahNumber);
  }

  Future<void> navigateToVerse({
    required int surahNumber,
    required int verseNumber,
  }) async {
    // Publish the target page first (see _beginNavigation): during
    // auto-scroll there is no PageView to round-trip through, and the
    // highlight emit below must already carry the target page or the
    // full-layout listener would jump back to the stale page
    // (2026-12-14 ping-pong). The highlight itself is still emitted
    // AFTER the controller jump, so the jump's onPageChanged callback
    // (which clears the highlight) cannot erase it.
    final targetPage =
        MushafPagination.pageForAyah(surahNumber, verseNumber) - 1;
    final nav = _beginNavigation(targetPage);
    try {
      await _repo.navigateToVerse(surahNumber, verseNumber);
    } finally {
      _endNavigation(nav.generation);
    }
    // Store coordinates — text-based matching is unreliable
    // because a single word's text can't contain the full verse string.
    emit(
      state.copyWith(
        highlightedSurah: surahNumber,
        highlightedAyah: verseNumber,
      ),
    );
  }

  // Called when Surah list PageView changes (zero-based index)
  Future<void> onSurahListChanged(int surahIndex) async {
    await _repo.onSurahListChanged(surahIndex);
    int juzNum = getCurrentJuzNumber(
      surahNumber: surahIndex + 1,
      verseNumber: 1,
    );

    emit(state.copyWith(juzNumber: juzNum));
  }

  void initControllers(int pageIndex) {
    _repo.initControllers(pageIndex);
    // Silent background preloader for perfectly smooth page experience
    QuranWbwDbHelper.instance.preloadAllPagesInBackground();

    final pageData = MushafPagination.pageData(pageIndex + 1);
    int juzNum = getCurrentJuzNumber(
      surahNumber: pageData[0]['surah'],
      verseNumber: pageData[0]['start'],
    );
    emit(state.copyWith(juzNumber: juzNum, currentPage: pageIndex));
  }

  /// The page actually on screen right now, from the visible
  /// layout's controller. state.currentPage can lag it (async page
  /// -change handling, auto-scroll), and the incoming layout mounts
  /// at state.currentPage — trusting the stale value made min/full
  /// switches jump to a wrong page (2026-12-14). Falls back to
  /// state.currentPage when no controller is attached (auto-scroll
  /// list, wird mode).
  int? _livePageIndex() {
    final controller = state.layout == QuranLayout.min
        ? _repo.minQuranController
        : _repo.fullQuranController;
    if (controller.hasClients) {
      final page = controller.page;
      if (page != null) {
        return page.round().clamp(0, MushafPagination.pageCount - 1);
      }
    }
    return state.currentPage;
  }

  void changeLayout() {
    final nextLayout = state.layout == QuranLayout.min
        ? QuranLayout.full
        : QuranLayout.min;
    AppLogger.log('Quran', 'Double-tap layout switched to ${nextLayout.name}');

    // Carry the LIVE page across the switch, not the possibly stale
    // state value, so both layouts show the same page.
    final livePage = _livePageIndex();
    emit(state.copyWith(layout: nextLayout, currentPage: livePage));
    _saveCurrentLayout(nextLayout);
  }

  void jumpToWird({
    required int startPage,
    required int endPage,
    required int index,
  }) {
    emit(
      state.copyWith(
        wirdStartPage: startPage,
        targetEndPage: endPage,
        wirdIndex: index,
        currentPage: startPage - 1,
      ),
    );
    navigateToPage(startPage - 1);
  }

  /// Reset the intro tutorial so it can be shown again
  Future<void> resetIntroTutorial() async {
    await IntroService.resetDoubleTapIntro();
  }

  void updateState(QuranState newState) {
    emit(newState);
  }

  void setAutoScrollSecondsPerPage(double seconds) {
    final clamped = seconds.clamp(3.0, 90.0);
    CacheHelper.prefs.setDouble(_autoScrollSecondsKey, clamped);
    AppLogger.logEvent('Mushaf', 'auto_scroll_speed_changed', {
      'secondsPerPage': clamped,
      'requestedSecondsPerPage': seconds,
    });
    emit(state.copyWith(autoScrollSecondsPerPage: clamped));
  }

  void setAutoScrollFinished(bool finished) {
    AppLogger.logEvent('Mushaf', 'auto_scroll_state_changed', {
      'state': finished ? 'finished' : 'not_finished',
      'page': state.currentPage,
    });
    emit(
      state.copyWith(
        autoScrollFinished: finished,
        isAutoScrollPaused: finished ? true : state.isAutoScrollPaused,
      ),
    );
  }

  void setAutoScrollPaused(bool paused) {
    AppLogger.logEvent('Mushaf', 'auto_scroll_state_changed', {
      'state': paused ? 'paused' : 'resumed',
      'page': state.currentPage,
      'secondsPerPage': state.autoScrollSecondsPerPage,
    });
    emit(state.copyWith(isAutoScrollPaused: paused));
  }

  void toggleAutoScroll() {
    if (state.isAutoScrolling) {
      stopAutoScroll();
    } else {
      AppLogger.logEvent('Mushaf', 'auto_scroll_state_changed', {
        'state': 'started',
        'page': state.currentPage,
        'secondsPerPage': state.autoScrollSecondsPerPage,
      });
      emit(
        state.copyWith(
          isAutoScrolling: true,
          isAutoScrollPaused: false,
          autoScrollFinished: false,
        ),
      );
    }
  }

  void stopAutoScroll() {
    AppLogger.logEvent('Mushaf', 'auto_scroll_state_changed', {
      'state': 'stopped',
      'page': state.currentPage,
    });
    emit(
      state.copyWith(
        isAutoScrolling: false,
        isAutoScrollPaused: false,
        autoScrollFinished: false,
      ),
    );
  }

  /// Set color for regular Mushaf only (does NOT change app theme).
  void setPaperColor(Color? color) {
    color = color == null ? null : QuranColors.normalizePaper(color);
    CacheHelper.prefs.setInt(_quranColorKey, color?.toARGB32() ?? -1);
    AppLogger.logEvent('Mushaf', 'paper_color_changed', {
      'surface': 'mushaf',
      'colorArgb': color?.toARGB32() ?? -1,
      'wirdColorArgb': CacheHelper.prefs.getInt(_wirdColorKey),
      'kahfColorArgb': CacheHelper.prefs.getInt(_kahfColorKey),
    });
    emit(
      state.copyWith(quranPaperColor: color, clearPaperColor: color == null),
    );
  }

  /// Set color for Wird Mushaf only (does NOT change app theme).
  void setWirdColor(Color? color) {
    color = color == null ? null : QuranColors.normalizePaper(color);
    CacheHelper.prefs.setInt(_wirdColorKey, color?.toARGB32() ?? -1);
    AppLogger.logEvent('Mushaf', 'paper_color_changed', {
      'surface': 'wird',
      'colorArgb': color?.toARGB32() ?? -1,
      'mushafColorArgb': CacheHelper.prefs.getInt(_quranColorKey),
      'kahfColorArgb': CacheHelper.prefs.getInt(_kahfColorKey),
    });
    emit(state.copyWith(wirdPaperColor: color, clearWirdColor: color == null));
  }

  /// Set color for Kahf Mushaf only.
  void setKahfColor(Color? color) {
    color = color == null ? null : QuranColors.normalizePaper(color);
    CacheHelper.prefs.setInt(_kahfColorKey, color?.toARGB32() ?? -1);
    AppLogger.logEvent('Mushaf', 'paper_color_changed', {
      'surface': 'kahf',
      'colorArgb': color?.toARGB32() ?? -1,
      'mushafColorArgb': CacheHelper.prefs.getInt(_quranColorKey),
      'wirdColorArgb': CacheHelper.prefs.getInt(_wirdColorKey),
    });
    emit(state.copyWith(kahfPaperColor: color, clearKahfColor: color == null));
  }

  /// Set the horizontal margin for Mushaf pages.
  void setPageMargin(double margin) {
    final clamped = margin.clamp(0.0, 40.0);
    CacheHelper.prefs.setDouble(_quranMarginKey, clamped);
    emit(state.copyWith(quranPageMargin: clamped));
  }

  void toggleExporting(bool value) {
    emit(state.copyWith(isExporting: value));
  }

  @override
  Future<void> close() {
    MushafFormatRepository.instance.selectionRevision.removeListener(
      _onMushafFormatChanged,
    );
    return super.close();
  }
}
