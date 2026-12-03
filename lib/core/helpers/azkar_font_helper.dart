import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';

/// Raddid #3: user-chosen font for the azkar dhikr text.
///
/// The choice is persisted in SharedPreferences — the same CacheHelper
/// pattern the azkar screens already use — under [prefsKey], and read back
/// by azkar_page.dart and hisn_muslim_screen.dart when they render the
/// dhikr text. When nothing is chosen yet, the font is Amiri, the font the
/// screens used before this setting existed.
class AzkarFontOption {
  const AzkarFontOption({required this.family, required this.label});

  /// Font family name as declared in pubspec.yaml.
  final String family;

  /// Arabic display name shown in the settings picker.
  final String label;
}

class AzkarFontHelper {
  static const String prefsKey = 'azkar_font_family';

  static const List<AzkarFontOption> options = [
    AzkarFontOption(family: AppConsts.amiri, label: 'أميري'),
    AzkarFontOption(family: AppConsts.cairo, label: 'القاهرة'),
    AzkarFontOption(family: AppConsts.harmattan, label: 'هارماتان'),
    AzkarFontOption(family: AppConsts.expoArabic, label: 'إكسبو عربي'),
    AzkarFontOption(family: AppConsts.uthmanic, label: 'عثماني'),
    AzkarFontOption(family: AppConsts.motoNastaliq, label: 'نستعليق'),
  ];

  /// The font the screens used before this setting existed.
  static String get defaultFamily => AppConsts.amiri;

  /// The persisted choice, or the default when nothing was chosen (or the
  /// stored value is no longer a known option). Never throws: an
  /// uninitialised prefs instance (e.g. in a widget test) falls back to
  /// the default instead of crashing the screen.
  static String currentFamily() {
    try {
      final stored = CacheHelper.prefs.getString(prefsKey);
      if (stored != null &&
          options.any((option) => option.family == stored)) {
        return stored;
      }
    } catch (_) {
      // CacheHelper.prefs not initialised yet — use the default font.
    }
    return defaultFamily;
  }

  static AzkarFontOption currentOption() => options.firstWhere(
    (option) => option.family == currentFamily(),
    orElse: () => options.first,
  );

  static String labelFor(String family) => options
      .firstWhere(
        (option) => option.family == family,
        orElse: () => options.first,
      )
      .label;

  static Future<void> saveFamily(String family) async {
    await CacheHelper.prefs.setString(prefsKey, family);
  }
}
