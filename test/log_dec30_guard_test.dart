import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('unlock ayah inflate, reciters theme, statistics centering', () {
    final layout = File(
      'android/app/src/main/res/layout/nekhtem_overlay.xml',
    ).readAsStringSync();
    expect(layout, isNot(contains('?attr/')));
    expect(layout, isNot(contains('android:tint')));
    final overlay = File(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/NekhtemOverlay.kt',
    ).readAsStringSync();
    expect(overlay, contains('ContextThemeWrapper'));
    expect(overlay, contains('setColorFilter'));
    final reciter = File(
      'lib/features/quran_reciters/ui/widgets/reciter_widget.dart',
    ).readAsStringSync();
    expect(reciter, contains('colorScheme.onSurface'));
    final focus = File('lib/screens/prayer_focus_screen.dart').readAsStringSync();
    expect(focus, contains('crossAxisAlignment: CrossAxisAlignment.stretch'));
  });
}
