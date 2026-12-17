import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/services/tasbih_keys.dart';

/// Raddid #2 drift guard: the Android widget reads/writes these keys
/// natively with the "flutter." prefix (see WidgetTasbihHelper.kt). If a
/// Dart key is renamed here, the widget and the app silently diverge —
/// this test fails loudly instead.
void main() {
  test('TasbihKeys match the native widget keys (without flutter. prefix)',
      () {
    expect(TasbihKeys.counter, 'tasbeeh_counter');
    expect(TasbihKeys.target, 'tasbeeh_target');
    expect(TasbihKeys.targetMode, 'tasbeeh_target_mode');
    expect(TasbihKeys.zekr, 'tasbeeh_zekr');
  });

  // Yousef 2026-12-17: reaching the target must reset to 0, never stick.
  group('nextCount target reset', () {
    test('counts up below the target', () {
      expect(
        TasbihKeys.nextCount(current: 0, target: 33, targetMode: true),
        1,
      );
      expect(
        TasbihKeys.nextCount(current: 31, target: 33, targetMode: true),
        32,
      );
    });

    test('tap reaching the target resets to 0', () {
      expect(
        TasbihKeys.nextCount(current: 32, target: 33, targetMode: true),
        0,
      );
      expect(
        TasbihKeys.nextCount(current: 98, target: 99, targetMode: true),
        0,
      );
      expect(
        TasbihKeys.nextCount(current: 999, target: 1000, targetMode: true),
        0,
      );
    });

    test('counting continues after reset, never stuck', () {
      var count = 32;
      count = TasbihKeys.nextCount(
        current: count,
        target: 33,
        targetMode: true,
      );
      expect(count, 0);
      count = TasbihKeys.nextCount(
        current: count,
        target: 33,
        targetMode: true,
      );
      expect(count, 1);
    });

    test('legacy saved count at/past target resets on next tap', () {
      expect(
        TasbihKeys.nextCount(current: 33, target: 33, targetMode: true),
        0,
      );
      expect(
        TasbihKeys.nextCount(current: 50, target: 33, targetMode: true),
        0,
      );
    });

    test('open mode increments past any target', () {
      expect(
        TasbihKeys.nextCount(current: 33, target: 33, targetMode: false),
        34,
      );
      expect(
        TasbihKeys.nextCount(current: 1000, target: 33, targetMode: false),
        1001,
      );
    });

    test('completesRound only on the reaching tap in target mode', () {
      expect(
        TasbihKeys.completesRound(current: 32, target: 33, targetMode: true),
        isTrue,
      );
      expect(
        TasbihKeys.completesRound(current: 31, target: 33, targetMode: true),
        isFalse,
      );
      expect(
        TasbihKeys.completesRound(current: 32, target: 33, targetMode: false),
        isFalse,
      );
    });
  });

  test('native widget keys are the flutter.-prefixed Dart keys', () {
    const nativePrefix = 'flutter.';
    expect('$nativePrefix${TasbihKeys.counter}', 'flutter.tasbeeh_counter');
    expect('$nativePrefix${TasbihKeys.target}', 'flutter.tasbeeh_target');
    expect(
      '$nativePrefix${TasbihKeys.targetMode}',
      'flutter.tasbeeh_target_mode',
    );
    expect('$nativePrefix${TasbihKeys.zekr}', 'flutter.tasbeeh_zekr');
  });
}
