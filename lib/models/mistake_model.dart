import 'package:hive/hive.dart';

part 'mistake_model.g.dart';

/// أنواع الأخطاء الستة في المصحف الشخصي.
enum MistakeType {
  tashkeel, // تشكيل
  pronunciation, // نطق
  letterSwap, // تبديل حرف
  wordSwap, // تبديل كلمة
  omission, // حذف
  addition, // زيادة
}

extension MistakeTypeLabel on MistakeType {
  String get label {
    switch (this) {
      case MistakeType.tashkeel:
        return 'تشكيل';
      case MistakeType.pronunciation:
        return 'نطق';
      case MistakeType.letterSwap:
        return 'تبديل حرف';
      case MistakeType.wordSwap:
        return 'تبديل كلمة';
      case MistakeType.omission:
        return 'حذف';
      case MistakeType.addition:
        return 'زيادة';
    }
  }

  static MistakeType fromName(String? name) {
    return MistakeType.values.firstWhere(
      (t) => t.name == name,
      orElse: () => MistakeType.tashkeel,
    );
  }

  static MistakeType fromIndex(int? index) {
    if (index == null || index < 0 || index >= MistakeType.values.length) {
      return MistakeType.tashkeel;
    }
    return MistakeType.values[index];
  }
}

/// السياق الذي حصل فيه الخطأ.
enum MistakeContext {
  recitation, // تسميع
  revision, // مراجعة
  reading, // قراءة
}

extension MistakeContextLabel on MistakeContext {
  String get label {
    switch (this) {
      case MistakeContext.recitation:
        return 'تسميع';
      case MistakeContext.revision:
        return 'مراجعة';
      case MistakeContext.reading:
        return 'قراءة';
    }
  }

  static MistakeContext fromName(String? name) {
    return MistakeContext.values.firstWhere(
      (c) => c.name == name,
      orElse: () => MistakeContext.reading,
    );
  }

  static MistakeContext fromIndex(int? index) {
    if (index == null || index < 0 || index >= MistakeContext.values.length) {
      return MistakeContext.reading;
    }
    return MistakeContext.values[index];
  }
}

/// النطاق الذي ينتمي إليه الخطأ — يحدد معرّف الطالب إن وُجد.
enum MistakeScope {
  general, // عام (المستخدم نفسه)
  student, // طالب (المستخدم كطالب)
  teacher, // معلم (خطأ طالب معيّن)
}

extension MistakeScopeLabel on MistakeScope {
  String get label {
    switch (this) {
      case MistakeScope.general:
        return 'عام';
      case MistakeScope.student:
        return 'طالب';
      case MistakeScope.teacher:
        return 'معلم';
    }
  }

  static MistakeScope fromName(String? name) {
    return MistakeScope.values.firstWhere(
      (s) => s.name == name,
      orElse: () => MistakeScope.general,
    );
  }

  static MistakeScope fromIndex(int? index) {
    if (index == null || index < 0 || index >= MistakeScope.values.length) {
      return MistakeScope.general;
    }
    return MistakeScope.values[index];
  }
}

/// خطأ واحد معلَّم على كلمة في المصحف.
///
/// المفتاح في صندوق Hive: "<surah>_<ayah>_<wordPosition>" مسبوقًا بمؤهِّل
/// النطاق حتى تبقى أخطاء كل طالب منفصلة:
/// - عام: `g_2_255_12`
/// - طالب: `s_2_255_12`
/// - معلم (طالب id = X): `t_X_2_255_12`
@HiveType(typeId: 1)
class MistakeModel extends HiveObject {
  @HiveField(0)
  final int surah;

  @HiveField(1)
  final int ayah;

  @HiveField(2)
  final int wordPosition;

  @HiveField(3)
  final int? wordId;

  /// لقطة من نص الكلمة كما في قاعدة بيانات المصحف (رمز PUA — للعرض بخط
  /// المصحف فقط، وليس نصًا عربيًا قابلًا للبحث).
  @HiveField(4)
  final String wordText;

  /// الكلمة باليونيكود (للقائمة والبحث) — تُملأ عند الحفظ بتقسيم نص الآية
  /// على المسافات. تكون فارغة في الآيات الست التي يختلف فيها التقسيم عن
  /// ترتيب كلمات المصحف (انظر MushafMistakeService.unicodeWordFor).
  @HiveField(5)
  final String wordTextUnicode;

  /// مخزّن كـ index من MistakeType.
  @HiveField(6)
  final int mistakeTypeIndex;

  @HiveField(7)
  final String note;

  /// مخزّن كـ index من MistakeContext.
  @HiveField(8)
  final int contextIndex;

  /// مخزّن كـ index من MistakeScope.
  @HiveField(9)
  final int scopeIndex;

  /// معرّف الطالب — له قيمة فقط عندما يكون النطاق teacher.
  @HiveField(10)
  final String? studentId;

  @HiveField(11)
  final DateTime createdAt;

  @HiveField(12)
  final DateTime updatedAt;

  /// موضع الحرف داخل الكلمة باليونيكود (يبدأ من 0، كل حرف مع تشكيله
  /// وحدة واحدة) — يحدد الحرف الذي وقع عليه الخطأ بالضبط (يوسف،
  /// 2026-12-14: «كل تشكيل لوحده ممكن اختاره في الكلمة ونفس الكلام
  /// للحروف»). null = الخطأ على الكلمة كلها (السجلات القديمة وخطأ
  /// تبديل كلمة). لخطأ التشكيل يتلوّن تشكيل هذا الحرف فقط، ولأنواع
  /// الحروف يتلوّن الحرف نفسه فقط — في التنسيقات اليونيكود؛ في خطوط
  /// PUA الكلمة رمز واحد فتبقى الخلفية الحمراء للكلمة كلها.
  @HiveField(13)
  final int? letterIndex;

