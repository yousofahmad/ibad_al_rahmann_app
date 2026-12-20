import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/quran/quran_cubit.dart';
import 'package:ibad_al_rahmann/core/widgets/press_animation.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/features/quran/ui/quran_colors.dart';

/// Shared Mushaf button/card system (items 6+10).
///
/// Everything here is coloured from the Mushaf theme family
/// (`Theme.of(context)`) and the current paper colour — never from the
/// app's gold styling. Dialog/sheet surfaces use
/// [QuranColors.paperSurface], cards use [QuranColors.paperCard].
///
/// Paper colour source: [QuranCubit] state — Kahf paper in Kahf mode,
/// Wird paper in Wird mode, otherwise the regular Mushaf paper (same
/// resolution as `quran_screen.dart`). Sheets/dialogs opened through a
/// route lose the cubit provider, so callers capture the paper with
/// [mushafPaperColorOf] *before* opening the route and pass it in.

/// Current Mushaf paper colour, or null when no [QuranCubit] is in
/// scope (e.g. a dialog opened from outside the reader) or no paper
/// was chosen. Never throws.
Color? mushafPaperColorOf(BuildContext context) {
  try {
    final state = context.read<QuranCubit>().state;
    if (state.isKahfMode) return state.kahfPaperColor;
    if (state.isWirdMode) return state.wirdPaperColor;
    return state.quranPaperColor;
  } catch (_) {
    // Route lost the cubit provider (dialog/sheet from outside the
    // reader): fall back to the saved Mushaf paper instead of null,
    // which used to render menus white in dark mode (Yousef
    // 2026-12-19, bookmarks). Same pref/default as QuranCubit.
    try {
      final saved = CacheHelper.prefs.getInt('quran_paper_color');
      if (saved != null && saved != -1) return Color(saved);
    } catch (_) {}
    return QuranColors.defaultPaper;
  }
}

/// Primary Mushaf action: family-primary gradient, onPrimary text,
/// radius 14, min height 48, centred one-line label.
class MushafPrimaryButton extends StatelessWidget {
  const MushafPrimaryButton({
    super.key,
    this.label,
    this.icon,
    this.child,
    required this.onPressed,
  }) : assert(label != null || child != null);

  final String? label;
  final IconData? icon;

  /// Overrides [label]/[icon] (e.g. a loading spinner).
  final Widget? child;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final primary = scheme.primary;
    final enabled = onPressed != null;
    final foreground = enabled
        ? scheme.onPrimary
        : scheme.onPrimary.withValues(alpha: 0.75);
    final gradient = LinearGradient(
      begin: AlignmentDirectional.topStart,
      end: AlignmentDirectional.bottomEnd,
      colors: enabled
          ? [
              Color.lerp(primary, Colors.black, 0.18)!,
              primary,
              Color.lerp(primary, Colors.white, 0.10)!,
            ]
          : [primary.withValues(alpha: 0.35), primary.withValues(alpha: 0.35)],
    );
    return PressAnimation(
      enabled: enabled,
      borderRadius: BorderRadius.circular(14),
      glowColor: primary,
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            gradient: gradient,
            borderRadius: BorderRadius.circular(14),
          ),
          child: InkWell(
            onTap: onPressed,
            splashColor: Colors.transparent,
            highlightColor: Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (child != null)
                      DefaultTextStyle.merge(
                        style: TextStyle(color: foreground),
                        child: IconTheme.merge(
                          data: IconThemeData(color: foreground, size: 20),
                          child: child!,
                        ),
                      )
                    else ...[
                      if (icon != null) ...[
                        Icon(icon, color: foreground, size: 20),
                        const SizedBox(width: 8),
                      ],
                      Flexible(
                        child: Text(
                          label!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: foreground,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Secondary/cancel Mushaf action: outlined in the family primary on a
/// transparent/paper-card background, radius 14, min height 48,
/// centred one-line label. [foregroundColor] is only for destructive
/// (red) actions, which keep their status colour.
class MushafSecondaryButton extends StatelessWidget {
  const MushafSecondaryButton({
    super.key,
    required this.label,
    this.icon,
    required this.onPressed,
    this.paperColor,
    this.foregroundColor,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;

  /// Current paper colour; the fill is its paper-card tone. Null keeps
  /// the fill transparent.
  final Color? paperColor;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final primary = scheme.primary;
    final background = paperColor == null
        ? Colors.transparent
        : QuranColors.paperCard(paperColor);
    final base = foregroundColor ?? primary;
    // Text must stay readable on the paper it sits on.
    final foreground = foregroundColor == null && paperColor != null
        ? QuranColors.adjustedForText(
            primary,
            QuranColors.paperCard(paperColor),
          )
        : base;
    final enabled = onPressed != null;
    return PressAnimation(
      enabled: enabled,
      borderRadius: BorderRadius.circular(14),
      glowColor: base,
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: base.withValues(alpha: enabled ? 0.85 : 0.35),
              width: 1.2,
            ),
          ),
          child: InkWell(
            onTap: onPressed,
            splashColor: Colors.transparent,
            highlightColor: Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (icon != null) ...[
                      Icon(
                        icon,
                        color: foreground.withValues(alpha: enabled ? 1 : 0.5),
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'cairo',
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: foreground.withValues(
                            alpha: enabled ? 1 : 0.5,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Mushaf card: paper-card background, primary-tinted border,
/// radius 16. [color] overrides the fill (e.g. the active/selected
/// primary fill); [borderColor] overrides the tinted border.
class MushafCard extends StatelessWidget {
  const MushafCard({
    super.key,
    required this.child,
    this.paperColor,
    this.padding,
    this.margin,
    this.onTap,
    this.onLongPress,
    this.color,
    this.borderColor,
    this.borderRadius = 16,
  });

  final Widget child;
  final Color? paperColor;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Color? color;
  final Color? borderColor;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final radius = BorderRadius.circular(borderRadius);
    // Inner glow in the Mushaf family colour, mostly INSIDE the
    // card (gradient wash + inset frame), faint outside shadow.
    Widget content = Container(
      decoration: BoxDecoration(
        color: color ?? QuranColors.paperCard(paperColor),
        borderRadius: radius,
        border: Border.all(
          color: borderColor ?? primary.withValues(alpha: 0.45),
        ),
        boxShadow: [
          BoxShadow(
            color: primary.withValues(alpha: 0.10),
            blurRadius: 8,
            spreadRadius: -2,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        primary.withValues(alpha: 0.20),
                        primary.withValues(alpha: 0.06),
                        Colors.transparent,
                      ],
                      stops: const [0, 0.45, 1],
                    ),
                    border: Border.all(
                      color: primary.withValues(alpha: 0.18),
                    ),
                    borderRadius: radius,
                  ),
                ),
              ),
            ),
            Padding(
              padding: padding ?? EdgeInsets.zero,
              // Material ancestor so ListTiles inside paint ink correctly.
              child: Material(color: Colors.transparent, child: child),
            ),
          ],
        ),
      ),
    );
    if (onTap != null || onLongPress != null) {
      content = Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          borderRadius: radius,
          child: content,
        ),
      );
    }
    if (onTap != null || onLongPress != null) {
      content = PressAnimation(
        borderRadius: radius,
        glowColor: primary,
        pressedScale: 0.985,
        haptic: false,
        child: content,
      );
    }
    if (margin != null) {
      content = Padding(padding: margin!, child: content);
    }
    return content;
  }
}
