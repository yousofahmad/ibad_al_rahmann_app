import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/scroll/auto_scroll_speed_estimate.dart';

/// Speed is seconds-per-page everywhere; the estimate is Arabic.
void main() {
  test('Arabic estimate from seconds per page', () {
    expect(formatAutoScrollEstimate(secondsPerPage: 3), '≈ صفحة كل ٣ ثانية');
    expect(formatAutoScrollEstimate(secondsPerPage: 45), '≈ صفحة كل ٤٥ ثانية');
    expect(formatAutoScrollEstimate(secondsPerPage: 90), '≈ صفحة كل دقيقة و٣٠ ثانية');
    expect(formatAutoScrollEstimate(secondsPerPage: 500), '≈ صفحة كل دقيقة و٣٠ ثانية');
  });
}
