import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/services/timing_edit_session.dart';

String read(String path) => File(path).readAsStringSync();

/// Yousef 2026-12-29: adjusting a prayer offset must not lag, the
/// saving state shows after leaving the page, and every
/// notification-timing edit applies from the next upcoming
/// occurrence with old schedules deleted.
void main() {
  group('TimingEditSessionCoordinator', () {
    test('edits inside a session only mark dirty, save once on exit', () {
      final coordinator = TimingEditSessionCoordinator();
      coordinator.begin();
      expect(coordinator.markDirty('prayer_time_offset'), isTrue);
      expect(coordinator.markDirty('pre_adhan_minutes'), isTrue);
      expect(coordinator.hasDirtyEdits, isTrue);
      final reasons = coordinator.finish();
      expect(reasons, {'prayer_time_offset', 'pre_adhan_minutes'});
      // Consumed exactly once: a second finish saves nothing.
      expect(coordinator.finish(), isNull);
    });

    test('no session means the caller schedules immediately', () {
      final coordinator = TimingEditSessionCoordinator();
      expect(coordinator.markDirty('general_alarms'), isFalse);
      expect(coordinator.finish(), isNull);
    });

    test('leaving a nested page saves accumulated dirty reasons', () {
      final coordinator = TimingEditSessionCoordinator();
      coordinator.begin(); // alarms page
      coordinator.markDirty('general_alarms');
      coordinator.begin(); // prayer alarms page
      coordinator.markDirty('prayer_time_offset');
      expect(coordinator.finish(), {'general_alarms', 'prayer_time_offset'});
      // Outer page still open, nothing dirty until a new edit.
      expect(coordinator.isActive, isTrue);
      expect(coordinator.hasDirtyEdits, isFalse);
      expect(coordinator.finish(), isNull);
    });

    test('clean session exit saves nothing', () {
      final coordinator = TimingEditSessionCoordinator();
      coordinator.begin();
      expect(coordinator.finish(), isNull);
    });
  });

  group('timing save wiring', () {
    test('prayer alarms page defers rebuild to exit with saving toast', () {
      final screen = read('lib/screens/prayer_alarms_screen.dart');
      expect(screen, contains('TimingEditSessionMixin'));
      expect(screen, contains('سيُحفظ عند الخروج'));
      expect(screen, contains("reason: 'pre_adhan_minutes'"));
      expect(screen, contains("reason: 'iqama_minutes'"));
      expect(
        screen,
        contains("markTimingEditDirty('prayer_silence_duration')"),
      );

      final mixin = read('lib/core/widgets/timing_edit_session_mixin.dart');
      expect(mixin, contains('finishTimingEditSession'));
      expect(mixin, contains('TimingSaveToast.runOnOverlay'));
      expect(mixin, contains('saveTimingEditsNow'));

      final toast = read('lib/core/widgets/timing_save_toast.dart');
      expect(toast, contains('جاري حفظ الاختيارات وتحديث التنبيهات'));
      expect(toast, contains('تم حفظ الاختيارات وتحديث التنبيهات'));
    });

    test('offset adjustment is memory-only inside the session', () {
      final service = read('lib/services/prayer_service.dart');
      final saveAdjustment = service.substring(
        service.indexOf('Future<void> saveAdjustment'),
        service.indexOf('Future<void> saveRamadanIshaDelay'),
      );
      expect(
        saveAdjustment,
        contains("markTimingEditDirty('prayer_time_offset')"),
      );
      // No prefs write / listener storm before the session check.
      expect(
        saveAdjustment.indexOf('markTimingEditDirty'),
        lessThan(saveAdjustment.indexOf('notifyListeners')),
      );
      expect(service, contains('forceTimingSave: true'));
      expect(service, contains('timing_save_finished'));
    });

    test('debounced timing edits become one forced rebuild', () {
      final service = read('lib/services/prayer_service.dart');
      final debounced = service.substring(
        service.indexOf('Future<void> scheduleNotificationsDebounced'),
        service.indexOf('Future<void> saveAdjustment'),
      );
      expect(debounced, contains('markTimingEditDirty(reason)'));
      expect(debounced, contains('saveTimingEditsNow'));
      expect(debounced, isNot(contains('scheduleNotifications(')));
    });

    test('force generation persists until native rebuild completes', () {
      final dart = read('lib/services/notification_service.dart');
      expect(dart, contains('native_force_rebuild_generation_v1'));
      expect(dart, contains('native_timing_rebuild_deferred'));

      const base = 'android/app/src/main/kotlin/app/ibad_al_rahmann';
      final flusher = read('$base/PendingNativeWorkFlusher.kt');
      expect(flusher, contains('FORCE_REBUILD_GENERATION_KEY'));
      expect(flusher, contains('force = forceGeneration != 0L'));
      expect(flusher, contains('waitForCompletion = true'));
      expect(flusher, contains('"user_timing_save"'));

      final scheduler = read('$base/NativePrayerScheduler.kt');
      expect(scheduler, contains('forceGenerations'));
      expect(
        scheduler,
        contains('editor.remove(FORCE_REBUILD_GENERATION_KEY)'),
      );
    });

    test('native rebuild and sweep run on a background thread', () {
      const base = 'android/app/src/main/kotlin/app/ibad_al_rahmann';
      final scheduler = read('$base/NativePrayerScheduler.kt');
      expect(scheduler, contains('HandlerThread("ibad-native-scheduling")'));
      expect(
        scheduler,
        contains('schedulingHandler.postDelayed(retry, delay)'),
      );
      expect(scheduler, isNot(contains('Handler(Looper.getMainLooper())')));
      expect(scheduler, contains('postAtFrontOfQueue'));
      expect(scheduler, contains('stale_tomorrow_adhan_sweep'));
      // No future candidate => old identity cancelled, never left.
      expect(scheduler, contains('stale_prayer_alarm_cancelled'));
      expect(scheduler, contains('no_future_candidate'));
    });

    test('all timing siblings route through the forced save', () {
      final expectations = <String, String>{
        'lib/screens/alarms_screen.dart': "reason: 'general_alarms'",
        'lib/screens/ramadan_screen.dart': "reason: 'ramadan_alarms'",
        'lib/features/qadaa/ui/qadaa_settings_screen.dart':
            "reason: 'qadaa_reminders'",
        'lib/screens/muslim_azkar_screen.dart': "'azkar_alerts'",
        'lib/screens/more_screen.dart': "'salawat_and_quiet_hours'",
        'lib/screens/hijri_confirmation_screen.dart':
            "reason: 'hijri_manual_adjustment'",
        'lib/screens/widgets/prayer_silence_settings_widgets.dart':
            "reason: 'taraweeh_silence'",
      };
      expectations.forEach((path, needle) {
        expect(read(path), contains(needle), reason: path);
      });

      expect(
        read('lib/features/qadaa/ui/qadaa_settings_screen.dart'),
        contains("reason: 'qadaa_zakat_date'"),
      );
      // Wird per-prayer offsets must reach both schedulers.
      expect(
        read('lib/services/notification_service.dart'),
        contains('notificationOffsetMinutesMap?[name]'),
      );
      expect(
        read('lib/services/notification_service.dart'),
        contains('stale_pending_batch_alarms_cancelled'),
      );

      const base = 'android/app/src/main/kotlin/app/ibad_al_rahmann';
      expect(
        read('$base/NativeAzkarScheduler.kt'),
        contains('notificationOffsetMinutesMap'),
      );
      final channel = read('$base/BackgroundMethodChannelPlugin.kt');
      expect(channel, contains('pre_adhan_reminder_minutes_edit'));
      expect(channel, contains('force = true'));
    });
  });
}
