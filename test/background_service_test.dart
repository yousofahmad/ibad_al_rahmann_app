import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/services/background_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('app.ibad_al_rahmann/native_notifications');

  group('BackgroundService battery info', () {
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('formats level + charging state from native', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        if (call.method == 'getBatteryInfo') {
          return <String, dynamic>{'level': 23, 'charging': false};
        }
        return null;
      });

      expect(
        await BackgroundService.getBatteryInfo(),
        'Battery: 23% charging=false',
      );
    });

    test('unknown when native returns null', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async => null);

      expect(await BackgroundService.getBatteryInfo(), 'Battery: unknown');
    });

    test('unknown when the channel throws', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        throw PlatformException(code: 'UNAVAILABLE');
      });

      expect(await BackgroundService.getBatteryInfo(), 'Battery: unknown');
    });

    test('formatBatteryInfo rejects bad values', () {
      expect(BackgroundService.formatBatteryInfo(null), 'Battery: unknown');
      expect(
        BackgroundService.formatBatteryInfo({'level': -1, 'charging': true}),
        'Battery: unknown',
      );
      expect(
        BackgroundService.formatBatteryInfo({'level': 101, 'charging': true}),
        'Battery: unknown',
      );
      expect(
        BackgroundService.formatBatteryInfo({'level': 50}),
        'Battery: unknown',
      );
      expect(
        BackgroundService.formatBatteryInfo({'level': '23', 'charging': false}),
        'Battery: unknown',
      );
      expect(
        BackgroundService.formatBatteryInfo({'level': 100, 'charging': true}),
        'Battery: 100% charging=true',
      );
    });
  });
}
