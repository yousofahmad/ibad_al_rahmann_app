import 'app_logger.dart';

/// Serializes notification rebuilds and coalesces requests received mid-run.
/// Every caller waits until the latest requested settings have been applied.
class NotificationScheduleRunner {
  Future<void>? _active;
  bool _pending = false;
  bool _pendingUserAction = false;
  Future<void> Function(bool)? _latestRebuild;

  Future<void> run(
    Future<void> Function(bool isUserAction) rebuild, {
    required bool isUserAction,
  }) {
    final coalesced = _active != null;
    _pending = true;
    _pendingUserAction = _pendingUserAction || isUserAction;
    _latestRebuild = rebuild;
    AppLogger.logEvent(
      'NotificationService',
      coalesced
          ? 'notification_rebuild_coalesced'
          : 'notification_rebuild_queued',
      {'isUserAction': isUserAction, 'pendingUserAction': _pendingUserAction},
    );
    return _active ??= _drain();
  }

  Future<void> _drain() async {
    try {
      while (_pending) {
        final userAction = _pendingUserAction;
        _pending = false;
        _pendingUserAction = false;
        final rebuild = _latestRebuild!;
        AppLogger.logEvent(
          'NotificationService',
          'notification_rebuild_started',
          {'isUserAction': userAction},
        );
        try {
          await Future<void>.sync(() => rebuild(userAction));
          AppLogger.logEvent(
            'NotificationService',
            'notification_rebuild_finished',
            {'isUserAction': userAction, 'pendingAgain': _pending},
          );
        } catch (e, stack) {
          AppLogger.logFailure(
            'NotificationService',
            'notification_rebuild_failed',
            e,
            stack,
            {'isUserAction': userAction},
          );
          rethrow;
        }
      }
    } finally {
      _active = null;
    }
  }
}
