import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/features/quran/ui/quran_colors.dart';

String _read(String path) => File(path).readAsStringSync();

double _hueDegrees(Color c) {
  final r = c.r, g = c.g, b = c.b;
  final maxC = math.max(r, math.max(g, b));
  final minC = math.min(r, math.min(g, b));
  if (maxC == minC) return 0;
  final d = maxC - minC;
  double h;
  if (maxC == r) {
    h = ((g - b) / d) % 6;
  } else if (maxC == g) {
    h = (b - r) / d + 2;
  } else {
    h = (r - g) / d + 4;
  }
  return h * 60;
}

void main() {
  group('13 light-mode gold text: darker metallic, not brown', () {
    const gold = Color(0xFF96690A);
    test('contrast >= 4.5 on white and creams', () {
      for (final bg in [
        Colors.white,
        const Color(0xFFFFF6E3),
        const Color(0xFFFFF9EC),
        const Color(0xFFFFF6E3),
      ]) {
        expect(
          QuranColors.contrastRatio(gold, bg),
          greaterThanOrEqualTo(4.5),
          reason: 'bg=$bg',
        );
      }
    });
    test('hue is gold (>=40), not the brown 38 of 7A5514', () {
      expect(_hueDegrees(gold), greaterThanOrEqualTo(40));
      expect(_hueDegrees(const Color(0xFF7A5514)), lessThan(40));
    });
    test('central goldText uses it and no 7A5514 remains in lib', () {
      expect(
        _read('lib/core/helpers/extensions/theme.dart'),
        contains('AppTokens.goldOnLight'),
      );
      final offenders = <String>[];
      for (final f in Directory('lib').listSync(recursive: true)) {
        if (f is File && f.path.endsWith('.dart')) {
          if (f.readAsStringSync().contains('7A5514')) offenders.add(f.path);
        }
      }
      expect(offenders, isEmpty);
    });
  });

  test('7 splash app name is bright metallic gold on black', () {
    final src = _read('lib/screens/splash_screen.dart');
    expect(src, contains('ShaderMask'));
    expect(src, contains('AppTokens.goldPale'));
    expect(src, contains('AppTokens.black'));
    expect(src, isNot(contains('0xFF856404')));
  });

  test('4 fasting top bar نوايا الصيام + neighbour enlarged', () {
    final src = _read('lib/screens/fasting_days_screen.dart');
    final bar = src.substring(
      src.indexOf('Widget _buildTopControlBar'),
      src.indexOf('Widget _buildBottomExportBar'),
    );
    expect(bar, contains('نوايا الصيام'));
    expect(bar, isNot(contains('fontSize: 11.sp')));
    expect(bar, contains('fontSize: 14.sp'));
    expect(bar, contains('size: 20.sp'));
  });

  test('9 bookmarks ayah uses main format, never QCF snapshot', () {
    final src = _read(
      'lib/features/quran/ui/widgets/bookmark_widget/bookmark_item.dart',
    );
    expect(src, contains('quran.getVerse('));
    expect(src, contains('AppConsts.amiri'));
    expect(src, isNot(contains('widget.verse.fontFamily')));
    expect(src, isNot(contains('displayVerse')));
  });

  test('10 metallic red stops keep dark text >= 4.5', () {
    for (final stop in MetallicRed.stops) {
      expect(
        QuranColors.contrastRatio(MetallicRed.onRed, stop),
        greaterThanOrEqualTo(4.5),
        reason: 'stop=$stop',
      );
    }
    expect(
      _read('lib/features/wird/ui/wird_dashboard_screen.dart'),
      contains('MetallicButtonVariant.red'),
    );
  });

  test('2 unlock ayah: named آية عند فتح القفل, trigger + logging', () {
    final settings = _read('lib/screens/widgets/nekhtem_settings_section.dart');
    expect(settings, contains('آية عند فتح القفل'));
    expect(settings, isNot(contains('آية عند فتح الهاتف')));
    // Foreground service registers the dynamic receiver (manifest
    // USER_PRESENT is dead since Android 8; process death killed it).
    final service = _read(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/'
      'PrayerNotificationService.kt',
    );
    expect(service, contains('registerReceiver(receiver, filter'));
    expect(service, contains('UnlockAyah event=receiver_registered'));
    final receiver = _read(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/'
      'ScreenUnlockReceiver.kt',
    );
    expect(receiver, contains('UnlockAyah event=receiver_fired'));
    expect(receiver, contains('action == Intent.ACTION_USER_PRESENT'));
    expect(receiver, contains('screen_on_not_unlock'));
    // Enabling repairs a cleared ayah-text pref.
    final stats = _read('lib/services/nekhtem_stats_service.dart');
    expect(stats, isNot(contains('positionKey) == null')));
  });

  test('3 Salati confirm row cannot duplicate', () {
    final src = _read(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/'
      'PrayerFocusOverlay.kt',
    );
    expect(src, contains('salati_confirm_row'));
    expect(src, contains('confirm_duplicate_ignored'));
    // Internal replacement dismiss must not release the queued ayah
    // under the new Salati window.
    expect(src, contains('releaseQueuedAyah = false'));
  });

  test('5 persistent bar: no ellipsize dots, countdown centred', () {
    for (final layout in [
      'android/app/src/main/res/layout/notification_collapsed.xml',
      'android/app/src/main/res/layout/custom_notification.xml',
    ]) {
      final src = _read(layout);
      expect(src, isNot(contains('android:ellipsize')), reason: layout);
      expect(src, contains('autoSizeTextType="uniform"'), reason: layout);
      expect(src, contains('android:layout_width="100dp"'), reason: layout);
      // Equal-weight side zones keep the countdown dead-centre.
      expect(
        'android:layout_weight="1"'.allMatches(src).length,
        greaterThanOrEqualTo(2),
      );
    }
  });
}
