import 'package:flutter/services.dart';

import 'app_logger.dart';

class PrayerSilencePlatformChannel {
  static const MethodChannel _channel = MethodChannel(
    'app.ibad_al_rahmann/native_notifications',
  );

  /// Case 1: end the current managed silence window now. Native
  /// restores the ringer/filter (only if still at the app-set
  /// value) and remembers this window as cancelled, so it is not
  /// re-applied; the next prayer's window still applies.
  /// Returns true when a managed/active window was ended.
  static Future<bool> endSilenceNow() async {
    try {
      final ended = await _channel.invokeMethod<bool>('endSilenceNow') ?? false;
      AppLogger.logEvent('PrayerSilence', 'silence_end_finished', {
        'ended': ended,
        'outcome': ended ? 'ended' : 'no_managed_window',
      });
      return ended;
    } catch (e, stack) {
      AppLogger.logFailure('PrayerSilence', 'end_silence_now_failed', e, stack);
      rethrow;
    }
  }

  static Future<void> reschedule() async {
    try {
      await _channel.invokeMethod<void>('schedulePrayerSilence');
      AppLogger.logEvent('PrayerSilence', 'silence_reschedule_finished', {
        'outcome': 'native_schedule_completed',
      });
    } catch (e, stack) {
      AppLogger.logFailure('PrayerSilence', 'reschedule_failed', e, stack);
      rethrow;
    }
  }

  /// policyGranted: Android allows true silent ringer mode.
  /// needsPermission: stream-mute fallback was rejected by the system,
  /// so the permission button must be shown instead of silent failure.
  static Future<
    ({
      bool policyGranted,
      bool needsPermission,
      bool managedActive,
      int managedUntilMs,
    })
  >
  status() async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'prayerSilenceStatus',
    );
    final status = (
      policyGranted: result?['policyGranted'] == true,
      needsPermission: result?['needsPermission'] == true,
      managedActive: result?['managedActive'] == true,
      managedUntilMs: (result?['managedUntilMs'] as num?)?.toInt() ?? 0,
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
