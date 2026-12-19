import 'package:flutter/services.dart';

import 'app_logger.dart';

class PrayerSilencePlatformChannel {
  static const MethodChannel _channel = MethodChannel(
    'app.ibad_al_rahmann/native_notifications',
  );

  static Future<void> reschedule() async {
    try {
      await _channel.invokeMethod<void>('schedulePrayerSilence');
    } catch (e, stack) {
      AppLogger.logFailure('PrayerSilence', 'reschedule_failed', e, stack);
      rethrow;
    }
  }

  /// policyGranted: Android allows true silent ringer mode.
  /// needsPermission: stream-mute fallback was rejected by the system,
  /// so the permission button must be shown instead of silent failure.
  static Future<({bool policyGranted, bool needsPermission})> status() async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'prayerSilenceStatus',
    );
    final status = (
      policyGranted: result?['policyGranted'] == true,
      needsPermission: result?['needsPermission'] == true,
    );
    AppLogger.logEvent('Permissions', 'permission_check', {
      'permission': 'notificationPolicy',
      'granted': status.policyGranted,
      'needsPermission': status.needsPermission,
    });
    return status;
  }

  /// Opens the system notification-policy access page. Granting it
  /// does not enable Do Not Disturb; it only permits silent ringer.
  static Future<void> openNotificationPolicySettings() async {
    try {
      await _channel.invokeMethod<void>('openNotificationPolicySettings');
      AppLogger.logEvent('Permissions', 'permission_settings_opened', {
        'permission': 'notificationPolicy',
      });
    } catch (e, stack) {
      AppLogger.logFailure(
        'Permissions',
        'permission_settings_open_failed',
        e,
        stack,
        {'permission': 'notificationPolicy'},
      );
      rethrow;
    }
  }
}
