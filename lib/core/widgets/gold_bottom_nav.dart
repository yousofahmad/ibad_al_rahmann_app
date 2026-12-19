import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/core/widgets/press_animation.dart';

/// Bottom navigation bar in the app identity (Yousef 2026-12-18):
/// the whole bar is metallic gold, exactly like the primary
/// [MetallicButton]s (Laz2a 135° gradient), with dark icons/labels.
/// The selected item sits in a deep-black inset pill with bright
/// gold icon + label for contrast pop; the pill glides smoothly
/// between tabs. Same six items, labels and bar height as before;
/// each item gets the shared [PressAnimation] (Rule 47).
/// The bar floats with fully rounded ends (Yousef 2026-12-18:
/// «أطرافه مدورة مش حادة») — page background shows at the corners.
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

  /// Deep-black inset pill behind the selected item.
  static const Color selectedPill = Color(0xFF0A0703);
  static const Color selectedColor = Color(0xFFF7E2A4);
  static const Color selectedLabelColor = Color(0xFFE9CE85);

  /// Dark brown/black on the gold gradient (MetallicGold.onGold
  /// family, softened for unselected items).
  static const Color unselectedColor = Color(0xB30F1520);

  /// Fully rounded ends: radius = half the 64dp bar height, so the
  /// bar reads as one smooth pill with no sharp corners anywhere.
  static const double cornerRadius = 32;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    // Float above the screen edge: side margins + a bottom gap that
    // never drops below the system safe-area inset.
    return Padding(
      padding: EdgeInsets.fromLTRB(
        12,
        0,
        12,
        bottomInset > 10 ? bottomInset : 10,
      ),
      child: Container(
        decoration: BoxDecoration(
          gradient: MetallicGold.gradient(),
          borderRadius: BorderRadius.circular(cornerRadius),
          border: Border.all(color: MetallicGold.border, width: 1),
          boxShadow: const [
            BoxShadow(
              color: Color(0x66000000),
              blurRadius: 20,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(cornerRadius),
          child: Stack(
            children: [
              // Inset top highlight, like the metallic buttons.
              Positioned(
                top: 1,
                left: 24,
                right: 24,
                child: Container(
                  height: 1,
                  color: Colors.white.withValues(alpha: 0.55),
                ),
              ),
              SizedBox(
                height: 64,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final itemWidth = constraints.maxWidth / items.length;
                    final rtl = Directionality.of(context) == TextDirection.rtl;
                    final visualIndex = rtl
                        ? items.length - 1 - currentIndex
                        : currentIndex;
                    return Stack(
                      children: [
                        // Deep-black inset pill gliding to the
                        // selected tab, soft inner shadow + gold glow.
                        AnimatedPositioned(
                          duration: const Duration(milliseconds: 340),
                          curve: Curves.easeOutCubic,
                          left: visualIndex * itemWidth + 2,
                          top: 4,
                          width: itemWidth - 4,
                          height: 56,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(28),
                              gradient: const LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Color(0xFF050302),
                                  Color(0xFF171006),
                                  Color(0xFF0A0703),
                                ],
                              ),
                              border: Border.all(
                                color: const Color(
                                  0xFFF7E2A4,
                                ).withValues(alpha: 0.75),
                                width: 1,
                              ),
                              boxShadow: const [
                                // Inset feel: dark lip above, gold
                                // glow spilling onto the bar below.
                                BoxShadow(
                                  color: Color(0x99000000),
                                  blurRadius: 6,
                                  offset: Offset(0, 2),
                                ),
                                BoxShadow(
                                  color: Color(0x59F7E2A4),
                                  blurRadius: 16,
                                  spreadRadius: 1,
                                  offset: Offset(0, 3),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            for (var i = 0; i < items.length; i++)
                              Expanded(child: _item(context, i)),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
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
        glowColor: selected ? MetallicGold.border : Colors.white,
        pressedScale: 0.92,
        child: InkWell(
          onTap: () => onTap(index),
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconTheme(
                data: IconThemeData(color: color, size: 22),
                child: selected && item.activeIcon != null
                    ? item.activeIcon!
                    : item.icon,
              ),
              const SizedBox(height: 3),
              // Label always fully visible (Yousef 2026-12-19):
              // scale down to fit the item instead of ellipsizing
              // or letting the pill clip the word.
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    item.label,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 11.5,
                      fontWeight: selected
                          ? FontWeight.bold
                          : FontWeight.normal,
                      color: selected ? selectedLabelColor : unselectedColor,
                      shadows: selected
                          ? const [
                              Shadow(color: Color(0x99C9A84C), blurRadius: 10),
                            ]
                          : null,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
