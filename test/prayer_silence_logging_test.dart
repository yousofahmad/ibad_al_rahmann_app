import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guard for Rule 56: every prayer-silence transition logs one structured
/// event line (Yousef confirmed silent worked + restored, but the report
/// showed only scheduled-boundaries lines).
void main() {
  final source = File(
    'android/app/src/main/kotlin/app/ibad_al_rahmann/PrayerSilenceScheduler.kt',
  ).readAsStringSync();

  test('all silent events are logged', () {
    for (final event in [
      'event=silence_start',
      'event=silence_end',
      'event=silence_failed',
      'event=silence_restore_failed',
      'event=silence_skipped',
      'event=silence_manual_change',
      'event=silence_boundary',
      'event=silence_scheduled',
    ]) {
      expect(source, contains(event), reason: event);
    }
  });

  test('start/end lines carry prayer, modes, permission, restore', () {
    for (final field in [
      'prayer=\${activeWindow.prayer}',
      'mode_before=',
      'mode_after=',
      'permission=',
      'restored_original=',
      'MANAGED_PRAYER_KEY',
      'reason=user_already_quiet_manual_unchanged',
      'reason=notification_policy_access_not_granted',
    ]) {
      expect(source, contains(field), reason: field);
    }
  });

  test('skip/failure deduped per window, DND only as opt-in mode', () {
    expect(source, contains('LAST_SKIP_WINDOW_KEY'));
    expect(source, contains('LAST_FAILURE_WINDOW_KEY'));
    // Default stays silent-only (Yousef 2026-12-19); DND alarms-only
    // exists only when the user explicitly picks that mode.
    expect(source, contains('else -> "silent"'));
    expect(source, contains('"dnd_alarms" ->'));
    // Register-before-cancel + window-end respect (self-heal).
    expect(source, contains('ACTIVE_BANK_KEY'));
    expect(source, contains('event=silence_restore_deferred'));
    expect(source, contains('event=silence_stale_managed_restoring'));
  });
}
