import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';

class PrayerNotificationServiceHelper {
  static const MethodChannel _channel = MethodChannel(
    'app.ibad_al_rahmann/native_notifications',
  );

  static bool _hasLoggedError = false;

  /// Background isolates have no native_notifications channel.
  /// Instead of logging MissingPluginException as a failure, persist
  /// a sync request + nonce: MainApplication's prefs watcher runs
  /// PendingNativeWorkFlusher, which SYNCs (or stops) the bar
  /// natively. The bar service recalculates from native prayer data,
  /// so no payload needs to cross.
  static Future<void> _deferToNativeFlusher(String action) async {
    try {
      await CacheHelper.prefs.setBool(
        'persistent_bar_native_sync_requested_v1',
        true,
      );
      await CacheHelper.prefs.setInt(
        'native_work_nonce_v1',
        DateTime.now().millisecondsSinceEpoch,
      );
      AppLogger.logEvent('PersistentBar', 'persistent_bar_update_deferred', {
        'action': action,
        'reason': 'missing_plugin_background_isolate',
        'deferred_to': 'native_flusher',
      });
    } catch (e, stack) {
      AppLogger.logFailure(
        'PersistentBar',
        'persistent_bar_defer_failed',
        e,
        stack,
        {'action': action},
      );
    }
  }

  /// Toggle only the persistent bar; never rebuild the alarm schedule.
  /// Unlike best-effort background refreshes, settings must surface failures
  /// and must not leave the switch waiting forever for a platform response.
  static Future<void> setEnabled(bool enabled) async {
    final saved = await CacheHelper.prefs.setBool(
      'persistent_notification_enabled',
      enabled,
    );
    if (!saved) {
      AppLogger.logEvent('PersistentBar', 'persistent_bar_toggle_failed', {
        'enabled': enabled,
        'reason': 'preference_save_failed',
      });
      throw StateError('Could not save persistent notification preference');
    }
    // WidgetUpdateHelper also reads this flag. Sync it before the command so
    // a widget refresh cannot resurrect a disabled bar.
    await HomeWidget.saveWidgetData<bool>(
      'persistent_notification_enabled',
      enabled,
    );
    try {
      await _channel
          .invokeMethod<void>(
            enabled ? 'updatePrayerNotification' : 'stopPrayerNotification',
          )
          .timeout(const Duration(seconds: 10));
      AppLogger.logEvent('PersistentBar', 'persistent_bar_toggled', {
        'enabled': enabled,
      });
    } catch (e, stack) {
      AppLogger.logFailure(
        'PersistentBar',
        'persistent_bar_toggle_failed',
        e,
        stack,
        {'enabled': enabled},
      );
      rethrow;
    }
    // The unlock receiver's host follows the bar: turning the bar off
    // must hand hosting to the dedicated unlock service (and vice
    // versa) immediately, or ayah-on-unlock dies with the bar.
    try {
      await _channel.invokeMethod<void>('ensureUnlockHost', {
        'reason': enabled ? 'bar_enabled' : 'bar_disabled',
      });
    } catch (e, stack) {
      AppLogger.logFailure(
        'PersistentBar',
        'unlock_host_ensure_failed',
        e,
        stack,
        {'reason': enabled ? 'bar_enabled' : 'bar_disabled'},
      );
    }
  }

  /// Start or update the persistent prayer notification
  static Future<void> updateNotification({
    required String fajr,
    required String dhuhr,
    required String asr,
    required String maghrib,
    required String isha,
    required String nextName,
    required String countdown,
    required String hijri,
    required int prayerIndex,
    int? nextPrayerEpoch,
    bool isCountUp = false,
  }) async {
    try {
      await _channel.invokeMethod('updatePrayerNotification', {
        'fajr': fajr,
        'dhuhr': dhuhr,
        'asr': asr,
        'maghrib': maghrib,
        'isha': isha,
        'nextName': nextName,
        'countdown': countdown,
        'hijri': hijri,
        'prayerIndex': prayerIndex,
        'nextPrayerEpoch': nextPrayerEpoch ?? 0,
        'isCountUp': isCountUp,
      });
      if (_hasLoggedError) {
        AppLogger.logEvent('PersistentBar', 'persistent_bar_update_recovered');
      }
      _hasLoggedError = false; // Reset on success
    } on MissingPluginException {
      await _deferToNativeFlusher('update');
    } catch (e, stack) {
      if (!_hasLoggedError) {
        AppLogger.logFailure(
          'PersistentBar',
          'persistent_bar_update_failed',
          e,
          stack,
        );
        _hasLoggedError = true;
      }
    }
  }

  /// Stop the persistent prayer notification
  static Future<void> stopNotification() async {
    try {
      await _channel.invokeMethod('stopPrayerNotification');
      AppLogger.logEvent('PersistentBar', 'persistent_bar_stop_requested');
      _hasLoggedError = false;
    } on MissingPluginException {
      // Disabled preference is already saved; native SYNC stops the bar.
      await _deferToNativeFlusher('stop');
    } catch (e, stack) {
      if (!_hasLoggedError) {
        AppLogger.logFailure(
          'PersistentBar',
          'persistent_bar_stop_failed',
          e,
          stack,
        );
        _hasLoggedError = true;
      }
    }
  }
}
