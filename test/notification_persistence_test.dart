import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String read(String path) => File(path).readAsStringSync();

void main() {
  final service = read(
    'android/app/src/main/kotlin/app/ibad_al_rahmann/PrayerNotificationService.kt',
  );
  final receiver = read(
    'android/app/src/main/kotlin/app/ibad_al_rahmann/NotificationDismissReceiver.kt',
  );

  test('fired notification is not cancelled before re-posting', () {
    // cancel() can fire the delete intent, whose receiver then cancels
    // the freshly posted notification (appeared, sounded, vanished).
    expect(service, isNot(contains('notificationManager.cancel(alarmId)')));
    expect(service, contains('notificationManager.notify(alarmId'));
    expect(service, isNot(contains('setTimeoutAfter')));
  });

  test('foreground switch detaches the fired alarm notification', () {
    expect(service, contains('foregroundNotificationId'));
    expect(service, contains('STOP_FOREGROUND_DETACH'));
    expect(service, contains('reason=foreground_detach_before_switch'));
    expect(service, contains('reason=persistent_stop_detach'));
  });

  test('group summary cannot dismiss its children', () {
    final summary = service.substring(service.indexOf('val groupSummary'));
    expect(summary, contains('.setOngoing(true)'));
    expect(summary, contains('.setAutoCancel(false)'));
  });

  test('posting and cancelling are logged with reasons', () {
    expect(service, contains('Notification posted: alarmId='));
    expect(service, contains('reason=limit_guard'));
    expect(receiver, contains('reason=dismiss_receiver'));
    expect(receiver, contains('reason=group_empty'));
  });
}
