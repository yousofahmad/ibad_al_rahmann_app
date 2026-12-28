import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String read(String path) => File(path).readAsStringSync();

void main() {
  test('splash image is clean alpha WebP, not baked corruption', () {
    final bytes = File('assets/images/mosque_bottom.webp').readAsBytesSync();
    expect(bytes.length, lessThan(200000));
    expect(String.fromCharCodes(bytes.take(4)), 'RIFF');
    // VP8X/VP8L carry alpha; plain VP8 (no alpha) was the corrupted
    // opaque bake with garbage colour blocks around the lanterns.
    final header = String.fromCharCodes(bytes.skip(12).take(4));
    expect(header, isNot('VP8 '));
  });

  test('splash visible clock starts after reveal', () {
    final s = read('lib/screens/splash_screen.dart');
    expect(s, contains('endOfFrame'));
    expect(s, contains('await _imageReady'));
    expect(s, isNot(contains('Future.wait([\n      Future.delayed')));
  });

  test('mushaf settings sheet root navigator and fresh panel', () {
    final s = read(
      'lib/features/quran/ui/widgets/menus/mushaf_settings_panel.dart',
    );
    expect(s, contains('useRootNavigator: true'));
    expect(s, contains('barrierColor: Colors.black38'));
    expect(s, contains('builder: (context, _) => Builder(builder: panel)'));
  });

  test('fehres cards rectangular, tight, no divider', () {
    for (final path in [
      'lib/features/quran/ui/widgets/fehres/fehres_items_list_view.dart',
      'lib/features/quran/ui/widgets/fehres/quran_fehres_dialog.dart',
    ]) {
      final s = read(path);
      expect(s, contains('borderRadius: 0'), reason: path);
      expect(s, contains('vertical: 0.5'), reason: path);
      expect(s, isNot(contains('Divider(color:')), reason: path);
    }
  });

  test('qibla refresh recreates its own stream', () {
    final s = read('lib/features/qiblah/qiblah_compass.dart');
    expect(s, contains('_createQiblahStream'));
    expect(s, contains('_streamGeneration++'));
    expect(s, isNot(contains('stream: FlutterQiblah.qiblahStream')));
    // Refresh must unregister the native sensor: cancel EVERY
    // compass subscription, wait, then resubscribe.
    expect(s, contains('_resetCompassSensor'));
    expect(s, contains('_accuracySub = null'));
    expect(s, contains('_qiblahCompassSub = null'));
    expect(s, contains('_probeSub = null'));
    expect(s, contains('onPressed: _refreshStatus'));
  });

  test('unlock host actually starts bar service; logger cannot recurse', () {
    final svc = read(
      'android/app/src/main/kotlin/app/ibad_al_rahmann/ScreenUnlockService.kt',
    );
    expect(svc, contains('bar_host_start_requested'));
    expect(svc, contains('PrayerNotificationService.barInstanceRunning'));
    final logger = read('lib/services/app_logger.dart');
    expect(logger, contains('_loggingFailure'));
    expect(logger, contains('notification_hijri_fallback'));
  });

  test('card glow lightened, not removed', () {
    final s = read('lib/core/design/widgets/gold_card.dart');
    expect(s, contains('GoldInnerGlow'));
    expect(s, contains('0.36'));
    expect(s, isNot(contains('0.58')));
  });
}
