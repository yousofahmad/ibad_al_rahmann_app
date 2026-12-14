import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/features/quran/data/db_helper.dart';
import 'package:ibad_al_rahmann/features/quran/data/quran_word.dart';
import 'package:ibad_al_rahmann/core/helpers/mushaf_pagination.dart';

class QuranRepo {
  // Controllers (owned by repo)
  late PageController pagesController;
  late PageController surahsController;
  late PageController minQuranController;
  late PageController fullQuranController;

  QuranRepo({bool tablet = false, int? initialPage}) {
    final int page = initialPage ?? 0;

    pagesController = PageController(viewportFraction: .17, initialPage: page);

    // Set the initial surah based on the page
    int surahInitialPage = 0;
    if (page > 0) {
      final int surahNumber = _getSurahNumByPage(page + 1);
      surahInitialPage = surahNumber - 1; // Convert to 0-based index
    }

    surahsController = PageController(
      viewportFraction: .55,
      initialPage: surahInitialPage,
    );

    // Update current surah tracking
    if (page > 0) {
      _currentSurah = _getSurahNumByPage(page + 1);
    }

    if (tablet) {
      minQuranController = PageController(
        viewportFraction: .7,
        initialPage: page,
      );
    } else {
      minQuranController = PageController(
        viewportFraction: .85,
        initialPage: page,
      );
    }

    fullQuranController = PageController(
      viewportFraction: 1,
      initialPage: page,
    );
  }

  // Guards to avoid feedback loops when syncing controllers. They are
  // only ever held inside queued operations (see [_enqueue]), so
  // overlapping calls can no longer interleave and clear each other's
  // guard. The public sync entry points check their guard
  // SYNCHRONOUSLY, at call time: an onPageChanged fired by a
  // repo-driven animation is feedback and is dropped on the spot.
  // Checking only at execution time (the old behaviour) let feedback
  // events queue behind the running sync and execute after the guard
  // cleared — a fast fling in min layout enqueued a 300ms strip-sync
  // per page, the strip's intermediate pages enqueued ops animating
  // the main pager backwards, and the two fought for seconds
  // (2026-12-15).
  bool _suppressQuranChanged = false;
  bool _suppressPagesChanged = false;
  bool _suppressSurahsChanged = false;

  // Serial queue for all sync operations. Every public entry point
  // runs through this chain so overlapping syncs never interleave
  // across awaits. Page-sync events (main pager / pages strip / surah
  // strip) are additionally LATEST-WINS: each carries a generation,
  // and a queued sync whose generation has been superseded by a
  // newer event (or by an explicit navigation) is dropped instead of
  // animating controllers through stale intermediate pages. Explicit
  // navigations always run, and invalidate syncs queued before them.
  Future<void> _syncQueue = Future.value();
  int _syncGeneration = 0;

  Future<T> _enqueue<T>(Future<T> Function() op) {
    final run = _syncQueue.then((_) => op());
    _syncQueue = run.then((_) {}, onError: (_) {});
    return run;
  }

  /// Enqueue a page-sync event that only runs if it is still the
  /// latest sync intent when its turn comes.
  Future<void> _enqueueSync(Future<void> Function() op) {
    final generation = ++_syncGeneration;
    return _enqueue(() async {
      if (generation != _syncGeneration) return; // superseded: drop
      await op();
    });
  }

  /// Enqueue an explicit navigation: always runs, and any page-sync
  /// queued before it is stale by definition.
  Future<void> _enqueueNavigation(Future<void> Function() op) {
    _syncGeneration++;
    return _enqueue(op);
  }

  /// Surah currently tracked as the sync anchor (test hook).
  @visibleForTesting
  int get currentSurah => _currentSurah;

  // Track current surah to detect changes
  int _currentSurah = 1;

  Future<void> jumpToPage(int pageIndex) =>
      _enqueueNavigation(() => _jumpToPage(pageIndex));

  Future<void> _jumpToPage(int pageIndex) async {
    _suppressQuranChanged = true;
    _suppressPagesChanged = true;
    try {
      if (minQuranController.hasClients) {
        minQuranController.jumpToPage(pageIndex);
      }
      if (fullQuranController.hasClients) {
        fullQuranController.jumpToPage(pageIndex);
      }
      if (pagesController.hasClients) {
        pagesController.jumpToPage(pageIndex);
      }
      _updateSurahsControllerIfChanged(pageIndex + 1);
    } finally {
      _suppressQuranChanged = false;
      _suppressPagesChanged = false;
    }
  }

