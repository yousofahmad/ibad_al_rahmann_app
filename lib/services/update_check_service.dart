import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/helpers/cache_helper.dart';
import '../core/widgets/gold_popup.dart';
import 'app_logger.dart';

/// Case 52: dismissible update check.
///
/// No in_app_update dependency (it would break the offline pub get);
/// instead Firebase Remote Config carries:
///   latest_version_code (int)   — Play versionCode of the newest build
///   latest_version_name (string, optional, shown in the popup)
///   update_store_url    (string, optional; defaults to the Play page)
/// When Remote Config is unset/unreachable the check silently does
/// nothing. Dismissing remembers that version code, so the popup
/// never nags twice for the same release.
abstract final class UpdateCheckService {
  static const String _dismissedPrefKey = 'update_dismissed_version_code';
  static bool _checkedThisSession = false;

  static Future<void> checkAndShow(BuildContext context) async {
    if (_checkedThisSession) return;
    _checkedThisSession = true;
    try {
      if (Firebase.apps.isEmpty) return;
      final remoteConfig = FirebaseRemoteConfig.instance;
      await remoteConfig.setConfigSettings(
        RemoteConfigSettings(
          fetchTimeout: const Duration(seconds: 10),
          minimumFetchInterval: const Duration(hours: 6),
        ),
      );
      await remoteConfig.setDefaults(const {
        'latest_version_code': 0,
        'latest_version_name': '',
        'update_store_url': '',
      });
      await remoteConfig.fetchAndActivate();

      final latestCode = remoteConfig.getInt('latest_version_code');
      if (latestCode <= 0) return;
      final info = await PackageInfo.fromPlatform();
      final currentCode = int.tryParse(info.buildNumber) ?? 0;
      final dismissed = CacheHelper.prefs.getInt(_dismissedPrefKey) ?? 0;
      AppLogger.logEvent('UpdateCheck', 'checked', {
        'current': currentCode,
        'latest': latestCode,
        'dismissed': dismissed,
      });
      if (latestCode <= currentCode || latestCode <= dismissed) return;
      if (!context.mounted) return;

      final latestName = remoteConfig.getString('latest_version_name');
      final storeUrl = remoteConfig.getString('update_store_url');
      final url = storeUrl.isNotEmpty
          ? storeUrl
          : 'https://play.google.com/store/apps/details?id=${info.packageName}';

      final open = await GoldPopup.show<bool>(
        context,
        title: 'في تحديث جديد',
        message: latestName.isNotEmpty
            ? 'إصدار $latestName بقى متاح على المتجر. حدّث عشان توصلك أحدث المميزات والإصلاحات.'
            : 'في إصدار أحدث من عباد الرحمن على المتجر. حدّث عشان توصلك أحدث المميزات والإصلاحات.',
        variant: GoldPopupVariant.info,
        icon: Icons.system_update_rounded,
        primaryLabel: 'حدّث دلوقتي',
        secondaryLabel: 'بعدين',
      );
      if (open == true) {
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      } else {
        // Dismissible: never ask again for this version.
        await CacheHelper.prefs.setInt(_dismissedPrefKey, latestCode);
      }
    } catch (e, stack) {
      AppLogger.logFailure('UpdateCheck', 'check_failed', e, stack);
    }
  }
}
