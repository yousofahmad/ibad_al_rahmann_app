import 'package:flutter/services.dart';

/// Shared SYSTEM_ALERT_WINDOW ("draw over other apps") permission.
///
/// The Nekhtem ayah overlay and the صلاتي overlay use the SAME system
/// permission: it is granted once per app, not once per feature. So if
/// صلاتي already granted it, [isGranted] returns true here too and
/// [request] must never be called — the settings UI shows the overlay as
/// enabled instead of asking again.
///
/// Both methods go through the existing native channel
/// (`app.ibad_al_rahmann/native_notifications`), reusing the exact
/// `checkOverlayPermission` / `requestOverlayPermission` flow صلاتي uses
/// (BackgroundMethodChannelPlugin: `Settings.canDrawOverlays` +
/// `ACTION_MANAGE_OVERLAY_PERMISSION`). No new native permission request
/// is introduced.
class OverlayPermissionService {
  static const MethodChannel _channel = MethodChannel(
    'app.ibad_al_rahmann/native_notifications',
  );

  /// Whether the app may currently draw overlays (shared with صلاتي).
  /// Returns false when the check itself fails, so the UI offers the
  /// enable button instead of claiming a permission that may not exist.
  static Future<bool> isGranted() async {
    try {
      return await _channel.invokeMethod<bool>('checkOverlayPermission') ??
          false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Opens the system "Draw over other apps" settings screen for this app
  /// (the user grants it there — Android has no direct runtime prompt for
  /// this permission). Returns true when the settings screen was launched.
  /// Callers must re-check [isGranted] when the app resumes, because the
  /// user may take any amount of time in Settings.
  static Future<bool> request() async {
    try {
      await _channel.invokeMethod<void>('requestOverlayPermission');
      return true;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }
}
