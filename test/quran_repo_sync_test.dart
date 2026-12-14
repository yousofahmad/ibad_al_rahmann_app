import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/features/quran/data/repo/quran_repo.dart';

/// P1-8: repo sync guards used to be shared plain bools held across awaits,
/// so overlapping syncs could clear each other's guard. Sync operations are
/// serialized through a queue and page-sync events are latest-wins
/// (2026-12-15: a fast fling must not animate controllers through stale
/// intermediate pages, and animation feedback is dropped at call time).
/// These tests pin the observable behaviour (latest event wins, explicit
/// navigations always run, guards never stick).
void main() {
  test('overlapping page/surah events coalesce, latest wins', () async {
    final repo = QuranRepo();
    // Fire both without awaiting: the stale first sync is dropped and
    // the latest event applies.
    final first = repo.onQuranPageChanged(100);
    final second = repo.onPagesListChanged(0);
    await Future.wait([first, second]);
    // Last event wins: page index 0 -> page 1 -> surah 1.
    expect(repo.currentSurah, 1);
  });

  test('overlapping navigateToSurah calls both complete, last wins', () async {
    final repo = QuranRepo();
    final a = repo.navigateToSurah(2);
    final b = repo.navigateToSurah(114);
    await Future.wait([a, b]);
    expect(repo.currentSurah, 114);
  });

  test('guards do not stick after overlapping syncs', () async {
    final repo = QuranRepo();
    await Future.wait([repo.navigateToPage(50), repo.onQuranPageChanged(10)]);
    // A later sync still applies instead of being suppressed.
    await repo.onPagesListChanged(0);
    expect(repo.currentSurah, 1);
  });

  test('onSurahListChanged after a navigation still applies', () async {
    final repo = QuranRepo();
    final first = repo.navigateToVerse(2, 255);
    final second = repo.onSurahListChanged(0);
    await Future.wait([first, second]);
    // Last event wins: surah index 0 -> surah 1.
    expect(repo.currentSurah, 1);
  });
}
