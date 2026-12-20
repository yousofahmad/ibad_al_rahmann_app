import 'package:flutter/material.dart';

import 'metallic_button.dart';

/// Metallic-gold switch (Yousef 2026-12-21): on = the same Laz2a
/// metallic gradient as the normal primary buttons, dark thumb with
/// a clear check; off = warm-black/cream track with inner glow,
/// gold thumb with a clear close mark, gold frame. Material's
/// SwitchThemeData cannot carry a gradient, so plain switches use
/// this widget; SwitchListTile keeps the matching gold switch theme.
class MetallicSwitch extends StatelessWidget {
  const MetallicSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final enabled = onChanged != null;
    return Semantics(
      toggled: value,
      enabled: enabled,
      button: true,
      child: GestureDetector(
        onTap: enabled ? () => onChanged!(!value) : null,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 60,
          height: 48,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: 56,
              height: 32,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                gradient: value && enabled ? MetallicGold.gradient() : null,
                color: value && enabled
                    ? null
                    : (dark ? MetallicGold.warmBlack : const Color(0xFFFFF9EC)),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: enabled
                      ? (dark ? MetallicGold.brightGold : MetallicGold.border)
                      : const Color(0xFF9A865E),
                  width: 1.8,
                ),
                boxShadow: [
                  BoxShadow(
                    color: MetallicGold.border.withValues(
                      alpha: value && enabled ? 0.55 : 0.25,
                    ),
                    blurRadius: value && enabled ? 12 : 6,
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
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: !enabled
                        ? const Color(0xFF9A865E)
                        : value
                        ? MetallicGold.onGold
                        : (dark
                              ? MetallicGold.brightGold
                              : MetallicGold.border),
                    border: Border.all(
                      color: value
                          ? MetallicGold.brightGold
                          : MetallicGold.onGold.withValues(alpha: 0.35),
                      width: 1.2,
                    ),
                  ),
                  child: Icon(
                    value ? Icons.check_rounded : Icons.close_rounded,
                    size: 16,
                    color: !enabled
                        ? const Color(0xFF3A2F1D)
                        : value
                        ? MetallicGold.brightGold
                        : MetallicGold.onGold,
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
