import 'package:background_downloader/background_downloader.dart';

import '../../services/app_logger.dart';

/// Coordinates the package-wide downloader startup so independently-owned
/// download groups do not start competing native schedulers.
class BackgroundDownloadRuntime {
  BackgroundDownloadRuntime._();

  static Future<void>? _startFuture;

  static Future<void> ensureStarted() {
    final current = _startFuture;
    if (current != null) return current;

    AppLogger.logEvent('Download', 'download_runtime_start_requested', {
      'rescheduleKilledTasks': true,
      'trackTasks': true,
    });
    final future = FileDownloader()
        .start(
          doTrackTasks: true,
          markDownloadedComplete: true,
          doRescheduleKilledTasks: true,
          autoCleanDatabase: false,
        )
        .then((_) {
          AppLogger.logEvent('Download', 'download_runtime_started', {
            'rescheduleKilledTasks': true,
          });
        })
        .catchError((Object error, StackTrace stackTrace) {
          _startFuture = null;
          AppLogger.logFailure(
            'Download',
            'download_runtime_start_failed',
            error,
            stackTrace,
          );
          Error.throwWithStackTrace(error, stackTrace);
        });
    _startFuture = future;
    return future;
  }
}
