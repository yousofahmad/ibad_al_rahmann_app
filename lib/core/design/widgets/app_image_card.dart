import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/design/app_tokens.dart';

/// Gold image tile used by the «عبادة» hub and the azkar hub.
///
/// Yousef approved the artwork before integration (2026-12-17): the
/// destination is represented by an image, not an icon, and the label
/// remains UI text below the artwork. Keeping the label on the card's
/// pure-black panel makes its contrast independent of the artwork:
/// white on black is 21:1 and the pale-gold subtitle also clears the
/// 4.5:1 floor. The same black-and-gold tile is used in light mode,
/// while the page behind it follows the app theme.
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

  static const Color titleColor = Colors.white;
  static const Color subtitleColor = Color(0xFFF2D69D);
  static const Color panelColor = Colors.black;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: subtitle == null ? title : '$title، $subtitle',
      child: Material(
        color: panelColor,
        borderRadius: AppRadii.cardRadius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(
              minWidth: AppSizes.touchTarget,
              minHeight: AppSizes.touchTarget,
            ),
            decoration: BoxDecoration(
              borderRadius: AppRadii.cardRadius,
              border: Border.all(color: scheme.primary.withValues(alpha: 0.55)),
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
                  decoration: BoxDecoration(
                    color: panelColor,
                    border: Border(
                      top: BorderSide(
                        color: scheme.primary.withValues(alpha: 0.25),
                      ),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.titleMedium(titleColor)
                            .copyWith(fontWeight: FontWeight.bold),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.bodySmall(subtitleColor),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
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
