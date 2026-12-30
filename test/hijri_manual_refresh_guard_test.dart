import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('manual Hijri refresh waits longer, retries, logs exact problem', () {
    final sources =
        File('lib/services/egyptian_hijri_sources.dart').readAsStringSync();
    final sync = File('lib/services/egyptian_hijri_sync.dart').readAsStringSync();
    final widget =
        File('lib/widgets/egyptian_hijri_sync_status.dart').readAsStringSync();
    expect(sources, contains('bool patient'));
    expect(sources, contains('dar_attempt_failed'));
    expect(sources, contains('survey_month_retry'));
    expect(sources, contains("'error': error.toString()"));
    // Existing log lines are never removed, only added to.
    expect(sources, contains('network_attempt_started'));
    expect(sources, contains('network_attempt_finished'));
    expect(sources, contains('network_attempt_failed'));
    expect(sync, contains('source_fetch_failed'));
    expect(sync, contains("'errors': errors"));
    expect(widget, contains('patient: true'));
    expect(widget, contains('manual_refresh_attempt'));
  });

  test('critical Hijri schedule: app-start ESA, hourly retry, month-end, boot', () {
    final sync = File('lib/services/egyptian_hijri_sync.dart').readAsStringSync();
    final runner =
        File('lib/services/egyptian_hijri_sync_runner.dart').readAsStringSync();
    final main = File('lib/main.dart').readAsStringSync();
    final scheduler = File(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/HijriSyncScheduler.kt',
    ).readAsStringSync();
    final worker = File(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/HijriSyncWorker.kt',
    ).readAsStringSync();
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    // App start loads a missing/stale ESA table immediately.
    expect(sync, contains("trigger == 'app_start'"));
    expect(sync, contains('app_start_missing_or_stale_table'));
    expect(
      main.indexOf('EgyptianHijriSyncRunner.instance.start()'),
      lessThan(main.indexOf("warm('reciters'")),
    );
    // Unchanged Dar value is stale; hourly retry until it updates.
    expect(sync, contains('dar_unchanged_not_updated'));
    expect(runner, contains('egyptianHijriHourlyRetryCallback'));
    expect(runner, contains('armHourlyRetry'));
    expect(worker, contains('DAR_UNCHANGED_NOT_UPDATED'));
    expect(scheduler, contains('enqueueHourlyRetry'));
    expect(worker, contains('55L * 60L * 1000L'));
    // Month-end failure warns the user (Dart + native, shared gate).
    expect(sync, contains('hijri_month_end_notice_due'));
    expect(runner, contains('hijri_month_end_notice_posted'));
    expect(worker, contains('maybeNotifyMonthEndFailure'));
    expect(sync, contains('local_hijri_month_end_notice_day'));
    expect(worker, contains('local_hijri_month_end_notice_day'));
    // Boot / phone-off catch-up.
    expect(manifest, contains('HijriSyncReceiver'));
    expect(manifest, contains('android.intent.action.BOOT_COMPLETED'));
    expect(scheduler, contains('hijri_boot_catchup'));
  });
}
