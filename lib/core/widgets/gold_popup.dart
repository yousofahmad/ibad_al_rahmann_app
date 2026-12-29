import 'dart:async';
import '../../core/theme/app_tokens.dart';

import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';

/// Unified popup + toast system (Yousef, 2026-12-18: «النوافذ اللي
/// بتطلع تعملها للبرنامج كله موحدة زي الصورة، حتى اللي بتطلع في
/// صلاتي»). One shape everywhere — gold gradient frame, warm inner
/// glow, icon medallion, cream title/message, metallic primary +
/// outlined secondary — replacing the 7 parallel mechanisms
/// (AlertDialogs with local backgrounds, green/red snackbars, four
/// top-banner implementations, toastification).
///
/// Rule of use (proposal items 13–15):
/// * [GoldToast] — routine confirmation («تم الحفظ», «تم النسخ»).
/// * [GoldPopup] — a decision, a big achievement (khatma/wird
///   completion), or the result of an important operation.
/// * Silent autosave stays silent (حاسب نفسك); the tasbih target is
///   vibration + counter flash, never a popup interrupting dhikr.
/// * No green/red backgrounds and no emoji: the variant is carried
///   by the medallion icon, danger by the wording.
enum GoldPopupVariant { success, info, celebration, error, confirm }

extension GoldPopupVariantStyle on GoldPopupVariant {
  IconData get icon => switch (this) {
    GoldPopupVariant.success => Icons.check_rounded,
    GoldPopupVariant.info => Icons.info_outline_rounded,
    GoldPopupVariant.celebration => Icons.workspace_premium_outlined,
    GoldPopupVariant.error => Icons.error_outline_rounded,
    GoldPopupVariant.confirm => Icons.help_outline_rounded,
  };

  /// Toast lifetime per variant (proposal item 15).
  Duration get toastDuration => switch (this) {
    GoldPopupVariant.success => const Duration(seconds: 2),
    GoldPopupVariant.info => const Duration(seconds: 3),
    GoldPopupVariant.celebration => const Duration(seconds: 3),
    GoldPopupVariant.error => const Duration(seconds: 4),
    GoldPopupVariant.confirm => const Duration(seconds: 3),
  };
}

/// Double-ring gold medallion holding the variant icon, as in the
/// approved preview.
class GoldMedallion extends StatelessWidget {
  const GoldMedallion({super.key, required this.icon, this.size = 76});

  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ring = dark ? MetallicGold.brightGold : MetallicGold.frameTextLight;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: ring, width: 1.6),
        gradient: RadialGradient(
          center: const Alignment(0, -0.4),
          colors: dark
              ? [
                  MetallicGold.brightGold.withValues(alpha: 0.22),
                  AppTokens.transparent,
                ]
              : [
                  MetallicGold.brightGold.withValues(alpha: 0.30),
                  AppTokens.transparent,
                ],
        ),
      ),
      child: Container(
        margin: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: ring.withValues(alpha: 0.65), width: 1),
        ),
        child: Icon(icon, size: size * 0.48, color: ring),
      ),
    );
  }
}

/// The one popup. Returns the value passed to the pressed action
/// (`true` primary / `false` secondary by default), or null when
/// dismissed by barrier/back.
abstract final class GoldPopup {
  static Future<T?> show<T>(
    BuildContext context, {
    required String title,
    String? message,
    GoldPopupVariant variant = GoldPopupVariant.success,
    IconData? icon,
    String primaryLabel = 'تمام',
    String? secondaryLabel,
    Widget? content,
    bool barrierDismissible = true,
  }) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return showGeneralDialog<T>(
      context: context,
      // Topmost layer always (Yousef 2026-12-18): root navigator,
      // above sheets, dialogs and the bottom nav.
      useRootNavigator: true,
      barrierDismissible: barrierDismissible,
      barrierLabel: title,
      barrierColor: AppTokens.black.withValues(alpha: 0.62),
      transitionDuration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 260),
      transitionBuilder: (context, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.04),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
      pageBuilder: (dialogContext, _, _) => _GoldPopupDialog<T>(
        title: title,
        message: message,
        variant: variant,
        icon: icon,
        primaryLabel: primaryLabel,
        secondaryLabel: secondaryLabel,
        content: content,
      ),
    );
  }

  /// Confirm variant: true = confirmed, false/null = cancelled.
  static Future<bool> confirm(
    BuildContext context, {
    required String title,
    String? message,
    String confirmLabel = 'تأكيد',
    String cancelLabel = 'إلغاء',
    IconData? icon,
  }) async {
    final result = await show<bool>(
      context,
      title: title,
      message: message,
      variant: GoldPopupVariant.confirm,
      icon: icon,
      primaryLabel: confirmLabel,
      secondaryLabel: cancelLabel,
    );
    return result ?? false;
  }
}

