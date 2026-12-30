import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Salati top: mosque image, Nastaliq title, glowing semicircle', () {
    // Yousef 2026-12-30: restore the old Salati top — image, «صلاتي»
    // in the distinctive Nastaliq-like font, light gold glow
    // semicircle shape.
    final source = File('lib/screens/prayer_focus_screen.dart')
        .readAsStringSync();
    final headerStart = source.indexOf('SliverAppBar(');
    final headerEnd = source.indexOf('SliverPadding(', headerStart);
    expect(headerStart, greaterThanOrEqualTo(0));
    expect(headerEnd, greaterThan(headerStart));
    final header = source.substring(headerStart, headerEnd);
    expect(header, contains("'assets/images/header_salati.png'"));
    expect(header, contains('fontFamily: AppConsts.motoNastaliq'));
    expect(header, contains('RadialGradient'));
    expect(header, contains('topLeft: Radius.circular'));
    expect(header, contains('boxShadow'));
  });

  test('previous prayer Salati expires at next prayer time', () {
    // Yousef 2026-12-30: Maghrib must not show after Isha.
    final source = File(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/'
      'PrayerFocusOverlay.kt',
    ).readAsStringSync();
    expect(source, contains('private fun pendingExpiryMs('));
    expect(
      source,
      contains('isPendingExpired(context, kind, prayerName, armedMs)'),
    );
    expect(source, contains('expired at next prayer'));
    expect(source, contains('"المغرب" to pt.maghrib.time'));
    expect(source, contains('"العشاء" to pt.isha.time'));
  });
}
