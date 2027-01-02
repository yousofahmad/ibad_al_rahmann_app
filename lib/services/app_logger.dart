import 'dart:io';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';
import 'package:path_provider/path_provider.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';
import 'package:ibad_al_rahmann/services/background_service.dart';

/// AppLogger — سجل شامل للتطبيق يعمل بدون اتصال بالكمبيوتر
///
/// • ملف واحد فقط (ibad_app_log.txt): أحداث Flutter والنيتيف والإشعارات
///   كلها فيه بالترتيب الزمني — لا سجل إشعارات منفصل (Dec 19 2026).
/// • يحتفظ بآخر 2 MB + قسم محفوظ حتى 1 MB لكل سطر مهم (rotation تلقائي)
/// • يمكن مشاركة الملف مباشرة من داخل التطبيق
/// • استخدام: AppLogger.log('تسمية', 'الرسالة')
class AppLogger {
  // 2027-01-02 (Yousef: the log must keep everything important):
  // 706 distinct event names exist, so a critical-marker whitelist
  // can never cover them. Preservation is inverted below: every
  // non-flood line from the discarded head is kept verbatim, and
  // flood lines survive as per-event counts, never silently dropped.
  static const int _maxBytes = 4 * 1024 * 1024;
  static const int _keepBytes = 2 * 1024 * 1024;
  static const int _preservedBudgetBytes = 1024 * 1024;
  static const int _maxArchives = 4;
  static const int _maxLineChars = 2000;
  static const String _fileName = 'ibad_app_log.txt';

  static File? _logFile;
  static bool _initialized = false;

  // Repeat collapsing (Hijri sync lines reached 1064 copies and
  // rotated native lines out of the shared file): an identical
  // tag+message inside the window is counted, not written; the count
  // is flushed as one summary line before the next different line.
  // Per-key state, not only the last line: interleaved dates/types
  // defeated single-key collapsing (508 Hijri lines + 253 cancels +
  // 215 queued in the 2026-12-29 log).
  static final Map<String, DateTime> _dedupeFirstAt = {};
  static final Map<String, int> _dedupeSuppressed = {};

  // Flood = high-volume rebuild/schedule chatter. Flood lines are
  // collapsed at write time and summarised by count at truncation;
  // everything NOT listed here is preserved verbatim. Keep this set
  // identical to NativeLogger.floodEvents (guard-tested).
  static const Set<String> _floodEvents = {
    'queued',
    'alarm_cancelled',
    'alarms_cancelled',
    'alarm_cancel_skipped',
    'cancel_all_completed',
    'alarm_scheduled',
    'alarm_replaced',
    'silence_boundary_cancelled',
    'silence_reconcile_worker_enqueue_skipped',
    'silence_reconcile_worker_started',
    'silence_reconcile_worker_finished',
    'silence_reconcile_skipped',
    'widget_update_started',
    'widget_update_finished',
    'widget_update_skipped',
    'wird_alarm_queued',
    'foreground_notification_replaced',
    'persistent_bar_tick_fired',
    'notification_hijri_fallback',
    'sync_decision',
    'catalog_refresh_skipped',
    'notification_rebuild_queued',
    'notification_rebuild_coalesced',
    'notification_rebuild_started',
    'notification_rebuild_finished',
    'epoch_patch_source',
    'unlock_service_ensured',
  };

  // Routine native lines without an event= field, summarised by
  // prefix at truncation. Keep identical to NativeLogger.
  static const List<String> _routinePrefixes = [
    'syncFromSharedPrefs:',
    'PrayerTexts:',
    'scheduleWird:',
    'Native calculation SUCCESS',
    '--- Starting scheduleToday ---',
    'Adhan self-check:',
  ];

  static bool _isFloodLine(String line) {
    final event = RegExp(r'event=([A-Za-z0-9_]+)').firstMatch(line)?.group(1);
    if (event != null) return _floodEvents.contains(event);
    return _routinePrefixes.any(line.contains);
  }

  @visibleForTesting
  static bool isFloodLineForTesting(String line) => _isFloodLine(line);

  /// Lines that must never be repeat-suppressed: a recurring failure
  /// or a prayer firing repeated identically is the evidence itself,
  /// and a suppressed count held only in memory dies with the process.
  static bool _isNeverSuppress(String message) {
    final m = message.toLowerCase();
    return m.contains('outcome=failure') ||
        m.contains('_failed') ||
        m.contains('_error') ||
        m.contains('exception') ||
        m.contains('crash') ||
        m.contains('_fired') ||
        m.contains('duplicate_dropped') ||
        m.contains('sound_started') ||
        m.contains('salati_') ||
        m.contains('rescue') ||
        m.contains('watchdog') ||
        m.contains('month_end_notice') ||
        m.contains('notification_suppressed') ||
        m.contains('notification_post_failed');
  }

