import '../../../../../core/helpers/extensions/int_extensions.dart';
import 'auto_scroll_engine.dart';

/// Arabic time estimate for the auto-scroll speed, e.g.
/// «≈ صفحة كل ٤٥ ثانية». Speed is seconds-per-page everywhere, so
/// the estimate is the value itself — no page-height derivation.
String formatAutoScrollEstimate({required double secondsPerPage}) {
  final total = AutoScrollSpeed.clampSeconds(secondsPerPage).round();
  if (total < 60) return '≈ صفحة كل ${total.toArabicNums} ثانية';
  final minutes = total ~/ 60;
  final remainder = total % 60;
  if (remainder == 0) {
    return minutes == 1
        ? '≈ صفحة كل دقيقة'
        : '≈ صفحة كل ${minutes.toArabicNums} دقائق';
  }
  return '≈ صفحة كل دقيقة و${remainder.toArabicNums} ثانية';
}
