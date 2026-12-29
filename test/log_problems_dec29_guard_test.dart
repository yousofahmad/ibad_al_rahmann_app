import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/remote_catalog_cache.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';
import 'package:ibad_al_rahmann/services/notification_log_policy.dart';
import 'package:ibad_al_rahmann/services/notification_service.dart';

void main() {
  test('bundled sounds are not treated as missing downloads', () {
    for (final sound in [
      'default',
      'ibad_al_rahmann_tone',
      'saly_3ala_mo7amad',
      'silent_notif',
      'nafis',
      '12',
    ]) {
      expect(
        NotificationService.isBundledNotificationSound(sound),
        isTrue,
        reason: sound,
      );
    }
    expect(
      NotificationService.isBundledNotificationSound('custom_muezzin_x'),
      isFalse,
    );
    final source = File('lib/services/notification_service.dart')
        .readAsStringSync();
    expect(source, contains('if (!isBundledNotificationSound(soundName))'));
    expect(source, contains('_openWirdBox'));
    expect(source, contains('Hive.init(dir.path)'));
  });

  test('group summary IDs are not misclassified as wird', () {
    expect(NotificationLogPolicy.typeFor(666), 'prayer_notification_summary');
    expect(NotificationLogPolicy.typeFor(667), 'general_notification_summary');
    expect(NotificationLogPolicy.typeFor(100000), 'wird_khatma');
  });

  test('catalog failure backoff grows and caps', () {
    expect(
      RemoteCatalogCache.failureBackoffFor(1),
      const Duration(minutes: 15),
    );
    expect(
      RemoteCatalogCache.failureBackoffFor(2),
      const Duration(minutes: 30),
    );
    expect(RemoteCatalogCache.failureBackoffFor(99), const Duration(hours: 6));
  });

  test('flood dedupe key ignores alarm id and civil date', () {
    final a = AppLogger.dedupeKeyForTesting(
      'NotificationSchedule',
      'event=queued alarm_id=100 type=adhan_Fajr next=2026-12-30',
    );
    final b = AppLogger.dedupeKeyForTesting(
      'NotificationSchedule',
      'event=queued alarm_id=101 type=adhan_Fajr next=2026-12-31',
    );
    expect(a, b);
    final hijriA = AppLogger.dedupeKeyForTesting(
      'PrayerService',
      'event=notification_hijri_fallback civilDate=2026-12-29 source=dar_al_ifta',
    );
    final hijriB = AppLogger.dedupeKeyForTesting(
      'PrayerService',
      'event=notification_hijri_fallback civilDate=2026-12-30 source=dar_al_ifta',
    );
    expect(hijriA, hijriB);
  });

  test('persistent bar defers instead of logging MissingPlugin failure', () {
    final source = File(
      'lib/services/prayer_notification_platform_channel.dart',
    ).readAsStringSync();
    expect(source, contains('persistent_bar_native_sync_requested_v1'));
    expect(source, contains('persistent_bar_update_deferred'));
    expect(source, contains('on MissingPluginException'));
  });
}
