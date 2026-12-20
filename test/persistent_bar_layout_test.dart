import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Source-level guard for the persistent prayer bar's three fixed zones
/// (Yousef, 2026-12-17): Hijri date pinned far LEFT, prayer text pinned
/// far RIGHT, countdown dead-centre — in both the collapsed bar and the
/// expanded header row. Physical rules + forced LTR row direction, never
/// start/end (which let RTL flip the zones and the date hug the numbers).
void main() {
  String readLayout(String name) =>
      File('android/app/src/main/res/layout/$name').readAsStringSync();

  /// The XML block of the view carrying [id], from its opening tag to '/>'.
  String viewBlock(String xml, String id) {
    final idIndex = xml.indexOf('android:id="@+id/$id"');
    expect(idIndex, isNonNegative, reason: '$id missing');
    final start = xml.lastIndexOf('<', idIndex);
    final end = xml.indexOf('/>', idIndex);
    return xml.substring(start, end);
  }

  for (final layout in [
    'notification_collapsed.xml',
    'custom_notification.xml',
  ]) {
    group(layout, () {
      late String xml;
      setUpAll(() => xml = readLayout(layout));

      test('date pinned far left, prayer text far right', () {
        final date = viewBlock(xml, 'tv_hijri_date');
        expect(date, contains('android:layout_gravity="left|center_vertical"'));
        expect(date, contains('android:maxWidth="140dp"'));
        expect(date, contains('android:gravity="left|center_vertical"'));

        final name = viewBlock(xml, 'tv_next_prayer_name');
        expect(
          name,
          contains('android:layout_gravity="right|center_vertical"'),
        );
        expect(name, contains('android:maxWidth="150dp"'));
        expect(name, contains('android:gravity="right|center_vertical"'));
      });

      test('countdown dead-centre with no margins to shift it', () {
        final countdown = viewBlock(xml, 'tv_next_prayer_countdown');
        // FrameLayout overlay: wrap_content + layout_gravity=center
        // centres the countdown VIEW itself on the bar's absolute
        // centre regardless of side-text lengths. (The old
        // RelativeLayout match_parent + gravity=center Chronometer
        // rendered shifted right on device, 2026-12-19.)
        expect(countdown, contains('android:layout_width="124dp"'));
        expect(countdown, contains('android:layout_gravity="center"'));
        expect(countdown, contains('android:textAlignment="center"'));
        expect(xml, contains('<FrameLayout'));
        expect(countdown, contains('android:gravity="center"'));
        expect(countdown, isNot(contains('layout_margin')));
        expect(countdown, isNot(contains('padding')));
        expect(countdown, contains('android:textDirection="ltr"'));
        // Bright metallic gold, prominent.
        expect(countdown, contains('android:textColor="#F7E2A4"'));
      });

      test('bar colours: cream name, bright-gold date, no dull/grey', () {
        expect(
          viewBlock(xml, 'tv_next_prayer_name'),
          contains('android:textColor="#FFF6E3"'),
        );
        expect(
          viewBlock(xml, 'tv_hijri_date'),
          contains('android:textColor="#E0BE6A"'),
        );
        expect(xml, isNot(contains('#D0A871')));
        expect(xml, isNot(contains('widget_text')));
      });

      test('fonts slightly bigger: countdown 20sp, date 13sp', () {
        expect(
          viewBlock(xml, 'tv_next_prayer_countdown'),
          contains('android:textSize="20sp"'),
        );
        expect(
          viewBlock(xml, 'tv_hijri_date'),
          contains('android:textSize="13sp"'),
        );
      });

      test('no start/end rules that RTL could flip', () {
        for (final id in [
          'tv_hijri_date',
          'tv_next_prayer_name',
          'tv_next_prayer_countdown',
        ]) {
          final block = viewBlock(xml, id);
          expect(block, isNot(contains('alignParentStart')), reason: id);
          expect(block, isNot(contains('alignParentEnd')), reason: id);
          expect(block, isNot(contains('toStartOf')), reason: id);
          expect(block, isNot(contains('toEndOf')), reason: id);
        }
      });
    });
  }

  test('collapsed root forces LTR so zones never flip', () {
    final xml = readLayout('notification_collapsed.xml');
    final root = viewBlock(xml, 'root_collapsed');
    expect(root, contains('android:layoutDirection="ltr"'));
  });

  test('backgrounds pure black with gold frame, no grey', () {
    for (final name in [
      'bg_notification_rounded.xml',
      'notification_table_bg.xml',
    ]) {
      final xml = File(
        'android/app/src/main/res/drawable/$name',
      ).readAsStringSync();
      expect(xml, contains('#000000'), reason: name);
      expect(xml, isNot(contains('#1E1E1E')), reason: name);
      expect(xml, isNot(contains('widget_')), reason: name);
    }
    final expanded = readLayout('custom_notification.xml');
    expect(expanded, contains('@drawable/bg_notification_rounded'));
    expect(expanded, isNot(contains('@android:color/transparent')));
  });

  test('prayer name sizes: collapsed 16sp, expanded 17sp', () {
    String block(String layout) =>
        viewBlock(readLayout(layout), 'tv_next_prayer_name');
    expect(
      block('notification_collapsed.xml'),
      contains('android:textSize="16sp"'),
    );
    expect(
      block('custom_notification.xml'),
      contains('android:textSize="17sp"'),
    );
  });

  test(
    'expanded table fonts: label 13sp, time 15sp, am/pm 13sp bold same colour as time',
    () {
      final xml = readLayout('custom_notification.xml');
      for (final p in ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha']) {
        expect(
          viewBlock(xml, 'tv_${p}_label'),
          contains('android:textSize="13sp"'),
          reason: p,
        );
        expect(
          viewBlock(xml, 'tv_${p}_time'),
          contains('android:textSize="15sp"'),
          reason: p,
        );
        final ampm = viewBlock(xml, 'tv_${p}_am_pm');
        expect(ampm, contains('android:textSize="13sp"'), reason: p);
        expect(ampm, contains('android:textStyle="bold"'), reason: p);
        // ص/م same colour as the time text (Yousef 2026-12-20).
        expect(ampm, contains('android:textColor="#FFF6E3"'), reason: p);
      }
    },
  );

  test('active prayer cell: bright gold text + highlight background', () {
    final service = File(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/'
      'PrayerNotificationService.kt',
    ).readAsStringSync();
    // Theme-aware colours via NativeThemeMode; ص/م takes the exact
    // time colour in every state (Yousef 2026-12-20).
    expect(service, contains('NativeThemeMode.nextNameText(darkMode)'));
    expect(service, contains('expandedView.setTextColor(aIds[i], dark)'));
    expect(service, contains('expandedView.setTextColor(aIds[i], activeGold)'));
    expect(service, contains('expandedView.setTextColor(aIds[i], cream)'));
    expect(service, isNot(contains('setTextColor(aIds[i], mutedGold)')));
    expect(service, isNot(contains('setTextColor(aIds[i], accent)')));
    // No gold surround: decorated surround colour = theme background
    // (black dark / white light); only the card gold frame + inner
    // glow show. Small icon stays the coloured gold logo PNG.
    expect(
      service,
      contains('.setColor(if (darkMode) Color.BLACK else Color.WHITE)'),
    );
    expect(service, contains('.setSmallIcon(R.mipmap.launcher_icon)'));
    // Highlight background applied to the active cell only.
    expect(service, contains('R.id.layout_fajr'));
    expect(service, contains('R.drawable.notification_cell_active'));
    expect(service, contains('"setBackgroundResource"'));
    final drawable = File(
      'android/app/src/main/res/drawable/notification_cell_active.xml',
    ).readAsStringSync();
    // CURRENT cell = FILLED metallic gold gradient (3-level distinction,
    // Yousef 2026-12-19), dark text on top — not the old flat #E8C766.
    expect(drawable, contains('#BF953F'));
    expect(drawable, contains('#FCF6BA'));
    expect(drawable, contains('#AA771C'));
    expect(drawable, isNot(contains('#E8C766')));
    expect(drawable, isNot(contains('#FFFFFF')));
  });
}