  // Navigation and sync logic
  Future<void> navigateToPage(int pageIndex) =>
      _enqueueNavigation(() => _navigateToPage(pageIndex));

  Future<void> _navigateToPage(int pageIndex) async {
    _suppressQuranChanged = true;
    _suppressPagesChanged = true;
    try {
      // Sync the pages strip directly: the pager's onPageChanged
      // feedback is dropped at call time while suppressed, so it can
      // no longer be relied on to drag the strip along (2026-12-15).
      if (pagesController.hasClients) {
        pagesController.jumpToPage(pageIndex);
      }
      final List<Future<void>> anims = [];
      if (minQuranController.hasClients) {
        anims.add(
          minQuranController.animateToPage(
            pageIndex,
            duration: const Duration(milliseconds: 400),
            curve: Curves.linearToEaseOut,
          ),
        );
      }
      if (fullQuranController.hasClients) {
        anims.add(
          fullQuranController.animateToPage(
            pageIndex,
            duration: const Duration(milliseconds: 400),
            curve: Curves.linearToEaseOut,
          ),
        );
      }
      anims.add(_updateSurahsControllerIfChanged(pageIndex + 1));
      if (anims.isNotEmpty) {
        await Future.wait(anims);
      }
    } finally {
      _suppressQuranChanged = false;
      _suppressPagesChanged = false;
    }
  }

  Future<void> navigateToVerse(int surahNumber, int verseNumber) =>
      _enqueueNavigation(() => _navigateToVerse(surahNumber, verseNumber));

  Future<void> _navigateToVerse(int surahNumber, int verseNumber) async {
    // Compute target 0-based page for the verse
    final int page = MushafPagination.pageForAyah(surahNumber, verseNumber) - 1;

    _suppressQuranChanged = true;
    _suppressPagesChanged = true;
    _suppressSurahsChanged = true;
    try {
      if (pagesController.hasClients) {
        pagesController.jumpToPage(page);
      }
      if (surahsController.hasClients) {
        surahsController.jumpToPage(surahNumber - 1);
      }

      if (minQuranController.hasClients) {
        minQuranController.jumpToPage(page);
      }
      if (fullQuranController.hasClients) {
        fullQuranController.jumpToPage(page);
      }

      _currentSurah = surahNumber;
    } finally {
      _suppressQuranChanged = false;
      _suppressPagesChanged = false;
      _suppressSurahsChanged = false;
    }
  }

  Future<void> navigateToSurah(int surahNumber) =>
      _enqueueNavigation(() => _navigateToSurah(surahNumber));

  Future<void> _navigateToSurah(int surahNumber) async {
    final List<int> surahPages = [MushafPagination.pageForAyah(surahNumber, 1)];
    final int page = surahPages.first - 1;

    _suppressQuranChanged = true;
    _suppressPagesChanged = true;
    _suppressSurahsChanged = true;
    try {
      if (pagesController.hasClients) {
        pagesController.jumpToPage(page);
      }
      if (surahsController.hasClients) {
        surahsController.jumpToPage(surahNumber - 1);
      }

      if (minQuranController.hasClients) {
        minQuranController.jumpToPage(page);
      }
      if (fullQuranController.hasClients) {
        fullQuranController.jumpToPage(page);
      }

      _currentSurah = surahNumber;
    } finally {
      _suppressQuranChanged = false;
      _suppressPagesChanged = false;
      _suppressSurahsChanged = false;
    }
  }

  Future<void> onQuranPageChanged(int pageIndex) {
    // Feedback from a repo-driven jump/animation: drop at call time,
    // before it can queue behind the running sync (see guard comment).
    if (_suppressQuranChanged) return Future.value();
    return _enqueueSync(() => _onQuranPageChanged(pageIndex));
  }

