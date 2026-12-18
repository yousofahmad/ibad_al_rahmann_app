import 'package:flutter/material.dart';

import 'mushaf_bars.dart';

/// Tablet min-layout bottom section. Geometry lives in
/// [MinBottomBarParams.tablet] (exact pre-unification values); the
/// shared implementation is [MinQuranBottomSection].
class TabletMinQuranBottomSection extends StatelessWidget {
  const TabletMinQuranBottomSection({super.key});

  @override
  Widget build(BuildContext context) {
    return const MinQuranBottomSection(params: MinBottomBarParams.tablet);
  }
}
