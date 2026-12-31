import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Yousef, 2026-12-31: the reciter name in unlock-ayah settings was a
/// half-width chip hugging the start edge inside a second frame
/// («اسم القارئ مستفز شكلها كده»). It must stay a full-width centred
/// field there; the compact chip belongs to the verse player only.
void main() {
  test('unlock-ayah settings use the expanded reciter field', () {
    final section = File(
      'lib/screens/widgets/nekhtem_settings_section.dart',
    ).readAsStringSync();
    expect(
      section.contains('ReciterDropdown(cubit: _cubit, expanded: true)'),
      isTrue,
    );

    final dropdown = File(
      'lib/features/quran/ui/widgets/audio/reciter_dropdown.dart',
    ).readAsStringSync();
    final expandedStart = dropdown.indexOf('if (expanded)');
    expect(expandedStart, greaterThan(-1));
    final expandedBlock = dropdown.substring(expandedStart);
    expect(expandedBlock.contains('width: double.infinity'), isTrue);
    expect(
      expandedBlock.contains('mainAxisAlignment: MainAxisAlignment.center'),
      isTrue,
    );
    expect(expandedBlock.contains('textAlign: TextAlign.center'), isTrue);
    // Both the expanded field and the compact chip wear the unified
    // metallic gold, not the old translucent Mushaf gold.
    expect('MetallicGold.stops'.allMatches(dropdown).length, 2);
    expect(dropdown.contains('alpha: dark ? 0.20 : 0.12'), isFalse);
  });

  test('unlock-ayah label keeps natural RTL order', () {
    final overlay = File(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/NekhtemOverlay.kt',
    ).readAsStringSync();
    // Surah, ayah, total, juz — numbers after their words, juz last.
    final labelStart = overlay.indexOf('referenceView.text =');
    expect(labelStart, greaterThan(-1));
    final labelEnd = overlay.indexOf('juzOf(ref))}', labelStart);
    expect(labelEnd, greaterThan(labelStart));
    final label = overlay.substring(labelStart, labelEnd);
    final surahAt = label.indexOf('سورة');
    final ayahAt = label.indexOf('آية');
    final totalAt = label.indexOf('من');
    final juzAt = label.indexOf('جـ');
    expect(surahAt, greaterThan(-1));
    expect(ayahAt, greaterThan(surahAt));
    expect(totalAt, greaterThan(ayahAt));
    expect(juzAt, greaterThan(totalAt));
    // No brackets and no bidi embedding/isolate controls in the label:
    // both reversed it on device.
    expect(label.contains('"('), isFalse);
    expect(label.contains(')"'), isFalse);
    expect(label.contains('\u202A'), isFalse);
    expect(label.contains('\u202B'), isFalse);
    expect(label.contains('\u2066'), isFalse);
    expect(label.contains('\u2067'), isFalse);
    expect(
      overlay.contains('referenceView.textDirection = View.TEXT_DIRECTION_RTL'),
      isTrue,
    );
  });
}
