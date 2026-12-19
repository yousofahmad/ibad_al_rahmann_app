import 'dart:math';
import 'package:flutter/material.dart';

/// Home countdown ring in metallic gold (Yousef 2026-12-19): the
/// progress arc carries the Laz2a metallic gradient as a sweep
/// shader instead of the old flat tan, with a warm-black track and
/// bright-gold hairline borders.
class PrayerRingWidget extends StatelessWidget {
  final double percent;
  final Color color;

  const PrayerRingWidget({
    super.key,
    required this.percent,
    required this.color,
  });

  /// Metallic stops (same family as MetallicGold.stops).
  static const List<Color> metallicStops = [
    Color(0xFFBF953F),
    Color(0xFFFCF6BA),
    Color(0xFFB38728),
    Color(0xFFFBF5B7),
    Color(0xFFAA771C),
    Color(0xFFBF953F),
  ];

  @override
  Widget build(BuildContext context) {
    return Center(
      child: AspectRatio(
        aspectRatio: 1.0,
        child: SizedBox.expand(
          child: CustomPaint(
            painter: RingPainter(percent: percent, color: color),
          ),
        ),
      ),
    );
  }
}

class RingPainter extends CustomPainter {
  final double percent;
  final Color color;

  RingPainter({required this.percent, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width / 2) - 8;
    final rect = Rect.fromCircle(center: center, radius: radius);

    // Warm-black track so the metallic arc separates from the page.
    final bgPaint = Paint()
      ..color = const Color(0xFF171006)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10;
    canvas.drawCircle(center, radius, bgPaint);

    // Bright-gold hairline borders.
    final borderPaint = Paint()
      ..color = const Color(0xFFE9CE85).withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    canvas.drawCircle(center, radius + 5, borderPaint);
    canvas.drawCircle(center, radius - 5, borderPaint);

    // Soft gold glow under the arc.
    final glowPaint = Paint()
      ..color = const Color(0xFFC9A84C).withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 14
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
    canvas.drawArc(rect, -pi / 2, 2 * pi * percent, false, glowPaint);

    // Progress arc with metallic sweep gradient.
    final progressPaint = Paint()
      ..shader = const SweepGradient(
        colors: PrayerRingWidget.metallicStops,
        transform: GradientRotation(-pi / 2),
      ).createShader(rect)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 10;
    canvas.drawArc(rect, -pi / 2, 2 * pi * percent, false, progressPaint);
  }

  @override
  bool shouldRepaint(covariant RingPainter oldDelegate) {
    return oldDelegate.percent != percent || oldDelegate.color != color;
  }
}
