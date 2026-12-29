import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:ibad_al_rahmann/core/theme/app_tokens.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/core/widgets/press_animation.dart';

/// Gold replacement for Material [DropdownButton] outside the Mushaf.
///
/// Material's dropdown menu can only take a flat `canvasColor`: no gold
/// frame, no glow, and no selected-state treatment, so it always read as a
/// plain separate piece inside the gold theme. This keeps the familiar
/// value/items/onChanged shape, centres the selected label, and opens a
/// GoldCard sheet (frame + inner glow) with the selected row emphasised
/// and scrolled into view, including long lists such as the 114 surahs.
class GoldDropdownButton<T> extends StatelessWidget {
  const GoldDropdownButton({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.isExpanded = false,
    this.isDense = false,
    this.style,
    this.icon,
    this.iconEnabledColor,
    this.alignment = AlignmentDirectional.center,
    this.underline,
    this.decoration,
    this.hint,
  });

  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final bool isExpanded;
  final bool isDense;
  final TextStyle? style;
  final Widget? icon;
  final Color? iconEnabledColor;
  final AlignmentGeometry alignment;

  /// Accepted for drop-in compatibility; the gold trigger needs no
  /// underline and intentionally does not render one.
  final Widget? underline;
  final InputDecoration? decoration;
  final Widget? hint;

  bool get _enabled => onChanged != null && items.isNotEmpty;

  DropdownMenuItem<T>? get _selected {
    for (final item in items) {
      if (item.value == value) return item;
    }
    return null;
  }

  bool get _framed =>
      decoration != null &&
      decoration!.filled != false &&
      decoration!.border != InputBorder.none;

  Future<void> _open(BuildContext context) async {
    if (!_enabled) return;
    final selectedIndex = items.indexWhere((item) => item.value == value);
    final controller = ScrollController(
      initialScrollOffset: selectedIndex > 2 ? (selectedIndex - 2) * 56 : 0,
    );
    final dark = Theme.of(context).brightness == Brightness.dark;
    final label = decoration?.labelText;
    final picked = await showModalBottomSheet<_GoldDropdownPick<T>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTokens.transparent,
      builder: (sheetContext) {
        final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.72;
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: GoldCard(
              borderRadius: BorderRadius.circular(24),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxHeight),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (label != null && label.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                        child: Text(
                          label,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: dark
                                ? MetallicGold.brightGold
                                : MetallicGold.frameTextLight,
                          ),
                        ),
                      ),
                    Flexible(
                      child: ListView.builder(
                        controller: controller,
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                        itemCount: items.length,
                        itemBuilder: (context, index) {
                          final item = items[index];
                          final selected = item.value == value;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: GoldCard(
                              emphasized: selected,
                              borderRadius: BorderRadius.circular(14),
                              onTap: item.enabled
                                  ? () => Navigator.pop(
                                      sheetContext,
                                      _GoldDropdownPick<T>(item.value),
                                    )
                                  : null,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    selected
                                        ? Icons.check_circle_rounded
                                        : Icons.circle_outlined,
                                    size: 20,
                                    color: selected
                                        ? (dark
                                              ? MetallicGold.brightGold
                                              : MetallicGold.frameTextLight)
                                        : (dark
                                              ? AppTokens.goldCream
                                              : AppTokens.mutedGoldOnLight),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: DefaultTextStyle.merge(
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 14,
                                        fontWeight: selected
                                            ? FontWeight.w800
                                            : FontWeight.w600,
                                        color: dark
                                            ? MetallicGold.cream
                                            : AppTokens.warmBlack,
                                      ),
                                      textAlign: TextAlign.center,
                                      child: Center(child: item.child),
                                    ),
                                  ),
                                  const SizedBox(width: 30),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
    controller.dispose();
    if (picked != null) onChanged?.call(picked.value);
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final selected = _selected;
    final label = decoration?.labelText;
    final fg = !_enabled
        ? (dark ? AppTokens.disabledOnDark : AppTokens.disabledOnLight)
        : (dark ? MetallicGold.cream : AppTokens.warmBlack);
    final textStyle = (style ?? const TextStyle()).copyWith(
      // Local plain white/black overrides must not defeat the gold
      // surface; the trigger always uses the theme foreground.
      color: fg,
      fontFamily: style?.fontFamily ?? 'Cairo',
      fontWeight: style?.fontWeight ?? FontWeight.w700,
    );

    Widget trigger = ConstrainedBox(
      constraints: BoxConstraints(minHeight: isDense ? 40 : 48),
      child: Row(
        mainAxisSize: isExpanded ? MainAxisSize.max : MainAxisSize.min,
        children: [
          if (isExpanded) const SizedBox(width: 28),
          Flexible(
            fit: isExpanded ? FlexFit.tight : FlexFit.loose,
            child: Align(
              alignment: alignment,
              child: DefaultTextStyle.merge(
                style: textStyle,
                textAlign: TextAlign.center,
                child: selected?.child ?? hint ?? const SizedBox.shrink(),
              ),
            ),
          ),
          SizedBox(
            width: 28,
            child: IconTheme.merge(
              data: IconThemeData(
                color:
                    iconEnabledColor ??
                    (dark
                        ? MetallicGold.brightGold
                        : MetallicGold.frameTextLight),
                size: 22,
              ),
              child: icon ?? const Icon(Icons.keyboard_arrow_down_rounded),
            ),
          ),
        ],
      ),
    );

    if (label != null && label.isNotEmpty) {
      trigger = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: dark
                  ? MetallicGold.brightGold
                  : MetallicGold.frameTextLight,
            ),
          ),
          trigger,
        ],
      );
    }

    if (_framed) {
      trigger = GoldCard(
        borderRadius: BorderRadius.circular(14),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: trigger,
      );
    }

    return Semantics(
      button: true,
      enabled: _enabled,
      child: PressAnimation(
        enabled: _enabled,
        borderRadius: BorderRadius.circular(14),
        glowColor: MetallicGold.border,
        child: Material(
          color: AppTokens.transparent,
          child: InkWell(
            onTap: _enabled ? () => _open(context) : null,
            splashColor: AppTokens.transparent,
            highlightColor: AppTokens.transparent,
            borderRadius: BorderRadius.circular(14),
            child: trigger,
          ),
        ),
      ),
    );
  }
}

class _GoldDropdownPick<T> {
  const _GoldDropdownPick(this.value);
  final T? value;
}
