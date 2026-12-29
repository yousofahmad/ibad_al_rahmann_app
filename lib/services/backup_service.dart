import 'dart:async';

import '../core/theme/app_tokens.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:drive_native_auth/drive_native_auth.dart';
import 'package:http/http.dart' as http;
import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:ibad_al_rahmann/features/quran/data/models/selected_verse_model.dart';
import 'package:ibad_al_rahmann/features/quran/data/services/bookmark_service.dart';
import 'package:ibad_al_rahmann/models/mistake_model.dart';
import 'package:ibad_al_rahmann/services/mushaf_mistake_service.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';
import 'package:ibad_al_rahmann/services/notification_service.dart';
import 'package:ibad_al_rahmann/services/custom_reminder_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';
import 'package:ibad_al_rahmann/services/backup_payload_validator.dart';
import 'package:ibad_al_rahmann/services/backup_verification.dart';
import 'package:ibad_al_rahmann/services/backup_sync_schedule.dart';
import 'package:ibad_al_rahmann/services/drive_sync_diagnostics.dart';
import 'package:ibad_al_rahmann/services/drive_sync_policy.dart';

@pragma('vm:entry-point')
Future<void> driveAutoSyncTask() async {
  var success = false;
  var shouldReportResult = true;
  int? recoveryAttemptsRemaining;
  var stage = 'flutter_binding_init';
  var failureReason = 'not_started';
  String? scheduledFor;
  SyncOutcome? syncOutcome;
  final startedAt = DateTime.now();
  final stopwatch = Stopwatch()..start();
  try {
    WidgetsFlutterBinding.ensureInitialized();
    DartPluginRegistrant.ensureInitialized();
    await AppLogger.init();
    AppLogger.logEvent('DriveAutoSync', 'task_started', {
      'startedAt': startedAt.toIso8601String(),
      'trigger': 'android_alarm_manager_callback',
    });
    stage = 'cache_init';
    await CacheHelper.init();
    // تهيئة Hive بالمسار الصحيح لمعالجة الخلفية
    stage = 'hive_init';
    final dir = await getApplicationDocumentsDirectory();
    Hive.init(dir.path);
    if (!Hive.isAdapterRegistered(0)) {
      Hive.registerAdapter(VerseModelAdapter());
    }
    if (!Hive.isAdapterRegistered(1)) {
      Hive.registerAdapter(MistakeModelAdapter());
    }
    try {
      await BookmarkService.init();
    } catch (error) {
      AppLogger.logEvent('DriveAutoSync', 'subtask_failed', {
        'stage': 'bookmark_service_init',
        'reason': 'exception_${error.runtimeType}',
      });
    }
    try {
      await MushafMistakeService.init();
    } catch (error) {
      AppLogger.logEvent('DriveAutoSync', 'subtask_failed', {
        'stage': 'mushaf_mistake_service_init',
        'reason': 'exception_${error.runtimeType}',
      });
    }
    try {
      if (!Hive.isBoxOpen('appDataBox')) await Hive.openBox('appDataBox');
    } catch (error) {
      AppLogger.logEvent('DriveAutoSync', 'subtask_failed', {
        'stage': 'hive_box_open',
        'reason': 'exception_${error.runtimeType}',
      });
    }

    final prefs = CacheHelper.prefs;
    scheduledFor = prefs.getString('auto_sync_next_scheduled_for');
    final scheduledEpoch = int.tryParse(
      prefs.getString('auto_sync_next_scheduled_epoch_ms') ?? '',
    );
    final driftMs = scheduledEpoch == null
        ? -1
        : startedAt.millisecondsSinceEpoch - scheduledEpoch;
    if (prefs.getBool('auto_sync_drive') != true) {
      failureReason = 'automatic_sync_disabled';
      AppLogger.logEvent('DriveAutoSync', 'task_skipped', {
        'reason': failureReason,
        'alarmId': 888,
        'scheduledFor': scheduledFor,
        'startedAt': startedAt.toIso8601String(),
        'driftMs': driftMs,
        'late': driftMs > 5000,
      });
      shouldReportResult = false;
      return;
    }
    stage = 'attempt_accounting';
    recoveryAttemptsRemaining = await BackupService.beginAutoSyncAttempt();
    if (recoveryAttemptsRemaining != null) {
      debugPrint('Google Drive: Running a post-power-on recovery attempt.');
    }
    final scheduledAt = prefs.getString('auto_sync_next_scheduled_for');
    scheduledFor = scheduledAt;
    if (scheduledAt != null) {
      await prefs.setString('last_auto_sync_scheduled_for', scheduledAt);
    }
    AppLogger.logEvent('DriveAutoSync', 'scheduled_run_started', {
      'scheduledFor': scheduledAt,
      'startedAt': DateTime.now().toIso8601String(),
      'trigger': recoveryAttemptsRemaining == null
          ? 'scheduled_or_regular_retry'
          : 'power_recovery_retry',
      'recoveryAttemptsRemaining': recoveryAttemptsRemaining,
      'alarmId': 888,
      'driftMs': driftMs,
      'late': driftMs > 5000,
    });
    final syncStartedAt = DateTime.now();
    await prefs.setString(
      'last_auto_sync_started_at',
      syncStartedAt.toIso8601String(),
    );

    // مزامنة ذكية: تنزيل لو السحابة أحدث، ورفع غير كده (مهلة دقيقتين للنت الضعيف)
    stage = 'sync_to_drive';
    syncOutcome = await BackupService.smartSync();
    success = syncOutcome.isSuccess;
    failureReason = success
        ? 'none'
        : syncOutcome.result == SyncResult.authUnavailableBackground
        ? 'authentication_unavailable_background'
        : BackupService.lastAuthenticationFailureReason == null
        ? 'smart_sync_${syncOutcome.result.name}'
        : 'authentication_${BackupService.lastAuthenticationFailureReason}';

    stage = 'persist_result';
    await prefs.setString(
      'last_auto_sync_status',
      '${DateTime.now().toIso8601String()}: $success',
    );
    if (success) {
      await prefs.setString(
        'last_auto_sync_completed_at',
        DateTime.now().toIso8601String(),
      );
    }
    AppLogger.logEvent('DriveAutoSync', 'sync_result', {
      'outcome': success ? 'success' : 'failure',
      'reason': failureReason,
      'scheduledFor': scheduledAt,
      'startedAt': syncStartedAt.toIso8601String(),
      'finishedAt': DateTime.now().toIso8601String(),
      'durationMs': stopwatch.elapsedMilliseconds,
      'recoveryAttemptsRemaining': recoveryAttemptsRemaining,
    });
    debugPrint('Auto-sync to Google Drive completed: $success');
  } catch (e) {
    failureReason = 'exception_${e.runtimeType}';
    AppLogger.logEvent('DriveAutoSync', 'task_failed', {
      'stage': stage,
      'reason': failureReason,
      'scheduledFor': scheduledFor,
      'startedAt': startedAt.toIso8601String(),
      'durationMs': stopwatch.elapsedMilliseconds,
    });
    debugPrint('driveAutoSyncTask error type: ${e.runtimeType}');
    try {
      await CacheHelper.prefs.setString(
        'last_auto_sync_status',
        '${DateTime.now().toIso8601String()}: false',
      );
    } catch (_) {}
  } finally {
    if (!shouldReportResult) {
      AppLogger.logEvent('DriveAutoSync', 'task_finished', {
        'outcome': 'skipped',
        'reason': failureReason,
        'scheduledFor': scheduledFor,
        'startedAt': startedAt.toIso8601String(),
        'finishedAt': DateTime.now().toIso8601String(),
        'durationMs': stopwatch.elapsedMilliseconds,
      });
    }
    if (shouldReportResult) {
      final finishedAt = DateTime.now();
      try {
        final prefs = CacheHelper.prefs;
        await prefs.setString(
          'last_auto_sync_finished_at',
          finishedAt.toIso8601String(),
        );
      } catch (error) {
        AppLogger.logEvent('DriveAutoSync', 'result_persistence_failed', {
          'reason': 'exception_${error.runtimeType}',
        });
      }
      // Silent retries first (5/15/60 min): the failure notification
      // is shown ONLY when the ladder is exhausted or the native
      // token failure needs user interaction — never per attempt.
      var retriesExhausted = false;
      try {
        if (success) {
          await BackupService.scheduleAfterSuccessfulAutoSync();
        } else if (syncOutcome?.result ==
            SyncResult.authUnavailableBackground) {
          final outcome =
              await BackupService.scheduleHourlyRetryForUnavailableAuth();
          retriesExhausted = outcome.exhausted;
        } else {
          final outcome =
              await BackupService.scheduleRetryAfterFailedAutoSync();
          retriesExhausted = outcome.exhausted;
        }
      } catch (e) {
        // Scheduling the retry failed: treat as exhausted so the
        // user is not left with a silently dead auto-sync.
        retriesExhausted = true;
        AppLogger.logEvent('DriveAutoSync', 'reschedule_failed', {
          'reason': 'exception_${e.runtimeType}',
          'afterOutcome': success ? 'success' : 'failure',
          'finishedAt': finishedAt.toIso8601String(),
        });
        debugPrint('Drive auto-sync reschedule error type: ${e.runtimeType}');
      }
      final needsInteraction = BackupService.lastFailureNeedsInteraction;
      if (success || retriesExhausted || needsInteraction) {
        await _showAutoSyncResult(
          success,
          failureReason: failureReason,
          recoveryAttemptsRemaining: recoveryAttemptsRemaining,
          retriesExhausted: retriesExhausted,
          needsInteraction: needsInteraction,
        );
      } else {
        AppLogger.logEvent('DriveAutoSync', 'failure_notification_suppressed', {
          'reason': 'silent_retry_pending',
          'failureReason': failureReason,
          'native_token_failure_reason':
              BackupService.lastNativeTokenFailureReason,
        });
      }
      AppLogger.logEvent('DriveAutoSync', 'task_finished', {
        'outcome': success ? 'success' : 'failure',
        'reason': failureReason,
        'scheduledFor': scheduledFor,
        'startedAt': startedAt.toIso8601String(),
        'finishedAt': DateTime.now().toIso8601String(),
        'durationMs': stopwatch.elapsedMilliseconds,
        'recoveryAttemptsRemaining': recoveryAttemptsRemaining,
      });
    }
  }
}

Future<void> _showAutoSyncResult(
  bool success, {
  String? failureReason,
  int? recoveryAttemptsRemaining,
  bool retriesExhausted = false,
  bool needsInteraction = false,
}) async {
  final title = success ? 'المزامنة التلقائية ✓' : 'فشل المزامنة التلقائية';
  final body = success
      ? 'تمت مزامنة بياناتك مع جوجل درايف بنجاح.'
      : needsInteraction || failureReason?.startsWith('authentication_') == true
      ? 'افتح النسخ الاحتياطي في التطبيق وأكمل تسجيل الدخول إلى Google Drive؛ المزامنة التلقائية لا تستطيع طلب تسجيل الدخول من الخلفية.'
      : retriesExhausted
      ? 'تعذرت المزامنة بعد إعادة المحاولة بصمت (5 ثم 15 ثم 60 دقيقة)؛ ستعود المحاولة في الموعد اليومي التالي.'
      : recoveryAttemptsRemaining == null
      ? 'تعذرت المزامنة؛ سنعيد المحاولة بصمت بعد 5 ثم 15 ثم 60 دقيقة.'
      : recoveryAttemptsRemaining > 0
      ? 'تعذرت المزامنة بعد عودة الهاتف؛ سنحاول مجددًا بعد 30 دقيقة.'
      : 'تعذرت المزامنة بعد محاولات الاستعادة الأربع؛ ستعود إلى سياسة الإعادة المعتادة.';
  // flutter_local_notifications resolves drawable names with
  // Resources.getIdentifier(name, "drawable", pkg): BARE names only.
  // '@drawable/ic_drive' resolves to 0 and the plugin throws
  // PlatformException(invalid_large_icon) — that silently killed this
  // notification from Dec 17 (gold large icon) while sync itself worked
  // (log 2026-12-20 19:22: sync success, drive_sync_result_failed).
  var replacedExisting = false;
  Future<void> show({
    required bool withLargeIcon,
    String smallIcon = 'ic_stat_drive',
  }) async {
    final plugin = FlutterLocalNotificationsPlugin();
    final initializationSettings = InitializationSettings(
      android: AndroidInitializationSettings(smallIcon),
    );
    await plugin.initialize(settings: initializationSettings);
    final androidPlugin = plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    final active = await androidPlugin?.getActiveNotifications();
    replacedExisting = active?.any((entry) => entry.id == 888003) ?? false;
    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        'auto_sync_drive_v1',
        'مزامنة Google Drive',
        description: 'نتيجة المزامنة التلقائية مع Google Drive',
        importance: Importance.defaultImportance,
        playSound: false,
        enableVibration: false,
      ),
    );
    await plugin.show(
      id: 888003,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'auto_sync_drive_v1',
          'مزامنة Google Drive',
          icon: smallIcon,
          color: AppTokens.goldFrame,
          largeIcon: withLargeIcon
              ? const DrawableResourceAndroidBitmap('ic_drive')
              : null,
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          silent: true,
        ),
      ),
    );
  }

  var usedFallback = false;
  try {
    try {
      await show(withLargeIcon: true);
    } on PlatformException catch (e) {
      // A bad/missing drawable must never lose the sync result itself.
      // invalid_icon = the SMALL icon (ic_stat_drive was stripped by
      // the release resource shrinker — it is only named from Dart;
      // see res/raw/keep.xml), invalid_large_icon = ic_drive. Repost
      // with ic_stat_general (referenced from Kotlin R, so it always
      // survives shrinking) and no large icon.
      AppLogger.logEvent('NotificationFired', 'drive_sync_result_retry', {
        'type': 'drive_sync_result',
        'reason': 'platform_${e.code}',
      });
      usedFallback = true;
      await show(withLargeIcon: false, smallIcon: 'ic_stat_general');
    }
    AppLogger.logEvent(
      'NotificationFired',
      replacedExisting ? 'notification_replaced' : 'notification_posted',
      {
        'type': 'drive_sync_result',
        'notificationId': 888003,
        'channel': 'auto_sync_drive_v1',
        'replacedExisting': replacedExisting,
        'title': title,
        'at': DateTime.now().toIso8601String(),
        'sound': 'silent',
        'silent_reason': 'sync_result_channel_silent',
        'outcome': success ? 'success' : 'failure',
        'largeIcon': usedFallback ? 'fallback_none' : 'ic_drive',
        if (failureReason != null) 'reason': failureReason,
      },
    );
  } catch (e) {
    AppLogger.logEvent('NotificationFired', 'drive_sync_result_failed', {
      'type': 'drive_sync_result',
      'reason': e is PlatformException
          ? 'platform_${e.code}'
          : 'exception_${e.runtimeType}',
    });
    debugPrint('Drive sync notification error type: ${e.runtimeType}');
  }
}

