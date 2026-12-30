import 'dart:async';
import 'dart:ui';

import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'egyptian_hijri_sync.dart';
import 'app_logger.dart';

/// Posts the anti-spam-gated "needs internet" notice when the annual
/// ESA table cannot be pulled offline. The sync engine decides WHEN
/// (once per target year, then weekly at most); this only posts it.
/// Direct plugin use (not NotificationService) keeps this background
/// entry-point file free of the prayer/notification import cycle.
void wireEsaInternetNotice() {
  EgyptianHijriSync.instance.esaInternetNotice = (targetYear) async {
    final plugin = FlutterLocalNotificationsPlugin();
    await plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_hijri'),
      ),
    );
    final androidPlugin = plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        'hijri_updates_channel',
        'تحديثات التاريخ الهجري',
        description: 'تنبيهات تحديث جدول الهيئة المصرية العامة للمساحة',
        importance: Importance.defaultImportance,
      ),
    );
    await plugin.show(
      id: 888004,
      title: 'جدول التاريخ الهجري الجديد',
      body:
          'محتاج إنترنت عشان نحدّث جدول سنة $targetYear من الهيئة '
          'المصرية العامة للمساحة. هنحاول تاني تلقائيًا.',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'hijri_updates_channel',
          'تحديثات التاريخ الهجري',
          icon: 'ic_stat_hijri',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
      ),
    );
    AppLogger.logEvent('HijriSyncScheduler', 'esa_internet_notice_posted', {
      'year': targetYear,
      'notificationId': 888004,
      'channel': 'hijri_updates_channel',
    });
  };
  // Month-end failure notice: day 29/30 with no verified Dar Al-Ifta
  // value for today. The sync engine gates it to once per civil day;
  // this only posts it, on the same channel as the ESA notice.
  EgyptianHijriSync
      .instance
      .monthEndFailureNotice = (civilDate, hijriDay) async {
    final plugin = FlutterLocalNotificationsPlugin();
    await plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_hijri'),
      ),
    );
    final androidPlugin = plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        'hijri_updates_channel',
        'تحديثات التاريخ الهجري',
        description: 'تنبيهات تحديث جدول الهيئة المصرية العامة للمساحة',
        importance: Importance.defaultImportance,
      ),
    );
    await plugin.show(
      id: 888005,
      title: 'تعذّر تأكيد نهاية الشهر الهجري',
      body:
          'لسه مقدرناش نتحقق من تاريخ دار الإفتاء لليوم، فنهاية الشهر '
          'الهجري غير مؤكدة. هنحاول تاني تلقائيًا كل ساعة، والتاريخ '
          'المعروض حاليًا من جدول الهيئة.',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'hijri_updates_channel',
          'تحديثات التاريخ الهجري',
          icon: 'ic_stat_hijri',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
      ),
    );
    AppLogger.logEvent('HijriSyncScheduler', 'hijri_month_end_notice_posted', {
      'civilDate': civilDate,
      'hijriDay': hijriDay,
      'notificationId': 888005,
      'channel': 'hijri_updates_channel',
    });
  };
}

/// Calendar-only task, deliberately separate from prayer alarms and their IDs.
const int egyptianHijriSyncAlarmId = 874321;

/// Fixed night update (00:30 Cairo, retry 01:30): refreshes BOTH Dar
/// Al-Ifta and the Survey Authority for the new civil day, so the midnight
/// notification scheduling sees fresh values. Distinct from the 6h periodic
/// best-effort alarm (874321): these are exact wakeup one-shots, re-armed
/// after every run.
const int egyptianHijriNightUpdateAlarmId = 874330;
const int egyptianHijriNightUpdateRetryAlarmId = 874331;

/// Hourly retry chain: when the 00:30/01:30 check finds Dar Al-Ifta not
/// updated yet (unchanged value) or unreachable, re-check every hour
/// until a fresh value for the civil day is verified (Yousef, Dec 30
/// 2026). Each hourly run re-arms the next one only while incomplete.
const int egyptianHijriHourlyRetryAlarmId = 874332;

