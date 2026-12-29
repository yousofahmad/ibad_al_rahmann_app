import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/widgets/timing_save_toast.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';

/// Page-level timing-edit session: while the page is open, timing
/// edits only mark the session dirty (no rebuild, no lag behind the
/// taps); on leaving the page, one background rebuild runs and the
/// root overlay shows that the choices are being saved.
mixin TimingEditSessionMixin<T extends StatefulWidget> on State<T> {
  OverlayState? _rootOverlay;
  bool _reduceMotion = false;
  double _bottomInset = 0;

  @override
  void initState() {
    super.initState();
    PrayerService().beginTimingEditSession();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Captured while the page is alive: dispose() has no usable
    // context for the root overlay that must outlive the page.
    _rootOverlay = Overlay.maybeOf(context, rootOverlay: true);
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _bottomInset = MediaQuery.viewPaddingOf(context).bottom;
  }

  @override
  void dispose() {
    final reasons = PrayerService().finishTimingEditSession();
    final overlay = _rootOverlay;
    if (reasons != null && overlay != null) {
      TimingSaveToast.runOnOverlay(
        overlay,
        () => PrayerService().saveTimingEditsNow(reasons: reasons),
        reduceMotion: _reduceMotion,
        bottomInset: _bottomInset,
      );
    } else if (reasons != null) {
      // No overlay to report on (app tearing down): still rebuild so
      // the next occurrence uses the new timing.
      PrayerService().saveTimingEditsNow(reasons: reasons);
    }
    super.dispose();
  }
}
