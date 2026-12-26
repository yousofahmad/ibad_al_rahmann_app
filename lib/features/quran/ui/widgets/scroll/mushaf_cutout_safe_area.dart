import 'package:flutter/material.dart';

/// Fixed rule for every Mushaf reader, auto-scroll or not: in
/// landscape the camera cutout sits on a short edge, so page content
/// is inset by the physical view padding on both sides and no text
/// is ever eaten by the camera. Uses [MediaQueryData.viewPadding]
/// (physical, unaffected by immersive mode hiding the bars), unlike
/// [SafeArea] whose padding can collapse while immersive.
class MushafCutoutSafeArea extends StatelessWidget {
  const MushafCutoutSafeArea({super.key, required this.child});

  final Widget child;

  /// The landscape side insets for [mediaQuery]; zero in portrait.
  static EdgeInsets insetsFor(MediaQueryData mediaQuery) {
    final size = mediaQuery.size;
    if (size.width <= size.height) return EdgeInsets.zero;
    final viewPadding = mediaQuery.viewPadding;
    return EdgeInsets.only(left: viewPadding.left, right: viewPadding.right);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(padding: insetsFor(MediaQuery.of(context)), child: child);
  }
}
