/// SharedPreferences keys for the persisted tasbih counter (Raddid #2).
///
/// The Android home widget reads/writes the SAME values natively, so these
/// key names MUST stay in sync with `WidgetTasbihHelper.kt` — the native
/// side reads them with the "flutter." prefix the shared_preferences
/// plugin adds (e.g. Dart key `tasbeeh_counter` == native key
/// `flutter.tasbeeh_counter`). [tasbeeh_keys_test.dart] guards this.
class TasbihKeys {
  /// Current count (int).
  static const String counter = 'tasbeeh_counter';

  /// Count target in target mode, e.g. 33 / 99 / 1000 (int).
  static const String target = 'tasbeeh_target';

  /// true = target mode (count stops at [target]), false = open mode (bool).
  static const String targetMode = 'tasbeeh_target_mode';

  /// The dhikr text the user typed in the tasbih screen (String).
  static const String zekr = 'tasbeeh_zekr';
}
