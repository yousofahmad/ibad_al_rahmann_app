import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/services/custom_reminder_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Raddid #6: custom reminders up to 12/day.
///
/// Covers the pure/Dart side: cap enforcement, persistence round-trip,
/// corrupt-entry tolerance, slot → alarm-id mapping, delete frees a slot,
/// and the native calls rescheduleAll makes (scheduleAlarm per enabled
/// reminder, cancelAlarms for all 12 slots first).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('app.ibad_al_rahmann/native_notifications');
  final calls = <MethodCall>[];

  setUp(() async {
    calls.clear();
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Future<CustomReminder> addOne(int hour) async {
    final added = await CustomReminderService.addReminder(
      label: 'ذكر $hour',
      hour: hour,
      minute: 0,
    );
    expect(added, isNotNull);
    return added!;
  }

  test('alarm ids map slot i to 10000 + i', () {
    expect(CustomReminderService.alarmIdForSlot(0), 10000);
    expect(CustomReminderService.alarmIdForSlot(11), 10011);
    expect(CustomReminderService.allAlarmIds.length, 12);
    expect(CustomReminderService.allAlarmIds.toSet().length, 12);
    // No overlap with the neighbouring reserved ids.
    expect(CustomReminderService.allAlarmIds.contains(9999), isFalse);
    expect(CustomReminderService.allAlarmIds.contains(99999), isFalse);
  });

  test('cap: 12 reminders allowed, 13th rejected', () async {
    for (var i = 0; i < 12; i++) {
      await addOne(i);
    }
    expect((await CustomReminderService.loadReminders()).length, 12);

    final thirteenth = await CustomReminderService.addReminder(
      label: 'ذكر زائد',
      hour: 12,
      minute: 30,
    );
    expect(thirteenth, isNull);
    expect((await CustomReminderService.loadReminders()).length, 12);
  });

  test('delete frees a slot for a new reminder', () async {
    for (var i = 0; i < 12; i++) {
      await addOne(i);
    }
    final loaded = await CustomReminderService.loadReminders();
    expect(
      await CustomReminderService.deleteReminder(loaded.first.id),
      isTrue,
    );
    expect((await CustomReminderService.loadReminders()).length, 11);

    final added = await CustomReminderService.addReminder(
      label: 'ذكر جديد',
      hour: 20,
      minute: 15,
    );
    expect(added, isNotNull);
    expect((await CustomReminderService.loadReminders()).length, 12);
  });

  test('persistence round-trip keeps label, time, sound, enabled', () async {
    final added = await CustomReminderService.addReminder(
      label: 'سبحان الله وبحمده',
      hour: 17,
      minute: 30,
      sound: false,
    );
    await CustomReminderService.updateReminder(added!.id, enabled: false);

    final loaded = await CustomReminderService.loadReminders();
    expect(loaded.length, 1);
    expect(loaded.first.id, added.id);
    expect(loaded.first.label, 'سبحان الله وبحمده');
    expect(loaded.first.hour, 17);
    expect(loaded.first.minute, 30);
    expect(loaded.first.sound, isFalse);
    expect(loaded.first.enabled, isFalse);
  });

  test('corrupt stored entries are skipped, valid ones survive', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'custom_reminders_v1',
      '[{"id":"ok","label":"ذكر صحيح","hour":6,"minute":0},'
      '{"id":"","label":"بلا معرّف","hour":7,"minute":0},'
      '{"id":"bad-hour","label":"ساعة خاطئة","hour":25,"minute":0},'
      '{"id":"bad-label","label":"   ","hour":8,"minute":0},'
      '"not-an-object",'
      '{"id":"ok2","label":"ذكر ثان","hour":21,"minute":15,"sound":false}]',
    );

    final loaded = await CustomReminderService.loadReminders();
    expect(loaded.map((r) => r.id), ['ok', 'ok2']);
    expect(loaded.last.sound, isFalse);
  });

  test('invalid add inputs are rejected', () async {
    expect(
      await CustomReminderService.addReminder(
        label: '   ',
        hour: 8,
        minute: 0,
      ),
      isNull,
    );
    expect(
      await CustomReminderService.addReminder(
        label: 'ذكر',
        hour: 24,
        minute: 0,
      ),
      isNull,
    );
    expect(
      await CustomReminderService.addReminder(
        label: 'ذكر',
        hour: 8,
        minute: 60,
      ),
      isNull,
    );
    expect((await CustomReminderService.loadReminders()).isEmpty, isTrue);
  });

  test('rescheduleAll cancels all slots then schedules enabled only',
      () async {
    await addOne(6);
    final silent = await CustomReminderService.addReminder(
      label: 'ذكر صامت',
      hour: 22,
      minute: 30,
      sound: false,
    );
    await CustomReminderService.updateReminder(silent!.id, enabled: false);
    await addOne(8);

    calls.clear();
    final ok = await CustomReminderService.rescheduleAll();
    expect(ok, isTrue);

    // First call cancels the whole 10000-10011 range.
    expect(calls.first.method, 'cancelAlarms');
    expect(
      (calls.first.arguments as Map)['ids'],
      List.generate(12, (i) => 10000 + i),
    );

    final scheduled = calls.where((c) => c.method == 'scheduleAlarm').toList();
    expect(scheduled.length, 2);
    // Slot order follows the stored list order: 06:00 -> 10000,
    // 08:00 -> 10002 (the disabled 22:30 reminder keeps slot 10001 but
    // is never scheduled).
    expect((scheduled[0].arguments as Map)['id'], 10000);
    expect((scheduled[0].arguments as Map)['hour'], 6);
    expect((scheduled[0].arguments as Map)['minute'], 0);
    expect((scheduled[0].arguments as Map)['sound'], 'default');
    expect((scheduled[0].arguments as Map)['payload'], 'custom_reminder');
    expect((scheduled[0].arguments as Map)['year'], -1);
    expect((scheduled[0].arguments as Map)['intervalMinutes'], 0);
    expect((scheduled[1].arguments as Map)['id'], 10002);
    expect((scheduled[1].arguments as Map)['hour'], 8);
    // The disabled reminder produced no scheduleAlarm call.
    expect(
      scheduled.any(
        (c) => (c.arguments as Map)['id'] == 10001,
      ),
      isFalse,
    );
  });

  test('rescheduleAll with no reminders only cancels', () async {
    calls.clear();
    expect(await CustomReminderService.rescheduleAll(), isTrue);
    expect(calls.length, 1);
    expect(calls.first.method, 'cancelAlarms');
  });

  test('nextOccurrence: later today stays today, past time goes tomorrow',
      () {
    final now = DateTime(2026, 12, 3, 10, 30);
    expect(
      CustomReminderService.nextOccurrence(11, 0, now),
      DateTime(2026, 12, 3, 11, 0),
    );
    expect(
      CustomReminderService.nextOccurrence(9, 0, now),
      DateTime(2026, 12, 4, 9, 0),
    );
    // Exact current minute is not "after" now: tomorrow.
    expect(
      CustomReminderService.nextOccurrence(10, 30, now),
      DateTime(2026, 12, 4, 10, 30),
    );
  });
}
