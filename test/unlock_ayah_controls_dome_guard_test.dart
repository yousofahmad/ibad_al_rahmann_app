import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('unlock ayah: controls reserved row, semicircle dome', () {
    final layout = File(
      'android/app/src/main/res/layout/nekhtem_overlay.xml',
    ).readAsStringSync();
    final medallion = File(
      'android/app/src/main/res/drawable/nekhtem_medallion.xml',
    ).readAsStringSync();

    // Controls live inside the content column in their own row,
    // before the ayah scroll: they can never overlay the text.
    final controlsAt = layout.indexOf('nekhtem_btn_done');
    final ayahAt = layout.indexOf('nekhtem_ayah_scroll');
    expect(controlsAt, greaterThan(0));
    expect(ayahAt, greaterThan(controlsAt));
    expect(layout, contains('android:layout_height="40dp"'));
    expect(layout, isNot(contains('android:layout_marginTop="24dp"')));
    expect(layout, contains('android:layout_marginTop="10dp"'));

    // Logo ring is the top semicircle only, on the card top edge.
    expect(layout, contains('android:layout_width="104dp"'));
    expect(layout, contains('android:layout_height="52dp"'));
    expect(layout, contains('android:layout_marginTop="52dp"'));
    expect(medallion, contains('android:viewportHeight="52"'));
    expect(medallion, contains('A48,48 0 0,1 100,52'));
  });
}
