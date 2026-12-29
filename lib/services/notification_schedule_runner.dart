import 'app_logger.dart';

/// Serializes notification rebuilds and coalesces requests received mid-run.
/// Every caller waits until the latest requested settings have been applied.
///
/// A forced timing save (user edited a notification time) must never
/// be downgraded by a later ordinary request coalesced into the same
/// pending pass: [force] is OR-merged exactly like user-action
/// priority, so the pass that finally runs still bypasses the native
/// debounce and replaces the old schedules from the next occurrence.
class NotificationScheduleRunner {
  Future<void>? _active;
  bool _pending = false;
  bool _pendingUserAction = false;
  bool _pendingForce = false;
  Future<void> Function(bool isUserAction, bool force)? _latestRebuild;

  Future<void> run(
    Future<void> Function(bool isUserAction, bool force) rebuild, {
    required bool isUserAction,
    bool force = false,
  }) {
    final coalesced = _active != null;
    _pending = true;
    _pendingUserAction = _pendingUserAction || isUserAction;
    _pendingForce = _pendingForce || force;
    _latestRebuild = rebuild;
    AppLogger.logEvent(
      'NotificationService',
      coalesced
          ? 'notification_rebuild_coalesced'
          : 'notification_rebuild_queued',
      {
        'isUserAction': isUserAction,
        'pendingUserAction': _pendingUserAction,
        'force': force,
        'pendingForce': _pendingForce,
      },
    );
    return _active ??= _drain();
  }

  Future<void> _drain() async {
    try {
      while (_pending) {
        final userAction = _pendingUserAction;
        final force = _pendingForce;
        _pending = false;
        _pendingUserAction = false;
        _pendingForce = false;
        final rebuild = _latestRebuild!;
        AppLogger.logEvent(
          'NotificationService',
          'notification_rebuild_started',
          {'isUserAction': userAction, 'force': force},
        );
        try {
          await Future<void>.sync(() => rebuild(userAction, force));
          AppLogger.logEvent(
            'NotificationService',
            'notification_rebuild_finished',
            {
              'isUserAction': userAction,
              'force': force,
              'pendingAgain': _pending,
            },
          );
        } catch (e, stack) {
          AppLogger.logFailure(
            'NotificationService',
            'notification_rebuild_failed',
            e,
            stack,
            {'isUserAction': userAction, 'force': force},
          );
          rethrow;
        }
      }
    } finally {
      _active = null;
    }
  }
}
