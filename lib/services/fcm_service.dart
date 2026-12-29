import 'dart:async';
import 'dart:ui';

import 'package:flutter/widgets.dart';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import '../core/helpers/cache_helper.dart';
import '../firebase_options.dart';
import 'notification_service.dart';
import 'app_logger.dart';

/// Notification messages in the background are displayed by Firebase/Android.
/// Do not display them again here, which would create duplicate notifications.
/// Firebase must be initialized in this isolate before any Firebase API is
/// touched (documented FCM requirement for background/data messages).
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await CacheHelper.init();
  await AppLogger.init();
  final receivedAt = DateTime.now();
  AppLogger.logEvent('FCM', 'background_message_received', {
    'messageId': message.messageId ?? 'none',
    'hasNotification': message.notification != null,
    'hasData': message.data.isNotEmpty,
    'announcementsEnabled': FCMService.announcementsEnabled,
    'sentTime': message.sentTime?.toIso8601String() ?? 'none',
    'receivedAt': receivedAt.toIso8601String(),
    'driftMs': message.sentTime == null
        ? -1
        : receivedAt.difference(message.sentTime!).inMilliseconds,
    'collapseKey': message.collapseKey ?? 'none',
    'from': message.from ?? 'none',
  });
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
    // Notification payloads are displayed by the system; data-only
    // announcements would otherwise vanish in background/killed state.
    if (message.notification == null) {
      await FCMService.handleForegroundMessage(message);
    } else {
      AppLogger.logEvent('FCM', 'background_notification_delegated_to_system', {
        'messageId': message.messageId ?? 'none',
        'announcementsEnabled': FCMService.announcementsEnabled,
        'channelId': message.notification?.android?.channelId ?? 'default',
        'sentTime': message.sentTime?.toIso8601String() ?? 'none',
        'receivedAt': receivedAt.toIso8601String(),
        'driftMs': message.sentTime == null
            ? -1
            : receivedAt.difference(message.sentTime!).inMilliseconds,
        'reason': FCMService.announcementsEnabled
            ? 'notification_payload_system_display'
            : 'announcements_opted_out_system_payload_unavoidable',
      });
    }
  } catch (e, stack) {
    AppLogger.logFailure('FCM', 'background_message_failed', e, stack);
  } finally {
    await AppLogger.flushAndWait();
  }
}

class FCMService {
  /// Case 45: general announcements (topic all_users) are opt-out.
  /// Default ON; the settings switch writes this pref and calls
  /// [setAnnouncementsEnabled] to (un)subscribe immediately.
  static const String announcementsPrefKey = 'announcements_enabled';
  static const String announcementsTopic = 'all_users';

  static bool get announcementsEnabled {
    try {
      return CacheHelper.prefs.getBool(announcementsPrefKey) ?? true;
    } catch (e, stack) {
      AppLogger.logFailure('FCM', 'announcements_pref_read_failed', e, stack);
      return true;
    }
  }

  static Future<void> setAnnouncementsEnabled(bool enabled) async {
    await CacheHelper.prefs.setBool(announcementsPrefKey, enabled);
    try {
      if (Firebase.apps.isEmpty) {
        AppLogger.logEvent('FCM', 'announcements_toggle_skipped', {
          'enabled': enabled,
          'reason': 'firebase_not_initialized',
        });
        return;
      }
      if (enabled) {
        await _messaging.subscribeToTopic(announcementsTopic);
      } else {
        await _messaging.unsubscribeFromTopic(announcementsTopic);
      }
      AppLogger.logEvent('FCM', 'announcements_toggled', {'enabled': enabled});
    } catch (e, stack) {
      AppLogger.logFailure('FCM', 'announcements_toggle_failed', e, stack);
    }
  }

  static FirebaseMessaging get _messaging => FirebaseMessaging.instance;
  static bool _initialized = false;
  static StreamSubscription<RemoteMessage>? _foregroundSubscription;
  static StreamSubscription<RemoteMessage>? _openedSubscription;

  static String _payload(RemoteMessage message) {
    final payload = message.data['payload'];
    return payload is String && payload.isNotEmpty ? payload : 'home';
  }

