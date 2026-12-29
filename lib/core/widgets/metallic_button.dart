import 'package:flutter/material.dart';
import '../../core/theme/app_tokens.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:ibad_al_rahmann/core/widgets/press_animation.dart';

/// Metallic gold button recipe measured from the Laz2a website's live
/// CSS (`.btn-metallic-gold`), approved by Yousef 2026-12-17
/// («ده حلو ومعقول»): a 135° diagonal gradient whose two near-white
/// sheen stops between gold stops are what make it read as polished
/// metal instead of flat yellow. See AI_RULES Rule 36.
abstract final class MetallicGold {
  /// Laz2a gradient stops, in order.
  static const List<Color> stops = [
    AppTokens.goldMetal1,
    AppTokens.goldPale,
    AppTokens.goldDeep,
    AppTokens.goldPaleSoft,
    AppTokens.goldMetal2,
  ];

  /// 1px frame colour from the same recipe.
  static const Color border = AppTokens.goldFrame;

  /// Dark text on the gradient (contrast ≥4.5:1 on every stop;
  /// worst stop #AA771C measures 4.67:1).
  static const Color onGold = AppTokens.inkOnGold;

  /// Pressed glow (`rgba(201,168,76,.5)` on Laz2a hover).
  static const Color glow = AppTokens.frameAlpha;

  /// Cream text for the secondary (black + bright-gold frame)
  /// button / unselected chip in dark mode; light mode uses a
  /// darkened gold for contrast on the cream fill.
  static const Color cream = AppTokens.cream;
  static const Color frameTextDark = cream;
  static const Color frameTextLight = AppTokens.goldOnLight;

  /// Bright gold for outlines / selected-state accents on black
  /// (the frame gradient's light stop family, never flat tan).
  static const Color brightGold = AppTokens.goldBright;

  /// Warm-black container fill (dialogs/cards/tonal surfaces in
  /// dark mode) — replaces every tan container colour.
  static const Color warmBlack = AppTokens.darkSurfaceWarm;

  /// The 135° diagonal gradient. [pressed] shifts the gradient the
  /// way Laz2a shifts `background-position` on hover/press.
  static LinearGradient gradient({bool pressed = false}) {
    return LinearGradient(
      colors: stops,
      begin: pressed ? const Alignment(-0.6, -1) : Alignment.topLeft,
      end: pressed ? const Alignment(1, 0.6) : Alignment.bottomRight,
    );
  }

  /// Gradient for the secondary button's metallic frame.
  static const LinearGradient frameGradient = LinearGradient(
    colors: stops,
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

/// Metallic RED recipe (Yousef 2026-12-23): the wird delete
/// button keeps its red meaning but in the same polished-metal
/// finish as the gold button beside it — sheen stops between red
/// stops, dark text (worst stop #E53935 = 4.6:1 on #200404).
abstract final class MetallicRed {
  static const List<Color> stops = [
    AppTokens.redBright,
    AppTokens.onErrorContainerDark,
    AppTokens.redSoft,
    AppTokens.errorContainerLight,
    AppTokens.redBright,
  ];
  static const Color border = AppTokens.redDeep;
  static const Color onRed = AppTokens.errorInk;
  static const Color glow = AppTokens.errorAlphaStrong;
  static LinearGradient gradient({bool pressed = false}) {
    return LinearGradient(
      colors: stops,
      begin: pressed ? const Alignment(-0.6, -1) : Alignment.topLeft,
      end: pressed ? const Alignment(1, 0.6) : Alignment.bottomRight,
    );
  }
}

enum MetallicButtonVariant { gold, red }

/// Primary button: Laz2a metallic gold gradient fill, dark bold
/// text, 1px gold frame, inset top highlight, soft shadow; pressed
/// shifts the gradient, darkens slightly and glows gold; disabled
/// is muted grey-gold.
///
/// Accepts a Material [ButtonStyle] (e.g. an existing
/// `ElevatedButton.styleFrom(...)`) and honours its padding,
/// minimum/fixed size, shape, text style (size/weight/family —
/// colour is forced to [MetallicGold.onGold] for contrast) and
/// elevation. Background/foreground colours in the style are
/// ignored: the gradient is the identity.
class MetallicButton extends StatefulWidget {
  const MetallicButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.style,
    this.onLongPress,
    this.focusNode,
    this.autofocus = false,
    this.variant = MetallicButtonVariant.gold,
  }) : icon = null;

