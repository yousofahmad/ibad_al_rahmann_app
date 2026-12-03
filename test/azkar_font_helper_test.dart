import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/core/helpers/azkar_font_helper.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';

/// Raddid #3: azkar font choice — persistence, defaults, and the option list.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await CacheHelper.init();
  });

  test('defaults to Amiri when nothing is chosen', () {
    expect(AzkarFontHelper.currentFamily(), AppConsts.amiri);
    expect(AzkarFontHelper.currentOption().family, AppConsts.amiri);
    expect(AzkarFontHelper.labelFor(AppConsts.amiri), 'أميري');
  });

  test('persists and reads back the chosen font', () async {
    await AzkarFontHelper.saveFamily(AppConsts.cairo);
    expect(AzkarFontHelper.currentFamily(), AppConsts.cairo);
    expect(AzkarFontHelper.currentOption().label, 'القاهرة');
    expect(
      CacheHelper.prefs.getString(AzkarFontHelper.prefsKey),
      AppConsts.cairo,
    );
  });

  test('unknown stored value falls back to Amiri', () async {
    await CacheHelper.prefs.setString(AzkarFontHelper.prefsKey, 'NoSuchFont');
    expect(AzkarFontHelper.currentFamily(), AppConsts.amiri);
  });

  test('all six options map to families declared in pubspec', () {
    expect(AzkarFontHelper.options.length, 6);
    expect(
      AzkarFontHelper.options.map((o) => o.family),
      containsAll([
        AppConsts.amiri,
        AppConsts.cairo,
        AppConsts.harmattan,
        AppConsts.expoArabic,
        AppConsts.uthmanic,
        AppConsts.motoNastaliq,
      ]),
    );
    // Every option has a non-empty Arabic display label.
    for (final option in AzkarFontHelper.options) {
      expect(option.label.trim().isNotEmpty, isTrue);
    }
  });
}
