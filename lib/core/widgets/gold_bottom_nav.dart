import 'package:flutter/material.dart';
import '../../core/theme/app_tokens.dart';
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
  static const Color selectedPill = AppTokens.black;
  static const Color selectedColor = AppTokens.goldLight;
  static const Color selectedLabelColor = AppTokens.goldBright;

  /// Dark brown/black on the gold gradient (MetallicGold.onGold
  /// family, softened for unselected items).
  static const Color unselectedColor = AppTokens.inkOnGold;

  /// Fully rounded ends: radius = half the 72dp bar height, so the
  /// bar reads as one smooth pill with no sharp corners anywhere.
  static const double cornerRadius = 36;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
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
              color: AppTokens.blackAlpha66,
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
                  color: AppTokens.white.withValues(alpha: 0.55),
                ),
              ),
              SizedBox(
                height: 72,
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
                          // Slightly wider than the item slot: the two
                          // longest labels (الرئيسية / الورد اليومي)
                          // spilled into the pill's curved corners.
                          left: visualIndex * itemWidth - 2,
                          top: 4,
                          width: itemWidth + 4,
                          height: 64,
                          child: DecoratedBox(
                            key: const ValueKey('gold-bottom-nav-pill'),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(32),
                              gradient: const LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  AppTokens.black,
                                  AppTokens.darkSurfaceWarm,
                                  AppTokens.black,
                                ],
                              ),
                              border: Border.all(
                                color: AppTokens.goldLight.withValues(
                                  alpha: 0.75,
                                ),
                                width: 1,
                              ),
                              boxShadow: const [
                                // Inset feel: dark lip above, gold
                                // glow spilling onto the bar below.
                                BoxShadow(
                                  color: AppTokens.blackAlpha99,
                                  blurRadius: 6,
                                  offset: Offset(0, 2),
                                ),
                                BoxShadow(
                                  color: AppTokens.glowLightAlpha,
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
        glowColor: selected ? MetallicGold.border : AppTokens.white,
        pressedScale: 0.92,
        child: InkWell(
          onTap: () => onTap(index),
          splashColor: AppTokens.transparent,
          highlightColor: AppTokens.transparent,
          borderRadius: BorderRadius.circular(20),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconTheme(
                data: IconThemeData(color: color, size: 24),
                child: selected && item.activeIcon != null
                    ? item.activeIcon!
                    : item.icon,
              ),
              const SizedBox(height: 4),
              // Label always fully visible (Yousef 2026-12-19):
              // scale down to fit the item instead of ellipsizing
              // or letting the pill clip the word.
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    item.label,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 12.5,
                      fontWeight: selected
                          ? FontWeight.bold
                          : FontWeight.normal,
                      color: selected ? selectedLabelColor : unselectedColor,
                      shadows: selected
                          ? const [
                              Shadow(
                                color: AppTokens.frameAlphaStrong,
                                blurRadius: 10,
                              ),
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
