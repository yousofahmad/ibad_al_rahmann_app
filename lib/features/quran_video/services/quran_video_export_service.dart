import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ffmpeg_kit_flutter_new_video/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_video/ffmpeg_session.dart';
import 'package:ffmpeg_kit_flutter_new_video/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new_video/log.dart';
import 'package:ffmpeg_kit_flutter_new_video/return_code.dart';
import 'package:ffmpeg_kit_flutter_new_video/statistics.dart';
import 'package:ibad_al_rahmann/core/helpers/background_resource_download_service.dart';
import 'package:ibad_al_rahmann/features/quran_reciters/data/models/reciter_model.dart';
import 'package:ibad_al_rahmann/features/quran_video/models/quran_video_options.dart';
import 'package:ibad_al_rahmann/features/quran_video/services/quran_video_caption_overlay.dart';
import 'package:ibad_al_rahmann/features/quran_video/services/quran_video_audio_cache.dart';
import 'package:ibad_al_rahmann/features/quran_video/services/quran_video_command_builder.dart';
import 'package:ibad_al_rahmann/features/quran_video/services/quran_video_encoder_policy.dart';
import 'package:ibad_al_rahmann/core/helpers/feature_resource_repository.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:quran/quran.dart' as quran;

class QuranVideoExportProgress {
  const QuranVideoExportProgress({
    required this.fraction,
    required this.message,
  });

  final double fraction;
  final String message;
}

typedef QuranVideoProgressCallback =
    void Function(QuranVideoExportProgress progress);
typedef QuranVideoDiagnosticSink =
    void Function(String event, Map<String, Object?> fields);

class QuranVideoExportResult {
  const QuranVideoExportResult({
    required this.path,
    required this.durationMs,
    required this.fileSizeBytes,
  });

  final String path;
  final int durationMs;
  final int fileSizeBytes;
}

class QuranVideoExportException implements Exception {
  const QuranVideoExportException(this.message);

  final String message;

  @override
  String toString() => message;
}

class _EncoderAttempt {
  const _EncoderAttempt({
    required this.session,
    this.timedOut = false,
    this.ffmpegLogTail = '',
  });

  final FFmpegSession session;
  final bool timedOut;

  /// Sanitized tail of FFmpeg's own log output for this attempt, attached
  /// to failure diagnostics so an issue report names the actual error
  /// instead of only a return code.
  final String ffmpegLogTail;
}

class _PreparedVerseAudio {
  const _PreparedVerseAudio({
    required this.verseNumber,
    required this.durationMs,
    this.timing,
  });

  final int verseNumber;
  final int durationMs;
  final VerseTiming? timing;
}

class _PreparedAudioTrack {
  const _PreparedAudioTrack({
    required this.kind,
    required this.input,
    required this.durationMs,
    required this.verses,
    this.clipStartMs = 0,
    this.clipEndMs = 0,
  });

  final QuranVideoAudioKind kind;
  final String input;
  final int durationMs;
  final List<_PreparedVerseAudio> verses;
  final int clipStartMs;
  final int clipEndMs;
}

class QuranVideoExportService {
  /// Case 50: app-level singleton — leaving the creator screen must
  /// not cancel the export. The screen only observes [progress]; the
  /// explicit cancel button is the only thing that stops it.
  static final QuranVideoExportService instance = QuranVideoExportService();

  final ValueNotifier<QuranVideoExportProgress?> progress =
      ValueNotifier<QuranVideoExportProgress?>(null);
  QuranVideoExportResult? lastResult;
  bool get isExporting => _isExporting;
  int _lastNotifiedPercent = -1;

  static const int _notificationId = 888001;
  static const String _notificationChannelId = 'quran_video_export_v1';

