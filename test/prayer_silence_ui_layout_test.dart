import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('main silence is one base field with per-prayer split page', () {
    final main = File(
      'lib/screens/prayer_alarms_screen.dart',
    ).readAsStringSync();
    expect(main, contains('المدة الأساسية لكل الصلوات'));
    expect(main, contains('تقسيم الصامت لكل صلاة'));
    expect(main, contains('PrayerSilencePerPrayerScreen'));
    expect(main, isNot(contains('لكل صلاة على حدة')));
    expect(main, isNot(contains('prayer_silence_ramadan')));

    final split = File(
      'lib/screens/widgets/prayer_silence_settings_widgets.dart',
    ).readAsStringSync();
    // Same keys as before: existing per-prayer settings migrate unchanged,
    // and removing overrides returns a prayer to the base field.
    expect(split, contains("prayer_silence_\${key}_before_minutes"));
    expect(split, contains("prayer_silence_\${key}_after_minutes"));
    expect(split, contains('استخدام الأساسي'));
    expect(split, contains("remove('prayer_silence_\${key}_enabled')"));
  });

  test('Taraweeh silence lives inside standalone Ramadan screen with same keys', () {
    final ramadan = File('lib/screens/ramadan_screen.dart').readAsStringSync();
    expect(ramadan, contains('صامت التراويح'));
    expect(ramadan, contains('TaraweehSilenceCard'));

    final card = File(
      'lib/screens/widgets/prayer_silence_settings_widgets.dart',
    ).readAsStringSync();
    expect(card, contains('prayer_silence_ramadan_enabled'));
    expect(card, contains('prayer_silence_ramadan_till_fajr'));
    expect(card, contains('prayer_silence_ramadan_isha_extra_minutes'));
  });
}
