import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';

/// Legacy alert entry points, rewired to the unified [GoldToast]
/// (Yousef 2026-12-18) so every caller gets the one gold shape.
class AlertHelper {
  static void showWarningAlert(
    BuildContext context, {
    required String message,
  }) => GoldToast.show(
    context,
    message,
    variant: GoldPopupVariant.info,
    icon: Icons.warning_amber_rounded,
  );

  static void showErrorAlert(BuildContext context, {required String message}) =>
      GoldToast.show(context, message, variant: GoldPopupVariant.error);

  static void showSuccessAlert(
    BuildContext context, {
    required String message,
  }) => GoldToast.show(context, message);
}
