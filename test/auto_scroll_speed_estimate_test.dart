import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/scroll/auto_scroll_speed_estimate.dart';

/// Proposal #20: the auto-scroll speed estimate is derived from the ACTUAL
/// elapsed-based _onTick rate: pixelsPerMs = 0.05 * speed, i.e. 50 * speed
/// px per second. A 390-wide phone has a ~721.5 px page (width * 1.85).
void main() {
  group('autoScrollSecondsPerPage', () {
    test('matches the _onTick rate: pageHeight / (50 * speed)', () {
      expect(
        autoScrollSecondsPerPage(speed: 1.0, pageHeightPx: 721.5),
        closeTo(14.43, 0.01),
      );
      expect(
        autoScrollSecondsPerPage(speed: 0.5, pageHeightPx: 721.5),
        closeTo(28.86, 0.01),
      );
      expect(
        autoScrollSecondsPerPage(speed: 5.0, pageHeightPx: 721.5),
        closeTo(2.89, 0.01),
      );
      expect(
        autoScrollSecondsPerPage(speed: 2.0, pageHeightPx: 1000),
        closeTo(10.0, 0.001),
      );
    });

    test('non-positive speed or page height has no estimate', () {
      expect(
        autoScrollSecondsPerPage(speed: 0, pageHeightPx: 721.5),
        double.infinity,
      );
      expect(
        autoScrollSecondsPerPage(speed: 1.0, pageHeightPx: 0),
        double.infinity,
      );
    });
  });

  group('formatAutoScrollEstimate', () {
    test('shows seconds per page, rounded', () {
      expect(
        formatAutoScrollEstimate(speed: 1.0, pageHeightPx: 721.5),
        '≈1 page / 14 s',
      );
      expect(
        formatAutoScrollEstimate(speed: 0.5, pageHeightPx: 721.5),
        '≈1 page / 29 s',
      );
      expect(
        formatAutoScrollEstimate(speed: 5.0, pageHeightPx: 721.5),
        '≈1 page / 3 s',
      );
    });

    test('shows minutes once a page takes 60 s or more', () {
      expect(
        formatAutoScrollEstimate(speed: 0.5, pageHeightPx: 3000),
        '≈1 page / 2 min',
      );
      expect(
        formatAutoScrollEstimate(speed: 0.5, pageHeightPx: 3700),
        '≈1 page / 2 min 28 s',
      );
    });

    test('returns empty when no estimate can be computed', () {
      expect(formatAutoScrollEstimate(speed: 0, pageHeightPx: 721.5), '');
      expect(formatAutoScrollEstimate(speed: 1.0, pageHeightPx: 0), '');
    });
  });
}
