import 'package:flutter/material.dart';

import '../core/helpers/cache_helper.dart';
import 'app_logger.dart';

/// Case 51: resume where the user left off.
///
/// Persists the last home tab plus a WHITELISTED screen descriptor
/// (named routes only — arbitrary pushed pages are never restored, so
/// a half-finished form or a dialog can never resurrect). Splash
/// restores tab + whitelisted screen and logs what it restored.
/// The forced home reset stays only for the Recents-swipe case
/// (HomeNavigationReset, sent by native when a fresh MainActivity is
/// created in a surviving engine) — a normal resume never resets.
abstract final class ResumeStateService {
  static const String tabPrefKey = 'last_home_tab_index';
  static const String screenPrefKey = 'resume_screen_descriptor';
  static const int homeTabCount = 6;

  /// Route names safe to restore cold. Push sites must pass
  /// `RouteSettings(name: ...)` with one of these names.
  static const Set<String> whitelistedScreens = {
    '/settings',
    '/prayer_alarms',
    '/permissions',
  };

  static int get lastHomeTab {
    try {
      final tab = CacheHelper.prefs.getInt(tabPrefKey) ?? 0;
      return tab.clamp(0, homeTabCount - 1);
    } catch (_) {
      return 0;
    }
  }

  static String? get lastScreen {
    try {
      final name = CacheHelper.prefs.getString(screenPrefKey);
      return whitelistedScreens.contains(name) ? name : null;
    } catch (_) {
      return null;
    }
  }

  static void recordRoute(Route<dynamic>? route) {
    final name = route?.settings.name;
    try {
      if (name != null && whitelistedScreens.contains(name)) {
        CacheHelper.prefs.setString(screenPrefKey, name);
      } else if (route?.isFirst ?? false) {
        // Back at the root (home): nothing above it to restore.
        CacheHelper.prefs.remove(screenPrefKey);
      }
    } catch (_) {}
  }

  static void logRestored({required int tab, String? screen}) {
    AppLogger.logEvent('Resume', 'state_restored', {
      'tab': tab,
      'screen': screen ?? 'none',
    });
  }
}

/// NavigatorObserver feeding [ResumeStateService.recordRoute].
class ResumeRouteObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    ResumeStateService.recordRoute(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    ResumeStateService.recordRoute(previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    ResumeStateService.recordRoute(newRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    ResumeStateService.recordRoute(previousRoute);
  }
}
