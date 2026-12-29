import 'package:flutter/material.dart';
import '../../core/theme/app_tokens.dart';

/// Bright metallic-gold switch (Yousef 2026-12-21): the top style
/// from the preview is the only switch style in the app. On = a
/// bright metallic-gold gradient track (no brownish stops) with a
/// dark thumb and a clear check; off = black/cream track with a
/// bright-gold frame and thumb and a clear close mark. List rows
/// use [MetallicSwitchListTile], which carries this same switch —
/// never Material's own list-tile switch.
class MetallicSwitch extends StatelessWidget {
  const MetallicSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;

  /// Bright metallic stops — deliberately lighter than the button
  /// recipe's deep stops so no brownish line/track shows.
  static const List<Color> brightStops = [
    AppTokens.goldLight,
    AppTokens.goldPale,
    AppTokens.goldMid,
    AppTokens.goldContainerLight,
    AppTokens.goldBright,
  ];

  static const Color brightFrame = AppTokens.goldMid;
  static const Color brightGlow = AppTokens.goldBright;
  static const Color darkThumb = AppTokens.darkSurfaceWarm;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final enabled = onChanged != null;
    final on = value && enabled;
    return Semantics(
      toggled: value,
      enabled: enabled,
      button: true,
      child: GestureDetector(
        onTap: enabled ? () => onChanged!(!value) : null,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 62,
          height: 48,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: 58,
              height: 33,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                gradient: on
                    ? const LinearGradient(
                        colors: brightStops,
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      )
                    : null,
                color: on
                    ? null
                    : (dark ? AppTokens.black : AppTokens.creamLight),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: enabled
                      ? (dark ? brightFrame : AppTokens.goldDeep)
                      : brightFrame.withValues(alpha: 0.45),
                  width: 1.8,
                ),
                boxShadow: [
                  BoxShadow(
                    color: brightGlow.withValues(alpha: on ? 0.65 : 0.30),
                    blurRadius: on ? 14 : 7,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: AnimatedAlign(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: value
                    ? AlignmentDirectional.centerEnd
                    : AlignmentDirectional.centerStart,
                child: Container(
                  width: 25,
                  height: 25,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: !enabled || value
                        ? null
                        : const LinearGradient(
                            colors: brightStops,
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                    color: !enabled
                        ? AppTokens.goldSoft
                        : value
                        ? darkThumb
                        : null,
                    border: Border.all(
                      color: value
                          ? brightFrame
                          : (dark
                                ? darkThumb.withValues(alpha: 0.25)
                                : AppTokens.goldDeep),
                      width: 1.2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: brightGlow.withValues(alpha: 0.45),
                        blurRadius: 6,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                  child: Icon(
                    value ? Icons.check_rounded : Icons.close_rounded,
                    size: 16,
                    color: value ? brightFrame : darkThumb,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A list row carrying the one [MetallicSwitch] style — the
/// replacement for every Material list-tile switch in the app.
class MetallicSwitchListTile extends StatelessWidget {
  const MetallicSwitchListTile({
    super.key,
    required this.value,
    required this.onChanged,
    this.title,
    this.subtitle,
    this.secondary,
    this.contentPadding,
    this.tileColor,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget? title;
  final Widget? subtitle;
  final Widget? secondary;
  final EdgeInsetsGeometry? contentPadding;
  final Color? tileColor;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      tileColor: tileColor,
      contentPadding: contentPadding,
      leading: secondary,
      title: title,
      subtitle: subtitle,
      trailing: MetallicSwitch(value: value, onChanged: onChanged),
      onTap: onChanged == null ? null : () => onChanged!(!value),
    );
  }
}