class _GoldPopupDialog<T> extends StatelessWidget {
  const _GoldPopupDialog({
    required this.title,
    required this.message,
    required this.variant,
    required this.icon,
    required this.primaryLabel,
    required this.secondaryLabel,
    required this.content,
  });

  final String title;
  final String? message;
  final GoldPopupVariant variant;
  final IconData? icon;
  final String primaryLabel;
  final String? secondaryLabel;
  final Widget? content;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = dark ? MetallicGold.cream : AppTokens.darkCardWarm;
    final messageColor = dark
        ? MetallicGold.cream.withValues(alpha: 0.78)
        : AppTokens.mutedGoldOnLight;
    return Dialog(
      backgroundColor: AppTokens.transparent,
      surfaceTintColor: AppTokens.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: GoldCard(
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GoldMedallion(icon: icon ?? variant.icon),
                const SizedBox(height: 18),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: titleColor,
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    height: 1.35,
                  ),
                ),
                if (message != null && message!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    message!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: messageColor,
                      fontSize: 15,
                      height: 1.55,
                    ),
                  ),
                ],
                if (content != null) ...[
                  const SizedBox(height: 16),
                  Flexible(child: SingleChildScrollView(child: content)),
                ],
                const SizedBox(height: 22),
                Row(
                  children: [
                    Expanded(
                      child: MetallicButton(
                        onPressed: () => Navigator.of(context).pop(true as T),
                        child: Text(primaryLabel),
                      ),
                    ),
                    if (secondaryLabel != null) ...[
                      const SizedBox(width: 12),
                      Expanded(
                        child: MetallicOutlinedButton(
                          onPressed: () =>
                              Navigator.of(context).pop(false as T),
                          child: Text(secondaryLabel!),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Drop-in replacement for the old [AlertDialog] sites (Yousef,
/// 2026-12-20: «صلحهم»): same title/content/actions contract and
/// button behaviour, rendered as the unified gold popup — metallic
/// frame, inner glow, medallion. Legacy background/shape arguments
/// are accepted and ignored so call sites keep their logic untouched.
/// Mushaf dialogs are the exception and stay on the Mushaf theme.
class GoldAlertDialog extends StatelessWidget {
  const GoldAlertDialog({
    super.key,
    this.title,
    this.content,
    this.actions,
    this.scrollable = false,
    this.titlePadding,
    this.contentPadding,
    this.actionsPadding,
    this.insetPadding,
    this.backgroundColor,
    this.surfaceTintColor,
    this.shape,
    this.icon,
  });

  final Widget? title;
  final Widget? content;
  final List<Widget>? actions;
  final bool scrollable;
  final EdgeInsetsGeometry? titlePadding;
  final EdgeInsetsGeometry? contentPadding;
  final EdgeInsetsGeometry? actionsPadding;
  final EdgeInsets? insetPadding;
  final Color? backgroundColor;
  final Color? surfaceTintColor;
  final ShapeBorder? shape;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = dark ? MetallicGold.cream : AppTokens.darkCardWarm;
    final contentColor = dark
        ? MetallicGold.cream.withValues(alpha: 0.88)
        : AppTokens.warmBlack;
    final media = MediaQuery.of(context);
    return Dialog(
      backgroundColor: AppTokens.transparent,
      surfaceTintColor: AppTokens.transparent,
      elevation: 0,
      insetPadding:
          insetPadding ??
          const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 460,
          maxHeight: media.size.height * 0.86,
        ),
        child: GoldCard(
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (title != null)
                  Padding(
                    padding: titlePadding ?? EdgeInsets.zero,
                    child: Row(
                      children: [
                        GoldMedallion(
                          icon: icon ?? Icons.info_outline_rounded,
                          size: 46,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: DefaultTextStyle.merge(
                            style: TextStyle(
                              color: titleColor,
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              height: 1.35,
                            ),
                            child: title!,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (content != null) ...[
                  const SizedBox(height: 16),
                  Flexible(
                    child: Padding(
                      padding: contentPadding ?? EdgeInsets.zero,
                      child: DefaultTextStyle.merge(
                        style: TextStyle(
                          color: contentColor,
                          fontSize: 15,
                          height: 1.5,
                        ),
                        child: scrollable
                            ? SingleChildScrollView(child: content)
                            : content!,
                      ),
                    ),
                  ),
                ],
                if (actions != null && actions!.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Padding(
                    padding: actionsPadding ?? EdgeInsets.zero,
                    child: OverflowBar(
                      alignment: MainAxisAlignment.end,
                      spacing: 10,
                      overflowSpacing: 10,
                      children: actions!,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The one bottom confirmation bar (preview item 3): warm-black /
/// cream body, gold frame, medallion icon, optional action
/// («تراجع»). One visible at a time; the same [key] replaces the
/// current toast, an error interrupts a success, and lifetimes are
/// unified per variant (undo actions get 5s).
abstract final class GoldToast {
  static OverlayEntry? _entry;
  static Timer? _timer;
  static String? _currentKey;
  static GoldPopupVariant? _currentVariant;

  static void show(
    BuildContext context,
    String message, {
    GoldPopupVariant variant = GoldPopupVariant.success,
    IconData? icon,
    String? actionLabel,
    VoidCallback? onAction,
    String? key,
    Duration? duration,
  }) {
    // Root overlay = topmost layer, above modal sheets/dialogs/nav.
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    showOnOverlay(
      overlay,
      message,
      variant: variant,
      icon: icon,
      actionLabel: actionLabel,
      onAction: onAction,
      key: key,
      duration: duration,
      reduceMotion: MediaQuery.disableAnimationsOf(context),
      bottomInset: MediaQuery.viewPaddingOf(context).bottom,
    );
  }

  /// Shows on a previously captured root [overlay] — for callers whose
  /// own context dies before the toast (sheet popped after an await).
  /// Capturing `Navigator.of(context).context` does NOT work here: the
  /// overlay lives inside the navigator, so it is not an ancestor of
  /// that context and the toast would silently never appear.
  static void showOnOverlay(
    OverlayState overlay,
    String message, {
    GoldPopupVariant variant = GoldPopupVariant.success,
    IconData? icon,
    String? actionLabel,
    VoidCallback? onAction,
    String? key,
    Duration? duration,
    bool reduceMotion = false,
    double bottomInset = 0,
  }) {
    // An error cuts through a routine success; anything else
    // replaces what is showing (same-key or not) so messages never
    // stack or queue up stale.
    final effectiveKey = key ?? message;
    _dismiss(immediate: true);
    _currentKey = effectiveKey;
    _currentVariant = variant;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) => _GoldToastBar(
        message: message,
        variant: variant,
        icon: icon,
        actionLabel: actionLabel,
        reduceMotion: reduceMotion,
        bottomInset: bottomInset,
        onAction: onAction == null
            ? null
            : () {
                _dismiss(immediate: true);
                onAction();
              },
        onDismiss: () => _dismiss(),
      ),
    );
    _entry = entry;
    overlay.insert(entry);
    _timer = Timer(
      duration ??
          (actionLabel != null
              ? const Duration(seconds: 5)
              : variant.toastDuration),
      () {
        if (_currentKey == effectiveKey) _dismiss();
      },
    );
  }

  static void _dismiss({bool immediate = false}) {
    _timer?.cancel();
    _timer = null;
    _entry?.remove();
    _entry = null;
    _currentKey = null;
    _currentVariant = null;
  }

  /// Visible for tests / diagnostics.
  static bool get isShowing => _entry != null;
  static GoldPopupVariant? get currentVariant => _currentVariant;
}

class _GoldToastBar extends StatefulWidget {
  const _GoldToastBar({
    required this.message,
    required this.variant,
    required this.icon,
    required this.actionLabel,
    required this.onAction,
    required this.onDismiss,
    required this.reduceMotion,
    required this.bottomInset,
  });

  final String message;
  final GoldPopupVariant variant;
  final IconData? icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback onDismiss;
  final bool reduceMotion;
  final double bottomInset;

  @override
  State<_GoldToastBar> createState() => _GoldToastBarState();
}

class _GoldToastBarState extends State<_GoldToastBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 260),
  )..forward();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final textColor = dark ? MetallicGold.cream : AppTokens.darkCardWarm;
    final curved = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    return Positioned(
      left: 16,
      right: 16,
      bottom: 20 + widget.bottomInset,
      child: SafeArea(
        top: false,
        child: FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.35),
              end: Offset.zero,
            ).animate(curved),
            child: Material(
              color: AppTokens.transparent,
              child: GoldCard(
                borderRadius: BorderRadius.circular(16),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      GoldMedallion(
                        icon: widget.icon ?? widget.variant.icon,
                        size: 40,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          widget.message,
                          style: TextStyle(
                            color: textColor,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            height: 1.4,
                          ),
                        ),
                      ),
                      if (widget.actionLabel != null) ...[
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: widget.onAction,
                          child: Text(
                            widget.actionLabel!,
                            style: TextStyle(
                              color:
                                  Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? MetallicGold.brightGold
                                  : MetallicGold.frameTextLight,
                              fontWeight: FontWeight.w800,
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
      ),
    );
  }
}
