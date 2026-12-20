import 'package:flutter/material.dart';

/// Natural Mushaf page-turn physics (Yousef 2026-12-21).
///
/// Slow drag: the page only turns once the drag passes the MIDDLE of
/// the page (release velocity below [fastFlingVelocity] rounds to the
/// nearest page, so <50% falls back and >50% completes).
/// Fast fling: a quick swipe from the edge turns the page even from a
/// short distance. The previous minFlingVelocity of 20 turned pages
/// on almost any release movement, which felt unnatural.
class EasyPageScrollPhysics extends PageScrollPhysics {
  const EasyPageScrollPhysics({super.parent});

  /// Release speed (logical px/s) at or above which a swipe counts as
  /// a fast edge fling and turns the page regardless of distance.
  static const double fastFlingVelocity = 700.0;

  @override
  EasyPageScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return EasyPageScrollPhysics(parent: buildParent(ancestor));
  }

  /// Low enough that the snap simulation always runs on release; the
  /// middle/fast decision is made by [toleranceFor], not here.
  @override
  double get minFlingVelocity => 50.0;

  /// PageScrollPhysics adds/subtracts half a page only when the
  /// release velocity exceeds tolerance.velocity, then rounds — so a
  /// 700px/s tolerance is exactly "slow = middle threshold,
  /// fast = turn from the edge".
  @override
  Tolerance toleranceFor(ScrollMetrics position) {
    return const Tolerance(distance: 0.5, velocity: fastFlingVelocity);
  }
}
