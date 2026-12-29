import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/services/exact_alarm_reschedule.dart';

String read(String path) => File(path).readAsStringSync();

void main() {
  const base = 'android/app/src/main/kotlin/app/ibad_al_rahmann';

  group('truthful armed-state result (behavioral)', () {
    test('inexact iqama alone is not healthy and toast says so', () {
      final result = ExactAlarmCheckResult.fromAnswer({
        'missing': <int>[],
        'inexact': <int>[],
        'iqamaMissing': <int>[],
        'iqamaInexact': <int>[5002],
        'exactAccess': true,
        'rescheduled': true,
      });
      expect(result.healthy, isFalse);
      expect(result.toastIsError, isTrue);
      expect(result.toastMessage, contains('إقامة غير دقيقة'));
      expect(result.toastMessage, isNot(contains('تمت إعادة جدولة')));
    });

    test('permission granted but armed inexact stays degraded', () {
      final result = ExactAlarmCheckResult.fromAnswer({
        'missing': <int>[],
        'inexact': <int>[102],
        'iqamaMissing': <int>[],
        'iqamaInexact': <int>[],
        'exactAccess': true,
        'rescheduled': false,
      });
      expect(result.healthy, isFalse);
      expect(result.toastMessage, contains('أذان غير دقيق'));
    });

    test('success only when adhan and iqama all exact', () {
      final result = ExactAlarmCheckResult.fromAnswer({
        'missing': <int>[],
        'inexact': <int>[],
        'iqamaMissing': <int>[],
        'iqamaInexact': <int>[],
        'exactAccess': true,
        'rescheduled': true,
      });
      expect(result.healthy, isTrue);
      expect(result.toastIsError, isFalse);
      expect(result.toastMessage, contains('بدقة'));
    });

    test('failed check never claims success', () {
      const result = ExactAlarmCheckResult.failed();
      expect(result.healthy, isFalse);
      expect(result.toastIsError, isTrue);
    });
  });

  test(
    'salati watchdog record arms even screen on/unlocked, no wake locked',
    () {
      final overlay = read('$base/PrayerFocusOverlay.kt');
      expect(overlay, contains('watchdog_record_always'));
      expect(overlay, contains('noWakeLocked=true'));
      expect(
        overlay,
        isNot(
          contains(
            'if (isScreenInteractive(context) && !isKeyguardLocked(context)) return 0L',
          ),
        ),
      );
      expect(overlay, contains('1 to 15_000L'));
      expect(overlay, contains('2 to 45_000L'));
      expect(overlay, contains('3 to 2 * 60_000L'));
      expect(overlay, contains('4 to 10 * 60_000L'));
      // Locked: watchdog stays awaiting_unlock, never re-shows.
      expect(overlay, contains('awaiting_unlock'));
      expect(overlay, contains('if (keyguardLocked) {'));
    },
  );

  test('exact grant forces reschedule; inexact truth is armed flags', () {
    final scheduler = read('$base/NativePrayerScheduler.kt');
    expect(scheduler, contains('force: Boolean = false'));
    expect(scheduler, contains('debounce bypassed'));
    // No permission-based early return hiding inexact arms.
    final inexactBody = scheduler.substring(
      scheduler.indexOf('fun inexactAdhanAlarms'),
      scheduler.indexOf('fun iqamaMode'),
    );
    expect(
      inexactBody,
      isNot(contains('exactAccessAvailable(context)) return')),
    );
    expect(inexactBody, contains('alarm_\${id}_exact'));
    final receiver = read('$base/AlarmReceiver.kt');
    expect(receiver, contains('exact_alarm_permission_reschedule_started'));
    expect(receiver, contains('force = true'));
    final plugin = read('$base/BackgroundMethodChannelPlugin.kt');
    expect(plugin, contains('forceReschedulePrayerAlarms'));
    expect(plugin, contains('missing_or_inexact_force_reschedule'));
    final home = read('lib/screens/home_screen.dart');
    expect(home, contains('forceRescheduleAfterExactGrant'));
    expect(home, contains('check.toastMessage'));
    final focus = read('lib/screens/prayer_focus_screen.dart');
    expect(focus, contains('check.toastIsError'));
    expect(
      focus,
      isNot(
        contains(
          "variant: GoldPopupVariant.error,\n    );\n  }\n\n  /// Proposal #10",
        ),
      ),
    );
  });

  test('iqama verify/banner/drift/chain/direct-boot/failure preserved', () {
    final scheduler = read('$base/NativePrayerScheduler.kt');
    expect(scheduler, contains('fun verifyIqamaAlarms'));
    expect(scheduler, contains('fun inexactIqamaAlarms'));
    expect(scheduler, contains('iqama_schedule_failed_recorded'));
    expect(scheduler, contains('iqama_tomorrow_armed_today_failure_preserved'));
    expect(scheduler, contains('missingIqama'));
    final receiver = read('$base/AlarmReceiver.kt');
    expect(receiver, contains('"iqama_alarm_fired"'));
    expect(receiver, contains('iqama_chain_next_completed'));
    expect(receiver, contains('iqama_fired_chain_next'));
    final directBoot = read('$base/DirectBootFajr.kt');
    expect(directBoot, contains('KEY_IQAMA_EPOCH'));
    expect(directBoot, contains('alarmId = 5000'));
    expect(directBoot, contains('kind = "iqama"'));
    final focus = read('lib/screens/prayer_focus_screen.dart');
    expect(focus, contains('_missingIqamaAlarms'));
    expect(focus, contains('_inexactIqamaAlarms'));
    expect(focus, contains('منبّهات الإقامة غير مجدولة'));
  });

  test('queue duplicate same prayer, stuck escape, lowest eviction', () {
    final queue = read('$base/NotificationQueueManager.kt');
    expect(queue, contains('fun isSamePrayerAdhan'));
    expect(queue, contains('same_prayer_adhan_playing'));
    expect(queue, contains('same_prayer_adhan_queued'));
    expect(queue, contains('STUCK_SLOT_ESCAPE_MS: Long = 150_000L'));
    expect(queue, contains('stuck_slot_age_escape_iqama_prealert'));
    expect(queue, contains('fun evictionIndex'));
    expect(queue, contains('queue_bound_lowest_priority_evicted'));
    expect(queue, contains('queue_bound_incoming_lowest_priority_dropped'));
    expect(queue, isNot(contains('val evicted = queue.poll()')));
  });

  test('unlock watchdog uses ExactAlarmScheduler fallback', () {
    final nekhtem = read('$base/NekhtemOverlay.kt');
    expect(
      nekhtem,
      contains(
        'ExactAlarmScheduler.schedule(context, triggerAtMillis, pendingIntent)',
      ),
    );
    expect(nekhtem, isNot(contains('alarmManager.setAlarmClock')));
  });
}
