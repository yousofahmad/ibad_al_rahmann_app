import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String read(String path) => File(path).readAsStringSync();
const kt = 'android/app/src/main/kotlin/app/ibad_al_rahmann';

void main() {
  group('Kotlin unresolved-reference regressions', () {
    test('getSafeDouble is an object member usable by every caller', () {
      final manager = read('$kt/NativePrayerManager.kt');
      expect(manager, contains('import android.content.SharedPreferences'));
      expect(
        manager,
        contains(
          'private fun getSafeDouble(\n'
          '        prefs: SharedPreferences,',
        ),
      );
      expect(
        manager,
        contains('getSafeDouble(prefs, "flutter.latitude", 0.0)'),
      );
      expect(
        manager,
        contains('getSafeDouble(prefs, "flutter.longitude", 0.0)'),
      );
    });

    test('notification cleanup policy test is declared once', () {
      expect(
        File(
          'android/app/src/test/java/app/ibad_al_rahmann/'
          'NotificationGroupCleanupPolicyTest.kt',
        ).existsSync(),
        isFalse,
      );
      final testFile = read(
        'android/app/src/test/kotlin/app/ibad_al_rahmann/'
        'NotificationGroupCleanupPolicyTest.kt',
      );
      expect(testFile, contains('dismissedNotificationIds = setOf(101)'));
      expect(testFile, isNot(contains('dismissedNotificationId = 101')));
    });
  });
}
