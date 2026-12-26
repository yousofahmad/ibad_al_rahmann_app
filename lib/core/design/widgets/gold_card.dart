import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/theme/app_tokens.dart';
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
  static const double frameWidth = 1.8;

  // Metallic multi-stop frame (Yousef 2026-12-20: light cards look
  // rich, dark looked plain/flat) — same Laz2a metallic family as
  // the buttons, so the frame itself carries light around the card.
  static const List<Color> darkFrame = [
    AppTokens.goldPale,
    AppTokens.goldLight,
    AppTokens.cFFD9B96A,
    AppTokens.goldDeep,
    AppTokens.goldBright,
  ];
  static const List<Color> lightFrame = [
    AppTokens.goldPale,
    AppTokens.cFFE2C97E,
    AppTokens.goldFrame,
    AppTokens.goldDeep,
    AppTokens.cFFE2C97E,
  ];

  /// Lifted warm inner gradient (brighter than the approved preview).
  // Warm lifted top like the Ramadan-alert cards Yousef pointed at
  // (2026-12-27: «عايزه يبقي عامل زي كده في كلو سواء برواز او
  // توهج») — the glow pools at the top and falls to pure black.
  static const List<Color> darkInner = [
    AppTokens.cFF4A3608,
    AppTokens.cFF33240E,
    AppTokens.darkSurfaceWarm,
    AppTokens.black,
  ];
  static const List<Color> lightInner = [
    AppTokens.creamLight,
    AppTokens.cFFFFF3C4,
    AppTokens.cream,
  ];

  /// Solid fallbacks for theme roles that cannot carry a gradient.
  static const Color darkOutline = AppTokens.cFFD9B96A;
  static const Color lightOutline = AppTokens.goldFrame;
  static const Color darkSurface = AppTokens.darkSurfaceWarm;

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
  const GoldInnerGlow({
    super.key,
    this.intensity = 1,
    this.borderRadius,
    this.color,
  });

  final double intensity;
  final BorderRadiusGeometry? borderRadius;

  /// Optional semantic glow colour (e.g. the home late-warning card
  /// glows the same red as its text/icon, never gold). Null keeps the
  /// approved metallic-gold gradient.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final i = intensity.clamp(0.0, 2.0);
    final glow = color;
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          gradient: RadialGradient(
            center: const Alignment(0, -1.4),
            radius: 1.6,
            colors: glow != null
                ? [
                    glow.withValues(alpha: (dark ? 0.52 : 0.40) * i),
                    glow.withValues(alpha: (dark ? 0.36 : 0.24) * i),
                    glow.withValues(alpha: 0.14 * i),
                    AppTokens.transparent,
                  ]
                : dark
                ? [
                    AppTokens.goldLight.withValues(alpha: 0.55 * i),
                    AppTokens.goldBright.withValues(alpha: 0.38 * i),
                    AppTokens.cFFD9B96A.withValues(alpha: 0.14 * i),
                    AppTokens.transparent,
                  ]
                : [
                    AppTokens.goldLight.withValues(alpha: 0.65 * i),
                    AppTokens.cFFE2C97E.withValues(alpha: 0.35 * i),
                    AppTokens.goldFrame.withValues(alpha: 0.12 * i),
                    AppTokens.transparent,
                  ],
            stops: const [0, 0.35, 0.7, 1],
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
    this.padding,
    this.emphasized = false,
    this.glowColor,
    this.glowIntensity = 1,
  });

  final Widget child;
  final VoidCallback? onTap;
  final BorderRadius? borderRadius;
  final EdgeInsetsGeometry? margin;
  final EdgeInsetsGeometry? padding;

  /// Selected state: thicker luxurious frame + stronger inner glow,
  /// obviously distinct from unselected cards (Yousef distinction rule).
  final bool emphasized;
  final Color? glowColor;
  final double glowIntensity;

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
          Positioned.fill(
            child: GoldInnerGlow(
              borderRadius: innerRadius,
              intensity: emphasized ? 1.8 : glowIntensity,
              color: glowColor,
            ),
          ),
          // Warm bottom reflection (dark only): the light version's
          // richness comes from light pooling in the surface; dark
          // gets a faint gold reflection rising from the bottom edge
          // over the pure-black base, so the card glows instead of
          // sitting flat. Kept faint — text contrast is measured
          // against the top glow, which is the brightest zone.
          if (dark)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: innerRadius,
                    gradient: RadialGradient(
                      center: const Alignment(0, 1.35),
                      radius: 1.1,
                      colors: [
                        AppTokens.cFFD9B96A.withValues(alpha: 0.28),
                        AppTokens.goldDeep.withValues(alpha: 0.12),
                        AppTokens.transparent,
                      ],
                      stops: const [0, 0.5, 1],
                    ),
                  ),
                ),
              ),
            ),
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
                    AppTokens.transparent,
                    (dark ? AppTokens.goldLight : AppTokens.cFFE2C97E)
                        .withValues(alpha: dark ? 0.65 : 0.8),
                    AppTokens.transparent,
                  ],
                ),
              ),
            ),
          ),
          if (padding == null)
            child
          else
            Padding(padding: padding!, child: child),
        ],
      ),
    );

    if (onTap != null) {
      content = Material(
        color: AppTokens.transparent,
        child: InkWell(
          onTap: onTap,
          splashColor: AppTokens.transparent,
          highlightColor: AppTokens.transparent,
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
                  color:
                      (Theme.of(context).brightness == Brightness.dark
                              ? AppTokens.goldBright
                              : AppTokens.goldOnLight)
                          .withValues(alpha: 0.18),
                  blurRadius: 14,
                  spreadRadius: 0.5,
                  offset: const Offset(0, 3),
                ),
                BoxShadow(
                  color: AppTokens.goldDeep.withValues(alpha: 0.10),
                  blurRadius: 22,
                  spreadRadius: 0,
                  offset: const Offset(0, 6),
                ),
              ]
            : [
                BoxShadow(
                  color: AppTokens.goldDeep.withValues(alpha: 0.16),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      padding: EdgeInsets.all(
        emphasized ? GoldCardStyle.frameWidth + 1.2 : GoldCardStyle.frameWidth,
      ),
      child: ClipRRect(borderRadius: innerRadius, child: content),
    );
    if (onTap == null) return card;
    return PressAnimation(
      borderRadius: radius,
      glowColor: AppTokens.cFFD9B96A,
      pressedScale: 0.985,
      haptic: false,
      child: card,
    );
  }
}
