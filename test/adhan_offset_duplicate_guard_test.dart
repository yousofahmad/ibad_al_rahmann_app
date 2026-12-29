import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String read(String path) => File(path).readAsStringSync();

/// Duplicate adhan after a per-prayer time-offset change
/// (تعديل الوقت -1 min: adhan fired early AND again 1-2 min
/// later). Guards the four fixes: stale tomorrow-identity sweep,
/// 100/110 tolerance dedupe, persisted fire-time gate, and the
/// Jumuah adjustment actually being applied.
void main() {
  const base = 'android/app/src/main/kotlin/app/ibad_al_rahmann';

  test('scheduleToday sweeps stale tomorrow adhan identities', () {
    final policy = read('$base/AlarmIdPolicy.kt');
    expect(policy, contains('staleTomorrowAdhanIds'));
    expect(policy, contains('(105..109).toList() + (111..114).toList()'));

    final scheduler = read('$base/NativePrayerScheduler.kt');
    final sweep = scheduler.indexOf('stale_tomorrow_adhan_sweep');
    expect(sweep, greaterThan(0));
    expect(scheduler, contains('for (staleId in AlarmIdPolicy.staleTomorrowAdhanIds)'));
    expect(scheduler, contains('safeCancel(context, alarmManager, staleId)'));
    // Sweep runs before the adhan arming loop.
    expect(sweep, lessThan(scheduler.indexOf('for (i in 0..4)')));
    // 110 is not swept; it stays with the dedupe below.
    expect(policy, isNot(contains('(110..114).toList()')));
  });

  test('100 vs 110 dedupe uses a 10 minute tolerance, not equality', () {
    final scheduler = read('$base/NativePrayerScheduler.kt');
    expect(scheduler, contains('ADHAN_DUPLICATE_WINDOW_MS'));
    expect(scheduler, contains('diffMs=\$fajrEpochDiffMs'));
    expect(scheduler, isNot(contains('fajrAdhanEpoch == epoch')));
  });

  test('persisted fire-time duplicate gate runs before sound', () {
    final policy = read('$base/AlarmIdPolicy.kt');
    expect(policy, contains('fun prayerIndexForAdhanId'));
    expect(policy, contains('in 100..104 -> id - 100'));
    expect(policy, contains('in 110..114 -> id - 110'));
    expect(policy, contains('fun isDuplicateAdhan'));

    final receiver = read('$base/AlarmReceiver.kt');
    final gate = receiver.indexOf('adhan_duplicate_dropped_persisted');
    expect(gate, greaterThan(0));
    // Gate is prefs-read only and precedes the sound-first branch,
    // so case 33 (sound first, Salati waits for unlock) is intact.
    expect(gate, lessThan(receiver.indexOf('adhanSoundStarted = true')));
    expect(
      receiver,
      contains('adhan_last_played_\${adhanPrayerIndex}_scheduled_epoch'),
    );
    expect(receiver, contains('adhan_last_played_\${adhanPrayerIndex}_fired_ms'));
    expect(receiver, contains('"prayerIndex" to adhanPrayerIndex'));
    // Test adhan 99999 has no prayer index and stays exempt.
    expect(policy, isNot(contains('99999 ->')));
  });

  test('direct boot locked firing shares the Fajr duplicate marker', () {
    final boot = read('$base/DirectBootFajr.kt');
    expect(boot, contains('adhan_last_played_0_scheduled_epoch'));
    expect(boot, contains('fun adhanLastPlayedMarker'));
    expect(boot, contains('fun markAdhanPlayed'));

    final receiver = read('$base/AlarmReceiver.kt');
    expect(receiver, contains('DirectBootFajr.adhanLastPlayedMarker(context)'));
    expect(receiver, contains('DirectBootFajr.markAdhanPlayed(context, epochMs, firedAtMs)'));
    expect(receiver, contains('reason=adhan_duplicate_dropped_persisted'));
  });

  test('jumuah adjustment is applied in Dart and native', () {
    final prayer = read('lib/services/prayer_service.dart');
    // Loaded and mirrored to native.
    expect(prayer, contains("'Jumuah': 0"));
    expect(prayer, contains("prefs.setInt('offset_Jumuah'"));
    // Friday Dhuhr uses the Jumuah adjustment in every calculator:
    // getPrayerTimes (city + GPS), getPrayerTimesForDate (city +
    // GPS), getPrayerTimesForDateStatic.
    expect("offsets['Jumuah']".allMatches(prayer).length, 3);
    expect("_adjustments['Jumuah']".allMatches(prayer).length, 2);
    expect('DateTime.friday'.allMatches(prayer).length,
        greaterThanOrEqualTo(5));

    final manager = read('$base/NativePrayerManager.kt');
    expect(manager, contains('Calendar.FRIDAY'));
    expect(manager, contains('getSafeInt("flutter.offset_Jumuah", 0)'));
    expect(manager, contains('getSafeInt("flutter.offset_Dhuhr", 0)'));
  });
}
