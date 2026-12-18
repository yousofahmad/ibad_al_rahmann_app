import 'package:flutter/material.dart';

import 'mushaf_bars.dart';

/// Phone min-layout bottom section. Geometry lives in
/// [MinBottomBarParams.mobile] (exact pre-unification values); the
/// shared implementation is [MinQuranBottomSection].
class MobileMinQuranBottomSection extends StatelessWidget {
  const MobileMinQuranBottomSection({super.key});

  @override
  Widget build(BuildContext context) {
    return const MinQuranBottomSection(params: MinBottomBarParams.mobile);
  }
}
