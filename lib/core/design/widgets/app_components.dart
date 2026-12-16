import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/design/app_tokens.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';

/// Shared components for the unified format (proposal §7.5), extracted
/// for the azkar worked example (Stage 2c) and reused by later groups.
/// Colours come only from [ColorScheme] roles; sizes from tokens.

/// Flat M3 list row: 40dp primaryContainer leading circle, titleMedium,
/// optional bodyMedium subtitle, directional chevron. Not a card.
class AppListTile extends StatelessWidget {
  const AppListTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;

  /// Real data only — omit rather than invent a subtitle.
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      onTap: onTap,
      minTileHeight: subtitle == null ? 56 : 72,
      contentPadding: const EdgeInsetsDirectional.symmetric(
        horizontal: AppSpacing.page,
      ),
      leading: Container(
        width: AppSizes.leadingSlot,
        height: AppSizes.leadingSlot,
        decoration: BoxDecoration(
          color: AppSurface.tonal(scheme),
          shape: BoxShape.circle,
          border: scheme.brightness == Brightness.dark
              ? Border.fromBorderSide(AppSurface.border(scheme))
              : null,
        ),
        child: Icon(
          icon,
          color: scheme.onPrimaryContainer,
          size: AppSizes.icon,
        ),
      ),
      title: Text(title, style: AppText.titleMedium(scheme.onSurface)),
      subtitle: subtitle == null
          ? null
          : Text(subtitle!, style: AppText.bodyMedium(scheme.onSurfaceVariant)),
      // chevron_right has matchTextDirection: it points "forward" in RTL.
      trailing: Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
    );
  }
}

/// One empty-state language app-wide: icon, headline, explanation, and
/// a CTA that invites the next action.
class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _StateLayout(
      icon: icon,
      iconColor: scheme.onSurfaceVariant,
      title: title,
      message: message,
      actions: [
        MetallicButton(
          onPressed: onAction,
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, AppSizes.touchTarget),
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: AppSpacing.section,
            ),
            shape: RoundedRectangleBorder(borderRadius: AppRadii.stadium),
            backgroundColor: scheme.brightness == Brightness.dark
                ? AppSurface.tonal(scheme)
                : null,
            foregroundColor: scheme.brightness == Brightness.dark
                ? scheme.onPrimaryContainer
                : null,
            side: scheme.brightness == Brightness.dark
                ? AppSurface.border(scheme)
                : null,
          ),
          child: Text(
            actionLabel,
            style: AppText.labelLarge(scheme.onPrimaryContainer),
          ),
        ),
      ],
    );
  }
}

/// Error state, distinct from empty: what happened, how to fix it,
/// retry (primary) + back (tertiary). Never colour-only — icon + text.
class AppErrorState extends StatelessWidget {
  const AppErrorState({
    super.key,
    required this.title,
    required this.message,
    required this.onRetry,
    required this.onBack,
  });

  final String title;
  final String message;
  final VoidCallback onRetry;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final buttonStyle = FilledButton.styleFrom(
      minimumSize: const Size(0, AppSizes.touchTarget),
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: AppSpacing.section,
      ),
      shape: RoundedRectangleBorder(borderRadius: AppRadii.stadium),
      backgroundColor: scheme.brightness == Brightness.dark
          ? AppSurface.tonal(scheme)
          : null,
      foregroundColor: scheme.brightness == Brightness.dark
          ? scheme.onPrimaryContainer
          : null,
      side: scheme.brightness == Brightness.dark
          ? AppSurface.border(scheme)
          : null,
    );
    return _StateLayout(
      icon: Icons.error_outline,
      iconColor: scheme.error,
      title: title,
      message: message,
      actions: [
        MetallicButton(
          onPressed: onRetry,
          style: buttonStyle,
          child: Text(
            'إعادة المحاولة',
            style: AppText.labelLarge(scheme.onPrimaryContainer),
          ),
        ),
        OutlinedButton(
          onPressed: onBack,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, AppSizes.touchTarget),
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: AppSpacing.section,
            ),
            shape: RoundedRectangleBorder(borderRadius: AppRadii.stadium),
            side: BorderSide(color: scheme.outline),
          ),
          child: Text('رجوع', style: AppText.labelLarge(scheme.primary)),
        ),
      ],
    );
  }
}

class _StateLayout extends StatelessWidget {
  const _StateLayout({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.message,
    required this.actions,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsetsDirectional.all(AppSpacing.section),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 64, color: iconColor),
            const SizedBox(height: AppSpacing.page),
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppText.titleMedium(scheme.onSurface),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              message,
              textAlign: TextAlign.center,
              style: AppText.bodyMedium(scheme.onSurfaceVariant),
            ),
            const SizedBox(height: AppSpacing.section),
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.sm,
              alignment: WrapAlignment.center,
              children: actions,
            ),
          ],
        ),
      ),
    );
  }
}

/// Standard app bar for migrated screens: surface background, start-
/// aligned titleLarge, directional back arrow with tooltip, 48dp
/// action targets. One header language app-wide (proposal §7.5).
class AppTopBar extends StatelessWidget implements PreferredSizeWidget {
  const AppTopBar({super.key, required this.title, this.actions = const []});

  final String title;
  final List<Widget> actions;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return AppBar(
      backgroundColor: AppSurface.page(theme),
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      title: Text(title, style: AppText.titleLarge(scheme.onSurface)),
      leading: Navigator.of(context).canPop()
          ? IconButton(
              // arrow_back has matchTextDirection: points back in RTL.
              icon: const Icon(Icons.arrow_back),
              tooltip: 'رجوع',
              onPressed: () => Navigator.of(context).maybePop(),
            )
          : null,
      actions: actions,
    );
  }
}
