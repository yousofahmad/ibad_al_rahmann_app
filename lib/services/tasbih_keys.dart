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

  /// true = target mode (reaching [target] resets to 0 for the next
  /// round), false = open mode (bool).
  static const String targetMode = 'tasbeeh_target_mode';

  /// The dhikr text the user typed in the tasbih screen (String).
  static const String zekr = 'tasbeeh_zekr';

  /// Next count after one tap (Yousef 2026-12-17): in target mode the
  /// tap that reaches [target] resets the count to 0 so the next round
  /// starts immediately — the counter must never sit stuck at the
  /// target while taps do nothing. A legacy saved count already at or
  /// past the target also resets on the next tap. Open mode just
  /// increments. Mirrored natively in `WidgetTasbihHelper.kt`.
  static int nextCount({
    required int current,
    required int target,
    required bool targetMode,
  }) {
    final next = current + 1;
    if (targetMode && target > 0 && next >= target) return 0;
    return next;
  }

  /// Whether one tap from [current] completes a round (reaches the
  /// target and resets) — drives the completion vibration cue.
  static bool completesRound({
    required int current,
    required int target,
    required bool targetMode,
  }) {
    return targetMode && target > 0 && current + 1 >= target;
  }
}
