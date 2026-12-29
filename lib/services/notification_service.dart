// Unified Notification Service
import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';

import 'package:flutter/services.dart';
import 'package:adhan/adhan.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dart:convert';

import 'package:ibad_al_rahmann/features/wird/data/khatma_model.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';
import 'package:path_provider/path_provider.dart';

import 'dart:io';

import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/core/helpers/home_navigation_reset.dart';
import 'package:ibad_al_rahmann/services/nekhtem_overlay_handler.dart';

import 'prayer_service.dart';
import 'notification_schedule_helpers.dart';
import 'notification_log_policy.dart';
import 'notification_schedule_runner.dart';

import 'package:home_widget/home_widget.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';

class NotificationContentService {
  static String getNotificationBody(String prayerName) {
    switch (prayerName) {
      case 'Fajr':
        return "حان الآن موعد صلاة الفجر";
      case 'Sunrise':
        return "حان الآن وقت الشروق";
      case 'Dhuhr':
        return "حان الآن موعد صلاة الظهر";
      case 'Asr':
        return "حان الآن موعد صلاة العصر";
      case 'Maghrib':
        return "حان الآن موعد صلاة المغرب";
      case 'Isha':
        return "حان الآن موعد صلاة العشاء";
      default:
        return "حان الآن موعد الصلاة";
    }
  }
}

class NotificationService {
  static const _platform = MethodChannel(
    'app.ibad_al_rahmann/native_notifications',
  );
  static const _activeAlarmsKey = 'active_alarm_ids';
  // Keep current Kahf IDs separate from NativeAzkarScheduler's legacy cleanup IDs.
  static const _kahfThursdayNightAlarmIdBase = 2850;
  static const _kahfFridayMorningAlarmIdBase = 2860;

  static Future<void> _addActiveAlarmId(int id) async {
    final prefs = await SharedPreferences.getInstance();
    final ids = prefs.getStringList(_activeAlarmsKey) ?? [];
    if (!ids.contains(id.toString())) {
      ids.add(id.toString());
      await prefs.setStringList(_activeAlarmsKey, ids);
    }
  }

  static Future<void> _removeActiveAlarmIds(List<int> idsToRemove) async {
    final prefs = await SharedPreferences.getInstance();
    final ids = prefs.getStringList(_activeAlarmsKey) ?? [];
    final originalLength = ids.length;
    ids.removeWhere((id) => idsToRemove.contains(int.tryParse(id) ?? -1));
    if (ids.length != originalLength) {
      await prefs.setStringList(_activeAlarmsKey, ids);
    }
  }

  static final ValueNotifier<String?> onNotificationTap =
      ValueNotifier<String?>(null);

  static bool _isBatching = false;
  static Future<Box?>? _wirdBoxOpening;

  /// Built-in notification sounds shipped with the app (res/raw or
  /// assets/audio). They are not downloads, so a missing file under
  /// adhans/ is expected and must never be logged as an incomplete
  /// download. Keep in sync with Kotlin NonAdhanSoundPolicy.ORIGINALS
  /// plus the bundled muezzin/azkar assets.
  static const Set<String> bundledNotificationSounds = {
    'pre_fajr',
    'pre_dhuhr',
    'pre_asr',
    'pre_maghrib',
    'pre_isha',
    'pre_iftar',
    'iqama',
    'sabah',
    'masaa',
    'saly_3ala_mo7amad',
    'salah_2',
    'eid_takbeerat',
    'time_shurooq',
    'time_duha',
    'time_suhoor',
    'night_first',
    'night_mid',
    'night_last',
    'ibad_al_rahmann_tone',
    'default',
    'silent',
    'silent_notif',
    'none',
    'nafis',
    'all_morning',
    'all_evening',
  };

  @visibleForTesting
  static bool isBundledNotificationSound(String soundName) {
    final clean = soundName.trim().toLowerCase().replaceAll('.mp3', '');
    return bundledNotificationSounds.contains(clean) ||
        RegExp(r'^\d+$').hasMatch(clean);
  }

  /// Opens appDataBox in whichever isolate is running. Background
  /// isolates do not execute main(), so Hive may be neither
  /// initialized nor open there; treating that as a failure made
  /// every background wird rebuild log HiveError: Box not found and
  /// fall back to possibly stale SharedPreferences copies.
  static Future<Box?> _openWirdBox() {
    if (Hive.isBoxOpen('appDataBox')) {
      return Future.value(Hive.box('appDataBox'));
    }
    return _wirdBoxOpening ??= () async {
      try {
        try {
          return await Hive.openBox('appDataBox');
        } on HiveError {
          // Hive itself is not initialized in this isolate yet.
          final dir = await getApplicationDocumentsDirectory();
          Hive.init(dir.path);
          return await Hive.openBox('appDataBox');
        }
      } catch (e, stack) {
        AppLogger.logFailure(
          'NotificationService',
          'wird_hive_unavailable',
          e,
          stack,
          {'fallback': 'shared_preferences'},
        );
        return null;
      } finally {
        _wirdBoxOpening = null;
      }
    }();
  }

  static final List<Map<String, dynamic>> _batchAlarms = [];

  /// IDs replayed from an undelivered pending batch vs IDs freshly
  /// computed by the current rebuild. A replayed alarm the fresh
  /// rebuild did not re-arm (now disabled, or its weekday ID moved)
  /// must be cancelled, never resurrected after its cancel applied.
  static final Set<int> _replayedBatchIds = {};
  static final Set<int> _freshBatchIds = {};

  /// Case 38: cancels collected during a rebuild. Dart no longer
  /// fires direct cancelAlarms/scheduleAlarms calls while building
  /// the batch (they raced the native prefs-watcher flush, which
  /// could cancel freshly scheduled alarms or replay a stale
  /// batch). Instead the rebuild persists cancels + batch together
  /// and invokes ONE native apply (applyPendingNativeWork):
  /// native cancels first, schedules the batch second, then runs
  /// the prayer/azkar engines — atomically, in one place.
  static final Set<int> _deferredCancelIds = {};
  static String? currentLogFilter;
  static final _scheduleRunner = NotificationScheduleRunner();

  /// Batch a background-isolate flush could not deliver (the native channel
  /// has no handler there). Persisted so the next foreground rebuild replays
  /// it instead of silently dropping the alarms.
  static const _pendingBatchKey = 'pending_native_alarm_batch_v1';

  /// Set whenever a native call cannot be delivered (background
  /// isolate). PendingNativeWorkFlusher.kt reads this flag plus the
  /// persisted batch and applies both natively — app process start,
  /// persistent-bar tick, boot, midnight — instead of waiting for the
  /// next foreground rebuild (2026-12-20 missed Fajr report).
  static const _nativeRebuildRequestedKey = 'native_rebuild_requested_v1';

  /// Alarm ids a background isolate could not cancel (no channel).
  /// PendingNativeWorkFlusher cancels them natively BEFORE scheduling
  /// the persisted batch, so a re-armed id in the batch still wins.
  /// Stored as a deduped JSON list: repeated rebuilds union into the
  /// same set instead of re-failing the same 501-id salawat cancel
  /// every time (log 2026-12-23, salawat_cancel_failed alarm_count=501
  /// on every background rebuild).
  static const _pendingCancelIdsKey = 'pending_cancel_alarm_ids_v1';

  /// Monotonic nonce bumped on EVERY undeliverable native call / batch
  /// persist. Root cause of the unflushed batch (2026-12-23): Android
  /// SharedPreferences only notifies listeners when a value CHANGES —
  /// the rebuild flag was already true and the batch JSON identical
  /// across rebuilds, so MainApplication's watcher never fired and
  /// PendingNativeWorkFlusher never ran. A nonce always changes.
  static const _nativeWorkNonceKey = 'native_work_nonce_v1';

  /// Generation of a user timing save that native must apply with a
  /// forced prayer rebuild (no 12s debounce). Persisted before the
  /// native apply and cleared by native only after that generation's
  /// rebuild completes, so process death cannot lose the edit or
  /// leave the next occurrence on the old schedule.
  static const _nativeForceRebuildGenerationKey =
      'native_force_rebuild_generation_v1';
  static int _nonceCounter = 0;

  static Future<void> _bumpNativeWorkNonce(SharedPreferences prefs) async {
    _nonceCounter++;
    await prefs.setInt(
      _nativeWorkNonceKey,
      DateTime.now().microsecondsSinceEpoch + _nonceCounter,
    );
  }

