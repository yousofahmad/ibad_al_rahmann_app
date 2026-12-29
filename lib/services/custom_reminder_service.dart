import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_logger.dart';

/// Generic custom reminders — Raddid comparison item #6 ("up to 12
/// reminders per day").
///
/// A reminder is a FIXED clock time (not an interval) with a label/dhikr
/// text. The user can keep up to [CustomReminderService.maxReminders]
/// reminders; the cap is enforced here (service) and in the UI.
///
/// Scheduling reuses the existing native AlarmManager path
/// (`MainActivity.scheduleAlarm` via the `native_notifications` channel),
/// so reminders fire even when the app is not open:
/// * Native persists each alarm in `AzkarNativePrefs` (`alarm_<id>_*`) and
///   `AlarmReceiver.rescheduleAllAlarms` re-arms it after reboot / package
///   replace / app open.
/// * `AlarmReceiver.handleAlarmChaining` re-arms each reminder for the same
///   clock time tomorrow after it fires, so it repeats daily without the
///   app opening.
/// * `AlarmReceiver` applies the Salawat quiet-hours window
///   (`quiet_hours`, Rule 19 mechanism) to this range, and the
///   `PrayerNotificationService` silence gate honours a manual silent
///   (app setting or phone ringer mode) — no sound, visual only (D2).
///
/// Alarm ID range: 10000–10011 (slot `i` → alarm `10000 + i`).
/// Collision check (grep-verified 2026-12-03):
/// * 10000–10011 are unused as alarm IDs anywhere in lib/android/test
///   (only unrelated hits: a 10000 ms debounce constant, a `meters <
///   10000` comparison, test value 100080).
/// * `alarmId + 20000` delete PendingIntents
///   (`NotificationDismissReceiver`): 30000–30011 — no existing alarm
///   IDs there.
/// * `alarmId + 10000` stop PendingIntents
///   (`NotificationActionReceiver`): 20000–20011 — no existing alarm
///   IDs there. (Numerically, existing stop intents for alarms 0–11 land
///   in 10000–10011, but they target `NotificationActionReceiver`, a
///   different component from the `AlarmReceiver` intents, so the
///   PendingIntent identities never collide.)
/// * Outside the migration-cleanup ranges (1–20, 100–150, 200–300,
///   400–700, 1000–1100, 3000–6000, 8000–9500) and outside every other
///   reserved range (100–114, 1000–1014, 3000–3014, 4000–4014,
///   5000–5014, 6000–6014, 8000–8999, 9000–9199, 9999, 99999,
///   874330–874332, 2700/2750/2800, 2407, 2850/2860, 29131, 8888,
///   700000+, khatma 100000–600000).
/// * Deliberately NOT registered in `NotificationService`'s
///   `active_alarm_ids`: `cancelAll()` (run on every `scheduleAll`)
///   would otherwise wipe custom reminders. This service owns its IDs
///   end-to-end and cancels them only on edit/delete/disable.
///
/// Logging (Rule 28): schedule/cancel/fire-scheduled events carry only
/// safe metadata (alarm id, hour/minute, sound mode, counts). The label
/// text is user-created content and is NEVER logged.
class CustomReminder {
  const CustomReminder({
    required this.id,
    required this.label,
    required this.hour,
    required this.minute,
    this.sound = true,
    this.enabled = true,
  });

  /// Stable id (microseconds-since-epoch string at creation). The alarm
  /// id is NOT stored: it is derived from the reminder's slot (index in
  /// the stored list), so a delete/reorder just re-derives on reschedule.
  final String id;

  /// Label / dhikr text shown as the notification body.
  final String label;

  /// Fixed clock time (24h).
  final int hour;
  final int minute;

  /// true → audible (`default` sound); false → visual only
  /// (`silent_notif`, Rule 13).
  final bool sound;

  /// false → persisted but never scheduled (Rule 13: disabled never fires).
  final bool enabled;

  CustomReminder copyWith({
    String? label,
    int? hour,
    int? minute,
    bool? sound,
    bool? enabled,
  }) {
    return CustomReminder(
      id: id,
      label: label ?? this.label,
      hour: hour ?? this.hour,
      minute: minute ?? this.minute,
      sound: sound ?? this.sound,
      enabled: enabled ?? this.enabled,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'hour': hour,
    'minute': minute,
    'sound': sound,
    'enabled': enabled,
  };

  /// Returns null for corrupt entries so one bad row never wipes the list.
  static CustomReminder? fromJson(Map<String, dynamic> json) {
    try {
      final id = json['id'];
      final label = json['label'];
      final hour = json['hour'];
      final minute = json['minute'];
      if (id is! String || id.isEmpty) return null;
      if (label is! String || label.trim().isEmpty) return null;
      if (hour is! int || hour < 0 || hour > 23) return null;
      if (minute is! int || minute < 0 || minute > 59) return null;
      return CustomReminder(
        id: id,
        label: label,
        hour: hour,
        minute: minute,
        sound: json['sound'] is bool ? json['sound'] as bool : true,
        enabled: json['enabled'] is bool ? json['enabled'] as bool : true,
      );
    } catch (_) {
      return null;
    }
  }
}

class CustomReminderService {
  static const MethodChannel _channel = MethodChannel(
    'app.ibad_al_rahmann/native_notifications',
  );

