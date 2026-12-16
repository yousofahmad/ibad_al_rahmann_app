import 'dart:convert';

import 'package:ibad_al_rahmann/models/mistake_model.dart';
import 'package:ibad_al_rahmann/services/mushaf_mistake_service.dart';
import 'package:quran/quran.dart' as quran;

/// مشاركة ملف أخطاء المصحف الشخصي بين المعلم والطالب (المرحلة الأولى:
/// ملف JSON يُرسل بأي وسيلة — واتساب، بلوتوث، إلخ — ويُستورد بالدمج).
///
/// صيغة الملف (versioned):
/// ```json
/// {
///   "format": "ibad_mushaf_mistakes",
///   "formatVersion": 1,
///   "app": "عباد الرحمن",
///   "appVersion": "1.2.0",
///   "studentName": "اسم الطالب",
///   "scope": "teacher",
///   "exportedAt": "2026-12-16T12:00:00.000",
///   "mistakes": [ { ...MistakeModel.toJson() } ]
/// }
/// ```
///
/// قواعد الاستيراد:
/// - يُتحقق من الملف كاملًا قبل أي كتابة — ملف تالف أو غريب يُرفض
///   برسالة عربية واضحة ولا يُكتب منه شيء (لا كتابة جزئية أبدًا).
/// - الدمج لا يمسح الموجود أبدًا: الكلمة المعلَّمة أصلًا في وجهة
///   الدمج تُتخطى (التخزين خطأ واحد لكل كلمة × نطاق)، والمكرر داخل
///   الملف نفسه يُتخطى أيضًا. يُرجع عدد المُضاف والمُتخطى.
class MistakesShareService {
  static const String formatMarker = 'ibad_mushaf_mistakes';
  static const int currentFormatVersion = 1;

  /// حد أقصى معقول لعدد الأخطاء في ملف واحد (حماية من ملفات ضخمة/غريبة).
  static const int maxMistakesPerFile = 10000;

  /// حد أقصى لحجم الملف بالبايت (5 ميجا — ملف أخطاء حقيقي أصغر بكثير).
  static const int maxFileBytes = 5 * 1024 * 1024;

  /// أخطاء وجهة معينة (عام / طالب نفسه / طالب عند المعلم).
  static List<MistakeModel> mistakesForTarget({
    required MistakeScope scope,
    String? studentId,
  }) {
    final all = MushafMistakeService.getAllMistakes();
    final list = all.where((m) {
      if (m.scope != scope) return false;
      if (scope == MistakeScope.teacher) return m.studentId == studentId;
      return true;
    }).toList();
    list.sort((a, b) {
      final bySurah = a.surah.compareTo(b.surah);
      if (bySurah != 0) return bySurah;
      final byAyah = a.ayah.compareTo(b.ayah);
      if (byAyah != 0) return byAyah;
      return a.wordPosition.compareTo(b.wordPosition);
    });
    return list;
  }

