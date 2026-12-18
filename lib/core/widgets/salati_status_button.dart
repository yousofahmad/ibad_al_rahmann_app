import 'package:flutter/material.dart';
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
      Color(0xFF66BB6A),
      Color(0xFF43A047),
      Color(0xFF2E7D32),
      Color(0xFF1B5E20),
    ],
    SalatiStatus.late => const [
      Color(0xFFFF8A50),
      Color(0xFFF4511E),
      Color(0xFFD84315),
      Color(0xFFBF360C),
    ],
    SalatiStatus.missed => const [
      Color(0xFFEF5350),
      Color(0xFFE53935),
      Color(0xFFC62828),
      Color(0xFF8E0000),
    ],
  };

  Color get frame => switch (this) {
    SalatiStatus.onTime => const Color(0xFF81C784),
    SalatiStatus.late => const Color(0xFFFFAB91),
    SalatiStatus.missed => const Color(0xFFEF9A9A),
  };

  Color get glow => switch (this) {
    SalatiStatus.onTime => const Color(0x662E7D32),
    SalatiStatus.late => const Color(0x66D84315),
    SalatiStatus.missed => const Color(0x66C62828),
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
      opacity: enabled ? 1 : 0.55,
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
            color: Colors.transparent,
            child: InkWell(
              borderRadius: radius,
              splashColor: Colors.transparent,
              highlightColor: Colors.transparent,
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
                            Colors.transparent,
                            Colors.white.withValues(alpha: 0.55),
                            Colors.transparent,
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
                            Icon(widget.icon, size: 19, color: Colors.white),
                            const SizedBox(width: 8),
                          ],
                          Text(
                            widget.label,
                            maxLines: 1,
                            softWrap: false,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white,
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