class GoogleAuthClient extends http.BaseClient {
  final Map<String, String> _headers;
  final http.Client _client = http.Client();

  GoogleAuthClient(this._headers);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    return _client.send(request..headers.addAll(_headers));
  }

  /// لازم يتقفل بعد كل مزامنة — وإلا بيتسرب client مع كل مرة.
  @override
  void close() {
    try {
      _client.close();
    } catch (_) {}
  }
}

/// جلسة Drive واحدة: الـ API + الـ client اللي لازم يتقفل بعد الاستخدام.
class _DriveSession {
  final drive.DriveApi api;
  final GoogleAuthClient client;
  final String email;

  /// Where the session's access token came from. `_driveRequest` uses it
  /// to invalidate the right token after a 401: the plugin's token via
  /// `clearAuthorizationToken`, the native token via `DriveNativeAuth`.
  final _DriveAuthSource authSource;

  /// The raw native access token — in memory only, never logged or
  /// persisted. Only set when [authSource] is [_DriveAuthSource.native].
  final String? nativeToken;

  _DriveSession(
    this.api,
    this.client,
    this.email, {
    this.authSource = _DriveAuthSource.plugin,
    this.nativeToken,
  });

  void close() => client.close();
}

/// مصدر التوكن بتاع جلسة Drive: plugin الـ google_sign_in (المسار العادي
/// في الواجهة)، أو التوكن الصامت من AccountManager (المسار الأصلي اللي
/// بيخلي المزامنة التلقائية في الخلفية تشتغل بعد تسجيل دخول واحد).
enum _DriveAuthSource { plugin, native }

enum BackupCategory { bookmarks, khatmas, prayers, tracker, settings }

class BackupService {
  // Case 44 (Yousef 2026-12-27): restore MERGES achievements/progress
  // across devices — union for collections, max for counters, true-wins
  // for done-flags. A backup must never erase progress earned on this
  // device (no clearAll, no null-delete). Plain settings still overwrite.
  static const List<String> _achievementKeyPrefixes = [
    'accountability_',
    'fasting_',
    'sabah_',
    'masaa_',
    'daily_tracker_',
    'prayer_streak_',
    'azkar_',
    'count_',
    'streak_',
    'salawat_count_',
    'qada_',
    'focus_log_',
  ];

  static bool _isAchievementKey(String key) =>
      _achievementKeyPrefixes.any(key.startsWith);

  /// Merged value for an achievement key, or [incoming] when there is
  /// nothing local to protect. Never returns null for non-null input.
  static Object _mergeAchievementValue(Object? local, Object incoming) {
    if (local == null) return incoming;
    if (local is bool && incoming is bool) return local || incoming;
    if (local is num && incoming is num) {
      return local > incoming ? local : incoming;
    }
    if (local is List && incoming is List) {
      final merged = <String>[...local.map((e) => e.toString())];
      for (final e in incoming) {
        final v = e.toString();
        if (!merged.contains(v)) merged.add(v);
      }
      return merged;
    }
    if (local is Map && incoming is Map) {
      final merged = Map<String, dynamic>.from(
        local.map((k, v) => MapEntry(k.toString(), v)),
      );
      for (final e in incoming.entries) {
        final key = e.key.toString();
        final cur = merged[key];
        merged[key] = (cur != null && e.value != null)
            ? _mergeAchievementValue(cur as Object, e.value as Object)
            : (e.value ?? cur);
      }
      return merged;
    }
    if (local is String && incoming is String) {
      // JSON-encoded progress maps/lists: union entries, max per key.
      try {
        final l = jsonDecode(local);
        final i = jsonDecode(incoming);
        if (l is Map && i is Map) {
          final merged = Map<String, dynamic>.from(l);
          for (final e in i.entries) {
            final key = e.key.toString();
            final cur = merged[key];
            merged[key] = (cur is num && e.value is num)
                ? (cur > e.value ? cur : e.value)
                : (cur == true || e.value == true ? true : e.value);
          }
          return jsonEncode(merged);
        }
        if (l is List && i is List) {
          final merged = <dynamic>[...l];
          for (final e in i) {
            if (!merged.contains(e)) merged.add(e);
          }
          return jsonEncode(merged);
        }
      } catch (_) {}
      // Plain string progress: keep the non-empty / longer record.
      if (incoming.isEmpty) return local;
      if (local.isEmpty) return incoming;
      return incoming.length >= local.length ? incoming : local;
    }
    return incoming;
  }

  static const String _backupFileName = 'ibad_al_rahmann_backup.json';
  static const String _currentVersion = '1.2.0';

  static const String _serverClientId =
      '1029405862241-u0m400hgjnmjsb60g6e4qcop3gd41fbp.apps.googleusercontent.com';
  static bool _isGoogleSignInInitialized = false;
  static GoogleSignInAccount? _cachedAccount;
  static Map<String, String>? _cachedAuthHeaders;
  static String? _lastAuthenticationFailureReason;
  static String? get lastAuthenticationFailureReason =>
      _lastAuthenticationFailureReason;

  /// Native AccountManager token failure reason from the last auth
  /// resolution (`interaction_required`, `network_error`, ...), so
  /// the log and the notification gate can tell a transient failure
  /// (silent retry) from one needing the user (notify now).
  static String? _lastNativeTokenFailureReason;
  static String? get lastNativeTokenFailureReason =>
      _lastNativeTokenFailureReason;
  static bool get lastFailureNeedsInteraction =>
      _lastNativeTokenFailureReason == 'interaction_required';

  /// حماية من التهيئة المزدوجة: لو اتنين ندهوا في نفس اللحظة
  /// (فتح الإعدادات + المزامنة التلقائية)، التاني يستنى الأول بدل ما يهيّئ مرتين.
  static Future<void>? _initInFlight;

  /// آخر إحصائيات تطبيق نسخة احتياطية (للتشخيص).
  static Map<String, dynamic> _lastApplyStats = {};

  /// سياق آخر محاولة مزامنة (لتشخيص التعارض).
  static Map<String, String?> _lastSyncContext = {};

  static Future<void> _ensureInitialized() async {
    if (_isGoogleSignInInitialized) return;
    if (_initInFlight != null) {
      await _initInFlight;
      return;
    }
    _initInFlight = GoogleSignIn.instance.initialize(
      serverClientId: _serverClientId,
    );
    try {
      await _initInFlight;
      _isGoogleSignInInitialized = true;
    } finally {
      _initInFlight = null;
    }
  }

  /// يحفظ نتيجة آخر مزامنة كـ JSON في prefs عشان شاشة التشخيص تقراها.
  static Future<void> _recordDiagnosis({
    required String direction,
    required SyncResult result,
    String? step,
    String? detail,
    int? durationMs,
    String? remoteModifiedTime,
    String? localLastSyncTime,
  }) async {
    try {
      final prefs = CacheHelper.prefs;
      await prefs.setString(
        'last_sync_diagnosis',
        jsonEncode(<String, dynamic>{
          'at': DateTime.now().toIso8601String(),
          'direction': direction,
          'result': result.name,
          'step': step,
          'detail': detail,
          'durationMs': durationMs,
          'remoteModifiedTime': remoteModifiedTime,
          'localLastSyncTime': localLastSyncTime,
        }),
      );
    } catch (_) {}
  }

  static Future<Map<String, dynamic>?> getLastDiagnosis() async {
    try {
      final raw = CacheHelper.prefs.getString('last_sync_diagnosis');
      if (raw == null) return null;
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return null;
    }
  }

  /// يلاقي ملف النسخة على Drive مع وقت آخر تعديل (للمقارنة قبل الكتابة).
  static Future<({String id, DateTime? modifiedTime})?> _findRemoteBackup(
    _DriveSession session,
  ) async {
    final fileList = await session.api.files
        .list(
          q: "name = '$_backupFileName' and 'appDataFolder' in parents",
          spaces: 'appDataFolder',
          $fields: 'files(id,modifiedTime)',
        )
        .timeout(const Duration(minutes: 2));
    if (fileList.files == null || fileList.files!.isEmpty) return null;
    final f = fileList.files!.first;
    return (id: f.id!, modifiedTime: f.modifiedTime);
  }

  /// Helper to get backup data as a Map (supports full or selective backup)
  static Future<Map<String, dynamic>> _generateBackupData({
    Set<BackupCategory>? categories,
  }) async {
    final Map<String, dynamic> backupData = {
      'version': _currentVersion,
      'timestamp': DateTime.now().toIso8601String(),
      'preferences': {},
      'bookmarks': [],
      'khatmas': {},
      // المصحف الشخصي: أخطاء الكلمات + قائمة طلاب وضع المعلم.
      'mistakes': [],
      'mushaf_students': [],
    };

    final includeAll = categories == null;
    final includeBookmarks =
        includeAll || categories.contains(BackupCategory.bookmarks);
    final includeKhatmas =
        includeAll || categories.contains(BackupCategory.khatmas);
    final includePrayers =
        includeAll || categories.contains(BackupCategory.prayers);
    final includeTracker =
        includeAll || categories.contains(BackupCategory.tracker);
    final includeSettings =
        includeAll || categories.contains(BackupCategory.settings);

    // الأقسام اللي اتصدّرت فعلًا — الاستعادة بتعتمد عليها عشان ما تمسحش
    // قسم ما اتصدّرش أصلًا (إصلاح: تصدير انتقائي كان بيمسح الـ bookmarks).
    final includedCategories = <String>[
      if (includeBookmarks) 'bookmarks',
      if (includeKhatmas) 'khatmas',
      if (includePrayers) 'prayers',
      if (includeTracker) 'tracker',
      if (includeSettings) 'settings',
    ];
    backupData['exported_categories'] = includedCategories;

    // 1. Gather SharedPreferences
    final prefs = CacheHelper.prefs;
    final allKeys = prefs.getKeys();

    // Blacklist transient or machine-specific keys
    // ملحوظة: auto_sync_drive و app_version_code_migrated هوية مزامنة
    // الجهاز ده — استعادتها على جهاز تاني بتستورد هوية غلط وبتعمل
    // جلسة شبح، فممنوع تتحط في النسخة أصلًا.
    final blacklist = {
      'last_sync_time',
      'auto_sync_drive',
      'app_version_code_migrated',
      'cache_',
      'lib_cash',
      'firebase_token',
      'last_sync_email',
      'last_auto_sync_status',
      'last_auto_sync_scheduled_for',
      'last_auto_sync_started_at',
      'last_auto_sync_completed_at',
      'last_auto_sync_finished_at',
      _autoSyncLastShutdownEpochMsKey,
      _autoSyncRetryUntilKey,
      _autoSyncNextScheduledAtKey,
      _autoSyncNextScheduledEpochMsKey,
      _autoSyncRecoveryPendingKey,
      _autoSyncRecoveryAttemptsRemainingKey,
    };

    for (String key in allKeys) {
      bool isBlacklisted = false;
      for (var b in blacklist) {
        if (key.startsWith(b)) {
          isBlacklisted = true;
          break;
        }
      }
      if (isBlacklisted) continue;

      bool isPrayerKey =
          key.startsWith('adhan_') ||
          key.startsWith('iqama_') ||
          key.startsWith('notif_prayer_') ||
          key.startsWith('adjust_') ||
          key.startsWith('sound_') ||
          key.startsWith('calc_method') ||
          key.startsWith('asr_calc') ||
          key.startsWith('city_') ||
          key.startsWith('lat') ||
          key.startsWith('long');
      bool isTrackerKey =
          key.startsWith('temp_') ||
          key.startsWith('prayer_focus_log_') ||
          key.startsWith('accountability_') ||
          key.startsWith('fasting_') ||
          key.startsWith('sabah_') ||
          key.startsWith('masaa_') ||
          key.startsWith('daily_tracker_') ||
          key.startsWith('prayer_streak_') ||
          key.startsWith('azkar_') ||
          key.startsWith('count_') ||
          key.startsWith('streak_');
      bool isSettingsKey = !isPrayerKey && !isTrackerKey;

      if ((isPrayerKey && includePrayers) ||
          (isTrackerKey && includeTracker) ||
          (isSettingsKey && includeSettings)) {
        backupData['preferences'][key] = prefs.get(key);
      }
    }

    // 2. Gather Hive Bookmarks (Quran)
    if (includeBookmarks) {
      try {
        if (!BookmarkService.box.isOpen) await BookmarkService.init();
        final bookmarkBox = BookmarkService.box;
        final List<VerseModel> bookmarks = bookmarkBox.values.toList();
        backupData['bookmarks'] = bookmarks
            .map(
              (b) => {
                'surahNumber': b.surahNumber,
                'verseNumber': b.verseNumber,
                'verse': b.verse,
                'fontFamily': b.fontFamily,
                'bookmarkedAt': b.bookmarkedAt.toIso8601String(),
                'label': b.label,
              },
            )
            .toList();
      } catch (e, stack) {
        AppLogger.logFailure('GoogleDrive', 'backup_section_failed', e, stack, {
          'section': 'bookmarks',
        });
      }
    }

    // 2b. Gather Mushaf mistakes + students (Personal Mushaf).
    // مربوط بفئة العلامات: لا توجد فئة تصدير انتقائي مستقلة للأخطاء،
    // فتُصدَّر وتُستعاد مع العلامات.
    if (includeBookmarks) {
      try {
        if (!MushafMistakeService.isInitialized) {
          await MushafMistakeService.init();
        }
        backupData['mistakes'] = MushafMistakeService.getAllMistakes()
            .map((m) => m.toJson())
            .toList();
        backupData['mushaf_students'] = MushafMistakeService.getStudents()
            .map((s) => s.toJson())
            .toList();
      } catch (e, stack) {
        AppLogger.logFailure('GoogleDrive', 'backup_section_failed', e, stack, {
          'section': 'mistakes',
        });
      }
    }

    // 3. Gather Hive Khatmas (Wird progress) from appDataBox
    if (includeKhatmas) {
      try {
        final appBox = Hive.box('appDataBox');
        final Map<String, dynamic> khatmasMap = {};
        for (var key in appBox.keys) {
          final keyStr = key.toString();
          if (keyStr.startsWith('khatma_') ||
              keyStr == 'completed_khatmas_list' ||
              keyStr == 'manual_completed_khatmas_count') {
            final value = appBox.get(key);
            if (value != null) {
              khatmasMap[keyStr] = value;
            }
          }
        }
        backupData['khatmas'] = khatmasMap;
      } catch (e, stack) {
        AppLogger.logFailure('GoogleDrive', 'backup_section_failed', e, stack, {
          'section': 'khatmas',
        });
      }
    }

    return backupData;
  }

