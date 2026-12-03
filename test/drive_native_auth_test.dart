import 'dart:async';

import 'package:drive_native_auth/drive_native_auth.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Tests for the native silent-token wrapper (packages/drive_native_auth).
///
/// These cover the Dart side of the background-sync fix: after one
/// foreground sign-in, the hourly background sync asks AccountManager for a
/// fresh Drive access token with no UI. The Kotlin side cannot be compiled
/// in this VM (no Android SDK) — it is verified by building on device.
///
/// `_getDriveApi` itself is private and cannot be unit-tested directly; its
/// wiring is verified by `flutter analyze` + the on-device test.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('app.ibad_al_rahmann/drive_native_auth');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  void mockHandler(Future<Object?> Function(MethodCall call) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, handler);
  }

  test('headersForToken builds the same shape as the plugin headers', () {
    final headers = DriveNativeAuth.headersForToken('tok_123');
    expect(headers, <String, String>{
      'Authorization': 'Bearer tok_123',
      'X-Goog-AuthUser': '0',
    });
  });

  test('getAccessToken returns the native token and passes the email', () async {
    Object? seenEmail;
    mockHandler((call) async {
      expect(call.method, 'getDriveAccessToken');
      seenEmail = (call.arguments as Map)['email'];
      return 'native_tok';
    });

    final token = await DriveNativeAuth.getAccessToken(
      email: 'user@example.com',
    );
    expect(token, 'native_tok');
    expect(seenEmail, 'user@example.com');
  });

  test('getAccessToken returns null when the native side returns null', () async {
    mockHandler((_) async => null);
    expect(
      await DriveNativeAuth.getAccessToken(email: 'user@example.com'),
      isNull,
    );
  });

  test('getAccessToken returns null when the native side reports unavailable',
      () async {
    mockHandler((_) async {
      throw PlatformException(
        code: 'UNAVAILABLE',
        message: 'interaction_required',
      );
    });
    expect(
      await DriveNativeAuth.getAccessToken(email: 'user@example.com'),
      isNull,
    );
  });

  test(
      'getAccessToken returns null when the plugin is not registered in the isolate',
      () async {
    // No mock handler: the channel is unregistered, so the call throws
    // MissingPluginException — exactly what a background engine without the
    // plugin in GeneratedPluginRegistrant would do. The sync must fall back
    // (pending-foreground-sync), not crash.
    expect(
      await DriveNativeAuth.getAccessToken(email: 'user@example.com'),
      isNull,
    );
  });

  test('getAccessToken returns null on timeout instead of hanging the sync',
      () async {
    mockHandler((_) => Completer<String>().future);
    expect(
      await DriveNativeAuth.getAccessToken(
        email: 'user@example.com',
        timeout: const Duration(milliseconds: 50),
      ),
      isNull,
    );
  });

  test('invalidateAccessToken forwards the token and swallows errors',
      () async {
    Object? seenMethod;
    Object? seenToken;
    mockHandler((call) async {
      seenMethod = call.method;
      seenToken = (call.arguments as Map)['token'];
      throw PlatformException(code: 'UNAVAILABLE');
    });

    await DriveNativeAuth.invalidateAccessToken('stale_tok');
    expect(seenMethod, 'invalidateDriveAccessToken');
    expect(seenToken, 'stale_tok');
  });
}
