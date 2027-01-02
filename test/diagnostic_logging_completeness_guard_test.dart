import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/services/notification_log_policy.dart';

String read(String path) => File(path).readAsStringSync();

void main() {
  test('Dart notification policy names every recurring type', () {
    final expected = <int, String>{
      100: 'adhan_Fajr',
      3004: 'pre_adhan_Isha',
      5000: 'iqama_Fajr',
      1: 'azkar_morning',
      3: 'azkar_evening',
      10000: 'custom_reminder',
      400: 'ramadan_iftar_suhoor_arafah',
      2100: 'occasion_eid',
      2407: 'fasting_monday_thursday',
      2700: 'qadaa',
      700000: 'fcm_announcement',
      724618: 'travel_location_refresh',
      777: 'persistent_bar',
      778: 'unlock_ayah_host',
      888: 'drive_sync',
      888003: 'drive_sync_result',
      888001: 'quran_video_export',
      888002: 'quran_video_export_foreground',
      9995: 'persistent_bar_refresh',
      12000: 'prayer_silence_boundary',
      29131: 'hijri_correction',
      99999: 'test_adhan',
    };
    for (final entry in expected.entries) {
      expect(
        NotificationLogPolicy.typeFor(entry.key, payload: 'home'),
        entry.value,
        reason: 'alarm ${entry.key}',
      );
    }
  });

  test('central fire/post paths carry scheduled time and drift', () {
    final receiver = read(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/AlarmReceiver.kt',
    );
    final service = read(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/PrayerNotificationService.kt',
    );
    for (final source in [receiver, service]) {
      expect(source, contains('"scheduledEpoch"'));
      expect(source, contains('"firedAt"'));
      expect(source, contains('"driftMs"'));
      expect(source, contains('NotificationLogPolicy.typeFor'));
    }
    expect(service, contains('"notification_fired"'));
    expect(service, contains('"foreground_notification_posted"'));
    expect(service, contains('"foreground_notification_replaced"'));
    expect(service, contains('"persistent_bar_refresh"'));
  });

  test('FCM background data messages initialize and can post', () {
    final fcm = read('lib/services/fcm_service.dart');
    final notifications = read('lib/services/notification_service.dart');
    expect(fcm, contains('WidgetsFlutterBinding.ensureInitialized()'));
    expect(fcm, contains('DartPluginRegistrant.ensureInitialized()'));
    expect(fcm, contains('await CacheHelper.init()'));
    expect(fcm, contains('background_notification_delegated_to_system'));
    expect(fcm, contains("'driftMs'"));
    expect(notifications, contains('background_local_notifications'));
    expect(notifications, contains('immediate_notification_counter'));
  });

  test('Drive result has a unique id and truthful schedule state', () {
    final backup = read('lib/services/backup_service.dart');
    expect(backup, contains('id: 888003'));
    expect(backup, isNot(contains('id: 99999')));
    expect(backup, contains("'previousScheduledFor'"));
    expect(backup, contains("'driftMs': driftMs"));
    expect(backup, contains("'outcome': 'skipped'"));
    expect(backup, contains("'cancelled': cancelled"));
  });

  test('video and audio transitions are logged without duplicate progress', () {
    final video = read(
      'lib/features/quran_video/services/quran_video_export_service.dart',
    );
    final nativeVideo = read(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/VideoExportService.kt',
    );
    expect(video, contains("'kind': kind"));
    expect(video, contains('export_fgs_update_skipped'));
    expect(
      video,
      isNot(contains("title: 'جارٍ إنشاء فيديو القرآن',\n        body:")),
    );
    expect(nativeVideo, contains('"video_export_update_skipped"'));
    expect(nativeVideo, contains('"null_intent_restart"'));
    expect(
      read(
        'lib/features/quran_audio/logic/quran_player/quran_player_cubit.dart',
      ),
      contains('media_notification_state'),
    );
    expect(
      read('lib/features/quran/bloc/verse_player/verse_player_cubit.dart'),
      contains('media_notification_state'),
    );
    expect(
      read('lib/core/helpers/background_resource_download_service.dart'),
      contains('download_status_unknown_task'),
    );
  });

  test('diagnostic snapshot is allowlisted and has no PII keys', () {
    final logger = read('lib/services/app_logger.dart');
    final snapshot = read(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/DiagnosticSnapshot.kt',
    );
    expect(logger, contains('diagnosticSnapshotSchema=2'));
    expect(logger, contains('prayerOffsetsMinutes='));
    expect(logger, contains('silencePerPrayer='));
    expect(snapshot, contains('"packageVersionCode"'));
    expect(snapshot, contains('"exactAlarmAccess"'));
    expect(snapshot, contains('"activeNotificationTypes"'));
    for (final forbidden in [
      'last_sync_email',
      'last_lat',
      'last_lng',
      'latitude',
      'longitude',
      'last_city_name',
    ]) {
      expect(logger, isNot(contains("'$forbidden'")), reason: forbidden);
      expect(snapshot, isNot(contains('"$forbidden"')), reason: forbidden);
    }
  });

  test('checklist state transitions leave evidence', () {
    expect(read('lib/widgets/whats_new_dialog.dart'), contains('show_skipped'));
    expect(
      read('lib/features/quran/bloc/quran/quran_cubit.dart'),
      contains('paper_color_changed'),
    );
    expect(
      read('lib/features/quran/bloc/quran/quran_cubit.dart'),
      contains('auto_scroll_state_changed'),
    );
    expect(
      read('lib/screens/splash_screen.dart'),
      contains('check_inputs_ready'),
    );
    expect(read('lib/screens/settings_screen.dart'), contains('load_finished'));
    expect(
      read('lib/features/qiblah/qiblah_compass.dart'),
      contains('sensor_state_changed'),
    );
    expect(
      read(
        'android/app/src/main/kotlin/app/ibad_al_rahmann/PrayerFocusOverlay.kt',
      ),
      contains('"salati_streak_computed"'),
    );
    expect(
      read(
        'android/app/src/main/kotlin/app/ibad_al_rahmann/PrayerSilenceScheduler.kt',
      ),
      contains('"silence_state_transition"'),
    );
  });

  test('Fajr adhan/Salati loss is rescued and stays diagnosable', () {
    final receiver = read(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/AlarmReceiver.kt',
    );
    final nativeLogger = read(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/NativeLogger.kt',
    );
    final dartLogger = read('lib/services/app_logger.dart');
    final snapshot = read(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/DiagnosticSnapshot.kt',
    );
    // 2027-01-02: pre/iqama delivered, adhan + Salati missing.
    expect(receiver, contains('"salati_rescue_at_iqama"'));
    expect(receiver, contains('adhan_gate_never_proceeded'));
    for (final logger in [nativeLogger, dartLogger]) {
      expect(logger, contains('preserved_critical'));
      // Inverted preservation (rule 78): adhan lines survive because
      // they are NOT flood, not because a whitelist names them.
      expect(logger, contains('flood_summary'));
      expect(logger, contains('alarm_replaced'));
    }
    expect(snapshot, contains('"adhan_last_played_0_scheduled_epoch"'));
    expect(snapshot, contains('"flutter.last_postfajr_check_ms"'));
  });

  test('log preservation keeps every important line, flood summarised', () {
    final nativeLogger = read(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/NativeLogger.kt',
    );
    final dartLogger = read('lib/services/app_logger.dart');
    // 2027-01-02: 706 event names — a critical whitelist cannot
    // cover them; preservation is inverted in both layers.
    for (final logger in [nativeLogger, dartLogger]) {
      expect(logger, contains('preserved_critical'));
      expect(logger, contains('log_truncation_summary'));
      expect(logger, contains('flood_summary'));
      expect(logger, contains('preserved_over_budget'));
      expect(logger, contains('silence_boundary_cancelled'));
      expect(logger, isNot(contains('takeLast(200)')));
      expect(logger, isNot(contains('critical.length - 200')));
    }
    // Flood lists identical in Dart and Kotlin.
    Set<String> floodOf(String src, String marker) {
      final start = src.indexOf(marker);
      final dartEnd = src.indexOf('};', start);
      final kotlinEnd = src.indexOf('\n    )', start);
      final end = marker.contains('setOf') ? kotlinEnd : dartEnd;
      return RegExp(
        r'''['"]([a-z_]+)['"]''',
      ).allMatches(src.substring(start, end)).map((m) => m.group(1)!).toSet();
    }

    final dartFlood = floodOf(dartLogger, '_floodEvents = {');
    final kotlinFlood = floodOf(nativeLogger, 'floodEvents = setOf(');
    expect(dartFlood, kotlinFlood);
    expect(dartFlood.length, greaterThan(20));
    // Failures/firings never repeat-suppressed; smartClean keeps
    // every non-flood line.
    expect(dartLogger, contains('_isNeverSuppress'));
    expect(nativeLogger, contains('isNeverSuppress'));
    expect(dartLogger, contains('_flushSuppressedRepeatSummary'));
    expect(nativeLogger, contains('flushSuppressedSummaries'));
  });
}