  static String getGeneratedBackupFileName() {
    final now = DateTime.now();
    final timestamp = DateFormat('yyyy_MM_dd_HHmmss').format(now);
    return 'ibad_al_rahmann_backup_$timestamp.json';
  }

  /// Export settings and bookmarks to a JSON file and share it (supports selective backup).
  static Future<bool> exportBackup({Set<BackupCategory>? categories}) async {
    try {
      final backupData = await _generateBackupData(categories: categories);
      final tempDir = await getTemporaryDirectory();
      final fileName = getGeneratedBackupFileName();
      final file = File('${tempDir.path}/$fileName');
      await file.writeAsString(jsonEncode(backupData));
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          text: 'نسخة احتياطية لإعدادات تطبيق عباد الرحمن',
        ),
      );
      AppLogger.logEvent('GoogleDrive', 'backup_export_finished', {
        'outcome': 'success',
        'mode': 'share',
      });
      return true;
    } catch (e, stack) {
      AppLogger.logFailure('GoogleDrive', 'backup_export_failed', e, stack, {
        'mode': 'share',
      });
      return false;
    }
  }

  /// Save backup to device manually using file picker (supports selective backup).
  static Future<bool> saveBackupToDevice({
    Set<BackupCategory>? categories,
    void Function(double)? onProgress,
  }) async {
    try {
      final backupData = await _generateBackupData(categories: categories);
      final content = jsonEncode(backupData);
      onProgress?.call(0.5);
      final bytes = utf8.encode(content);
      onProgress?.call(0.7);

      final dynamicFileName = getGeneratedBackupFileName();
      String? outputPath = await FilePicker.platform.saveFile(
        dialogTitle: 'اختر مكان حفظ النسخة الاحتياطية',
        fileName: dynamicFileName,
        type: FileType.custom,
        allowedExtensions: ['json'],
        bytes: bytes,
      );

      // FilePicker.saveFile(bytes:) already writes through SAF on
      // Android; writing outputPath again fails under scoped storage
      // (API 30+) and falsely reports failure after a successful save.

      AppLogger.logEvent('GoogleDrive', 'backup_export_finished', {
        'outcome': outputPath != null ? 'success' : 'cancelled',
        'mode': 'save_to_device',
      });
      return outputPath != null;
    } catch (e, stack) {
      AppLogger.logFailure('GoogleDrive', 'backup_export_failed', e, stack, {
        'mode': 'save_to_device',
      });
      return false;
    }
  }

  /// Import settings and bookmarks from a JSON file.
  static Future<bool> importBackup({void Function(double)? onProgress}) async {
    if (_isSyncing) {
      AppLogger.logEvent('GoogleDrive', 'import_blocked', {
        'reason': 'already_running',
      });
      return false;
    }
    _isSyncing = true;
    try {
      FilePickerResult? result;
      try {
        result = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['json'],
        );
      } catch (e, stack) {
        AppLogger.logFailure('GoogleDrive', 'import_picker_failed', e, stack, {
          'fallback': 'any_type',
        });
        result = null;
      }

      if (result == null || result.files.single.path == null) {
        // Fallback for files where Android appended numbering or altered extension
        result = await FilePicker.platform.pickFiles(type: FileType.any);
      }

      if (result == null || result.files.single.path == null) {
        AppLogger.logEvent('GoogleDrive', 'import_finished', {
          'outcome': 'cancelled',
          'reason': 'no_file_selected',
        });
        return false;
      }
      final file = File(result.files.single.path!);
      onProgress?.call(0.2);
      final content = await file.readAsString();
      final decoded =
          await compute(jsonDecode, content) as Map<String, dynamic>;
      onProgress?.call(0.4);
      onProgress?.call(0.5);
      final ok = await _applyBackupData(
        decoded,
        onProgress: onProgress,
        startProgress: 0.4,
      );
      AppLogger.logEvent('GoogleDrive', 'import_result', {
        'success': ok,
        ..._lastApplyStats,
      });
      return ok;
    } catch (e) {
      debugPrint('Import error: $e');
      AppLogger.logEvent('GoogleDrive', 'import_error', {'error': '$e'});
      return false;
    } finally {
      _isSyncing = false;
    }
  }

  static Future<bool> _applyBackupData(
    Map<String, dynamic> backupData, {
    void Function(double)? onProgress,
    double startProgress = 0.5,
  }) async {
    try {
      // Validate every section before writing preferences or clearing Hive.
      // A malformed bookmark used to clear all local bookmarks first.
      if (!BackupPayloadValidator.isValid(backupData)) {
        AppLogger.logEvent('GoogleDrive', 'apply_rejected', {
          'reason': 'invalid_payload',
        });
        return false;
      }
      debugPrint(
        'Restore: starting from backup version ${backupData['version']}',
      );

      final Map<String, dynamic> prefsMap =
          (backupData['preferences'] as Map<String, dynamic>?) ?? {};
      final List<dynamic> bMap =
          (backupData['bookmarks'] as List<dynamic>?) ?? [];
      final Map<String, dynamic> kMap = backupData['khatmas'] != null
          ? Map<String, dynamic>.from(backupData['khatmas'] as Map)
          : {};
      final List<dynamic> mistakesMap =
          (backupData['mistakes'] as List<dynamic>?) ?? [];
      // الأقسام اللي اتصدّرت فعلًا. ملفات قديمة مفيهاش الحقل ده → السلوك القديم
      // (كل الأقسام)، ما عدا حالة التصدير الانتقائي اللي كانت بتمسح العلامات.
      final restorePlan = DriveSyncPolicy.planRestore(
        exportedCategories: backupData['exported_categories'] is List
            ? (backupData['exported_categories'] as List)
            : null,
        bookmarksListEmpty: bMap.isEmpty,
        preferencesEmpty: prefsMap.isEmpty,
      );
      final restorePrefs = restorePlan.restorePrefs;
      final restoreBookmarks = restorePlan.restoreBookmarks;
      final restoreKhatmas = restorePlan.restoreKhatmas;
      final skipBookmarksClear = restorePlan.skipBookmarksClear;
      _lastApplyStats = {
        'restored': 0,
        'skipped': 0,
        'bookmarkFailures': 0,
        'bookmarksRestored': 0,
        'mistakeFailures': 0,
        'studentFailures': 0,
        'khatmaFailures': 0,
        'khatmasRestored': 0,
      };
      // لو قسم العلامات فشل قبل ما نمسح (init/box)، الاستعادة كلها فاشلة.
      var bookmarksFatal = false;
      int totalItems =
          prefsMap.length + bMap.length + kMap.length + mistakesMap.length;
      if (totalItems == 0) totalItems = 1;
      int currentItem = 0;
      // 1. Restore SharedPreferences ────────────────────────────────────────
      final prefs = CacheHelper.prefs;
      final Map<String, dynamic> preferences =
          (backupData['preferences'] as Map<String, dynamic>?) ?? {};

      int restoredCount = 0;
      int skippedCount = 0;

      for (final entry
          in (restorePrefs
              ? preferences.entries
              : const <MapEntry<String, dynamic>>[])) {
        final key = entry.key;
        final value = entry.value;
        try {
          if (value == null) {
            // Case 44: a null in the backup never deletes local data.
            skippedCount++;
            currentItem++;
            continue;
          }
          final effectiveValue = _isAchievementKey(key)
              ? _mergeAchievementValue(prefs.get(key), value as Object)
              : value;
          if (effectiveValue == null) {
            skippedCount++;
            currentItem++;
            continue;
          } else if (effectiveValue is bool) {
            await prefs.setBool(key, effectiveValue);
            currentItem++;
            if (currentItem % 10 == 0 || currentItem == totalItems) {
              final fraction = currentItem / totalItems;
              final mapped = startProgress + fraction * (1.0 - startProgress);
              onProgress?.call(mapped);
            }
          } else if (effectiveValue is String) {
            await prefs.setString(key, effectiveValue);
            currentItem++;
            if (currentItem % 10 == 0 || currentItem == totalItems) {
              final fraction = currentItem / totalItems;
              final mapped = startProgress + fraction * (1.0 - startProgress);
              onProgress?.call(mapped);
            }
          } else if (effectiveValue is int) {
            await prefs.setInt(key, effectiveValue);
            currentItem++;
            if (currentItem % 10 == 0 || currentItem == totalItems) {
              final fraction = currentItem / totalItems;
              final mapped = startProgress + fraction * (1.0 - startProgress);
              onProgress?.call(mapped);
            }
          } else if (effectiveValue is double) {
            await prefs.setDouble(key, effectiveValue);
            currentItem++;
            if (currentItem % 10 == 0 || currentItem == totalItems) {
              final fraction = currentItem / totalItems;
              final mapped = startProgress + fraction * (1.0 - startProgress);
              onProgress?.call(mapped);
            }
          } else if (effectiveValue is num) {
            // JSON decode يرجع num — نقرر int أو double بناءً على القيمة
            if (effectiveValue == effectiveValue.toInt()) {
              await prefs.setInt(key, effectiveValue.toInt());
            } else {
              await prefs.setDouble(key, effectiveValue.toDouble());
            }
          } else if (effectiveValue is List) {
            // نتأكد إن كل عناصر الـ List نصوص قبل الحفظ
            final strList = effectiveValue
                .map((e) => e?.toString() ?? '')
                .toList();
            await prefs.setStringList(key, strList);
          } else {
            debugPrint(
              'Restore: ⚠️ skipped key "$key" — unknown type ${effectiveValue.runtimeType}',
            );
            skippedCount++;
            continue;
          }
          restoredCount++;
        } catch (e, stack) {
          AppLogger.logFailure('GoogleDrive', 'apply_pref_failed', e, stack);
          skippedCount++;
        }
      }
      debugPrint(
        'Restore: ✅ preferences — $restoredCount restored, $skippedCount skipped',
      );

      // 2. Restore Hive Bookmarks (Quran) ───────────────────────────────────
      // بنمسح العلامات المحلية بس لو القسم ده اتصدّر فعلًا، ومش في حالة
      // التصدير الانتقائي القديم اللي قايمته فاضية.
      if (restoreBookmarks &&
          !skipBookmarksClear &&
          backupData['bookmarks'] != null) {
        // لقطة قبل المسح — عشان نعرف كان فيه قد إيه قبل الاستعادة.
        var prevBookmarkCount = -1;
        try {
          if (BookmarkService.box.isOpen) {
            prevBookmarkCount = BookmarkService.box.length;
          }
        } catch (_) {}
        _lastApplyStats['bookmarksBefore'] = prevBookmarkCount;
        var cleared = false;
        try {
          if (!BookmarkService.box.isOpen) await BookmarkService.init();
          // Case 44: union — addBookmark is keyed by verse, so local
          // bookmarks survive and backup ones merge in. No clearAll.
          cleared = true;
          final List<dynamic> bookmarksData = backupData['bookmarks'] as List;
          var restoredBookmarks = 0;
          for (var bData in bookmarksData) {
            try {
              final verse = VerseModel(
                surahNumber: (bData['surahNumber'] as num).toInt(),
                verseNumber: (bData['verseNumber'] as num).toInt(),
                verse: bData['verse']?.toString() ?? '',
                fontFamily: bData['fontFamily']?.toString() ?? '',
                bookmarkedAt: DateTime.parse(bData['bookmarkedAt'].toString()),
                label: bData['label']?.toString(),
              );
              await BookmarkService.addBookmark(verse);
              restoredBookmarks++;
              currentItem++;
              if (currentItem % 10 == 0 || currentItem == totalItems) {
                final fraction = currentItem / totalItems;
                final mapped = startProgress + fraction * (1.0 - startProgress);
                onProgress?.call(mapped);
              }
            } catch (e, stack) {
              _lastApplyStats['bookmarkFailures'] =
                  (_lastApplyStats['bookmarkFailures'] as int) + 1;
              AppLogger.logFailure(
                'GoogleDrive',
                'apply_item_failed',
                e,
                stack,
                {'section': 'bookmarks'},
              );
            }
          }
          _lastApplyStats['bookmarksRestored'] = restoredBookmarks;
          debugPrint('Restore: ✅ bookmarks — $restoredBookmarks restored');
        } catch (e, stack) {
          AppLogger.logFailure(
            'GoogleDrive',
            'apply_section_failed',
            e,
            stack,
            {'section': 'bookmarks', 'fatal': !cleared},
          );
          // لو الفشل حصل قبل المسح (init أو clear)، دي مشكلة قاتلة:
          // ما نرجّعش true على استعادة ناقصة.
          if (!cleared) bookmarksFatal = true;
          debugPrint('Restore: ❌ bookmarks section error: $e');
        }
      } else if (skipBookmarksClear) {
        debugPrint(
          'Restore: ⏭️ bookmarks preserved — selective export with empty list',
        );
        AppLogger.logEvent('GoogleDrive', 'apply_skip_bookmarks', {
          'reason': 'selective_export_empty',
        });
      }

      // 2b. Restore Mushaf mistakes + students (Personal Mushaf) ─────────
      // مربوط بفئة العلامات مثل التصدير. قسم اختياري: ملفات قديمة مفيهاش
      // المفتاح أصلًا تُتخطى بدون مسح المحلي. خطأ هنا غير قاتل (مثل الختمات).
      if (restoreBookmarks && backupData['mistakes'] != null) {
        try {
          if (!MushafMistakeService.isInitialized) {
            await MushafMistakeService.init();
          }
          // Case 44: union — saveMistake is keyed by uniqueKey, so
          // local mistakes survive the restore. No clearAll.
          final List<dynamic> mistakesData = backupData['mistakes'] as List;
          var restoredMistakes = 0;
          for (var mData in mistakesData) {
            try {
              final mistake = MistakeModel.fromJson(
                Map<String, dynamic>.from(mData as Map),
              );
              await MushafMistakeService.saveMistake(mistake);
              restoredMistakes++;
              currentItem++;
              if (currentItem % 10 == 0 || currentItem == totalItems) {
                final fraction = currentItem / totalItems;
                final mapped = startProgress + fraction * (1.0 - startProgress);
                onProgress?.call(mapped);
              }
            } catch (e, stack) {
              _lastApplyStats['mistakeFailures'] =
                  (_lastApplyStats['mistakeFailures'] as int) + 1;
              AppLogger.logFailure(
                'GoogleDrive',
                'apply_item_failed',
                e,
                stack,
                {'section': 'mistakes'},
              );
            }
          }
          _lastApplyStats['mistakesRestored'] = restoredMistakes;
          debugPrint('Restore: ✅ mistakes — $restoredMistakes restored');
          final studentsData = backupData['mushaf_students'];
          if (studentsData is List) {
            var restoredStudents = 0;
            for (var sData in studentsData) {
              try {
                final student = MushafStudent.fromJson(
                  Map<String, dynamic>.from(sData as Map),
                );
                if (student.id.isEmpty) continue;
                await MushafMistakeService.studentsBox.put(
                  student.id,
                  jsonEncode(student.toJson()),
                );
                restoredStudents++;
              } catch (e, stack) {
                _lastApplyStats['studentFailures'] =
                    (_lastApplyStats['studentFailures'] as int) + 1;
                AppLogger.logFailure(
                  'GoogleDrive',
                  'apply_item_failed',
                  e,
                  stack,
                  {'section': 'mushaf_students'},
                );
              }
            }
            _lastApplyStats['mushafStudentsRestored'] = restoredStudents;
            debugPrint(
              'Restore: ✅ mushaf students — $restoredStudents restored',
            );
          }
        } catch (e, stack) {
          AppLogger.logFailure(
            'GoogleDrive',
            'apply_section_failed',
            e,
            stack,
            {'section': 'mistakes'},
          );
        }
      }

      // 3. Restore Hive Khatmas (Wird progress) ─────────────────────────────
      if (restoreKhatmas && backupData['khatmas'] != null) {
        try {
          final appBox = Hive.box('appDataBox');
          final Map<String, dynamic> khatmasMap = Map<String, dynamic>.from(
            backupData['khatmas'] as Map,
          );
          int kCount = 0;
          for (final entry in khatmasMap.entries) {
            if (entry.key.startsWith('khatma_') ||
                entry.key == 'completed_khatmas_list' ||
                entry.key == 'manual_completed_khatmas_count') {
              // Case 44: completed list unions, manual count takes the
              // max, an in-progress khatma never rewinds.
              final incoming = entry.value;
              if (incoming == null) {
                // null never deletes local progress
              } else if (entry.key == 'manual_completed_khatmas_count') {
                final local = appBox.get(entry.key);
                final merged = _mergeAchievementValue(
                  local is num ? local : null,
                  incoming as Object,
                );
                await appBox.put(entry.key, merged);
                kCount++;
              } else if (entry.key == 'completed_khatmas_list') {
                final local = appBox.get(entry.key);
                final localList = local is String
                    ? (jsonDecode(local) as List)
                    : (local is List ? local : const []);
                final incomingList = incoming is String
                    ? (jsonDecode(incoming) as List)
                    : (incoming is List ? incoming : const []);
                final seen = <String>{};
                final merged = <dynamic>[];
                for (final e in [...localList, ...incomingList]) {
                  if (seen.add(jsonEncode(e))) merged.add(e);
                }
                await appBox.put(
                  entry.key,
                  local is String || incoming is String
                      ? jsonEncode(merged)
                      : merged,
                );
                kCount++;
              } else {
                final local = appBox.get(entry.key);
                await appBox.put(
                  entry.key,
                  local == null
                      ? incoming
                      : _mergeAchievementValue(
                          local as Object,
                          incoming as Object,
                        ),
                );
                kCount++;
              }
            }
            currentItem++;
            if (currentItem % 10 == 0 || currentItem == totalItems) {
              final fraction = currentItem / totalItems;
              final mapped = startProgress + fraction * (1.0 - startProgress);
              onProgress?.call(mapped);
            }
          }
          debugPrint('Restore: ✅ khatmas — $kCount restored to appDataBox');
          _lastApplyStats['khatmasRestored'] = kCount;
        } catch (e, stack) {
          _lastApplyStats['khatmaFailures'] =
              (_lastApplyStats['khatmaFailures'] as int) + 1;
          AppLogger.logFailure(
            'GoogleDrive',
            'apply_section_failed',
            e,
            stack,
            {'section': 'khatmas'},
          );
        }
      }

      // 4. Re-schedule notifications once (debounced to avoid storm) ────────
      try {
        await PrayerService().scheduleNotificationsDebounced(
          reason: 'backup_restore',
        );
        debugPrint('Restore: ✅ notifications rescheduled');
      } catch (e, stack) {
        AppLogger.logFailure(
          'GoogleDrive',
          'apply_reschedule_failed',
          e,
          stack,
          {'stage': 'notifications'},
        );
      }
      try {
        NotificationService.rescheduleWird();
      } catch (e, stack) {
        AppLogger.logFailure(
          'GoogleDrive',
          'apply_reschedule_failed',
          e,
          stack,
          {'stage': 'wird'},
        );
      }
      // Custom reminder IDs live outside cancelAll: without this,
      // pre-restore reminders keep firing and restored ones are
      // never armed. rescheduleAll cancels all slots first.
      try {
        await CustomReminderService.rescheduleAll();
      } catch (e, stack) {
        AppLogger.logFailure(
          'GoogleDrive',
          'apply_reschedule_failed',
          e,
          stack,
          {'stage': 'custom_reminders'},
        );
      }

      debugPrint('Restore: ✅ complete');
      _lastApplyStats['restored'] = restoredCount;
      _lastApplyStats['skipped'] = skippedCount;
      final applyFailures =
          (_lastApplyStats['bookmarkFailures'] as int) +
          (_lastApplyStats['mistakeFailures'] as int) +
          (_lastApplyStats['studentFailures'] as int) +
          (_lastApplyStats['khatmaFailures'] as int);
      AppLogger.logEvent('GoogleDrive', 'apply_result', {
        'outcome': bookmarksFatal
            ? 'failure'
            : (applyFailures > 0 ? 'partial_failure' : 'success'),
        'restored': restoredCount,
        'skipped': skippedCount,
        ..._lastApplyStats,
      });
      if (bookmarksFatal) {
        // قسم العلامات فشل قبل ما نمسح — ما نرجّعش true على استعادة ناقصة.
        debugPrint(
          'Restore: ❌ bookmarks section failed before clearing — reporting failure',
        );
        return false;
      }
      return true;
    } catch (e, stack) {
      AppLogger.logFailure('GoogleDrive', 'apply_failed', e, stack);
      return false;
    }
  }

  static bool _isSyncing = false;
  static bool get isSyncing => _isSyncing;

  /// Restores the signed-in account silently for background work, then obtains
  /// a fresh token for the appData scope from that account's authorization client.
  /// Gets an authenticated Drive session. Returns null if auth fails.
  ///
  /// ملحوظة مهمة (مؤكدة من لوج حقيقي 2026-11-29): في google_sign_in 7.x
  /// مفيش طريقة موثوقة لتجديد الجلسة من الـ background isolate بدون UI —
  /// الإيميل اللي اتسجّل بيه تسجيل الدخول الواحد في الواجهة (بيتحفظ في
  /// `signIn` / المصادقة التفاعلية). AccountManager بيتبنّى الحساب من
  /// الإيميل ده من غير ما يعدّ الحسابات — فمش محتاج صلاحية GET_ACCOUNTS.
  /// بيرجع null لو مفيش إيميل محفوظ (يعني مفيش تسجيل دخول حصل أصلًا).
  static String? _storedSyncEmail() {
    try {
      final email = CacheHelper.prefs.getString('last_sync_email');
      return (email == null || email.isEmpty) ? null : email;
    } catch (_) {
      return null;
    }
  }

  /// سلم المصادقة (بالترتيب):
  /// 1. `attemptLightweightAuthentication` بتاع الـ plugin — المصادقة
  ///    الصامتة بتمر عبر Credential Manager اللي محتاج Activity، والـ
  ///    isolate بتاع المنبّه مفيهوش Activity، فبيرجع null فورًا (17-55ms)
  ///    في الخلفية حتى بعد تسجيل دخول ناجح في الواجهة.
  /// 2. التوكن الصامت الأصلي: `DriveNativeAuth` بيطلب من AccountManager
  ///    توكن جديد لنفس المنح (scope) اللي اتسجّل في تسجيل الدخول الواحد
  ///    في الواجهة — من غير Activity ومن غير UI. ده اللي بيخلي المزامنة
  ///    التلقائية تشتغل لوحدها بعد تسجيل دخول واحد. مفيش refresh token
  ///    متخزّن ولا client secret: نظام التشغيل هو اللي بيجدّد التوكن.
  /// 3. المصادقة التفاعلية (allowUI=true بس): المستخدم يسجّل دخول Drive
  ///    من الإعدادات. لو كل ده فشل في الخلفية، المزامنة التلقائية لازم
  ///    تميّز الحالة دي (auth_unavailable_background) وتوقف إعادة المحاولة
  ///    بصمت (5/15/60 دقيقة)، وتسيب علم المزامنة المعلّقة لما المستخدم يفتح التطبيق.
  static Future<_DriveSession?> _getDriveApi({
    bool allowUI = true,
    // Read-only verification must not persist anything: the interactive
    // sign-in normally caches the account email for background sync.
    bool persistSyncEmail = true,
  }) async {
    _lastAuthenticationFailureReason = null;
    _lastNativeTokenFailureReason = null;
    AppLogger.logEvent('GoogleDrive', 'authentication_resolution_started', {
      'allowUI': allowUI,
      'cached_account_available': _cachedAccount != null,
    });
    try {
      await _ensureInitialized();
      const scopes = [drive.DriveApi.driveAppdataScope];
      var account = _cachedAccount;
      var lightweightOutcome = 'not_attempted';

      // Scheduled Android callbacks run in a fresh isolate, so restore the
      // account before asking its authorization client for a fresh token.
      try {
        final restored = await GoogleSignIn.instance
            .attemptLightweightAuthentication();
        if (restored != null) {
          account = restored;
          _cachedAccount = restored;
          lightweightOutcome = 'account_restored';
        } else {
          lightweightOutcome = 'returned_null';
        }
      } catch (error) {
        lightweightOutcome = 'exception_${error.runtimeType}';
        AppLogger.logEvent('GoogleDrive', 'silent_account_restore_failed', {
          'reason': lightweightOutcome,
          'allowUI': allowUI,
        });
      }
      AppLogger.logEvent('GoogleDrive', 'lightweight_authentication_finished', {
        'outcome': lightweightOutcome,
        'allowUI': allowUI,
        'account_available': account != null,
      });

      if (account != null) {
        var authHeaders = await account.authorizationClient
            .authorizationHeaders(scopes, promptIfNecessary: false);
        var headersOutcome = authHeaders != null && authHeaders.isNotEmpty
            ? 'available_without_prompt'
            : 'empty_without_prompt';
        if ((authHeaders == null || authHeaders.isEmpty) && allowUI) {
          authHeaders = await account.authorizationClient.authorizationHeaders(
            scopes,
            promptIfNecessary: true,
          );
          headersOutcome = authHeaders != null && authHeaders.isNotEmpty
              ? 'available_after_prompt'
              : 'empty_after_prompt';
        }
        AppLogger.logEvent('GoogleDrive', 'authorization_headers_resolved', {
          'outcome': headersOutcome,
          'allowUI': allowUI,
        });
        if (authHeaders != null && authHeaders.isNotEmpty) {
          _cachedAuthHeaders = authHeaders;
          AppLogger.logEvent(
            'GoogleDrive',
            'authentication_resolution_finished',
            {'outcome': 'authorized', 'allowUI': allowUI},
          );
          final client = GoogleAuthClient(authHeaders);
          return _DriveSession(drive.DriveApi(client), client, account.email);
        }
      }

      // الخطوة 2 — التوكن الصامت الأصلي (AccountManager): الـ plugin فشل
      // يرجّع حساب/توكن في الخلفية لأن Credential Manager محتاج Activity.
      // AccountManager بيقدر يصدر توكن جديد لنفس المنح اللي اتسجّل في
      // تسجيل الدخول الواحد في الواجهة، من غير Activity ومن غير UI. لو
      // رجّع توكن، المزامنة بتكمل من غير ما المستخدم يعمل أي حاجة — ده
      // المطلوب أصلًا: تسجيل دخول واحد وبعدها تشتغل لوحدها.
      final nativeEmail = account?.email ?? _storedSyncEmail();
      if (nativeEmail != null && nativeEmail.isNotEmpty) {
        final nativeToken = await DriveNativeAuth.getAccessToken(
          email: nativeEmail,
        );
        if (nativeToken != null) {
          final authHeaders = DriveNativeAuth.headersForToken(nativeToken);
          _cachedAuthHeaders = authHeaders;
          AppLogger.logEvent('GoogleDrive', 'native_token_authorized', {
            'allowUI': allowUI,
            'had_plugin_account': account != null,
          });
          AppLogger.logEvent(
            'GoogleDrive',
            'authentication_resolution_finished',
            {'outcome': 'authorized_native', 'allowUI': allowUI},
          );
          final client = GoogleAuthClient(authHeaders);
          return _DriveSession(
            drive.DriveApi(client),
            client,
            nativeEmail,
            authSource: _DriveAuthSource.native,
            nativeToken: nativeToken,
          );
        }
        _lastNativeTokenFailureReason = DriveNativeAuth.lastFailureReason;
        AppLogger.logEvent('GoogleDrive', 'native_token_unavailable', {
          'allowUI': allowUI,
          'had_plugin_account': account != null,
          'native_token_failure_reason': _lastNativeTokenFailureReason,
          'interaction_required': lastFailureNeedsInteraction,
        });
      }

      if (allowUI) {
        AppLogger.logEvent('GoogleDrive', 'interactive_authentication_started');
        account = await GoogleSignIn.instance.authenticate(scopeHint: scopes);
        _cachedAccount = account;
        if (persistSyncEmail) {
          await CacheHelper.prefs.setString('last_sync_email', account.email);
        }
        final authHeaders = await account.authorizationClient
            .authorizationHeaders(scopes, promptIfNecessary: true);
        AppLogger.logEvent(
          'GoogleDrive',
          'interactive_authorization_resolved',
          {'headers_available': authHeaders != null && authHeaders.isNotEmpty},
        );
        if (authHeaders != null && authHeaders.isNotEmpty) {
          _cachedAuthHeaders = authHeaders;
          AppLogger.logEvent(
            'GoogleDrive',
            'authentication_resolution_finished',
            {'outcome': 'authorized_after_interaction', 'allowUI': true},
          );
          final client = GoogleAuthClient(authHeaders);
          return _DriveSession(drive.DriveApi(client), client, account.email);
        }
      }
      _cachedAuthHeaders = null;
      AppLogger.logEvent('GoogleDrive', 'authentication_resolution_finished', {
        'outcome': account == null
            ? 'no_account_available'
            : 'authorization_headers_unavailable',
        'allowUI': allowUI,
        'requires_foreground_reauthentication': !allowUI,
      });
      _lastAuthenticationFailureReason = !allowUI
          ? 'auth_unavailable_background'
          : account == null
          ? 'no_account_available'
          : 'authorization_headers_unavailable';
      return null;
    } catch (e) {
      _lastAuthenticationFailureReason =
          DriveSyncPolicy.classifySyncError(e) ==
              SyncResult.authUnavailableBackground
          ? 'auth_unavailable_background'
          : 'exception_${e.runtimeType}';
      AppLogger.logEvent('GoogleDrive', 'authentication_resolution_failed', {
        'reason': 'exception_${e.runtimeType}',
        'allowUI': allowUI,
      });
      AppLogger.log('GoogleDrive', '_getDriveApi error type: ${e.runtimeType}');
      debugPrint('Google Drive: _getDriveApi error type: ${e.runtimeType}');
      return null;
    }
  }

  static Future<T> _driveRequest<T>({
    required _DriveSession session,
    required Future<T> Function(drive.DriveApi api) request,
    required String operation,
    required bool allowUI,
  }) async {
    try {
      return await request(session.api);
    } on drive.DetailedApiRequestError catch (error) {
      if (!DriveSyncDiagnostics.requiresAuthorizationRefresh(error)) rethrow;
      final authorization = _cachedAuthHeaders?['Authorization'];
      final token = authorization?.startsWith('Bearer ') == true
          ? authorization!.substring('Bearer '.length)
          : null;
      if (token != null) {
        if (session.authSource == _DriveAuthSource.native) {
          // التوكن الأصلي بيتشال من AccountManager عشان الطلب الجاي يصدر
          // توكن جديد؛ الـ plugin معندوش التوكن ده أصلًا.
          try {
            await DriveNativeAuth.invalidateAccessToken(token);
          } catch (_) {
            // Continue with a silent restore; never log or persist the token.
          }
        } else if (_cachedAccount != null) {
          try {
            await _cachedAccount!.authorizationClient.clearAuthorizationToken(
              accessToken: token,
            );
          } catch (_) {
            // Continue with a silent restore; never log or persist the token.
          }
        }
      }
      _cachedAuthHeaders = null;
      AppLogger.logEvent('GoogleDrive', 'unauthorized_token_refresh', {
        'operation': operation,
        'statusCode': error.status,
        'retryCount': 1,
      });
      final refreshedSession = await _getDriveApi(allowUI: allowUI);
      if (refreshedSession == null) rethrow;
      try {
        return await request(refreshedSession.api);
      } finally {
        refreshedSession.close();
      }
    }
  }

  static Future<GoogleSignInAccount?> signIn() async {
    try {
      final session = await _getDriveApi(allowUI: true);
      if (session != null) {
        session.close();
        AppLogger.logEvent('GoogleDrive', 'sign_in_finished', {
          'outcome': _cachedAccount != null
              ? 'authorized'
              : 'authorized_native_no_cached_account',
        });
        return _cachedAccount;
      }
      AppLogger.logEvent('GoogleDrive', 'sign_in_finished', {
        'outcome': 'failure',
        'reason': 'no_session',
      });
    } catch (e, stack) {
      AppLogger.logFailure('GoogleDrive', 'sign_in_failed', e, stack);
    }
    return null;
  }

  /// ترويسات مصادقة لربط أخطاء المعلم والطالب بملف درايف مشترك.
  ///
  /// النسخ الاحتياطي يبقى على صلاحية `drive.appdata` الضيقة، لكن ملف
  /// الأخطاء ينشئه حساب ويحرّره حساب آخر عبر اللينك، وصلاحية
  /// `drive.file` لا تصل لملف أنشأه حساب آخر — لذا تُطلب صلاحية Drive
  /// الأوسع هنا فقط، وقت الربط ([prompt] = true) وبعد شرح عربي في
  /// الواجهة. المزامنة التلقائية تستدعيها بـ prompt=false فلا يظهر
  /// أي طلب صلاحية مفاجئ؛ لو لم تُمنح بعد ترجع null بهدوء.
  static Future<Map<String, String>?> driveLinkAuthHeaders({
    required bool prompt,
  }) async {
    try {
      await _ensureInitialized();
      const scopes = [drive.DriveApi.driveScope];
      var account = _cachedAccount;
      account ??= await GoogleSignIn.instance
          .attemptLightweightAuthentication();
      if (account == null && prompt) {
        account = await GoogleSignIn.instance.authenticate(scopeHint: scopes);
      }
      if (account == null) {
        AppLogger.logEvent('GoogleDrive', 'drive_link_auth_failed', {
          'reason': 'no_account',
          'prompt': prompt,
        });
        return null;
      }
      _cachedAccount = account;
      final headers = await account.authorizationClient.authorizationHeaders(
        scopes,
        promptIfNecessary: prompt,
      );
      if (headers == null || headers.isEmpty) {
        AppLogger.logEvent('GoogleDrive', 'drive_link_auth_failed', {
          'reason': 'headers_unavailable',
          'prompt': prompt,
        });
        return null;
      }
      await CacheHelper.prefs.setString('last_sync_email', account.email);
      return headers;
    } catch (e, stack) {
      AppLogger.logFailure('GoogleDrive', 'drive_link_auth_failed', e, stack, {
        'prompt': prompt,
      });
      return null;
    }
  }

  static Future<void> signOut() async {
    try {
      await _ensureInitialized();
    } catch (e, stack) {
      AppLogger.logFailure('GoogleDrive', 'sign_out_failed', e, stack, {
        'stage': 'initialize',
      });
    }
    // disconnect() بيمسح الجلسة المخزنة نهائيًا فتبديل الحساب يبقى ممكن —
    // signOut() لوحده كان بيسيب الجلسة ترجع صامتة لنفس الحساب.
    // (نداء dynamic عشان لو الـ API مش موجود في نسخة google_sign_in
    // المثبتة، الكود يكمّل بـ signOut بدل ما يفشل في الترجمة.)
    try {
      await (GoogleSignIn.instance as dynamic).disconnect();
    } catch (e, stack) {
      AppLogger.logFailure('GoogleDrive', 'sign_out_failed', e, stack, {
        'stage': 'disconnect',
        'fallback': 'sign_out',
      });
      try {
        await GoogleSignIn.instance.signOut();
      } catch (e2, stack2) {
        AppLogger.logFailure('GoogleDrive', 'sign_out_failed', e2, stack2, {
          'stage': 'sign_out',
        });
      }
    }
    _cachedAccount = null;
    _cachedAuthHeaders = null;
    _lastAuthenticationFailureReason = null;
    try {
      final prefs = CacheHelper.prefs;
      await prefs.remove('last_sync_email');
      await prefs.remove('last_sync_time');
    } catch (e, stack) {
      AppLogger.logFailure('GoogleDrive', 'sign_out_failed', e, stack, {
        'stage': 'prefs',
      });
    }
    // تسجيل الخروج لازم يوقف المزامنة التلقائية — قبل كده المنبّه 888
    // كان بيفضل يضرب كل يوم ويفشل بصمت بعد الخروج.
    try {
      await toggleAutoSync(false, reason: 'sign_out');
    } catch (e, stack) {
      AppLogger.logFailure('GoogleDrive', 'sign_out_failed', e, stack, {
        'stage': 'cancel_auto_sync',
      });
    }
    _isGoogleSignInInitialized = false;
    AppLogger.logEvent('GoogleDrive', 'sign_out_finished', {});
  }

  /// غلاف متوافق مع الكود القديم — بيرجع bool بس.
  static Future<bool> syncToDrive({
    bool allowUI = true,
    void Function(double)? onProgress,
  }) async {
    final outcome = await syncToDriveDetailed(
      allowUI: allowUI,
      onProgress: onProgress,
    );
    return outcome.isSuccess;
  }

  /// رفع مفصّل: بيرجع سبب الفشل مش true/false بس.
  static Future<SyncOutcome> syncToDriveDetailed({
    bool allowUI = true,
    void Function(double)? onProgress,
  }) async {
    if (_isSyncing) {
      await _recordDiagnosis(
        direction: 'up',
        result: SyncResult.alreadyRunning,
        step: 'lock',
        detail: 'مزامنة أخرى جارية بالفعل',
      );
      AppLogger.logEvent('GoogleDrive', 'sync_blocked', {
        'reason': 'already_running',
        'direction': 'up',
      });
      return const SyncOutcome(
        SyncResult.alreadyRunning,
        'مزامنة أخرى جارية بالفعل',
      );
    }
    _isSyncing = true;
    final sw = Stopwatch()..start();
    try {
      var outcome = await _syncToDriveAttempt(
        allowUI: allowUI,
        onProgress: onProgress,
        isRetry: false,
      );
      // محاولة واحدة بس على خطأ توكن — التوكن ممكن يكون خلص أثناء الرفع.
      if (outcome.result == SyncResult.authFailed) {
        AppLogger.logEvent('GoogleDrive', 'auth_retry', {'direction': 'up'});
        outcome = await _syncToDriveAttempt(
          allowUI: allowUI,
          onProgress: onProgress,
          isRetry: true,
        );
      }
      await _recordDiagnosis(
        direction: 'up',
        result: outcome.result,
        step: outcome.result == SyncResult.success ? 'done' : 'failed',
        detail: outcome.message,
        durationMs: sw.elapsedMilliseconds,
        remoteModifiedTime: _lastSyncContext['remoteModifiedTime'],
        localLastSyncTime: _lastSyncContext['localLastSyncTime'],
      );
      return outcome;
    } finally {
      _isSyncing = false;
    }
  }

  static Future<SyncOutcome> _syncToDriveAttempt({
    required bool allowUI,
    void Function(double)? onProgress,
    required bool isRetry,
  }) async {
    final startedAt = DateTime.now();
    final stopwatch = Stopwatch()..start();
    var outcome = 'failure';
    var reason = 'unclassified_failure';
    var operation = 'authenticate';
    try {
      AppLogger.logEvent('GoogleDrive', 'upload_started', {
        'startedAt': startedAt.toIso8601String(),
        'allowUI': allowUI,
        'retry': isRetry,
      });
      debugPrint('Google Drive: Starting Sync to Drive...');
      final session = await _getDriveApi(allowUI: allowUI);
      if (session == null) {
        reason =
            'authentication_${_lastAuthenticationFailureReason ?? 'unavailable'}';
        debugPrint('Google Drive: Auth failed or cancelled.');
        if (_lastAuthenticationFailureReason == 'auth_unavailable_background') {
          return const SyncOutcome(
            SyncResult.authUnavailableBackground,
            'الجلسة غير متاحة في الخلفية — افتح التطبيق وسجّل دخول Drive من الإعدادات',
          );
        }
        return const SyncOutcome(
          SyncResult.authFailed,
          'تعذر تسجيل الدخول إلى Google Drive',
        );
      }
      try {
        onProgress?.call(0.1);
        operation = 'generate_backup';
        final backupData = await _generateBackupData();
        onProgress?.call(0.3);
        final content = jsonEncode(backupData);
        onProgress?.call(0.5);
        final bytes = utf8.encode(content);
        onProgress?.call(0.7);

        operation = 'list_backup_files';
        final remote = await _findRemoteBackup(session);
        AppLogger.logEvent('GoogleDrive', 'list_result', {
          'found': remote != null,
          'remoteModifiedTime': remote?.modifiedTime?.toIso8601String(),
        });
        onProgress?.call(0.8);

        // حارس التعارض: ما نكتبش فوق نسخة أحدث على جهاز تاني.
        final prefs = CacheHelper.prefs;
        final lastSyncStr = prefs.getString('last_sync_time');
        final lastSync = lastSyncStr == null
            ? null
            : DateTime.tryParse(lastSyncStr);
        _lastSyncContext = {
          'remoteModifiedTime': remote?.modifiedTime?.toIso8601String(),
          'localLastSyncTime': lastSyncStr,
        };
        if (DriveSyncPolicy.isRemoteNewer(
          remoteModifiedTime: remote?.modifiedTime,
          lastSyncTime: lastSync,
        )) {
          AppLogger.logEvent('GoogleDrive', 'conflict_detected', {
            'remoteModifiedTime': remote!.modifiedTime!.toIso8601String(),
            'localLastSyncTime': lastSyncStr,
          });
          return const SyncOutcome(
            SyncResult.conflictRemoteNewer,
            'يوجد نسخة أحدث على Google Drive (من جهاز آخر) — استعد منها أولًا قبل الرفع',
          );
        }

        final media = drive.Media(Stream.value(bytes), bytes.length);
        if (remote != null) {
          final driveFile = drive.File()..name = _backupFileName;
          operation = 'update_existing_backup';
          await _driveRequest(
            session: session,
            operation: operation,
            allowUI: allowUI,
            request: (api) => api.files
                .update(driveFile, remote.id, uploadMedia: media)
                .timeout(const Duration(minutes: 2)),
          );
          AppLogger.logEvent('GoogleDrive', 'upload_written', {
            'operation': 'update_existing_backup',
            'payloadBytes': bytes.length,
          });
          onProgress?.call(1.0);
        } else {
          final driveFile = drive.File()
            ..name = _backupFileName
            ..parents = ['appDataFolder'];
          operation = 'create_backup';
          await _driveRequest(
            session: session,
            operation: operation,
            allowUI: allowUI,
            request: (api) => api.files
                .create(driveFile, uploadMedia: media)
                .timeout(const Duration(minutes: 2)),
          );
          AppLogger.logEvent('GoogleDrive', 'upload_written', {
            'operation': 'create_backup',
            'payloadBytes': bytes.length,
          });
          onProgress?.call(1.0);
        }

        await prefs.setString(
          'last_sync_time',
          DateTime.now().toIso8601String(),
        );
        await prefs.setString('last_sync_email', session.email);
        outcome = 'success';
        reason = 'backup_uploaded';
        debugPrint('Google Drive: Sync Up Successful.');
        return const SyncOutcome(
          SyncResult.success,
          'تمت المزامنة مع Google Drive بنجاح',
        );
      } finally {
        session.close();
      }
    } catch (e) {
      final failure = DriveSyncDiagnostics.failureFields(
        e,
        operation: operation,
      );
      reason = failure['reason']?.toString() ?? 'exception_${e.runtimeType}';
      if (e is drive.DetailedApiRequestError) {
        AppLogger.logEvent('GoogleDrive', 'upload_api_request_failed', {
          ...Map<String, dynamic>.from(failure),
          'allowUI': allowUI,
        });
      }
      AppLogger.logEvent('GoogleDrive', 'upload_error', {'error': '$e'});
      debugPrint('Google Drive Sync Up error type: ${e.runtimeType}');
      final result = DriveSyncPolicy.classifySyncError(e);
      final message = switch (result) {
        SyncResult.noNetwork =>
          'لا يوجد اتصال بالإنترنت — تحقق من الشبكة وأعد المحاولة',
        SyncResult.authUnavailableBackground =>
          'الجلسة غير متاحة في الخلفية — افتح التطبيق وسجّل دخول Drive من الإعدادات',
        SyncResult.authFailed => 'انتهت صلاحية الجلسة — أعد تسجيل الدخول',
        SyncResult.cancelled => 'تم إلغاء العملية',
        _ => 'خطأ غير معروف أثناء الرفع: $e',
      };
      return SyncOutcome(result, message);
    } finally {
      AppLogger.logEvent('GoogleDrive', 'upload_finished', {
        'outcome': outcome,
        'reason': reason,
        'startedAt': startedAt.toIso8601String(),
        'finishedAt': DateTime.now().toIso8601String(),
        'durationMs': stopwatch.elapsedMilliseconds,
        'allowUI': allowUI,
      });
    }
  }

  /// غلاف متوافق مع الكود القديم — بيرجع bool بس.
  static Future<bool> syncFromDrive({
    bool allowUI = true,
    void Function(double)? onProgress,
  }) async {
    final outcome = await syncFromDriveDetailed(
      allowUI: allowUI,
      onProgress: onProgress,
    );
    return outcome.isSuccess;
  }

  /// تنزيل مفصّل: بيرجع سبب الفشل مش true/false بس.
  static Future<SyncOutcome> syncFromDriveDetailed({
    bool allowUI = true,
    void Function(double)? onProgress,
  }) async {
    if (_isSyncing) {
      await _recordDiagnosis(
        direction: 'down',
        result: SyncResult.alreadyRunning,
        step: 'lock',
        detail: 'مزامنة أخرى جارية بالفعل',
      );
      AppLogger.logEvent('GoogleDrive', 'sync_blocked', {
        'reason': 'already_running',
        'direction': 'down',
      });
      return const SyncOutcome(
        SyncResult.alreadyRunning,
        'مزامنة أخرى جارية بالفعل',
      );
    }
    _isSyncing = true;
    final sw = Stopwatch()..start();
    try {
      var outcome = await _syncFromDriveAttempt(
        allowUI: allowUI,
        onProgress: onProgress,
        isRetry: false,
      );
      if (outcome.result == SyncResult.authFailed) {
        AppLogger.logEvent('GoogleDrive', 'auth_retry', {'direction': 'down'});
        outcome = await _syncFromDriveAttempt(
          allowUI: allowUI,
          onProgress: onProgress,
          isRetry: true,
        );
      }
      await _recordDiagnosis(
        direction: 'down',
        result: outcome.result,
        step: outcome.result == SyncResult.success ? 'done' : 'failed',
        detail: outcome.message,
        durationMs: sw.elapsedMilliseconds,
        remoteModifiedTime: _lastSyncContext['remoteModifiedTime'],
        localLastSyncTime: _lastSyncContext['localLastSyncTime'],
      );
      return outcome;
    } finally {
      _isSyncing = false;
    }
  }

  /// «تحقق من النسخة» — read-only verification of the Drive backup.
  ///
  /// Downloads the backup JSON and returns a summary (backup date,
  /// صلاتي records, streak, wird progress) WITHOUT applying anything:
  /// no [_applyBackupData], no preference/Hive writes, no
  /// `last_sync_time`/`last_sync_email` update, no diagnosis record.
  /// The only state touched is the in-memory [_isSyncing] guard (so a
  /// real sync cannot run concurrently) and the auth session itself.
  static Future<BackupVerificationResult> verifyDriveBackup() async {
    if (_isSyncing) {
      AppLogger.logEvent('GoogleDrive', 'verify_finished', {
        'outcome': 'skipped',
        'reason': 'already_running',
      });
      return const BackupVerificationResult.failure(
        'هناك عملية مزامنة قيد التنفيذ — انتظر حتى تنتهي ثم حاول مجددًا',
      );
    }
    _isSyncing = true;
    try {
      final session = await _getDriveApi(
        allowUI: true,
        persistSyncEmail: false,
      );
      if (session == null) {
        AppLogger.logEvent('GoogleDrive', 'verify_finished', {
          'outcome': 'failure',
          'reason': 'auth_unavailable',
        });
        return const BackupVerificationResult.failure(
          'تعذر تسجيل الدخول إلى Google Drive',
        );
      }
      try {
        final remote = await _findRemoteBackup(session);
        if (remote == null) {
          AppLogger.logEvent('GoogleDrive', 'verify_finished', {
            'outcome': 'failure',
            'reason': 'no_backup',
          });
          return const BackupVerificationResult.failure(
            'لا توجد نسخة احتياطية على Google Drive بعد',
          );
        }
        final response =
            (await _driveRequest(
                  session: session,
                  operation: 'verify_download_backup',
                  allowUI: true,
                  request: (api) => api.files
                      .get(
                        remote.id,
                        downloadOptions: drive.DownloadOptions.fullMedia,
                      )
                      .timeout(const Duration(minutes: 3)),
                ))
                as drive.Media;
        final dataBytes = <int>[];
        await for (final chunk in response.stream) {
          dataBytes.addAll(chunk);
        }
        final decoded =
            await compute(jsonDecode, utf8.decode(dataBytes))
                as Map<String, dynamic>;
        if (!BackupPayloadValidator.isValid(decoded)) {
          AppLogger.logEvent('GoogleDrive', 'verify_finished', {
            'outcome': 'failure',
            'reason': 'invalid_payload',
          });
          return const BackupVerificationResult.failure(
            'النسخة الموجودة على Google Drive غير صالحة أو تالفة',
          );
        }
        AppLogger.logEvent('GoogleDrive', 'verify_finished', {
          'outcome': 'success',
        });
        return BackupVerificationResult.success(
          BackupVerificationSummary.fromPayload(
            decoded,
            remoteModifiedTime: remote.modifiedTime,
          ),
        );
      } finally {
        session.close();
      }
    } catch (e, stack) {
      AppLogger.logFailure('GoogleDrive', 'verify_failed', e, stack);
      final result = DriveSyncPolicy.classifySyncError(e);
      return BackupVerificationResult.failure(
        result == SyncResult.noNetwork
            ? 'لا يوجد اتصال بالإنترنت — تحقق من الشبكة وأعد المحاولة'
            : 'تعذر التحقق من النسخة (${e.runtimeType})',
      );
    } finally {
      _isSyncing = false;
    }
  }

  static Future<SyncOutcome> _syncFromDriveAttempt({
    required bool allowUI,
    void Function(double)? onProgress,
    required bool isRetry,
  }) async {
    final startedAt = DateTime.now();
    final stopwatch = Stopwatch()..start();
    var outcome = 'failure';
    var reason = 'unclassified_failure';
    var operation = 'authenticate';
    try {
      AppLogger.logEvent('GoogleDrive', 'restore_started', {
        'startedAt': startedAt.toIso8601String(),
        'allowUI': allowUI,
        'retry': isRetry,
      });
      debugPrint('Google Drive: Starting Sync from Drive...');
      final session = await _getDriveApi(allowUI: allowUI);
      if (session == null) {
        reason = 'authentication_unavailable_or_cancelled';
        if (_lastAuthenticationFailureReason == 'auth_unavailable_background') {
          return const SyncOutcome(
            SyncResult.authUnavailableBackground,
            'الجلسة غير متاحة في الخلفية — افتح التطبيق وسجّل دخول Drive من الإعدادات',
          );
        }
        return const SyncOutcome(
          SyncResult.authFailed,
          'تعذر تسجيل الدخول إلى Google Drive',
        );
      }
      try {
        operation = 'list_backup_files';
        final remote = await _findRemoteBackup(session);
        AppLogger.logEvent('GoogleDrive', 'list_result', {
          'found': remote != null,
          'remoteModifiedTime': remote?.modifiedTime?.toIso8601String(),
        });
        onProgress?.call(0.3);
        if (remote == null) {
          reason = 'no_backup_found';
          debugPrint('Google Drive: No backup found.');
          return const SyncOutcome(
            SyncResult.noBackupFound,
            'لا توجد نسخة احتياطية على Google Drive بعد',
          );
        }
        _lastSyncContext = {
          'remoteModifiedTime': remote.modifiedTime?.toIso8601String(),
          'localLastSyncTime': CacheHelper.prefs.getString('last_sync_time'),
        };

        operation = 'download_backup';
        final response =
            (await _driveRequest(
                  session: session,
                  operation: operation,
                  allowUI: allowUI,
                  request: (api) => api.files
                      .get(
                        remote.id,
                        downloadOptions: drive.DownloadOptions.fullMedia,
                      )
                      .timeout(const Duration(minutes: 3)),
                ))
                as drive.Media;

        final List<int> dataBytes = [];
        await for (var chunk in response.stream) {
          dataBytes.addAll(chunk);
        }
        AppLogger.logEvent('GoogleDrive', 'restore_download_finished', {
          'downloadBytes': dataBytes.length,
          'durationMs': stopwatch.elapsedMilliseconds,
        });
        AppLogger.logEvent('GoogleDrive', 'download_ok', {
          'bytes': dataBytes.length,
        });
        onProgress?.call(0.5);

        final content = utf8.decode(dataBytes);
        final decoded =
            await compute(jsonDecode, content) as Map<String, dynamic>;
        onProgress?.call(0.7);
        final result = await _applyBackupData(
          decoded,
          onProgress: onProgress,
          startProgress: 0.7,
        );

        if (result) {
          final prefs = CacheHelper.prefs;
          await prefs.setString(
            'last_sync_time',
            DateTime.now().toIso8601String(),
          );
          await prefs.setString('last_sync_email', session.email);
          onProgress?.call(1.0);
          debugPrint('Google Drive: Sync Down Successful.');
          outcome = 'success';
          reason = 'backup_downloaded_and_applied';
          return const SyncOutcome(
            SyncResult.success,
            'تمت استعادة البيانات من Google Drive بنجاح',
          );
        }
        reason = 'backup_validation_or_application_failed';
        return SyncOutcome(
          SyncResult.unknownError,
          'فشلت الاستعادة أثناء تطبيق النسخة (راجع التشخيص — restored: ${_lastApplyStats['restored']}, bookmarkFailures: ${_lastApplyStats['bookmarkFailures']})',
        );
      } finally {
        session.close();
      }
    } catch (e) {
      final failure = DriveSyncDiagnostics.failureFields(
        e,
        operation: operation,
      );
      reason = failure['reason']?.toString() ?? 'exception_${e.runtimeType}';
      if (e is drive.DetailedApiRequestError) {
        AppLogger.logEvent('GoogleDrive', 'restore_api_request_failed', {
          ...Map<String, dynamic>.from(failure),
          'allowUI': allowUI,
        });
      }
      AppLogger.logEvent('GoogleDrive', 'download_error', {'error': '$e'});
      debugPrint('Google Drive Sync Down error type: ${e.runtimeType}');
      final result = DriveSyncPolicy.classifySyncError(e);
      final message = switch (result) {
        SyncResult.noNetwork =>
          'لا يوجد اتصال بالإنترنت — تحقق من الشبكة وأعد المحاولة',
        SyncResult.authUnavailableBackground =>
          'الجلسة غير متاحة في الخلفية — افتح التطبيق وسجّل دخول Drive من الإعدادات',
        SyncResult.authFailed => 'انتهت صلاحية الجلسة — أعد تسجيل الدخول',
        SyncResult.cancelled => 'تم إلغاء العملية',
        _ => 'خطأ غير معروف أثناء التنزيل: $e',
      };
      return SyncOutcome(result, message);
    } finally {
      AppLogger.logEvent('GoogleDrive', 'restore_finished', {
        'outcome': outcome,
        'reason': reason,
        'startedAt': startedAt.toIso8601String(),
        'finishedAt': DateTime.now().toIso8601String(),
        'durationMs': stopwatch.elapsedMilliseconds,
        'allowUI': allowUI,
      });
    }
  }

  /// مزامنة ذكية للخلفية: لو السحابة أحدث من آخر مزامنة محلية → تنزيل،
  /// غير كده → رفع. بترجع cancelled لو المزامنة التلقائية متوقفة.
  static Future<SyncOutcome> smartSync({bool allowUI = false}) async {
    try {
      final prefs = CacheHelper.prefs;
      if (prefs.getBool('auto_sync_drive') != true) {
        AppLogger.logEvent('GoogleDrive', 'smart_sync_finished', {
          'outcome': 'skipped',
          'reason': 'auto_sync_disabled',
        });
        return const SyncOutcome(
          SyncResult.cancelled,
          'المزامنة التلقائية متوقفة',
        );
      }
      final session = await _getDriveApi(allowUI: allowUI);
      if (session == null) {
        if (_lastAuthenticationFailureReason == 'auth_unavailable_background') {
          return const SyncOutcome(
            SyncResult.authUnavailableBackground,
            'الجلسة غير متاحة في الخلفية — افتح التطبيق وسجّل دخول Drive من الإعدادات',
          );
        }
        return const SyncOutcome(
          SyncResult.authFailed,
          'تعذر تسجيل الدخول إلى Google Drive',
        );
      }
      try {
        final remote = await _findRemoteBackup(session);
        final lastSyncStr = prefs.getString('last_sync_time');
        final lastSync = lastSyncStr == null
            ? null
            : DateTime.tryParse(lastSyncStr);
        final remoteNewer = DriveSyncPolicy.isRemoteNewer(
          remoteModifiedTime: remote?.modifiedTime,
          lastSyncTime: lastSync,
        );
        AppLogger.logEvent('GoogleDrive', 'smart_sync', {
          'decision': remoteNewer ? 'download' : 'upload',
          'remoteModifiedTime': remote?.modifiedTime?.toIso8601String(),
          'localLastSyncTime': lastSyncStr,
        });
        if (remoteNewer) {
          return await syncFromDriveDetailed(allowUI: allowUI);
        }
        return await syncToDriveDetailed(allowUI: allowUI);
      } finally {
        session.close();
      }
    } catch (e, stack) {
      AppLogger.logFailure('GoogleDrive', 'smart_sync_failed', e, stack);
      final result = DriveSyncPolicy.classifySyncError(e);
      return SyncOutcome(result, 'خطأ في المزامنة الذكية: $e');
    }
  }

  /// بعد فشل المصادقة في الخلفية: علّم مزامنة معلّقة تتنفذ أول ما
  /// التطبيق يتفتح، وكمّل إعادة المحاولة بصمت (5/15/60 دقيقة) زي أي فشل
  /// تاني (الإشعار الصامت بنفس الـ id بيتحدّث مكانه كل محاولة).
  /// ملحوظة: بنمسح محاولات الاستعادة بعد انقطاع الكهرباء المعلّقة،
  /// عشان ما تجدولش محاولة بعد 5 ثواني — المحاولة الساعية والتشغيل
  /// اليومي والمزامنة المعلّقة على الفتح بيغطّوا نفس الحالة.
  static Future<({bool exhausted, DateTime? retryAt})>
  scheduleHourlyRetryForUnavailableAuth() async {
    final prefs = CacheHelper.prefs;
    await prefs.remove(_autoSyncRecoveryAttemptsRemainingKey);
    await prefs.remove(_autoSyncRecoveryPendingKey);
    await prefs.remove('auto_sync_auth_notice_date');
    await prefs.setBool('auto_sync_pending_on_foreground_open', true);
    AppLogger.logEvent('DriveAutoSync', 'silent_retry_kept', {
      'reason': 'auth_unavailable_background',
      'native_token_failure_reason': _lastNativeTokenFailureReason,
    });
    return scheduleRetryAfterFailedAutoSync();
  }

  /// تنفّذ المزامنة المعلّقة لما التطبيق يتفتح (بعد فشل خلفي بسبب
  /// غياب الجلسة). بتتنادى من main بعد التهيئة، مرة واحدة بس.
  static Future<void> maybeRunPendingAutoSync() async {
    try {
      final prefs = CacheHelper.prefs;
      if (prefs.getBool('auto_sync_pending_on_foreground_open') != true) {
        return;
      }
      if (prefs.getBool('auto_sync_drive') != true) {
        await prefs.remove('auto_sync_pending_on_foreground_open');
        AppLogger.logEvent('DriveAutoSync', 'pending_foreground_sync_skipped', {
          'reason': 'auto_sync_disabled',
        });
        return;
      }
      await prefs.remove('auto_sync_pending_on_foreground_open');
      AppLogger.logEvent('DriveAutoSync', 'pending_foreground_sync_started');
      final outcome = await smartSync(allowUI: true);
      AppLogger.logEvent('DriveAutoSync', 'pending_foreground_sync_finished', {
        'result': outcome.result.name,
      });
    } catch (e) {
      AppLogger.logEvent('DriveAutoSync', 'pending_foreground_sync_failed', {
        'reason': 'exception_${e.runtimeType}',
      });
    }
  }

  /// تقرير تشخيص عربي شامل لحالة المزامنة (لشاشة التشخيص في الإعدادات).
  static Future<String> buildSyncDiagnosticsReport() async {
    final buf = StringBuffer();
    buf.writeln('═══════════ تشخيص مزامنة Google Drive ═══════════');
    buf.writeln('إصدار التطبيق: 1.2.0+14');
    buf.writeln('الوقت: ${DateTime.now()}');
    final email = await getSignedInEmail();
    buf.writeln('الحساب: ${email ?? 'غير مسجّل'}');
    final lastSync = await getLastSyncTime();
    buf.writeln('آخر مزامنة ناجحة: ${lastSync ?? 'لا يوجد'}');
    var autoSync = false;
    try {
      autoSync = CacheHelper.prefs.getBool('auto_sync_drive') ?? false;
    } catch (_) {}
    buf.writeln('المزامنة التلقائية: ${autoSync ? 'مفعّلة' : 'متوقفة'}');

    buf.writeln('\n── آخر تشخيص ──');
    final diagnosis = await getLastDiagnosis();
    if (diagnosis == null) {
      buf.writeln('لا يوجد تشخيص محفوظ بعد.');
    } else {
      diagnosis.forEach((k, v) => buf.writeln('$k: $v'));
    }

    final analysis = await AppLogger.analyzeLog(lines: 400);
    buf.writeln('\n── تحليل السجل (آخر ${analysis['totalLines']} سطر) ──');
    buf.writeln('الملخص: ${analysis['summary']}');
    buf.writeln('عدد الأخطاء: ${analysis['errorCount']}');
    buf.writeln(
      'فجوات بطيئة: ${analysis['slowGaps']} (أطولها ${analysis['maxGapMs']}ms)',
    );
    buf.writeln('الوسوم: ${analysis['countsByTag']}');
    if (analysis['lastError'] != null) {
      buf.writeln('آخر خطأ: ${analysis['lastError']}');
    }

    buf.writeln('\n── آخر 30 سطر GoogleDrive ──');
    try {
      final tail = await AppLogger.tail(lines: 400);
      final driveLines = tail
          .split('\n')
          .where((l) => l.contains('GoogleDrive'))
          .toList();
      final last30 = driveLines.length > 30
          ? driveLines.sublist(driveLines.length - 30)
          : driveLines;
      buf.writeln(
        last30.isEmpty
            ? '(لا توجد سطور GoogleDrive في السجل)'
            : last30.join('\n'),
      );
    } catch (e) {
      buf.writeln('تعذر قراءة السجل: $e');
    }

    buf.writeln('\n── التشخيص ──');
    buf.writeln(_diagnosisFor(diagnosis?['result']?.toString() ?? ''));
    return buf.toString();
  }

  static String _diagnosisFor(String code) {
    switch (code) {
      case 'authFailed':
        return 'السبب المرجح: فشل تسجيل الدخول أو انتهت صلاحية التوكن.\n'
            'الحل المقترح: أعد تسجيل الدخول من "إدارة حساب المزامنة" ثم جرّب المزامنة مرة أخرى.';
      case 'authUnavailableBackground':
        return 'السبب المرجح: الجلسة غير متاحة في الخلفية — المزامنة التلقائية '
            'حاولت تشتغل من غير ما التطبيق يكون مفتوح، وجوجل رفضت المصادقة الصامتة.\n'
            'الحل المقترح: افتح التطبيق وسجّل دخول Drive من الإعدادات، '
            'ثم نفّذ مزامنة يدوية مرة واحدة. المزامنة التلقائية هترجع تشتغل '
            'بعد كده طالما الجلسة لسه صالحة.';
      case 'noNetwork':
        return 'السبب المرجح: لا يوجد اتصال بالإنترنت أو الاتصال ضعيف.\n'
            'الحل المقترح: تحقق من الاتصال بالإنترنت ثم أعد المحاولة.';
      case 'conflictRemoteNewer':
        return 'السبب المرجح: يوجد نسخة أحدث على جهاز آخر.\n'
            'الحل المقترح: استعد من Google Drive أولًا (استعادة من جوجل درايف) قبل الرفع، حتى لا تفقد التغييرات الأحدث.';
      case 'noBackupFound':
        return 'السبب المرجح: لا توجد نسخة على Drive بعد.\n'
            'الحل المقترح: نفّذ مزامنة (رفع) مرة واحدة أولًا لإنشاء النسخة.';
      case 'alreadyRunning':
        return 'السبب المرجح: مزامنة أخرى جارية في نفس الوقت.\n'
            'الحل المقترح: انتظر انتهاءها ثم أعد المحاولة.';
      case 'cancelled':
        return 'السبب المرجح: ألغيت العملية أو المزامنة التلقائية متوقفة.\n'
            'الحل المقترح: أعد المحاولة، وتأكد من تفعيل المزامنة التلقائية إن أردتها.';
      case 'success':
        return 'آخر مزامنة نجحت — لا توجد مشكلة ظاهرة في آخر تشخيص.';
      case 'unknownError':
        return 'السبب غير واضح من السجل.\n'
            'الحل المقترح: شارك اللوج (زر مشاركة اللوج) لفحص التفاصيل.';
      default:
        return 'لا يوجد تشخيص محفوظ بعد.\n'
            'الحل المقترح: جرّب مزامنة مرة واحدة لتوليد تشخيص.';
    }
  }

  /// فحص حقيقي للجلسة مش علم في prefs: مصادقة صامتة بمهلة 3 ثواني،
  /// ولو الفحص نفسه غلط (مش مجرد "مفيش جلسة") بنرجع للإيميل المخزّن.
  static Future<bool> isGoogleSignedIn() async {
    final prefs = CacheHelper.prefs;
    try {
      await _ensureInitialized();
      GoogleSignInAccount? account;
      final authFuture = GoogleSignIn.instance
          .attemptLightweightAuthentication();
      if (authFuture != null) {
        account = await authFuture.timeout(const Duration(seconds: 3));
      }
      if (account != null) {
        await prefs.setString('last_sync_email', account.email);
        return true;
      }
      // مفيش جلسة صامتة — مش خطأ، دي إجابة: مش مسجّل.
      return false;
    } on TimeoutException {
      return prefs.getString('last_sync_email') != null;
    } catch (_) {
      return prefs.getString('last_sync_email') != null;
    }
  }

  static Future<String?> getSignedInEmail({bool forceCheck = false}) async {
    if (_cachedAccount?.email != null) {
      return _cachedAccount!.email;
    }
    final prefs = CacheHelper.prefs;
    return prefs.getString('last_sync_email');
  }

  static Future<String?> getLastSyncTime() async {
    final prefs = CacheHelper.prefs;
    await prefs.reload();
    return prefs.getString('last_sync_time');
  }

  static const int _autoSyncAlarmId = 888;
  static const String _autoSyncRetryUntilKey = 'auto_sync_retry_until';
  static const String _autoSyncSilentRetryAttemptKey =
      'auto_sync_silent_retry_attempt';
  static const String _autoSyncNextScheduledAtKey =
      'auto_sync_next_scheduled_for';
  static const String _autoSyncNextScheduledEpochMsKey =
      'auto_sync_next_scheduled_epoch_ms';
  static const String _autoSyncRecoveryPendingKey =
      'auto_sync_recovery_pending';
  static const String _autoSyncRecoveryAttemptsRemainingKey =
      'auto_sync_recovery_attempts_remaining';
  static const String _autoSyncLastShutdownEpochMsKey =
      'auto_sync_last_shutdown_epoch_ms';

  static Future<void> _markRecoveryIfScheduleWasMissedWhilePoweredOff(
    DateTime now,
  ) async {
    final prefs = CacheHelper.prefs;
    final shutdownEpoch = int.tryParse(
      prefs.getString(_autoSyncLastShutdownEpochMsKey) ?? '',
    );
    if (shutdownEpoch == null) return;

    final recoveryAlreadyActive = prefs.containsKey(
      _autoSyncRecoveryAttemptsRemainingKey,
    );
    final scheduledEpoch = int.tryParse(
      prefs.getString(_autoSyncNextScheduledEpochMsKey) ?? '',
    );
    if (!recoveryAlreadyActive &&
        scheduledEpoch != null &&
        scheduledEpoch > shutdownEpoch &&
        scheduledEpoch <= now.millisecondsSinceEpoch) {
      await prefs.setBool(_autoSyncRecoveryPendingKey, true);
      AppLogger.logEvent('DriveAutoSync', 'missed_run_detected', {
        'scheduledFor': DateTime.fromMillisecondsSinceEpoch(
          scheduledEpoch,
        ).toIso8601String(),
        'poweredOffAt': DateTime.fromMillisecondsSinceEpoch(
          shutdownEpoch,
        ).toIso8601String(),
        'detectedAt': now.toIso8601String(),
        'reason': 'scheduled_time_passed_while_device_powered_off',
      });
    }
    await prefs.remove(_autoSyncLastShutdownEpochMsKey);
  }

  static Future<int?> beginAutoSyncAttempt() async {
    final prefs = CacheHelper.prefs;
    await _markRecoveryIfScheduleWasMissedWhilePoweredOff(DateTime.now());
    if (prefs.getBool(_autoSyncRecoveryPendingKey) == true) {
      if (!prefs.containsKey(_autoSyncRecoveryAttemptsRemainingKey)) {
        await prefs.setInt(
          _autoSyncRecoveryAttemptsRemainingKey,
          BackupSyncSchedule.maxPowerRecoveryAttempts,
        );
      }
      await prefs.remove(_autoSyncRetryUntilKey);
      await prefs.remove(_autoSyncRecoveryPendingKey);
    }

    final remaining = prefs.getInt(_autoSyncRecoveryAttemptsRemainingKey) ?? 0;
    if (remaining <= 0) return null;
    final attemptsRemaining =
        BackupSyncSchedule.attemptsRemainingAfterPowerRecoveryAttempt(
          remaining,
        );
    await prefs.setInt(
      _autoSyncRecoveryAttemptsRemainingKey,
      attemptsRemaining,
    );
    AppLogger.logEvent('DriveAutoSync', 'recovery_attempt_started', {
      'attemptsBeforeThisAttempt': remaining,
      'attemptsRemainingAfterThisAttempt': attemptsRemaining,
      'startedAt': DateTime.now().toIso8601String(),
    });
    return attemptsRemaining;
  }

  static Future<DateTime?> _resumePowerRecoveryIfNeeded(DateTime now) async {
    final prefs = CacheHelper.prefs;
    await _markRecoveryIfScheduleWasMissedWhilePoweredOff(now);
    if (prefs.getBool(_autoSyncRecoveryPendingKey) == true) {
      if (!prefs.containsKey(_autoSyncRecoveryAttemptsRemainingKey)) {
        await prefs.setInt(
          _autoSyncRecoveryAttemptsRemainingKey,
          BackupSyncSchedule.maxPowerRecoveryAttempts,
        );
      }
      await prefs.remove(_autoSyncRetryUntilKey);
      await prefs.remove(_autoSyncRecoveryPendingKey);
      final firstAttempt = now.add(const Duration(seconds: 5));
      await _scheduleAutoSyncAt(
        firstAttempt,
        reason: 'power_on_recovery_first_attempt',
      );
      return firstAttempt;
    }

    final remaining = prefs.getInt(_autoSyncRecoveryAttemptsRemainingKey) ?? 0;
    if (remaining <= 0) {
      if (prefs.containsKey(_autoSyncRecoveryAttemptsRemainingKey)) {
        await prefs.remove(_autoSyncRecoveryAttemptsRemainingKey);
      }
      return null;
    }

    final scheduledAtValue = prefs.getString(_autoSyncNextScheduledAtKey);
    final scheduledAt = scheduledAtValue == null
        ? null
        : DateTime.tryParse(scheduledAtValue);
    final nextAttempt = scheduledAt != null && scheduledAt.isAfter(now)
        ? scheduledAt
        : now.add(const Duration(seconds: 5));
    await _scheduleAutoSyncAt(
      nextAttempt,
      reason: 'power_on_recovery_followup',
    );
    return nextAttempt;
  }

  static Future<DateTime> getNextAutoSyncTime({DateTime? now}) async {
    final current = now ?? DateTime.now();
    final prefs = CacheHelper.prefs;
    if (prefs.getBool(_autoSyncRecoveryPendingKey) == true) {
      return current.add(const Duration(seconds: 5));
    }
    final recoveryRemaining =
        prefs.getInt(_autoSyncRecoveryAttemptsRemainingKey) ?? 0;
    if (recoveryRemaining > 0) {
      final scheduledAtValue = prefs.getString(_autoSyncNextScheduledAtKey);
      final scheduledAt = scheduledAtValue == null
          ? null
          : DateTime.tryParse(scheduledAtValue);
      if (scheduledAt != null && scheduledAt.isAfter(current)) {
        return scheduledAt;
      }
      return current.add(const Duration(seconds: 5));
    }
    // A pending silent retry (5/15/60 ladder) keeps its slot: app
    // start re-scheduling must not clobber it with the daily run.
    final silentAttempt = prefs.getInt(_autoSyncSilentRetryAttemptKey) ?? 0;
    if (silentAttempt > 0) {
      final scheduledAtValue = prefs.getString(_autoSyncNextScheduledAtKey);
      final scheduledAt = scheduledAtValue == null
          ? null
          : DateTime.tryParse(scheduledAtValue);
      if (scheduledAt != null && scheduledAt.isAfter(current)) {
        return scheduledAt;
      }
    }
    final retryUntilValue = prefs.getString(_autoSyncRetryUntilKey);
    final retryUntil = retryUntilValue == null
        ? null
        : DateTime.tryParse(retryUntilValue);

    if (retryUntil != null && retryUntil.isAfter(current)) {
      final retryAt = BackupSyncSchedule.nextHourlyRetry(
        now: current,
        fajr: retryUntil,
      );
      if (retryAt != null) return retryAt;
    }
    if (retryUntilValue != null) {
      await prefs.remove(_autoSyncRetryUntilKey);
    }

    return _getNextDailyAutoSyncTime(current);
  }

  static Future<DateTime> _getNextDailyAutoSyncTime(DateTime now) async {
    final todayTimes = await PrayerService.getPrayerTimesForDateStatic(now);
    if (todayTimes != null) {
      final todayTarget = todayTimes.isha.add(BackupSyncSchedule.afterIsha);
      if (todayTarget.isAfter(now)) return todayTarget;

      final tomorrowDate = DateTime(now.year, now.month, now.day + 1);
      final tomorrowTimes = await PrayerService.getPrayerTimesForDateStatic(
        tomorrowDate,
      );
      if (tomorrowTimes != null) {
        return BackupSyncSchedule.nextDailyRun(
          now: now,
          todayIsha: todayTimes.isha,
          tomorrowIsha: tomorrowTimes.isha,
        );
      }
    }

    final fallbackToday = DateTime(now.year, now.month, now.day, 23);
    return fallbackToday.isAfter(now)
        ? fallbackToday
        : DateTime(now.year, now.month, now.day + 1, 23);
  }

  static Future<void> _scheduleAutoSyncAt(
    DateTime scheduledTime, {
    String reason = 'unspecified',
  }) async {
    final previousScheduledFor = CacheHelper.prefs.getString(
      _autoSyncNextScheduledAtKey,
    );
    final requestedAt = DateTime.now();
    AppLogger.logEvent('DriveAutoSync', 'schedule_requested', {
      'reason': reason,
      'requestedAt': requestedAt.toIso8601String(),
      'scheduledFor': scheduledTime.toIso8601String(),
      'previousScheduledFor': previousScheduledFor,
      'replacedExisting': previousScheduledFor != null,
      'alarmId': _autoSyncAlarmId,
    });
    try {
      final scheduled = await AndroidAlarmManager.oneShotAt(
        scheduledTime,
        _autoSyncAlarmId,
        driveAutoSyncTask,
        exact: true,
        allowWhileIdle: true,
        wakeup: true,
        rescheduleOnReboot: true,
      );
      if (scheduled) {
        await CacheHelper.prefs.setString(
          _autoSyncNextScheduledAtKey,
          scheduledTime.toIso8601String(),
        );
        await CacheHelper.prefs.setString(
          _autoSyncNextScheduledEpochMsKey,
          scheduledTime.millisecondsSinceEpoch.toString(),
        );
      }
      AppLogger.logEvent(
        'DriveAutoSync',
        scheduled
            ? (previousScheduledFor == null
                  ? 'schedule_accepted'
                  : 'alarm_replaced')
            : 'schedule_failed',
        {
          'reason': reason,
          'alarmId': _autoSyncAlarmId,
          'requestedAt': requestedAt.toIso8601String(),
          'scheduledFor': scheduledTime.toIso8601String(),
          'previousScheduledFor': previousScheduledFor,
          'replacedExisting': previousScheduledFor != null,
          'exact': true,
          'allowWhileIdle': true,
          if (!scheduled) 'failureReason': 'alarm_manager_returned_false',
        },
      );
      if (!scheduled) {
        debugPrint('Google Drive: Auto-sync alarm scheduling failed.');
      }
    } catch (error) {
      AppLogger.logEvent('DriveAutoSync', 'schedule_failed', {
        'reason': reason,
        'requestedAt': requestedAt.toIso8601String(),
        'scheduledFor': scheduledTime.toIso8601String(),
        'failureReason': 'exception_${error.runtimeType}: $error',
      });
      rethrow;
    }
  }

  static Future<void> scheduleAfterSuccessfulAutoSync() async {
    final prefs = CacheHelper.prefs;
    await prefs.remove(_autoSyncRetryUntilKey);
    await prefs.remove(_autoSyncSilentRetryAttemptKey);
    await prefs.remove(_autoSyncRecoveryAttemptsRemainingKey);
    await prefs.remove(_autoSyncRecoveryPendingKey);
    await scheduleNextAutoSync(reason: 'after_successful_auto_sync');
  }

  /// Silent retries at 5 / 15 / 60 minutes after a failed auto-sync.
  /// Returns whether the ladder is exhausted (the caller then shows
  /// the failure notification); while steps remain the retry is
  /// silent — no notification per attempt.
  static Future<({bool exhausted, DateTime? retryAt})>
  scheduleRetryAfterFailedAutoSync({DateTime? now}) async {
    final current = now ?? DateTime.now();
    final prefs = CacheHelper.prefs;
    final recoveryRemaining =
        prefs.getInt(_autoSyncRecoveryAttemptsRemainingKey) ?? 0;
    if (recoveryRemaining > 0) {
      final recoveryRetry = BackupSyncSchedule.nextPowerRecoveryRetry(
        now: current,
        attemptsRemaining: recoveryRemaining,
      );
      if (recoveryRetry != null) {
        AppLogger.logEvent('DriveAutoSync', 'retry_decided', {
          'retryAt': recoveryRetry.toIso8601String(),
          'retryReason': 'power_recovery_attempt_failed',
          'attemptsRemaining': recoveryRemaining,
          'silent': true,
        });
        await _scheduleAutoSyncAt(
          recoveryRetry,
          reason: 'failed_power_recovery_retry',
        );
        return (exhausted: false, retryAt: recoveryRetry);
      }
    }
    if (prefs.containsKey(_autoSyncRecoveryAttemptsRemainingKey)) {
      await prefs.remove(_autoSyncRecoveryAttemptsRemainingKey);
    }

    final attempt = prefs.getInt(_autoSyncSilentRetryAttemptKey) ?? 0;
    final retryAt = BackupSyncSchedule.nextSilentRetry(
      now: current,
      attempt: attempt,
    );
    if (retryAt == null) {
      await prefs.remove(_autoSyncSilentRetryAttemptKey);
      await prefs.remove(_autoSyncRetryUntilKey);
      AppLogger.logEvent('DriveAutoSync', 'silent_retries_exhausted', {
        'attempts': attempt,
        'ladder': '5/15/60min',
      });
      await scheduleNextAutoSync(reason: 'silent_retries_exhausted');
      return (exhausted: true, retryAt: null);
    }
    await prefs.setInt(_autoSyncSilentRetryAttemptKey, attempt + 1);
    AppLogger.logEvent('DriveAutoSync', 'retry_decided', {
      'retryAt': retryAt.toIso8601String(),
      'retryReason': 'silent_retry_ladder',
      'attempt': attempt + 1,
      'delayMinutes': BackupSyncSchedule.silentRetryDelay(attempt)!.inMinutes,
      'silent': true,
    });
    await _scheduleAutoSyncAt(retryAt, reason: 'silent_retry_after_failure');
    return (exhausted: false, retryAt: retryAt);
  }

  static Future<void> scheduleNextAutoSync({
    String reason = 'auto_sync_enabled_or_app_start',
  }) async {
    final recoveryTime = await _resumePowerRecoveryIfNeeded(DateTime.now());
    if (recoveryTime != null) {
      debugPrint('Google Drive: Power-on recovery scheduled for $recoveryTime');
      return;
    }
    final scheduledTime = await getNextAutoSyncTime();
    debugPrint('Google Drive: Auto-sync scheduled for $scheduledTime');
    await _scheduleAutoSyncAt(scheduledTime, reason: reason);
  }

  static Future<void> toggleAutoSync(
    bool enable, {
    String reason = 'user_toggle',
  }) async {
    if (enable) {
      await scheduleNextAutoSync(reason: 'user_enabled_auto_sync');
    } else {
      final previousScheduledFor = CacheHelper.prefs.getString(
        _autoSyncNextScheduledAtKey,
      );
      final cancelled = await AndroidAlarmManager.cancel(_autoSyncAlarmId);
      try {
        await FlutterLocalNotificationsPlugin().cancel(id: 888003);
        AppLogger.logEvent('NotificationFired', 'notification_cancelled', {
          'type': 'drive_sync_result',
          'notificationId': 888003,
          'reason': reason,
        });
      } catch (e, stack) {
        AppLogger.logFailure(
          'NotificationFired',
          'notification_cancel_failed',
          e,
          stack,
          {'type': 'drive_sync_result', 'notificationId': 888003},
        );
      }
      AppLogger.logEvent('DriveAutoSync', 'schedule_cancelled', {
        'reason': reason,
        'cancelled': cancelled,
        'previousScheduledFor': previousScheduledFor,
        'cancelledAt': DateTime.now().toIso8601String(),
        'alarmId': _autoSyncAlarmId,
      });
      final prefs = CacheHelper.prefs;
      await prefs.remove(_autoSyncRetryUntilKey);
      await prefs.remove(_autoSyncSilentRetryAttemptKey);
      await prefs.remove(_autoSyncNextScheduledAtKey);
      await prefs.remove(_autoSyncNextScheduledEpochMsKey);
      await prefs.remove(_autoSyncRecoveryPendingKey);
      await prefs.remove(_autoSyncRecoveryAttemptsRemainingKey);
      await prefs.remove(_autoSyncLastShutdownEpochMsKey);
    }
  }
}
