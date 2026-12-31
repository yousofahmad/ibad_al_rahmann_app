import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';

/// Gate for automatic downloaded-resource updates (Yousef, 2026-12-31):
///
/// * Never download an update on mobile data without asking first —
///   a popup offers «حدّث دلوقتي» or «ذكّرني بعدين» (later = the next
///   app open asks again; nothing downloads silently).
/// * The old copy is deleted only after the new one is in place,
///   unless there is not enough free space for both — then the user
///   is told and the old copy is deleted first to make room.
abstract final class ResourceUpdateGate {
  static const _channel = MethodChannel('app.ibad_al_rahmann/resource_update');

  /// Set from main() so the gate can show popups from background
  /// auto-update paths that have no BuildContext of their own.
  static BuildContext? Function()? contextProvider;

  static bool? _mobileDataDecision;
  static Future<bool>? _mobileDataAsk;

  /// True when an automatic update may download now. Wi-Fi/unmetered
  /// always may; metered asks once per session.
  static Future<bool> allowAutoDownload(String label) async {
    final metered = await _isMetered();
    if (!metered) return true;
    if (_mobileDataDecision != null) return _mobileDataDecision!;
    _mobileDataAsk ??= _askMobileData(label);
    final decision = await _mobileDataAsk!;
    _mobileDataAsk = null;
    // Only a yes is remembered for the session; «ذكّرني بعدين» asks
    // again on the next update check instead of blocking forever.
    if (decision) _mobileDataDecision = true;
    return decision;
  }

  static Future<bool> _askMobileData(String label) async {
    final context = contextProvider?.call();
    if (context == null || !context.mounted) {
      AppLogger.logEvent('ResourceUpdate', 'mobile_data_deferred', {
        'label': label,
        'reason': 'no_context',
      });
      return false;
    }
    final yes = await GoldPopup.confirm(
      context,
      title: 'تحديث على بيانات الموبايل؟',
      message:
          'في تحديث لـ$label. انت على بيانات الموبايل دلوقتي، '
          'نحدّث دلوقتي ولا نذكّرك بعدين لما تبقى على واي فاي؟',
      confirmLabel: 'حدّث دلوقتي',
      cancelLabel: 'ذكّرني بعدين',
      icon: Icons.system_update_rounded,
    );
    AppLogger.logEvent('ResourceUpdate', 'mobile_data_decision', {
      'label': label,
      'update_now': yes,
    });
    return yes;
  }

  static Future<bool> _isMetered() async {
    try {
      final result = await _channel.invokeMapMethod<String, Object?>(
        'networkState',
      );
      return result?['metered'] == true;
    } catch (_) {
      // Unknown network (channel missing): do not silently spend the
      // user's mobile data — treat as metered and ask.
      return true;
    }
  }

  static Future<int?> _freeBytes() async {
    try {
      return await _channel.invokeMethod<int>('freeBytes');
    } catch (_) {
      return null;
    }
  }

  static Future<int> directoryBytes(Directory dir) async {
    var total = 0;
    if (!await dir.exists()) return 0;
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        try {
          total += await entity.length();
        } catch (_) {}
      }
    }
    return total;
  }

  /// Makes room for an update of [neededBytes] replacing [oldDir].
  ///
  /// Enough free space: returns true and the old copy stays until the
  /// caller has the new one in place, then deletes it
  /// ([logOldDeletedAfterUpdate]).
  /// Not enough for both, but enough once the old copy goes: tells
  /// the user, deletes the old copy first, returns true.
  /// Not enough either way: returns false, nothing is deleted.
  static Future<bool> prepareSpace({
    required String label,
    required int neededBytes,
    required Directory oldDir,
  }) async {
    final free = await _freeBytes();
    if (free == null || neededBytes <= 0) return true;
    if (free >= neededBytes) return true;
    final oldBytes = await directoryBytes(oldDir);
    if (free + oldBytes < neededBytes) {
      AppLogger.logEvent('ResourceUpdate', 'space_insufficient', {
        'label': label,
        'free_bytes': free,
        'needed_bytes': neededBytes,
        'old_bytes': oldBytes,
      });
      await _notify(
        'مفيش مساحة كفاية لتحديث $label حتى بعد حذف النسخة القديمة. '
        'فضّي مساحة وحاول تاني.',
      );
      return false;
    }
    AppLogger.logEvent('ResourceUpdate', 'old_deleted_first_for_space', {
      'label': label,
      'free_bytes': free,
      'needed_bytes': neededBytes,
      'old_bytes': oldBytes,
    });
    await _notify(
      'المساحة مش مكفية النسختين مع بعض، فهنحذف نسخة $label القديمة '
      'الأول عشان ننزّل الجديدة.',
    );
    if (await oldDir.exists()) await oldDir.delete(recursive: true);
    return true;
  }

  static void logOldDeletedAfterUpdate(String label) {
    AppLogger.logEvent('ResourceUpdate', 'old_deleted_after_update', {
      'label': label,
    });
  }

  static Future<void> _notify(String message) async {
    final context = contextProvider?.call();
    if (context == null || !context.mounted) return;
    await GoldPopup.show<void>(
      context,
      title: 'تحديث الموارد',
      message: message,
      variant: GoldPopupVariant.info,
      icon: Icons.storage_rounded,
    );
  }
}
