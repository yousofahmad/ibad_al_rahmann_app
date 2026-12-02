// Proposal #20: show the auto-scroll speed as a real time estimate
// (e.g. "≈1 page / 45 s") instead of a bare 0.5–5.0 slider.
//
// Derived from the ACTUAL elapsed-based `_onTick` in FullQuranWidget,
// WirdQuranWidget and IsolatedWirdScreen:
// `pixelsPerMs = 0.05 * speed`, i.e. `50 * speed` px per second, so
// seconds-per-page = `pageHeightPx / (50 * speed)`. Do not guess a
// formula — this is the same factor the ticker uses.

/// Seconds to scroll one page at [speed] for a page of [pageHeightPx].
/// Returns [double.infinity] for a non-positive speed or page height.
double autoScrollSecondsPerPage({
  required double speed,
  required double pageHeightPx,
}) {
  if (speed <= 0 || pageHeightPx <= 0) return double.infinity;
  return pageHeightPx / (50 * speed);
}

/// Human-readable estimate, e.g. "≈1 page / 45 s" or "≈1 page / 2 min 5 s".
/// Returns an empty string when no estimate can be computed.
String formatAutoScrollEstimate({
  required double speed,
  required double pageHeightPx,
}) {
  final seconds = autoScrollSecondsPerPage(
    speed: speed,
    pageHeightPx: pageHeightPx,
  );
  if (seconds.isInfinite) return '';
  if (seconds < 1) return '≈1 page / <1 s';
  final totalSeconds = seconds.round();
  if (totalSeconds < 60) return '≈1 page / $totalSeconds s';
  final minutes = totalSeconds ~/ 60;
  final remainder = totalSeconds % 60;
  if (remainder == 0) return '≈1 page / $minutes min';
  return '≈1 page / $minutes min $remainder s';
}