@pragma('vm:entry-point')
Future<void> egyptianHijriNightUpdateCallback() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await AppLogger.init();
  wireEsaInternetNotice();
  final stopwatch = Stopwatch()..start();
  AppLogger.logEvent('HijriSyncScheduler', 'night_update_started', {
    'scheduledFor': '00:30',
    'startedAt': DateTime.now().toIso8601String(),
  });
  try {
    final outcome = await EgyptianHijriSync.instance.runNightUpdate(
      trigger: 'night_update_0030',
    );
    AppLogger.logEvent('HijriSyncScheduler', 'night_update_finished', {
      'scheduledFor': '00:30',
      'outcome': outcome.needsRetry ? 'needs_retry_0130' : 'complete',
      'civilDate': outcome.civilDate,
      'darFresh': outcome.darFresh,
      'surveyAvailable': outcome.surveyAvailable,
      'durationMs': stopwatch.elapsedMilliseconds,
    });
    if (outcome.needsRetry) {
      await EgyptianHijriSyncRunner.armHourlyRetry();
    }
  } catch (error) {
    AppLogger.logEvent('HijriSyncScheduler', 'night_update_failed', {
      'scheduledFor': '00:30',
      'reason': 'exception_${error.runtimeType}',
      'durationMs': stopwatch.elapsedMilliseconds,
    });
  } finally {
    await EgyptianHijriSyncRunner.armNightUpdate();
  }
}

@pragma('vm:entry-point')
Future<void> egyptianHijriHourlyRetryCallback() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await AppLogger.init();
  wireEsaInternetNotice();
  final stopwatch = Stopwatch()..start();
  AppLogger.logEvent('HijriSyncScheduler', 'hourly_retry_started', {
    'startedAt': DateTime.now().toIso8601String(),
  });
  try {
    final outcome = await EgyptianHijriSync.instance
        .runNightUpdateRetryIfNeeded();
    if (outcome == null) {
      AppLogger.logEvent('HijriSyncScheduler', 'hourly_retry_finished', {
        'outcome': 'complete',
        'reason': 'fresh_dar_and_survey_present',
        'durationMs': stopwatch.elapsedMilliseconds,
      });
    } else {
      AppLogger.logEvent('HijriSyncScheduler', 'hourly_retry_finished', {
        'outcome': outcome.needsRetry ? 'still_incomplete' : 'complete',
        'civilDate': outcome.civilDate,
        'darFresh': outcome.darFresh,
        'surveyAvailable': outcome.surveyAvailable,
        'durationMs': stopwatch.elapsedMilliseconds,
      });
      if (outcome.needsRetry) {
        await EgyptianHijriSyncRunner.armHourlyRetry();
      }
    }
  } catch (error) {
    AppLogger.logEvent('HijriSyncScheduler', 'hourly_retry_failed', {
      'reason': 'exception_${error.runtimeType}',
      'durationMs': stopwatch.elapsedMilliseconds,
    });
    await EgyptianHijriSyncRunner.armHourlyRetry();
  } finally {
    await EgyptianHijriSyncRunner.armNightUpdate();
  }
}

@pragma('vm:entry-point')
Future<void> egyptianHijriNightUpdateRetryCallback() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await AppLogger.init();
  wireEsaInternetNotice();
  final stopwatch = Stopwatch()..start();
  AppLogger.logEvent('HijriSyncScheduler', 'night_update_started', {
    'scheduledFor': '01:30',
    'startedAt': DateTime.now().toIso8601String(),
  });
  try {
    final outcome = await EgyptianHijriSync.instance
        .runNightUpdateRetryIfNeeded();
    if (outcome == null) {
      AppLogger.logEvent('HijriSyncScheduler', 'night_update_finished', {
        'scheduledFor': '01:30',
        'outcome': 'skipped',
        'reason': 'fresh_dar_and_survey_present',
        'durationMs': stopwatch.elapsedMilliseconds,
      });
    } else {
      AppLogger.logEvent('HijriSyncScheduler', 'night_update_finished', {
        'scheduledFor': '01:30',
        'outcome': outcome.needsRetry ? 'still_incomplete' : 'complete',
        'civilDate': outcome.civilDate,
        'darFresh': outcome.darFresh,
        'surveyAvailable': outcome.surveyAvailable,
        'durationMs': stopwatch.elapsedMilliseconds,
      });
      if (outcome.needsRetry) {
        await EgyptianHijriSyncRunner.armHourlyRetry();
      }
    }
  } catch (error) {
    AppLogger.logEvent('HijriSyncScheduler', 'night_update_failed', {
      'scheduledFor': '01:30',
      'reason': 'exception_${error.runtimeType}',
      'durationMs': stopwatch.elapsedMilliseconds,
    });
  } finally {
    await EgyptianHijriSyncRunner.armNightUpdate();
  }
}

