import 'dart:async';

import 'package:flutter/services.dart';

/// Silent Google Drive access tokens, minted by Android's AccountManager.
///
/// Why this exists: `google_sign_in` 7.x restores the session through
/// Credential Manager, which needs a visible Activity. The hourly background
/// sync runs in an alarm isolate with no Activity, so the plugin's silent
/// restore always returns null there (proven on-device: 10/10 hourly
/// failures in ~20ms). The scope grant from the one foreground sign-in is
/// recorded server-side against the app's Android OAuth client, and the
/// device's Google account can mint a fresh access token for that same
/// grant with no UI — that is what [AccountManager.getAuthToken] does.
///
/// Security notes:
/// * No refresh token is ever stored by the app, and no client secret is
///   involved: the OS holds the account credentials and mints short-lived
///   access tokens. The app only ever holds an access token in memory for
///   one sync run.
/// * Tokens are never logged, persisted, or returned in diagnostics.
/// * `notifyAuthFailure` is false: the call can never pop UI from the
///   background. When interaction is required it fails closed and the
///   caller falls back to the pending-foreground-sync path.
class DriveNativeAuth {
  DriveNativeAuth._();

  static const MethodChannel _channel = MethodChannel(
    'app.ibad_al_rahmann/drive_native_auth',
  );

  /// The Drive scope the app syncs with (appDataFolder only).
  static const String driveAppdataScope =
      'https://www.googleapis.com/auth/drive.appdata';

  static const Duration _defaultTimeout = Duration(seconds: 30);

  /// Why the last [getAccessToken] call returned null, in the native
  /// plugin's own terms (`interaction_required`, `network_error`,
  /// `authenticator_error`, `timeout`, `operation_cancelled`,
  /// `no_token_returned`, `missing_plugin`, ...). Null after a
  /// success. The reason used to be swallowed here, so the app log
  /// could not tell a transient token failure from one needing the
  /// user to sign in again. Never contains the token or account.
  static String? lastFailureReason;

  /// Asks the OS for a fresh Drive appdata access token for [email].
  ///
  /// Returns the token, or null when no token can be minted silently
  /// (no grant, no account on the device, network/authenticator error, the
  /// native plugin missing, or a timeout). Null is a normal answer, not an
  /// exception: the caller falls back to the foreground sign-in path.
  static Future<String?> getAccessToken({
    required String email,
    Duration timeout = _defaultTimeout,
  }) async {
    try {
      final token = await _channel
          .invokeMethod<String>('getDriveAccessToken', {'email': email})
          .timeout(timeout);
      if (token == null || token.isEmpty) {
        lastFailureReason = 'no_token_returned';
        return null;
      }
      lastFailureReason = null;
      return token;
    } on MissingPluginException {
      lastFailureReason = 'missing_plugin';
      return null;
    } on PlatformException catch (e) {
      // Native side sends the reason as the error message
      // (UNAVAILABLE / interaction_required / network_error / ...).
      lastFailureReason = (e.message == null || e.message!.isEmpty)
          ? e.code.toLowerCase()
          : e.message;
      return null;
    } on TimeoutException {
      lastFailureReason = 'timeout';
      return null;
    }
  }

  /// Tells the OS to drop a cached access token (e.g. after a 401), so the
  /// next [getAccessToken] mints a fresh one. Best effort only.
  static Future<void> invalidateAccessToken(
    String token, {
    Duration timeout = _defaultTimeout,
  }) async {
    try {
      await _channel
          .invokeMethod<void>('invalidateDriveAccessToken', {'token': token})
          .timeout(timeout);
    } catch (_) {
      // Best effort only: a stale token simply expires.
    }
  }

  /// Authorization headers for a Drive API call made with [accessToken].
  /// Same shape as `GoogleSignInAuthorizationClient.authorizationHeaders`.
  static Map<String, String> headersForToken(String accessToken) {
    return <String, String>{
      'Authorization': 'Bearer $accessToken',
      'X-Goog-AuthUser': '0',
    };
  }
}
