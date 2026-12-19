import 'package:flutter/services.dart';

class PrayerSilencePlatformChannel {
  static const MethodChannel _channel = MethodChannel(
    'app.ibad_al_rahmann/native_notifications',
  );

  static Future<void> reschedule() async {
    await _channel.invokeMethod<void>('schedulePrayerSilence');
  }

  /// policyGranted: Android allows true silent ringer mode.
  /// needsPermission: stream-mute fallback was rejected by the system,
  /// so the permission button must be shown instead of silent failure.
  static Future<({bool policyGranted, bool needsPermission})> status() async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'prayerSilenceStatus',
    );
    return (
      policyGranted: result?['policyGranted'] == true,
      needsPermission: result?['needsPermission'] == true,
    );
  }

  /// Opens the system notification-policy access page. Granting it
  /// does not enable Do Not Disturb; it only permits silent ringer.
  static Future<void> openNotificationPolicySettings() async {
    await _channel.invokeMethod<void>('openNotificationPolicySettings');
  }
}