@pragma('vm:entry-point')
Future<void> egyptianHijriSyncBackgroundCallback() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await AppLogger.init();
  wireEsaInternetNotice();
  final startedAt = DateTime.now();
  final stopwatch = Stopwatch()..start();
  AppLogger.logEvent('HijriSyncScheduler', 'background_callback_started', {
    'scheduledInterval': '6h_periodic_best_effort',
    'startedAt': startedAt.toIso8601String(),
  });
  try {
    await EgyptianHijriSync.instance.refresh(trigger: 'android_alarm_manager');
    AppLogger.logEvent('HijriSyncScheduler', 'background_callback_finished', {
      'outcome': 'callback_completed',
      'durationMs': stopwatch.elapsedMilliseconds,
    });
  } catch (error) {
    AppLogger.logEvent('HijriSyncScheduler', 'background_callback_failed', {
      'reason': 'exception_${error.runtimeType}',
      'durationMs': stopwatch.elapsedMilliseconds,
    });
    debugPrint('Egyptian calendar background sync error: ${error.runtimeType}');
  }
}

/// Android delivery is best-effort: this is not an exact prayer alarm.
/// The sync engine gates successful requests by the Egyptian civil day and
/// retries failures with backoff. Extra opportunities help after offline/Doze.
class EgyptianHijriSyncRunner with WidgetsBindingObserver {
  EgyptianHijriSyncRunner._();
  static final instance = EgyptianHijriSyncRunner._();
  bool _started = false;
  Timer? _foregroundTimer;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    wireEsaInternetNotice();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refreshSafely('app_start'));
    _foregroundTimer = Timer.periodic(const Duration(minutes: 15), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(_refreshSafely('foreground_15m_check'));
      }
    });
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final scheduleStartedAt = DateTime.now();
        AppLogger.logEvent('HijriSyncScheduler', 'schedule_started', {
          'trigger': 'runner_start',
          'intervalHours': 6,
          'expectedFirstRunAt': scheduleStartedAt
              .add(const Duration(hours: 6))
              .toIso8601String(),
        });
        final initialized = await AndroidAlarmManager.initialize();
        if (!initialized) {
          AppLogger.logEvent('HijriSyncScheduler', 'schedule_failed', {
            'reason': 'alarm_manager_initialization_returned_false',
          });
          debugPrint(
            'Egyptian calendar background scheduler did not initialize',
          );
          return;
        }
        final scheduled = await AndroidAlarmManager.periodic(
          const Duration(hours: 6),
          egyptianHijriSyncAlarmId,
          egyptianHijriSyncBackgroundCallback,
          exact: false,
          wakeup: false,
          rescheduleOnReboot: true,
        );
        AppLogger.logEvent(
          'HijriSyncScheduler',
          scheduled ? 'schedule_accepted' : 'schedule_failed',
          {
            'intervalHours': 6,
            'expectedFirstRunAt': scheduleStartedAt
                .add(const Duration(hours: 6))
                .toIso8601String(),
            'exact': false,
            'wakeup': false,
            if (!scheduled) 'reason': 'alarm_manager_returned_false',
          },
        );
        if (!scheduled) {
          debugPrint('Egyptian calendar background schedule was not accepted');
        }
      } catch (error) {
        AppLogger.logEvent('HijriSyncScheduler', 'schedule_failed', {
          'reason': 'exception_${error.runtimeType}',
        });
        debugPrint(
          'Egyptian calendar background scheduling error: ${error.runtimeType}',
        );
      }

      // Fixed night update (00:30, retry 01:30): refreshes BOTH Dar
      // Al-Ifta and the Survey Authority for the new civil day. The night
      // callbacks re-arm themselves daily, and the midnight refresh
      // re-arms too, so the one-shots survive days without an app open.
      await armNightUpdate();
    }
  }

  static bool _nightZonesReady = false;

  /// Next 00:30 / 01:30 Cairo occurrences after [now] (absolute instants).
  /// Pure computation (no plugin) so it is unit-testable.
  @visibleForTesting
  static ({DateTime at0030, DateTime at0130}) nextNightUpdateTimes({
    DateTime? now,
  }) {
    if (!_nightZonesReady) {
      tzdata.initializeTimeZones();
      _nightZonesReady = true;
    }
    final location = tz.getLocation('Africa/Cairo');
    final cairoNow = tz.TZDateTime.from(now ?? DateTime.now(), location);
    tz.TZDateTime at(int hour, int minute) {
      var target = tz.TZDateTime(
        location,
        cairoNow.year,
        cairoNow.month,
        cairoNow.day,
        hour,
        minute,
      );
      if (!target.isAfter(cairoNow)) {
        target = target.add(const Duration(days: 1));
      }
      return target;
    }

    return (at0030: at(0, 30), at0130: at(1, 30));
  }

  /// Arms both night-update one-shots (00:30 + 01:30 Cairo) for their next
  /// occurrences. Idempotent: re-scheduling the same alarm IDs replaces the
  /// pending alarms, so the app start, the midnight refresh, and the night
  /// callbacks can all arm it safely. Never throws: a scheduling failure is
  /// logged and the next arming path retries it.
  static Future<void> armNightUpdate({DateTime? now}) async {
    try {
      final times = nextNightUpdateTimes(now: now);
      await AndroidAlarmManager.initialize();
      final ok0030 = await AndroidAlarmManager.oneShotAt(
        times.at0030,
        egyptianHijriNightUpdateAlarmId,
        egyptianHijriNightUpdateCallback,
        exact: true,
        wakeup: true,
        rescheduleOnReboot: true,
      );
      final ok0130 = await AndroidAlarmManager.oneShotAt(
        times.at0130,
        egyptianHijriNightUpdateRetryAlarmId,
        egyptianHijriNightUpdateRetryCallback,
        exact: true,
        wakeup: true,
        rescheduleOnReboot: true,
      );
      AppLogger.logEvent('HijriSyncScheduler', 'night_update_armed', {
        'at0030': times.at0030.toIso8601String(),
        'at0130': times.at0130.toIso8601String(),
        'scheduled0030': ok0030,
        'scheduled0130': ok0130,
      });
    } catch (error) {
      AppLogger.logEvent('HijriSyncScheduler', 'night_update_schedule_failed', {
        'reason': 'exception_${error.runtimeType}',
      });
    }
  }

  /// Arms the next hourly Dar re-check (+1h, exact wakeup, survives
  /// reboot). Re-scheduling the same alarm ID replaces the pending one,
  /// so the 00:30, 01:30 and hourly paths can all arm it safely.
  /// Never throws: a failure is logged and the 6h periodic / foreground
  /// checks remain as backstops.
  static Future<void> armHourlyRetry({DateTime? now}) async {
    try {
      final at = (now ?? DateTime.now()).add(const Duration(hours: 1));
      await AndroidAlarmManager.initialize();
      final ok = await AndroidAlarmManager.oneShotAt(
        at,
        egyptianHijriHourlyRetryAlarmId,
        egyptianHijriHourlyRetryCallback,
        exact: true,
        wakeup: true,
        rescheduleOnReboot: true,
      );
      AppLogger.logEvent('HijriSyncScheduler', 'hourly_retry_armed', {
        'at': at.toIso8601String(),
        'scheduled': ok,
        'reason': 'dar_not_updated_or_unreachable',
      });
    } catch (error) {
      AppLogger.logEvent('HijriSyncScheduler', 'hourly_retry_schedule_failed', {
        'reason': 'exception_${error.runtimeType}',
      });
    }
  }

  Future<void> _refreshSafely(String trigger) async {
    final startedAt = DateTime.now();
    final stopwatch = Stopwatch()..start();
    AppLogger.logEvent('HijriSyncScheduler', 'refresh_triggered', {
      'trigger': trigger,
      'expectedAt': startedAt.toIso8601String(),
      'startedAt': startedAt.toIso8601String(),
    });
    try {
      await EgyptianHijriSync.instance.refresh(trigger: trigger);
      AppLogger.logEvent('HijriSyncScheduler', 'refresh_callback_finished', {
        'trigger': trigger,
        'outcome': 'callback_completed',
        'durationMs': stopwatch.elapsedMilliseconds,
      });
    } catch (error) {
      AppLogger.logEvent('HijriSyncScheduler', 'refresh_callback_failed', {
        'trigger': trigger,
        'reason': 'exception_${error.runtimeType}',
        'durationMs': stopwatch.elapsedMilliseconds,
      });
      debugPrint('Egyptian calendar sync error: ${error.runtimeType}');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshSafely('app_resumed'));
    }
  }

  void dispose() {
    _foregroundTimer?.cancel();
    _foregroundTimer = null;
    WidgetsBinding.instance.removeObserver(this);
    _started = false;
    // Never cancel the calendar background task or any prayer alarm here.
  }
}