  Future<void> _showExportNotification({
    required String title,
    required String body,
    int? percent,
    bool ongoing = false,
    String kind = 'progress',
  }) async {
    try {
      final plugin = FlutterLocalNotificationsPlugin();
      await plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_stat_general'),
        ),
      );
      final androidPlugin = plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      final active = await androidPlugin?.getActiveNotifications();
      final replaced =
          active?.any((entry) => entry.id == _notificationId) ?? false;
      await androidPlugin?.createNotificationChannel(
        const AndroidNotificationChannel(
          _notificationChannelId,
          'إنشاء فيديو القرآن',
          description: 'تقدم إنشاء فيديو القرآن واكتماله',
          importance: Importance.low,
          playSound: false,
          enableVibration: false,
        ),
      );
      await plugin.show(
        id: _notificationId,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _notificationChannelId,
            'إنشاء فيديو القرآن',
            icon: 'ic_stat_general',
            importance: Importance.low,
            priority: Priority.low,
            silent: true,
            ongoing: ongoing,
            autoCancel: !ongoing,
            onlyAlertOnce: true,
            showProgress: percent != null,
            maxProgress: 100,
            progress: percent ?? 0,
          ),
        ),
        payload: 'quran_video',
      );
      _logDiagnostic(
        replaced ? 'notification_replaced' : 'notification_posted',
        {
          'type': 'quran_video_export',
          'notificationId': _notificationId,
          'channel': _notificationChannelId,
          'kind': kind,
          'percent': percent,
          'ongoing': ongoing,
          'replacedExisting': replaced,
        },
      );
    } catch (e, stack) {
      AppLogger.logFailure(
        'QuranVideo',
        'export_notification_failed',
        e,
        stack,
        {
          'notificationId': _notificationId,
          'kind': kind,
          'percent': percent,
          'ongoing': ongoing,
        },
      );
    }
  }

  void _notifyProgress(QuranVideoExportProgress value) {
    final percent = (value.fraction.clamp(0, 1) * 100).round();
    if (percent == _lastNotifiedPercent && percent < 100) return;
    _lastNotifiedPercent = percent;
    _updateExportFgs(value.message, percent);
  }

  /// Case 50: native foreground service host + progress
  /// notification (VideoExportService.kt). The old
  /// flutter_local_notifications progress post did not keep the
  /// process alive; the FGS does. Start on export, update on
  /// progress, stop in finally. Failures never affect the export.
  static const MethodChannel _exportFgsChannel = MethodChannel(
    'app.ibad_al_rahmann/native_notifications',
  );
  bool _exportFgsRunning = false;
  Future<void>? _exportFgsStartFuture;
  int _exportFgsGeneration = 0;

  Future<void> _startExportFgs() async {
    final generation = ++_exportFgsGeneration;
    final future = _startExportFgsInternal(generation);
    _exportFgsStartFuture = future;
    await future;
  }

  Future<void> _startExportFgsInternal(int generation) async {
    try {
      final started = await _exportFgsChannel.invokeMethod<bool>(
        'videoExportStart',
        {'message': 'جارٍ تجهيز التلاوة…', 'percent': 0},
      );
      if (generation != _exportFgsGeneration) {
        _logDiagnostic('export_fgs_start_skipped', {
          'reason': 'superseded_generation',
          'generation': generation,
        });
        return;
      }
      _exportFgsRunning = started ?? false;
      _logDiagnostic('export_fgs_start_result', {
        'started': _exportFgsRunning,
        'notificationId': 888002,
        'generation': generation,
      });
    } catch (e, stack) {
      _exportFgsRunning = false;
      AppLogger.logFailure('QuranVideo', 'export_fgs_start_failed', e, stack);
    }
  }

  void _updateExportFgs(String message, int percent) {
    if (!_exportFgsRunning) {
      _logDiagnostic('export_fgs_update_skipped', {
        'reason': 'not_running_or_start_pending',
        'percent': percent,
        'notificationId': 888002,
      });
      return;
    }
    unawaited(
      _exportFgsChannel
          .invokeMethod<bool>('videoExportUpdate', {
            'message': message,
            'percent': percent,
          })
          .catchError((Object e, StackTrace stack) {
            AppLogger.logFailure(
              'QuranVideo',
              'export_fgs_update_failed',
              e,
              stack,
              {'percent': percent},
            );
            return false;
          }),
    );
  }

  Future<void> _stopExportFgs() async {
    final pendingStart = _exportFgsStartFuture;
    if (pendingStart != null) await pendingStart;
    if (!_exportFgsRunning) {
      _logDiagnostic('export_fgs_stop_skipped', {
        'reason': 'not_running',
        'notificationId': 888002,
      });
      return;
    }
    _exportFgsRunning = false;
    _exportFgsStartFuture = null;
    try {
      final stopped = await _exportFgsChannel.invokeMethod<bool>(
        'videoExportStop',
      );
      _logDiagnostic('export_fgs_stopped', {
        'stopped': stopped ?? false,
        'notificationId': 888002,
      });
    } catch (e, stack) {
      AppLogger.logFailure('QuranVideo', 'export_fgs_stop_failed', e, stack);
    }
  }

  QuranVideoExportService({
    QuranVideoDiagnosticSink? diagnosticSink,
    QuranVideoAudioCache? audioCache,
  }) : _diagnosticSink = diagnosticSink,
       _audioCache = audioCache ?? QuranVideoAudioCache();

  static const Duration _encoderStartupTimeout = Duration(seconds: 20);

  final QuranVideoDiagnosticSink? _diagnosticSink;

  /// Persistent cache for downloaded recitation audio. Files here are
  /// deliberately kept after export (success or failure) so a retry reuses
  /// them instead of downloading the same ayahs again.
  final QuranVideoAudioCache _audioCache;
  int? _activeSessionId;
  String? _activeResourceDownloadId;
  bool _isExporting = false;
  bool _cancelRequested = false;
  Timer? _heartbeatTimer;
  String? _activeOperationId;
  String _activeDiagnosticStage = 'idle';
  DateTime? _diagnosticStageStartedAt;

  void _logDiagnostic(String event, Map<String, Object?> fields) {
    try {
      final sink = _diagnosticSink;
      if (sink == null) {
        AppLogger.logEvent('QuranVideo', event, fields);
      } else {
        sink(event, fields);
      }
    } catch (_) {
      // Diagnostic failures must never affect export work.
    }
  }

  void _setDiagnosticStage(String stage) {
    _activeDiagnosticStage = stage;
    _diagnosticStageStartedAt = DateTime.now();
    _logDiagnostic('phase_started', {
      'operation_id': _activeOperationId,
      'phase': stage,
    });
  }

  Future<QuranVideoExportResult> export({
    required ReciterAudioModel reciter,
    required int surahNumber,
    required int fromVerse,
    required int toVerse,
    required String backgroundPath,
    required QuranVideoBackgroundType backgroundType,
    required QuranVideoExportOptions options,
    required QuranVideoProgressCallback onProgress,
  }) async {
    if (_isExporting) {
      _logDiagnostic('export_skipped', {
        'reason': 'another_export_in_progress',
      });
      throw const QuranVideoExportException('يوجد تصدير آخر قيد التنفيذ.');
    }
    _isExporting = true;
    _cancelRequested = false;
    _lastNotifiedPercent = -1;
    void reportProgress(QuranVideoExportProgress value) {
      progress.value = value;
      _notifyProgress(value);
      onProgress(value);
    }

    await _startExportFgs();
    final startedAt = DateTime.now();
    final stopwatch = Stopwatch()..start();
    final operationId = startedAt.microsecondsSinceEpoch.toString();
    Directory? workDirectory;
    String? outputPath;
    var audioKind = 'unresolved';
    var completedSuccessfully = false;
    var failureLogged = false;
    _activeOperationId = operationId;
    _diagnosticStageStartedAt = startedAt;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      _logDiagnostic('export_heartbeat', {
        'operation_id': operationId,
        'phase': _activeDiagnosticStage,
        'elapsed_ms': stopwatch.elapsedMilliseconds,
        'phase_elapsed_ms': DateTime.now()
            .difference(_diagnosticStageStartedAt ?? startedAt)
            .inMilliseconds,
        'cancel_requested': _cancelRequested,
      });
    });

    try {
      _setDiagnosticStage('validate_request');
      _logDiagnostic('export_started', {
        'operation_id': operationId,
        'trigger': 'user_request',
        'started_at': startedAt.toIso8601String(),
        'display_mode': options.displayMode.name,
        'background_type': backgroundType.name,
        'width': options.width,
        'height': options.height,
        'font_size': options.fontSize,
        'position': options.position,
        'show_text_panel': options.showTextPanel,
        'panel_opacity': options.panelOpacity,
        'panel_fit_to_text': options.panelFitToText,
        'show_highlight': options.showHighlight,
        'show_branding': options.showBranding,
      });
      _validateRequest(surahNumber, fromVerse, toVerse, backgroundPath);
      _setDiagnosticStage('prepare_audio_track');
      reportProgress(
        const QuranVideoExportProgress(
          fraction: 0.03,
          message: 'جارٍ تجهيز بيانات التلاوة…',
        ),
      );
      reportProgress(
        const QuranVideoExportProgress(
          fraction: 0.04,
          message: 'جارٍ قراءة توقيت الآيات لهذا القارئ…',
        ),
      );
      final temporaryDirectory = await getTemporaryDirectory();
      workDirectory = Directory(
        p.join(
          temporaryDirectory.path,
          'quran_video_${DateTime.now().microsecondsSinceEpoch}',
        ),
      );
      await workDirectory.create(recursive: true);

      final track = await _prepareAudioTrack(
        reciter: reciter,
        surahNumber: surahNumber,
        fromVerse: fromVerse,
        toVerse: toVerse,
        workDirectory: workDirectory,
        options: options,
        onProgress: reportProgress,
      );
      audioKind = track.kind.name;
      _logDiagnostic('audio_prepared', {
        'operation_id': operationId,
        'audio_kind': audioKind,
        'media_duration_ms': track.durationMs,
        'elapsed_ms': stopwatch.elapsedMilliseconds,
      });
      _checkCancelled();

      _setDiagnosticStage('build_subtitles');
      final cues = _buildSubtitleCues(
        track: track,
        surahNumber: surahNumber,
        displayMode: options.displayMode,
      );
      if (cues.isEmpty) {
        throw const QuranVideoExportException(
          'لم أجد توقيتًا صالحًا لعرض الآيات لهذا القارئ. جرّب قارئًا آخر أو غيّر طريقة العرض إلى آية بآية.',
        );
      }
      // Caption images are rendered per encode attempt below, at that
      // attempt's resolution, so the 720p software fallback gets text
      // sized for 720p instead of a downscaled 1080p caption.

      final documentsDirectory = await getApplicationDocumentsDirectory();
      final outputDirectory = Directory(
        p.join(documentsDirectory.path, 'quran_videos'),
      );
      await outputDirectory.create(recursive: true);
      // Keep exported videos out of the gallery until the user saves
      // one explicitly; without this the media scanner indexes every
      // export (and its thumbnail) as a new gallery item.
      final noMedia = File(p.join(outputDirectory.path, '.nomedia'));
      if (!await noMedia.exists()) await noMedia.writeAsString('');
      outputPath = p.join(
        outputDirectory.path,
        'quran_${surahNumber}_$fromVerse-$toVerse-${DateTime.now().millisecondsSinceEpoch}.mp4',
      );

      reportProgress(
        const QuranVideoExportProgress(
          fraction: 0.38,
          message: 'جارٍ إنشاء الفيديو ومزامنة الآيات…',
        ),
      );

      // The fallback must be an encoder that exists in the shipped
      // ffmpeg_kit_flutter_new_video package: its _video variant carries
      // no GPL codecs, so libx264 is absent and that fallback could never
      // run (2026-12-17 device report: instant return_code=1). FFmpeg's
      // native mpeg4 encoder is always present.
      final encoders = <String>[_videoEncoderForCurrentPlatform(), 'mpeg4'];
      _EncoderAttempt? successfulAttempt;
      var usedEncoder = encoders.first;
      var usedOptions = options;
      for (var index = 0; index < encoders.length; index++) {
        final encoder = encoders[index];
        usedEncoder = encoder;
        _setDiagnosticStage('encode_attempt_${index + 1}');
        // Software fallback at 1080p ran at 0.81x realtime on device
        // (2026-12-21); stepping the fallback down to 720p (44% of the
        // pixels, same aspect) roughly doubles its speed so it finishes
        // well inside the timeout. The hardware attempt keeps the
        // user-selected resolution.
        final attemptOptions =
            encoder == 'mpeg4' &&
                options.resolution == QuranVideoResolution.fullHd1080
            ? options.copyWith(resolution: QuranVideoResolution.hd720)
            : options;
        usedOptions = attemptOptions;
        _setDiagnosticStage('render_captions_attempt_${index + 1}');
        final captionOverlay = await QuranVideoCaptionOverlayRenderer.render(
          cues: cues,
          options: attemptOptions,
          outputDirectory: Directory(
            p.join(workDirectory.path, 'captions_${index + 1}'),
          ),
        );
        _logDiagnostic('captions_rendered', {
          'operation_id': operationId,
          'attempt': index + 1,
          'caption_count': captionOverlay.captionCount,
          'canvas_width': captionOverlay.canvasWidth,
          'canvas_height': captionOverlay.canvasHeight,
          'caption_x': captionOverlay.x,
          'caption_y': captionOverlay.y,
          'font_size_px': QuranVideoCaptionOverlayRenderer.fontSizePxFor(
            attemptOptions,
          ).round(),
        });
        final branding = await QuranVideoCaptionOverlayRenderer.renderBranding(
          options: attemptOptions,
          outputDirectory: Directory(
            p.join(workDirectory.path, 'captions_${index + 1}'),
          ),
        );
        _setDiagnosticStage('encode_attempt_${index + 1}');
        final arguments = QuranVideoCommandBuilder.build(
          audioKind: track.kind,
          audioInput: track.input,
          audioClipStartMs: track.clipStartMs,
          audioClipEndMs: track.clipEndMs,
          backgroundType: backgroundType,
          backgroundPath: backgroundPath,
          captionConcatPath: captionOverlay.concatPath,
          captionX: captionOverlay.x,
          captionY: captionOverlay.y,
          brandingPath: branding?.path,
          brandingX: branding?.x ?? 0,
          brandingY: branding?.y ?? 0,
          outputPath: outputPath,
          videoEncoder: encoder,
          options: attemptOptions,
          mediaDurationMs: track.durationMs,
        );
        _logDiagnostic('encoding_started', {
          'operation_id': operationId,
          'encoder': encoder,
          'attempt': index + 1,
          'timeout_ms': _encoderTimeout(track.durationMs).inMilliseconds,
          'media_duration_ms': track.durationMs,
          'width': attemptOptions.width,
          'height': attemptOptions.height,
        });
        late final _EncoderAttempt attempt;
        try {
          attempt = await _runEncoderAttempt(
            arguments: arguments,
            encoder: encoder,
            durationMs: track.durationMs,
            onProgress: reportProgress,
          );
        } catch (error) {
          final cancelled =
              _cancelRequested ||
              (error is QuranVideoExportException &&
                  error.message == 'تم إلغاء إنشاء الفيديو.');
          if (!QuranVideoEncoderPolicy.shouldRetryAfterStartupFailure(
            cancelled: cancelled,
          )) {
            throw const QuranVideoExportException('تم إلغاء إنشاء الفيديو.');
          }
          _logDiagnostic('encoding_attempt_failed', {
            'operation_id': operationId,
            'encoder': encoder,
            'reason': 'startup_failure',
            'error_type': error.runtimeType.toString(),
          });
          if (index + 1 < encoders.length) {
            _logDiagnostic('encoding_fallback_started', {
              'operation_id': operationId,
              'from_encoder': encoder,
              'to_encoder': encoders[index + 1],
              'reason': 'startup_failure',
            });
            reportProgress(
              const QuranVideoExportProgress(
                fraction: 0.38,
                message: 'تعذر تشغيل محرك الترميز؛ جارٍ استخدام محرك بديل…',
              ),
            );
          }
          _checkCancelled();
          continue;
        }
        _checkCancelled();
        final returnCode = await attempt.session.getReturnCode();
        final disposition = QuranVideoEncoderPolicy.decide(
          timedOut: attempt.timedOut,
          succeeded: ReturnCode.isSuccess(returnCode),
          cancelled: ReturnCode.isCancel(returnCode) || _cancelRequested,
        );
        if (disposition == QuranVideoEncoderAttemptDisposition.succeeded) {
          successfulAttempt = attempt;
          break;
        }
        if (disposition == QuranVideoEncoderAttemptDisposition.cancelled) {
          throw const QuranVideoExportException('تم إلغاء إنشاء الفيديو.');
        }
        _logDiagnostic('encoding_attempt_failed', {
          'operation_id': operationId,
          'encoder': encoder,
          'reason': attempt.timedOut ? 'timeout' : 'return_code',
          'timed_out': attempt.timedOut,
          'return_code': returnCode?.getValue(),
          if (attempt.ffmpegLogTail.isNotEmpty)
            'ffmpeg_log_tail': attempt.ffmpegLogTail,
        });
        if (index + 1 < encoders.length) {
          _logDiagnostic('encoding_fallback_started', {
            'operation_id': operationId,
            'from_encoder': encoder,
            'to_encoder': encoders[index + 1],
          });
          reportProgress(
            const QuranVideoExportProgress(
              fraction: 0.38,
              message: 'محرك الترميز لم يستجب؛ جارٍ استخدام محرك بديل…',
            ),
          );
        }
      }

      if (successfulAttempt == null) {
        _logDiagnostic('export_failed', {
          'operation_id': operationId,
          'reason': 'all_video_encoders_failed',
          'encoder': usedEncoder,
          'phase': _activeDiagnosticStage,
          'finished_at': DateTime.now().toIso8601String(),
          'elapsed_ms': stopwatch.elapsedMilliseconds,
        });
        failureLogged = true;
        throw const QuranVideoExportException(
          'تعذر إنشاء الفيديو. تحقق من مساحة التخزين، ثم حاول مرة أخرى.',
        );
      }

      _setDiagnosticStage('verify_output');
      final outputFile = File(outputPath);
      if (!await outputFile.exists() || await outputFile.length() == 0) {
        throw const QuranVideoExportException(
          'انتهى التصدير دون إنشاء ملف فيديو صالح. حاول مرة أخرى.',
        );
      }
      final fileSizeBytes = await outputFile.length();
      _logDiagnostic('export_finished', {
        'operation_id': operationId,
        'audio_kind': audioKind,
        'media_duration_ms': track.durationMs,
        'file_size_bytes': fileSizeBytes,
        // Actual encoded size: the software fallback steps down to
        // 720p, and logging the requested 1080p hid that (2026-12-23
        // report: finished width=1080 for a 720x1280 file).
        'width': usedOptions.width,
        'height': usedOptions.height,
        'encoder': usedEncoder,
        'finished_at': DateTime.now().toIso8601String(),
        'elapsed_ms': stopwatch.elapsedMilliseconds,
      });
      reportProgress(
        const QuranVideoExportProgress(
          fraction: 1,
          message: 'اكتمل إنشاء الفيديو',
        ),
      );
      completedSuccessfully = true;
      final result = QuranVideoExportResult(
        path: outputPath,
        durationMs: track.durationMs,
        fileSizeBytes: fileSizeBytes,
      );
      lastResult = result;
      unawaited(
        _showExportNotification(
          title: 'اكتمل إنشاء فيديو القرآن',
          body: 'الفيديو جاهز — افتح التطبيق لحفظه أو مشاركته',
          kind: 'success',
        ),
      );
      return result;
    } on BackgroundResourceDownloadException catch (error) {
      if (error.wasCancelled || _cancelRequested) {
        throw const QuranVideoExportException('تم إلغاء إنشاء الفيديو.');
      }
      _logDiagnostic('export_failed', {
        'operation_id': operationId,
        'reason': 'audio_download_failed',
        'error_type': error.runtimeType.toString(),
        'phase': _activeDiagnosticStage,
        'finished_at': DateTime.now().toIso8601String(),
        'elapsed_ms': stopwatch.elapsedMilliseconds,
      });
      failureLogged = true;
      throw const QuranVideoExportException(
        'تعذر تنزيل التلاوة. تحقق من اتصال الإنترنت ثم حاول مرة أخرى.',
      );
    } on QuranVideoExportException catch (error) {
      if (error.message == 'تم إلغاء إنشاء الفيديو.') {
        _logDiagnostic('export_cancelled', {
          'operation_id': operationId,
          'phase': _activeDiagnosticStage,
          'finished_at': DateTime.now().toIso8601String(),
          'elapsed_ms': stopwatch.elapsedMilliseconds,
        });
      } else if (!failureLogged) {
        _logDiagnostic('export_failed', {
          'operation_id': operationId,
          'reason': 'export_exception',
          'detail': error.message,
          'phase': _activeDiagnosticStage,
          'audio_kind': audioKind,
          'finished_at': DateTime.now().toIso8601String(),
          'elapsed_ms': stopwatch.elapsedMilliseconds,
        });
      }
      rethrow;
    } catch (error) {
      _logDiagnostic('export_failed', {
        'operation_id': operationId,
        'reason': error.runtimeType.toString(),
        'phase': _activeDiagnosticStage,
        'audio_kind': audioKind,
        'finished_at': DateTime.now().toIso8601String(),
        'elapsed_ms': stopwatch.elapsedMilliseconds,
      });
      failureLogged = true;
      if (_cancelRequested) {
        throw const QuranVideoExportException('تم إلغاء إنشاء الفيديو.');
      }
      throw const QuranVideoExportException(
        'حدث خطأ أثناء إنشاء الفيديو. راجع اتصال الإنترنت والمساحة المتاحة وحاول مرة أخرى.',
      );
    } finally {
      unawaited(_stopExportFgs());
      _setDiagnosticStage('cleanup');
      _activeSessionId = null;
      _activeResourceDownloadId = null;
      _isExporting = false;
      if (workDirectory != null && await workDirectory.exists()) {
        try {
          await workDirectory.delete(recursive: true);
        } catch (e, stack) {
          AppLogger.logFailure(
            'QuranVideo',
            'export_work_cleanup_failed',
            e,
            stack,
          );
        }
      }
      // Downloaded recitation audio is NOT deleted here: it lives in the
      // persistent QuranVideoAudioCache so retrying a failed export (or
      // exporting the same ayahs again) does not redownload it.
      if (!completedSuccessfully && outputPath != null) {
        try {
          final outputFile = File(outputPath);
          if (await outputFile.exists()) await outputFile.delete();
        } catch (e, stack) {
          AppLogger.logFailure(
            'QuranVideo',
            'export_partial_output_cleanup_failed',
            e,
            stack,
          );
        }
      }
      stopwatch.stop();
      _logDiagnostic('cleanup_finished', {
        'operation_id': operationId,
        'elapsed_ms': stopwatch.elapsedMilliseconds,
        'completed_successfully': completedSuccessfully,
      });
      if (!completedSuccessfully && !_cancelRequested) {
        unawaited(
          _showExportNotification(
            title: 'تعذر إنشاء فيديو القرآن',
            body: 'حدث خطأ أثناء الإنشاء — افتح التطبيق للمحاولة مرة أخرى',
            kind: 'failure',
          ),
        );
      }
      if (_cancelRequested) {
        try {
          await FlutterLocalNotificationsPlugin().cancel(id: _notificationId);
          _logDiagnostic('notification_cancelled', {
            'type': 'quran_video_export',
            'notificationId': _notificationId,
            'reason': 'export_cancelled',
          });
        } catch (e, stack) {
          AppLogger.logFailure(
            'QuranVideo',
            'notification_cancel_failed',
            e,
            stack,
            {'notificationId': _notificationId},
          );
        }
      }
      _heartbeatTimer?.cancel();
      _heartbeatTimer = null;
      _activeOperationId = null;
      _activeDiagnosticStage = 'idle';
      _diagnosticStageStartedAt = null;
    }
  }

  /// Renders one frame exactly as the export will produce it — same
  /// background scale/crop, same caption image, same position — so the
  /// user can verify size/order/placement before (and while) the full
  /// encode runs. No audio is downloaded for this. Returns the PNG
  /// path inside the app cache (with a .nomedia marker, so preview
  /// frames never appear in the gallery).
  Future<String> renderPreviewFrame({
    required String backgroundPath,
    required QuranVideoBackgroundType backgroundType,
    required String verseText,
    required QuranVideoExportOptions options,
  }) async {
    final temporaryDirectory = await getTemporaryDirectory();
    final previewDirectory = Directory(
      p.join(temporaryDirectory.path, 'quran_video_live_preview'),
    );
    await previewDirectory.create(recursive: true);
    final noMedia = File(p.join(previewDirectory.path, '.nomedia'));
    if (!await noMedia.exists()) await noMedia.writeAsString('');

    final words = verseText
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList(growable: false);
    final overlay = await QuranVideoCaptionOverlayRenderer.render(
      cues: [
        QuranVideoSubtitleCue(
          startMs: 0,
          endMs: 1000,
          words: words,
          highlightedWordIndex:
              options.displayMode == QuranVideoDisplayMode.ayahByAyah
              ? null
              : 1,
        ),
      ],
      options: options,
      outputDirectory: Directory(p.join(previewDirectory.path, 'captions')),
    );
    final outputPath = p.join(
      previewDirectory.path,
      'frame_${DateTime.now().microsecondsSinceEpoch}.png',
    );
    final branding = await QuranVideoCaptionOverlayRenderer.renderBranding(
      options: options,
      outputDirectory: Directory(p.join(previewDirectory.path, 'captions')),
    );
    final session = await FFmpegKit.executeWithArguments(
      QuranVideoCommandBuilder.buildPreviewFrame(
        backgroundType: backgroundType,
        backgroundPath: backgroundPath,
        captionConcatPath: overlay.concatPath,
        captionX: overlay.x,
        captionY: overlay.y,
        brandingPath: branding?.path,
        brandingX: branding?.x ?? 0,
        brandingY: branding?.y ?? 0,
        outputPath: outputPath,
        options: options,
      ),
    );
    final returnCode = await session.getReturnCode();
    if (!ReturnCode.isSuccess(returnCode) || !await File(outputPath).exists()) {
      _logDiagnostic('live_preview_failed', {
        'return_code': returnCode?.getValue(),
        'background_type': backgroundType.name,
      });
      throw const QuranVideoExportException(
        'تعذر تجهيز المعاينة الحية. جرّب خلفية أخرى.',
      );
    }
    _logDiagnostic('live_preview_rendered', {
      'width': options.width,
      'height': options.height,
      'font_size': options.fontSize,
      'position': options.position,
    });
    return outputPath;
  }

  Future<void> cancel() async {
    _cancelRequested = true;
    final downloadId = _activeResourceDownloadId;
    if (downloadId != null) {
      try {
        await BackgroundResourceDownloadService.instance.cancel(downloadId);
        _logDiagnostic('export_download_cancelled', const {});
      } catch (e, stack) {
        AppLogger.logFailure(
          'QuranVideo',
          'export_download_cancel_failed',
          e,
          stack,
        );
      }
    }
    final sessionId = _activeSessionId;
    if (sessionId != null) {
      try {
        await FFmpegKit.cancel(sessionId);
        _logDiagnostic('export_encoder_cancelled', {'session_id': sessionId});
      } catch (e, stack) {
        AppLogger.logFailure(
          'QuranVideo',
          'export_encoder_cancel_failed',
          e,
          stack,
          {'session_id': sessionId},
        );
      }
    }
  }

  Future<_EncoderAttempt> _runEncoderAttempt({
    required List<String> arguments,
    required String encoder,
    required int durationMs,
    required QuranVideoProgressCallback onProgress,
  }) async {
    final completion = Completer<FFmpegSession>();
    // Progress watchdog: statistics callbacks are the encoder's heartbeat.
    // h264_mediacodec hung on device with no statistics at all while the
    // attempt waited out the full timeout before falling back
    // (2026-12-18, again 2026-12-21 at frame 0); 12 s without
    // progress cancels into the fallback.
    var lastProgressAt = DateTime.now();
    var lastFrame = 0;
    var lastMediaTimeMs = 0;
    var lastSpeed = 0.0;
    var hangDetected = false;
    final hangSignal = Completer<void>();
    // Bounded tail of FFmpeg's own output (loglevel is already 'error'),
    // kept so a failed attempt can log why it failed. Sanitized before it
    // reaches diagnostics; raw logs may contain private paths/URLs.
    final ffmpegLog = StringBuffer();
    final startFuture = FFmpegKit.executeWithArgumentsAsync(
      arguments,
      (completedSession) {
        if (!completion.isCompleted) completion.complete(completedSession);
      },
      (Log log) {
        ffmpegLog.write(log.getMessage());
        if (ffmpegLog.length > 8192) {
          final tail = ffmpegLog.toString();
          ffmpegLog
            ..clear()
            ..write(tail.substring(tail.length - 4096));
        }
      },
      (Statistics statistics) {
        if (statistics.getVideoFrameNumber() > lastFrame ||
            statistics.getTime() > lastMediaTimeMs) {
          lastProgressAt = DateTime.now();
        }
        lastFrame = statistics.getVideoFrameNumber();
        lastMediaTimeMs = statistics.getTime();
        lastSpeed = statistics.getSpeed();
        final fraction = durationMs <= 0
            ? 0.65
            : (statistics.getTime() / durationMs).clamp(0.0, 1.0);
        onProgress(
          QuranVideoExportProgress(
            fraction: 0.38 + fraction * 0.58,
            message: 'جارٍ ترميز الفيديو…',
          ),
        );
      },
    );
    late final FFmpegSession session;
    try {
      session = await startFuture.timeout(_encoderStartupTimeout);
    } on TimeoutException {
      _logDiagnostic('encoder_start_timeout', {
        'operation_id': _activeOperationId,
        'encoder': encoder,
        'timeout_ms': _encoderStartupTimeout.inMilliseconds,
      });
      unawaited(
        startFuture
            .then((lateSession) async {
              try {
                await FFmpegKit.cancel(lateSession.getSessionId());
                _logDiagnostic('export_late_encoder_cancelled', {
                  'session_id': lateSession.getSessionId(),
                });
              } catch (e, stack) {
                AppLogger.logFailure(
                  'QuranVideo',
                  'export_late_encoder_cancel_failed',
                  e,
                  stack,
                );
              }
            })
            .catchError((Object e, StackTrace stack) {
              AppLogger.logFailure(
                'QuranVideo',
                'export_late_encoder_start_failed',
                e,
                stack,
              );
            }),
      );
      if (_cancelRequested) {
        throw const QuranVideoExportException('تم إلغاء إنشاء الفيديو.');
      }
      throw const QuranVideoExportException(
        'لم يستجب محرك الترميز لبدء التصدير؛ أُوقفت المحاولة.',
      );
    }
    _activeSessionId = session.getSessionId();
    lastProgressAt = DateTime.now();
    final watchdog = Timer.periodic(const Duration(seconds: 2), (_) {
      if (completion.isCompleted || hangDetected) return;
      if (!QuranVideoEncoderPolicy.isHung(
        lastProgressAt: lastProgressAt,
        now: DateTime.now(),
      )) {
        return;
      }
      hangDetected = true;
      _logDiagnostic('encoding_hang_detected', {
        'operation_id': _activeOperationId,
        'encoder': encoder,
        'last_frame': lastFrame,
        'last_media_time_ms': lastMediaTimeMs,
        'last_speed': lastSpeed,
        'hang_threshold_ms':
            QuranVideoEncoderPolicy.hangThreshold.inMilliseconds,
      });
      if (!hangSignal.isCompleted) hangSignal.complete();
    });
    if (_cancelRequested) {
      await FFmpegKit.cancel(_activeSessionId);
    }

    try {
      final completed = await Future.any<FFmpegSession?>([
        completion.future,
        hangSignal.future.then<FFmpegSession?>((_) => null),
      ]).timeout(_encoderTimeout(durationMs));
      if (completed != null) {
        return _EncoderAttempt(
          session: completed,
          ffmpegLogTail: _sanitizedLogTail(ffmpegLog.toString()),
        );
      }
      // Hung encoder: fall through to the cancel + timedOut path below so
      // export() retries with the fallback encoder immediately.
      throw TimeoutException('encoder_hang');
    } on TimeoutException {
      _logDiagnostic('encoding_timeout', {
        'operation_id': _activeOperationId,
        'encoder': encoder,
        'reason': hangDetected ? 'hang_no_progress' : 'overall_timeout',
        'last_frame': lastFrame,
        'last_media_time_ms': lastMediaTimeMs,
        'last_speed': lastSpeed,
        'timeout_ms': _encoderTimeout(durationMs).inMilliseconds,
      });
      final sessionId = _activeSessionId;
      if (sessionId != null) {
        try {
          await FFmpegKit.cancel(sessionId);
        } catch (e, stack) {
          AppLogger.logFailure(
            'QuranVideo',
            'export_timeout_encoder_cancel_failed',
            e,
            stack,
            {'session_id': sessionId},
          );
        }
      }
      try {
        final stoppedSession = await completion.future.timeout(
          const Duration(seconds: 12),
        );
        return _EncoderAttempt(
          session: stoppedSession,
          timedOut: true,
          ffmpegLogTail: _sanitizedLogTail(ffmpegLog.toString()),
        );
      } on TimeoutException {
        if (_cancelRequested) {
          throw const QuranVideoExportException('تم إلغاء إنشاء الفيديو.');
        }
        // FFmpegKit may fail to deliver its completion callback after cancel.
        // Treat the session as timed out so export() can try the software
        // encoder instead of aborting before the configured fallback.
        return _EncoderAttempt(
          session: session,
          timedOut: true,
          ffmpegLogTail: _sanitizedLogTail(ffmpegLog.toString()),
        );
      }
    } finally {
      watchdog.cancel();
      _activeSessionId = null;
    }
  }

  /// Last ~2 KB of FFmpeg output with URLs and local paths removed and
  /// whitespace collapsed, safe for the single-line diagnostic log.
  String _sanitizedLogTail(String raw) {
    var text = raw
        .replaceAll(RegExp(r'https?://\S+'), '<url>')
        .replaceAll(RegExp(r'/(?:storage|data|tmp|var|home)/\S+'), '<path>')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (text.length > 2048) {
      text = text.substring(text.length - 2048);
    }
    return text;
  }

  Duration _encoderTimeout(int durationMs) {
    final playbackSeconds = durationMs > 0 ? durationMs / 1000 : 0;
    final estimatedSeconds = (playbackSeconds * 3 + 20).ceil();
    return Duration(seconds: estimatedSeconds < 45 ? 45 : estimatedSeconds);
  }

  void _validateRequest(
    int surahNumber,
    int fromVerse,
    int toVerse,
    String backgroundPath,
  ) {
    if (surahNumber < 1 || surahNumber > 114) {
      throw const QuranVideoExportException('اختر سورة صحيحة.');
    }
    final verseCount = quran.getVerseCount(surahNumber);
    if (fromVerse < 1 || toVerse < fromVerse || toVerse > verseCount) {
      throw const QuranVideoExportException(
        'راجع نطاق الآيات؛ رقم البداية والنهاية يجب أن يكونا ضمن السورة.',
      );
    }
    if (!File(backgroundPath).existsSync()) {
      throw const QuranVideoExportException(
        'لم أتمكن من الوصول إلى ملف الخلفية. اختر الصورة أو الفيديو مرة أخرى.',
      );
    }
    if (!Platform.isAndroid && !Platform.isIOS) {
      throw const QuranVideoExportException(
        'إنشاء الفيديو متاح حاليًا على أجهزة Android وiOS فقط.',
      );
    }
  }

  Future<_PreparedAudioTrack> _prepareAudioTrack({
    required ReciterAudioModel reciter,
    required int surahNumber,
    required int fromVerse,
    required int toVerse,
    required Directory workDirectory,
    required QuranVideoExportOptions options,
    required QuranVideoProgressCallback onProgress,
  }) async {
    final verseNumbers = List<int>.generate(
      toVerse - fromVerse + 1,
      (index) => fromVerse + index,
    );
    Map<String, VerseTiming> allTimings = const {};
    if (reciter.hasSegments || reciter.zipFileName != null) {
      _setDiagnosticStage('load_verse_timing');
      final timingStopwatch = Stopwatch()..start();
      _logDiagnostic('metadata_lookup_started', {
        'operation_id': _activeOperationId,
        'kind': 'verse_timing',
        'timeout_ms': const Duration(seconds: 45).inMilliseconds,
      });
      try {
        allTimings = await ReciterAudioHelper.getSegments(
          reciter,
        ).timeout(const Duration(seconds: 45));
        _logDiagnostic('metadata_lookup_finished', {
          'operation_id': _activeOperationId,
          'kind': 'verse_timing',
          'outcome': 'success',
          'elapsed_ms': timingStopwatch.elapsedMilliseconds,
        });
      } catch (error) {
        allTimings = const {};
        _logDiagnostic('metadata_lookup_failed', {
          'operation_id': _activeOperationId,
          'kind': 'verse_timing',
          'reason': error is TimeoutException
              ? 'timeout'
              : 'exception_${error.runtimeType}',
          'elapsed_ms': timingStopwatch.elapsedMilliseconds,
          'fallback': 'continue_with_available_audio',
        });
      }
      timingStopwatch.stop();
    }
    _checkCancelled();
    final verseTimings = <int, VerseTiming?>{
      for (final verse in verseNumbers)
        verse: allTimings['$surahNumber:$verse'],
    };

    if (options.displayMode != QuranVideoDisplayMode.ayahByAyah) {
      final hasWordTimings = verseNumbers.every((verse) {
        final segments = verseTimings[verse]?.segments ?? const [];
        return segments.isNotEmpty;
      });
      if (!reciter.supportsWordByWord || !hasWordTimings) {
        throw const QuranVideoExportException(
          'التظليل كلمة بكلمة غير متاح لهذا القارئ أو لهذه الآيات؛ اختر قارئًا يدعم التوقيت التفصيلي، أو اختر العرض آية بآية.',
        );
      }
    }

    final hasPerAyahAudio = verseNumbers.any(
      (verse) => (verseTimings[verse]?.audioUrl ?? '').trim().isNotEmpty,
    );
    if (hasPerAyahAudio) {
      if (!verseNumbers.every(
        (verse) => (verseTimings[verse]?.audioUrl ?? '').trim().isNotEmpty,
      )) {
        throw const QuranVideoExportException(
          'بيانات تسجيل هذا القارئ لا تحتوي روابط كاملة لكل الآيات المختارة؛ اختر نطاقًا آخر أو قارئًا آخر.',
        );
      }
      return _preparePerAyahTrack(
        reciter: reciter,
        surahNumber: surahNumber,
        verseNumbers: verseNumbers,
        verseTimings: verseTimings,
        workDirectory: workDirectory,
        onProgress: onProgress,
      );
    }

    final hasValidSurahTimings = verseNumbers.every((verse) {
      final timing = verseTimings[verse];
      return timing != null && _validVerseBounds(timing);
    });
    Map<int, SurahAudioItem> surahAudio = const {};
    if (reciter.supportsFullSurah && hasValidSurahTimings) {
      _setDiagnosticStage('load_surah_audio_metadata');
      final metadataStopwatch = Stopwatch()..start();
      _logDiagnostic('metadata_lookup_started', {
        'operation_id': _activeOperationId,
        'kind': 'surah_audio',
        'timeout_ms': const Duration(seconds: 45).inMilliseconds,
      });
      try {
        surahAudio = await ReciterAudioHelper.getSurahs(
          reciter,
        ).timeout(const Duration(seconds: 45));
        _logDiagnostic('metadata_lookup_finished', {
          'operation_id': _activeOperationId,
          'kind': 'surah_audio',
          'outcome': 'success',
          'elapsed_ms': metadataStopwatch.elapsedMilliseconds,
        });
      } catch (error) {
        surahAudio = const {};
        _logDiagnostic('metadata_lookup_failed', {
          'operation_id': _activeOperationId,
          'kind': 'surah_audio',
          'reason': error is TimeoutException
              ? 'timeout'
              : 'exception_${error.runtimeType}',
          'elapsed_ms': metadataStopwatch.elapsedMilliseconds,
          'fallback': 'check_per_ayah_audio',
        });
      }
      metadataStopwatch.stop();
    }
    final fullSurahItem = surahAudio[surahNumber];
    if (fullSurahItem != null &&
        fullSurahItem.audioUrl.trim().isNotEmpty &&
        hasValidSurahTimings) {
      final firstTiming = verseTimings[fromVerse]!;
      final lastTiming = verseTimings[toVerse]!;
      final clipStartMs = firstTiming.timestampFrom;
      final clipEndMs = lastTiming.timestampTo;
      if (clipEndMs <= clipStartMs) {
        throw const QuranVideoExportException(
          'توقيت الآيات في ملف هذا القارئ غير صالح للتصدير.',
        );
      }
      var input = await _resolveAudioInput(fullSurahItem.audioUrl, reciter);
      if (!File(input).existsSync()) {
        final downloadId = 'quran-video:${reciter.id}:$surahNumber:full-surah';
        _activeResourceDownloadId = downloadId;
        _setDiagnosticStage('download_audio_full_surah');
        final downloadStopwatch = Stopwatch()..start();
        _logDiagnostic('audio_download_started', {
          'operation_id': _activeOperationId,
          'audio_kind': 'full_surah',
        });
        try {
          final cached = await _audioCache.ensureFullSurahAudio(
            reciterId: reciter.id,
            surahNumber: surahNumber,
            url: input,
            downloadId: downloadId,
            displayName: 'تلاوة السورة $surahNumber',
            onProgress: (progress) => onProgress(
              QuranVideoExportProgress(
                fraction: 0.05 + progress * 0.29,
                message: 'جارٍ تنزيل التلاوة…',
              ),
            ),
          );
          input = cached.file.path;
          _logDiagnostic('audio_download_finished', {
            'operation_id': _activeOperationId,
            'audio_kind': 'full_surah',
            'cache_hit': cached.fromCache,
            'elapsed_ms': downloadStopwatch.elapsedMilliseconds,
          });
        } catch (error) {
          _logDiagnostic('audio_download_failed', {
            'operation_id': _activeOperationId,
            'audio_kind': 'full_surah',
            'reason': 'exception_${error.runtimeType}',
            'elapsed_ms': downloadStopwatch.elapsedMilliseconds,
          });
          rethrow;
        } finally {
          downloadStopwatch.stop();
          if (_activeResourceDownloadId == downloadId) {
            _activeResourceDownloadId = null;
          }
        }
      }
      return _PreparedAudioTrack(
        kind: QuranVideoAudioKind.fullSurah,
        input: input,
        durationMs: clipEndMs - clipStartMs,
        verses: [
          for (final verse in verseNumbers)
            _PreparedVerseAudio(
              verseNumber: verse,
              durationMs:
                  (verseTimings[verse]!.timestampTo -
                          verseTimings[verse]!.timestampFrom)
                      .clamp(1, 1 << 31)
                      .toInt(),
              timing: verseTimings[verse],
            ),
        ],
        clipStartMs: clipStartMs,
        clipEndMs: clipEndMs,
      );
    }

    if (reciter.everyAyahFolder.trim().isNotEmpty) {
      return _preparePerAyahTrack(
        reciter: reciter,
        surahNumber: surahNumber,
        verseNumbers: verseNumbers,
        verseTimings: verseTimings,
        workDirectory: workDirectory,
        onProgress: onProgress,
        useEveryAyahFallback: true,
      );
    }

    throw const QuranVideoExportException(
      'لا يوجد لهذا القارئ صوت آيات أو توقيت مزامنة كافٍ لإنشاء الفيديو. اختر قارئًا آخر من قائمة القراء.',
    );
  }

  Future<_PreparedAudioTrack> _preparePerAyahTrack({
    required ReciterAudioModel reciter,
    required int surahNumber,
    required List<int> verseNumbers,
    required Map<int, VerseTiming?> verseTimings,
    required Directory workDirectory,
    required QuranVideoProgressCallback onProgress,
    bool useEveryAyahFallback = false,
  }) async {
    final audioDirectory = Directory(p.join(workDirectory.path, 'audio'));
    await audioDirectory.create(recursive: true);
    final clips = <_PreparedVerseAudio>[];
    final clipPaths = <String>[];
    var durationOffsetMs = 0;

    _setDiagnosticStage('prepare_per_ayah_audio');
    for (var index = 0; index < verseNumbers.length; index++) {
      _checkCancelled();
      final verseNumber = verseNumbers[index];
      final timing = verseTimings[verseNumber];
      final source = useEveryAyahFallback
          ? ReciterAudioHelper.getAyahAudioUrl(
              surahNumber,
              verseNumber,
              reciter,
            )
          : timing?.audioUrl;
      if (source == null || source.trim().isEmpty) {
        throw const QuranVideoExportException(
          'تعذر العثور على تسجيل إحدى الآيات المطلوبة.',
        );
      }

      final fileName =
          'ayah_${surahNumber.toString().padLeft(3, '0')}_${verseNumber.toString().padLeft(3, '0')}.mp3';
      final workingDestination = File(p.join(audioDirectory.path, fileName));
      final safeSource = await _resolveAudioInput(source, reciter);
      final sourceUri = Uri.tryParse(source);
      final isLocal =
          sourceUri?.scheme == 'file' || File(safeSource).existsSync();
      final existingDuration = timing?.durationMs ?? 0;
      late final File destination;
      if (isLocal) {
        destination = workingDestination;
        await File(safeSource).copy(destination.path);
      } else {
        final downloadId =
            'quran-video:${reciter.id}:$surahNumber:$verseNumber';
        _activeResourceDownloadId = downloadId;
        _setDiagnosticStage('download_audio_per_ayah');
        final downloadStopwatch = Stopwatch()..start();
        _logDiagnostic('audio_download_started', {
          'operation_id': _activeOperationId,
          'audio_kind': 'per_ayah',
        });
        try {
          final cached = await _audioCache.ensureAyahAudio(
            reciterId: reciter.id,
            surahNumber: surahNumber,
            ayahNumber: verseNumber,
            url: safeSource,
            downloadId: downloadId,
            displayName: 'تلاوة الآية $verseNumber',
            onProgress: (currentFraction) {
              final overall = (index + currentFraction) / verseNumbers.length;
              onProgress(
                QuranVideoExportProgress(
                  fraction: 0.05 + overall * 0.29,
                  message:
                      'جارٍ تنزيل التلاوة (${index + 1}/${verseNumbers.length})…',
                ),
              );
            },
          );
          destination = cached.file;
          _logDiagnostic('audio_download_finished', {
            'operation_id': _activeOperationId,
            'audio_kind': 'per_ayah',
            'cache_hit': cached.fromCache,
            'elapsed_ms': downloadStopwatch.elapsedMilliseconds,
          });
        } catch (error) {
          _logDiagnostic('audio_download_failed', {
            'operation_id': _activeOperationId,
            'audio_kind': 'per_ayah',
            'reason': 'exception_${error.runtimeType}',
            'elapsed_ms': downloadStopwatch.elapsedMilliseconds,
          });
          rethrow;
        } finally {
          downloadStopwatch.stop();
          if (_activeResourceDownloadId == downloadId) {
            _activeResourceDownloadId = null;
          }
        }
      }
      _checkCancelled();

      final lastSegmentEnd = timing?.segments.isNotEmpty == true
          ? timing!.segments.last.endMs
          : 0;
      // Probe the actual file, always: timing metadata duration was
      // trusted blindly, and on device (2026-12-21) the encode's media
      // time ran to 138 s against a reported 50.2 s total — the real
      // concatenated audio was longer than the metadata claimed, so
      // the timeout (scaled to the false duration) killed a healthy
      // encode and subtitle cues would have drifted. The probed file
      // duration is the ground truth for cue offsets, the output cap
      // and the timeout.
      final probedDurationMs = await _probeDurationMs(destination.path);
      var durationMs = probedDurationMs > 0
          ? probedDurationMs
          : existingDuration;
      if (durationMs <= 0) durationMs = lastSegmentEnd;
      if (durationMs <= 0) {
        throw const QuranVideoExportException(
          'تعذر تحديد مدة أحد المقاطع الصوتية، لذلك لن أصدّر فيديو غير متزامن.',
        );
      }
      durationMs = durationMs < lastSegmentEnd ? lastSegmentEnd : durationMs;

      clips.add(
        _PreparedVerseAudio(
          verseNumber: verseNumber,
          durationMs: durationMs,
          timing: timing,
        ),
      );
      clipPaths.add(destination.path);
      durationOffsetMs += durationMs;
    }

    final manifest = File(p.join(workDirectory.path, 'audio.ffconcat'));
    final manifestText = StringBuffer('ffconcat version 1.0\n');
    for (final clipPath in clipPaths) {
      manifestText.writeln('file ${_escapeConcatPath(clipPath)}');
    }
    await manifest.writeAsString(
      manifestText.toString(),
      encoding: utf8,
      flush: true,
    );

    return _PreparedAudioTrack(
      kind: QuranVideoAudioKind.concatenatedVerses,
      input: manifest.path,
      durationMs: durationOffsetMs,
      verses: clips,
    );
  }

  List<QuranVideoSubtitleCue> _buildSubtitleCues({
    required _PreparedAudioTrack track,
    required int surahNumber,
    required QuranVideoDisplayMode displayMode,
  }) {
    final cues = <QuranVideoSubtitleCue>[];
    var cumulativeOffsetMs = 0;
    for (final verseAudio in track.verses) {
      final verseNumber = verseAudio.verseNumber;
      final timing = verseAudio.timing;
      final text = quran.getVerse(surahNumber, verseNumber);
      final words = text
          .split(RegExp(r'\s+'))
          .where((word) => word.isNotEmpty)
          .toList();
      if (words.isEmpty) {
        if (track.kind == QuranVideoAudioKind.concatenatedVerses) {
          cumulativeOffsetMs += verseAudio.durationMs;
        }
        continue;
      }

      if (displayMode == QuranVideoDisplayMode.ayahByAyah ||
          timing?.segments.isNotEmpty != true) {
        final startMs = track.kind == QuranVideoAudioKind.fullSurah
            ? timing!.timestampFrom - track.clipStartMs
            : cumulativeOffsetMs;
        final endMs = track.kind == QuranVideoAudioKind.fullSurah
            ? timing!.timestampTo - track.clipStartMs
            : cumulativeOffsetMs + verseAudio.durationMs;
        if (endMs > startMs) {
          cues.add(
            QuranVideoSubtitleCue(startMs: startMs, endMs: endMs, words: words),
          );
        }
      } else {
        final segments = timing!.segments;
        final segmentClockIsSurah =
            track.kind == QuranVideoAudioKind.fullSurah &&
            timing.timestampFrom > 0 &&
            segments.first.startMs >= timing.timestampFrom &&
            segments.last.endMs <= timing.timestampTo;
        final wordIndexOffset = segments.first.wordIndex == 0 ? 1 : 0;
        final wordIntervals = <int, List<int>>{};
        for (final segment in segments) {
          final wordIndex = segment.wordIndex + wordIndexOffset;
          if (wordIndex < 1 || wordIndex > words.length) continue;
          final localStart = track.kind == QuranVideoAudioKind.fullSurah
              ? (segmentClockIsSurah
                        ? segment.startMs
                        : timing.timestampFrom + segment.startMs) -
                    track.clipStartMs
              : segment.startMs;
          final localEnd = track.kind == QuranVideoAudioKind.fullSurah
              ? (segmentClockIsSurah
                        ? segment.endMs
                        : timing.timestampFrom + segment.endMs) -
                    track.clipStartMs
              : segment.endMs;
          final startMs = track.kind == QuranVideoAudioKind.fullSurah
              ? localStart
              : cumulativeOffsetMs + localStart;
          final endMs = track.kind == QuranVideoAudioKind.fullSurah
              ? localEnd
              : cumulativeOffsetMs + localEnd;
          if (endMs <= startMs) continue;
          final interval = wordIntervals.putIfAbsent(
            wordIndex,
            () => [startMs, endMs],
          );
          if (startMs < interval[0]) interval[0] = startMs;
          if (endMs > interval[1]) interval[1] = endMs;
        }
        final orderedWordIntervals = wordIntervals.entries.toList()
          ..sort((first, second) => first.value[0].compareTo(second.value[0]));
        for (final entry in orderedWordIntervals) {
          cues.add(
            QuranVideoSubtitleCue(
              startMs: entry.value[0],
              endMs: entry.value[1],
              words: words,
              highlightedWordIndex: entry.key,
            ),
          );
        }
      }

      if (track.kind == QuranVideoAudioKind.concatenatedVerses) {
        cumulativeOffsetMs += verseAudio.durationMs;
      }
    }
    return cues;
  }

  Future<String> _resolveAudioInput(
    String source,
    ReciterAudioModel reciter,
  ) async {
    final uri = Uri.tryParse(source.trim());
    if (uri != null && uri.scheme == 'https' && uri.host.isNotEmpty) {
      if (reciter.localOnly || uri.userInfo.isNotEmpty) {
        throw const QuranVideoExportException('رابط الصوت غير صالح.');
      }
      return uri.toString();
    }
    if (uri != null && uri.scheme == 'file') {
      if (!reciter.localOnly ||
          !await FeatureResourceRepository.configured.containsFileUri(uri)) {
        throw const QuranVideoExportException(
          'ملف الصوت المحلي ليس ضمن مصادر التطبيق الموثوقة.',
        );
      }
      final localPath = uri.toFilePath();
      if (!await File(localPath).exists()) {
        throw const QuranVideoExportException('ملف الصوت المحلي غير متاح.');
      }
      return localPath;
    }
    if (reciter.localOnly) {
      final localFile = File(source);
      if (await localFile.exists() &&
          await FeatureResourceRepository.configured.containsFileUri(
            localFile.absolute.uri,
          )) {
        return localFile.path;
      }
    }
    throw const QuranVideoExportException(
      'رابط تسجيل القارئ غير مدعوم أو غير آمن.',
    );
  }

  Future<int> _probeDurationMs(String path) async {
    try {
      final session = await FFprobeKit.getMediaInformation(path);
      final info = session.getMediaInformation();
      final duration = double.tryParse(info?.getDuration() ?? '');
      if (duration == null || !duration.isFinite || duration <= 0) {
        _logDiagnostic('audio_duration_probe_skipped', {
          'reason': 'duration_unavailable',
        });
        return 0;
      }
      return (duration * 1000).round();
    } catch (e, stack) {
      AppLogger.logFailure(
        'QuranVideo',
        'audio_duration_probe_failed',
        e,
        stack,
      );
      return 0;
    }
  }

  String _videoEncoderForCurrentPlatform() {
    if (Platform.isIOS) return 'h264_videotoolbox';
    if (Platform.isAndroid) return 'h264_mediacodec';
    throw const QuranVideoExportException(
      'إنشاء الفيديو متاح حاليًا على أجهزة Android وiOS فقط.',
    );
  }

  bool _validVerseBounds(VerseTiming timing) =>
      timing.timestampFrom >= 0 && timing.timestampTo > timing.timestampFrom;

  String _escapeConcatPath(String value) => value
      .replaceAll('\\', r'\\')
      .replaceAll(' ', r'\ ')
      .replaceAll("'", r"\'")
      .replaceAll('\n', '')
      .replaceAll('\r', '');

  void _checkCancelled() {
    if (_cancelRequested) {
      throw const QuranVideoExportException('تم إلغاء إنشاء الفيديو.');
    }
  }
}
