import 'dart:convert';

import 'package:ibad_al_rahmann/services/app_logger.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:quran/quran.dart' as quran;

import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/helpers/prayer_day_helper.dart';
import 'package:ibad_al_rahmann/core/helpers/tafsir_helper.dart';

/// Nekhtem (الحفظ والتسميع) reading statistics.
///
/// Separate from صلاتي and حاسب نفسك statistics on purpose: Nekhtem
/// counts **distinct ayahs marked read with the manual "قرأت ✓" button**
/// (or the ✓ button on the ayah overlay), never display, audio playback
/// or scrolling — the same manual rule Nekhtem itself uses.
///
/// Storage design (all keys are `nekhtem_*`, nothing shared with the
/// `stats_$dateKey` accountability JSON):
/// * `nekhtem_stats_$dateKey` — one JSON per Fajr-based prayer-cycle day
///   (Rule 26 / D1, via [PrayerDayHelper.getActivePrayerCycleDate]):
///   `{'ayahs': int, 'letters': int, 'read': ['<surah>_<ayah>', ...]}`.
///   The per-day `read` list is what makes a re-press of ✓ on the same
///   ayah a no-op for that day.
/// * `nekhtem_khatma_read` — StringList of `'<surah>_<ayah>'` read in the
///   current khatma cycle. This is the distinctness set for the khatma:
///   an ayah already in it is not counted again until the cycle ends.
/// * `nekhtem_khatma_completed` — int, finished khatma cycles.
/// * `nekhtem_total_letters` — int, Arabic letters of distinct ayahs
///   read since the app was first used (kept across khatma cycles).
/// * `nekhtem_current_position` / `nekhtem_current_ayah_text` /
///   `nekhtem_current_surah_name` / `nekhtem_current_ayah_number` —
///   the resume position (written by this service and by the Nekhtem
///   screen; read by the native ayah overlay).
/// * `nekhtem_overlay_enabled` — bool, opt-in for the ayah overlay
///   (default false).
/// * `nekhtem_overlay_window_enabled` / `_start_min` / `_end_min` —
///   optional time window for the overlay (minutes of day). Disabled
///   (default) = always-on; enabled = fresh shows only inside the
///   window (start > end means an overnight window).
/// * `nekhtem_current_tafsir_text` / `nekhtem_current_tafsir_book` —
///   [savePosition] always writes the current ayah's tafsir from the
///   selected/downloaded book; the native overlay keeps it HIDDEN and
///   reveals it only when «؟» is pressed (Yousef, 2026-12-17).
/// * `nekhtem_overlay_read_queue` — JSON array of `'<surah>_<ayah>'`
///   written by the native overlay when the user presses ✓ there;
///   drained (read + cleared) by this service whenever stats are read.
///
/// Week / month totals are sums of the daily JSON files for the last
/// 7 / 30 cycle days. Note the edge case: an ayah read once in each of
/// two khatma cycles inside the same week counts once in each daily
/// file, so the week total can contain the same ayah twice — the daily
/// and khatma totals stay distinct-correct.
class NekhtemStatsService {
  /// Total ayahs in the Quran — the khatma target.
  static const int totalQuranAyahs = 6236;

  static const String positionKey = 'nekhtem_current_position';
  static const String ayahTextKey = 'nekhtem_current_ayah_text';
  static const String surahNameKey = 'nekhtem_current_surah_name';
  static const String ayahNumberKey = 'nekhtem_current_ayah_number';
  static const String overlayEnabledKey = 'nekhtem_overlay_enabled';
  static const String overlayWindowEnabledKey =
      'nekhtem_overlay_window_enabled';
  static const String overlayWindowStartMinKey =
      'nekhtem_overlay_window_start_min';
  static const String overlayWindowEndMinKey = 'nekhtem_overlay_window_end_min';
  static const String overlayReadQueueKey = 'nekhtem_overlay_read_queue';
  static const String tafsirTextKey = 'nekhtem_current_tafsir_text';
  static const String tafsirBookKey = 'nekhtem_current_tafsir_book';

  static const String _khatmaReadKey = 'nekhtem_khatma_read';
  static const String _khatmaCompletedKey = 'nekhtem_khatma_completed';
  static const String _totalLettersKey = 'nekhtem_total_letters';

  static String _dayStatsKey(String dateKey) => 'nekhtem_stats_$dateKey';

  static String _readKey(int surah, int ayah) => '${surah}_$ayah';

  /// Counts **Arabic letters only** (U+0621–U+064A) in [text].
  ///
  /// Spaces, tashkeel (harakat, shadda, sukun…), the superscript alef,
  /// Quranic annotation signs and the ayah-end symbol are NOT counted.
  /// This is the rule behind the "عدد الحروف" counter.
  static int countArabicLetters(String text) {
    var count = 0;
    for (final rune in text.runes) {
      if (rune >= 0x0621 && rune <= 0x064A) count++;
    }
    return count;
  }