  Future<void> _onQuranPageChanged(int pageIndex) async {
    if (_suppressQuranChanged) return;

    final int target = pageIndex;
    final int currentPages = pagesController.hasClients
        ? (pagesController.page?.round() ?? pagesController.initialPage)
        : pagesController.initialPage;

    final List<Future<void>> pending = [];

    // Sync other Mushaf controller
    _suppressQuranChanged = true;
    try {
      if (minQuranController.hasClients &&
          (minQuranController.page?.round() ??
                  minQuranController.initialPage) !=
              target) {
        minQuranController.jumpToPage(target);
      }
      if (fullQuranController.hasClients &&
          (fullQuranController.page?.round() ??
                  fullQuranController.initialPage) !=
              target) {
        fullQuranController.jumpToPage(target);
      }
    } finally {
      _suppressQuranChanged = false;
    }

    if (currentPages != target) {
      _suppressPagesChanged = true;
      if (pagesController.hasClients) {
        pending.add(
          pagesController.animateToPage(
            target,
            duration: const Duration(milliseconds: 300),
            curve: Curves.linearToEaseOut,
          ),
        );
      }
    }
    // Check if surah changed alongside
    pending.add(_updateSurahsControllerIfChanged(pageIndex + 1));

    try {
      await Future.wait(pending);
    } finally {
      _suppressPagesChanged = false;
    }
  }

  Future<void> onPagesListChanged(int pageIndex) {
    if (_suppressPagesChanged) return Future.value();
    return _enqueueSync(() => _onPagesListChanged(pageIndex));
  }

  Future<void> _onPagesListChanged(int pageIndex) async {
    if (_suppressPagesChanged) return;

    _suppressQuranChanged = true;
    try {
      final List<Future<void>> anims = [];
      if (minQuranController.hasClients) {
        anims.add(
          minQuranController.animateToPage(
            pageIndex,
            duration: const Duration(milliseconds: 400),
            curve: Curves.linearToEaseOut,
          ),
        );
      }
      anims.add(_updateSurahsControllerIfChanged(pageIndex + 1));

      if (anims.isNotEmpty) {
        await Future.wait(anims);
      }
    } finally {
      _suppressQuranChanged = false;
    }
  }

  Future<void> onSurahListChanged(int surahIndex) {
    if (_suppressSurahsChanged) return Future.value();
    return _enqueueSync(() => _onSurahListChanged(surahIndex));
  }

  Future<void> _onSurahListChanged(int surahIndex) async {
    if (_suppressSurahsChanged) return;
    await _navigateToSurah(surahIndex + 1);
  }

  int _getSurahNumByPage(int pageNumber) {
    final pageData = MushafPagination.pageData(pageNumber)[0];
    final int page = pageData['surah'];
    return page;
  }

  Future<void> _updateSurahsControllerIfChanged(int pageNumber) async {
    final int newSurah = _getSurahNumByPage(pageNumber);
    if (newSurah != _currentSurah) {
      _suppressSurahsChanged = true;
      try {
        if (surahsController.hasClients) {
          await surahsController.animateToPage(
            newSurah - 1, // Convert to 0-based index
            duration: const Duration(milliseconds: 300),
            curve: Curves.linearToEaseOut,
          );
        }
      } finally {
        _suppressSurahsChanged = false;
      }
      _currentSurah = newSurah;
    }
  }

  //! Used to initialize all controllers after switching from full to mini layout
  //! Also used to initialize with cached page on app start
  void initControllers(int pageNumber) {
    unawaited(_enqueueNavigation(() => _initControllers(pageNumber)));
  }

  Future<void> _initControllers(int pageNumber) async {
    final int surahNumber = _getSurahNumByPage(pageNumber + 1);
    _suppressQuranChanged = true;
    _suppressPagesChanged = true;
    _suppressSurahsChanged = true;

    try {
      final List<Future<void>> anims = [];

      if (minQuranController.hasClients) {
        minQuranController.jumpToPage(pageNumber);
      }

      if (pagesController.hasClients) {
        pagesController.jumpToPage(pageNumber);
      }

      if (surahsController.hasClients) {
        surahsController.jumpToPage(surahNumber - 1);
      }

      if (fullQuranController.hasClients) {
        fullQuranController.jumpToPage(pageNumber);
      }

      if (anims.isNotEmpty) {
        await Future.wait(anims);
      }

      _currentSurah = surahNumber;
    } finally {
      _suppressQuranChanged = false;
      _suppressPagesChanged = false;
      _suppressSurahsChanged = false;
    }
  }

  Future<List<QuranWord>> getPageWords(int pageNumber) async {
    return QuranWbwDbHelper.instance.getPageWords(pageNumber);
  }
}
