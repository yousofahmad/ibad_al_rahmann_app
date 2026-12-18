import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/core/widgets/press_animation.dart';

/// Bottom navigation bar in the app identity (Yousef 2026-12-18):
/// pure-black background (never beige/grey/navy), bright metallic
/// gold selected icon + label inside a glowing gold pill indicator,
/// muted warm unselected, inner top glow under a gold hairline.
/// Same six items, labels and bar height as before; each item gets
/// the shared [PressAnimation] (scale + sheen + glow, Rule 47).
class GoldBottomNavItem {
  const GoldBottomNavItem({
    required this.icon,
    this.activeIcon,
    required this.label,
  });

  final Widget icon;
  final Widget? activeIcon;
  final String label;
}

class GoldBottomNav extends StatelessWidget {
  const GoldBottomNav({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onTap,
  });

  final List<GoldBottomNavItem> items;
  final int currentIndex;
  final ValueChanged<int> onTap;

  static const Color background = Colors.black;
  static const Color selectedColor = Color(0xFFF7E2A4);
  static const Color selectedLabelColor = Color(0xFFE9CE85);
  static const Color unselectedColor = Color(0xFFB3A284);

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Container(
      decoration: const BoxDecoration(
        color: background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        boxShadow: [
          BoxShadow(
            color: Color(0x402A1D0B),
            blurRadius: 20,
            offset: Offset(0, -5),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
        child: Stack(
          children: [
            // Inner top glow: warm light falling from the hairline.
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(0, -1.6),
                    radius: 1.4,
                    colors: [Color(0x59E9CE85), Colors.transparent],
                    stops: [0, 0.75],
                  ),
                ),
              ),
            ),
            // Gold hairline along the top edge.
            Positioned(
              top: 0,
              left: 24,
              right: 24,
              child: Container(
                height: 1.5,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      MetallicGold.border.withValues(alpha: 0),
                      const Color(0xFFF7E2A4),
                      MetallicGold.border,
                      const Color(0xFFF7E2A4),
                      MetallicGold.border.withValues(alpha: 0),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(1),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.only(bottom: bottomInset),
              child: SizedBox(
                height: 64,
                child: Row(
                  children: [
                    for (var i = 0; i < items.length; i++)
                      Expanded(child: _item(context, i)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _item(BuildContext context, int index) {
    final item = items[index];
    final selected = index == currentIndex;
    final color = selected ? selectedColor : unselectedColor;
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: PressAnimation(
        borderRadius: BorderRadius.circular(20),
        glowColor: MetallicGold.border,
        pressedScale: 0.92,
        child: InkWell(
          onTap: () => onTap(index),
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  gradient: selected
                      ? LinearGradient(
                          colors: [
                            MetallicGold.border.withValues(alpha: 0.38),
                            const Color(0xFFF7E2A4).withValues(alpha: 0.22),
                            MetallicGold.border.withValues(alpha: 0.38),
                          ],
                        )
                      : null,
                  border: Border.all(
                    color: selected
                        ? const Color(0xFFF7E2A4).withValues(alpha: 0.85)
                        : Colors.transparent,
                    width: 1,
                  ),
                  boxShadow: selected
                      ? const [
                          BoxShadow(
                            color: Color(0x80C9A84C),
                            blurRadius: 14,
                            spreadRadius: 1,
                          ),
                        ]
                      : null,
                ),
                child: IconTheme(
                  data: IconThemeData(color: color, size: 22),
                  child: selected && item.activeIcon != null
                      ? item.activeIcon!
                      : item.icon,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                  color: selected ? selectedLabelColor : unselectedColor,
                  shadows: selected
                      ? const [Shadow(color: Color(0x99C9A84C), blurRadius: 10)]
                      : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
