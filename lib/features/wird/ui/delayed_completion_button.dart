import 'dart:async';

import 'package:flutter/material.dart';

import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';

/// «أتممت القراءة» for the wird / Surah Al-Kahf readers (Yousef
/// 2026-12-18): the button stays hidden until the reader has been
/// present in the reader for [delay] (90 seconds of continuous
/// presence — page changes do not reset it, leaving the reader
/// does), then animates in. Pressing it completes the reading via
/// [onPressed]; completion paths elsewhere are untouched.
class DelayedCompletionButton extends StatefulWidget {
  const DelayedCompletionButton({
    super.key,
    required this.onPressed,
    this.label = 'أتممت القراءة',
    this.delay = const Duration(seconds: 90),
  });

  final VoidCallback onPressed;
  final String label;

  /// Continuous presence required before the button appears.
  final Duration delay;

  @override
  State<DelayedCompletionButton> createState() =>
      _DelayedCompletionButtonState();
}

class _DelayedCompletionButtonState extends State<DelayedCompletionButton> {
  Timer? _timer;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.delay, () {
      if (mounted) setState(() => _visible = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedSwitcher(
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 450),
      switchInCurve: Curves.easeOutBack,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.8, end: 1).animate(animation),
          child: child,
        ),
      ),
      child: _visible
          ? MetallicButton.icon(
              key: const ValueKey('delayed-completion-visible'),
              onPressed: widget.onPressed,
              icon: const Icon(Icons.check_circle_rounded, size: 20),
              label: Text(
                widget.label,
                style: const TextStyle(
                  fontFamily: AppConsts.cairo,
                  fontWeight: FontWeight.bold,
                ),
              ),
            )
          : const SizedBox.shrink(key: ValueKey('delayed-completion-hidden')),
    );
  }
}
