import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../firebase_options.dart';
import 'notification_service.dart';
import 'app_logger.dart';

/// Notification messages in the background are displayed by Firebase/Android.
/// Do not display them again here, which would create duplicate notifications.
/// Firebase must be initialized in this isolate before any Firebase API is
/// touched (documented FCM requirement for background/data messages).
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  }
  debugPrint('FCM background message: ${message.messageId}');
  // Notification payloads are displayed by the system; data-only
  // announcements would otherwise vanish in background/killed state.
  if (message.notification == null) {
    await FCMService.handleForegroundMessage(message);
  }
}

class FCMService {
  static FirebaseMessaging get _messaging => FirebaseMessaging.instance;
  static bool _initialized = false;
  static StreamSubscription<RemoteMessage>? _foregroundSubscription;
  static StreamSubscription<RemoteMessage>? _openedSubscription;

  static String _payload(RemoteMessage message) {
    final payload = message.data['payload'];
    return payload is String && payload.isNotEmpty ? payload : 'home';
  }

  static void _openMessage(RemoteMessage message) {
    NotificationService.onNotificationTap.value = null;
    NotificationService.onNotificationTap.value = _payload(message);
  }

  /// Kept separate from Firebase initialization so local rendering is testable.
  static Future<void> handleForegroundMessage(RemoteMessage message) async {
    final title = message.notification?.title ?? message.data['title'];
    final body = message.notification?.body ?? message.data['body'];
    if ((title is! String || title.trim().isEmpty) &&
        (body is! String || body.trim().isEmpty)) {
      return;
    }
    AppLogger.logEvent('NotificationFired', 'fcm_foreground', {
      'type': 'fcm',
      'title': title is String ? title : 'عباد الرحمن',
      'at': DateTime.now().toIso8601String(),
      'sound': 'default',
    });
    await NotificationService.showImmediateNotification(
      title: title is String && title.trim().isNotEmpty ? title : 'عباد الرحمن',
      body: body is String ? body : '',
      payload: _payload(message),
      soundName: 'default',
    );
  }

  static Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      // FCMService.init is the first Firebase touch in the main isolate
      // (RemoteConfigService.init is a no-op and PrayerService no longer
      // initializes Firebase in the foreground), so initialize here or
      // FirebaseMessaging.instance throws [core/no-app] (2026-12-20 log).
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      FirebaseMessaging.onBackgroundMessage(
        _firebaseMessagingBackgroundHandler,
      );
      final settings = await _messaging
          .requestPermission(alert: true, badge: true, sound: true)
          .timeout(
            const Duration(seconds: 5),
            onTimeout: () => _messaging.getNotificationSettings(),
          );
      AppLogger.logEvent('Permissions', 'permission_request_result', {
        'permission': 'fcmNotification',
        'status': settings.authorizationStatus.name,
      });
      _foregroundSubscription = FirebaseMessaging.onMessage.listen((message) {
        unawaited(handleForegroundMessage(message));
      });
      _openedSubscription = FirebaseMessaging.onMessageOpenedApp.listen(
        _openMessage,
      );
      final initial = await _messaging.getInitialMessage();
      if (initial != null) _openMessage(initial);
      await _messaging.subscribeToTopic('all_users').catchError((
        Object e,
        StackTrace stack,
      ) {
        AppLogger.logFailure('FCM', 'topic_subscribe_failed', e, stack);
      });
    } catch (e, stack) {
      AppLogger.logFailure('FCM', 'init_failed', e, stack);
      await _foregroundSubscription?.cancel();
      await _openedSubscription?.cancel();
      _foregroundSubscription = null;
      _openedSubscription = null;
      _initialized = false;
    }
  }
}
