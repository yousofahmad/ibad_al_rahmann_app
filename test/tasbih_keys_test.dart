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
