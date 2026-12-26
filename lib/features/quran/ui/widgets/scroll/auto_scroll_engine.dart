import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/scheduler.dart';

/// Unified auto-scroll engine for every Mushaf reader (full Mushaf,
/// wird/Kahf in both hosts, tablet). One ticker, one speed meaning:
/// seconds per page, so the pace is identical on any screen size or
/// orientation. Speed range: a page every 3s (fastest) to every 90s
/// (slowest, calm reading).
abstract final class AutoScrollSpeed {
  static const double minSecondsPerPage = 3;
  static const double maxSecondsPerPage = 90;
  static const double defaultSecondsPerPage = 45;

  static double clampSeconds(double seconds) =>
      seconds.clamp(minSecondsPerPage, maxSecondsPerPage);

  /// Logarithmic slider position 0..1 (0 = slowest 90s/page,
  /// 1 = fastest 3s/page) so the slow end stays precise.
  static double sliderForSeconds(double seconds) {
    final s = clampSeconds(seconds);
    return (math.log(maxSecondsPerPage) - math.log(s)) /
        (math.log(maxSecondsPerPage) - math.log(minSecondsPerPage));
  }

  static double secondsForSlider(double position) {
    final p = position.clamp(0.0, 1.0);
    final logSeconds =
        math.log(maxSecondsPerPage) -
        p * (math.log(maxSecondsPerPage) - math.log(minSecondsPerPage));
    return clampSeconds(math.exp(logSeconds));
  }

  /// One step slower/faster (×1.25), clamped to the range.
  static double stepped(double seconds, {required bool faster}) =>
      clampSeconds(faster ? seconds / 1.25 : seconds * 1.25);
}

/// Page extent in the auto-scroll list: portrait the page fills the
/// full available height; landscape it fills the full (cutout-safe)
/// width and its height follows the page ratio, so no text is shrunk
/// by a short landscape viewport.
double autoScrollPageExtent(Size viewport) {
  if (viewport.width > viewport.height) return viewport.width * 1.85;
  return viewport.height;
}

class AutoScrollEngine {
  AutoScrollEngine({
    required TickerProvider vsync,
    required this.onPageIndexChanged,
    required this.onFinished,
    required this.onManualPause,
    required this.isAudioPlaying,
  }) {
    _ticker = vsync.createTicker(_onTick);
  }

  final void Function(int relativeIndex) onPageIndexChanged;
  final VoidCallback onFinished;

  /// A manual drag pauses auto-scroll; the host reflects that in state
  /// and shows the control bar. Resuming continues from the exact
  /// offset the finger left.
  final VoidCallback onManualPause;

  /// While verse audio is playing the scroll holds still and resumes
  /// by itself when the audio ends (proposal 11 default).
  final bool Function() isAudioPlaying;

  final ScrollController controller = ScrollController();
  final ValueNotifier<double> progress = ValueNotifier(0);
  final ValueNotifier<int> pageIndex = ValueNotifier(0);

  late final Ticker _ticker;
  double _lastElapsedMillis = 0;
  double _extent = 0;
  int _itemCount = 0;
  bool _running = false;
  bool _paused = false;
  bool _finished = false;
  double secondsPerPage = AutoScrollSpeed.defaultSecondsPerPage;

  bool get isFinished => _finished;
  double get extent => _extent;

  /// Exact position inside the current page, 0..1, so stopping and
  /// restarting resumes mid-page instead of snapping to its top.
  double get pageFraction {
    if (!controller.hasClients || _extent <= 0) return 0;
    return (controller.offset / _extent) % 1.0;
  }

  void configure({required double extent, required int itemCount}) {
    if (extent > 0 && _extent > 0 && extent != _extent) {
      // Orientation/resize: keep the exact reading position.
      final pagesFloat = controller.hasClients
          ? controller.offset / _extent
          : pageIndex.value.toDouble();
      _extent = extent;
      _itemCount = itemCount;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (controller.hasClients) {
          controller.jumpTo(
            (pagesFloat * _extent).clamp(
              0.0,
              controller.position.maxScrollExtent,
            ),
          );
          _syncProgress();
        }
      });
      return;
    }
    _extent = extent;
    _itemCount = itemCount;
  }

  void startAt(int index, {double fraction = 0}) {
    _running = true;
    _paused = false;
    _finished = false;
    _lastElapsedMillis = 0;
    pageIndex.value = index.clamp(0, math.max(0, _itemCount - 1));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (controller.hasClients && _extent > 0) {
        controller.jumpTo(
          ((index + fraction.clamp(0.0, 0.999)) * _extent).clamp(
            0.0,
            controller.position.maxScrollExtent,
          ),
        );
        _syncProgress();
      }
      if (_running && !_paused && !_ticker.isTicking) _ticker.start();
    });
  }

  void setPaused(bool paused) {
    _paused = paused;
    _lastElapsedMillis = 0;
    if (paused) {
      if (_ticker.isTicking) _ticker.stop();
    } else if (_running && !_finished && !_ticker.isTicking) {
      _ticker.start();
    }
  }

  void stop() {
    _running = false;
    _paused = false;
    _finished = false;
    if (_ticker.isTicking) _ticker.stop();
  }

  void restart() => startAt(0);

  /// Wrap the list: a user drag pauses (never fights the ticker).
  Widget wrap(Widget child) {
    return NotificationListener<UserScrollNotification>(
      onNotification: (notification) {
        if (_running &&
            !_paused &&
            notification.direction != ScrollDirection.idle) {
          setPaused(true);
          onManualPause();
        }
        return false;
      },
      child: child,
    );
  }

  void _syncProgress() {
    if (!controller.hasClients || _extent <= 0) return;
    final max = controller.position.maxScrollExtent;
    progress.value = max <= 0 ? 1 : (controller.offset / max).clamp(0.0, 1.0);
    final index = math.min(
      math.max(0, (controller.offset / _extent).floor()),
      math.max(0, _itemCount - 1),
    );
    if (index != pageIndex.value) {
      pageIndex.value = index;
      onPageIndexChanged(index);
    }
  }

  void _onTick(Duration elapsed) {
    if (!_running || _paused || _finished || !controller.hasClients) return;
    final currentMillis = elapsed.inMicroseconds / 1000.0;
    if (isAudioPlaying()) {
      _lastElapsedMillis = currentMillis;
      return;
    }
    var deltaMillis = currentMillis - _lastElapsedMillis;
    if (_lastElapsedMillis == 0 || deltaMillis > 100) deltaMillis = 16.6;
    _lastElapsedMillis = currentMillis;
    if (_extent <= 0) return;

    final move =
        _extent /
        AutoScrollSpeed.clampSeconds(secondsPerPage) *
        (deltaMillis / 1000.0);
    final max = controller.position.maxScrollExtent;
    final next = controller.offset + move;
    if (next >= max) {
      controller.jumpTo(max);
      _syncProgress();
      _finished = true;
      _paused = true;
      if (_ticker.isTicking) _ticker.stop();
      onFinished();
      return;
    }
    controller.jumpTo(next);
    _syncProgress();
  }

  void dispose() {
    _ticker.dispose();
    controller.dispose();
    progress.dispose();
    pageIndex.dispose();
  }
}
