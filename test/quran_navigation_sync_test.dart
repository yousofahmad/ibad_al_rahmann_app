import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/mushaf_pagination.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/quran/quran_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/data/repo/quran_repo.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 2026-12-15 residual Mushaf navigation bugs:
///
/// 1. Fehres during auto-scroll did nothing: the PageView is replaced
///    by a ListView, so the controller jump had no clients and
///    state.currentPage was never updated. The cubit now publishes
///    the target page directly, before moving any controller.
/// 2. Min-layout fast fling fought for seconds: every swiped page
///    enqueued a strip-sync, and strip feedback events queued behind
///    the running sync executed after the suppress guard cleared,
///    animating the main pager backwards. Sync events are now
///    latest-wins and feedback is dropped at call time.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('cubit explicit navigation', () {
    late QuranRepo repo;
    late QuranCubit cubit;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      repo = QuranRepo();
      cubit = QuranCubit(repo);
      // Let _initializeCache/_loadLastPage settle (no saved page).
      for (var i = 0; i < 50 && cubit.state.quranPaperColor == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });

    tearDown(() async {
      await cubit.close();
    });

    test('navigateToVerse during auto-scroll publishes the target page '
        'exactly once and keeps auto-scroll on', () async {
      cubit.toggleAutoScroll();
      expect(cubit.state.isAutoScrolling, isTrue);

      final publishedPages = <int?>[];
      final sub = cubit.stream.listen((s) => publishedPages.add(s.currentPage));

      final target = MushafPagination.pageForAyah(2, 255) - 1;
      await cubit.navigateToVerse(surahNumber: 2, verseNumber: 255);
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      expect(cubit.state.currentPage, target);
      expect(cubit.state.highlightedSurah, 2);
      expect(cubit.state.highlightedAyah, 255);
      // Auto-scroll stays on; the full-layout listener moves the
      // list to the published page and scrolling continues there.
      expect(cubit.state.isAutoScrolling, isTrue);
      // Exactly one currentPage CHANGE (ping-pong regression guard):
      // the highlight emit that follows already carries the target.
      final changes = <int?>[];
      for (final page in publishedPages) {
        if (changes.isEmpty || changes.last != page) changes.add(page);
      }
      expect(changes, [target]);
    });

    test('navigateToPage publishes the target page exactly once', () async {
      final publishedPages = <int?>[];
      final sub = cubit.stream.listen((s) => publishedPages.add(s.currentPage));

      await cubit.navigateToPage(100);
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      expect(cubit.state.currentPage, 100);
      final changes = <int?>[];
      for (final page in publishedPages) {
        if (changes.isEmpty || changes.last != page) changes.add(page);
      }
      expect(changes, [100]);
    });

    test('intermediate pages during a navigation do not move '
        'currentPage backwards', () async {
      final navigation = cubit.navigateToPage(100);
      // Pager passing through intermediate pages on its way there.
      await cubit.onQuranPageChanged(40);
      await cubit.onQuranPageChanged(70);
      expect(cubit.state.currentPage, 100);
      await navigation;
      expect(cubit.state.currentPage, 100);
      // After the navigation, ordinary page changes apply again.
      await cubit.onQuranPageChanged(101);
      expect(cubit.state.currentPage, 101);
    });
  });

  group('repo sync coalescing', () {
    testWidgets(
      'fast fling coalesces to the final page with no backwards jumps',
      (tester) async {
        final repo = QuranRepo();
        final mainPagesSeen = <int>[];

        Widget pager(
          PageController controller,
          int count,
          ValueChanged<int> onChanged,
        ) {
          return PageView.builder(
            controller: controller,
            itemCount: count,
            onPageChanged: onChanged,
            itemBuilder: (_, i) => Center(child: Text('$i')),
          );
        }

        await tester.pumpWidget(
          MaterialApp(
            home: Column(
              children: [
                Expanded(
                  child: pager(repo.minQuranController, 604, (i) {
                    mainPagesSeen.add(i);
                    repo.onQuranPageChanged(i);
                  }),
                ),
                SizedBox(
                  height: 60,
                  child: pager(
                    repo.pagesController,
                    604,
                    repo.onPagesListChanged,
                  ),
                ),
                SizedBox(
                  height: 60,
                  child: pager(
                    repo.surahsController,
                    114,
                    repo.onSurahListChanged,
                  ),
                ),
              ],
            ),
          ),
        );

        // First fling page starts its strip-sync (300ms animation)…
        repo.onQuranPageChanged(10);
        await tester.pump(const Duration(milliseconds: 50));
        // …then the fling continues rapidly to page 13, which is where
        // the user's pager actually lands.
        repo.onQuranPageChanged(11);
        repo.onQuranPageChanged(12);
        repo.minQuranController.jumpToPage(13);

        // Sample the main pager while everything settles: once it has
        // landed on 13 it must never be dragged backwards by stale
        // strip-sync feedback.
        final samples = <int>[];
        for (var i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          samples.add(repo.minQuranController.page!.round());
        }
        await tester.pumpAndSettle();

        expect(samples.every((p) => p == 13), isTrue, reason: '$samples');
        expect(repo.minQuranController.page!.round(), 13);
        expect(repo.pagesController.page!.round(), 13);
        // No backwards page-change callbacks after landing on 13.
        final landedAt = mainPagesSeen.indexOf(13);
        expect(landedAt, greaterThanOrEqualTo(0));
        expect(
          mainPagesSeen.skip(landedAt).every((p) => p == 13),
          isTrue,
          reason: '$mainPagesSeen',
        );
      },
    );

    test('rapid sync events coalesce: only the latest applies', () async {
      final repo = QuranRepo();
      // Page index 100 is in surah 5; page index 0 is surah 1. Fire
      // both without awaiting: the stale first sync is dropped, the
      // latest still applies.
      final first = repo.onQuranPageChanged(100);
      final second = repo.onPagesListChanged(0);
      await Future.wait([first, second]);
      expect(repo.currentSurah, 1);
    });
  });
}
