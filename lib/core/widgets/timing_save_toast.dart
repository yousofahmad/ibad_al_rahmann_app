import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';

/// Shows «جاري حفظ الاختيارات…» on the root overlay while a
/// notification-timing save rebuilds the schedules in the
/// background, then replaces it with the truthful outcome.
///
/// The overlay is captured before the settings page/sheet pops, so
/// the saving state is visible after leaving the page — never while
/// the user is still adjusting values on it.
abstract final class TimingSaveToast {
  static const String _key = 'notification_timing_save';

  static void run(
    BuildContext context,
    Future<void> Function() save, {
    String savingMessage = 'جاري حفظ الاختيارات وتحديث التنبيهات…',
    String savedMessage = 'تم حفظ الاختيارات وتحديث التنبيهات',
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) {
      unawaited(_runWithoutOverlay(save));
      return;
    }
    runOnOverlay(
      overlay,
      save,
      savingMessage: savingMessage,
      savedMessage: savedMessage,
      reduceMotion: MediaQuery.disableAnimationsOf(context),
      bottomInset: MediaQuery.viewPaddingOf(context).bottom,
    );
  }

  static void runOnOverlay(
    OverlayState overlay,
    Future<void> Function() save, {
    String savingMessage = 'جاري حفظ الاختيارات وتحديث التنبيهات…',
    String savedMessage = 'تم حفظ الاختيارات وتحديث التنبيهات',
    bool reduceMotion = false,
    double bottomInset = 0,
  }) {
    GoldToast.showOnOverlay(
      overlay,
      savingMessage,
      variant: GoldPopupVariant.info,
      icon: Icons.sync_rounded,
      key: _key,
      // Long enough for a full Dart + native rebuild; replaced by
      // the outcome toast as soon as the save settles.
      duration: const Duration(seconds: 30),
      reduceMotion: reduceMotion,
      bottomInset: bottomInset,
    );
    unawaited(() async {
      try {
        await save();
        GoldToast.showOnOverlay(
          overlay,
          savedMessage,
          key: _key,
          reduceMotion: reduceMotion,
          bottomInset: bottomInset,
        );
      } catch (error, stack) {
        AppLogger.logFailure('TimingSave', 'timing_save_failed', error, stack);
        GoldToast.showOnOverlay(
          overlay,
          'تعذّر تحديث التنبيهات، افتح التطبيق وحاول مرة أخرى',
          variant: GoldPopupVariant.error,
          key: _key,
          reduceMotion: reduceMotion,
          bottomInset: bottomInset,
        );
      }
    }());
  }

  static Future<void> _runWithoutOverlay(Future<void> Function() save) async {
    try {
      await save();
    } catch (error, stack) {
      AppLogger.logFailure('TimingSave', 'timing_save_failed', error, stack);
    }
  }
}
