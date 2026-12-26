import 'package:flutter/material.dart';
import '../../core/theme/app_tokens.dart';
import 'package:ibad_al_rahmann/core/widgets/press_animation.dart';

/// صلاتي status buttons with a polished shape (Yousef 2026-12-18:
/// «زراير صلاتي حتى اللي مش دهبي ادي الزرار الأخضر والأحمر شكل
/// حلو برضو سواء الشاشة اللي بتظهر وقت الصلاة أو من جوا
/// البرنامج»). Status colours keep their meaning — green في
/// وقتها, deep orange-red متأخراً, red فائتة — but the shape joins
/// the app family: diagonal gradient with a sheen stop, lighter
/// frame, inner top highlight, soft coloured glow, centred
/// one-line label, pressed gradient shift + deeper glow.
enum SalatiStatus { onTime, late, missed }

extension SalatiStatusStyle on SalatiStatus {
  /// Gradient stops: light → base → deep, sheen near the start.
  List<Color> get gradientStops => switch (this) {
    SalatiStatus.onTime => const [
      AppTokens.greenOnTime,
      AppTokens.cFF256B2A,
      AppTokens.greenOnTime,
      AppTokens.cFF1B5E20,
    ],
    SalatiStatus.late => const [
      AppTokens.orangeDeep,
      AppTokens.cFFA62E0A,
      AppTokens.cFF8F2708,
      AppTokens.orangeDeep,
    ],
    SalatiStatus.missed => const [
      AppTokens.redDeep,
      AppTokens.cFFB71C1C,
      AppTokens.redDeep,
      AppTokens.cFF8E0000,
    ],
  };

  Color get frame => switch (this) {
    SalatiStatus.onTime => AppTokens.cFF81C784,
    SalatiStatus.late => AppTokens.cFFFFAB91,
    SalatiStatus.missed => AppTokens.cFFEF9A9A,
  };

  Color get glow => switch (this) {
    SalatiStatus.onTime => AppTokens.c662E7D32,
    SalatiStatus.late => AppTokens.c66D84315,
    SalatiStatus.missed => AppTokens.c66C62828,
  };
}

class SalatiStatusButton extends StatefulWidget {
  const SalatiStatusButton({
    super.key,
    required this.status,
    required this.label,
    required this.onPressed,
    this.icon,
    this.height = 52,
    this.fontSize = 15,
  });

  final SalatiStatus status;
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final double height;
  final double fontSize;

  @override
  State<SalatiStatusButton> createState() => _SalatiStatusButtonState();
}

class _SalatiStatusButtonState extends State<SalatiStatusButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final radius = BorderRadius.circular(18);
    return Opacity(
      opacity: enabled ? 1 : 0.8,
      child: PressAnimation(
        enabled: enabled,
        borderRadius: radius,
        glowColor: widget.status.frame,
        child: Container(
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: LinearGradient(
              begin: _pressed ? const Alignment(-0.6, -1) : Alignment.topLeft,
              end: _pressed ? const Alignment(1, 0.6) : Alignment.bottomRight,
              colors: widget.status.gradientStops,
            ),
            border: Border.all(color: widget.status.frame, width: 1.2),
            boxShadow: [
              BoxShadow(
                color: widget.status.glow,
                blurRadius: _pressed ? 18 : 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Material(
            color: AppTokens.transparent,
            child: InkWell(
              borderRadius: radius,
              splashColor: AppTokens.transparent,
              highlightColor: AppTokens.transparent,
              onTap: widget.onPressed,
              onTapDown: enabled
                  ? (_) => setState(() => _pressed = true)
                  : null,
              onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
              onTapCancel: enabled
                  ? () => setState(() => _pressed = false)
                  : null,
              child: Stack(
                children: [
                  // Inner top highlight, like the metallic recipe.
                  Positioned(
                    top: 0,
                    left: 14,
                    right: 14,
                    child: Container(
                      height: 1,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            AppTokens.transparent,
                            AppTokens.white.withValues(alpha: 0.55),
                            AppTokens.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                  Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (widget.icon != null) ...[
                            Icon(widget.icon, size: 19, color: AppTokens.white),
                            const SizedBox(width: 8),
                          ],
                          Text(
                            widget.label,
                            maxLines: 1,
                            softWrap: false,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: AppTokens.white,
                              fontSize: widget.fontSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
