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
/// #2A1D0B → #171006 → #0A0703 with a centre-top glow fading to the sides and downward and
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

/// Inner illumination shared by gold cards and secondary buttons:
/// strongest at the CENTRE-TOP, fading toward both side edges and
/// gradually downward — exactly the Ramadan-alert cards in Yousef's
/// screenshot (1000795497_4_tu4d.png). No sheen sweep. [intensity]
/// scales it; secondary buttons raise it while pressed so the
/// button lights up from inside. Lightened generally
/// (Yousef 2026-12-28: nice but too strong, especially on large
/// cards — reduce, never remove).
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

  /// Horizontal spread of the glow centres for a given width/height
  /// aspect. Normal and large cards keep the single approved
  /// centre-top glow (spread 0); thin wide cards (Yousef
  /// 2026-12-28: distribute the glow across the width instead of
  /// concentrating it in the middle) spread three centres toward
  /// the sides, more as the card gets relatively thinner.
  static double spreadForAspect(double aspect) {
    if (!aspect.isFinite || aspect <= 1.8) return 0;
    return ((aspect - 1.8) / 2.2).clamp(0.0, 1.0) * 0.62;
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final i = intensity.clamp(0.0, 2.0);
    final glow = color;

    List<Color> colors(double scale) => glow != null
        ? [
            glow.withValues(alpha: (dark ? 0.36 : 0.28) * i * scale),
            glow.withValues(alpha: (dark ? 0.23 : 0.16) * i * scale),
            glow.withValues(alpha: 0.08 * i * scale),
            AppTokens.transparent,
          ]
        : dark
        ? [
            AppTokens.goldLight.withValues(alpha: 0.25 * i * scale),
            AppTokens.goldBright.withValues(alpha: 0.25 * i * scale),
            AppTokens.cFFD9B96A.withValues(alpha: 0.08 * i * scale),
            AppTokens.transparent,
          ]
        : [
            AppTokens.goldLight.withValues(alpha: 0.44 * i * scale),
            AppTokens.cFFE2C97E.withValues(alpha: 0.22 * i * scale),
            AppTokens.goldFrame.withValues(alpha: 0.07 * i * scale),
            AppTokens.transparent,
          ];

    Widget layer(double centerX, double scale, [double radius = 1.15]) =>
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: borderRadius,
            gradient: RadialGradient(
              center: Alignment(centerX, -1.25),
              radius: radius,
              colors: colors(scale),
              stops: const [0, 0.35, 0.7, 1],
            ),
          ),
        );

    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final aspect =
              constraints.hasBoundedWidth &&
                  constraints.hasBoundedHeight &&
                  constraints.maxHeight > 0
              ? constraints.maxWidth / constraints.maxHeight
              : 1.0;
          final spread = spreadForAspect(aspect);
          if (spread == 0) return layer(0, 1);
          // Three overlapping centres: still strongest top-centre
          // and fading downward, but the light now reaches toward
          // both ends of a thin wide card instead of pooling in
          // the middle. Side centres run slightly softer so the
          // approved centre emphasis is preserved.
          return Stack(
            fit: StackFit.expand,
            children: [
              layer(-spread, 0.62, 1.9),
              layer(spread, 0.62, 1.9),
              layer(0, 0.72, 1.9),
            ],
          );
        },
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
          // Centre-top gold glow, fading toward the side edges and downward: the inner light that lifts
          // the card off the pure-black page (brighter per Yousef).
          Positioned.fill(
            child: GoldInnerGlow(
              borderRadius: innerRadius,
              intensity: emphasized ? 1.35 : glowIntensity,
              color: glowColor,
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
                        .withValues(alpha: dark ? 0.7 : 0.85),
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
