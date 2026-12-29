import 'package:flutter/services.dart';

import 'app_logger.dart';

/// Result of the native adhan/iqama armed-state check.
///
/// Truth is the ARMED exact flags native reports, never the current
/// permission alone: after exact access is granted, alarms armed
/// inexactly before the grant stay inexact until a forced rebuild
/// lands, and the banner/toast must keep saying so until then.
class ExactAlarmCheckResult {
  const ExactAlarmCheckResult({
    required this.missing,
    required this.inexact,
    required this.iqamaMissing,
    required this.iqamaInexact,
    required this.exactAccess,
    required this.rescheduled,
    required this.failed,
  });

  const ExactAlarmCheckResult.failed()
    : missing = const [],
      inexact = const [],
      iqamaMissing = const [],
      iqamaInexact = const [],
      exactAccess = false,
      rescheduled = false,
      failed = true;

  final List<int> missing;
  final List<int> inexact;
  final List<int> iqamaMissing;
  final List<int> iqamaInexact;
  final bool exactAccess;
  final bool rescheduled;
  final bool failed;

  bool get healthy =>
      !failed &&
      missing.isEmpty &&
      inexact.isEmpty &&
      iqamaMissing.isEmpty &&
      iqamaInexact.isEmpty;

  bool get hasInexact => inexact.isNotEmpty || iqamaInexact.isNotEmpty;
  bool get hasMissing => missing.isNotEmpty || iqamaMissing.isNotEmpty;

  /// Toast text that matches the verified armed state. Success is
  /// claimed only when every enabled adhan AND iqama alarm is
  /// present and armed exactly.
  String get toastMessage {
    if (failed) return 'تعذّر فحص المنبهات — تحقق من السجل';
    if (healthy) {
      return rescheduled
          ? 'تمت إعادة جدولة منبهات الأذان والإقامة بدقة'
          : 'منبهات الأذان والإقامة مجدولة بدقة';
    }
    final parts = <String>[
      if (missing.isNotEmpty) 'أذان مفقود (${missing.join('، ')})',
      if (iqamaMissing.isNotEmpty) 'إقامة مفقودة (${iqamaMissing.join('، ')})',
      if (inexact.isNotEmpty) 'أذان غير دقيق (${inexact.join('، ')})',
      if (iqamaInexact.isNotEmpty)
        'إقامة غير دقيقة (${iqamaInexact.join('، ')})',
    ];
    return 'ما زالت بعض المنبهات غير سليمة: ${parts.join('، ')} — '
        'تحقق من إذن المنبهات الدقيقة';
  }

  bool get toastIsError => !healthy;

  static List<int> _parseIds(Object? raw) => raw is List
      ? raw
            .map((e) => e is int ? e : int.tryParse(e.toString()) ?? -1)
            .where((id) => id >= 0)
            .toList()
      : <int>[];

  factory ExactAlarmCheckResult.fromAnswer(Object? answer) {
    if (answer is! Map) {
      return ExactAlarmCheckResult(
        missing: _parseIds(answer),
        inexact: const [],
        iqamaMissing: const [],
        iqamaInexact: const [],
        exactAccess: false,
        rescheduled: false,
        failed: false,
      );
    }
    return ExactAlarmCheckResult(
      missing: _parseIds(answer['missing']),
      inexact: _parseIds(answer['inexact']),
      iqamaMissing: _parseIds(answer['iqamaMissing']),
      iqamaInexact: _parseIds(answer['iqamaInexact']),
      exactAccess: answer['exactAccess'] == true,
      rescheduled: answer['rescheduled'] == true,
      failed: false,
    );
  }
}

/// Force a native prayer-alarm rebuild (no debounce) and return the
/// verified armed state after it. Called the moment exact-alarm
/// access is granted, so the grant takes effect on the already-armed
/// alarms instead of waiting for midnight/app-open.
Future<ExactAlarmCheckResult> forceRescheduleAfterExactGrant({
  MethodChannel channel = const MethodChannel(
    'app.ibad_al_rahmann/native_notifications',
  ),
}) async {
  try {
    final answer = await channel.invokeMethod('forceReschedulePrayerAlarms');
    final result = ExactAlarmCheckResult.fromAnswer(answer);
    AppLogger.logEvent('ExactAlarm', 'force_reschedule_finished', {
      'missing': result.missing.join(','),
      'inexact': result.inexact.join(','),
      'iqamaMissing': result.iqamaMissing.join(','),
      'iqamaInexact': result.iqamaInexact.join(','),
      'exactAccess': result.exactAccess,
      'rescheduled': result.rescheduled,
      'failed': result.failed,
    });
    return result;
  } catch (error, stack) {
    AppLogger.logFailure('ExactAlarm', 'force_reschedule_failed', error, stack);
    return const ExactAlarmCheckResult.failed();
  }
}