  static Future<void> _persistPendingCancels(List<int> ids) async {
    if (ids.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final existing = <int>{};
      final raw = prefs.getString(_pendingCancelIdsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          existing.addAll(decoded.whereType<num>().map((e) => e.toInt()));
        }
      }
      existing.addAll(ids);
      await prefs.setString(
        _pendingCancelIdsKey,
        jsonEncode(existing.toList()..sort()),
      );
      await prefs.setBool(_nativeRebuildRequestedKey, true);
      await _bumpNativeWorkNonce(prefs);
      AppLogger.logEvent('NotificationService', 'pending_cancels_persisted', {
        'count': ids.length,
        'totalPending': existing.length,
      });
    } catch (e, stack) {
      AppLogger.logFailure(
        'NotificationService',
        'pending_cancels_persist_failed',
        e,
        stack,
        {'count': ids.length},
      );
    }
  }

  static Future<void> _clearPendingCancels(List<int> ids) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_pendingCancelIdsKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        AppLogger.logEvent(
          'NotificationService',
          'pending_cancels_clear_skipped',
          {'reason': 'malformed_pending_list', 'count': ids.length},
        );
        return;
      }
      final remaining =
          decoded
              .whereType<num>()
              .map((e) => e.toInt())
              .where((id) => !ids.contains(id))
              .toList()
            ..sort();
      if (remaining.isEmpty) {
        await prefs.remove(_pendingCancelIdsKey);
      } else {
        await prefs.setString(_pendingCancelIdsKey, jsonEncode(remaining));
      }
      AppLogger.logEvent('NotificationService', 'pending_cancels_cleared', {
        'count': ids.length,
        'remaining': remaining.length,
      });
    } catch (e, stack) {
      AppLogger.logFailure(
        'NotificationService',
        'pending_cancels_clear_failed',
        e,
        stack,
        {'count': ids.length},
      );
    }
  }

  /// Invokes a native_notifications method. Returns false — and records an
  /// AppLogger event — when the channel has no native handler, which is the
  /// normal state inside a background isolate. Callers must not treat a
  /// false result as success and must not clear state that was never applied.
  /// Methods already logged as unavailable in this isolate. The
  /// channel is never registered in a background isolate, so logging
  /// every cancelAlarms call floods the unified log and rotates the
  /// native silence/fired lines out of it (2026-12-20 report:
  /// hundreds of identical lines, zero PrayerSilence lines).
  static final Set<String> _nativeUnavailableLogged = {};

  static Future<bool> _invokeNative(String method, [dynamic arguments]) async {
    // Case 38: during a rebuild, native work is deferred to the
    // single native apply at the end (see _deferredCancelIds).
    if (_isBatching && method == 'cancelAlarms' && arguments is Map) {
      final ids = arguments['ids'];
      if (ids is List) {
        _deferredCancelIds.addAll(ids.whereType<num>().map((e) => e.toInt()));
        // No per-call line here: a rebuild defers hundreds of
        // cancelAlarms calls and would rotate the shared log. The
        // end-of-rebuild apply line carries the total cancel_count.
      }
      return true;
    }
    if (_isBatching &&
        (method == 'startNativePrayerEngine' ||
            method == 'rescheduleNativeAlarms')) {
      // The native apply runs scheduleToday + scheduleAzkar itself.
      AppLogger.logEvent(
        'NotificationService',
        'native_call_suppressed_batched',
        {'method': method, 'reason': 'native_apply_runs_engines'},
      );
      return true;
    }
    // cancelAlarms is called in loops; once it is known unavailable in
    // this isolate, further calls are no-ops. Other methods still try
    // (a foreground handler may appear later) but log only once each.
    if (method == 'cancelAlarms' && _nativeUnavailableLogged.contains(method)) {
      // Channel known-absent in this isolate: don't call it, but the
      // cancel must still happen — persist for the native flusher.
      if (arguments is Map) {
        final ids = arguments['ids'];
        if (ids is List) {
          await _persistPendingCancels(
            ids.whereType<num>().map((e) => e.toInt()).toList(),
          );
        }
      }
      return false;
    }
    try {
      final result = await _platform.invokeMethod(method, arguments);
      _nativeUnavailableLogged.clear();
      if (method == 'applyPendingNativeWork' && result == false) {
        AppLogger.logEvent(
          'NotificationService',
          'native_rebuild_apply_not_completed',
          {'reason': 'native_flush_returned_false'},
        );
        return false;
      }
      if (method == 'applyPendingNativeWork' ||
          method == 'updatePrayerNotification' ||
          method == 'startNativePrayerEngine' ||
          method == 'rescheduleNativeAlarms' ||
          method == 'scheduleAlarm' ||
          method == 'scheduleAlarms') {
        AppLogger.logEvent('NotificationService', 'native_call_succeeded', {
          'method': method,
        });
      }
      if (method == 'cancelAlarms' && arguments is Map) {
        final ids = arguments['ids'];
        if (ids is List) {
          await _clearPendingCancels(
            ids.whereType<num>().map((e) => e.toInt()).toList(),
          );
        }
      }
      return true;
    } on MissingPluginException catch (e) {
      if (_nativeUnavailableLogged.add(method)) {
        AppLogger.logEvent(
          'NotificationService',
          'native_channel_unavailable',
          {
            'method': method,
            'error_type': e.runtimeType.toString(),
            'further_calls_suppressed': true,
          },
        );
      }
      // Hand the work to the native flusher instead of dropping it:
      // it re-runs the prayer engine + azkar/wird schedulers and
      // schedules the persisted batch without needing this channel.
      // MainApplication watches this flag and flushes immediately.
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(_nativeRebuildRequestedKey, true);
        await _bumpNativeWorkNonce(prefs);
        // scheduleAlarms in a background isolate: persist the batch
        // HERE, in the failure handler, not only in the caller — if
        // the isolate dies between the failed flush and the caller's
        // persist, the alarms were silently lost (the recurring
        // native_batch_flush_failed / MissingPlugin log lines).
        // PendingNativeWorkFlusher replays it natively.
        if (method == 'scheduleAlarms' && arguments is Map) {
          final alarms = arguments['alarms'];
          if (alarms is List && alarms.isNotEmpty) {
            await prefs.setString(_pendingBatchKey, jsonEncode(alarms));
            await _bumpNativeWorkNonce(prefs);
          }
        }
      } catch (e, stack) {
        AppLogger.logFailure(
          'NotificationService',
          'pending_native_work_persist_failed',
          e,
          stack,
          {'method': method},
        );
      }
      if (method == 'cancelAlarms' && arguments is Map) {
        final ids = arguments['ids'];
        if (ids is List) {
          await _persistPendingCancels(
            ids.whereType<num>().map((e) => e.toInt()).toList(),
          );
        }
      }
      return false;
    } catch (e) {
      AppLogger.logEvent('NotificationService', 'native_call_failed', {
        'method': method,
        'error_type': e.runtimeType.toString(),
      });
      return false;
    }
  }

  static Future<List<Map<String, dynamic>>> _loadPendingBatch() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_pendingBatchKey);
      if (raw == null || raw.isEmpty) {
        AppLogger.logEvent('NotificationService', 'pending_batch_loaded', {
          'count': 0,
          'reason': 'none_pending',
        });
        return [];
      }
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        AppLogger.logEvent(
          'NotificationService',
          'pending_batch_load_skipped',
          {'reason': 'malformed_pending_batch'},
        );
        return [];
      }
      final alarms = decoded
          .whereType<Map>()
          .map((alarm) => Map<String, dynamic>.from(alarm))
          .toList();
      AppLogger.logEvent('NotificationService', 'pending_batch_loaded', {
        'count': alarms.length,
        'invalid': decoded.length - alarms.length,
      });
      return alarms;
    } catch (e) {
      AppLogger.logEvent('NotificationService', 'pending_batch_load_failed', {
        'error_type': e.runtimeType.toString(),
      });
      return [];
    }
  }

  static Future<void> updateWidgetData(Map<String, dynamic> data) async {
    for (String key in data.keys) {
      await HomeWidget.saveWidgetData(key, data[key]);
    }
    await HomeWidget.updateWidget(
      name: 'PrayerWidgetProvider', // Android Class Name
      iOSName: 'PrayerWidgetProvider',
    );
    await HomeWidget.updateWidget(name: 'PrayerWidgetLargeProvider');
    await HomeWidget.updateWidget(name: 'PrayerWidgetWideProvider');
  }

  static Future<void> init() async {
    _platform.setMethodCallHandler(_handleMethodCall);
  }

  /// Writes a message to the native NativeLogger file for release-build debugging.
  static bool _nativeLogFailureLogged = false;

  static void nativeLog(String message) {
    _platform.invokeMethod('nativeLog', {'message': message}).catchError((
      e,
      stack,
    ) {
      if (!_nativeLogFailureLogged) {
        _nativeLogFailureLogged = true;
        AppLogger.logFailure(
          'NotificationService',
          'native_log_channel_failed',
          e,
          stack,
        );
      }
    });
  }

  static Future<void> _handleMethodCall(MethodCall call) async {
    if (call.method == 'resetNavigationToHome') {
      nativeLog('resetNavigationToHome received');
      HomeNavigationReset.request();
      return;
    }
    if (call.method == 'onPayloadReceived') {
      final String? payload = call.arguments;
      AppLogger.logEvent(
        'NotificationService',
        'notification_payload_received',
        {
          'payloadType': payload == null ? 'none' : 'route',
          'hasPayload': payload != null,
        },
      );
      if (payload != null) {
        onNotificationTap.value =
            null; // Force trigger even for identical consecutive payloads
        onNotificationTap.value = payload;
      }
      return;
    }
    // Native ayah overlay (NekhtemOverlay.kt): play / navigate / advanced.
    if (call.method.startsWith('nekhtem_overlay_')) {
      await NekhtemOverlayHandler.handleMethodCall(call);
      return;
    }
    AppLogger.logEvent('NotificationService', 'native_method_ignored', {
      'method': call.method,
      'reason': 'unknown_method',
    });
  }

  static Future<String?> checkLaunchPayload() async {
    try {
      final result = await _platform.invokeMethod<String?>('getLaunchPayload');
      AppLogger.logEvent('NotificationService', 'launch_payload_checked', {
        'hasPayload': result != null,
      });
      return result;
    } catch (e, stack) {
      AppLogger.logFailure(
        'NotificationService',
        'launch_payload_check_failed',
        e,
        stack,
      );
      return null;
    }
  }

  static Future<bool?> _batteryOptimizationIgnoredOrNull() async {
    try {
      return await _platform.invokeMethod<bool>('isBatteryOptimizationIgnored');
    } catch (e, stack) {
      AppLogger.logFailure(
        'Permissions',
        'battery_optimization_check_failed',
        e,
        stack,
      );
      return null;
    }
  }

  static Future<bool> isBatteryOptimizationIgnored() async =>
      await _batteryOptimizationIgnoredOrNull() ?? true;

  static Future<void> checkAndRequestBatteryPermission(
    BuildContext context,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('has_seen_battery_dialog') == true) {
        AppLogger.logEvent('Permissions', 'battery_permission_skipped', {
          'reason': 'dialog_already_seen',
        });
        return;
      }

      final isIgnored = await _batteryOptimizationIgnoredOrNull();
      AppLogger.logEvent('Permissions', 'permission_check', {
        'permission': 'batteryOptimizationIgnored',
        'status': isIgnored ?? 'check_failed',
      });
      if (isIgnored == null) {
        // Unknown is not "ignored": do not persist has_seen, or the
        // dialog would never be offered again after one failed check.
        AppLogger.logEvent('Permissions', 'battery_permission_skipped', {
          'reason': 'check_failed',
        });
        return;
      }
      if (isIgnored) {
        await prefs.setBool('has_seen_battery_dialog', true);
        return;
      }

      if (!context.mounted) return;

      // Show explanatory dialog before opening settings
      final result = await showDialog<bool>(
        context: context,
        builder: (context) => GoldAlertDialog(
          title: const Text(
            "تحسين البطارية",
            textAlign: TextAlign.right,
            style: TextStyle(
              fontFamily: AppConsts.cairo,
              fontWeight: FontWeight.bold,
            ),
          ),
          content: const Text(
            "لضمان وصول الأذان والأذكار في موعدها بدقة، يرجى اختيار 'غير مقيد' (Unrestricted) في إعدادات البطارية للتطبيق.\n\nسيتم فتح الإعدادات الآن، يرجى التأكد من اختيار الخيار المناسب.",
            textAlign: TextAlign.right,
            style: TextStyle(fontFamily: AppConsts.cairo),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(
                "لا تسألني مرة أخرى",
                style: TextStyle(
                  fontFamily: AppConsts.cairo,
                  color: (Theme.of(context).brightness == Brightness.dark
                      ? AppTokens.goldCream
                      : AppTokens.goldOnLight),
                ),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text(
                "فتح الإعدادات",
                style: TextStyle(
                  fontFamily: AppConsts.cairo,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      );

      AppLogger.logEvent('Permissions', 'battery_permission_dialog_result', {
        'openSettings': result == true,
        'dismissed': result == null,
      });
      if (result == true) {
        await prefs.setBool('has_seen_battery_dialog', true);
        await _platform.invokeMethod('checkBatteryOptimization');
      } else if (result == false) {
        await prefs.setBool('has_seen_battery_dialog', true);
      }
    } catch (e, stack) {
      AppLogger.logFailure(
        'Permissions',
        'battery_permission_request_failed',
        e,
        stack,
      );
    }
  }

  static Future<Map<String, Object?>> showImmediateNotification({
    required String title,
    required String body,
    String? payload,
    String? soundName = 'default',
    String type = 'immediate',
    String? messageId,
  }) async {
    final requestedAt = DateTime.now();
    var notificationId = 700000;
    try {
      final prefs = await SharedPreferences.getInstance();
      final previous = prefs.getInt('immediate_notification_counter') ?? 0;
      final next = (previous + 1) % 100000;
      await prefs.setInt('immediate_notification_counter', next);
      notificationId += next;
      final outcome = await _platform.invokeMethod<String>('scheduleAlarm', {
        // Reserved range, outside prayer/seasonal/Wird alarm identifiers.
        'id': notificationId,
        'year': requestedAt.year,
        'month': requestedAt.month,
        'day': requestedAt.day,
        'hour': requestedAt.hour,
        'minute': requestedAt.minute,
        'title': title,
        'body': body,
        'soundName': soundName,
        'payload': payload,
      });
      final scheduledFor = requestedAt.add(const Duration(seconds: 2));
      AppLogger.logEvent('NotificationFired', 'notification_scheduled', {
        'type': type,
        'notificationId': notificationId,
        if (messageId != null) 'messageId': messageId,
        'payload': payload ?? 'home',
        'sound': soundName ?? 'default',
        'requestedAt': requestedAt.toIso8601String(),
        'scheduledFor': scheduledFor.toIso8601String(),
        'outcome': outcome ?? 'unknown',
        'route': 'native_alarm',
      });
      return {
        'notificationId': notificationId,
        'scheduledFor': scheduledFor.toIso8601String(),
        'outcome': outcome ?? 'unknown',
        'route': 'native_alarm',
      };
    } on MissingPluginException {
      // FCM/data-only background isolates do not have the MainActivity
      // custom channel. Post through the pub plugin instead of losing
      // the announcement; this is also the truthful post/replace log.
      try {
        final plugin = FlutterLocalNotificationsPlugin();
        await plugin.initialize(
          settings: const InitializationSettings(
            android: AndroidInitializationSettings('ic_stat_general'),
          ),
          onDidReceiveNotificationResponse: (response) {
            final tappedPayload = response.payload;
            if (tappedPayload != null && tappedPayload.isNotEmpty) {
              onNotificationTap.value = null;
              onNotificationTap.value = tappedPayload;
            }
          },
        );
        final androidPlugin = plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        final active = await androidPlugin?.getActiveNotifications();
        final replaced =
            active?.any((entry) => entry.id == notificationId) ?? false;
        await androidPlugin?.createNotificationChannel(
          const AndroidNotificationChannel(
            'announcements_channel_v2',
            'إعلانات',
            description: 'إعلانات عباد الرحمن',
            importance: Importance.high,
          ),
        );
        await plugin.show(
          id: notificationId,
          title: title,
          body: body,
          payload: payload ?? 'home',
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails(
              'announcements_channel_v2',
              'إعلانات',
              icon: 'ic_stat_general',
              importance: Importance.high,
              priority: Priority.high,
            ),
          ),
        );
        final postedAt = DateTime.now();
        AppLogger.logEvent(
          'NotificationFired',
          replaced ? 'notification_replaced' : 'notification_posted',
          {
            'type': type,
            'notificationId': notificationId,
            if (messageId != null) 'messageId': messageId,
            'payload': payload ?? 'home',
            'channel': 'announcements_channel_v2',
            'requestedAt': requestedAt.toIso8601String(),
            'postedAt': postedAt.toIso8601String(),
            'driftMs': postedAt.difference(requestedAt).inMilliseconds,
            'route': 'background_local_notifications',
            'reason': 'native_channel_unavailable',
          },
        );
        return {
          'notificationId': notificationId,
          'postedAt': postedAt.toIso8601String(),
          'outcome': replaced ? 'replaced' : 'posted',
          'route': 'background_local_notifications',
        };
      } catch (fallbackError, fallbackStack) {
        AppLogger.logFailure(
          'NotificationFired',
          'immediate_notification_failed',
          fallbackError,
          fallbackStack,
          {
            'type': type,
            'notificationId': notificationId,
            if (messageId != null) 'messageId': messageId,
            'payload': payload ?? 'home',
            'route': 'background_local_notifications',
          },
        );
        return {
          'notificationId': notificationId,
          'outcome': 'failed',
          'route': 'background_local_notifications',
        };
      }
    } catch (e, stack) {
      AppLogger.logFailure(
        'NotificationFired',
        'immediate_notification_failed',
        e,
        stack,
        {
          'type': type,
          'notificationId': notificationId,
          if (messageId != null) 'messageId': messageId,
          'payload': payload ?? 'home',
        },
      );
      return {'notificationId': notificationId, 'outcome': 'failed'};
    }
  }

  static Future<void> vibrate({int duration = 500}) async {
    try {
      await _platform.invokeMethod('vibrate', {'duration': duration});
    } catch (e, stack) {
      AppLogger.logFailure('NotificationFired', 'vibrate_failed', e, stack, {
        'durationMs': duration,
      });
    }
  }

  static Future<void> generateThirtyDayCache() async {
    await _invokeNative('generateThirtyDayCache');
  }

  static Future<void> scheduleAll(
    PrayerTimes times, {
    List<ExtendedPrayer>? extended,
    String? logFilter,
    bool isUserAction = false,
    bool forceTimingSave = false,
    @visibleForTesting DateTime? nowOverride,
  }) => _scheduleRunner.run(
    (userAction, force) => _scheduleAll(
      times,
      extended: extended,
      logFilter: logFilter,
      isUserAction: userAction,
      forceTimingSave: force,
      nowOverride: nowOverride,
    ),
    isUserAction: isUserAction,
    force: forceTimingSave,
  );

  static Future<void> _scheduleAll(
    PrayerTimes times, {
    List<ExtendedPrayer>? extended,
    String? logFilter,
    bool isUserAction = false,
    bool forceTimingSave = false,
    DateTime? nowOverride,
  }) async {
    final now = nowOverride ?? DateTime.now();
    if (!forceTimingSave) {
      generateThirtyDayCache(); // Background refresh on native side
    }

    // Push Data to Home Screen Widgets (PUSH Strategy)
    try {
      final tomorrow = NotificationScheduleHelpers.addCivilDays(now, 1);
      final tomorrowTimes = await PrayerService.getPrayerTimesForDateStatic(
        tomorrow,
      );

      await updateWidgetData({
        'fajr_epoch': times.fajr.millisecondsSinceEpoch,
        'dhuhr_epoch': times.dhuhr.millisecondsSinceEpoch,
        'asr_epoch': times.asr.millisecondsSinceEpoch,
        'maghrib_epoch': times.maghrib.millisecondsSinceEpoch,
        'isha_epoch': times.isha.millisecondsSinceEpoch,
        'next_fajr_epoch':
            tomorrowTimes?.fajr.millisecondsSinceEpoch ??
            (times.isha.millisecondsSinceEpoch + 8 * 3600000),
      });

      // Store today's Fajr epoch in SharedPreferences so PrayerFocusOverlay.kt can
      // determine whether the user is between midnight and Fajr (Islamic day boundary).
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('fajr_epoch_today', times.fajr.millisecondsSinceEpoch);
      AppLogger.logEvent('NotificationService', 'widget_data_pushed', {
        'reason': 'schedule_all',
      });
    } catch (e, stack) {
      AppLogger.logFailure(
        'NotificationService',
        'widget_data_push_failed',
        e,
        stack,
        {'reason': 'schedule_all'},
      );
    }

    currentLogFilter = logFilter;
    _isBatching = true;
    _batchAlarms.clear();
    _deferredCancelIds.clear();
    _replayedBatchIds.clear();
    _freshBatchIds.clear();

    try {
      // ── CRITICAL: Clear all old alarms ──────────────────────────────────────
      await cancelAll(includeWird: true, excludeIntervalAlarms: !isUserAction);

      // The cancels above are deferred into the native apply, which
      // applies them before the new batch; the settle delay only
      // postpones a user timing save, so it is skipped there.
      if (!forceTimingSave) {
        await Future.delayed(const Duration(milliseconds: 300));
      }

      // Replay a batch a previous background-isolate flush could not deliver
      // (no native channel there): it was persisted instead of dropped.
      // Fresh alarms scheduled below replace replayed entries with the same
      // id via _scheduleNative's dedupe.
      for (final alarm in await _loadPendingBatch()) {
        _batchAlarms.removeWhere((queued) => queued['id'] == alarm['id']);
        _batchAlarms.add(alarm);
        final id = alarm['id'];
        if (id is int) {
          _replayedBatchIds.add(id);
          await _addActiveAlarmId(id);
        }
      }

      AppLogger.logEvent(
        'NotificationService',
        'notification_rebuild_started',
        {
          'isUserAction': isUserAction,
          'pendingBatchCount': _batchAlarms.length,
        },
      );
      final prefs = await SharedPreferences.getInstance();

      // --- Azkar ---
      // --- Azkar ---
      // We no longer schedule Azkar IDs (1, 3, 4, 5, and after-prayer
      // 2900..2904/2910..2914) from Dart.
      // We instruct the Kotlin side to schedule them using its NativeAzkarScheduler.
      if (isUserAction) {
        try {
          await _invokeNative('rescheduleNativeAlarms', {});
        } catch (e) {
          AppLogger.logEvent(
            'NotificationService',
            'native_azkar_reschedule_failed',
            {'error_type': e.runtimeType.toString()},
          );
          debugPrint("Error rescheduling native alarms: $e");
        }
      } else {
        // Background native refreshes have already rescheduled these alarms
        // through NativePrayerScheduler/AlarmReceiver. Avoid a redundant
        // Flutter method-channel call from isolates without that channel.
        AppLogger.logEvent(
          'NotificationService',
          'native_azkar_reschedule_skipped',
          {
            'reason': 'background_refresh_delegated_to_native_scheduler',
            'existing_azkar_alarm_ids_preserved': true,
          },
        );
      }

      await rescheduleWird();

      // Seasonal switches must be evaluated on background refresh as well.
      // Cancel disabled/out-of-season chains explicitly, including legacy IDs.
      if (prefs.getBool('notif_takbeerat') ?? false) {
        await scheduleTakbeerat(times, nowOverride: now);
      } else {
        await _cancelSeasonalChain(9000);
      }
      if (prefs.getBool('eid_fitr_takbeer') ?? false) {
        await scheduleEidFitrTakbeerat(times, nowOverride: now);
      } else {
        await _cancelSeasonalChain(9100);
      }
      {
        final days = (prefs.getStringList('salawat_reminder_days') ?? ['5'])
            .map(int.tryParse)
            .whereType<int>()
            .toList();
        await scheduleSalawatReminders(
          (prefs.getBool('salawat_reminder_enabled') ?? false)
              ? (prefs.getInt('salawat_reminder_minutes') ?? 60)
              : 0,
          days,
        );
      }

      // --- Seasonal & Special: a full week ahead ---
      // 7 days (unique weekdays, so weekday-keyed IDs never overwrite
      // tonight's alarm) arms Mon/Thu/white-days fasting and annual
      // occasions even if the app is not opened for several days;
      // the old 3-day horizon could miss them entirely.
      for (int i = 0; i < 7; i++) {
        final targetDate = NotificationScheduleHelpers.addCivilDays(now, i);
        final targetHijri = PrayerService.getNotificationHijriForDate(
          targetDate,
        );
        // Unknown official dates do not become fabricated Egyptian seasons.
        final int hMonth = targetHijri?.hMonth ?? 0;
        final int hDay = targetHijri?.hDay ?? 0;
        // Eid night is known from the following Hijri date, not merely from
        // seeing day 29: a 29-day Ramadan must be confirmed by 1 Shawwal.
        final nextHijri = PrayerService.getNotificationHijriForDate(
          NotificationScheduleHelpers.addCivilDays(targetDate, 1),
        );

        final dayTimes = await PrayerService.getPrayerTimesForDateStatic(
          targetDate,
        );
        if (dayTimes == null) continue;

        // Ramadan / Fasting Iftar/Suhoor
        final bool isIftarOn = prefs.getBool('iftar_alarm') ?? false;
        final bool isSuhoorOn = prefs.getBool('suhoor_alarm') ?? false;

        if (isIftarOn) {
          final mode = prefs.getString('iftar_mode') ?? 'ramadan';
          final shouldShow = mode == 'all_year'
              ? (((prefs.getInt('iftar_all_year_days') ?? 0x7F) &
                        (1 << (targetDate.weekday - 1))) !=
                    0)
              : mode == 'ramadan' && hMonth == 9;
          if (shouldShow &&
              NotificationScheduleHelpers.isFastingDayAllowed(
                month: hMonth,
                day: hDay,
              )) {
            final mins = prefs.getInt('iftar_minutes_before') ?? 30;
            final time = dayTimes.maghrib.subtract(Duration(minutes: mins));
            if (time.isAfter(now)) {
              await scheduleRamadanAlert(
                400 + i,
                'اقتراب الإفطار',
                'باقي $mins دقيقة على المغرب',
                time,
                customSoundName: 'pre_iftar',
              );
            }
          }
        }

        if (isSuhoorOn) {
          final mode = prefs.getString('suhoor_mode') ?? 'ramadan';
          final shouldShow = mode == 'all_year'
              ? (((prefs.getInt('suhoor_all_year_days') ?? 0x7F) &
                        (1 << (targetDate.weekday - 1))) !=
                    0)
              : mode == 'ramadan' && hMonth == 9;
          if (shouldShow &&
              NotificationScheduleHelpers.isFastingDayAllowed(
                month: hMonth,
                day: hDay,
              )) {
            final mins = prefs.getInt('suhoor_minutes_before') ?? 60;
            final time = dayTimes.fajr.subtract(Duration(minutes: mins));
            if (time.isAfter(now)) {
              await scheduleRamadanAlert(
                410 + i,
                'وقت السحور',
                'باقي $mins دقيقة على الفجر',
                time,
                customSoundName: 'time_suhoor',
              );
            }
          }
        }

        // Eid Alerts
        if ((prefs.getBool('eid_fitr_alarm') ??
            prefs.getBool('eid_alarm') ??
            false)) {
          // Night takbeerat are controlled by their own switch (9100).
          if (hMonth == 10 && hDay == 1) {
            final eidHour = prefs.getInt('eid_fitr_hour');
            final eidMin = prefs.getInt('eid_fitr_minute');
            DateTime eidTime;
            if (eidHour != null &&
                eidMin != null &&
                eidHour >= 0 &&
                eidHour <= 23 &&
                eidMin >= 0 &&
                eidMin <= 59) {
              eidTime = DateTime(
                targetDate.year,
                targetDate.month,
                targetDate.day,
                eidHour,
                eidMin,
              );
            } else {
              eidTime = dayTimes.sunrise.add(
                Duration(
                  minutes:
                      prefs.getInt('eid_prayer_minutes_after_sunrise') ?? 30,
                ),
              );
            }
            if (eidTime.isAfter(now)) {
              await scheduleEidAlert(
                2100 + i,
                'عيد الفطر - صلاة العيد',
                'كل عام وأنتم بخير',
                eidTime,
                sound: 'eid_takbeerat',
              );
            }
          }
        }
        if (prefs.getBool('notif_eid_dhulhijjah') ?? false) {
          if (hMonth == 12 && hDay == 10) {
            final eidHour = prefs.getInt('eid_adha_hour');
            final eidMin = prefs.getInt('eid_adha_minute');
            DateTime eidTime;
            if (eidHour != null &&
                eidMin != null &&
                eidHour >= 0 &&
                eidHour <= 23 &&
                eidMin >= 0 &&
                eidMin <= 59) {
              eidTime = DateTime(
                targetDate.year,
                targetDate.month,
                targetDate.day,
                eidHour,
                eidMin,
              );
            } else {
              eidTime = dayTimes.sunrise.add(
                Duration(
                  minutes: prefs.getInt('eid_adha_minutes_after_sunrise') ?? 30,
                ),
              );
            }
            if (eidTime.isAfter(now)) {
              await scheduleEidAlert(
                2150 + i,
                'عيد الأضحى - صلاة العيد',
                'كل عام وأنتم بخير',
                eidTime,
                sound: 'eid_takbeerat',
              );
            }
          }
        }
        if ((prefs.getBool('notif_arafah') ?? false) &&
            hMonth == 12 &&
            hDay == 9) {
          await scheduleArafahForDate(dayTimes, now, i);
        }

        // Jumua
        if (targetDate.weekday == DateTime.friday &&
            (prefs.getBool('notif_jumua') ?? false)) {
          final minsBefore = prefs.getInt('jumua_minutes_before') ?? 60;
          final jumuaTime = dayTimes.dhuhr.subtract(
            Duration(minutes: minsBefore),
          );
          if (jumuaTime.isAfter(now)) {
            await _scheduleNative(
              2300 + i,
              'صلاة الجمعة',
              'باقي $minsBefore دقيقة على صلاة الجمعة',
              jumuaTime.hour,
              jumuaTime.minute,
              'ibad_al_rahmann_tone',
              payload: 'jumuah',
              year: jumuaTime.year,
              month: jumuaTime.month,
              day: jumuaTime.day,
              customSoundName: 'ibad_al_rahmann_tone',
            );
          }
        }

        // Kahf & Friday Night Salawat (Thursday Night)
        if (targetDate.weekday == DateTime.thursday &&
            (prefs.getBool('notif_kahf_salawat') ?? true)) {
          final kahfTime = dayTimes.isha.add(const Duration(minutes: 60));
          if (kahfTime.isAfter(now)) {
            await _scheduleNative(
              _kahfThursdayNightAlarmIdBase + i,
              'ليلة الجمعة',
              'لا تنس قراءة سورة الكهف والإكثار من الصلاة على النبي ﷺ',
              kahfTime.hour,
              kahfTime.minute,
              'saly_3ala_mo7amad',
              payload: 'kahf',
              year: kahfTime.year,
              month: kahfTime.month,
              day: kahfTime.day,
              customSoundName: 'saly_3ala_mo7amad',
            );
          }
        }

        // Kahf & Friday Salawat (Friday daytime, one hour after Fajr)
        if (targetDate.weekday == DateTime.friday &&
            (prefs.getBool('notif_kahf_salawat') ?? true)) {
          final fridayMorningTime = dayTimes.fajr.add(const Duration(hours: 1));
          if (fridayMorningTime.isAfter(now)) {
            await _scheduleNative(
              _kahfFridayMorningAlarmIdBase + i,
              'يوم الجمعة',
              'لا تنس قراءة سورة الكهف والإكثار من الصلاة على النبي ﷺ',
              fridayMorningTime.hour,
              fridayMorningTime.minute,
              'saly_3ala_mo7amad',
              payload: 'kahf',
              year: fridayMorningTime.year,
              month: fridayMorningTime.month,
              day: fridayMorningTime.day,
              customSoundName: 'saly_3ala_mo7amad',
            );
          }
        }

        // Qadaa Reminders
        if (prefs.getBool('qadaa_daily_prayer_reminder') ?? false) {
          final timeStr = prefs.getString('qadaa_daily_prayer_time') ?? '20:00';
          final parts = timeStr.split(':');
          final hour = parts.isNotEmpty ? int.tryParse(parts[0]) : null;
          final minute = parts.length > 1 ? int.tryParse(parts[1]) : null;
          if (hour != null &&
              minute != null &&
              hour >= 0 &&
              hour <= 23 &&
              minute >= 0 &&
              minute <= 59) {
            final qadaaTime = DateTime(
              targetDate.year,
              targetDate.month,
              targetDate.day,
              hour,
              minute,
            );
            if (qadaaTime.isAfter(now)) {
              await _scheduleNative(
                2700 + i,
                'تذكير القضاء',
                'لا تنس إضافة الصلوات التي قضيتها اليوم',
                qadaaTime.hour,
                qadaaTime.minute,
                'default',
                year: qadaaTime.year,
                month: qadaaTime.month,
                day: qadaaTime.day,
                payload: 'qadaa',
              );
            }
          }
        }

        // The date picker promises a yearly Hijri reminder. Use the same
        // selected calendar, never an invented date when official data is absent.
        final zakatDate = DateTime.tryParse(
          prefs.getString('qadaa_zakat_date') ?? '',
        );
        if ((prefs.getBool('qadaa_has_zakat') ?? false) && zakatDate != null) {
          final anchor = PrayerService.getNotificationHijriForDate(zakatDate);
          if (anchor != null &&
              targetHijri != null &&
              targetHijri.hYear >= anchor.hYear &&
              hMonth == anchor.hMonth &&
              hDay == anchor.hDay) {
            final reminder = DateTime(
              targetDate.year,
              targetDate.month,
              targetDate.day,
              8,
            );
            if (reminder.isAfter(now)) {
              await _scheduleNative(
                2800 + i,
                'موعد مراجعة الزكاة',
                'حل الموعد السنوي الذي حددته لمراجعة زكاتك',
                8,
                0,
                'default',
                payload: 'qadaa',
                year: reminder.year,
                month: reminder.month,
                day: reminder.day,
              );
            }
          }
        }

        final qadaaFastingFreq =
            prefs.getString('qadaa_fasting_reminder_freq') ?? 'إيقاف';
        final nextFastAllowed =
            NotificationScheduleHelpers.isVoluntaryOrQadaaFastAllowed(
              month: nextHijri?.hMonth ?? 0,
              day: nextHijri?.hDay ?? 0,
            );
        final startMonth =
            prefs.getInt('qadaa_fasting_reminder_start_month') ?? 7;
        // The settings UI offers exactly three choices — 'أسبوع',
        // '14 يومًا', 'إيقاف' — and the scheduler must match them.
        // (P0: the old 'يومياً'/'أسبوعياً'/'شهرياً' values had no UI
        // writing them, so the reminder never fired for the values the
        // UI actually saved.)
        bool qadaaFastShouldRemind = false;
        if (qadaaFastingFreq != 'إيقاف' &&
            nextFastAllowed &&
            (nextHijri?.hMonth ?? 0) >= startMonth.clamp(1, 12)) {
          if (qadaaFastingFreq == 'أسبوع') {
            final fastDay = prefs.getInt('qadaa_fasting_reminder_day') ?? 7;
            // Remind the night before (Sunday=7, Monday=1...)
            if (targetDate.weekday == (fastDay == 1 ? 7 : fastDay - 1)) {
              qadaaFastShouldRemind = true;
            }
          } else if (qadaaFastingFreq == '14 يومًا') {
            // Every 14 days, anchored on the 1st and 15th of the Hijri
            // month (14 days apart). The reminder fires the night before,
            // so nextHijri is the fast day itself.
            if (nextHijri?.hDay == 1 || nextHijri?.hDay == 15) {
              qadaaFastShouldRemind = true;
            }
          }
        }
        if (qadaaFastShouldRemind) {
          final fastingTime = dayTimes.isha.add(
            const Duration(minutes: 60),
          ); // Remind 1 hour after Isha
          if (fastingTime.isAfter(now)) {
            await _scheduleNative(
              2750 + i,
              'تنبيه صيام القضاء',
              'تذكير بصيام القضاء غداً',
              fastingTime.hour,
              fastingTime.minute,
              'default',
              year: fastingTime.year,
              month: fastingTime.month,
              day: fastingTime.day,
              payload: 'qadaa',
            );
          }
        } else {
          // No reminder for this day (off, wrong day, or a changed
          // frequency): cancel a stale alarm left from an earlier
          // setting — nothing else cancels 2750+i.
          await _cancelSeasonalChain(2750 + i);
        }

        // Cancel stale qadaa reminders for this day when their switch is
        // off: nothing else cancels 2700/2800, so a toggle-off or a
        // clear-data would otherwise leave them firing.
        if (!(prefs.getBool('qadaa_daily_prayer_reminder') ?? false)) {
          await _cancelSeasonalChain(2700 + i);
        }
        if (!(prefs.getBool('qadaa_has_zakat') ?? false) || zakatDate == null) {
          await _cancelSeasonalChain(2800 + i);
        }

        // Takbeerat restricted (مقيد) — one shot after each prayer.
        // Yousef's decision (2026-12-15): they start at Dhuhr on Eid day
        // (10 Dhul-Hijjah) — no Fajr takbeer that day, nothing on Arafah
        // (day 9) or earlier. The end follows the range setting (ten
        // days vs 13 with Tashreeq) and the minutes-after-prayer offset
        // is user-configurable. IDs 9020+i*5+p (p: 0=Fajr..4=Isha) sit
        // in 9000..9199 so the Takbeerat quiet-hours gate applies.
        // One-shots do not chain (interval 0).
        final takbeeratRange = prefs.getString('takbeerat_range') ?? 'ten';
        final restrictedOn =
            (prefs.getBool('notif_takbeerat') ?? false) &&
            (prefs.getBool('takbeerat_restricted_enabled') ?? false);
        final restrictedMinutes =
            (prefs.getInt('takbeerat_restricted_minutes') ?? 5).clamp(0, 60);
        final restrictedPrayers =
            NotificationScheduleHelpers.restrictedTakbeeratPrayerIndexes(
              enabled: restrictedOn,
              hijriMonth: hMonth,
              hijriDay: hDay,
              range: takbeeratRange,
            );
        if (restrictedPrayers.isNotEmpty) {
          final prayerTimes = [
            dayTimes.fajr,
            dayTimes.dhuhr,
            dayTimes.asr,
            dayTimes.maghrib,
            dayTimes.isha,
          ];
          // Cancel slots outside the start boundary (e.g. an Eid-day
          // Fajr one-shot left by an older build) so they cannot fire.
          for (int p = 0; p < prayerTimes.length; p++) {
            if (!restrictedPrayers.contains(p)) {
              await _cancelSeasonalChain(9020 + i * 5 + p);
            }
          }
          for (final p in restrictedPrayers) {
            final t = prayerTimes[p].add(Duration(minutes: restrictedMinutes));
            if (t.isAfter(now)) {
              await _scheduleNative(
                9020 + i * 5 + p,
                'تكبيرات العيد',
                'الله أكبر الله أكبر الله أكبر، لا إله إلا الله، الله أكبر الله أكبر ولله الحمد',
                t.hour,
                t.minute,
                'eid_takbeerat',
                payload: 'home',
                year: t.year,
                month: t.month,
                day: t.day,
              );
            }
          }
        } else if (prefs.containsKey('takbeerat_restricted_enabled')) {
          // Restricted was enabled before (now off, or this day is out of
          // window): cancel stale one-shots for this day.
          for (int p = 0; p < 5; p++) {
            await _cancelSeasonalChain(9020 + i * 5 + p);
          }
        }

        // Fasting Reminders (Scheduled the night before)
        // Use date-based IDs (day of week 1-7) to prevent duplicate scheduling
        // when scheduleAll is called multiple times rapidly.
        final dayId =
            targetDate.weekday; // 1=Mon..7=Sun, always unique per weekday
        // Monday Fasting (Reminder on Sunday night)
        if (nextFastAllowed &&
            targetDate.weekday == DateTime.sunday &&
            (prefs.getBool('notif_fasting_monday') ?? true)) {
          final reminderTime = dayTimes.isha.add(const Duration(minutes: 60));
          if (reminderTime.isAfter(now)) {
            await _scheduleNative(
              2400 + dayId,
              'تذكير بصيام الإثنين غدًا',
              'تذكير بصيام التطوع لمن يستطيع',
              reminderTime.hour,
              reminderTime.minute,
              'default',
              payload: 'fasting',
              year: reminderTime.year,
              month: reminderTime.month,
              day: reminderTime.day,
            );
          }
        } else if (targetDate.weekday == DateTime.sunday &&
            !(prefs.getBool('notif_fasting_monday') ?? true)) {
          // Toggle off: cancel a stale reminder left from when it was on.
          await _cancelSeasonalChain(2407);
        }
        // Thursday Fasting (Reminder on Wednesday night)
        if (nextFastAllowed &&
            targetDate.weekday == DateTime.wednesday &&
            (prefs.getBool('notif_fasting_thursday') ?? true)) {
          final reminderTime = dayTimes.isha.add(const Duration(minutes: 60));
          if (reminderTime.isAfter(now)) {
            await _scheduleNative(
              2450 + dayId,
              'تذكير بصيام الخميس غدًا',
              'تذكير بصيام التطوع لمن يستطيع',
              reminderTime.hour,
              reminderTime.minute,
              'default',
              payload: 'fasting',
              year: reminderTime.year,
              month: reminderTime.month,
              day: reminderTime.day,
            );
          }
        } else if (targetDate.weekday == DateTime.wednesday &&
            !(prefs.getBool('notif_fasting_thursday') ?? true)) {
          // Toggle off: cancel a stale reminder left from when it was on.
          await _cancelSeasonalChain(2453);
        }
        // White Days Fasting (13, 14, 15 of Hijri month - Remind on 12, 13, 14 night)
        if (nextFastAllowed &&
            ((nextHijri?.hDay ?? 0) >= 13 && (nextHijri?.hDay ?? 0) <= 15) &&
            (prefs.getBool('notif_fasting_white_days') ?? true)) {
          final reminderTime = dayTimes.isha.add(const Duration(minutes: 60));
          if (reminderTime.isAfter(now)) {
            await _scheduleNative(
              2500 + dayId,
              'تذكير بصيام الأيام البيض غدًا',
              'تذكير بصيام التطوع لمن يستطيع',
              reminderTime.hour,
              reminderTime.minute,
              'default',
              payload: 'fasting',
              year: reminderTime.year,
              month: reminderTime.month,
              day: reminderTime.day,
            );
          }
        } else if ((nextHijri?.hDay ?? 0) >= 13 &&
            (nextHijri?.hDay ?? 0) <= 15 &&
            !(prefs.getBool('notif_fasting_white_days') ?? true)) {
          // Toggle off: cancel a stale reminder left from when it was on.
          await _cancelSeasonalChain(2500 + dayId);
        }

        // Qiyam — Last Third of Night
        final qiyamMode =
            prefs.getString('adhan_mode_Last_third') ??
            ((prefs.getBool('notif_qiyam') ?? false) ? 'sound' : 'none');
        final firstThirdMode =
            prefs.getString('adhan_mode_First_third') ??
            ((prefs.getBool('notif_first_third') ?? false)
                ? 'silent_notif'
                : 'none');
        final midnightMode =
            prefs.getString('adhan_mode_Midnight') ??
            ((prefs.getBool('notif_midnight') ?? false)
                ? 'silent_notif'
                : 'none');
        if (qiyamMode != 'none' ||
            firstThirdMode != 'none' ||
            midnightMode != 'none') {
          final nextDayTimes = await PrayerService.getPrayerTimesForDateStatic(
            NotificationScheduleHelpers.addCivilDays(targetDate, 1),
          );
          if (nextDayTimes != null) {
            final nightDuration = nextDayTimes.fajr.difference(
              dayTimes.maghrib,
            );
            final lastThird = nextDayTimes.fajr.subtract(
              Duration(seconds: (nightDuration.inSeconds / 3).round()),
            );
            final firstThird = dayTimes.maghrib.add(
              Duration(seconds: (nightDuration.inSeconds / 3).round()),
            );
            final midNight = dayTimes.maghrib.add(
              Duration(seconds: (nightDuration.inSeconds / 2).round()),
            );

            // Last third (Qiyam) — Use date-based ID to prevent duplicate from rapid calls
            if (qiyamMode != 'none' && lastThird.isAfter(now)) {
              await _scheduleNative(
                2550 + targetDate.weekday,
                'قيام الليل',
                'حان وقت ثلث الليل الأخير',
                lastThird.hour,
                lastThird.minute,
                qiyamMode == 'silent_notif' ? 'silent_notif' : 'night_last',
                customSoundName: 'night_last',
                year: lastThird.year,
                month: lastThird.month,
                day: lastThird.day,
              );
            }

            // First third
            if (firstThirdMode != 'none' && firstThird.isAfter(now)) {
              await _scheduleNative(
                2600 + i,
                'ثلث الليل الأول',
                'دخل ثلث الليل الأول',
                firstThird.hour,
                firstThird.minute,
                firstThirdMode == 'silent_notif'
                    ? 'silent_notif'
                    : 'night_first',
                customSoundName: 'night_first',
                year: firstThird.year,
                month: firstThird.month,
                day: firstThird.day,
              );
            }

            // Midnight
            if (midnightMode != 'none' && midNight.isAfter(now)) {
              await _scheduleNative(
                2650 + i,
                'منتصف الليل',
                'حان منتصف الليل',
                midNight.hour,
                midNight.minute,
                midnightMode == 'silent_notif' ? 'silent_notif' : 'night_mid',
                customSoundName: 'night_mid',
                year: midNight.year,
                month: midNight.month,
                day: midNight.day,
              );
            }
          }
        }

        // --- Core Prayers, Sunrise, and Duha are delegated entirely to Native Prayer Engine ---
      }

      // --- Core Prayers: delegated entirely to Native Prayer Engine ---
      // NativePrayerScheduler owns IDs 100-114 (Adhan), 3000-3014 (Pre-Adhan), 5000-5014 (Iqama).
      // Flutter only acts as a configuration bridge — settings are already in FlutterSharedPreferences.
      await _invokeNative('startNativePrayerEngine');

      // Case 38: persist cancels + batch together, bump the nonce
      // once, then ONE native apply. No direct cancelAlarms /
      // scheduleAlarms race with the prefs-watcher flush: native
      // applies cancels first, batch second, engines last, and
      // compare-removes only the values it applied. In a
      // background isolate the invoke fails and the persisted work
      // is flushed natively by the watcher — same contract, one
      // applier either way.
      {
        // Drop replayed alarms the fresh rebuild did not re-arm:
        // they belong to old settings (disabled or retimed) and
        // would otherwise fire once after their cancel applied.
        final staleReplayIds = _replayedBatchIds.difference(_freshBatchIds);
        if (staleReplayIds.isNotEmpty) {
          _batchAlarms.removeWhere(
            (alarm) => staleReplayIds.contains(alarm['id']),
          );
          _deferredCancelIds.addAll(staleReplayIds);
          await _removeActiveAlarmIds(staleReplayIds.toList());
          AppLogger.logEvent(
            'NotificationService',
            'stale_pending_batch_alarms_cancelled',
            {'count': staleReplayIds.length},
          );
        }
        final count = _batchAlarms.length;
        final cancelCount = _deferredCancelIds.length;
        final prefs = await SharedPreferences.getInstance();
        if (_deferredCancelIds.isNotEmpty) {
          // Union with any cancels a previous undelivered rebuild
          // persisted, so none are lost.
          final existing = <int>{..._deferredCancelIds};
          final raw = prefs.getString(_pendingCancelIdsKey);
          if (raw != null && raw.isNotEmpty) {
            try {
              final decoded = jsonDecode(raw);
              if (decoded is List) {
                existing.addAll(decoded.whereType<num>().map((e) => e.toInt()));
              }
            } catch (e, stack) {
              AppLogger.logFailure(
                'NotificationService',
                'pending_cancel_decode_failed',
                e,
                stack,
              );
            }
          }
          await prefs.setString(
            _pendingCancelIdsKey,
            jsonEncode(existing.toList()..sort()),
          );
        }
        if (_batchAlarms.isNotEmpty) {
          await prefs.setString(_pendingBatchKey, jsonEncode(_batchAlarms));
        }
        await prefs.setBool(_nativeRebuildRequestedKey, true);
        int? forceGeneration;
        if (forceTimingSave) {
          _nonceCounter++;
          forceGeneration =
              DateTime.now().microsecondsSinceEpoch + _nonceCounter;
          await prefs.setInt(_nativeForceRebuildGenerationKey, forceGeneration);
        }
        await _bumpNativeWorkNonce(prefs);
        _batchAlarms.clear();
        _deferredCancelIds.clear();
        _replayedBatchIds.clear();
        _freshBatchIds.clear();
        final applied = await _invokeNative('applyPendingNativeWork', {
          'force': forceTimingSave,
          if (forceGeneration != null) 'generation': forceGeneration,
        });
        AppLogger.logEvent(
          'NotificationService',
          applied
              ? 'native_rebuild_apply_succeeded'
              : 'native_rebuild_apply_deferred_to_native_flusher',
          {
            'alarm_count': count,
            'cancel_count': cancelCount,
            'forceTimingSave': forceTimingSave,
          },
        );
        if (forceTimingSave && isUserAction && !applied) {
          // Persisted work will still flush natively, but the caller
          // must not tell the user the timing is saved yet. A
          // background forced rebuild (Hijri/location change) has no
          // channel by design; the persisted generation flushes
          // natively instead of failing the background sync.
          throw StateError('native_timing_rebuild_deferred');
        }
      }

      // Start/Sync the native foreground service to ensure persistent notification & widgets are updated
      await _invokeNative('updatePrayerNotification', {});
    } catch (e, stack) {
      // Log the message AND the stack: error_type alone (_TypeError) cost
      // a full day of diagnosis on the 2026-12-06/07 report.
      AppLogger.logEvent('NotificationService', 'schedule_all_failed', {
        'error_type': e.runtimeType.toString(),
        'error': e.toString(),
        'stack': stack.toString().split('\n').take(6).join(' | '),
      });
      debugPrint("Error in scheduleAll: $e");
      if (forceTimingSave && isUserAction) rethrow;
    } finally {
      _isBatching = false;
    }
  }

  static Future<void> cancelAll({
    bool includeWird = false,
    bool excludeIntervalAlarms = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final activeIdsStrs = prefs.getStringList(_activeAlarmsKey) ?? [];

    List<int> idsToCancel = [];
    var preservedInvalid = 0;
    var preservedNativeAzkar = 0;
    var preservedSalawat = 0;
    var preservedWird = 0;
    var preservedInterval = 0;
    var preservedPrayer = 0;
    for (String idStr in activeIdsStrs) {
      final id = int.tryParse(idStr);
      if (id == null) {
        preservedInvalid++;
        continue;
      }

      // NativeAzkarScheduler owns these IDs; legacy Dart active-ID entries
      // must not cancel them if native rescheduling is unavailable.
      if (id == 1 || id == 3 || id == 4 || id == 5) {
        preservedNativeAzkar++;
        continue;
      }

      // Salawat chain (950) is preserved across scheduleAll (rule 43);
      // scheduleSalawatReminders alone cancels it when disabled or
      // when interval/days/sound change.
      if (id == 950) {
        preservedSalawat++;
        continue;
      }

      // Determine if it's a Wird ID
      bool isWirdId = (id >= 600 && id < 700) || (id >= 100000 && id < 600000);
      if (!includeWird && isWirdId) {
        preservedWird++;
        continue;
      }

      // Determine if it's an interval alarm ID
      bool isIntervalAlarm =
          id == 950 || (id >= 8000 && id < 8500) || (id >= 9000 && id < 9200);
      if (excludeIntervalAlarms && isIntervalAlarm) {
        preservedInterval++;
        continue;
      }

      // Prayer IDs are intentionally excluded in Dart side
      bool isPrayerId =
          (id >= 100 && id <= 114) ||
          (id >= 1000 && id <= 1014) ||
          (id >= 3000 && id <= 3014) ||
          (id >= 4000 && id <= 4014) ||
          (id >= 5000 && id <= 5014) ||
          (id >= 6000 && id <= 6014);
      if (isPrayerId) {
        preservedPrayer++;
        continue;
      }

      idsToCancel.add(id);
    }

    if (idsToCancel.isNotEmpty) {
      // Only drop the ids from the active list when native actually
      // cancelled them: on a background isolate the channel is absent and
      // the old alarms are still live, so they must stay listed for retry.
      final cancelled = await _invokeNative('cancelAlarms', {
        'ids': idsToCancel,
      });
      if (cancelled) {
        await _removeActiveAlarmIds(idsToCancel);
      }
      AppLogger.logEvent('NotificationService', 'cancel_all_completed', {
        'cancelled': cancelled ? idsToCancel.length : 0,
        'deferred': cancelled ? 0 : idsToCancel.length,
        'preservedInvalid': preservedInvalid,
        'preservedNativeAzkar': preservedNativeAzkar,
        'preservedSalawat': preservedSalawat,
        'preservedWird': preservedWird,
        'preservedInterval': preservedInterval,
        'preservedPrayer': preservedPrayer,
        'types': idsToCancel
            .map((id) => NotificationLogPolicy.typeFor(id))
            .toSet()
            .join(','),
        'includeWird': includeWird,
        'excludeIntervalAlarms': excludeIntervalAlarms,
      });
    } else {
      AppLogger.logEvent('NotificationService', 'cancel_all_completed', {
        'cancelled': 0,
        'preservedInvalid': preservedInvalid,
        'preservedNativeAzkar': preservedNativeAzkar,
        'preservedSalawat': preservedSalawat,
        'preservedWird': preservedWird,
        'preservedInterval': preservedInterval,
        'preservedPrayer': preservedPrayer,
        'reason': 'nothing_to_cancel',
      });
    }
  }

  static Future<void> rescheduleAllKhatmaNotifications() async {
    await rescheduleWird();
  }

  static Future<void> cancelKhatmaNotifications(String id) async {
    final cleanId = id.startsWith('khatma_')
        ? id.replaceFirst('khatma_', '')
        : id;
    final prefs = await SharedPreferences.getInstance();
    final ids = <int>[];
    // P3-9: cancel the slot-derived alarms (no allocation on cancel — a
    // khatma being deleted must not burn a fresh slot).
    final slot = prefs.getInt('khatma_alarm_slot_$cleanId');
    if (slot != null && slot >= 0 && slot < _khatmaSlotMax) {
      ids.addAll(List.generate(80, (i) => khatmaIdBaseForSlot(slot) + i));
    }
    ids.addAll(
      List.generate(
        80,
        (i) => (100000 + (_javaStringHashCode(cleanId) % 40000) * 10) + i,
      ),
    );
    ids.addAll(
      List.generate(80, (i) => (100000 + (id.hashCode.abs() % 40000) * 10) + i),
    ); // Legacy cancel
    try {
      final cancelled = await _invokeNative('cancelAlarms', {'ids': ids});
      if (cancelled) {
        await _removeActiveAlarmIds(ids);
      }
      AppLogger.logEvent(
        'NotificationService',
        'khatma_notifications_cancelled',
        {
          'count': ids.length,
          'outcome': cancelled ? 'cancelled' : 'deferred_to_native_flusher',
        },
      );
    } catch (e, stack) {
      AppLogger.logFailure(
        'NotificationService',
        'khatma_notifications_cancel_failed',
        e,
        stack,
        {'count': ids.length},
      );
    }
  }

  static Future<void> rescheduleWird() async {
    final prefs = await SharedPreferences.getInstance();
    final box = await _openWirdBox();

    final List<KhatmaModel> khatmas = [];
    final seenKhatmaIds = <String>{};

    // Primary: read from Hive (new storage after migration)
    if (box != null) {
      for (var key in box.keys) {
        if (key.toString().startsWith('khatma_')) {
          final data = box.get(key);
          if (data != null && data is String) {
            try {
              final k = KhatmaModel.fromJson(jsonDecode(data));
              if (!seenKhatmaIds.add(k.id)) continue;
              khatmas.add(k);
              // Mirror to SharedPreferences so native Kotlin can read it on reboot
              await prefs.setString('khatma_${k.id}', data);
            } catch (e, stack) {
              AppLogger.logFailure(
                'NotificationService',
                'wird_entry_skipped',
                e,
                stack,
                {'reason': 'parse_failed', 'source': 'hive'},
              );
            }
          }
        }
      }
    }

    // Fallback: read from SharedPreferences (pre-migration or edge cases).
    // Only khatma JSON entries count: the alarm-slot bookkeeping keys
    // (khatma_alarm_slot_<id> / khatma_alarm_slot_next) hold ints, and
    // getString on an int throws _TypeError — which used to abort the whole
    // background rebuild (171x schedule_all_failed in one day on
    // 2026-12-06/07). A bad entry must never abort the rebuild, so the
    // read itself is guarded too.
    // Merge the SharedPreferences mirror as well (Hive wins by id):
    // a khatma created/restored while Hive was unavailable must not
    // disappear just because another khatma exists in Hive.
    final keys = prefs.getKeys();
    for (String key in keys) {
      if (!key.startsWith('khatma_')) continue;
      if (key.startsWith('khatma_alarm_slot')) continue;
      try {
        final data = prefs.getString(key);
        if (data != null) {
          final k = KhatmaModel.fromJson(jsonDecode(data));
          if (seenKhatmaIds.add(k.id)) khatmas.add(k);
        }
      } catch (e, stack) {
        AppLogger.logFailure(
          'NotificationService',
          'wird_entry_skipped',
          e,
          stack,
          {'reason': 'parse_failed', 'source': 'shared_preferences'},
        );
      }
    }

    AppLogger.log(
      "NotificationService",
      "rescheduleWird() -> found ${khatmas.length} active khatmas to schedule",
    );

    for (final khatma in khatmas) {
      if (khatma.enableNotifications) {
        await _scheduleKhatmaNotifications(khatma, prefs);
      } else {
        AppLogger.log(
          "NotificationService",
          "Khatma '${khatma.name}' notifications are disabled, skipping.",
        );
      }
    }

    await _invokeNative('rescheduleToday');
  }

  static int _javaStringHashCode(String s) {
    int h = 0;
    for (int i = 0; i < s.length; i++) {
      h = (31 * h + s.codeUnitAt(i)) & 0xFFFFFFFF;
      if (h > 0x7FFFFFFF) h -= 0x100000000;
    }
    return h.abs();
  }

  // ─── Khatma alarm slots (P3-9) ─────────────────────────────────────────
  //
  // Alarm IDs for one khatma used to be derived purely from a hash of its
  // id (hash % 40000) — two khatmas hashing to the same value shared alarm
  // IDs and cross-cancelled each other, and hashes less than 8 apart
  // overlapped too (the live span is 25 ids, the cancel sweep 80, while
  // hash slots were only 10 apart). Each khatma now owns a persistent
  // slot, allocated once and stored in SharedPreferences
  // (khatma_alarm_slot_<cleanId>, counter khatma_alarm_slot_next).
  // Slots are 80 wide so neither the live span (0..24) nor the 80-id
  // cancel sweep can overlap the next slot; the wird range 100000..600000
  // holds 6250 slots — a user will never create that many khatmas.
  // NativeAzkarScheduler.scheduleWird reads the same slot from
  // FlutterSharedPreferences on boot and falls back to the legacy hash
  // base for khatmas that have no slot yet, so Dart and Kotlin agree.
  // Slots are never freed on delete (no reuse bookkeeping needed).
  static const int _khatmaSlotSpan = 80;
  static const int _khatmaSlotMax = 6250;

  static int khatmaIdBaseForSlot(int slot) => 100000 + slot * _khatmaSlotSpan;

  /// Returns the alarm-ID base for [cleanId], allocating a persistent slot
  /// on first use. If the slot space is ever exhausted (6250 khatmas —
  /// practically unreachable), falls back to the legacy hash-derived base
  /// so scheduling still works, self-consistently.
  static Future<int> khatmaIdBaseFor(
    String cleanId,
    SharedPreferences prefs,
  ) async {
    final slotKey = 'khatma_alarm_slot_$cleanId';
    var slot = prefs.getInt(slotKey);
    if (slot == null || slot < 0 || slot >= _khatmaSlotMax) {
      slot = prefs.getInt('khatma_alarm_slot_next') ?? 0;
      if (slot >= _khatmaSlotMax) {
        AppLogger.log(
          'NotificationService',
          'Khatma alarm slot space exhausted — falling back to hash base for $cleanId',
        );
        return 100000 + (_javaStringHashCode(cleanId) % 40000) * 10;
      }
      await prefs.setInt(slotKey, slot);
      await prefs.setInt('khatma_alarm_slot_next', slot + 1);
    }
    return khatmaIdBaseForSlot(slot);
  }

  static Future<void> _scheduleKhatmaNotifications(
    KhatmaModel khatma,
    SharedPreferences prefs,
  ) async {
    final cleanId = khatma.id.startsWith('khatma_')
        ? khatma.id.replaceFirst('khatma_', '')
        : khatma.id;
    // P3-9: persistent per-khatma slot instead of a pure hash base.
    int idBase = await khatmaIdBaseFor(cleanId, prefs);
    final now = DateTime.now();

    // Cancel existing khatma alarms first to avoid duplicates when rescheduleWird is called multiple times.
    // A failed cancel (no channel in a background isolate) is logged, not
    // fatal: scheduling below replaces same-id native alarms.
    final cancelIds = <int>[];
    cancelIds.addAll(List.generate(80, (i) => idBase + i));
    cancelIds.addAll(
      List.generate(
        80,
        (i) => (100000 + (khatma.id.hashCode.abs() % 40000) * 10) + i,
      ),
    );
    await _invokeNative('cancelAlarms', {'ids': cancelIds});

    // حساب ما إذا كان المستخدم متأخراً عن الورد
    final startDay = DateTime(
      khatma.startDate.year,
      khatma.startDate.month,
      khatma.startDate.day,
    );
    final today = DateTime(now.year, now.month, now.day);
    final daysSinceStart = today.difference(startDay).inDays;

    int passedPeriods;
    if (khatma.notificationType == 'prayer') {
      final cp =
          PrayerService().getPrayerTimes()?.currentPrayer() ?? Prayer.none;
      int prayerOffset = 0;
      if (cp == Prayer.dhuhr) {
        prayerOffset = 1;
      } else if (cp == Prayer.asr) {
        prayerOffset = 2;
      } else if (cp == Prayer.maghrib) {
        prayerOffset = 3;
      } else if (cp == Prayer.isha) {
        prayerOffset = 4;
      }
      passedPeriods =
          (daysSinceStart * 5 + prayerOffset - khatma.startPrayerOffset);
    } else {
      passedPeriods = daysSinceStart;
    }
    if (passedPeriods < 0) passedPeriods = 0;
    int delayedWirds = passedPeriods - khatma.currentWirdIndex;
    String bodyPrefix = delayedWirds > 0
        ? "⚠️ أنت متأخر بمقدار $delayedWirds ورد .. "
        : (delayedWirds < 0
              ? "🌟 أنت متقدم بمقدار ${-delayedWirds} ورد .. "
              : "");

    // Encode current wird page range into the payload for precise deep-link navigation
    final wirdIdx = khatma.currentWirdIndex.clamp(0, khatma.wirds.length - 1);
    final currentWird = khatma.wirds.isNotEmpty ? khatma.wirds[wirdIdx] : null;
    final startPage = currentWird?.startPage ?? 1;
    final endPage = currentWird?.endPage ?? 604;
    final payload = "khatma_${khatma.id}_${wirdIdx}_${startPage}_$endPage";
    final pageInfo = currentWird != null ? " (ص$startPage–$endPage)" : "";

    if (khatma.notificationType == 'daily') {
      int hour = 20; // Default 8 PM
      int minute = 0;

      if (khatma.dailyTime != null && khatma.dailyTime!.contains(":")) {
        final parts = khatma.dailyTime!.split(":");
        if (parts.isNotEmpty && parts[0].trim().isNotEmpty) {
          final h = int.tryParse(parts[0].trim());
          if (h != null && h >= 0 && h <= 23) {
            hour = h;
          }
        }
        if (parts.length > 1 && parts[1].trim().isNotEmpty) {
          final m = int.tryParse(parts[1].trim());
          if (m != null && m >= 0 && m <= 59) {
            minute = m;
          }
        }
      }

      for (int i = 0; i < 3; i++) {
        // Schedule for next 3 days
        final t = DateTime(now.year, now.month, now.day + i, hour, minute);
        if (t.isAfter(now)) {
          final scheduledId = idBase + i;
          final queuedOrScheduled = await _scheduleNative(
            scheduledId,
            "ورد ${khatma.name}",
            "$bodyPrefixحان وقت وردك اليومي$pageInfo",
            t.hour,
            t.minute,
            "ibad_al_rahmann_tone",
            year: t.year,
            month: t.month,
            day: t.day,
            payload: payload,
            customSoundName: "ibad_al_rahmann_tone",
          );
          _logWirdAlarm(
            scheduledId,
            'at ${t.toIso8601String()} (daily)',
            queuedOrScheduled,
          );
        }
      }
    } else if (khatma.notificationType == 'prayer') {
      for (int i = 0; i < 3; i++) {
        final targetDate = NotificationScheduleHelpers.addCivilDays(now, i);
        final dayTimes = await PrayerService.getPrayerTimesForDateStatic(
          targetDate,
        );
        if (dayTimes == null) continue;

        final prayers = {
          'الفجر': dayTimes.fajr,
          'الظهر': dayTimes.dhuhr,
          'العصر': dayTimes.asr,
          'المغرب': dayTimes.maghrib,
          'العشاء': dayTimes.isha,
        };

        int prayerIdx = 0;
        for (final entry in prayers.entries) {
          final name = entry.key;
          final time = entry.value;
          final offsetMinutes =
              khatma.notificationOffsetMinutesMap?[name] ??
              khatma.notificationOffsetMinutes;
          final t = time.add(Duration(minutes: offsetMinutes));
          if (t.isAfter(now)) {
            final scheduledId = idBase + (i * 10) + prayerIdx;
            final queuedOrScheduled = await _scheduleNative(
              scheduledId,
              "ورد ${khatma.name}",
              "$bodyPrefixحان وقت وردك بعد صلاة $name$pageInfo",
              t.hour,
              t.minute,
              "ibad_al_rahmann_tone",
              year: t.year,
              month: t.month,
              day: t.day,
              payload: payload,
              customSoundName: "ibad_al_rahmann_tone",
            );
            _logWirdAlarm(
              scheduledId,
              'after $name at ${t.toIso8601String()}',
              queuedOrScheduled,
            );
          }
          prayerIdx++;
        }
      }
    }
  }

  static Future<void> _cancelSeasonalChain(int id) async {
    // Never let a failed cancel abort the whole rebuild: in a background
    // isolate the channel is absent, and the chain simply stays as-is until
    // a foreground rebuild can cancel it.
    final cancelled = await _invokeNative('cancelAlarms', {
      'ids': [id],
    });
    if (cancelled) {
      await _removeActiveAlarmIds([id]);
    }
    AppLogger.logEvent(
      'NotificationService',
      cancelled ? 'alarm_cancelled' : 'alarm_cancel_deferred',
      {
        'alarmId': id,
        'type': NotificationLogPolicy.typeFor(id),
        'reason': 'seasonal_chain_reschedule',
      },
    );
  }

  static Future<void> scheduleTakbeerat(
    PrayerTimes times, {
    @visibleForTesting DateTime? nowOverride,
  }) async {
    final now = nowOverride ?? DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    final hijri = PrayerService.getNotificationHijriForDate(now);
    // User-configurable range (decision #1): ten days only (1-10) or all
    // 13 days including Tashreeq (1-13). Default 'ten' = current behaviour.
    final range = prefs.getString('takbeerat_range') ?? 'ten';
    final endDay = range == 'thirteen' ? 13 : 10;
    if (hijri == null ||
        hijri.hMonth != 12 ||
        hijri.hDay < 1 ||
        hijri.hDay > endDay) {
      await _cancelSeasonalChain(9000);
      return;
    }
    final lastDay = DateTime(
      now.year,
      now.month,
      now.day + endDay - hijri.hDay,
    );
    final lastTimes = await PrayerService.getPrayerTimesForDateStatic(lastDay);
    if (lastTimes == null || !lastTimes.maghrib.isAfter(now)) {
      await _cancelSeasonalChain(9000);
      return;
    }
    final interval = NotificationScheduleHelpers.intervalMinutesFromPreference(
      prefs.getInt('takbeerat_interval_hours') ?? 2,
    );
    final offset = (prefs.getInt('takbeerat_offset') ?? 0).clamp(0, 5);
    final slot = now.add(Duration(minutes: offset, seconds: 2));
    if (!slot.isBefore(lastTimes.maghrib)) return;
    await _scheduleNative(
      9000,
      'تكبيرات عشر ذي الحجة',
      'الله أكبر الله أكبر الله أكبر، لا إله إلا الله، الله أكبر الله أكبر ولله الحمد',
      slot.hour,
      slot.minute,
      'eid_takbeerat',
      payload: 'home',
      year: slot.year,
      month: slot.month,
      day: slot.day,
      intervalMinutes: interval,
      seasonEndEpoch: lastTimes.maghrib.millisecondsSinceEpoch,
    );
  }

  static Future<void> scheduleEidFitrTakbeerat(
    PrayerTimes times, {
    @visibleForTesting DateTime? nowOverride,
  }) async {
    final now = nowOverride ?? DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    final hijri = PrayerService.getNotificationHijriForDate(now);
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final next = PrayerService.getNotificationHijriForDate(tomorrow);
    final isNight = NotificationScheduleHelpers.isEidFitrNight(
      hijriMonth: hijri?.hMonth ?? 0,
      hijriDay: hijri?.hDay ?? 0,
      nextHijriMonth: next?.hMonth ?? 0,
      nextHijriDay: next?.hDay ?? 0,
    );
    final isDay = NotificationScheduleHelpers.isEidFitrDay(
      hijriMonth: hijri?.hMonth ?? 0,
      hijriDay: hijri?.hDay ?? 0,
    );
    if (!isNight && !isDay) {
      await _cancelSeasonalChain(9100);
      return;
    }
    final eidDate = isDay ? now : tomorrow;
    final eidTimes = await PrayerService.getPrayerTimesForDateStatic(eidDate);
    if (eidTimes == null) return;
    final hour = prefs.getInt('eid_fitr_hour');
    final minute = prefs.getInt('eid_fitr_minute');
    final validClock =
        hour != null &&
        minute != null &&
        hour >= 0 &&
        hour < 24 &&
        minute >= 0 &&
        minute < 60;
    final end = validClock
        ? DateTime(eidDate.year, eidDate.month, eidDate.day, hour, minute)
        : eidTimes.sunrise.add(
            Duration(
              minutes: prefs.getInt('eid_prayer_minutes_after_sunrise') ?? 30,
            ),
          );
    final start = isNight && times.maghrib.isAfter(now)
        ? times.maghrib
        : now.add(const Duration(seconds: 2));
    if (!end.isAfter(start)) {
      await _cancelSeasonalChain(9100);
      return;
    }
    await _scheduleNative(
      9100,
      'تكبيرات العيد',
      'الله أكبر الله أكبر الله أكبر، لا إله إلا الله، الله أكبر الله أكبر ولله الحمد',
      start.hour,
      start.minute,
      'eid_takbeerat',
      payload: 'home',
      year: start.year,
      month: start.month,
      day: start.day,
      intervalMinutes: NotificationScheduleHelpers.intervalMinutes(
        prefs.getInt('eid_fitr_takbeer_interval') ?? 15,
      ),
      seasonEndEpoch: end.millisecondsSinceEpoch,
    );
  }

  static Future<void> scheduleSalawatReminders(
    int intervalMinutes,
    List<int> days,
  ) async {
    days = days.where((day) => day >= 1 && day <= 7).toSet().toList();
    final prefs = await SharedPreferences.getInstance();
    final soundName =
        prefs.getString('salawat_periodic_sound') ?? 'saly_3ala_mo7amad';

    // Rule 43: preserve the running 950 chain unless interval, days,
    // or sound changed. Cancelling + re-arming on every scheduleAll
    // restarted the interval from "now" (drift + an immediate salawat
    // after app opens). cancelAll also preserves 950 as an interval
    // alarm, so a preserved chain is still actually armed.
    final fingerprint = NotificationScheduleHelpers.salawatChainFingerprint(
      intervalMinutes: intervalMinutes,
      days: days,
      soundName: soundName,
    );
    final shouldReset = NotificationScheduleHelpers.shouldResetSalawatChain(
      intervalMinutes: intervalMinutes,
      days: days,
      soundName: soundName,
      previousFingerprint: prefs.getString('salawat_chain_fingerprint'),
      chainArmed: prefs.getBool('salawat_chain_armed') ?? false,
    );
    if (!shouldReset) {
      AppLogger.logEvent('NotificationService', 'salawat_chain_preserved', {
        'interval_minutes': intervalMinutes,
        'days': days.join(','),
      });
      return;
    }
    // Disabled and already disarmed with no fingerprint: the chain was
    // cancelled on the transition (or the ids are already persisted for
    // the native flusher). Re-cancelling 501 ids on every background
    // rebuild only flooded the log with salawat_cancel_failed
    // (2026-12-23) and never applied without a channel.
    if ((intervalMinutes <= 0 || days.isEmpty) &&
        prefs.getString('salawat_chain_fingerprint') == null &&
        !(prefs.getBool('salawat_chain_armed') ?? false) &&
        (prefs.getBool('salawat_legacy_cancel_done_v1') ?? false)) {
      return;
    }

    final List<int> cancelIds = [950, ...List.generate(500, (i) => 8000 + i)];
    // A failed cancel must not abort the rebuild (background isolates have
    // no channel). Scheduling below is still safe: the native side replaces
    // an existing alarm with the same id instead of duplicating it.
    final salawatCancelled = await _invokeNative('cancelAlarms', {
      'ids': cancelIds,
    });
    if (!salawatCancelled) {
      AppLogger.logEvent('NotificationService', 'salawat_cancel_failed', {
        'alarm_count': cancelIds.length,
      });
    }
    if (intervalMinutes <= 0 || days.isEmpty) {
      await prefs.remove('salawat_chain_fingerprint');
      await prefs.setBool('salawat_chain_armed', false);
      // Cancel applied now, or ids persisted for the native flusher —
      // either way it must not repeat on every rebuild.
      await prefs.setBool('salawat_legacy_cancel_done_v1', true);
      return;
    }

    DateTime now = DateTime.now();
    DateTime targetDate = now.add(const Duration(seconds: 5));

    bool isAllowedToday = days.contains(now.weekday);
    if (!isAllowedToday) {
      int daysUntilNext = 1;
      while (!days.contains(((now.weekday + daysUntilNext - 1) % 7) + 1)) {
        daysUntilNext++;
      }
      targetDate = DateTime(now.year, now.month, now.day + daysUntilNext, 6, 0);
    }

    await _scheduleNative(
      950,
      'الصلاة على النبي ﷺ',
      'اللهم صلِّ وسلم على نبينا محمد',
      targetDate.hour,
      targetDate.minute,
      soundName,
      payload: 'salawat',
      year: targetDate.year,
      month: targetDate.month,
      day: targetDate.day,
      intervalMinutes: intervalMinutes,
      allowedDays: days.join(','),
      customSoundName: soundName,
    );
    await prefs.setString('salawat_chain_fingerprint', fingerprint);
    await prefs.setBool('salawat_chain_armed', true);
  }

  static Future<void> scheduleEidAlert(
    int id,
    String title,
    String body,
    DateTime time, {
    String sound = 'default',
  }) async {
    await _scheduleNative(
      id,
      title,
      body,
      time.hour,
      time.minute,
      sound,
      year: time.year,
      month: time.month,
      day: time.day,
    );
  }

  static Future<void> scheduleRamadanAlert(
    int id,
    String title,
    String body,
    DateTime time, {
    String sound = 'default',
    String? customSoundName,
  }) async {
    await _scheduleNative(
      id,
      title,
      body,
      time.hour,
      time.minute,
      sound,
      payload: 'fasting',
      year: time.year,
      month: time.month,
      day: time.day,
      customSoundName: customSoundName,
    );
  }

  static Future<void> scheduleArafahForDate(
    PrayerTimes times,
    DateTime now,
    int indexOffset,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final suhoorMins = prefs.getInt('suhoor_minutes_before') ?? 60;
    final iftarMins = prefs.getInt('iftar_minutes_before') ?? 30;

    final suhoorTime = times.fajr.subtract(Duration(minutes: suhoorMins));
    final iftarTime = times.maghrib.subtract(Duration(minutes: iftarMins));
    // Use IDs 410+i and 400+i to override regular suhoor/iftar
    if (suhoorTime.isAfter(now)) {
      await scheduleRamadanAlert(
        410 + indexOffset,
        "سحور يوم عرفة",
        "باقي $suhoorMins دقيقة على الفجر — تذكير بالسحور",
        suhoorTime,
        customSoundName: "time_suhoor",
      );
    }
    if (iftarTime.isAfter(now)) {
      await scheduleRamadanAlert(
        400 + indexOffset,
        "إفطار يوم عرفة",
        "باقي $iftarMins دقيقة على المغرب — تقبل الله صيامكم",
        iftarTime,
        customSoundName: "pre_iftar",
      );
    }
  }

  static Future<void> scheduleArafah(PrayerTimes times) async {
    await scheduleArafahForDate(times, DateTime.now(), 0);
  }

  /// 'Scheduled' is only claimed once the alarm really reached native code.
  /// While batching, the alarm is only queued for the end-of-rebuild flush,
  /// so the log says so; the flush itself logs success/failure with the
  /// count. A failed immediate schedule logs an error event instead.
  static void _logWirdAlarm(int id, String when, bool queuedOrScheduled) {
    if (!queuedOrScheduled) {
      AppLogger.logEvent('NotificationService', 'wird_alarm_schedule_failed', {
        'alarm_id': id,
        'when': when,
      });
      return;
    }
    if (_isBatching) {
      AppLogger.logEvent('NotificationService', 'wird_alarm_queued', {
        'alarm_id': id,
        'when': when,
      });
      return;
    }
    AppLogger.logEvent('NotificationService', 'wird_alarm_scheduled', {
      'alarm_id': id,
      'when': when,
    });
  }

  /// Returns true when the alarm was queued (batching) or really scheduled
  /// (immediate mode), false when the native call failed. Never throws for a
  /// missing channel: background isolates have none, and the caller — not a
  /// swallowed exception — decides what the log may claim.
  static Future<bool> _scheduleNative(
    int id,
    String title,
    String body,
    int hour,
    int minute,
    String soundName, {
    String? payload,
    int year = -1,
    int month = -1,
    int day = -1,
    int intervalMinutes = 0,
    String? customSoundName,
    String? allowedDays,
    int? seasonEndEpoch,
  }) async {
    try {
      String? audioPath;
      // Only genuinely downloadable/custom sounds live under adhans/.
      // Bundled/default sounds resolve from res/raw natively; checking
      // adhans/ for them logged 79 false incomplete downloads in one
      // rebuild (default / ibad_al_rahmann_tone / saly_3ala_mo7amad).
      if (!isBundledNotificationSound(soundName)) {
        final dir = await getApplicationSupportDirectory();
        final file = File("${dir.path}/adhans/$soundName.mp3");
        if (await file.exists()) {
          audioPath = file.path;
        } else {
          AppLogger.logEvent('NotificationService', 'audio_source_fallback', {
            'alarm_id': id,
            'sound': soundName,
            'reason': 'downloaded_file_missing',
          });
        }
      }
      final Map<String, dynamic> alarmData = {
        'id': id,
        'title': title,
        'body': body,
        'hour': hour,
        'minute': minute,
        'sound': soundName,
        'audioPath': audioPath,
        'payload': payload,
        'year': year,
        'month': month,
        'day': day,
        'intervalMinutes': intervalMinutes,
        if (customSoundName != null) 'custom_sound_name': customSoundName,
        if (allowedDays != null) 'allowed_days': allowedDays,
        if (seasonEndEpoch != null) 'season_end_epoch': seasonEndEpoch,
      };
      final nextDate = (year > 0 && month > 0 && day > 0)
          ? DateTime(year, month, day, hour, minute)
          : null;
      final nextAt =
          nextDate?.toIso8601String() ??
          'next $hour:${minute.toString().padLeft(2, '0')}';
      if (_isBatching) {
        // Arafah overrides regular fasting alarms with the same identifier.
        final replacedExisting = _batchAlarms.any((alarm) => alarm['id'] == id);
        _batchAlarms.removeWhere((alarm) => alarm['id'] == id);
        _batchAlarms.add(alarmData);
        _freshBatchIds.add(id);
        await _addActiveAlarmId(id);
        AppLogger.logEvent('NotificationSchedule', 'queued', {
          'alarm_id': id,
          'type': NotificationLogPolicy.typeFor(
            id,
            payload: payload,
            title: title,
          ),
          'payload': payload ?? 'home',
          'next': nextAt,
          'next_epoch': nextDate?.millisecondsSinceEpoch ?? -1,
          'interval_minutes': intervalMinutes,
          'allowed_days': allowedDays ?? 'all',
          'season_end_epoch': seasonEndEpoch ?? -1,
          'sound': soundName,
          'replaced_existing': replacedExisting,
        });
        return true;
      }
      String nativeOutcome = 'failed';
      try {
        final result = await _platform.invokeMethod('scheduleAlarm', alarmData);
        nativeOutcome = result?.toString() ?? 'unknown';
      } on MissingPluginException {
        nativeOutcome = 'native_channel_unavailable';
      }
      final scheduled = nativeOutcome.startsWith('scheduled');
      AppLogger.logEvent(
        'NotificationSchedule',
        scheduled ? 'scheduled' : 'schedule_failed',
        {
          'alarm_id': id,
          'type': NotificationLogPolicy.typeFor(
            id,
            payload: payload,
            title: title,
          ),
          'payload': payload ?? 'home',
          'next': nextAt,
          'next_epoch': nextDate?.millisecondsSinceEpoch ?? -1,
          'interval_minutes': intervalMinutes,
          'allowed_days': allowedDays ?? 'all',
          'season_end_epoch': seasonEndEpoch ?? -1,
          'native_outcome': nativeOutcome,
          'sound': soundName,
        },
      );
      if (scheduled) {
        await _addActiveAlarmId(id);
      }
      return scheduled;
    } catch (e, stack) {
      AppLogger.logFailure(
        'NotificationService',
        'native_schedule_failed',
        e,
        stack,
        {'alarm_id': id},
      );
      return false;
    }
  }

  static Future<void> schedulePrayerNotifications(
    PrayerTimes times, {
    bool isUserAction = false,
    bool forceTimingSave = false,
  }) async => scheduleAll(
    times,
    isUserAction: isUserAction,
    forceTimingSave: forceTimingSave,
  );
}
