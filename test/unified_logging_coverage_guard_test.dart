import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String read(String path) => File(path).readAsStringSync();

Iterable<File> filesUnder(String path, String suffix) => Directory(path)
    .listSync(recursive: true)
    .whereType<File>()
    .where((file) => file.path.endsWith(suffix));

void main() {
  const kotlinRoot = 'android/app/src/main/kotlin/app/ibad_al_rahmann';

  test('native failures never bypass the unified log', () {
    for (final file in filesUnder(kotlinRoot, '.kt')) {
      final source = file.readAsStringSync();
      expect(
        source,
        isNot(contains('printStackTrace')),
        reason: '${file.path} must use NativeLogger.logFailure',
      );
      if (!file.path.endsWith('NativeLogger.kt')) {
        expect(
          RegExp(r'\bLog\.[a-z]\(').hasMatch(source),
          isFalse,
          reason: '${file.path} must not be Logcat-only',
        );
      }
    }
  });

  test('schedule cancel replace and post outcomes are truthful', () {
    final mainActivity = read('$kotlinRoot/MainActivity.kt');
    expect(mainActivity, contains('): String {'));
    expect(mainActivity, contains('"dropped_past"'));
    expect(mainActivity, contains('"scheduled_inexact"'));
    expect(mainActivity, contains('alarm_schedule_skipped'));
    expect(mainActivity, contains('alarm_time_adjusted'));

    final plugin = read('$kotlinRoot/BackgroundMethodChannelPlugin.kt');
    for (final event in [
      'alarm_schedule_result',
      'alarms_schedule_result',
      'alarm_cancel_skipped',
      'alarms_cancel_skipped',
      'test_adhan_scheduled',
      'test_adhan_schedule_failed',
      'persistent_bar_update_requested',
      'persistent_bar_stop_skipped',
    ]) {
      expect(plugin, contains(event), reason: event);
    }
    expect(plugin, contains('putExtra("alarm_id", 99999)'));

    final prayerScheduler = read('$kotlinRoot/NativePrayerScheduler.kt');
    expect(prayerScheduler, contains('if (safeSchedule('));
    expect(prayerScheduler, contains('alarm_schedule_skipped'));
    expect(prayerScheduler, contains('schedule_today_completed'));

    final flusher = read('$kotlinRoot/PendingNativeWorkFlusher.kt');
    expect(
      flusher,
      contains('val outcome = MainActivity.scheduleAlarmInternal'),
    );
    expect(flusher, contains('outcome == "dropped_past"'));

    final service = read('$kotlinRoot/PrayerNotificationService.kt');
    expect(service, contains('notification_post_failed'));
    expect(service, contains('notification_replaced'));
    expect(service, contains('notification_group_summary_post_failed'));
    expect(
      service.indexOf('notificationManager.notify(alarmId'),
      lessThan(service.indexOf('alarm_\${alarmId}_last_sent_ms')),
      reason: 'last-sent marker must be written only after notify succeeds',
    );

    final hijri = read('$kotlinRoot/HijriSyncWorker.kt');
    expect(hijri, contains('hijri_correction_notification_not_marked'));
    expect(hijri, contains('post_notifications_permission_denied'));
    expect(
      hijri.indexOf('val posted = showSystemNotification'),
      lessThan(hijri.indexOf('putString(preferenceKey, correctionKey)')),
    );
  });

  test('direct boot queue and receiver outcomes reach the shared log', () {
    final directBoot = read('$kotlinRoot/DirectBootFajr.kt');
    expect(directBoot, contains('queuePendingLog'));
    expect(directBoot, contains('flushPendingLog'));
    expect(read('$kotlinRoot/MainApplication.kt'), contains('flushPendingLog'));
    expect(read('$kotlinRoot/AlarmReceiver.kt'), contains('flushPendingLog'));
    expect(
      read('$kotlinRoot/AlarmReceiver.kt'),
      contains('alarm_receiver_fired'),
    );
    expect(read('$kotlinRoot/AlarmReceiver.kt'), contains('missing_alarm_id'));
    expect(
      read('$kotlinRoot/HijriSyncReceiver.kt'),
      contains('hijri_receiver_fired'),
    );
  });

  test('queue silence overlays and widgets log decisions', () {
    final queue = read('$kotlinRoot/NotificationQueueManager.kt');
    for (final event in [
      'notification_queue_deduped',
      'notification_queue_evicted',
      'notification_queue_cleared',
      'notification_queue_start_failed',
      'notification_queue_visual_start_failed',
    ]) {
      expect(queue, contains(event), reason: event);
    }
    expect(queue, contains('isAudioPlaying = false'));

    final silence = read('$kotlinRoot/PrayerSilenceScheduler.kt');
    expect(silence, contains('silence_reconcile_skipped'));
    expect(silence, contains('silence_boundary_cancelled'));
    expect(silence, contains('failed=\$failedBoundaries'));
    expect(silence, contains('truncated=\$truncatedBoundaries'));

    expect(
      read('$kotlinRoot/PrayerFocusOverlay.kt'),
      contains('salati_dismissed'),
    );
    expect(
      read('$kotlinRoot/PrayerFocusOverlay.kt'),
      contains('salati_snooze_cancelled'),
    );
    expect(read('$kotlinRoot/NekhtemOverlay.kt'), contains('ayah_dismissed'));
    expect(
      read('$kotlinRoot/NekhtemOverlay.kt'),
      contains('ayah_reraise_skipped'),
    );
    expect(
      read('$kotlinRoot/OverlayCoordinator.kt'),
      contains('overlay_coordinator_transition'),
    );
    expect(
      read('$kotlinRoot/PrayerWidgetLargeProvider.kt'),
      contains('widget_update'),
    );
    expect(
      read('$kotlinRoot/PrayerWidgetWideProvider.kt'),
      contains('widget_update'),
    );
  });

  test('Dart logger flush dedupe and failure health are reportable', () {
    final logger = read('lib/services/app_logger.dart');
    expect(logger, contains('flushAndWait'));
    expect(logger, contains('_flushSuppressedRepeatSummary'));
    expect(logger, contains('dartWriteFailures='));
    expect(logger, contains('loggerInitFailure='));
    expect(logger, contains('nativeLinesInSharedLog='));
    expect(logger, contains('if (!_initialized || _logFile == null)'));

    final nativeLogger = read('$kotlinRoot/NativeLogger.kt');
    expect(nativeLogger, contains('nativeLoggerWriteFailures'));
    expect(nativeLogger, contains('recordHealthFailure'));
  });

  test('FCM permissions bar and widget Dart paths log outcomes', () {
    final fcm = read('lib/services/fcm_service.dart');
    for (final event in [
      'background_message_received',
      'background_message_failed',
      'message_opened',
      'message_skipped',
      'announcements_toggle_skipped',
      'announcements_pref_read_failed',
    ]) {
      expect(fcm, contains(event), reason: event);
    }
    expect(fcm, contains('await AppLogger.flushAndWait()'));

    final notifications = read('lib/services/notification_service.dart');
    for (final event in [
      'immediate_notification_scheduled',
      'immediate_notification_failed',
      'battery_optimization_check_failed',
      'battery_permission_dialog_result',
      'pending_cancels_persisted',
      'native_rebuild_apply_succeeded',
      'cancel_all_completed',
      'khatma_notifications_cancelled',
      'audio_source_fallback',
    ]) {
      expect(notifications, contains(event), reason: event);
    }
    expect(
      notifications,
      isNot(contains("'title': title,\n          'next':")),
    );

    final runner = read('lib/services/notification_schedule_runner.dart');
    expect(runner, contains('notification_rebuild_coalesced'));
    expect(runner, contains('notification_rebuild_failed'));

    final bar = read('lib/services/prayer_notification_platform_channel.dart');
    expect(bar, contains('persistent_bar_toggle_failed'));
    expect(bar, contains('unlock_host_ensure_failed'));
    expect(bar, contains('persistent_bar_update_failed'));

    final widgets = read('lib/services/home_widget_service.dart');
    expect(widgets, contains('interactive_callback_received'));
    expect(widgets, contains('widget_update_failed'));
    expect(widgets, contains('widget_data_save_failed'));
  });

  test('permission request sites record their result', () {
    for (final path in [
      'lib/screens/alarms_screen.dart',
      'lib/screens/onboarding_screen.dart',
      'lib/screens/prayer_alarms_screen.dart',
      'lib/screens/settings_screen.dart',
      'lib/features/qiblah/qiblah_compass.dart',
    ]) {
      expect(read(path), contains('permission_request_result'), reason: path);
    }
  });

  test('second-pass headline gaps stay logged', () {
    // A posted notification must not claim success while the user has
    // notifications disabled for the app.
    final prayerService = read('$kotlinRoot/PrayerNotificationService.kt');
    expect(prayerService, contains('areNotificationsEnabled'));
    expect(prayerService, contains('notification_suppressed'));
    expect(prayerService, contains('notifications_disabled'));
    final hijriWorker = read('$kotlinRoot/HijriSyncWorker.kt');
    expect(hijriWorker, contains('areNotificationsEnabled'));
    expect(hijriWorker, contains('notifications_disabled'));

    // Terminal receiver returns carry a reason.
    final receiver = read('$kotlinRoot/AlarmReceiver.kt');
    for (final event in [
      'pre_adhan_overlay_alarm',
      'feature_disabled',
      'minutes_zero',
      'sound_none_or_null',
      'empty_title_or_body',
    ]) {
      expect(receiver, contains(event), reason: event);
    }
    expect(
      read('$kotlinRoot/NativeAzkarScheduler.kt'),
      contains('azkar_time_parse_failed'),
    );

    // Backup sections and Drive outcomes are never debugPrint-only, and
    // a partial restore says so.
    final backup = read('lib/services/backup_service.dart');
    for (final event in [
      'backup_section_failed',
      'backup_export_finished',
      'import_picker_failed',
      'apply_rejected',
      'apply_section_failed',
      'partial_failure',
      'drive_link_auth_failed',
      'sign_out_failed',
      'verify_finished',
      'smart_sync_finished',
    ]) {
      expect(backup, contains(event), reason: event);
    }
    expect(backup, isNot(contains("debugPrint('Backup bookmarks error")));
    expect(backup, isNot(contains("debugPrint('Restore: ❌ mistake error")));

    // One background-init failure cannot abort Drive/FCM/notification init.
    final main = read('lib/main.dart');
    expect(main, contains('_bgStep'));
    expect(main, contains('step_failed'));
    expect(main, contains('catalog_warm_failed'));

    // Catalog, Hijri state, muezzin and video creator surfaces log.
    expect(
      read('lib/core/helpers/remote_catalog_cache.dart'),
      contains('catalog_refresh_failed'),
    );
    final hijri = read('lib/services/egyptian_hijri_sync.dart');
    expect(hijri, contains('persisted_state_rejected'));
    expect(hijri, contains('cached_dar_rejected'));
    expect(hijri, contains('confirmation_saved'));
    final muezzin = read('lib/screens/muezzin_selection_screen.dart');
    expect(muezzin, contains('download_failed'));
    expect(muezzin, contains('preview_failed'));
    final creator = read(
      'lib/features/quran_video/ui/quran_video_creator_screen.dart',
    );
    expect(creator, contains('export_save_finished'));
    expect(creator, contains('permission_denied'));
    expect(creator, contains('background_pick_failed'));

    // Permission checks include full-screen intent and a failed battery
    // check never persists "dialog seen".
    final permissions = read('lib/screens/permissions_screen.dart');
    expect(permissions, contains('fullScreenIntent'));
    expect(permissions, contains('permission_check_failed'));
    expect(permissions, contains('permission_settings_opened'));
    final notifications = read('lib/services/notification_service.dart');
    expect(notifications, contains('_batteryOptimizationIgnoredOrNull'));
    expect(notifications, contains("'reason': 'check_failed'"));
  });
}
