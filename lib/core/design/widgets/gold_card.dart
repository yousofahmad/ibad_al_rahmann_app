import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/design/app_tokens.dart';
import 'package:ibad_al_rahmann/core/widgets/press_animation.dart';

/// Bright metallic-gold card frame + warm inner glow (Yousef approved
/// the preview 2026-12-17, asking for the dark inner glow BRIGHTER —
/// «خليه افتح سيكا في الدارك علشان ميبقاش كئيب وكاتم»).
///
/// Replaces the old dark-brown frame (#4A3A1E) and orange-brown
/// containers (#624000) he rejected. Dark: bright frame gradient
/// #F7E2A4 → #E9CE85 → #D9B96A with complete (unclipped) corners,
/// a soft gold outer glow, and a lifted warm inner gradient
/// #2A1D0B → #171006 → #0A0703 with a stronger top-centre glow and
/// top sheen line, so the card separates from the pure-black page by
/// its inner light, not the frame alone. Page backgrounds stay pure
/// black; no grey fills anywhere. Light: frame a step deeper
/// (#E2C97E → #C9A84C → #B38728) but still bright, surface
/// #FFFFFF → #FFF6E3, warm soft shadow.
///
/// White title text on the brightest dark inner stop (#2A1D0B) is
/// 16.4:1 and the pale-gold subtitle (#F2D69D) is 11.6:1 — both far
/// above the 4.5:1 floor even under the top glow.
abstract final class GoldCardStyle {
  static const double frameWidth = 1.5;

  static const List<Color> darkFrame = [
    Color(0xFFF7E2A4),
    Color(0xFFE9CE85),
    Color(0xFFD9B96A),
  ];
  static const List<Color> lightFrame = [
    Color(0xFFE2C97E),
    Color(0xFFC9A84C),
    Color(0xFFB38728),
  ];

  /// Lifted warm inner gradient (brighter than the approved preview).
  static const List<Color> darkInner = [
    Color(0xFF2A1D0B),
    Color(0xFF171006),
    Color(0xFF0A0703),
  ];
  static const List<Color> lightInner = [Color(0xFFFFFFFF), Color(0xFFFFF6E3)];

  /// Solid fallbacks for theme roles that cannot carry a gradient.
  static const Color darkOutline = Color(0xFFD9B96A);
  static const Color lightOutline = Color(0xFFC9A84C);
  static const Color darkSurface = Color(0xFF171006);

  static LinearGradient frameGradient(bool dark) => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: dark ? darkFrame : lightFrame,
  );

  static LinearGradient innerGradient(bool dark) => LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: dark ? darkInner : lightInner,
  );
}

/// Inner illumination shared by gold cards and secondary buttons
/// (Yousef 2026-12-19): a warm top-centre radial light inside the
/// surface, like the عبادة cards — no sheen sweep. [intensity]
/// scales it; secondary buttons raise it while pressed so the
/// button lights up from inside.
class GoldInnerGlow extends StatelessWidget {
  const GoldInnerGlow({super.key, this.intensity = 1, this.borderRadius});

  final double intensity;
  final BorderRadiusGeometry? borderRadius;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final i = intensity.clamp(0.0, 2.0);
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          gradient: RadialGradient(
            center: const Alignment(0, -1.15),
            radius: 1.1,
            colors: dark
                ? [
                    const Color(0xFFE9CE85).withValues(alpha: 0.34 * i),
                    const Color(0xFFD9B96A).withValues(alpha: 0.12 * i),
                    Colors.transparent,
                  ]
                : [
                    const Color(0xFFF7E2A4).withValues(alpha: 0.45 * i),
                    Colors.transparent,
                  ],
            stops: dark ? const [0, 0.45, 1] : const [0, 1],
          ),
        ),
      ),
    );
  }
}

/// Card with a bright metallic-gold gradient frame and warm inner
/// glow. Content is clipped to the inner radius so nothing (title
/// panels included) can square off or clip the frame corners.
class GoldCard extends StatelessWidget {
  const GoldCard({
    super.key,
    required this.child,
    this.onTap,
    this.borderRadius,
    this.margin,
  });

  final Widget child;
  final VoidCallback? onTap;
  final BorderRadius? borderRadius;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final radius = borderRadius ?? AppRadii.cardRadius;
    final innerRadius = BorderRadius.only(
      topLeft: Radius.circular(
        (radius.topLeft.x - GoldCardStyle.frameWidth).clamp(0, 999),
      ),
      topRight: Radius.circular(
        (radius.topRight.x - GoldCardStyle.frameWidth).clamp(0, 999),
      ),
      bottomLeft: Radius.circular(
        (radius.bottomLeft.x - GoldCardStyle.frameWidth).clamp(0, 999),
      ),
      bottomRight: Radius.circular(
        (radius.bottomRight.x - GoldCardStyle.frameWidth).clamp(0, 999),
      ),
    );

    Widget content = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: innerRadius,
        gradient: GoldCardStyle.innerGradient(dark),
      ),
      child: Stack(
        children: [
          // Stronger top-centre gold glow: the inner light that lifts
          // the card off the pure-black page (brighter per Yousef).
          Positioned.fill(child: GoldInnerGlow(borderRadius: innerRadius)),
          // Top sheen line just inside the frame.
          Positioned(
            top: 0,
            left: 12,
            right: 12,
            child: Container(
              height: 1,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.transparent,
                    (dark ? const Color(0xFFF7E2A4) : const Color(0xFFE2C97E))
                        .withValues(alpha: dark ? 0.65 : 0.8),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          child,
        ],
      ),
    );

    if (onTap != null) {
      content = Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          child: content,
        ),
      );
    }

    final card = Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: GoldCardStyle.frameGradient(dark),
        boxShadow: dark
            ? [
                BoxShadow(
                  color: const Color(0xFFD9B96A).withValues(alpha: 0.22),
                  blurRadius: 14,
                  spreadRadius: 0.5,
                  offset: const Offset(0, 3),
                ),
              ]
            : [
                BoxShadow(
                  color: const Color(0xFFB38728).withValues(alpha: 0.20),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      padding: const EdgeInsets.all(GoldCardStyle.frameWidth),
      child: ClipRRect(borderRadius: innerRadius, child: content),
    );
    if (onTap == null) return card;
    return PressAnimation(
      borderRadius: radius,
      glowColor: const Color(0xFFD9B96A),
      pressedScale: 0.985,
      haptic: false,
      child: card,
    );
  }
}