  /// Builds the preserved section for a discarded head: every
  /// non-flood line verbatim (identical repeats counted, first kept),
  /// flood lines as per-event counts with first/last timestamps.
  /// Over budget, the newest preserved lines win and the dropped
  /// older ones are summarised by event — never silently lost.
  static String _preservedSection(List<String> headLines) {
    final kept = <String>[];
    final keptIndex = <String, int>{};
    final repeatCount = <String, int>{};
    final floodCounts = <String, int>{};
    final floodFirst = <String, String>{};
    final floodLast = <String, String>{};
    var discarded = 0;
    String stampOf(String line) =>
        RegExp(r'^\[([^\]]+)\]').firstMatch(line)?.group(1) ?? '';
    for (final raw in headLines) {
      var line = raw.trimRight();
      if (line.trim().isEmpty) continue;
      // Strip earlier preservation prefixes so they never nest.
      while (line.startsWith('[preserved_critical] ')) {
        line = line.substring('[preserved_critical] '.length);
      }
      if (line.startsWith('... [truncated]')) continue;
      discarded++;
      if (_isFloodLine(line)) {
        final key =
            RegExp(r'event=([A-Za-z0-9_]+)').firstMatch(line)?.group(1) ??
            _routinePrefixes.firstWhere(line.contains, orElse: () => 'routine');
        floodCounts[key] = (floodCounts[key] ?? 0) + 1;
        floodFirst.putIfAbsent(key, () => stampOf(line));
        floodLast[key] = stampOf(line);
        continue;
      }
      final normalized = line.replaceFirst(RegExp(r'^\[[^\]]+\] ?'), '');
      final existing = keptIndex[normalized];
      if (existing != null) {
        repeatCount[normalized] = (repeatCount[normalized] ?? 1) + 1;
        continue;
      }
      keptIndex[normalized] = kept.length;
      kept.add(line);
    }
    final out = <String>[
      '[preserved_critical] log_truncation_summary '
          'discardedHeadLines=$discarded preservedLines=${kept.length} '
          'floodEventsSummarised=${floodCounts.length}',
    ];
    final floodKeys = floodCounts.keys.toList()..sort();
    for (final key in floodKeys) {
      out.add(
        '[preserved_critical] flood_summary event=$key '
        'count=${floodCounts[key]} first=${floodFirst[key]} '
        'last=${floodLast[key]}',
      );
    }
    final body = <String>[
      for (final line in kept)
        '[preserved_critical] $line'
            '${(repeatCount[line.replaceFirst(RegExp(r'^\[[^\]]+\] ?'), '')] ?? 1) > 1 ? ' [repeated x${repeatCount[line.replaceFirst(RegExp(r'^\[[^\]]+\] ?'), '')]} in discarded head]' : ''}',
    ];
    var bytes = out.fold<int>(0, (a, l) => a + l.length + 1);
    final chosen = <String>[];
    var droppedOlder = 0;
    final droppedByEvent = <String, int>{};
    for (final line in body.reversed) {
      if (bytes + line.length + 1 > _preservedBudgetBytes &&
          chosen.isNotEmpty) {
        droppedOlder++;
        final key =
            RegExp(r'event=([A-Za-z0-9_]+)').firstMatch(line)?.group(1) ??
            'no_event';
        droppedByEvent[key] = (droppedByEvent[key] ?? 0) + 1;
        continue;
      }
      bytes += line.length + 1;
      chosen.add(line);
    }
    if (droppedOlder > 0) {
      final keys = droppedByEvent.keys.toList()..sort();
      out.add(
        '[preserved_critical] preserved_over_budget '
        'droppedOlderLines=$droppedOlder '
        'byEvent=${keys.map((k) => '$k:${droppedByEvent[k]}').join(',')}',
      );
    }
    out.addAll(chosen.reversed);
    return '${out.join('\n')}\n';
  }

  @visibleForTesting
  static String preservedSectionForTesting(List<String> headLines) =>
      _preservedSection(headLines);

  @visibleForTesting
  static String dedupeKeyForTesting(String tag, String message) =>
      _dedupeKey(tag, message);

  static String _dedupeKey(String tag, String message) {
    final event = RegExp(
      r'event=([A-Za-z0-9_]+)',
    ).firstMatch(message)?.group(1);
    if (event == null || !_floodEvents.contains(event)) {
      return '$tag\u0000$message';
    }
    String field(String name) =>
        RegExp('(?:^| )$name=([^ ]+)').firstMatch(message)?.group(1) ?? '';
    return [
      tag,
      event,
      field('alarmId'),
      field('nextEpoch'),
      field('type'),
      field('reason'),
      field('sound'),
      field('cache_key'),
      field('source'),
      field('force'),
      field('outcome'),
      field('trigger'),
    ].join('\u0000');
  }

  static int _writeFailureCount = 0;
  static String? _lastWriteFailureType;
  static String? _initFailureType;
  static const Duration _repeatWindow = Duration(minutes: 10);
  static final _buffer = StringBuffer();
  static Timer? _flushTimer;

  static final RegExp _emailPattern = RegExp(
    r'\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b',
    caseSensitive: false,
  );
  static final RegExp _secretAssignmentPattern = RegExp(
    r'''(["']?(?:password|passwd|passcode|token|access[_-]?token|refresh[_-]?token|id[_-]?token|authorization|api[_-]?key|client[_-]?secret|secret|cookie|set[_-]?cookie|auth[_-]?code|code[_-]?verifier)["']?\s*[:=]\s*)(?:"[^"]*"|'[^']*'|[^"'&,\s}\]]+)''',
    caseSensitive: false,
  );

  static String _redactSensitiveData(String content) {
    var safe = content.replaceAll(
      RegExp(r'\bhttps?://[^/@\s:]+:[^/@\s]+@', caseSensitive: false),
      'https://[redacted]@',
    );
    safe = safe.replaceAll(_emailPattern, '[email redacted]');
    safe = safe.replaceAll(
      RegExp(r'\bBearer\s+[A-Za-z0-9._~+/-]+=*', caseSensitive: false),
      'Bearer [redacted]',
    );
    safe = safe.replaceAllMapped(
      _secretAssignmentPattern,
      (match) => '${match.group(1)}[redacted]',
    );
    // Location / personal identifiers never belong in a shared report.
    safe = safe.replaceAll(
      RegExp(
        r'\b(?:lat|latitude|lng|lon|longitude)\s*[:=]\s*-?\d+(?:\.\d+)?',
        caseSensitive: false,
      ),
      'location=[redacted]',
    );
    safe = safe.replaceAll(
      RegExp(r'(?:\+\d{1,3}[\s-]?)?\b01[0125]\d{8}\b|\+\d{10,15}\b'),
      '[phone redacted]',
    );
    safe = safe.replaceAll(
      RegExp(r'/(?:data|storage|sdcard|home)/[^\s,;]+'),
      '[path redacted]',
    );
    return safe;
  }

  @visibleForTesting
  static String redactForTesting(String content) =>
      _redactSensitiveData(content);

  static Future<String> _getInstalledVersionLabel() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final build = info.buildNumber.trim();
      return build.isEmpty ? info.version : '${info.version}+$build';
    } catch (_) {
      return 'unknown';
    }
  }

  @visibleForTesting
  static Future<String> getInstalledVersionLabelForTesting() =>
      _getInstalledVersionLabel();

  static Future<void> init() async {
    if (_initialized) return;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final rotationNote = await _rotateLogOnUpdate(dir);
      _logFile = File('${dir.path}/$_fileName');
      _initialized = true;
      logEvent('AppLogger', 'initialized', {'alwaysOn': true});
      _installLifecycleObserver();
      unawaited(_pruneArchives(dir));
      if (rotationNote != null) log('AppLogger', rotationNote);
      // Battery at app open (Dec 9 2026, Yousef) — best effort, never blocks
      // startup: fire-and-forget, the channel may be unavailable early.
      _logStartupBattery();
      // Flush buffered messages written before init
      if (_buffer.isNotEmpty) {
        await _write(_buffer.toString());
        _buffer.clear();
      }
    } catch (e) {
      _initFailureType = e.runtimeType.toString();
      debugPrint('AppLogger.init error type: ${e.runtimeType}');
    }
  }

  // ── Log rotation on app update (Dec 9 2026, Yousef) ────────────────────
  // A diagnostic report must contain ONLY the current build's lines: old
  // reports mixed in lines from older builds, which confused which build
  // produced them. When the installed version/build changes, the old log
  // is ARCHIVED (ibad_app_log_<oldVersion>_<date>.txt) — never deleted, so
  // history is not lost — and a fresh log starts. First install (no stored
  // version) just stores the version; an unreadable version skips rotation
  // (a background isolate without package info must never archive the log).
  static const String _lastVersionKey = 'app_logger_last_version';

  @visibleForTesting
  static bool shouldRotateLog({
    required String? storedVersion,
    required String currentVersion,
  }) => storedVersion != null && storedVersion != currentVersion;

  @visibleForTesting
  static String archiveFileName(String oldVersion, DateTime now) {
    final timeStr = DateFormat('yyyy_MM_dd_HHmmss').format(now);
    return 'ibad_app_log_${oldVersion}_$timeStr.txt';
  }

  /// Returns a note for the fresh log when a rotation happened, else null.
  static Future<String?> _rotateLogOnUpdate(Directory dir) async {
    // Android: NativeLogger (MainApplication, before Dart starts) is
    // the single rotation owner. When Dart also rotated — with its own
    // stored-version key — it archived the FRESH file native had just
    // started (rotation note + process-start lines) and the report
    // lost exactly the native lines that prove the new build ran.
    if (Platform.isAndroid) {
      try {
        final current = await _getInstalledVersionLabel();
        if (current != 'unknown') {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_lastVersionKey, current);
        }
      } catch (_) {}
      return null;
    }
    try {
      final current = await _getInstalledVersionLabel();
      if (current == 'unknown') return null;
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(_lastVersionKey);
      String? note;
      if (shouldRotateLog(storedVersion: stored, currentVersion: current)) {
        final file = File('${dir.path}/$_fileName');
        if (await file.exists()) {
          final archived = File(
            '${dir.path}/${archiveFileName(stored!, DateTime.now())}',
          );
          await file.rename(archived.path);
          note =
              'Log rotated for app update $stored -> $current (old log archived as ${archived.path.split('/').last})';
        }
      }
      await prefs.setString(_lastVersionKey, current);
      return note;
    } catch (_) {
      // Rotation must never break startup; keep the current log as-is.
      return null;
    }
  }

  static void _logStartupBattery() {
    BackgroundService.getBatteryInfo()
        .then((info) {
          log('AppLogger', 'app started — $info');
        })
        .catchError((_) {});
  }

  /// يكتب رسالة في الملف
  static void log(String tag, String message) {
    final safeTag = _redactSensitiveData(tag);
    final safeMessage = _redactSensitiveData(message);
    final now = DateTime.now();
    final ts =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:'
        '${now.second.toString().padLeft(2, '0')}.${now.millisecond.toString().padLeft(3, '0')}';
    final capped = safeMessage.length > _maxLineChars
        ? '${safeMessage.substring(0, _maxLineChars)}…[truncated]'
        : safeMessage;
    final dedupeKey = _dedupeKey(safeTag, capped);
    final firstAt = _dedupeFirstAt[dedupeKey];
    if (!_isNeverSuppress(capped) &&
        firstAt != null &&
        now.difference(firstAt) < _repeatWindow) {
      _dedupeSuppressed[dedupeKey] = (_dedupeSuppressed[dedupeKey] ?? 0) + 1;
      return;
    }
    var line = '';
    final suppressed = _dedupeSuppressed.remove(dedupeKey) ?? 0;
    if (suppressed > 0) {
      line +=
          '[$ts] [LogDedupe] ${dedupeKey.replaceAll('\u0000', ' ')} '
          'repeated ${suppressed + 1}x in total; repeats suppressed\n';
    }
    _dedupeFirstAt[dedupeKey] = now;
    if (_dedupeFirstAt.length > 256) {
      // Eviction must not silently drop a suppressed-repeat count:
      // flush its summary into this write first.
      final oldest = _dedupeFirstAt.keys.first;
      _dedupeFirstAt.remove(oldest);
      final evicted = _dedupeSuppressed.remove(oldest) ?? 0;
      if (evicted > 0) {
        line +=
            '[$ts] [LogDedupe] ${oldest.replaceAll('\u0000', ' ')} '
            'repeated ${evicted + 1}x in total; repeats suppressed\n';
      }
    }
    line += '[$ts] [$safeTag] $capped\n';

    // دائماً اطبع في الـ console كذلك
    debugPrint('LOG [$safeTag] $safeMessage');

    if (!_initialized) {
      _buffer.write(line);
      return;
    }

    // كتابة غير متزامنة بـ batch (كل 2 ثانية)
    _buffer.write(line);
    // Do NOT restart the timer on every line: under busy logging the
    // 2 s debounce was starved indefinitely, so the lines right
    // before a native crash (e.g. audio playback starting, 2026-12-23
    // 07:00 restarts) never reached the file and the report showed no
    // playback attempt at all. The first line arms the flush; later
    // lines ride along, bounding the loss window to 2 s.
    _flushTimer ??= Timer(const Duration(seconds: 2), _flushBuffer);
  }

  /// Flushes buffered lines to disk now. Call after logging an event
  /// that must survive an immediate native crash (playback start /
  /// playback error), where waiting for the batch timer loses it.
  static void flushNow() {
    unawaited(flushAndWait());
  }

  /// Flushes and waits for the actual file write. Background isolates
  /// (FCM) and report export must use this, otherwise the process can
  /// end or the report can be read before buffered lines reach disk.
  static Future<void> flushAndWait() async {
    _flushSuppressedRepeatSummary();
    await _flushBuffer();
  }

  static void _flushSuppressedRepeatSummary() {
    if (_dedupeSuppressed.isEmpty) return;
    final now = DateTime.now();
    final ts =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:'
        '${now.second.toString().padLeft(2, '0')}.${now.millisecond.toString().padLeft(3, '0')}';
    for (final entry in _dedupeSuppressed.entries) {
      if (entry.value <= 0) continue;
      _buffer.write(
        '[$ts] [LogDedupe] ${entry.key.replaceAll('\u0000', ' ')} '
        'repeated ${entry.value + 1}x in total; repeats suppressed\n',
      );
      _dedupeFirstAt.remove(entry.key);
    }
    _dedupeSuppressed.clear();
  }

  /// يكتب حدثًا بمفاتيح واضحة لتسهيل تتبع الجدولة والتنفيذ والنتائج.
  static bool _loggingFailure = false;

  static String _safeFieldValue(Object? value) {
    try {
      final text = value.toString();
      return text.length > 300 ? '${text.substring(0, 300)}…[capped]' : text;
    } catch (_) {
      return '[unprintable ${value.runtimeType}]';
    }
  }

  static void logEvent(
    String tag,
    String event, [
    Map<String, Object?> fields = const {},
  ]) {
    // Dec 28 log: StackOverflowError inside this interpolation, then
    // the error handler logged it through here again. Cap every field
    // before joining so a huge/recursive value cannot blow the stack
    // or flood/rotate the shared log (native lines were rotated out).
    final details = fields.entries
        .where((entry) => entry.value != null)
        .map((entry) => '${entry.key}=${_safeFieldValue(entry.value)}')
        .join(' ');
    log(tag, 'event=$event${details.isEmpty ? '' : ' $details'}');
  }

  static bool _globalHandlersInstalled = false;
  static bool _lifecycleInstalled = false;
  static AppLifecycleState? _lastLifecycleState;
  static DateTime? _lastLifecycleAt;

  /// Always-on diagnostics (Yousef, Dec 19 2026): uncaught Flutter and
  /// platform errors are recorded with time + sanitized reason for every
  /// user by default. Only the exception type, a capped sanitized message
  /// and the first stack frames are kept — never user content.
  static void installGlobalErrorHandlers() {
    if (_globalHandlersInstalled) return;
    _globalHandlersInstalled = true;
    final previousFlutterHandler = FlutterError.onError;
    FlutterError.onError = (details) {
      logFailure(
        'FlutterError',
        'uncaught_flutter_error',
        details.exception,
        details.stack,
      );
      previousFlutterHandler?.call(details);
    };
    WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
      logFailure('PlatformError', 'uncaught_platform_error', error, stack);
      return true;
    };
  }

  static void logFailure(
    String tag,
    String event,
    Object error, [
    StackTrace? stack,
    Map<String, Object?> fields = const {},
  ]) {
    if (_loggingFailure) return; // never recurse through the error handler
    _loggingFailure = true;
    try {
      String frames = '';
      try {
        frames = (stack?.toString() ?? '')
            .split('\n')
            .where((line) => line.trim().isNotEmpty)
            .take(5)
            .join(' | ');
      } catch (_) {}
      logEvent(tag, event, {
        ...fields,
        'outcome': 'failure',
        'errorType': error.runtimeType,
        'reason': _safeFieldValue(error),
        if (frames.isNotEmpty) 'stack': frames,
      });
    } finally {
      _loggingFailure = false;
    }
  }

  static void _installLifecycleObserver() {
    if (_lifecycleInstalled) return;
    _lifecycleInstalled = true;
    WidgetsBinding.instance.addObserver(_DiagnosticLifecycleObserver());
    logEvent('AppLifecycle', 'app_open', {'state': 'started'});
  }

  static void _onLifecycleState(AppLifecycleState state) {
    if (state == _lastLifecycleState) return;
    final previous = _lastLifecycleState;
    final now = DateTime.now();
    final durationMs = _lastLifecycleAt == null
        ? -1
        : now.difference(_lastLifecycleAt!).inMilliseconds;
    _lastLifecycleState = state;
    _lastLifecycleAt = now;
    logEvent('AppLifecycle', 'state_changed', {
      'state': state.name,
      'previousState': previous?.name ?? 'none',
      'previousDurationMs': durationMs,
    });
    if (state == AppLifecycleState.resumed && Platform.isAndroid) {
      unawaited(
        const MethodChannel('app.ibad_al_rahmann/native_notifications')
            .invokeMethod<void>('diagnosticSnapshotLog', {
              'reason': 'app_resumed',
            })
            .catchError((_) {}),
      );
    }
    if (state == AppLifecycleState.resumed ||
        state == AppLifecycleState.detached) {
      BackgroundService.getBatteryInfo()
          .then(
            (info) => logEvent('AppLifecycle', 'battery', {
              'state': state.name,
              'battery': info,
            }),
          )
          .catchError((_) {});
      unawaited(_flushBuffer());
    }
  }

  /// Bounded total storage: current log + at most [_maxArchives] update
  /// archives. Older archives are deleted, newest kept.
  static Future<void> _pruneArchives(Directory dir) async {
    try {
      final archives = await dir
          .list()
          .where(
            (e) =>
                e is File &&
                e.path.split('/').last.startsWith('ibad_app_log_') &&
                e.path.endsWith('.txt'),
          )
          .cast<File>()
          .toList();
      // Newest by modification time: name order breaks across
      // version strings (1.10 sorts before 1.2 lexicographically).
      final stats = <File, DateTime>{};
      for (final f in archives) {
        stats[f] = (await f.stat()).modified;
      }
      archives.sort((a, b) => stats[b]!.compareTo(stats[a]!));
      for (final old in archives.skip(_maxArchives)) {
        await old.delete();
      }
    } catch (_) {}
  }

  /// تحليل شامل للسجل: عدّاد حسب الوسم، سطور الأخطاء، آخر خطأ،
  /// الفجوات البطيئة (>2 ث)، وملخص عربي يسمّي أكثر فشل متكرر.
  /// صيغة السطر المتوقعة: `[yyyy-MM-dd HH:mm:ss.SSS] [tag] message`
  static Future<Map<String, dynamic>> analyzeLog({int lines = 400}) async {
    await flushAndWait();
    final file = _logFile;
    if (file == null || !await file.exists()) {
      return {
        'totalLines': 0,
        'countsByTag': <String, int>{},
        'errorCount': 0,
        'errorLines': <String>[],
        'lastError': null,
        'slowGaps': 0,
        'maxGapMs': 0,
        'summary': 'لا يوجد سجل بعد — جرّب مزامنة مرة واحدة لتوليد سجل.',
      };
    }
    final all = await file.readAsLines();
    final recent = all.length > lines ? all.sublist(all.length - lines) : all;

    final countsByTag = <String, int>{};
    final errorTagCounts = <String, int>{};
    final errorLines = <String>[];
    String? lastError;
    int slowGaps = 0;
    int maxGapMs = 0;
    DateTime? prevTime;

    final lineRe = RegExp(r'^\[([^\]]+)\] \[([^\]]+)\] (.*)$');
    final errorRe = RegExp(
      r'error|exception|fail|❌|فشل|خطأ|timeout|تعذر|denied|unauthorized',
      caseSensitive: false,
    );

    for (final line in recent) {
      final m = lineRe.firstMatch(line);
      String tag = 'unknown';
      DateTime? t;
      if (m != null) {
        t = DateTime.tryParse(m.group(1)!);
        tag = m.group(2)!;
      }
      countsByTag[tag] = (countsByTag[tag] ?? 0) + 1;
      if (errorRe.hasMatch(line)) {
        errorLines.add(line);
        lastError = line;
        errorTagCounts[tag] = (errorTagCounts[tag] ?? 0) + 1;
      }
      if (t != null && prevTime != null) {
        final gap = t.difference(prevTime).inMilliseconds;
        if (gap > 2000) {
          slowGaps++;
          if (gap > maxGapMs) maxGapMs = gap;
        }
      }
      if (t != null) prevTime = t;
    }

    String summary;
    if (recent.isEmpty) {
      summary = 'السجل فارغ.';
    } else if (errorLines.isEmpty && slowGaps == 0) {
      summary =
          'لا توجد أخطاء في آخر ${recent.length} سطر، ولا فجوات بطيئة — السجل نظيف.';
    } else {
      String topTag = '';
      int topCount = 0;
      errorTagCounts.forEach((k, v) {
        if (v > topCount) {
          topCount = v;
          topTag = k;
        }
      });
      final parts = <String>[];
      if (errorLines.isNotEmpty) {
        parts.add(
          'عدد الأخطاء: ${errorLines.length}'
          '${topTag.isNotEmpty ? '، وأكثرها تكرارًا في [$topTag] ($topCount مرة)' : ''}',
        );
      }
      if (slowGaps > 0) {
        parts.add(
          'فجوات بطيئة (أكثر من ثانيتين): $slowGaps، أطولها ${maxGapMs}ms',
        );
      }
      summary = '${parts.join(' — ')}.';
    }

    return {
      'totalLines': recent.length,
      'countsByTag': countsByTag,
      'errorCount': errorLines.length,
      'errorLines': errorLines.length > 10
          ? errorLines.sublist(errorLines.length - 10)
          : errorLines,
      'lastError': lastError,
      'slowGaps': slowGaps,
      'maxGapMs': maxGapMs,
      'summary': summary,
    };
  }

  static Future<void> _writeChain = Future<void>.value();

  static Future<void> _flushBuffer() {
    _flushTimer?.cancel();
    _flushTimer = null;
    // Before init there is no file yet: keep the buffer intact for
    // init() instead of clearing it into a null-file write.
    if (!_initialized || _logFile == null) return _writeChain;
    if (_buffer.isEmpty) return _writeChain;
    final content = _buffer.toString();
    _buffer.clear();
    // Serialize writes: concurrent flushes racing the rotation
    // truncate could wipe native lines appended between the tail read
    // and the rewrite (2026-12-20 report had zero native lines).
    _writeChain = _writeChain.then((_) => _write(content));
    return _writeChain;
  }

  static Future<void> _write(String content) async {
    try {
      final file = _logFile;
      if (file == null) return;
      if (!await file.exists()) await file.create(recursive: true);
      // Exclusive file lock shared with NativeLogger (Kotlin): the
      // size-truncation below (read tail -> rewrite) must never race
      // a native append, or the native lines appended between the
      // tail read and the rewrite are wiped — one path to the
      // "zero native lines" reports.
      final raf = await file.open(mode: FileMode.append);
      try {
        await raf.lock(FileLock.exclusive);
        try {
          final length = await raf.length();
          if (length > _maxBytes) {
            // Preserve EVERY non-flood line from the discarded head
            // (2027-01-02: a marker whitelist kept 8 kinds of line
            // while 706 event names exist, so the Fajr evidence
            // rotated out). Flood lines survive as counts. The
            // whole discarded head is scanned in chunks — no cap
            // that skips its middle.
            final headLen = length - _keepBytes;
            final headBuffer = StringBuffer();
            var remaining = headLen;
            await raf.setPosition(0);
            while (remaining > 0) {
              final chunk = remaining > 262144 ? 262144 : remaining;
              headBuffer.write(
                utf8.decode(await raf.read(chunk), allowMalformed: true),
              );
              remaining -= chunk;
            }
            final preserved = _preservedSection(
              headBuffer.toString().split('\n'),
            );
            await raf.setPosition(length - _keepBytes);
            var tail = utf8.decode(
              await raf.read(_keepBytes),
              allowMalformed: true,
            );
            final firstNewline = tail.indexOf('\n');
            if (firstNewline >= 0) tail = tail.substring(firstNewline + 1);
            await raf.truncate(0);
            await raf.setPosition(0);
            await raf.writeString('... [truncated] ...\n$preserved$tail');
          }
          await raf.setPosition(await raf.length());
          await raf.writeString(content);
          await raf.flush();
        } finally {
          await raf.unlock();
        }
      } finally {
        await raf.close();
      }
    } catch (e) {
      _writeFailureCount++;
      _lastWriteFailureType = e.runtimeType.toString();
      debugPrint('AppLogger._write error type: ${e.runtimeType}');
    }
  }

  /// يُعيد مسار ملف اللوغ
  static Future<String?> getLogPath() async {
    if (_logFile != null) return _logFile!.path;
    try {
      final dir = await getApplicationDocumentsDirectory();
      return '${dir.path}/$_fileName';
    } catch (_) {
      return null;
    }
  }

  /// يُعيد آخر [lines] سطراً من الملف
  static Future<String> tail({int lines = 300}) async {
    try {
      await flushAndWait(); // flush أي بيانات معلقة أولاً
      final file = _logFile;
      if (file == null || !await file.exists()) return '(اللوغ فارغ)';
      final all = await file.readAsLines();
      return all.reversed
          .take(lines)
          .toList()
          .reversed
          .map(_redactSensitiveData)
          .join('\n');
    } catch (e) {
      return 'خطأ في قراءة اللوغ (${e.runtimeType})';
    }
  }

  /// تنظيف ذكي — يحذف تكرار سطور الفيضان فقط (ملخصة بعدّاد)
  /// ويحتفظ بكل سطر مهم آخر كما هو.
  static Future<Map<String, int>> smartClean() async {
    await flushAndWait();
    final file = _logFile;
    if (file == null || !await file.exists()) {
      return {'total': 0, 'kept': 0, 'removed': 0};
    }

    final lines = await file.readAsLines();
    final total = lines.length;
    if (total == 0) return {'total': 0, 'kept': 0, 'removed': 0};

    // Same preservation policy as truncation (2027-01-02): every
    // non-flood line stays — the old error-keyword filter deleted
    // successful adhan/Salati evidence. Only flood repeats collapse,
    // into a count summary, never silently.
    final kept = <String>[];
    final floodCounts = <String, int>{};
    final floodFirst = <String, String>{};
    final floodLast = <String, String>{};
    String stampOf(String line) =>
        RegExp(r'^\[([^\]]+)\]').firstMatch(line)?.group(1) ?? '';
    for (final line in lines) {
      if (line.trim().isEmpty) continue;
      if (_isFloodLine(line)) {
        final key =
            RegExp(r'event=([A-Za-z0-9_]+)').firstMatch(line)?.group(1) ??
            _routinePrefixes.firstWhere(line.contains, orElse: () => 'routine');
        floodCounts[key] = (floodCounts[key] ?? 0) + 1;
        floodFirst.putIfAbsent(key, () => stampOf(line));
        floodLast[key] = stampOf(line);
        continue;
      }
      kept.add(line);
    }
    final floodKeys = floodCounts.keys.toList()..sort();
    for (final key in floodKeys) {
      kept.add(
        '[preserved_critical] flood_summary event=$key '
        'count=${floodCounts[key]} first=${floodFirst[key]} '
        'last=${floodLast[key]} (smartClean)',
      );
    }

    await file.writeAsString('${kept.join('\n')}\n');
    final removed = total - kept.length;
    log(
      'AppLogger',
      'smartClean done: total=$total kept=${kept.length} removed=$removed',
    );
    return {'total': total, 'kept': kept.length, 'removed': removed};
  }

  /// يمسح الملف بالكامل (استخدام داخلي)
  static Future<void> clear() async {
    await flushAndWait();
    try {
      await _logFile?.writeAsString('');
    } catch (e) {
      debugPrint('AppLogger.clear error type: ${e.runtimeType}');
    }
  }

  /// Settings snapshot for the report header: the gates behind the
  /// features reports usually ask about, so a log can be read without
  /// guessing the user's configuration (unlock ayah/window, bar,
  /// overlay permission, silence). Values only, no personal data.
  static Future<String> _settingsSnapshot() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      bool b(String k, [bool d = false]) => prefs.getBool(k) ?? d;
      Object? v(String k) => prefs.get(k);
      var overlay = 'unknown';
      try {
        // Direct channel call: OverlayPermissionService imports
        // AppLogger, so importing it here would be circular.
        overlay =
            '${await const MethodChannel('app.ibad_al_rahmann/native_notifications').invokeMethod<bool>('checkOverlayPermission') ?? false}';
      } catch (_) {}
      var unlockDiag = 'unlockDiagnostics=unavailable';
      try {
        final diag =
            await const MethodChannel(
                  'app.ibad_al_rahmann/native_notifications',
                )
                .invokeMapMethod<String, Object?>('unlockDiagnostics')
                .timeout(const Duration(seconds: 3));
        if (diag != null) {
          final keys = diag.keys.toList()..sort();
          unlockDiag = keys.map((key) => '$key=${diag[key]}').join(' ');
        }
      } catch (_) {}
      String allowlisted(List<String> keys) =>
          keys.map((key) => '$key=${v(key) ?? 'unset'}').join(' ');
      const prayerKeys = <String>[
        'fajr',
        'sunrise',
        'dhuhr',
        'asr',
        'maghrib',
        'isha',
      ];
      final lines = <String>[
        'diagnosticSnapshotSchema=2 pii=allowlisted_only',
        allowlisted(const [
          'calculation_method',
          'madhab',
          'pre_adhan_reminder_minutes',
          'override_silent_mode',
          'override_dnd_mode',
          'use_custom_notif_volume',
          'custom_notif_volume_level',
          'audio_stream_channel',
          'flip_to_mute',
          'prayer_focus_enabled',
          'focus_snooze_duration',
          'announcements_enabled',
          'auto_sync_drive',
          'auto_sync_next_scheduled_for',
          'auto_sync_pending_on_foreground_open',
          'last_sync_time',
          'last_sync_diagnosis',
          'quiet_hours_enabled',
          'quiet_hours_start_hour',
          'quiet_hours_start_minute',
          'quiet_hours_end_hour',
          'quiet_hours_end_minute',
          'salawat_reminder_enabled',
          'salawat_reminder_minutes',
          'salawat_periodic_sound',
          'azkar_morning_mode',
          'azkar_evening_mode',
          'azkar_ruqyah_enabled',
          'time_azkar_morning',
          'time_azkar_evening',
          'notif_azkar_morning',
          'notif_azkar_evening',
          'notif_jumua',
          'notif_kahf_salawat',
          'notif_qiyam',
          'notif_midnight',
          'notif_first_third',
          'notif_sunrise',
          'notif_duha',
          'fasting_mon_thu_mode',
          'notif_fasting_monday',
          'notif_fasting_thursday',
          'notif_fasting_white_days',
          'iftar_alarm',
          'suhoor_alarm',
          'eid_alarm',
          'eid_fitr_alarm',
          'qadaa_daily_prayer_reminder',
          'qadaa_fasting_reminder_freq',
          'local_hijri_date_source',
          'local_hijri_official_day',
          'local_hijri_official_month',
          'local_hijri_official_year',
          'manual_day_adjustment',
          'last_schedule_today_ms',
          'last_midnight_refresh_ms',
          'last_stale_rebuild_at_ms',
          'last_home_tab_index',
          'prayer_silence_ramadan_enabled',
          'prayer_silence_ramadan_isha_extra_minutes',
          'prayer_silence_ramadan_till_fajr',
          'prayer_silence_occasions_enabled',
          'prayer_silence_occasions_extra_minutes',
          'takbeerat_quiet_hours_enabled',
          'quran_paper_color',
          'wird_paper_color',
          'kahf_paper_color',
          'auto_scroll_seconds_per_page',
          'last_seen_whats_new_version',
          'resume_screen_descriptor',
          'prayer_location_refresh_expected_prayer',
          'prayer_location_refresh_expected_at_ms',
          'last_gps_update_ms',
        ]),
        'prayerOffsetsMinutes=${prayerKeys.map((key) => '$key:${v('adjust_$key') ?? 0}').join(',')}',
        'prayerNotificationModes=${prayerKeys.map((key) => '$key:${v('notif_prayer_$key') ?? v('adhan_mode_$key') ?? 'unset'}').join(',')}',
        'preAdhanModes=${prayerKeys.map((key) => '$key:${v('notif_pre_$key') ?? v('pre_mode_$key') ?? 'unset'}').join(',')}',
        'iqamaSettings=${prayerKeys.map((key) => '$key:${v('iqama_enabled_$key') ?? 'unset'}/${v('iqama_minutes_$key') ?? 'unset'}/${v('iqama_mode_$key') ?? 'unset'}').join(',')}',
        'silencePerPrayer=${prayerKeys.map((key) => '$key:${v('prayer_silence_${key}_enabled') ?? 'base'}/${v('prayer_silence_${key}_before_minutes') ?? 'base'}/${v('prayer_silence_${key}_after_minutes') ?? 'base'}').join(',')}',
        'unlockAyahEnabled=${b('nekhtem_overlay_enabled')}',
        'unlockAyahWindowEnabled=${b('nekhtem_overlay_window_enabled')} '
            'windowStartMin=${v('nekhtem_overlay_window_start_min')} '
            'windowEndMin=${v('nekhtem_overlay_window_end_min')}',
        'unlockSalawatMode=${v('salah_unlock_mode') ?? 'none'}',
        'persistentBarEnabled=${b('persistent_notification_enabled', true)}',
        'overlayPermissionGranted=$overlay',
        'prayerSilenceEnabled=${b('prayer_silence_enabled')} '
            'beforeMin=${v('prayer_silence_before_minutes') ?? 5} '
            'afterMin=${v('prayer_silence_after_minutes') ?? 30} '
            'mode=${v('prayer_silence_mode') ?? 'silent'}',
        'hijriSystem=${v('hijri_system') ?? 'umm_alqura'}',
        unlockDiag,
      ];
      return lines.join('\n');
    } catch (_) {
      return 'settingsSnapshot=unavailable';
    }
  }

  /// Writes one line through the NATIVE logger right before export
  /// and counts native lines already in the shared file. The report
  /// header therefore proves (or disproves) the Dart/native same-file
  /// path on every single report — "zero native lines" can never
  /// again hide behind an assumed path.
  static Future<String> _nativeProbeAndStats(File? file) async {
    var probe = 'unavailable';
    if (Platform.isAndroid) {
      try {
        await const MethodChannel('app.ibad_al_rahmann/native_notifications')
            .invokeMethod<void>('nativeLog', {
              'message':
                  'Diagnostics: event=report_probe at=${DateTime.now().toIso8601String()}',
            })
            .timeout(const Duration(seconds: 3));
        probe = 'written';
      } catch (e) {
        probe = 'failed_${e.runtimeType}';
      }
    }
    var nativeLines = 0;
    var preservedLines = 0;
    var truncationMarkers = 0;
    var lastNative = 'none';
    try {
      if (file != null && await file.exists()) {
        // Native lines are "[timestamp] message"; Dart lines are
        // "[timestamp] [tag] message". Count by that real format,
        // not a short marker list that under-counted most native
        // services and made the header look like native was absent.
        final dartLine = RegExp(r'^\[[^\]]+\] \[[^\]]+\] ');
        final timestampLine = RegExp(r'^\[\d{4}-\d{2}-\d{2} ');
        for (final line in await file.readAsLines()) {
          if (line.startsWith('[preserved_critical]')) preservedLines++;
          if (line.startsWith('... [truncated]')) truncationMarkers++;
          if (timestampLine.hasMatch(line) && !dartLine.hasMatch(line)) {
            nativeLines++;
            lastNative = line.length > 180 ? line.substring(0, 180) : line;
          }
        }
      }
    } catch (_) {}
    return 'nativeProbe=$probe nativeLinesInSharedLog=$nativeLines '
        'preservedCriticalLines=$preservedLines '
        'logTruncations=$truncationMarkers '
        'dartWriteFailures=$_writeFailureCount '
        'lastDartWriteFailure=${_lastWriteFailureType ?? 'none'} '
        'loggerInitFailure=${_initFailureType ?? 'none'} '
        'lastNativeLine=$lastNative';
  }

  /// يشارك ملف السجل الرئيسي الواحد
  static Future<void> shareLog() async {
    await flushAndWait();
    try {
      final appVersion = await _getInstalledVersionLabel();
      // Battery at report time (Dec 9 2026, Yousef): a future report must
      // let the reader tell a dead phone apart from an app bug.
      final battery = await BackgroundService.getBatteryInfo();
      final path = await getLogPath();
      if (path == null) return;

      final flutterFile = File(path);
      String combined = '';

      // رأس الملف
      combined += '═══════════ عباد الرحمن — سجل التطبيق ═══════════\n';
      combined += 'الوقت: ${DateTime.now()}\n\n';
      combined += 'الإصدار المثبت: $appVersion\n';
      combined += 'البطارية وقت التقرير: $battery\n';
      combined += '${await _settingsSnapshot()}\n';
      combined += '${await _nativeProbeAndStats(flutterFile)}\n\n';

      // The one main log (Flutter + native + notifications interleaved).
      combined += '────── سجل التطبيق ──────\n';
      if (await flutterFile.exists()) {
        combined += await flutterFile.readAsString();
      } else {
        combined += '(لا يوجد)\n';
      }

      final timeStr = DateFormat('yyyy_MM_dd_HHmmss').format(DateTime.now());
      final dir = await getTemporaryDirectory();
      final tempFile = File('${dir.path}/ibad_app_log_$timeStr.txt');
      await tempFile.writeAsString(_redactSensitiveData(combined));

      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(tempFile.path)],
          subject:
              'سجل عباد الرحمن v$appVersion — ${DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now())}',
          text: 'سجل التطبيق لتشخيص المشاكل (الإصدار $appVersion)',
        ),
      );
    } catch (e) {
      debugPrint('AppLogger.shareLog error type: ${e.runtimeType}');
    }
  }

  /// الإبلاغ عن مشكلة وتجهيز ملف السجل وإرساله
  static Future<void> reportIssue(BuildContext context) async {
    try {
      await flushAndWait();
      final appVersion = await _getInstalledVersionLabel();
      // Battery at report time (Dec 9 2026, Yousef): a future report must
      // let the reader tell a dead phone apart from an app bug.
      final battery = await BackgroundService.getBatteryInfo();
      final timeStr = DateFormat('yyyy_MM_dd_HHmmss').format(DateTime.now());
      final path = await getLogPath();
      final flutterFile = path != null ? File(path) : null;

      String combined = '';
      combined += '═══════════ تقرير تشخيص مشكلة — عباد الرحمن ═══════════\n';
      combined += 'إصدار التطبيق المثبت: $appVersion\n';
      combined += 'البطارية وقت التقرير: $battery\n';
      combined +=
          'تاريخ التقرير: ${DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now())}\n';
      combined += 'إصدار التطبيق: $appVersion\n';
      combined +=
          'نظام التشغيل: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}\n';
      combined += '${await _settingsSnapshot()}\n';
      combined += '${await _nativeProbeAndStats(flutterFile)}\n\n';

      combined += '────── سجل التطبيق ──────\n';
      if (flutterFile != null && await flutterFile.exists()) {
        combined += await flutterFile.readAsString();
      } else {
        combined += '(لا يوجد سجل)\n';
      }

      final dir = await getTemporaryDirectory();
      final tempFile = File('${dir.path}/ibad_issue_report_$timeStr.txt');
      await tempFile.writeAsString(_redactSensitiveData(combined));

      final messageText =
          'السلام عليكم ورحمة الله وبركاته،\n'
          'أود الإبلاغ عن مشكلة في تطبيق عباد الرحمن (الإصدار $appVersion):\n\n'
          '[يرجى كتابة تفاصيل المشكلة هنا]\n\n'
          '(مرفق ملف سجل التطبيق للتشخيص)';

      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(tempFile.path)],
          subject: 'تقرير مشكلة — تطبيق عباد الرحمن',
          text: messageText,
        ),
      );
    } catch (e) {
      debugPrint('AppLogger.reportIssue error type: ${e.runtimeType}');
      if (context.mounted) {
        GoldToast.show(
          context,
          'حدث خطأ أثناء تجهيز التقرير (${e.runtimeType})',
          variant: GoldPopupVariant.error,
        );
      }
    }
  }
}

class _DiagnosticLifecycleObserver with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    AppLogger._onLifecycleState(state);
  }
}
