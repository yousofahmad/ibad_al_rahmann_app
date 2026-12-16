import 'package:flutter/material.dart';

/// Metallic gold button recipe measured from the Laz2a website's live
/// CSS (`.btn-metallic-gold`), approved by Yousef 2026-12-17
/// («ده حلو ومعقول»): a 135° diagonal gradient whose two near-white
/// sheen stops between gold stops are what make it read as polished
/// metal instead of flat yellow. See AI_RULES Rule 36.
abstract final class MetallicGold {
  /// Laz2a gradient stops, in order.
  static const List<Color> stops = [
    Color(0xFFBF953F),
    Color(0xFFFCF6BA),
    Color(0xFFB38728),
    Color(0xFFFBF5B7),
    Color(0xFFAA771C),
  ];

  /// 1px frame colour from the same recipe.
  static const Color border = Color(0xFFC9A84C);

  /// Dark text on the gradient (contrast ≥4.5:1 on every stop;
  /// worst stop #AA771C measures 4.67:1).
  static const Color onGold = Color(0xFF0F1520);

  /// Pressed glow (`rgba(201,168,76,.5)` on Laz2a hover).
  static const Color glow = Color(0x80C9A84C);

  /// Bright gold text for the secondary (black + frame) button in
  /// dark mode; light mode uses a darkened gold for contrast.
  static const Color frameTextDark = Color(0xFFF1D488);
  static const Color frameTextLight = Color(0xFF7A5514);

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
  }) : child = label;

  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final Widget child;
  final Widget? icon;
  final ButtonStyle? style;
  final FocusNode? focusNode;
  final bool autofocus;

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
        const EdgeInsets.symmetric(horizontal: 24, vertical: 12);
    final minimumSize = style?.minimumSize?.resolve(states);
    final fixedSize = style?.fixedSize?.resolve(states);
    final shape =
        style?.shape?.resolve(states) ??
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
    final radius = shape is RoundedRectangleBorder
        ? shape.borderRadius
        : BorderRadius.circular(16);
    final styleText = style?.textStyle?.resolve(states);
    final textStyle =
        (styleText ?? theme.textTheme.labelLarge ?? const TextStyle()).copyWith(
          color: enabled
              ? MetallicGold.onGold
              : theme.colorScheme.onSurface.withValues(alpha: 0.45),
          fontWeight: styleText?.fontWeight ?? FontWeight.w800,
        );
    final elevation = style?.elevation?.resolve(states) ?? 2;

    final dark = theme.brightness == Brightness.dark;
    final decoration = BoxDecoration(
      gradient: enabled ? MetallicGold.gradient(pressed: _pressed) : null,
      color: enabled
          ? null
          : (dark ? const Color(0xFF3A352C) : const Color(0xFFE3DED2)),
      borderRadius: radius,
      border: Border.all(
        color: enabled
            ? MetallicGold.border
            : MetallicGold.border.withValues(alpha: 0.35),
      ),
      boxShadow: enabled && elevation > 0
          ? [
              BoxShadow(
                color: _pressed
                    ? MetallicGold.glow
                    : MetallicGold.border.withValues(alpha: 0.30),
                blurRadius: _pressed ? 18 : 10,
                offset: const Offset(0, 3),
              ),
            ]
          : null,
    );

    Widget content = widget.child;
    if (widget.icon != null) {
      content = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          widget.icon!,
          const SizedBox(width: 8),
          Flexible(child: content),
        ],
      );
    }

    return Semantics(
      button: true,
      enabled: enabled,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: _finite(fixedSize?.width ?? minimumSize?.width) ?? 0,
          minHeight: _finite(fixedSize?.height ?? minimumSize?.height) ?? 48,
          maxWidth: _finite(fixedSize?.width) ?? double.infinity,
          maxHeight: _finite(fixedSize?.height) ?? double.infinity,
        ),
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
              splashColor: MetallicGold.onGold.withValues(alpha: 0.14),
              highlightColor: Colors.black.withValues(alpha: 0.06),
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
                              Colors.white.withValues(alpha: 0),
                              Colors.white.withValues(alpha: 0.6),
                              Colors.white.withValues(alpha: 0),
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
                      child: DefaultTextStyle.merge(
                        style: textStyle,
                        child: IconTheme.merge(
                          data: IconThemeData(color: textStyle.color, size: 20),
                          child: content,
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
    );
  }
}

/// Secondary button: black fill (cream in light mode) inside a
/// metallic gold gradient frame, gold text — the frame Yousef
/// picked as the nicest element of the earlier previews.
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
        const EdgeInsets.symmetric(horizontal: 24, vertical: 12);
    final minimumSize = style?.minimumSize?.resolve(states);
    final fixedSize = style?.fixedSize?.resolve(states);
    final shape =
        style?.shape?.resolve(states) ??
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
    final radius = shape is RoundedRectangleBorder
        ? shape.borderRadius
        : BorderRadius.circular(16);
    final fg = !enabled
        ? theme.colorScheme.onSurface.withValues(alpha: 0.45)
        : (dark ? MetallicGold.frameTextDark : MetallicGold.frameTextLight);
    final styleText = style?.textStyle?.resolve(states);
    final textStyle =
        (styleText ?? theme.textTheme.labelLarge ?? const TextStyle()).copyWith(
          color: fg,
          fontWeight: styleText?.fontWeight ?? FontWeight.w700,
        );

    Widget content = widget.child;
    if (widget.icon != null) {
      content = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          widget.icon!,
          const SizedBox(width: 8),
          Flexible(child: content),
        ],
      );
    }

    return Semantics(
      button: true,
      enabled: enabled,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: _finite(fixedSize?.width ?? minimumSize?.width) ?? 0,
          minHeight: _finite(fixedSize?.height ?? minimumSize?.height) ?? 48,
          maxWidth: _finite(fixedSize?.width) ?? double.infinity,
          maxHeight: _finite(fixedSize?.height) ?? double.infinity,
        ),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.all(1.5),
          decoration: BoxDecoration(
            gradient: enabled ? MetallicGold.frameGradient : null,
            color: enabled ? null : MetallicGold.border.withValues(alpha: 0.35),
            borderRadius: radius,
            boxShadow: enabled && _pressed
                ? const [BoxShadow(color: MetallicGold.glow, blurRadius: 16)]
                : null,
          ),
          child: Material(
            color: dark ? const Color(0xFF0B0803) : const Color(0xFFFFF9EC),
            borderRadius: radius,
            child: InkWell(
              onTap: widget.onPressed,
              onTapDown: enabled
                  ? (_) => setState(() => _pressed = true)
                  : null,
              onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
              onTapCancel: enabled
                  ? () => setState(() => _pressed = false)
                  : null,
              borderRadius: radius.resolve(Directionality.of(context)),
              splashColor: MetallicGold.border.withValues(alpha: 0.18),
              child: Padding(
                padding: _centredPadding(padding, Directionality.of(context)),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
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
          ),
        ),
      ),
    );
  }
}
