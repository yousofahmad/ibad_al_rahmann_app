import 'dart:math' as math;
import '../../core/theme/app_tokens.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Polished press feedback (Yousef 2026-12-18: «عايز نعمل انيميشن
/// للزراير يبقي انيميشن حلو بدل الانيميشن المنقط ده») — replaces
/// the default dotted Material ripple everywhere:
///
/// * [PressAnimation] wraps the shared button/card widgets: the
///   surface scales to ~0.95 under the finger and springs back with
///   a slight overshoot, a metallic sheen band sweeps across, and a
///   soft coloured glow pulses. No layout shift (transform only),
///   touch targets unchanged.
/// * [SheenSplashFactory] is the theme splash factory, so every
///   other Material surface (chips, FAB, icon buttons, list tiles,
///   plain InkWells) gets the same sheen sweep instead of the
///   dotted ripple.
///
/// Both honour reduce-motion (`MediaQuery.disableAnimations`): no
/// scale, no sweep, feedback is instant. See AI_RULES Rule 47.
class PressAnimation extends StatefulWidget {
  const PressAnimation({
    super.key,
    required this.child,
    this.enabled = true,
    this.borderRadius,
    this.glowColor,
    this.sheenColor = AppTokens.white,
    this.pressedScale = 0.95,
    this.haptic = true,
    this.sheenEnabled = true,
  });

  final Widget child;
  final bool enabled;

  /// Corner radius used to clip the sheen and shape the glow.
  final BorderRadius? borderRadius;

  /// Glow colour while pressed; null disables the glow pulse.
  final Color? glowColor;

  /// Colour of the sweeping sheen band.
  final Color sheenColor;

  /// Scale at full press depth.
  final double pressedScale;

  /// Light haptic tick on press-down (buttons yes, big cards no).
  final bool haptic;

  /// Sweeping sheen band on press. Secondary buttons opt out
  /// (Yousef 2026-12-19: «الزراير الثانوية بلاش لمعة بس يبقي في
  /// اضاءة من جوه... وتأثير بينور لما تتداس») — they light up
  /// from inside instead of a band sweeping across.
  final bool sheenEnabled;

  @override
  State<PressAnimation> createState() => _PressAnimationState();
}

