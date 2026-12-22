import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Regression guard (Yousef, Dec 22 2026): the Drive sync result
/// notification stopped arriving while sync itself kept working.
/// flutter_local_notifications resolves drawable names with
/// Resources.getIdentifier(name, "drawable", pkg), so names must be BARE
/// ('ic_drive'); '@drawable/ic_drive' resolves to 0 and the plugin throws
/// PlatformException(invalid_large_icon) — log 2026-12-20 19:22 shows
/// sync success followed by drive_sync_result_failed.
void main() {
  test('drive sync notification uses bare drawable names only', () {
    final source = File('lib/services/backup_service.dart').readAsStringSync();
    expect(source, contains("AndroidInitializationSettings('ic_stat_drive')"));
    expect(source, contains("icon: 'ic_stat_drive'"));
    expect(source, contains("DrawableResourceAndroidBitmap('ic_drive')"));
    expect(source, isNot(contains("('@drawable/")));
    expect(source, isNot(contains(": '@drawable/")));
    expect(source, isNot(contains("('@mipmap/")));
  });

  test('a drawable failure retries without the large icon and logs code', () {
    final source = File('lib/services/backup_service.dart').readAsStringSync();
    expect(source, contains('drive_sync_result_retry'));
    expect(source, contains('show(withLargeIcon: false)'));
    expect(source, contains("'platform_\${e.code}'"));
  });
}