  /// بناء محتوى ملف التصدير كنص JSON.
  static String buildExportJson({
    required List<MistakeModel> mistakes,
    required String studentName,
    required MistakeScope scope,
    required String appVersion,
    DateTime? exportedAt,
  }) {
    final payload = <String, dynamic>{
      'format': formatMarker,
      'formatVersion': currentFormatVersion,
      'app': 'عباد الرحمن',
      'appVersion': appVersion,
      'studentName': studentName,
      'scope': scope.name,
      'exportedAt': (exportedAt ?? DateTime.now()).toIso8601String(),
      'mistakes': mistakes.map((m) => m.toJson()).toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// اسم ملف آمن للمشاركة (بدون مسافات/رموز تكسّر بعض التطبيقات).
  static String exportFileName({
    required String studentName,
    DateTime? exportedAt,
  }) {
    final date = exportedAt ?? DateTime.now();
    final stamp =
        '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    final safeName = studentName
        .trim()
        .replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return safeName.isEmpty
        ? 'ibad-mistakes-$stamp.json'
        : 'ibad-mistakes-$safeName-$stamp.json';
  }

  /// تحليل ملف مستورَد والتحقق منه كاملًا. يرمي [MistakesShareException]
  /// برسالة عربية عند أي مشكلة — ولا يكتب شيئًا في التخزين.
  static ParsedMistakesFile parseAndValidate(String content) {
    if (content.trim().isEmpty) {
      throw const MistakesShareException(
        'الملف فارغ — لا توجد أخطاء لاستيرادها.',
      );
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(content);
    } catch (_) {
      throw const MistakesShareException(
        'هذا الملف ليس ملف أخطاء صالحًا (ليس JSON). تأكد أنك اخترت ملف الأخطاء المُرسل من التطبيق.',
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw const MistakesShareException(
        'هذا الملف ليس ملف أخطاء من تطبيق عباد الرحمن.',
      );
    }
    if (decoded['format'] != formatMarker) {
      throw const MistakesShareException(
        'هذا الملف ليس ملف أخطاء من تطبيق عباد الرحمن.',
      );
    }
    final version = decoded['formatVersion'];
    if (version is! int || version < 1) {
      throw const MistakesShareException('إصدار صيغة ملف الأخطاء غير صالح.');
    }
    if (version > currentFormatVersion) {
      throw const MistakesShareException(
        'هذا الملف أُنشئ بإصدار أحدث من التطبيق. حدّث التطبيق ثم حاول مرة أخرى.',
      );
    }
    final rawMistakes = decoded['mistakes'];
    if (rawMistakes is! List) {
      throw const MistakesShareException(
        'ملف الأخطاء تالف: قائمة الأخطاء مفقودة.',
      );
    }
    if (rawMistakes.length > maxMistakesPerFile) {
      throw const MistakesShareException(
        'ملف الأخطاء كبير جدًا ولا يمكن استيراده.',
      );
    }
    final mistakes = <MistakeModel>[];
    for (var i = 0; i < rawMistakes.length; i++) {
      mistakes.add(_validateMistake(rawMistakes[i], i + 1));
    }
    final exportedAtRaw = decoded['exportedAt']?.toString();
    return ParsedMistakesFile(
      studentName: decoded['studentName']?.toString().trim() ?? '',
      scopeName: decoded['scope']?.toString() ?? '',
      appVersion: decoded['appVersion']?.toString() ?? '',
      exportedAt: exportedAtRaw == null
          ? null
          : DateTime.tryParse(exportedAtRaw),
      mistakes: mistakes,
    );
  }

  static MistakeModel _validateMistake(Object? raw, int index) {
    MistakesShareException bad(String why) => MistakesShareException(
      'ملف الأخطاء تالف: الخطأ رقم $index $why. لم يُستورد شيء.',
    );
    if (raw is! Map<String, dynamic>) throw bad('ليس سجلًا صالحًا');

    int requireInt(String key) {
      final v = raw[key];
      if (v is! int) throw bad('فيه قيمة «$key» غير صالحة');
      return v;
    }

    final surah = requireInt('surah');
    final ayah = requireInt('ayah');
    final wordPosition = requireInt('wordPosition');
    if (surah < 1 || surah > 114) throw bad('فيه رقم سورة خارج المصحف');
    final verseCount = quran.getVerseCount(surah);
    if (ayah < 1 || ayah > verseCount) {
      throw bad('فيه رقم آية خارج سورة ${quran.getSurahNameArabic(surah)}');
    }
    if (!MushafMistakeService.isWordMarkable(
      surah: surah,
      ayah: ayah,
      position: wordPosition,
    )) {
      throw bad('يشير إلى كلمة غير موجودة في الآية');
    }

    final typeName = raw['mistakeType']?.toString();
    final type = MistakeType.values
        .where((t) => t.name == typeName)
        .firstOrNull;
    if (type == null) throw bad('فيه نوع خطأ غير معروف');
    final contextName = raw['context']?.toString() ?? 'reading';
    final context = MistakeContext.values
        .where((c) => c.name == contextName)
        .firstOrNull;
    if (context == null) throw bad('فيه سياق غير معروف');

    int? optionalNonNegativeInt(String key) {
      final v = raw[key];
      if (v == null) return null;
      if (v is! int || v < 0) throw bad('فيه قيمة «$key» غير صالحة');
      return v;
    }

    final letterIndex = optionalNonNegativeInt('letterIndex');
    final markIndex = optionalNonNegativeInt('markIndex');
    final wordIdRaw = raw['wordId'];
    if (wordIdRaw != null && wordIdRaw is! int) {
      throw bad('فيه معرّف كلمة غير صالح');
    }
    final note = raw['note'];
    if (note != null && note is! String) throw bad('فيه ملاحظة غير صالحة');

    DateTime parseDate(String key) {
      final v = raw[key]?.toString();
      if (v == null || v.isEmpty) return DateTime.now();
      final parsed = DateTime.tryParse(v);
      if (parsed == null) throw bad('فيه تاريخ غير صالح');
      return parsed;
    }

    // الكلمة باليونيكود تُشتق محليًا عند غيابها حتى تظهر في القائمة
    // حتى لو أُنشئ الملف من نسخة لا تملؤها.
    var wordTextUnicode = raw['wordTextUnicode']?.toString() ?? '';
    if (wordTextUnicode.isEmpty) {
      wordTextUnicode =
          MushafMistakeService.unicodeWordFor(surah, ayah, wordPosition) ?? '';
    }

    return MistakeModel(
      surah: surah,
      ayah: ayah,
      wordPosition: wordPosition,
      wordId: wordIdRaw as int?,
      wordText: raw['wordText']?.toString() ?? '',
      wordTextUnicode: wordTextUnicode,
      mistakeTypeIndex: type.index,
      note: note as String? ?? '',
      contextIndex: context.index,
      // النطاق/الطالب يُضبطان عند الدمج حسب وجهة الاستيراد — لا نثق
      // بما في الملف حتى لا تذهب أخطاء طالب إلى طالب آخر بالخطأ.
      scopeIndex: MistakeScope.general.index,
      createdAt: parseDate('createdAt'),
      updatedAt: parseDate('updatedAt'),
      letterIndex: letterIndex,
      markIndex: markIndex,
    );
  }

  /// خطة الدمج (نقية، قابلة للاختبار): ما سيُضاف وما سيُتخطى.
  ///
  /// [existingKeys] مفاتيح الصندوق الحالية لوجهة الدمج. الكلمة
  /// الموجودة أصلًا — بأي نوع خطأ — تُتخطى ولا تُستبدل أبدًا،
  /// والمكرر داخل الملف (نفس الكلمة، حتى لو اختلف النوع/الحرف)
  /// يُتخطى بعد أول مرة.
  static MistakesMergePlan planMerge({
    required List<MistakeModel> incoming,
    required Set<String> existingKeys,
    required MistakeScope targetScope,
    String? targetStudentId,
  }) {
    final seen = {...existingKeys};
    final toAdd = <MistakeModel>[];
    var skipped = 0;
    for (final m in incoming) {
      final key = MushafMistakeService.keyFor(
        surah: m.surah,
        ayah: m.ayah,
        wordPosition: m.wordPosition,
        scope: targetScope,
        studentId: targetStudentId,
      );
      if (seen.contains(key)) {
        skipped++;
        continue;
      }
      seen.add(key);
      toAdd.add(
        m.copyWith(
          scopeIndex: targetScope.index,
          studentId: targetScope == MistakeScope.teacher
              ? targetStudentId
              : null,
        ),
      );
    }
    return MistakesMergePlan(toAdd: toAdd, skipped: skipped);
  }

  /// تنفيذ الدمج بعد التحقق الكامل: يضيف الجديد فقط، ولا يمسح أو
  /// يستبدل أي خطأ موجود. يرجع (المُضاف، المُتخطى).
  static Future<MistakesMergeResult> mergeInto({
    required ParsedMistakesFile file,
    required MistakeScope targetScope,
    String? targetStudentId,
  }) async {
    final existingKeys = MushafMistakeService.box.keys
        .whereType<String>()
        .toSet();
    final plan = planMerge(
      incoming: file.mistakes,
      existingKeys: existingKeys,
      targetScope: targetScope,
      targetStudentId: targetStudentId,
    );
    for (final mistake in plan.toAdd) {
      await MushafMistakeService.saveMistake(mistake);
    }
    return MistakesMergeResult(added: plan.toAdd.length, skipped: plan.skipped);
  }
}

/// ملف أخطاء بعد التحقق الكامل منه (جاهز للدمج).
class ParsedMistakesFile {
  final String studentName;
  final String scopeName;
  final String appVersion;
  final DateTime? exportedAt;
  final List<MistakeModel> mistakes;

  const ParsedMistakesFile({
    required this.studentName,
    required this.scopeName,
    required this.appVersion,
    required this.exportedAt,
    required this.mistakes,
  });
}

class MistakesMergePlan {
  final List<MistakeModel> toAdd;
  final int skipped;

  const MistakesMergePlan({required this.toAdd, required this.skipped});
}

class MistakesMergeResult {
  final int added;
  final int skipped;

  const MistakesMergeResult({required this.added, required this.skipped});
}

/// خطأ استيراد برسالة عربية جاهزة للعرض على المستخدم.
class MistakesShareException implements Exception {
  final String message;

  const MistakesShareException(this.message);

  @override
  String toString() => message;
}