class _PressAnimationState extends State<PressAnimation>
    with TickerProviderStateMixin {
  late final AnimationController _depth = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 90),
    reverseDuration: const Duration(milliseconds: 380),
  );
  late final AnimationController _sheen = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
  );

  bool get _reduceMotion => MediaQuery.disableAnimationsOf(context);

  void _down(PointerDownEvent event) {
    if (!widget.enabled || _reduceMotion) return;
    if (widget.haptic) HapticFeedback.lightImpact();
    _depth.animateTo(1, curve: Curves.easeOut);
    if (widget.sheenEnabled) _sheen.forward(from: 0);
  }

  void _up(PointerEvent event) {
    if (_depth.value == 0 && !_depth.isAnimating) return;
    // easeOutBack overshoots past 0, so the scale springs a touch
    // above 1 before settling — the «nice» part of the animation.
    _depth.animateTo(0, curve: Curves.easeOutBack);
  }

  @override
  void dispose() {
    _depth.dispose();
    _sheen.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final radius = widget.borderRadius ?? BorderRadius.circular(16);
    return Listener(
      onPointerDown: _down,
      onPointerUp: _up,
      onPointerCancel: _up,
      child: AnimatedBuilder(
        animation: Listenable.merge([_depth, _sheen]),
        builder: (context, child) {
          final depth = _depth.value.clamp(-0.45, 1.0);
          final scale = 1 - (1 - widget.pressedScale) * depth;
          final glow = widget.glowColor;
          final sheenT = Curves.easeInOut.transform(_sheen.value);
          return DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: glow == null || depth <= 0
                  ? null
                  : [
                      BoxShadow(
                        color: glow.withValues(alpha: 0.65 * depth),
                        blurRadius: 12 + 20 * depth,
                        spreadRadius: 2.5 * depth,
                      ),
                    ],
            ),
            child: Transform.scale(
              scale: scale,
              child: Stack(
                fit: StackFit.passthrough,
                children: [
                  child ?? widget.child,
                  if (_sheen.isAnimating || _sheen.value > 0)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: ClipRRect(
                          borderRadius: radius,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment(-1.6 + 3.2 * sheenT, -0.6),
                                end: Alignment(-0.6 + 3.2 * sheenT, 0.6),
                                colors: [
                                  widget.sheenColor.withValues(alpha: 0),
                                  widget.sheenColor.withValues(
                                    alpha: 0.55 * math.sin(math.pi * sheenT),
                                  ),
                                  widget.sheenColor.withValues(alpha: 0),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
        child: widget.child,
      ),
    );
  }
}

/// Theme splash factory: a diagonal sheen sweep + soft wash instead
/// of the dotted ripple, for every Material surface that is not one
/// of the shared press-animated widgets (chips, FAB, icon buttons,
/// list tiles, plain InkWells — including Mushaf surfaces, where the
/// ink colour already comes from the family theme).
class SheenSplashFactory extends InteractiveInkFeatureFactory {
  const SheenSplashFactory();

  @override
  InteractiveInkFeature create({
    required MaterialInkController controller,
    required RenderBox referenceBox,
    required Offset position,
    required Color color,
    required TextDirection textDirection,
    bool containedInkWell = false,
    RectCallback? rectCallback,
    BorderRadius? borderRadius,
    ShapeBorder? customBorder,
    double? radius,
    VoidCallback? onRemoved,
  }) {
    return _SheenInk(
      controller: controller,
      referenceBox: referenceBox,
      color: color,
      containedInkWell: containedInkWell,
      rectCallback: rectCallback,
      borderRadius: borderRadius,
      customBorder: customBorder,
      onRemoved: onRemoved,
    );
  }
}

class _SheenInk extends InteractiveInkFeature {
  _SheenInk({
    required super.controller,
    required super.referenceBox,
    required super.color,
    required this.containedInkWell,
    required this.rectCallback,
    required this.borderRadius,
    required super.customBorder,
    super.onRemoved,
  }) {
    controller.addInkFeature(this);
    _controller =
        AnimationController(
            vsync: controller.vsync,
            duration: const Duration(milliseconds: 440),
          )
          ..addListener(controller.markNeedsPaint)
          ..addStatusListener((status) {
            if (status == AnimationStatus.completed) dispose();
          })
          ..forward();
  }

  final bool containedInkWell;
  final RectCallback? rectCallback;
  final BorderRadius? borderRadius;
  late final AnimationController _controller;
  bool _confirmed = false;
  bool _disposed = false;

  @override
  void confirm() {
    _confirmed = true;
    if (_controller.value < 0.55) {
      _controller.animateTo(0.55, duration: const Duration(milliseconds: 60));
    }
  }

  @override
  void cancel() {
    _controller.animateTo(1, duration: const Duration(milliseconds: 160));
  }

  @override
  void dispose() {
    // The completion status listener also calls dispose(); a second
    // AnimationController.dispose() throws, so guard it.
    if (_disposed) return;
    _disposed = true;
    _controller.dispose();
    super.dispose();
  }

  @override
  void paintFeature(Canvas canvas, Matrix4 transform) {
    final t = Curves.easeInOut.transform(_controller.value);
    final rect = rectCallback?.call() ?? (Offset.zero & referenceBox.size);
    canvas.save();
    canvas.transform(transform.storage);
    if (customBorder != null) {
      canvas.clipPath(customBorder!.getOuterPath(rect));
    } else if (borderRadius != null) {
      canvas.clipRRect(borderRadius!.toRRect(rect));
    } else if (containedInkWell) {
      canvas.clipRect(rect);
    }
    // Soft wash that fades in fast and out slow.
    final washAlpha = 0.16 * math.sin(math.pi * math.min(t * 1.15, 1));
    canvas.drawRect(rect, Paint()..color = color.withValues(alpha: washAlpha));
    // Diagonal sheen band sweeping across.
    final bandAlpha = (_confirmed ? 0.50 : 0.40) * math.sin(math.pi * t);
    if (bandAlpha > 0.01) {
      final sweep = -0.7 + 2.4 * t;
      final gradient = LinearGradient(
        begin: Alignment(sweep - 0.55, -0.7),
        end: Alignment(sweep + 0.55, 0.7),
        colors: [
          AppTokens.white.withValues(alpha: 0),
          AppTokens.white.withValues(alpha: bandAlpha),
          AppTokens.white.withValues(alpha: 0),
        ],
      );
      canvas.drawRect(rect, Paint()..shader = gradient.createShader(rect));
    }
    canvas.restore();
  }
}
