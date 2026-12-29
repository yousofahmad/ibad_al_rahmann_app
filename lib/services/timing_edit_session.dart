/// Coordinates notification-timing edits made on a settings page.
///
/// While a session is open, edits only mark the session dirty: no
/// notification rebuild runs behind the user's taps, so adjusting a
/// prayer offset (or pre-adhan / iqama minutes) cannot lag. Leaving
/// the page finishes the session and returns the dirty reasons once,
/// so the caller can run exactly one background rebuild and show
/// that the choices are being saved.
///
/// Sessions nest (alarms page -> prayer alarms page). Finishing any
/// nested page saves every dirty reason accumulated so far, because
/// the rebuild is a full rebuild: leaving the inner offset page must
/// not wait for the outer page to close.
class TimingEditSessionCoordinator {
  final List<Set<String>> _frames = [];

  bool get isActive => _frames.isNotEmpty;
  int get depth => _frames.length;

  bool get hasDirtyEdits => _frames.any((frame) => frame.isNotEmpty);

  Set<String> get dirtyReasons => _frames.expand((frame) => frame).toSet();

  void begin() {
    _frames.add(<String>{});
  }

  /// Marks [reason] dirty when a session is open. Returns false when
  /// no session is open, meaning the caller should schedule the
  /// rebuild itself (debounced) instead of waiting for a page exit.
  bool markDirty(String reason) {
    if (_frames.isEmpty) return false;
    _frames.last.add(reason);
    return true;
  }

  /// Closes one session frame. Returns the accumulated dirty reasons
  /// when a save is due, or null when nothing changed (or no session
  /// was open). Dirty reasons are consumed exactly once: a second
  /// finish with no new edits returns null.
  Set<String>? finish() {
    if (_frames.isEmpty) return null;
    final reasons = dirtyReasons;
    _frames.removeLast();
    if (reasons.isEmpty) return null;
    for (final frame in _frames) {
      frame.clear();
    }
    return reasons;
  }

  /// Consumes dirty reasons for an explicit save inside the page,
  /// without closing the session.
  Set<String> consumeDirty() {
    final reasons = dirtyReasons;
    for (final frame in _frames) {
      frame.clear();
    }
    return reasons;
  }
}