  static void _openMessage(
    RemoteMessage message, {
    String source = 'opened_app',
  }) {
    AppLogger.logEvent('FCM', 'message_opened', {
      'messageId': message.messageId ?? 'none',
      'payload': _payload(message),
      'source': source,
      'sentTime': message.sentTime?.toIso8601String() ?? 'none',
    });
    NotificationService.onNotificationTap.value = null;
    NotificationService.onNotificationTap.value = _payload(message);
  }

  /// Kept separate from Firebase initialization so local rendering is testable.
  static Future<void> handleForegroundMessage(RemoteMessage message) async {
    // Case 45: opted out of announcements — drop, never display.
    // (Background notification payloads are stopped by unsubscribing
    // from the topic; this covers data/foreground delivery.)
    if (!announcementsEnabled) {
      AppLogger.logEvent('FCM', 'message_skipped', {
        'messageId': message.messageId ?? 'none',
        'reason': 'announcements_opted_out',
      });
      return;
    }
    final title = message.notification?.title ?? message.data['title'];
    final body = message.notification?.body ?? message.data['body'];
    if ((title is! String || title.trim().isEmpty) &&
        (body is! String || body.trim().isEmpty)) {
      AppLogger.logEvent('FCM', 'message_skipped', {
        'messageId': message.messageId ?? 'none',
        'reason': 'empty_title_and_body',
      });
      return;
    }
    final receivedAt = DateTime.now();
    AppLogger.logEvent('FCM', 'message_received', {
      'messageId': message.messageId ?? 'none',
      'type': 'fcm_announcement',
      'sentTime': message.sentTime?.toIso8601String() ?? 'none',
      'receivedAt': receivedAt.toIso8601String(),
      'driftMs': message.sentTime == null
          ? -1
          : receivedAt.difference(message.sentTime!).inMilliseconds,
      'collapseKey': message.collapseKey ?? 'none',
    });
    final result = await NotificationService.showImmediateNotification(
      title: title is String && title.trim().isNotEmpty ? title : 'عباد الرحمن',
      body: body is String ? body : '',
      payload: _payload(message),
      soundName: 'default',
      type: 'fcm_announcement',
      messageId: message.messageId,
    );
    AppLogger.logEvent('FCM', 'message_display_result', {
      'messageId': message.messageId ?? 'none',
      ...result,
    });
  }

  static Future<void> init() async {
    if (_initialized) {
      AppLogger.logEvent('FCM', 'init_skipped', {
        'reason': 'already_initialized',
        'registrationMode': 'topic_only',
      });
      return;
    }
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
        unawaited(
          handleForegroundMessage(message).catchError((
            Object e,
            StackTrace stack,
          ) {
            AppLogger.logFailure('FCM', 'message_failed', e, stack, {
              'messageId': message.messageId ?? 'none',
            });
          }),
        );
      });
      _openedSubscription = FirebaseMessaging.onMessageOpenedApp.listen(
        _openMessage,
      );
      final initial = await _messaging.getInitialMessage();
      if (initial != null) _openMessage(initial, source: 'initial');
      // Case 45: respect the opt-out across restarts — subscribe only
      // when announcements are on, otherwise make sure we are out.
      try {
        if (announcementsEnabled) {
          await _messaging.subscribeToTopic(announcementsTopic);
          AppLogger.logEvent('FCM', 'topic_subscribed', {
            'topic': announcementsTopic,
            'reason': 'init',
            'registrationMode': 'topic_only',
          });
        } else {
          await _messaging.unsubscribeFromTopic(announcementsTopic);
          AppLogger.logEvent('FCM', 'topic_unsubscribed', {
            'topic': announcementsTopic,
            'reason': 'init_opted_out',
            'registrationMode': 'topic_only',
          });
        }
      } catch (e, stack) {
        AppLogger.logFailure(
          'FCM',
          announcementsEnabled
              ? 'topic_subscribe_failed'
              : 'topic_unsubscribe_failed',
          e,
          stack,
        );
      }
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