  /// Raddid #6 cap: at most 12 custom reminders per day.
  static const int maxReminders = 12;

  /// Alarm ID range 10000–10011 (see the range note on [CustomReminder]).
  static const int alarmIdBase = 10000;

  static int alarmIdForSlot(int slot) => alarmIdBase + slot;

  static List<int> get allAlarmIds =>
      List.generate(maxReminders, alarmIdForSlot);

  /// Payload carried by the native alarm; tap falls through to home
  /// (no dedicated route — main.dart is untouched by this feature).
  static const String payload = 'custom_reminder';

  static const String _storageKey = 'custom_reminders_v1';

  static const String _logTag = 'CustomReminders';

  // ── Persistence ──────────────────────────────────────────────────────

  static Future<List<CustomReminder>> loadReminders() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw == null || raw.isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      final reminders = <CustomReminder>[];
      var skipped = 0;
      for (final entry in decoded) {
        if (entry is Map<String, dynamic>) {
          final reminder = CustomReminder.fromJson(entry);
          if (reminder != null) {
            reminders.add(reminder);
          } else {
            skipped++;
          }
        } else if (entry is Map) {
          final reminder = CustomReminder.fromJson(
            Map<String, dynamic>.from(entry),
          );
          if (reminder != null) {
            reminders.add(reminder);
          } else {
            skipped++;
          }
        } else {
          skipped++;
        }
      }
      if (skipped > 0) {
        AppLogger.logEvent(_logTag, 'load_skipped_corrupt_entries', {
          'skipped': skipped,
          'loaded': reminders.length,
        });
      }
      return reminders.take(maxReminders).toList();
    } catch (e) {
      AppLogger.logEvent(_logTag, 'load_failed', {
        'error_type': e.runtimeType.toString(),
      });
      return [];
    }
  }

  static Future<void> _saveReminders(List<CustomReminder> reminders) async {
    final prefs = await SharedPreferences.getInstance();
    // Defensive clamp: the cap is enforced in addReminder and the UI,
    // but storage must never hold more than the native slot range.
    final capped = reminders.take(maxReminders).toList();
    await prefs.setString(
      _storageKey,
      jsonEncode(capped.map((r) => r.toJson()).toList()),
    );
  }

  // ── Mutations (each persists, then re-schedules) ─────────────────────

  /// Adds a reminder. Returns null when the 12-reminder cap is reached
  /// (the UI disables adding then, this is the service-level guard).
  static Future<CustomReminder?> addReminder({
    required String label,
    required int hour,
    required int minute,
    bool sound = true,
  }) async {
    final trimmed = label.trim();
    if (trimmed.isEmpty) return null;
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
    final reminders = await loadReminders();
    if (reminders.length >= maxReminders) {
      AppLogger.logEvent(_logTag, 'add_rejected_cap_reached', {
        'reminder_count': reminders.length,
        'max_reminders': maxReminders,
      });
      return null;
    }
    final reminder = CustomReminder(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      label: trimmed,
      hour: hour,
      minute: minute,
      sound: sound,
    );
    reminders.add(reminder);
    await _saveReminders(reminders);
    AppLogger.logEvent(_logTag, 'reminder_added', {
      'reminder_count': reminders.length,
      'alarm_id': alarmIdForSlot(reminders.length - 1),
      'hour': hour,
      'minute': minute,
      'sound': sound ? 'default' : 'silent_notif',
    });
    await rescheduleAll();
    return reminder;
  }

  static Future<bool> updateReminder(
    String id, {
    String? label,
    int? hour,
    int? minute,
    bool? sound,
    bool? enabled,
  }) async {
    final reminders = await loadReminders();
    final index = reminders.indexWhere((r) => r.id == id);
    if (index == -1) return false;
    final current = reminders[index];
    final newLabel = label?.trim();
    if (newLabel != null && newLabel.isEmpty) return false;
    if (hour != null && (hour < 0 || hour > 23)) return false;
    if (minute != null && (minute < 0 || minute > 59)) return false;
    reminders[index] = current.copyWith(
      label: newLabel,
      hour: hour,
      minute: minute,
      sound: sound,
      enabled: enabled,
    );
    await _saveReminders(reminders);
    AppLogger.logEvent(_logTag, 'reminder_updated', {
      'alarm_id': alarmIdForSlot(index),
      'hour': reminders[index].hour,
      'minute': reminders[index].minute,
      'sound': reminders[index].sound ? 'default' : 'silent_notif',
      'enabled': reminders[index].enabled,
    });
    await rescheduleAll();
    return true;
  }

  static Future<bool> deleteReminder(String id) async {
    final reminders = await loadReminders();
    final index = reminders.indexWhere((r) => r.id == id);
    if (index == -1) return false;
    // Slots are index-derived: removing one shifts later reminders to a
    // lower slot, so rescheduleAll() (cancel-all-then-schedule) must run
    // to rebuild the mapping instead of cancelling a single id.
    reminders.removeAt(index);
    await _saveReminders(reminders);
    AppLogger.logEvent(_logTag, 'reminder_deleted', {
      'reminder_count': reminders.length,
    });
    await rescheduleAll();
    return true;
  }

  // ── Native scheduling ────────────────────────────────────────────────

  static Future<bool> _invokeNative(String method, [dynamic arguments]) async {
    try {
      final result = await _channel.invokeMethod(method, arguments);
      if (method == 'scheduleAlarm') {
        final outcome = result?.toString() ?? 'unknown';
        AppLogger.logEvent(_logTag, 'native_schedule_outcome', {
          'method': method,
          'outcome': outcome,
        });
        return outcome.startsWith('scheduled');
      }
      return true;
    } on MissingPluginException catch (e) {
      // Background isolates have no channel handler: the persisted JSON
      // stays the source of truth and the next foreground open of the
      // reminders screen re-asserts the alarms.
      AppLogger.logEvent(_logTag, 'native_channel_unavailable', {
        'method': method,
        'error_type': e.runtimeType.toString(),
      });
      return false;
    } catch (e) {
      AppLogger.logEvent(_logTag, 'native_call_failed', {
        'method': method,
        'error_type': e.runtimeType.toString(),
      });
      return false;
    }
  }

  /// Cancels every slot in the range (also used before re-scheduling, so
  /// a deleted/disabled reminder can never keep a stale alarm).
  static Future<bool> cancelAllSlots() async {
    final cancelled = await _invokeNative('cancelAlarms', {'ids': allAlarmIds});
    AppLogger.logEvent(
      _logTag,
      cancelled ? 'alarms_cancelled' : 'alarms_cancel_deferred',
      {
        'type': 'custom_reminder',
        'count': allAlarmIds.length,
        'reason': 'custom_reminder_reschedule',
      },
    );
    return cancelled;
  }

  /// Rebuilds the native alarms from persisted state: cancel all 12
  /// slots, then schedule one daily alarm per ENABLED reminder
  /// (year/month/day = -1 → next occurrence today, else tomorrow).
  /// Idempotent; safe to call on screen open as a re-assert safety net
  /// (e.g. after a migration that marked alarms inactive).
  /// Returns false when the native channel is unavailable.
  static Future<bool> rescheduleAll() async {
    final startedAt = DateTime.now();
    final reminders = await loadReminders();
    final enabled = reminders.where((r) => r.enabled).toList();

    final cancelled = await cancelAllSlots();
    if (!cancelled) {
      AppLogger.logEvent(_logTag, 'reschedule_cancel_failed', {
        'reminder_count': reminders.length,
        'enabled_count': enabled.length,
      });
      return false;
    }

    var scheduled = 0;
    for (var i = 0; i < reminders.length; i++) {
      final reminder = reminders[i];
      if (!reminder.enabled) {
        AppLogger.logEvent(_logTag, 'alarm_schedule_skipped', {
          'alarmId': alarmIdForSlot(i),
          'type': 'custom_reminder',
          'reason': 'reminder_disabled',
        });
        continue;
      }
      final ok = await _invokeNative('scheduleAlarm', {
        'id': alarmIdForSlot(i),
        'title': 'تذكير',
        'body': reminder.label,
        'hour': reminder.hour,
        'minute': reminder.minute,
        'sound': reminder.sound ? 'default' : 'silent_notif',
        'payload': payload,
        'year': -1,
        'month': -1,
        'day': -1,
        'intervalMinutes': 0,
      });
      if (ok) {
        scheduled++;
        AppLogger.logEvent(_logTag, 'alarm_scheduled', {
          'alarmId': alarmIdForSlot(i),
          'type': 'custom_reminder',
          'nextEpoch': nextOccurrence(
            reminder.hour,
            reminder.minute,
            DateTime.now(),
          ).millisecondsSinceEpoch,
          'sound': reminder.sound ? 'default' : 'silent_notif',
        });
      } else {
        AppLogger.logEvent(_logTag, 'reminder_schedule_failed', {
          'alarm_id': alarmIdForSlot(i),
          'hour': reminder.hour,
          'minute': reminder.minute,
        });
      }
    }

    AppLogger.logEvent(_logTag, 'reschedule_completed', {
      'reminder_count': reminders.length,
      'enabled_count': enabled.length,
      'scheduled_count': scheduled,
      'duration_ms': DateTime.now().difference(startedAt).inMilliseconds,
    });
    return scheduled == enabled.length;
  }

  /// Next wall-clock occurrence of a fixed daily time (today if still
  /// ahead, else tomorrow). Pure helper, unit-tested.
  @visibleForTesting
  static DateTime nextOccurrence(int hour, int minute, DateTime now) {
    final today = DateTime(now.year, now.month, now.day, hour, minute);
    if (today.isAfter(now)) return today;
    return today.add(const Duration(days: 1));
  }
}
