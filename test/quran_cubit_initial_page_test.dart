import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/helpers/mushaf_pagination.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/quran/quran_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/data/repo/quran_repo.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Jump-to-mistake regression (2026-12-14): tapping a mistake in the
/// list opened the wrong page — the 1-based page number was passed
/// where a zero-based index was expected (next page), AND the
/// cubit's async last-page load overwrote currentPage with the saved
/// last-read page, so the layout mounted/teleported there.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({'last_quran_page': 100});
    await CacheHelper.init();
  });

  test('pageForAyah is 1-based; the screen index is page - 1', () {
    // Al-Fatiha ayah 1 is on page 1 -> zero-based index 0.
    expect(MushafPagination.pageForAyah(1, 1), 1);
    expect(MushafPagination.pageForAyah(1, 1) - 1, 0);
    // Ayat al-Kursi (2:255) is on page 42 -> index 41.
    expect(MushafPagination.pageForAyah(2, 255), 42);
    expect(MushafPagination.pageForAyah(2, 255) - 1, 41);
  });

  test('explicit initialPageIndex wins over saved last-read page', () async {
    final cubit = QuranCubit(QuranRepo(initialPage: 41), initialPageIndex: 41);
    addTearDown(cubit.close);
    // Let the async cache load settle.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(cubit.state.currentPage, 41);
  });

  test('without an explicit page the saved last-read page loads', () async {
    final cubit = QuranCubit(QuranRepo(initialPage: 100));
    addTearDown(cubit.close);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(cubit.state.currentPage, 100);
  });

  test('layout switch carries the live page, not a stale state page', () async {
    final cubit = QuranCubit(QuranRepo(initialPage: 41), initialPageIndex: 41);
    addTearDown(cubit.close);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(cubit.state.layout, QuranLayout.min);
    cubit.changeLayout();
    expect(cubit.state.layout, QuranLayout.full);
    expect(cubit.state.currentPage, 41);
    cubit.changeLayout();
    expect(cubit.state.layout, QuranLayout.min);
    expect(cubit.state.currentPage, 41);
  });
}