  /// The ayah after ([surah], [ayah]) in Mushaf order; wraps from
  /// 114:6 back to 1:1 (a new khatma cycle).
  @visibleForTesting
  static (int surah, int ayah) nextAyahAfter(int surah, int ayah) {
    final count = quran.getVerseCount(surah);
    if (ayah < count) return (surah, ayah + 1);
    if (surah < 114) return (surah + 1, 1);
    return (1, 1);
  }

  String _todayKey() => PrayerDayHelper.getActivePrayerCycleDate();

  String _formatKey(DateTime day) => DateFormat('yyyy-MM-dd').format(day);

  /// Drains `nekhtem_overlay_read_queue` (written by the native overlay
  /// when the user presses ✓ there) and records every queued ayah.
  /// The queue is cleared before recording, so a crash mid-drain can
  /// lose at most the in-flight batch, never double-count it.
  Future<void> drainOverlayQueue({String? dateKey}) async {
    final prefs = CacheHelper.prefs;
    final raw = prefs.getString(overlayReadQueueKey);
    if (raw == null || raw.isEmpty) return;
    await prefs.remove(overlayReadQueueKey);
    final key = dateKey ?? _todayKey();
    List<dynamic> queued;
    try {
      queued = json.decode(raw) as List<dynamic>;
    } catch (e, stack) {
      AppLogger.logFailure(
        'NekhtemStats',
        'overlay_read_queue_malformed',
        e,
        stack,
        {'bytes': raw.length},
      );
      return;
    }
    for (final entry in queued) {
      final parts = entry.toString().split('_');
      if (parts.length != 2) continue;
      final surah = int.tryParse(parts[0]);
      final ayah = int.tryParse(parts[1]);
      if (surah == null || ayah == null) continue;
      if (surah < 1 || surah > 114) continue;
      if (ayah < 1 || ayah > quran.getVerseCount(surah)) continue;
      await _recordRead(surah, ayah, key);
    }
  }

  /// Records one distinct ayah as read (manual "قرأت ✓" press).
  ///
  /// Pressing ✓ twice on the same ayah in the same khatma cycle does
  /// NOT double-count: the second press is a no-op and the position
  /// does not advance. When the cycle reaches 6236 distinct ayahs it
  /// completes and a new khatma starts automatically.
  Future<void> markAyahRead({
    required int surah,
    required int ayah,
    String? dateKey,
  }) async {
    // Overlay ✓ presses count too — drain first so the stats the user
    // sees always include them.
    await drainOverlayQueue(dateKey: dateKey);
    await _recordRead(surah, ayah, dateKey ?? _todayKey());
  }

  Future<bool> _recordRead(int surah, int ayah, String dateKey) async {
    final prefs = CacheHelper.prefs;
    final readKey = _readKey(surah, ayah);

    final khatmaRead = prefs.getStringList(_khatmaReadKey) ?? <String>[];
    if (khatmaRead.contains(readKey)) return false;

    final letters = _lettersOf(surah, ayah);

    khatmaRead.add(readKey);
    if (khatmaRead.length >= totalQuranAyahs) {
      // Khatma complete: start a new cycle. The completed count keeps
      // the all-time total correct (completed * 6236 + current).
      await prefs.setInt(
        _khatmaCompletedKey,
        (prefs.getInt(_khatmaCompletedKey) ?? 0) + 1,
      );
      await prefs.setStringList(_khatmaReadKey, <String>[]);
    } else {
      await prefs.setStringList(_khatmaReadKey, khatmaRead);
    }

    final day = _readDay(dateKey);
    day['ayahs'] = (day['ayahs'] as int) + 1;
    day['letters'] = (day['letters'] as int) + letters;
    (day['read'] as List<String>).add(readKey);
    await prefs.setString(_dayStatsKey(dateKey), json.encode(day));

    await prefs.setInt(
      _totalLettersKey,
      (prefs.getInt(_totalLettersKey) ?? 0) + letters,
    );

    // Advance the resume position to the next ayah, so the overlay
    // continues from where the user left off.
    final (nextSurah, nextAyah) = nextAyahAfter(surah, ayah);
    await savePosition(surah: nextSurah, ayah: nextAyah);
    return true;
  }

  int _lettersOf(int surah, int ayah) {
    try {
      return countArabicLetters(quran.getVerse(surah, ayah));
    } catch (_) {
      return 0;
    }
  }