  /// موضع علامة التشكيل داخل تشكيل الحرف المختار (يبدأ من 0) —
  /// لتعليم علامة واحدة بعينها (مثل الشدة دون الفتحة). null = كل
  /// تشكيل الحرف. له معنى فقط مع خطأ تشكيل و[letterIndex] غير null.
  @HiveField(14)
  final int? markIndex;

  MistakeModel({
    required this.surah,
    required this.ayah,
    required this.wordPosition,
    this.wordId,
    this.wordText = '',
    this.wordTextUnicode = '',
    required this.mistakeTypeIndex,
    this.note = '',
    required this.contextIndex,
    required this.scopeIndex,
    this.studentId,
    DateTime? createdAt,
    DateTime? updatedAt,
    this.letterIndex,
    this.markIndex,
  }) : createdAt = createdAt ?? DateTime.now(),
       updatedAt = updatedAt ?? DateTime.now();

  MistakeType get mistakeType => MistakeTypeLabel.fromIndex(mistakeTypeIndex);

  MistakeContext get context => MistakeContextLabel.fromIndex(contextIndex);

  MistakeScope get scope => MistakeScopeLabel.fromIndex(scopeIndex);

  /// المفتاح الفريد في الصندوق — يتضمن مؤهِّل النطاق/الطالب.
  String get uniqueKey {
    final base = '${surah}_${ayah}_$wordPosition';
    switch (scope) {
      case MistakeScope.general:
        return 'g_$base';
      case MistakeScope.student:
        return 's_$base';
      case MistakeScope.teacher:
        return 't_${studentId ?? 'unknown'}_$base';
    }
  }

  MistakeModel copyWith({
    int? surah,
    int? ayah,
    int? wordPosition,
    int? wordId,
    String? wordText,
    String? wordTextUnicode,
    int? mistakeTypeIndex,
    String? note,
    int? contextIndex,
    int? scopeIndex,
    String? studentId,
    DateTime? createdAt,
    DateTime? updatedAt,
    int? letterIndex,
    int? markIndex,
    bool clearLetterIndex = false,
    bool clearMarkIndex = false,
  }) {
    return MistakeModel(
      surah: surah ?? this.surah,
      ayah: ayah ?? this.ayah,
      wordPosition: wordPosition ?? this.wordPosition,
      wordId: wordId ?? this.wordId,
      wordText: wordText ?? this.wordText,
      wordTextUnicode: wordTextUnicode ?? this.wordTextUnicode,
      mistakeTypeIndex: mistakeTypeIndex ?? this.mistakeTypeIndex,
      note: note ?? this.note,
      contextIndex: contextIndex ?? this.contextIndex,
      scopeIndex: scopeIndex ?? this.scopeIndex,
      studentId: studentId ?? this.studentId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      letterIndex: clearLetterIndex ? null : (letterIndex ?? this.letterIndex),
      markIndex: clearMarkIndex ? null : (markIndex ?? this.markIndex),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'surah': surah,
      'ayah': ayah,
      'wordPosition': wordPosition,
      'wordId': wordId,
      'wordText': wordText,
      'wordTextUnicode': wordTextUnicode,
      'mistakeType': mistakeType.name,
      'note': note,
      'context': context.name,
      'scope': scope.name,
      'studentId': studentId,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      // Optional (2026-12-14): absent/null in older backups = whole
      // word. Older app versions ignore unknown keys on restore.
      'letterIndex': letterIndex,
      'markIndex': markIndex,
    };
  }

  factory MistakeModel.fromJson(Map<String, dynamic> json) {
    return MistakeModel(
      surah: (json['surah'] as num).toInt(),
      ayah: (json['ayah'] as num).toInt(),
      wordPosition: (json['wordPosition'] as num).toInt(),
      wordId: (json['wordId'] as num?)?.toInt(),
      wordText: json['wordText']?.toString() ?? '',
      wordTextUnicode: json['wordTextUnicode']?.toString() ?? '',
      mistakeTypeIndex: MistakeTypeLabel.fromName(
        json['mistakeType']?.toString(),
      ).index,
      note: json['note']?.toString() ?? '',
      contextIndex: MistakeContextLabel.fromName(
        json['context']?.toString(),
      ).index,
      scopeIndex: MistakeScopeLabel.fromName(json['scope']?.toString()).index,
      studentId: json['studentId']?.toString(),
      createdAt:
          DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse(json['updatedAt']?.toString() ?? '') ??
          DateTime.now(),
      letterIndex: (json['letterIndex'] as num?)?.toInt(),
      markIndex: (json['markIndex'] as num?)?.toInt(),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MistakeModel && other.uniqueKey == uniqueKey;
  }

  @override
  int get hashCode => uniqueKey.hashCode;
}

/// طالب في وضع المعلم — كل طالب له أخطاؤه الخاصة.
///
/// يُخزَّن كسلسلة JSON في صندوق `mushaf_students` (Box<String>، المفتاح هو
/// معرّف الطالب) — لا يحتاج محوّل Hive خاص به.
class MushafStudent {
  final String id;
  final String name;
  final DateTime createdAt;

  MushafStudent({required this.id, required this.name, DateTime? createdAt})
    : createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toJson() {
    return {'id': id, 'name': name, 'createdAt': createdAt.toIso8601String()};
  }

  factory MushafStudent.fromJson(Map<String, dynamic> json) {
    return MushafStudent(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      createdAt:
          DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}
