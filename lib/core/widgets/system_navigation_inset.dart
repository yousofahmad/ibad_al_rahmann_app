import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Single owner of [SystemChrome.setEnabledSystemUIMode] so the root
/// inset wrapper knows when a Mushaf reader is immersive.
///
/// `viewPadding.bottom` survives immersive mode even though the system
/// bars are hidden. Reserving it there would shrink the Mushaf page and
/// leave a scaffold-coloured strip under the paper, breaking full-bleed
/// reading. Every mode change therefore goes through [setMode]; the
/// wrapper reserves the navigation inset only while bars are shown.
class SystemUiModeGate {
  SystemUiModeGate._();

  static final ValueNotifier<bool> immersive = ValueNotifier<bool>(false);

  static Future<void> setMode(SystemUiMode mode) {
    immersive.value =
        mode == SystemUiMode.immersive || mode == SystemUiMode.immersiveSticky;
    return SystemChrome.setEnabledSystemUIMode(mode);
  }
}

/// Keeps every route above Android's system navigation area.
///
/// Edge-to-edge reports the three-button bar in [MediaQueryData.viewPadding]
/// while [MediaQueryData.padding] can be zero, so a plain [SafeArea] does
/// not reserve it and controls at the bottom sit under the system buttons.
/// The keyboard replaces that area, therefore its inset is subtracted to
/// avoid lifting the app twice. The consumed bottom inset is removed from
/// the child [MediaQuery] so bottom bars, sheets and toasts do not add it
/// again; gesture navigation keeps only its smaller reported inset.
/// While a Mushaf reader is immersive the bars are hidden and no inset
/// is reserved, preserving full-bleed paper.
class SystemNavigationInset extends StatelessWidget {
  const SystemNavigationInset({super.key, required this.child});

  final Widget child;

  static double bottomInset(MediaQueryData mediaQuery) =>
      math.max(0, mediaQuery.viewPadding.bottom - mediaQuery.viewInsets.bottom);

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: SystemUiModeGate.immersive,
      builder: (context, immersive, _) {
        final mediaQuery = MediaQuery.of(context);
        final inset = immersive ? 0.0 : bottomInset(mediaQuery);
        if (inset == 0) return child;

        return ColoredBox(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: Padding(
            padding: EdgeInsets.only(bottom: inset),
            child: MediaQuery(
              data: mediaQuery.copyWith(
                padding: mediaQuery.padding.copyWith(bottom: 0),
                viewPadding: mediaQuery.viewPadding.copyWith(bottom: 0),
              ),
              child: child,
            ),
          ),
        );
      },
    );
  }
}