  const MetallicButton.icon({
    super.key,
    required this.onPressed,
    required Widget this.icon,
    required Widget label,
    this.style,
    this.onLongPress,
    this.focusNode,
    this.autofocus = false,
    this.variant = MetallicButtonVariant.gold,
  }) : child = label;

  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final Widget child;
  final Widget? icon;
  final ButtonStyle? style;
  final FocusNode? focusNode;
  final bool autofocus;
  final MetallicButtonVariant variant;

  @override
  State<MetallicButton> createState() => _MetallicButtonState();
}

double? _finite(double? value) =>
    (value == null || value.isInfinite) ? null : value;

/// Padding normalised so the label stays exactly centred: a
/// migrated style with asymmetric horizontal padding must not
/// shift the label off-centre (Yousef 2026-12-17 — labels sat
/// shifted right). Both sides take the larger inset, so the
/// minimum breathing room the style asked for is preserved.
EdgeInsets _centredPadding(EdgeInsetsGeometry padding, TextDirection dir) {
  final resolved = padding.resolve(dir);
  final horizontal = resolved.left > resolved.right
      ? resolved.left
      : resolved.right;
  return EdgeInsets.fromLTRB(
    horizontal,
    resolved.top,
    horizontal,
    resolved.bottom,
  );
}

/// A button/chip label NEVER wraps (Yousef screenshot 2026-12-17:
/// «مشاركة» broke into مشارك/ة inside a half-dialog-width metallic
/// button). A [Text] label is cloned with `maxLines: 1` +
/// `softWrap: false` and its colour forced to [fg] (an explicit
/// label colour must not defeat the dark-on-gold / cream-on-black
/// system); the caller wraps the result in a scale-down [FittedBox]
/// so a narrow button shrinks the one line instead of wrapping or
/// truncating it. Non-Text labels pass through unchanged.
Widget oneLineLabel(Widget child, Color fg) {
  if (child is! Text) return child;
  final style = (child.style ?? const TextStyle()).copyWith(color: fg);
  if (child.textSpan != null) {
    return Text.rich(
      child.textSpan!,
      key: child.key,
      style: style,
      strutStyle: child.strutStyle,
      textAlign: TextAlign.center,
      textDirection: child.textDirection,
      locale: child.locale,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      textScaler: child.textScaler,
      maxLines: 1,
      semanticsLabel: child.semanticsLabel,
      textWidthBasis: child.textWidthBasis,
      textHeightBehavior: child.textHeightBehavior,
      selectionColor: child.selectionColor,
    );
  }
  return Text(
    child.data ?? '',
    key: child.key,
    style: style,
    strutStyle: child.strutStyle,
    textAlign: TextAlign.center,
    textDirection: child.textDirection,
    locale: child.locale,
    softWrap: false,
    overflow: TextOverflow.ellipsis,
    textScaler: child.textScaler,
    maxLines: 1,
    semanticsLabel: child.semanticsLabel,
    textWidthBasis: child.textWidthBasis,
    textHeightBehavior: child.textHeightBehavior,
    selectionColor: child.selectionColor,
  );
}

/// Icon + one-line label as one centred group. No [Flexible]: the
/// group sits inside a scale-down [FittedBox], which passes
/// unbounded width — a flex child there would throw, and flex is
/// what let the label wrap instead of the group scaling.
Widget _iconLabelGroup(Widget? icon, Widget label, Color fg) {
  final text = oneLineLabel(label, fg);
  if (icon == null) return text;
  return Row(
    mainAxisSize: MainAxisSize.min,
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      IconTheme.merge(
        data: IconThemeData(color: fg, size: 20),
        child: icon,
      ),
      const SizedBox(width: 8),
      text,
    ],
  );
}

