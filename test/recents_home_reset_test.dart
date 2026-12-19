import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/home_navigation_reset.dart';
import 'package:ibad_al_rahmann/services/notification_service.dart';

String read(String path) => File(path).readAsStringSync();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('native reset message broadcasts one Home reset request', () async {
    const channel = MethodChannel('app.ibad_al_rahmann/native_notifications');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await NotificationService.init();
    final before = HomeNavigationReset.requests.value;
    final data = const StandardMethodCodec().encodeMethodCall(
      const MethodCall('resetNavigationToHome'),
    );
    await messenger.handlePlatformMessage(channel.name, data, (_) {});

    expect(HomeNavigationReset.requests.value, before + 1);
  });

  test(
    'Recents removal only marks UI reset and never stops background work',
    () {
      final service = read(
        'android/app/src/main/kotlin/app/ibad_al_rahmann/PrayerNotificationService.kt',
      );
      final start = service.indexOf('override fun onTaskRemoved');
      final end = service.indexOf('override fun onDestroy', start);
      expect(start, isNonNegative);
      expect(end, greaterThan(start));

      final onTaskRemoved = service
          .substring(start, end)
          .split('\n')
          .where((line) => !line.trimLeft().startsWith('//'))
          .join('\n');
      expect(onTaskRemoved, contains('markTaskRemovedForHomeReset'));
      expect(onTaskRemoved, isNot(contains('stopSelf')));
      expect(onTaskRemoved, isNot(contains('stopForeground')));
      expect(onTaskRemoved, isNot(contains('cancel')));
      expect(service, contains('EXTRA_FRESH_LAUNCH_HOME'));
    },
  );

  test(
    'fresh Activity in surviving process resets; normal resume does not',
    () {
      final activity = read(
        'android/app/src/main/kotlin/app/ibad_al_rahmann/MainActivity.kt',
      );
      final policy = read(
        'android/app/src/main/kotlin/app/ibad_al_rahmann/RecentsHomeResetPolicy.kt',
      );

      expect(activity, contains('activityCreatedBeforeInProcess'));
      expect(
        activity,
        contains('hasSavedInstanceState = savedInstanceState != null'),
      );
      expect(activity, contains('consumeTaskRemovedResetPending()'));
      expect(activity, contains('"resetNavigationToHome"'));
      expect(
        policy,
        contains('activityCreatedBeforeInProcess && !hasSavedInstanceState'),
      );
      expect(policy, contains('taskRemovedResetPending'));
      expect(policy, contains('fromNotification || !hasExplicitTarget'));

      final onNewIntentStart = activity.indexOf('override fun onNewIntent');
      final onNewIntentEnd = activity.indexOf(
        'private fun cancelAlarm',
        onNewIntentStart,
      );
      final onNewIntent = activity.substring(onNewIntentStart, onNewIntentEnd);
      expect(onNewIntent, isNot(contains('resetNavigationToHome')));
    },
  );

  test('Dart reset pops to root and Home selects tab zero', () {
    final main = read('lib/main.dart');
    final home = read('lib/screens/home_screen.dart');

    expect(main, contains('HomeNavigationReset.requests.addListener'));
    expect(main, contains('navigator.popUntil((route) => route.isFirst)'));
    expect(
      home,
      contains('HomeNavigationReset.requests.addListener(_resetToHomeTab)'),
    );
    expect(home, contains('_currentIndex = 0;'));
    expect(home, contains("setInt('last_home_tab_index', 0)"));
  });
}
