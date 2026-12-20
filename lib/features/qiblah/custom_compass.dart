import 'dart:math';

import 'package:flutter/material.dart';

/// Qibla compass dial in the app's metallic-gold theme (Yousef
/// 2026-12-20: the white/grey dial did not belong to the new gold
/// design). Dark: warm-black face, metallic gold frame and ticks,
/// inner gold glow. Light: cream face, deeper readable gold ticks.
/// The qibla needle is the brightest metallic gold and clearly
/// longer/thicker than every tick so direction is unmistakable.
class CompassCustomPainter extends CustomPainter {
  final double angle;
  final bool dark;

  const CompassCustomPainter({required this.angle, this.dark = true});

  double get rotation => -angle * pi / 180;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(size.width / 2, size.height / 2);
    final radius = min(size.width, size.height) / 2;

    final frameRect = Rect.fromCircle(center: Offset.zero, radius: radius);
    canvas.drawCircle(
      Offset.zero,
      radius,
      Paint()
        ..shader = const LinearGradient(
          colors: [
            Color(0xFFFCF6BA),
            Color(0xFFBF953F),
            Color(0xFFB38728),
            Color(0xFFFBF5B7),
            Color(0xFFAA771C),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(frameRect),
    );

    final faceRadius = radius - 6;
    final faceRect = Rect.fromCircle(center: Offset.zero, radius: faceRadius);
    canvas.drawCircle(
      Offset.zero,
      faceRadius,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -0.55),
          radius: 1.05,
          colors: dark
              ? const [Color(0xFF33240E), Color(0xFF171006), Color(0xFF000000)]
              : const [Color(0xFFFFFFFF), Color(0xFFFFF6E3)],
          stops: dark ? const [0, 0.55, 1] : const [0, 1],
        ).createShader(faceRect),
    );

    canvas.drawCircle(
      Offset.zero,
      radius * 0.62,
      Paint()
        ..color = dark ? const Color(0xFFC9A84C) : const Color(0xFFB38728)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    canvas.rotate(-pi / 2);

    final minorTick = Paint()
      ..color = dark ? const Color(0xFF9A7B34) : const Color(0xFFB38728)
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    for (int i = 1; i <= 16; i++) {
      if (i % 4 == 0) continue;
      final a = -(angle + 22.5 * i) * pi / 180;
      canvas.drawLine(
        Offset.fromDirection(a, radius * 0.72),
        Offset.fromDirection(a, radius * 0.86),
        minorTick,
      );
    }

    final cardinalTick = Paint()
      ..color = dark ? const Color(0xFFE9CE85) : const Color(0xFF8A6414)
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round;
    for (int i = 1; i <= 3; i++) {
      final a = -(angle + 90 * i) * pi / 180;
      canvas.drawLine(
        Offset.fromDirection(a, radius * 0.68),
        Offset.fromDirection(a, radius * 0.88),
        cardinalTick,
      );
    }

    canvas.drawLine(
      Offset.fromDirection(rotation, radius * 0.60),
      Offset.fromDirection(rotation, radius * 0.92),
      Paint()
        ..color = const Color(0x66C9A84C)
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 20
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
    canvas.drawLine(
      Offset.fromDirection(rotation, radius * 0.60),
      Offset.fromDirection(rotation, radius * 0.92),
      Paint()
        ..color = dark ? const Color(0xFFF7E2A4) : const Color(0xFF8A6414)
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 11,
    );
  }

  @override
  bool shouldRepaint(CompassCustomPainter oldDelegate) =>
      oldDelegate.angle != angle || oldDelegate.dark != dark;
}
