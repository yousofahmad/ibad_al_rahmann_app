import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/services/egyptian_hijri_calendar.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// HIJRI 2027 gap + Dar-primary policy: the bundled Survey table covers
/// 2026 only, and Dar Al-Ifta is PRIMARY for Egypt whenever a fresh value
/// exists for the civil day (it overrides the Survey row); past the end of
/// the loaded table the days of the month are bridged from the latest Dar
/// observation until the new Survey table is published. These tests simulate
/// 2027-01-01 with only the 2026 bundle and assert the missing-table
/// condition is surfaced (value + visible flag + AppLogger event), never
/// silently skipped — and that a 29/30-day month boundary is never guessed.
class _FixtureBundle extends CachingAssetBundle {
  final Map<String, Map<String, int>> dates;
  _FixtureBundle(this.dates);
  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(
    Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          'schemaVersion': 1,
          'source': {
            'name': EgyptianHijriCalendar.sourceName,
            'url': EgyptianHijriCalendar.sourceUrl,
            'city': EgyptianHijriCalendar.city,
          },
          'fetchedAt': '2026-01-01T00:00:00Z',
          'dates': dates,
        }),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calendar = EgyptianHijriCalendar.instance;

  Map<String, int> hijri(int day, int month, [int year = 1447]) => {
    'day': day,
    'month': month,
    'year': year,
  };

  Future<void> configure({
    Map<String, Object> settings = const {},
    Map<String, Map<String, int>>? dates,
  }) async {
    SharedPreferences.setMockInitialValues({
      'hijri_system': 'egyptian',
      ...settings,
    });
    await CacheHelper.init();
    calendar.resetForTesting();
    PrayerService.resetNotificationHijriFallbackForTesting();
    await calendar.initialize(
      bundle: _FixtureBundle(
        dates ??
            {
              '2026-12-30': hijri(21, 6, 1448),
              '2026-12-31': hijri(22, 6, 1448),
            },
      ),
    );
  }

  /// Runs [action] with debugPrint captured. AppLogger.log writes every
  /// event through debugPrint, so the captured lines are the log file's
  /// contents for these tests (AppLogger is never init()ed here).
  List<String> captureLog(void Function() action) {
    final logged = <String>[];
    final previousDebugPrint = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null) logged.add(message);
    };
    try {
      action();
    } finally {
      debugPrint = previousDebugPrint;
    }
    return logged;
  }

  /// A verified Dar Al-Ifta observation for one civil day, as the sync
  /// engine stores it (darSuccessDay + lastDarValue + provenance).
  Map<String, Object> darSettings(
    String day,
    int hDay,
    int hMonth, [
    int hYear = 1448,
  ]) => {
    // The sync engine always writes a 'survey' map (possibly empty);
    // fixtures must match that shape.
    egyptianHijriStateKey: jsonEncode({
      'schemaVersion': 2,
      'survey': <String, dynamic>{},
      'darSuccessDay': day,
      'lastDarValue': {'day': hDay, 'month': hMonth, 'year': hYear},
      'lastDarSourceUrl':
          'https://di107.dar-alifta.org/api/HijriDate?langID=1',
      'lastDarVerifiedAt': '${day}T00:00:00Z',
    }),
  };

  tearDown(() {
    calendar.resetForTesting();
    PrayerService.resetNotificationHijriFallbackForTesting();
  });

  test(
    '2027-01-01 with only the 2026 bundle falls back instead of silently skipping',
    () async {
      await configure();
      final target = DateTime(2027, 1, 1);

      final logged = captureLog(() {
        final first = PrayerService.getNotificationHijriForDate(target);
        expect(first, isNotNull);
        expect(first!.hMonth, inInclusiveRange(1, 12));
        expect(first.hDay, inInclusiveRange(1, 30));
        expect(first.hYear, 1448);
        // Looking the same date up again must not spam the log.
        PrayerService.getNotificationHijriForDate(target);
      });

      expect(PrayerService.notificationHijriFallbackActive, isTrue);
      expect(PrayerService.notificationHijriFallbackSource, 'hijri_library');
      expect(PrayerService.notificationHijriFallbackDate, DateTime(2027, 1, 1));
      final fallbackEvents = logged
          .where((l) => l.contains('event=notification_hijri_fallback'))
          .toList();
      expect(fallbackEvents, hasLength(1));
      expect(fallbackEvents.single, contains('civilDate=2027-01-01'));
      expect(fallbackEvents.single, contains('source=hijri_library'));
    },
  );

  test(
    'a cached Dar Al-Ifta value for the day is preferred over conversion',
    () async {
      await configure(
        settings: {
          egyptianHijriStateKey: jsonEncode({
            'schemaVersion': 2,
            'darSuccessDay': '2027-01-01',
            'lastDarValue': {'day': 23, 'month': 6, 'year': 1448},
            'lastDarSourceUrl':
                'https://di107.dar-alifta.org/api/HijriDate?langID=1',
            'lastDarVerifiedAt': '2027-01-01T00:00:00Z',
          }),
        },
      );

      final logged = captureLog(() {
        final hijriDate = PrayerService.getNotificationHijriForDate(
          DateTime(2027, 1, 1),
        );
        expect(hijriDate, isNotNull);
        expect(hijriDate!.hDay, 23);
        expect(hijriDate.hMonth, 6);
        expect(hijriDate.hYear, 1448);
      });

      expect(PrayerService.notificationHijriFallbackActive, isTrue);
      expect(PrayerService.notificationHijriFallbackSource, 'dar_al_ifta');
      expect(
        logged.any(
          (l) =>
              l.contains('event=notification_hijri_fallback') &&
              l.contains('source=dar_al_ifta'),
        ),
        isTrue,
      );
    },
  );

  test(
    'an official row never falls back, and clears a stale fallback flag',
    () async {
      await configure();
      // First fall back for the missing 2027-01-01 row.
      PrayerService.getNotificationHijriForDate(DateTime(2027, 1, 1));
      expect(PrayerService.notificationHijriFallbackActive, isTrue);

      // An official row for a different date leaves the flag set: the
      // window still contains an approximate date.
      final official = PrayerService.getNotificationHijriForDate(
        DateTime(2026, 12, 31),
      );
      expect(official, isNotNull);
      expect(official!.hDay, 22);
      expect(official.hMonth, 6);
      expect(PrayerService.notificationHijriFallbackActive, isTrue);

      // Once the annual Survey fetch lands and the same civil date has an
      // official row, the flag clears.
      await calendar.initialize(
        bundle: _FixtureBundle({
          '2026-12-31': hijri(22, 6, 1448),
          '2027-01-01': hijri(24, 6, 1448),
        }),
      );
      final nowOfficial = PrayerService.getNotificationHijriForDate(
        DateTime(2027, 1, 1),
      );
      expect(nowOfficial, isNotNull);
      expect(nowOfficial!.hDay, 24);
      expect(PrayerService.notificationHijriFallbackActive, isFalse);
      expect(PrayerService.notificationHijriFallbackSource, isNull);
      expect(PrayerService.notificationHijriFallbackDate, isNull);
    },
  );

  test(
    'a missing row inside the table coverage stays null (never fabricated)',
    () async {
      await configure();
      // 2026-12-29 is a gap inside the loaded table (last row 2026-12-31):
      // the night-boundary inference in isRamadanNightForDate depends on a
      // null here, and a 29/30-day boundary must never be guessed.
      final missing = PrayerService.getNotificationHijriForDate(
        DateTime(2026, 12, 29),
      );
      expect(missing, isNull);
      expect(PrayerService.notificationHijriFallbackActive, isFalse);
    },
  );

  test(
    'Dar Al-Ifta is primary: it overrides a Survey row for the same day',
    () async {
      // Survey says 22 Jumada II for 2026-12-31; Dar says 21 (Survey is
      // wrong at month start). Notifications must follow Dar.
      await configure(settings: darSettings('2026-12-31', 21, 6));

      final logged = captureLog(() {
        final hijriDate = PrayerService.getNotificationHijriForDate(
          DateTime(2026, 12, 31),
        );
        expect(hijriDate, isNotNull);
        expect(hijriDate!.hDay, 21);
        expect(hijriDate.hMonth, 6);
        expect(hijriDate.hYear, 1448);
      });

      expect(PrayerService.notificationHijriFallbackActive, isTrue);
      expect(PrayerService.notificationHijriFallbackSource, 'dar_al_ifta');
      expect(PrayerService.notificationHijriFallbackDate, DateTime(2026, 12, 31));
      expect(
        logged.any(
          (l) =>
              l.contains('event=notification_hijri_fallback') &&
              l.contains('source=dar_al_ifta') &&
              l.contains('civilDate=2026-12-31'),
        ),
        isTrue,
      );
    },
  );

  test(
    'a stale Dar value does not override the Survey row for another day',
    () async {
      // Dar was fetched for 2026-12-30 (day 21); the Survey row for
      // 2026-12-31 (day 22) is the backup and wins for that day.
      await configure(settings: darSettings('2026-12-30', 21, 6));

      final hijriDate = PrayerService.getNotificationHijriForDate(
        DateTime(2026, 12, 31),
      );
      expect(hijriDate, isNotNull);
      expect(hijriDate!.hDay, 22);
      expect(PrayerService.notificationHijriFallbackActive, isFalse);
    },
  );

  test('offline with a Survey row uses the Survey row', () async {
    await configure();
    final hijriDate = PrayerService.getNotificationHijriForDate(
      DateTime(2026, 12, 31),
    );
    expect(hijriDate, isNotNull);
    expect(hijriDate!.hDay, 22);
    expect(PrayerService.notificationHijriFallbackActive, isFalse);
  });

  test('a user confirmation still outranks Dar Al-Ifta', () async {
    final confirmation = EgyptianHijriUserConfirmation(
      anchorDate: DateTime(2026, 12, 31),
      hijri: const EgyptianHijriDate(hDay: 20, hMonth: 6, hYear: 1448),
      confirmedAt: '2026-12-31T00:00:00Z',
    );
    await configure(
      settings: {
        ...darSettings('2026-12-31', 21, 6),
        egyptianHijriConfirmationKey: jsonEncode(confirmation.toJson()),
      },
    );

    final hijriDate = PrayerService.getNotificationHijriForDate(
      DateTime(2026, 12, 31),
    );
    expect(hijriDate, isNotNull);
    // Confirmation (20), not Dar (21) or Survey (22).
    expect(hijriDate!.hDay, 20);
    expect(PrayerService.notificationHijriFallbackActive, isFalse);
  });

  test(
    'bridge continues the month from the latest Dar observation past the table end',
    () async {
      // Table ends 2026-12-31 (day 22); Dar observed day 22 that day.
      await configure(settings: darSettings('2026-12-31', 22, 6));

      final logged = captureLog(() {
        final first = PrayerService.getNotificationHijriForDate(
          DateTime(2027, 1, 1),
        );
        expect(first, isNotNull);
        expect(first!.hDay, 23);
        expect(first.hMonth, 6);
        expect(first.hYear, 1448);
        final second = PrayerService.getNotificationHijriForDate(
          DateTime(2027, 1, 2),
        );
        expect(second, isNotNull);
        expect(second!.hDay, 24);
        // Looking the same date up again (consecutively) must not spam
        // the log.
        PrayerService.getNotificationHijriForDate(DateTime(2027, 1, 2));
      });

      expect(PrayerService.notificationHijriFallbackActive, isTrue);
      expect(PrayerService.notificationHijriFallbackSource, 'dar_bridge');
      expect(PrayerService.notificationHijriFallbackDate, DateTime(2027, 1, 2));
      final bridgeEvents = logged
          .where(
            (l) =>
                l.contains('event=notification_hijri_fallback') &&
                l.contains('source=dar_bridge'),
          )
          .toList();
      expect(bridgeEvents, hasLength(2));
      expect(bridgeEvents[0], contains('civilDate=2027-01-01'));
      expect(bridgeEvents[1], contains('civilDate=2027-01-02'));
    },
  );

  test(
    'bridge works from a stale Dar anchor (midnight run before today’s fetch)',
    () async {
      // Dar was last fetched 2026-12-30 (day 21); at the midnight run
      // today’s Dar value is not cached yet, but the month still bridges.
      await configure(settings: darSettings('2026-12-30', 21, 6));

      final first = PrayerService.getNotificationHijriForDate(
        DateTime(2027, 1, 1),
      );
      expect(first, isNotNull);
      expect(first!.hDay, 23);
      final second = PrayerService.getNotificationHijriForDate(
        DateTime(2027, 1, 2),
      );
      expect(second, isNotNull);
      expect(second!.hDay, 24);
      expect(PrayerService.notificationHijriFallbackSource, 'dar_bridge');
    },
  );

  test(
    'bridge never assumes day 30: a day-29 anchor leaves tomorrow unknown',
    () async {
      await configure(settings: darSettings('2026-12-31', 29, 6));

      final logged = captureLog(() {
        final unknown = PrayerService.getNotificationHijriForDate(
          DateTime(2027, 1, 1),
        );
        expect(unknown, isNull);
      });

      // No guessed date, no flag, no log event: the night inference in
      // isRamadanNightForDate depends on this null.
      expect(PrayerService.notificationHijriFallbackActive, isFalse);
      expect(
        logged.any((l) => l.contains('event=notification_hijri_fallback')),
        isFalse,
      );
    },
  );

  test(
    'bridge rolls to the new month after a day-30 anchor',
    () async {
      // A day-30 observation is certain: the month has 30 days, so the
      // next day is new-month day 1.
      await configure(settings: darSettings('2026-12-31', 30, 6));

      final first = PrayerService.getNotificationHijriForDate(
        DateTime(2027, 1, 1),
      );
      expect(first, isNotNull);
      expect(first!.hDay, 1);
      expect(first.hMonth, 7);
      expect(first.hYear, 1448);
      final second = PrayerService.getNotificationHijriForDate(
        DateTime(2027, 1, 2),
      );
      expect(second, isNotNull);
      expect(second!.hDay, 2);
      expect(second.hMonth, 7);
      expect(PrayerService.notificationHijriFallbackSource, 'dar_bridge');
    },
  );
}
