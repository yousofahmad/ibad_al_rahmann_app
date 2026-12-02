import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/features/quran/data/repo/quran_repo.dart';

/// P1-8: repo sync guards used to be shared plain bools held across awaits,
/// so overlapping syncs could clear each other's guard or silently drop an
/// event arriving while a guard was set. Sync operations are now serialized
/// through a queue; these tests pin the observable behaviour (call order
/// wins, nothing dropped, guards never stick).
void main() {
  test('overlapping page/surah events serialize in call order, none dropped',
      () async {
    final repo = QuranRepo();
    // Fire both without awaiting: the second must wait for the first and
    // still apply (previously it could early-return on a held guard).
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

  test('onSurahListChanged is not dropped by a concurrent sync', () async {
    final repo = QuranRepo();
    final first = repo.navigateToVerse(2, 255);
    final second = repo.onSurahListChanged(0);
    await Future.wait([first, second]);
    // Last event wins: surah index 0 -> surah 1.
    expect(repo.currentSurah, 1);
  });
}
