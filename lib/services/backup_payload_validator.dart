import 'package:quran/quran.dart' as quran;

/// Pure validation for backup payloads before any user data is changed.
class BackupPayloadValidator {
  const BackupPayloadValidator._();

  static bool isValid(Map<String, dynamic> data) {
    final version = data['version'];
    // Current exports are 1.2.0. Accept earlier major-one payloads, never
    // silently interpret a future/incompatible schema or a boolean as a version.
    if (version is! String || !RegExp(r'^1(?:\.\d+){0,2}$').hasMatch(version)) {
      return false;
    }
    if (data['preferences'] == null &&
        data['bookmarks'] == null &&
        data['khatmas'] == null &&
        data['mistakes'] == null &&
        data['mushaf_students'] == null) {
      return false;
    }
    return _isPreferences(data['preferences']) &&
        _isBookmarks(data['bookmarks']) &&
        _isKhatmas(data['khatmas']) &&
        _isMistakes(data['mistakes']) &&
        _isMushafStudents(data['mushaf_students']);
  }

  static bool _isPreferences(Object? value) {
    if (value == null) return true;
    if (value is! Map || value.keys.any((key) => key is! String)) return false;
    return value.values.every(_isPreferenceValue);
  }

  static bool _isPreferenceValue(Object? value) {
    if (value == null || value is bool || value is String) return true;
    if (value is num) return value.isFinite;
    return value is List &&
        value.every((item) => item is String || item == null);
  }

  static bool _isBookmarks(Object? value) {
    if (value == null) return true;
    if (value is! List) return false;
    return value.every((item) {
      if (item is! Map) return false;
      final surah = item['surahNumber'];
      final verse = item['verseNumber'];
      final timestamp = item['bookmarkedAt'];
      if (surah is! num || verse is! num || timestamp is! String) return false;
      if (!surah.isFinite ||
          !verse.isFinite ||
          surah % 1 != 0 ||
          verse % 1 != 0) {
        return false;
      }
      if (surah < 1 ||
          surah > 114 ||
          verse < 1 ||
          verse > quran.getVerseCount(surah.toInt())) {
        return false;
      }
      return DateTime.tryParse(timestamp) != null;
    });
  }

  static bool _isKhatmas(Object? value) =>
      value == null ||
      (value is Map && value.keys.every((key) => key is String));

  static const _mistakeTypes = {
    'tashkeel',
    'pronunciation',
    'letterSwap',
    'wordSwap',
    'omission',
    'addition',
  };
  static const _mistakeContexts = {'recitation', 'revision', 'reading'};
  static const _mistakeScopes = {'general', 'student', 'teacher'};

  static bool _isMistakes(Object? value) {
    if (value == null) return true;
    if (value is! List) return false;
    return value.every((item) {
      if (item is! Map) return false;
      final surah = item['surah'];
      final ayah = item['ayah'];
      final wordPosition = item['wordPosition'];
      final createdAt = item['createdAt'];
      final updatedAt = item['updatedAt'];
      if (surah is! num ||
          ayah is! num ||
          wordPosition is! num ||
          createdAt is! String ||
          updatedAt is! String) {
        return false;
      }
      if (!surah.isFinite ||
          !ayah.isFinite ||
          !wordPosition.isFinite ||
          surah % 1 != 0 ||
          ayah % 1 != 0 ||
          wordPosition % 1 != 0) {
        return false;
      }
      if (surah < 1 ||
          surah > 114 ||
          ayah < 1 ||
          ayah > quran.getVerseCount(surah.toInt()) ||
          wordPosition < 1) {
        return false;
      }
      if (item['mistakeType'] is! String ||
          !_mistakeTypes.contains(item['mistakeType'])) {
        return false;
      }
      if (item['context'] is! String ||
          !_mistakeContexts.contains(item['context'])) {
        return false;
      }
      if (item['scope'] is! String ||
          !_mistakeScopes.contains(item['scope'])) {
        return false;
      }
      if (item['scope'] == 'teacher' &&
          (item['studentId'] is! String ||
              (item['studentId'] as String).isEmpty)) {
        return false;
      }
      return DateTime.tryParse(createdAt) != null &&
          DateTime.tryParse(updatedAt) != null;
    });
  }

  static bool _isMushafStudents(Object? value) {
    if (value == null) return true;
    if (value is! List) return false;
    return value.every((item) {
      if (item is! Map) return false;
      final id = item['id'];
      final name = item['name'];
      if (id is! String || id.isEmpty) return false;
      if (name is! String || name.isEmpty) return false;
      final createdAt = item['createdAt'];
      return createdAt is String && DateTime.tryParse(createdAt) != null;
    });
  }
}
