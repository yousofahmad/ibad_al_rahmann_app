import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String read(String path) => File(path).readAsStringSync();

void main() {
  test('fasting month arrows: right previous, left next', () {
    final source = read('lib/screens/fasting_days_screen.dart');
    final selector = source.substring(source.indexOf('_buildMonthSelector'));
    expect(
      selector.indexOf('_changeMonth(-1)'),
      lessThan(selector.indexOf('_changeMonth(1)')),
    );
    expect(selector, contains("tooltip: 'الشهر السابق'"));
    expect(selector, contains("tooltip: 'الشهر التالي'"));
  });

  test('surah controllers: previous right, next left', () {
    final source = read(
      'lib/features/quran_audio/ui/widgets/surah_player_controllers.dart',
    );
    expect(
      source.indexOf('playPreviousSurah'),
      lessThan(source.indexOf('playNextSurah')),
    );
  });

  test('mini player next glyph points left', () {
    final source = read(
      'lib/features/quran_audio/ui/widgets/mini_player_bar.dart',
    );
    expect(source, contains('Icons.skip_previous_rounded'));
    expect(source, isNot(contains('Icons.skip_next_rounded')));
  });

  test('onboarding next button sits left of the indicator', () {
    final source = read('lib/screens/onboarding_screen.dart');
    expect(
      source.indexOf('SmoothPageIndicator('),
      lessThan(source.indexOf('MetallicButton(')),
    );
  });

  test('audio stop removes the media notification everywhere', () {
    for (final path in [
      'lib/main.dart',
      'lib/core/helpers/app_initializer.dart',
    ]) {
      expect(read(path), contains('androidResumeOnClick: false'), reason: path);
    }
    final surah = read(
      'lib/features/quran_audio/logic/quran_player/quran_player_cubit.dart',
    );
    expect(surah, contains('media_notification_removed'));
    expect(surah, contains("'reason': 'external_stop'"));
    final verse = read(
      'lib/features/quran/bloc/verse_player/verse_player_cubit.dart',
    );
    expect(verse, contains('media_notification_removed'));
  });
}