class _MetallicButtonState extends State<MetallicButton> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = widget.onPressed != null;
    final style = widget.style;
    const states = <WidgetState>{};
    final padding =
        style?.padding?.resolve(states) ??
        const EdgeInsets.symmetric(horizontal: 16, vertical: 12);
    final minimumSize = style?.minimumSize?.resolve(states);
    final fixedSize = style?.fixedSize?.resolve(states);
    final shape =
        style?.shape?.resolve(states) ??
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
    final radius = shape is RoundedRectangleBorder
        ? shape.borderRadius
        : BorderRadius.circular(16);
    final dark = theme.brightness == Brightness.dark;
    final isRed = widget.variant == MetallicButtonVariant.red;
    final styleText = style?.textStyle?.resolve(states);
    final textStyle =
        (styleText ?? theme.textTheme.labelLarge ?? const TextStyle()).copyWith(
          color: enabled
              ? (isRed ? MetallicRed.onRed : MetallicGold.onGold)
              : (dark ? AppTokens.goldCream : AppTokens.mutedGoldOnLight),
          fontWeight: styleText?.fontWeight ?? FontWeight.w800,
        );
    final elevation = style?.elevation?.resolve(states) ?? 2;

    final decoration = BoxDecoration(
      gradient: enabled
          ? (isRed
                ? MetallicRed.gradient(pressed: _pressed)
                : MetallicGold.gradient(pressed: _pressed))
          : null,
      color: enabled
          ? null
          : (dark ? AppTokens.darkSurfaceWarm : AppTokens.goldContainerLight),
      borderRadius: radius,
      border: Border.all(
        color: enabled
            ? (isRed ? MetallicRed.border : MetallicGold.border)
            : MetallicGold.border.withValues(alpha: 0.35),
      ),
      boxShadow: enabled && elevation > 0
          ? [
              BoxShadow(
                color: _pressed
                    ? (isRed ? MetallicRed.glow : MetallicGold.glow)
                    : (isRed ? MetallicRed.border : MetallicGold.border)
                          .withValues(alpha: 0.30),
                blurRadius: _pressed ? 18 : 10,
                offset: const Offset(0, 3),
              ),
            ]
          : null,
    );

    final content = _iconLabelGroup(
      widget.icon,
      widget.child,
      textStyle.color!,
    );

    return Semantics(
      button: true,
      enabled: enabled,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          // 64dp floor (Material minimum) so a short label still
          // gets an adequate tap target; a tighter parent wins.
          minWidth: _finite(fixedSize?.width ?? minimumSize?.width) ?? 64,
          minHeight: _finite(fixedSize?.height ?? minimumSize?.height) ?? 48,
          maxWidth: _finite(fixedSize?.width) ?? double.infinity,
          maxHeight: _finite(fixedSize?.height) ?? double.infinity,
        ),
        child: PressAnimation(
          enabled: enabled,
          borderRadius: radius.resolve(Directionality.of(context)),
          glowColor: isRed ? MetallicRed.border : MetallicGold.border,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            decoration: decoration,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: widget.onPressed,
                onLongPress: widget.onLongPress,
                onTapDown: enabled ? (_) => _setPressed(true) : null,
                onTapUp: enabled ? (_) => _setPressed(false) : null,
                onTapCancel: enabled ? () => _setPressed(false) : null,
                focusNode: widget.focusNode,
                autofocus: widget.autofocus,
                borderRadius: radius.resolve(Directionality.of(context)),
                splashColor: AppTokens.transparent,
                highlightColor: AppTokens.transparent,
                // alignment: center is load-bearing — Stack defaults
                // to topStart, which pinned the shrink-wrapped label
                // to the right edge in RTL whenever the button was
                // wider than its label (Yousef 2026-12-17).
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // Inset top highlight (Laz2a: inset 0 1px 2px
                    // rgba(255,255,255,.6)).
                    if (enabled)
                      PositionedDirectional(
                        start: 10,
                        end: 10,
                        top: 1,
                        child: Container(
                          height: 1.5,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                AppTokens.white.withValues(alpha: 0),
                                AppTokens.white.withValues(alpha: 0.6),
                                AppTokens.white.withValues(alpha: 0),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(1),
                          ),
                        ),
                      ),
                    Padding(
                      padding: _centredPadding(
                        padding,
                        Directionality.of(context),
                      ),
                      child: Center(
                        widthFactor: 1,
                        heightFactor: 1,
                        // One line, always: shrink to fit a narrow
                        // button instead of wrapping the label.
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: DefaultTextStyle.merge(
                            style: textStyle,
                            child: IconTheme.merge(
                              data: IconThemeData(
                                color: textStyle.color,
                                size: 20,
                              ),
                              child: content,
                            ),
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

/// Secondary button: black fill (cream in light mode) inside a
/// metallic gold gradient frame, gold text — the frame Yousef
/// picked as the nicest element of the earlier previews. Inner
/// illumination like the عبادة cards, NO sheen sweep; pressing
/// lights it up from inside (Yousef 2026-12-19).
class MetallicOutlinedButton extends StatefulWidget {
  const MetallicOutlinedButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.style,
  }) : icon = null;

  const MetallicOutlinedButton.icon({
    super.key,
    required this.onPressed,
    required Widget this.icon,
    required Widget label,
    this.style,
  }) : child = label;

  final VoidCallback? onPressed;
  final Widget child;
  final Widget? icon;
  final ButtonStyle? style;

  @override
  State<MetallicOutlinedButton> createState() => _MetallicOutlinedButtonState();
}

class _MetallicOutlinedButtonState extends State<MetallicOutlinedButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final enabled = widget.onPressed != null;
    final style = widget.style;
    const states = <WidgetState>{};
    final padding =
        style?.padding?.resolve(states) ??
        const EdgeInsets.symmetric(horizontal: 16, vertical: 12);
    final minimumSize = style?.minimumSize?.resolve(states);
    final fixedSize = style?.fixedSize?.resolve(states);
    final shape =
        style?.shape?.resolve(states) ??
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
    final radius = shape is RoundedRectangleBorder
        ? shape.borderRadius
        : BorderRadius.circular(16);
    final fg = !enabled
        ? dark
              ? AppTokens.goldCream
              : AppTokens.mutedGoldOnLight
        : (dark ? MetallicGold.frameTextDark : MetallicGold.frameTextLight);
    final styleText = style?.textStyle?.resolve(states);
    final textStyle =
        (styleText ?? theme.textTheme.labelLarge ?? const TextStyle()).copyWith(
          color: fg,
          fontWeight: styleText?.fontWeight ?? FontWeight.w700,
        );

    final content = _iconLabelGroup(widget.icon, widget.child, fg);

    return Semantics(
      button: true,
      enabled: enabled,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: _finite(fixedSize?.width ?? minimumSize?.width) ?? 64,
          minHeight: _finite(fixedSize?.height ?? minimumSize?.height) ?? 48,
          maxWidth: _finite(fixedSize?.width) ?? double.infinity,
          maxHeight: _finite(fixedSize?.height) ?? double.infinity,
        ),
        child: PressAnimation(
          enabled: enabled,
          sheenEnabled: false,
          borderRadius: radius.resolve(Directionality.of(context)),
          glowColor: MetallicGold.border,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.all(1.5),
            decoration: BoxDecoration(
              gradient: enabled ? MetallicGold.frameGradient : null,
              color: enabled
                  ? null
                  : MetallicGold.border.withValues(alpha: 0.35),
              borderRadius: radius,
              boxShadow: enabled && _pressed
                  ? const [BoxShadow(color: MetallicGold.glow, blurRadius: 16)]
                  : null,
            ),
            child: Material(
              color: dark ? AppTokens.black : AppTokens.creamLight,
              borderRadius: radius,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: widget.onPressed,
                onTapDown: enabled
                    ? (_) => setState(() => _pressed = true)
                    : null,
                onTapUp: enabled
                    ? (_) => setState(() => _pressed = false)
                    : null,
                onTapCancel: enabled
                    ? () => setState(() => _pressed = false)
                    : null,
                borderRadius: radius.resolve(Directionality.of(context)),
                splashColor: AppTokens.transparent,
                highlightColor: AppTokens.transparent,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // Inner illumination (عبادة-card light), brightening
                    // while pressed — lights up, no sheen sweep.
                    if (enabled)
                      Positioned.fill(
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 160),
                          opacity: _pressed ? 1 : 0.55,
                          child: GoldInnerGlow(
                            intensity: _pressed ? 1.9 : 1,
                            borderRadius: radius,
                          ),
                        ),
                      ),
                    Padding(
                      padding: _centredPadding(
                        padding,
                        Directionality.of(context),
                      ),
                      child: Center(
                        widthFactor: 1,
                        heightFactor: 1,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: DefaultTextStyle.merge(
                            style: textStyle,
                            child: IconTheme.merge(
                              data: IconThemeData(color: fg, size: 20),
                              child: content,
                            ),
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

/// Selectable chip in the metallic system (Yousef 2026-12-17):
/// selected = metallic gold gradient + dark bold text;
/// unselected = black (cream in light mode) inside a bright-gold
/// outline + cream text. Material [ChoiceChip]/[FilterChip] cannot
/// carry a gradient, and their `selectedColor` overrides were the
/// flat-tan fills in the wird share dialog screenshot — use this
/// instead of a Material chip anywhere outside the Mushaf/azkar
/// readers. The label is one line, always (see [oneLineLabel]).
class MetallicChip extends StatelessWidget {
  const MetallicChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
    this.icon,
    this.labelStyle,
    this.padding,
    this.borderRadius,
    this.vertical = false,
    this.showCheckmark = false,
  });

  final Widget label;
  final bool selected;

  /// Called with the new selected value; null disables the chip.
  final ValueChanged<bool>? onSelected;
  final Widget? icon;
  final TextStyle? labelStyle;
  final EdgeInsetsGeometry? padding;
  final BorderRadiusGeometry? borderRadius;

  /// Icon above the label (the wird share dialog's format tiles)
  /// instead of beside it.
  final bool vertical;
  final bool showCheckmark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final enabled = onSelected != null;
    final fg = selected
        ? MetallicGold.onGold
        : (dark ? MetallicGold.cream : MetallicGold.frameTextLight);
    final radius = borderRadius ?? BorderRadius.circular(20);
    final style =
        (labelStyle ?? theme.textTheme.labelLarge ?? const TextStyle())
            .copyWith(
              color: fg,
              fontWeight: selected
                  ? FontWeight.w800
                  : (labelStyle?.fontWeight ?? FontWeight.w600),
            );

    final labelWidget = oneLineLabel(label, fg);
    final Widget content;
    if (vertical) {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[icon!, const SizedBox(height: 8)],
          labelWidget,
        ],
      );
    } else {
      content = Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (showCheckmark && selected) ...[
            const Icon(Icons.check, size: 16),
            const SizedBox(width: 4),
          ],
          if (icon != null) ...[icon!, const SizedBox(width: 6)],
          labelWidget,
        ],
      );
    }

    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      child: Opacity(
        opacity: enabled ? 1 : 0.8,
        child: PressAnimation(
          enabled: enabled,
          borderRadius: radius.resolve(Directionality.of(context)),
          glowColor: MetallicGold.border,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.fastOutSlowIn,
            constraints: const BoxConstraints(minHeight: 36),
            decoration: BoxDecoration(
              gradient: selected ? MetallicGold.gradient() : null,
              color: selected
                  ? null
                  : (dark ? AppTokens.black : AppTokens.creamLight),
              borderRadius: radius,
              border: Border.all(
                color: selected
                    ? MetallicGold.border
                    : (dark ? MetallicGold.brightGold : MetallicGold.border),
                width: 1.2,
              ),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: enabled ? () => onSelected!(!selected) : null,
                borderRadius: radius.resolve(Directionality.of(context)),
                splashColor: AppTokens.transparent,
                highlightColor: AppTokens.transparent,
                child: Padding(
                  padding:
                      padding ??
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: DefaultTextStyle.merge(
                        style: style,
                        child: IconTheme.merge(
                          data: IconThemeData(color: fg, size: 20),
                          child: content,
                        ),
                      ),
                    ),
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

/// Segmented control in the metallic system: the selected segment
/// is the metallic gold gradient with dark bold text, the rest are
/// black (cream in light) with a bright-gold outline and cream
/// text. Drop-in for single-select Material [SegmentedButton]
/// (same [ButtonSegment] list); Material's flat
/// `selectedBackgroundColor` was rendering flat tan. Labels are
/// one line, always.
class MetallicSegmentedButton<T> extends StatelessWidget {
  const MetallicSegmentedButton({
    super.key,
    required this.segments,
    required this.selected,
    required this.onSelectionChanged,
    this.textStyle,
  });

  final List<ButtonSegment<T>> segments;
  final Set<T> selected;
  final ValueChanged<Set<T>>? onSelectionChanged;
  final TextStyle? textStyle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final enabled = onSelectionChanged != null;
    return Opacity(
      opacity: enabled ? 1 : 0.8,
      child: Row(
        children: [
          for (var i = 0; i < segments.length; i++)
            Expanded(child: _segment(context, i, dark, enabled)),
        ],
      ),
    );
  }

  Widget _segment(BuildContext context, int i, bool dark, bool enabled) {
    final segment = segments[i];
    final isSelected = selected.contains(segment.value);
    final fg = isSelected
        ? MetallicGold.onGold
        : (dark ? MetallicGold.cream : MetallicGold.frameTextLight);
    final radius = BorderRadiusDirectional.only(
      topStart: i == 0 ? const Radius.circular(12) : Radius.zero,
      bottomStart: i == 0 ? const Radius.circular(12) : Radius.zero,
      topEnd: i == segments.length - 1
          ? const Radius.circular(12)
          : Radius.zero,
      bottomEnd: i == segments.length - 1
          ? const Radius.circular(12)
          : Radius.zero,
    );
    final style =
        (textStyle ??
                Theme.of(context).textTheme.labelLarge ??
                const TextStyle())
            .copyWith(
              color: fg,
              fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
            );
    return Semantics(
      button: true,
      selected: isSelected,
      enabled: enabled && segment.enabled,
      child: PressAnimation(
        enabled: enabled && segment.enabled,
        borderRadius: radius.resolve(Directionality.of(context)),
        glowColor: MetallicGold.border,
        pressedScale: 0.98,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.fastOutSlowIn,
          constraints: const BoxConstraints(minHeight: 48),
          decoration: BoxDecoration(
            gradient: isSelected ? MetallicGold.gradient() : null,
            color: isSelected
                ? null
                : (dark ? AppTokens.black : AppTokens.creamLight),
            borderRadius: radius,
            border: Border.all(
              color: dark ? MetallicGold.brightGold : MetallicGold.border,
              width: 1.2,
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: enabled && segment.enabled
                  ? () => onSelectionChanged!({segment.value})
                  : null,
              borderRadius: radius.resolve(Directionality.of(context)),
              splashColor: AppTokens.transparent,
              highlightColor: AppTokens.transparent,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 10,
                ),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: DefaultTextStyle.merge(
                      style: style,
                      child: IconTheme.merge(
                        data: IconThemeData(color: fg, size: 18),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (segment.icon != null) ...[
                              segment.icon!,
                              const SizedBox(width: 6),
                            ],
                            if (segment.label != null)
                              oneLineLabel(segment.label!, fg),
                          ],
                        ),
                      ),
                    ),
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
