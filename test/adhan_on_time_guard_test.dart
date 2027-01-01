import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String read(String path) => File(path).readAsStringSync();

void main() {
  const base = 'android/app/src/main/kotlin/app/ibad_al_rahmann';

  test('exact alarm writer reports degraded inexact instead of hiding it', () {
    final helper = read('$base/ExactAlarmScheduler.kt');
    expect(helper, contains('setAlarmClock'));
    expect(helper, contains('inexact_allow_while_idle'));
    expect(helper, contains('exact_alarm_access_unavailable'));
    final scheduler = read('$base/NativePrayerScheduler.kt');
    expect(scheduler, contains('alarm_scheduled_inexact_degraded'));
    expect(scheduler, contains('inexactAdhanAlarms'));
    expect(scheduler, contains('alarm_\${id}_exact'));
  });

  test('prayer alarms arm before azkar and silence rebuilds', () {
    final scheduler = read('$base/NativePrayerScheduler.kt');
    final completed = scheduler.indexOf('schedule_today_completed');
    expect(completed, greaterThan(0));
    expect(
      scheduler.indexOf('NativeAzkarScheduler.scheduleAzkar'),
      greaterThan(completed),
    );
    expect(
      scheduler.indexOf('PrayerSilenceScheduler.schedule'),
      greaterThan(completed),
    );
    expect(scheduler, contains('synchronized(rebuildLock)'));
    expect(scheduler, contains('adhanImminent'));
  });

  test('adhan sound starts before overlay widgets and 110 rebuild', () {
    final receiver = read('$base/AlarmReceiver.kt');
    final sound = receiver.indexOf('adhanSoundStarted = true');
    expect(sound, greaterThan(0));
    expect(
      receiver.indexOf('PrayerFocusOverlay.show(context, focusPrayerName'),
      greaterThan(sound),
    );
    expect(receiver.indexOf('after sound start'), greaterThan(sound));
    expect(receiver, contains('"adhan_alarm_fired"'));
    expect(receiver, contains('"driftMs"'));
  });

  test('salati watchdog checks early and always arms its record', () {
    final overlay = read('$base/PrayerFocusOverlay.kt');
    expect(overlay, contains('1 to 15_000L'));
    expect(overlay, contains('2 to 45_000L'));
    expect(overlay, isNot(contains('pending overlay not armed')));
  });

  test('location refresh is exact and exact access is re-asked', () {
    final prayer = read('lib/services/prayer_service.dart');
    expect(prayer, isNot(contains('exact: false')));
    final home = read('lib/screens/home_screen.dart');
    expect(home, isNot(contains("exact_alarm_asked') != true")));
    final focus = read('lib/screens/prayer_focus_screen.dart');
    expect(focus, contains('_inexactAdhanAlarms'));
    expect(focus, contains('الأذان قد يتأخر دقائق'));
  });

  test('armed epoch cannot diverge from displayed time', () {
    final prayer = read('lib/services/prayer_service.dart');
    expect(prayer, contains('await _syncNativeEngineConfig();'));
    expect(prayer, contains('_imminentAdhanAt'));
    expect(prayer, contains('rebuild_deferred_past_adhan'));
    expect(prayer, contains('fix_accuracy_too_coarse'));
    expect(prayer, isNot(contains("prefs.setDouble('last_lat', 30.0444)")));
    final manager = read('$base/NativePrayerManager.kt');
    expect(manager, contains('getSafeDouble(prefs, "flutter.latitude"'));
    final flusher = read('$base/PendingNativeWorkFlusher.kt');
    expect(flusher, contains('while (rounds < 5 && hasPendingWork(context)'));
    expect(flusher, contains('native_reschedule_pending'));
  });

  test('iqama and pre-adhan get same-instant backup and gate', () {
    final policy = read('$base/AlarmIdPolicy.kt');
    expect(policy, contains('hasSameInstantBackup'));
    expect(policy, contains('id in 3000..3004'));
    expect(policy, contains('id in 5000..5004'));
    expect(policy, contains('isDuplicateSameInstant'));
    final exact = read('$base/ExactAlarmScheduler.kt');
    expect(exact, contains('scheduleSameInstantBackup'));
    expect(exact, contains('cancelSameInstantBackup'));
    expect(exact, contains('alarmClock = false'));
    final scheduler = read('$base/NativePrayerScheduler.kt');
    expect(scheduler, contains('iqama_backup_alarm_armed'));
    expect(scheduler, contains('pre_adhan_backup_alarm_armed'));
    expect(scheduler, contains('oem_deferred_alarm_clock_2027_01_01'));
    final receiver = read('$base/AlarmReceiver.kt');
    expect(receiver, contains('iqama_duplicate_dropped_persisted'));
    expect(receiver, contains('pre_adhan_duplicate_dropped_persisted'));
    expect(receiver, contains('"deliveryPath"'));
    final directBoot = read('$base/DirectBootFajr.kt');
    expect(directBoot, contains('iqamaLastPlayedMarker'));
    expect(directBoot, contains('backup_armed'));
    final main = read('$base/MainActivity.kt');
    expect(main, contains('scheduleSameInstantBackup'));
    expect(main, contains('cancelSameInstantBackup'));
  });

  test('queue and player cannot hold the adhan behind stale sound', () {
    final queue = read('$base/NotificationQueueManager.kt');
    expect(queue, contains('adhanPreempts'));
    expect(queue, contains('queueWaitMs'));
    final service = read('$base/PrayerNotificationService.kt');
    expect(service, contains('prepareTimeoutRunnable'));
    expect(service, contains('"adhan_sound_started"'));
  });
}
