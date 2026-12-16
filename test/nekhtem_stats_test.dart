import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/services/nekhtem_stats_service.dart';
import 'package:quran/quran.dart' as quran;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await CacheHelper.init();
  });

  setUp(() async {
    await CacheHelper.prefs.clear();
  });

  final service = NekhtemStatsService();

  group('NekhtemStatsService', () {
    test('markAyahRead increments counts once per distinct ayah', () async {
      await service.markAyahRead(surah: 1, ayah: 1);
      var stats = await service.getStats();
      expect(stats.todayAyahs, 1);
      expect(stats.weekAyahs, 1);
      expect(stats.monthAyahs, 1);
      expect(stats.totalAyahs, 1);
      expect(stats.khatmaCurrent, 1);
      expect(stats.khatmaTotal, 6236);

      await service.markAyahRead(surah: 1, ayah: 2);
      stats = await service.getStats();
      expect(stats.todayAyahs, 2);
      expect(stats.totalAyahs, 2);
      expect(stats.khatmaCurrent, 2);
    });

    test('pressing read twice on the same ayah does not double-count',
        () async {
      await service.markAyahRead(surah: 2, ayah: 255);
      await service.markAyahRead(surah: 2, ayah: 255);
      await service.markAyahRead(surah: 2, ayah: 255);
      final stats = await service.getStats();
      expect(stats.todayAyahs, 1);
      expect(stats.totalAyahs, 1);
      expect(stats.khatmaCurrent, 1);
    });

    test('khatma progress advances and position moves to the next ayah',
        () async {
      await service.markAyahRead(surah: 1, ayah: 1);
      await service.markAyahRead(surah: 1, ayah: 2);
      await service.markAyahRead(surah: 1, ayah: 3);
      final stats = await service.getStats();
      expect(stats.khatmaCurrent, 3);
      expect(stats.khatmaPercent, closeTo(3 / 6236 * 100, 0.0001));

      final (surah, ayah) = await service.getCurrentPosition();
      expect((surah, ayah), (1, 4));
    });

    test('letters count uses Arabic-letters-only rule', () {
      // Tashkeel, spaces and the superscript alef must not count.
      expect(
        NekhtemStatsService.countArabicLetters('بِسْمِ ٱللَّهِ'),
        6, // ب س م ل ل ه — ٱ (U+0671) is outside 0621–064A, tashkeel excluded
      );
      expect(NekhtemStatsService.countArabicLetters('   '), 0);
      expect(NekhtemStatsService.countArabicLetters('بِسْمِ'), 3);
      expect(NekhtemStatsService.countArabicLetters('123'), 0);
    });

    test('letters in stats match the Arabic letters of the read ayahs',
        () async {
      await service.markAyahRead(surah: 1, ayah: 1);
      await service.markAyahRead(surah: 1, ayah: 2);
      final stats = await service.getStats();
      final expected =
          NekhtemStatsService.countArabicLetters(quran.getVerse(1, 1)) +
          NekhtemStatsService.countArabicLetters(quran.getVerse(1, 2));
      expect(expected, greaterThan(0));
      expect(stats.todayLetters, expected);
      expect(stats.totalLetters, expected);
    });

    test('overlay read queue is drained into stats and cleared', () async {
      await CacheHelper.prefs.setString(
        NekhtemStatsService.overlayReadQueueKey,
        json.encode(['2_255', '2_256']),
      );
      final stats = await service.getStats();
      expect(stats.todayAyahs, 2);
      expect(stats.totalAyahs, 2);
      expect(
        CacheHelper.prefs.getString(
          NekhtemStatsService.overlayReadQueueKey,
        ),
        isNull,
      );
      // Draining again must not double-count.
      final again = await service.getStats();
      expect(again.todayAyahs, 2);
    });

    test('duplicate queued final ayah records once and wraps position once',
        () async {
      await CacheHelper.prefs.setString(
        NekhtemStatsService.overlayReadQueueKey,
        json.encode(['114_6', '114_6']),
      );

      final stats = await service.getStats();

      expect(stats.todayAyahs, 1);
      expect(stats.totalAyahs, 1);
      expect(stats.khatmaCurrent, 1);
      expect(await service.getCurrentPosition(), (1, 1));
      expect(
        CacheHelper.prefs.getString(
          NekhtemStatsService.overlayReadQueueKey,
        ),
        isNull,
      );
    });

    test('week counts include yesterday but today counts only today',
        () async {
      const today = '2026-12-06';
      const yesterday = '2026-12-05';
      await service.markAyahRead(surah: 1, ayah: 1, dateKey: today);
      await service.markAyahRead(surah: 1, ayah: 2, dateKey: yesterday);
      final stats = await service.getStats(dateKey: today);
      expect(stats.todayAyahs, 1);
      expect(stats.weekAyahs, 2);
      expect(stats.monthAyahs, 2);
    });

    test('overlay opt-in defaults to false', () async {
      expect(await service.isOverlayEnabled(), isFalse);
      await service.setOverlayEnabled(true);
      expect(await service.isOverlayEnabled(), isTrue);
    });

    group('enabling the overlay seeds the resume position', () {
      test('no saved position: enabling seeds 1:1 with display fields',
          () async {
        expect(
          CacheHelper.prefs.getString(NekhtemStatsService.positionKey),
          isNull,
        );

        await service.setOverlayEnabled(true);

        expect(await service.isOverlayEnabled(), isTrue);
        final (surah, ayah) = await service.getCurrentPosition();
        expect((surah, ayah), (1, 1));
        expect(
          CacheHelper.prefs.getString(NekhtemStatsService.positionKey),
          '1_1',
        );
        expect(
          CacheHelper.prefs.getString(NekhtemStatsService.ayahTextKey),
          quran.getVerse(1, 1),
        );
        expect(
          CacheHelper.prefs.getString(NekhtemStatsService.surahNameKey),
          quran.getSurahNameArabic(1),
        );
        expect(
          CacheHelper.prefs.getInt(NekhtemStatsService.ayahNumberKey),
          1,
        );
      });

      test('existing position is left untouched', () async {
        await service.savePosition(surah: 2, ayah: 255);

        await service.setOverlayEnabled(true);

        expect(
          CacheHelper.prefs.getString(NekhtemStatsService.positionKey),
          '2_255',
        );
        expect(
          CacheHelper.prefs.getString(NekhtemStatsService.ayahTextKey),
          quran.getVerse(2, 255),
        );
      });

      test('disabling never touches the position', () async {
        await service.savePosition(surah: 2, ayah: 255);
        await service.setOverlayEnabled(false);

        expect(await service.isOverlayEnabled(), isFalse);
        expect(
          CacheHelper.prefs.getString(NekhtemStatsService.positionKey),
          '2_255',
        );
      });

      test('disabling with no position does not seed one', () async {
        await service.setOverlayEnabled(false);

        expect(
          CacheHelper.prefs.getString(NekhtemStatsService.positionKey),
          isNull,
        );
      });

      test('only an ayah number saved: enabling seeds from it', () async {
        await CacheHelper.prefs.setInt(
          NekhtemStatsService.ayahNumberKey,
          7,
        );

        await service.setOverlayEnabled(true);

        expect(
          CacheHelper.prefs.getString(NekhtemStatsService.positionKey),
          '1_7',
        );
      });
    });

    test('savePosition persists surah, ayah and display fields', () async {
      await service.savePosition(surah: 2, ayah: 255);
      final (surah, ayah) = await service.getCurrentPosition();
      expect((surah, ayah), (2, 255));
      expect(
        CacheHelper.prefs.getString(NekhtemStatsService.positionKey),
        '2_255',
      );
      expect(
        CacheHelper.prefs.getString(NekhtemStatsService.surahNameKey),
        quran.getSurahNameArabic(2),
      );
      expect(
        CacheHelper.prefs.getInt(NekhtemStatsService.ayahNumberKey),
        255,
      );
      expect(
        CacheHelper.prefs.getString(NekhtemStatsService.ayahTextKey),
        quran.getVerse(2, 255),
      );
    });
  });
}
