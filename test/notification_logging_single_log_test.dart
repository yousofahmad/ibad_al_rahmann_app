import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String read(String path) => File(path).readAsStringSync();

void main() {
  test('one main log: native writes ibad_app_log.txt, legacy merged', () {
    final native = read(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/NativeLogger.kt',
    );
    expect(native, contains('ibad_app_log.txt'));
    expect(native, contains('mergeLegacyLogOnce'));
    expect(native, contains('app_flutter'));
    final logger = read('lib/services/app_logger.dart');
    expect(logger, isNot(contains('nativeLogContent')));
    expect(logger, isNot(contains('Native/Kotlin Logs')));
    final more = read('lib/screens/more_screen.dart');
    expect(more, isNot(contains('native_prayer_log')));
    expect(more, isNot(contains('سجل الإشعارات')));
    expect(more, contains('سجل التطبيق'));
  });

  test('every notification scheduling/firing is logged with type', () {
    final main = read(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/MainActivity.kt',
    );
    expect(main, contains('"alarm_scheduled"'));
    expect(main, contains('"type" to NotificationLogPolicy.typeFor'));
    expect(main, contains('"nextEpoch"'));
    final service = read(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/PrayerNotificationService.kt',
    );
    expect(service, contains('Notification fired: type='));
    expect(service, contains('silentReason='));
    expect(service, contains('last_notification_sent_ms'));
    final receiver = read(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/AlarmReceiver.kt',
    );
    expect(receiver, contains('Notification skipped: type='));
  });

  test('seasonal horizon is a full week for fasting/occasions', () {
    final service = read('lib/services/notification_service.dart');
    expect(service, contains('for (int i = 0; i < 7; i++)'));
    expect(service, contains("'next': nextAt"));
  });
}
