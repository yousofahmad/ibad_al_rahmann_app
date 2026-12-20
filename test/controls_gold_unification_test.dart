import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('controls gold theme, Mushaf exception, no brown overrides', () {
    final themes = File('lib/core/theme/app_themes.dart').readAsStringSync();
    expect(themes, contains('sliderTheme: _metallicSliderTheme(false)'));
    expect(themes, contains('sliderTheme: _metallicSliderTheme(true)'));
    expect(themes, contains('MetallicGold.brightGold'));
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final t = f.readAsStringSync();
      expect(t, isNot(contains('0xFFB8A888')), reason: f.path);
      expect(t, isNot(contains('0xFF6B5B3E')), reason: f.path);
      expect(t, isNot(contains('0xff1d8f83')), reason: f.path);
    }
    final fehres = File('lib/features/quran/ui/widgets/fehres/fehres_items_list_view.dart').readAsStringSync();
    expect(fehres, contains('MushafCard('));
    final reciter = File('lib/features/quran_reciters/data/models/reciter_model.dart').readAsStringSync();
    expect(reciter, contains('downloaded_audio_invalid'));
    expect(reciter, contains('isValidMp3File'));
  });
}
