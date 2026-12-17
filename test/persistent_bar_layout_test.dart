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
        expect(date, contains('android:layout_alignParentLeft="true"'));
        expect(
          date,
          contains(
            'android:layout_toLeftOf="@id/tv_next_prayer_countdown"',
          ),
        );
        expect(date, contains('android:gravity="left|center_vertical"'));

        final name = viewBlock(xml, 'tv_next_prayer_name');
        expect(name, contains('android:layout_alignParentRight="true"'));
        expect(
          name,
          contains(
            'android:layout_toRightOf="@id/tv_next_prayer_countdown"',
          ),
        );
        expect(name, contains('android:gravity="right|center_vertical"'));
      });

      test('countdown dead-centre with no margins to shift it', () {
        final countdown = viewBlock(xml, 'tv_next_prayer_countdown');
        expect(countdown, contains('android:layout_centerInParent="true"'));
        expect(countdown, isNot(contains('layout_margin')));
        expect(countdown, contains('android:textDirection="ltr"'));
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
}
