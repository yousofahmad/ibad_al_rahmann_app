import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/quran/quran_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/data/repo/quran_repo.dart';
import 'package:ibad_al_rahmann/features/quran/ui/quran_colors.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// CRITICAL rule (Yousef 2026-12-18): main Mushaf, wird Mushaf and
/// Kahf paper colours are fully independent — changing one must
/// never affect the others. Papers are 3 light (light mode) + 3
/// dark (dark mode).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await CacheHelper.init();
  });

  test('palette is 3 light + 3 dark, classified correctly', () {
    expect(QuranColors.lightPapers, hasLength(3));
    expect(QuranColors.darkPapers, hasLength(3));
    for (final p in QuranColors.lightPapers) {
      expect(QuranColors.isLightPaper(p), isTrue, reason: '$p');
      expect(
        QuranColors.contrastRatio(Colors.black, p),
        greaterThanOrEqualTo(4.5),
      );
    }
    for (final p in QuranColors.darkPapers) {
      expect(QuranColors.isLightPaper(p), isFalse, reason: '$p');
      expect(
        QuranColors.contrastRatio(Colors.white, p),
        greaterThanOrEqualTo(4.5),
      );
    }
  });

  test('legacy papers normalize preserving light/dark intent', () {
    expect(
      QuranColors.normalizePaper(const Color(0xFFFFFFFF)),
      QuranColors.paperIvory,
    );
    expect(
      QuranColors.normalizePaper(const Color(0xFFF5F5DC)),
      QuranColors.paperParchment,
    );
    expect(
      QuranColors.normalizePaper(const Color(0xFF1E1E1E)),
      QuranColors.paperWarmDark,
    );
    expect(
      QuranColors.normalizePaper(QuranColors.paperNavy),
      QuranColors.paperNavy,
    );
  });

  test('changing one surface paper never touches the others', () {
    final cubit = QuranCubit(QuranRepo(initialPage: 0));
    cubit.setPaperColor(QuranColors.paperParchment);
    cubit.setWirdColor(QuranColors.paperBlack);
    cubit.setKahfColor(QuranColors.paperNavy);

    expect(cubit.state.quranPaperColor, QuranColors.paperParchment);
    expect(cubit.state.wirdPaperColor, QuranColors.paperBlack);
    expect(cubit.state.kahfPaperColor, QuranColors.paperNavy);
    expect(
      CacheHelper.prefs.getInt('quran_paper_color'),
      QuranColors.paperParchment.toARGB32(),
    );
    expect(
      CacheHelper.prefs.getInt('wird_paper_color'),
      QuranColors.paperBlack.toARGB32(),
    );
    expect(
      CacheHelper.prefs.getInt('kahf_paper_color'),
      QuranColors.paperNavy.toARGB32(),
    );

    // Change wird only — main and Kahf stay exactly as they were.
    cubit.setWirdColor(QuranColors.paperIvory);
    expect(cubit.state.quranPaperColor, QuranColors.paperParchment);
    expect(cubit.state.kahfPaperColor, QuranColors.paperNavy);
    expect(
      CacheHelper.prefs.getInt('quran_paper_color'),
      QuranColors.paperParchment.toARGB32(),
    );
    expect(
      CacheHelper.prefs.getInt('kahf_paper_color'),
      QuranColors.paperNavy.toARGB32(),
    );
    cubit.close();
  });
}
