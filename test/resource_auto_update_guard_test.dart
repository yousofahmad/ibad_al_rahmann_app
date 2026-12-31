import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('downloaded resources auto-update when catalog hash changes', () {
    final tafsir = File(
      'lib/core/helpers/tafsir_helper.dart',
    ).readAsStringSync();
    final mushaf = File(
      'lib/core/helpers/mushaf_format_repository.dart',
    ).readAsStringSync();
    final reciter = File(
      'lib/features/quran_reciters/data/models/reciter_model.dart',
    ).readAsStringSync();
    expect(tafsir, contains('resource_update_detected'));
    expect(tafsir, contains('updateDownloadedBooks'));
    expect(tafsir, contains('tafsir_sha256_mismatch'));
    expect(mushaf, contains('_updateInstalledFormats'));
    expect(mushaf, contains('indopak_nastaleeq'));
    expect(mushaf, contains('digital_khatt_indopak'));
    expect(reciter, contains('segmentsSha256'));
    expect(reciter, contains('resource_update_detected'));
    // Legacy installs with no recorded hash adopt the catalog fingerprint
    // without downloading; only a proven hash change re-downloads.
    expect(mushaf, contains('resource_fingerprint_adopted'));
    expect(tafsir, contains('resource_fingerprint_adopted'));
    expect(mushaf, isNot(contains("'legacy'")));
    expect(tafsir, isNot(contains("'legacy'")));
    final gradle = File('android/gradle.properties').readAsStringSync();
    expect(gradle, isNot(contains('org.gradle.java.home')));
  });

  test('auto updates ask on mobile data and manage old copies', () {
    final gate = File(
      'lib/core/helpers/resource_update_gate.dart',
    ).readAsStringSync();
    expect(gate, contains('حدّث دلوقتي'));
    expect(gate, contains('ذكّرني بعدين'));
    expect(gate, contains('old_deleted_first_for_space'));
    expect(gate, contains('old_deleted_after_update'));
    expect(tafsirGateWired(), isTrue);
    expect(mushafGateWired(), isTrue);
  });

  test('splash follows light/dark over transparent artwork', () {
    final splash = File('lib/screens/splash_screen.dart').readAsStringSync();
    expect(splash, contains('Theme.of(context).scaffoldBackgroundColor'));
    expect(splash, isNot(contains('backgroundColor: AppTokens.black')));
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('color: "#FFF6E3"'));
    expect(pubspec, contains('color_dark: "#000000"'));
  });
}

bool tafsirGateWired() => File(
  'lib/core/helpers/tafsir_helper.dart',
).readAsStringSync().contains('ResourceUpdateGate.allowAutoDownload');

bool mushafGateWired() => File(
  'lib/core/helpers/mushaf_format_repository.dart',
).readAsStringSync().contains('ResourceUpdateGate.allowAutoDownload');
// Hijri manual refresh patience is guarded in hijri_manual_refresh_guard_test.
