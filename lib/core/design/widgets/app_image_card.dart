import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/theme/app_tokens.dart';
import 'package:ibad_al_rahmann/core/design/app_tokens.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';

/// Gold image tile used by the «عبادة» hub and the azkar hub.
///
/// Yousef approved the artwork before integration (2026-12-17): the
/// destination is represented by an image, not an icon, and the label
/// remains UI text below the artwork. The tile sits in a [GoldCard]:
/// bright metallic-gold frame with complete corners (the old square
/// title panel clipped the frame at the bottom corners — content is
/// now clipped to the card radius) and a warm inner glow, brighter
/// in dark mode per Yousef, so the tile separates from the
/// pure-black page by inner light, not the frame alone. White title
/// on the brightest inner stop is 16.4:1, pale-gold subtitle 11.6:1.
class AppImageCard extends StatelessWidget {
  const AppImageCard({
    super.key,
    required this.imagePath,
    required this.title,
    this.subtitle,
    required this.onTap,
  });

  final String imagePath;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  static const Color titleColor = AppTokens.white;
  static const Color subtitleColor = AppTokens.goldSoft;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final titleC = dark ? titleColor : AppTokens.warmBlack;
    final subtitleC = dark ? subtitleColor : AppTokens.goldOnLight;
    return Semantics(
      button: true,
      label: subtitle == null ? title : '$title، $subtitle',
      child: GoldCard(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(
            minWidth: AppSizes.touchTarget,
            minHeight: AppSizes.touchTarget,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(
                    AppSpacing.sm,
                    AppSpacing.sm,
                    AppSpacing.sm,
                    0,
                  ),
                  child: Image.asset(
                    imagePath,
                    fit: BoxFit.contain,
                    excludeFromSemantics: true,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsetsDirectional.fromSTEB(
                  AppSpacing.md,
                  AppSpacing.sm,
                  AppSpacing.md,
                  AppSpacing.md,
                ),
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: AppTokens.glowBrightAlpha)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.titleMedium(
                        titleC,
                      ).copyWith(fontWeight: FontWeight.bold),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        subtitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.bodySmall(subtitleC),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Aspect ratio for two-column image grids. Taller cards at larger
/// text scales let labels wrap instead of shrinking or overflowing;
/// the grid itself scrolls when the cards no longer fit one screen.
double appImageGridAspectRatio(BuildContext context) {
  final scale = MediaQuery.textScalerOf(context).scale(1);
  if (scale >= 1.8) return 0.48;
  if (scale >= 1.3) return 0.62;
  return 0.78;
}
