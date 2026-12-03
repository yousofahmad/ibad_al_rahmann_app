import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/data/quran_audio_index.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/verse_player/verse_player_cubit.dart';
import 'package:ibad_al_rahmann/features/quran_reciters/data/models/reciter_model.dart';

/// Guards the audio source data fixed in the Dec 2026 audio investigation.
///
/// Every URL/folder asserted here was verified live (HTTP HEAD) against the
/// real CDNs before the fix landed:
/// - tarteel.ai per-ayah IDs (husary / husaryMuallim / husaryMujawwad) and
///   surah paths (husary/murattal, minshawy/murattal),
/// - download.quranicaudio.com surah URLs for all 41 built-in reciters,
/// - everyayah.com/data/recitations.js (the authoritative folder list).
/// A test that needs the network would be flaky, so these assert the data
/// itself — if a source moves again, update the data AND the test.
void main() {
  ReciterAudioModel byId(String id) =>
      ReciterAudioHelper.availableReciters.firstWhere((r) => r.id == id);

  group('Husary murattal / muallim are not swapped', () {
    test('murattal loads the ZIP whose ayah audio is tarteel husary', () {
      final murattal = byId('mahmoud_husary_murattal');
      expect(
        murattal.zipFileName,
        'ayah-recitation-mahmoud-khalil-al-husary-murattal-hafs-957.json.zip',
      );
    });

    test('muallim loads the ZIP whose ayah audio is tarteel husaryMuallim',
        () {
      final muallim = byId('husary_muallim');
      expect(
        muallim.zipFileName,
        'ayah-recitation-mahmoud-khalil-al-husary-murattal-hafs-955.json.zip',
      );
    });

    test('murattal surah URLs use the murattal recording, not muallim', () {
      final data =
          QuranAudioIndex.surahData['surah-recitation-mahmoud-husary-murattal']!;
      for (final surah in ['1', '2', '36', '114']) {
        final url = data[surah]!['audio_url'] as String;
        expect(url, contains('quran/surah/husary/murattal/mp3/'));
        expect(url, isNot(contains('husary/muallim')));
      }
    });
  });

  group('Minshawi murattal surah URLs resolve', () {
    test('uses tarteel minshawy/murattal, not the dead quranicaudio path',
        () {
      final data =
          QuranAudioIndex.surahData['surah-recitation-muhammad-siddiq-al-minshawi']!;
      for (final surah in ['1', '2', '36', '114']) {
        final url = data[surah]!['audio_url'] as String;
        expect(
          url,
          'https://audio-cdn.tarteel.ai/quran/surah/minshawy/murattal/mp3/${surah.padLeft(3, '0')}.mp3',
        );
      }
    });
  });

  group('EveryAyah folders are real folders', () {
    test('corrected folder names', () {
      expect(
        byId('juhani').everyAyahFolder,
        'Abdullaah_3awwaad_Al-Juhaynee_128kbps',
      );
      expect(
        byId('mahmoud_husary_mujawwad').everyAyahFolder,
        'Husary_Mujawwad_64kbps',
      );
      expect(
        byId('bukhatir').everyAyahFolder,
        'Salaah_AbdulRahman_Bukhatir_128kbps',
      );
      expect(byId('sahl_yasin').everyAyahFolder, 'Sahl_Yassin_128kbps');
    });

    test('reciters EveryAyah does not host have no folder (fail fast)', () {
      // Category D: no segments and no EveryAyah folder, so ayah-by-ayah is
      // not offered for them instead of loading a URL that 404s.
      for (final id in ['kalbani', 'wadee_yamani', 'noreen_siddiq']) {
        final reciter = byId(id);
        expect(reciter.everyAyahFolder, isEmpty, reason: id);
        expect(reciter.supportsAyahByAyah, isFalse, reason: id);
        expect(reciter.supportsFullSurah, isTrue, reason: id);
      }
      // Category B keeps ayah-by-ayah through the paired-surah clip; the
      // dead EveryAyah fallback is cleared so it fails fast instead.
      for (final id in ['baleela', 'jalil', 'salimi']) {
        final reciter = byId(id);
        expect(reciter.everyAyahFolder, isEmpty, reason: id);
        expect(reciter.supportsAyahByAyah, isTrue, reason: id);
      }
    });

    test('getAyahAudioUrl throws a clear error without a folder', () {
      expect(
        () => ReciterAudioHelper.getAyahAudioUrl(
          1,
          1,
          byId('kalbani'),
        ),
        throwsStateError,
      );
    });
  });

  group('legacy EveryAyah folder map (verse player fallback)', () {
    test('corrected folders', () {
      expect(
        VersePlayerCubit.reciterFolders['ar.aljuhany'],
        'Abdullaah_3awwaad_Al-Juhaynee_128kbps',
      );
      expect(
        VersePlayerCubit.reciterFolders['ar.khaledalqahtani'],
        'Khaalid_Abdullaah_al-Qahtaanee_192kbps',
      );
      expect(
        VersePlayerCubit.reciterFolders['ar.salahbukhatir'],
        'Salaah_AbdulRahman_Bukhatir_128kbps',
      );
    });

    test('no entry for a reciter EveryAyah does not host', () {
      expect(
        VersePlayerCubit.reciterFolders.containsKey('ar.hazzaalbalushi'),
        isFalse,
      );
    });
  });

  group('bundled surah index covers every built-in reciter', () {
    test('all 41 folder names have surah 1 and 114 entries', () {
      for (final reciter in ReciterAudioHelper.availableReciters) {
        final data = QuranAudioIndex.surahData[reciter.folderName];
        expect(data, isNotNull, reason: reciter.folderName);
        expect(data!['1']!['audio_url'], isNotEmpty);
        expect(data['114']!['audio_url'], isNotEmpty);
      }
    });

    test('no tarteel URL is built from a folder name', () {
      // A folder name (surah-recitation-... / qul_...) is never a valid
      // tarteel slug; such a URL always 404s.
      for (final folderData in QuranAudioIndex.surahData.values) {
        for (final entry in folderData.values) {
          final url = entry['audio_url'] as String;
          expect(url, isNot(contains('quran/surah/surah-recitation-')));
          expect(url, isNot(contains('quran/surah/qul_')));
        }
      }
    });
  });
}
