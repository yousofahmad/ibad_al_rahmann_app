import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';

class BackgroundService {
  static const _channel = MethodChannel(
    'app.ibad_al_rahmann/native_notifications',
  );

  static Future<void> init() async {}

  // دالة الجدولة
  static Future<void> scheduleAlarm({
    required int id,
    required int hour,
    required int minute,
    required String soundName,
  }) async {
    try {
      final outcome = await _channel.invokeMethod<String>('scheduleAlarm', {
        'id': id,
        'hour': hour,
        'minute': minute,
        'soundName': soundName,
      });
      AppLogger.logEvent('BackgroundService', 'alarm_schedule_result', {
        'alarmId': id,
        'outcome': outcome ?? 'unknown',
      });
    } catch (e, stack) {
      AppLogger.logFailure(
        'BackgroundService',
        'alarm_schedule_failed',
        e,
        stack,
        {'alarmId': id},
      );
    }
  }

  // دالة إلغاء المنبه
  static Future<void> cancelAlarm(int id) async {
    try {
      await _channel.invokeMethod('cancelAlarm', {'id': id});
      AppLogger.logEvent('BackgroundService', 'alarm_cancelled', {
        'alarmId': id,
        'reason': 'background_service',
      });
    } catch (e, stack) {
      AppLogger.logFailure(
        'BackgroundService',
        'alarm_cancel_failed',
        e,
        stack,
        {'alarmId': id},
      );
    }
  }

  // ── Log helpers ──────────────────────────────────────────────────────────

  /// يُعيد آخر [lines] سطراً من ملف اللوغ النيتيف
  static Future<String> getNativeLog({int lines = 300}) async {
    try {
      final result = await _channel.invokeMethod<String>('getNativeLog', {
        'lines': lines,
      });
      return result ?? '(فارغ)';
    } catch (e, stack) {
      AppLogger.logFailure(
        'BackgroundService',
        'native_log_read_failed',
        e,
        stack,
      );
      return '❌ خطأ في قراءة اللوغ: ${e.runtimeType}';
    }
  }

  /// يمسح ملف اللوغ النيتيف
  static Future<void> clearNativeLog() async {
    try {
      await _channel.invokeMethod('clearNativeLog');
      AppLogger.logEvent('BackgroundService', 'native_log_cleared');
    } catch (e, stack) {
      AppLogger.logFailure(
        'BackgroundService',
        'native_log_clear_failed',
        e,
        stack,
      );
    }
  }

  /// يُعيد مسار ملف اللوغ على الجهاز
  static Future<String?> getNativeLogPath() async {
    try {
      return await _channel.invokeMethod<String>('getNativeLogPath');
    } catch (e, stack) {
      AppLogger.logFailure(
        'BackgroundService',
        'native_log_path_failed',
        e,
        stack,
      );
      return null;
    }
  }

  // ── Battery diagnostics (Dec 9 2026, Yousef) ──────────────────────────
  // Battery level + charging state, so a diagnostic report can tell a dead
  // phone apart from an app bug. Same "Battery: 23% charging=false" format
  // the native log lines use (see BatteryInfo.kt).

  /// The one battery format, shared by the report header and log lines.
  @visibleForTesting
  static String formatBatteryInfo(Map<String, dynamic>? info) {
    final level = info?['level'];
    final charging = info?['charging'];
    if (level is! int || level < 0 || level > 100 || charging is! bool) {
      return 'Battery: unknown';
    }
    return 'Battery: $level% charging=$charging';
  }

  /// يُعيد نص البطارية بصيغة موحّدة، أو "Battery: unknown" عند تعذّر القراءة.
  static Future<String> getBatteryInfo() async {
    try {
      final info = await _channel
          .invokeMapMethod<String, dynamic>('getBatteryInfo')
          .timeout(const Duration(seconds: 3));
      return formatBatteryInfo(info);
    } catch (_) {
      return 'Battery: unknown';
    }
  }
}