  Map<String, dynamic> _readDay(String dateKey) {
    final prefs = CacheHelper.prefs;
    final raw = prefs.getString(_dayStatsKey(dateKey));
    if (raw != null) {
      try {
        final decoded = json.decode(raw) as Map<String, dynamic>;
        return {
          'ayahs': (decoded['ayahs'] as num?)?.toInt() ?? 0,
          'letters': (decoded['letters'] as num?)?.toInt() ?? 0,
          'read': List<String>.from(decoded['read'] as List? ?? const []),
        };
      } catch (_) {
        // Corrupt day file: fall through to a fresh one.
      }
    }
    return {'ayahs': 0, 'letters': 0, 'read': <String>[]};
  }

  /// Today / week / month / since-start ayah counts, letters and the
  /// khatma progress (X / 6236 + %).
  Future<NekhtemStats> getStats({String? dateKey}) async {
    await drainOverlayQueue(dateKey: dateKey);
    final prefs = CacheHelper.prefs;
    final todayKey = dateKey ?? _todayKey();
    final today = DateTime.parse(todayKey);

    int sumDays(int days) {
      var total = 0;
      for (var i = 0; i < days; i++) {
        final key = _formatKey(today.subtract(Duration(days: i)));
        total += (_readDay(key)['ayahs'] as int);
      }
      return total;
    }

    final khatmaRead = prefs.getStringList(_khatmaReadKey) ?? <String>[];
    final completed = prefs.getInt(_khatmaCompletedKey) ?? 0;
    return NekhtemStats(
      todayAyahs: _readDay(todayKey)['ayahs'] as int,
      weekAyahs: sumDays(7),
      monthAyahs: sumDays(30),
      totalAyahs: completed * totalQuranAyahs + khatmaRead.length,
      todayLetters: _readDay(todayKey)['letters'] as int,
      totalLetters: prefs.getInt(_totalLettersKey) ?? 0,
      khatmaCurrent: khatmaRead.length,
      khatmaTotal: totalQuranAyahs,
      completedKhatmas: completed,
    );
  }

  /// The saved resume position, defaulting to 1:1 (Al-Fatiha, ayah 1).
  Future<(int surah, int ayah)> getCurrentPosition() async {
    final prefs = CacheHelper.prefs;
    final raw = prefs.getString(positionKey);
    if (raw != null) {
      final parts = raw.split('_');
      final surah = int.tryParse(parts.firstOrNull ?? '');
      final ayah = parts.length > 1 ? int.tryParse(parts[1]) : null;
      if (surah != null && ayah != null && surah >= 1 && surah <= 114) {
        if (ayah >= 1 && ayah <= quran.getVerseCount(surah)) {
          return (surah, ayah);
        }
      }
    }
    final ayahNumber = prefs.getInt(ayahNumberKey);
    if (ayahNumber != null && ayahNumber >= 1) {
      return (1, ayahNumber);
    }
    return (1, 1);
  }

  /// Saves the resume position and the display fields the native
  /// overlay reads (`nekhtem_current_ayah_text`,
  /// `nekhtem_current_surah_name`, `nekhtem_current_ayah_number`).
  ///
  /// When tafsir display is on, also writes the ayah's tafsir from the
  /// selected book (`nekhtem_current_tafsir_text` + book display name)
  /// — but only from the built-in book or a DOWNLOADED book; a book
  /// that is not downloaded yields empty text (the overlay then shows
  /// no tafsir line) instead of triggering a network fetch. Switching
  /// books happens in the tafsir sheet; the next savePosition picks
  /// the new book up.
  Future<void> savePosition({required int surah, required int ayah}) async {
    final prefs = CacheHelper.prefs;
    String text = '';
    try {
      text = quran.getVerse(surah, ayah);
    } catch (_) {
      text = '';
    }
    await prefs.setString(positionKey, _readKey(surah, ayah));
    await prefs.setString(ayahTextKey, text);
    await prefs.setString(surahNameKey, quran.getSurahNameArabic(surah));
    await prefs.setInt(ayahNumberKey, ayah);
    await _refreshTafsirPrefs(surah, ayah);
  }

  Future<void> _refreshTafsirPrefs(int surah, int ayah) async {
    final prefs = CacheHelper.prefs;
    try {
      // Tafsir is ALWAYS prepared (Yousef, 2026-12-17): the overlay
      // keeps it hidden and reveals it only when «؟» is pressed.
      final bookId = TafsirHelper.getSelectedBookId();
      final book = TafsirHelper.availableBooks.firstWhere(
        (b) => b.id == bookId,
        orElse: () => TafsirHelper.defaultBooks.first,
      );
      final usable =
          book.isBuiltIn || await TafsirHelper.isBookDownloaded(book.id);
      if (!usable) {
        await prefs.remove(tafsirTextKey);
        await prefs.remove(tafsirBookKey);
        return;
      }
      await TafsirHelper.loadSurahTafsir(book.id, surah);
      final tafsir = TafsirHelper.getVerseTafsir(
        surah,
        ayah,
        bookId: book.id,
      ).trim();
      if (tafsir.isEmpty) {
        await prefs.remove(tafsirTextKey);
        await prefs.remove(tafsirBookKey);
        return;
      }
      await prefs.setString(tafsirTextKey, tafsir);
      await prefs.setString(tafsirBookKey, book.displayName);
    } catch (_) {
      // Tafsir is decoration on the overlay; a failure here must never
      // break saving the position itself.
      await prefs.remove(tafsirTextKey);
      await prefs.remove(tafsirBookKey);
    }
  }

