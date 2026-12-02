import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';

/// D3 (Rule 11) — the Wird action button reads "اقرأ الورد" before the Wird
/// has ever been opened and "أكمل القراءة" afterwards, EVEN if the reader
/// is still on the first page.
///
/// The state is a persisted per-Wird opened flag, not the saved page:
/// opening a Wird and staying on page 1 must still flip the button. The
/// saved page stays as a fallback (`savedPage > 0`) so Wirds already in
/// progress keep "أكمل القراءة" before the flag is first set.
String wirdOpenedKey(String khatmaId, int wirdIndex) =>
    'wird_opened_${khatmaId}_$wirdIndex';

/// The Khatma details button label for the current Wird.
String wirdButtonLabel({required bool opened, required int savedPage}) {
  if (opened || savedPage > 0) return 'أكمل القراءة';
  return 'اقرأ الورد';
}

/// Records that a Wird has been opened. Called from IsolatedWirdScreen
/// initState so every entry point (details button, wird list, home cards,
/// notification deep links) marks the Wird opened.
Future<void> markWirdOpened(String khatmaId, int wirdIndex) async {
  await CacheHelper.prefs.setBool(wirdOpenedKey(khatmaId, wirdIndex), true);
}

/// Whether this Wird has been opened before.
bool isWirdOpened(String khatmaId, int wirdIndex) =>
    CacheHelper.prefs.getBool(wirdOpenedKey(khatmaId, wirdIndex)) ?? false;

/// Clears the opened flag, e.g. when a Wird is completed and its saved
/// page is reset — a completed Wird is done, not "to continue".
Future<void> clearWirdOpened(String khatmaId, int wirdIndex) async {
  await CacheHelper.prefs.remove(wirdOpenedKey(khatmaId, wirdIndex));
}
