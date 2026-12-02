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

  // Guards to avoid feedback loops when syncing controllers.
  // They are only ever held inside queued operations (see [_enqueue]),
  // so overlapping calls can no longer interleave and clear each
  // other's guard, and an event arriving while a guard is set is
  // queued behind the running sync instead of being dropped.
  bool _suppressQuranChanged = false;
  bool _suppressPagesChanged = false;
  bool _suppressSurahsChanged = false;

  // Serial queue for all sync operations. Every public sync entry point
  // runs through this chain, in call order, so two overlapping syncs
  // (fast swiping, overlapping navigations) execute one after the other
  // instead of interleaving across awaits.
  Future<void> _syncQueue = Future.value();

  Future<T> _enqueue<T>(Future<T> Function() op) {
    final run = _syncQueue.then((_) => op());
    _syncQueue = run.then((_) {}, onError: (_) {});
    return run;
  }

  /// Surah currently tracked as the sync anchor (test hook).
  @visibleForTesting
  int get currentSurah => _currentSurah;

  // Track current surah to detect changes
  int _currentSurah = 1;

  Future<void> jumpToPage(int pageIndex) =>
      _enqueue(() => _jumpToPage(pageIndex));

  Future<void> _jumpToPage(int pageIndex) async {
    _suppressQuranChanged = true;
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
    }
  }

  // Navigation and sync logic
  Future<void> navigateToPage(int pageIndex) =>
      _enqueue(() => _navigateToPage(pageIndex));

  Future<void> _navigateToPage(int pageIndex) async {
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
      if (fullQuranController.hasClients) {
        anims.add(
          fullQuranController.animateToPage(
            pageIndex,
            duration: const Duration(milliseconds: 400),
            curve: Curves.linearToEaseOut,
          ),
        );
      }
      if (anims.isNotEmpty) {
        await Future.wait(anims);
      }
    } finally {
      _suppressQuranChanged = false;
    }
  }

  Future<void> navigateToVerse(int surahNumber, int verseNumber) =>
      _enqueue(() => _navigateToVerse(surahNumber, verseNumber));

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
      _enqueue(() => _navigateToSurah(surahNumber));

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

  Future<void> onQuranPageChanged(int pageIndex) =>
      _enqueue(() => _onQuranPageChanged(pageIndex));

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

  Future<void> onPagesListChanged(int pageIndex) =>
      _enqueue(() => _onPagesListChanged(pageIndex));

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

  Future<void> onSurahListChanged(int surahIndex) =>
      _enqueue(() => _onSurahListChanged(surahIndex));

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
    unawaited(_enqueue(() => _initControllers(pageNumber)));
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