  Future<bool> isOverlayEnabled() async =>
      CacheHelper.prefs.getBool(overlayEnabledKey) ?? false;

  /// Enables/disables the ayah overlay (opt-in, Rule 33).
  ///
  /// Enabling with no resume position saved yet seeds one from
  /// [getCurrentPosition] (defaults to 1:1, Al-Fatiha): the native
  /// overlay skips silently (`no_current_position`) without a
  /// position, so a user who enables the toggle without ever opening
  /// Settings would otherwise never see the overlay.
  /// Enabling with an existing position leaves it untouched, and
  /// disabling never touches the position.
  Future<void> setOverlayEnabled(bool value) async {
    await CacheHelper.prefs.setBool(overlayEnabledKey, value);
    if (value) {
      // Always re-save, not only when the position is missing
      // (2026-12-23): native browsing clears the ayah-text pref and
      // Dart re-derives it — if that never ran, a saved position
      // with empty text made every unlock skip (no_ayah_text).
      final (surah, ayah) = await getCurrentPosition();
      await savePosition(surah: surah, ayah: ayah);
    }
    // Start/stop the native unlock host now (bar service when the bar
    // is on, dedicated unlock service when it is off) instead of
    // waiting for the next process start — enabling the toggle and
    // locking the phone must work on the very next unlock.
    try {
      await const MethodChannel('app.ibad_al_rahmann/native_notifications')
          .invokeMethod<void>('ensureUnlockHost', {
            'reason': value ? 'ayah_enabled' : 'ayah_disabled',
          });
    } catch (_) {
      // Background isolate without the channel: native triggers
      // (process start / boot / midnight) re-evaluate the host.
    }
  }

  /// The overlay time window (Yousef's decision: always-on OR a
  /// user-set window, like original Nekhtem). Minutes of day;
  /// defaults 07:00–23:00, disabled = always-on.
  Future<({bool enabled, int startMin, int endMin})> getOverlayWindow() async {
    final prefs = CacheHelper.prefs;
    return (
      enabled: prefs.getBool(overlayWindowEnabledKey) ?? false,
      startMin: (prefs.getInt(overlayWindowStartMinKey) ?? 7 * 60).clamp(
        0,
        1439,
      ),
      endMin: (prefs.getInt(overlayWindowEndMinKey) ?? 23 * 60).clamp(0, 1439),
    );
  }

  Future<void> setOverlayWindow({
    required bool enabled,
    required int startMin,
    required int endMin,
  }) async {
    final prefs = CacheHelper.prefs;
    await prefs.setBool(overlayWindowEnabledKey, enabled);
    await prefs.setInt(overlayWindowStartMinKey, startMin.clamp(0, 1439));
    await prefs.setInt(overlayWindowEndMinKey, endMin.clamp(0, 1439));
  }
}

/// Snapshot of Nekhtem reading statistics.
class NekhtemStats {
  const NekhtemStats({
    required this.todayAyahs,
    required this.weekAyahs,
    required this.monthAyahs,
    required this.totalAyahs,
    required this.todayLetters,
    required this.totalLetters,
    required this.khatmaCurrent,
    required this.khatmaTotal,
    required this.completedKhatmas,
  });

  /// Ayahs read in the current Fajr-based day.
  final int todayAyahs;

  /// Ayahs read in the last 7 cycle days (including today).
  final int weekAyahs;

  /// Ayahs read in the last 30 cycle days (including today).
  final int monthAyahs;

  /// Distinct ayahs read since the app was first used
  /// (completed khatmas * 6236 + current cycle).
  final int totalAyahs;

  /// Arabic letters read today.
  final int todayLetters;

  /// Arabic letters read since the app was first used.
  final int totalLetters;

  /// Distinct ayahs read in the current khatma cycle.
  final int khatmaCurrent;

  /// Always 6236.
  final int khatmaTotal;

  /// Finished khatma cycles.
  final int completedKhatmas;

  /// Khatma progress as a percentage (0–100).
  double get khatmaPercent =>
      khatmaTotal <= 0 ? 0 : (khatmaCurrent / khatmaTotal) * 100;
}
