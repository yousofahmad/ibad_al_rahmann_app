import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/models/mistake_model.dart';
import 'package:quran/quran.dart' as quran;

/// خدمة أخطاء المصحف الشخصي — صندوق Hive على نمط BookmarkService.
///
/// صناديق Hive:
/// - `mushaf_mistakes` (Box<MistakeModel>): خطأ واحد لكل (كلمة × نطاق).
///   المفتاح `"<surah>_<ayah>_<wordPosition>"` مسبوقًا بمؤهِّل النطاق
///   (`g_` عام، `s_` طالب، `t_<studentId>_` معلم) حتى تبقى أخطاء كل طالب
///   منفصلة.
/// - `mushaf_students` (Box<String>): قائمة طلاب وضع المعلم — كل قيمة
///   سلسلة JSON لـ MushafStudent والمفتاح هو معرّف الطالب. لا تحتاج محوّلًا.
class MushafMistakeService {
  static const String boxName = 'mushaf_mistakes';
  static const String studentsBoxName = 'mushaf_students';

  /// مفاتيح SharedPreferences لأوضاع المصحف الشخصي (متفق عليها).
  static const String teacherModeKey = 'mushaf_mode_teacher';
  static const String studentModeKey = 'mushaf_mode_student';
  static const String generalModeKey = 'mushaf_mode_general';

  /// معرّف الطالب النشط في وضع المعلم.
  static const String activeStudentIdKey = 'mushaf_active_student_id';

  static Box<MistakeModel>? _box;
  static Box<String>? _studentsBox;

  static Future<void> init() async {
    // Reopen if a previous Hive.close() (e.g. in tests) left a stale box.
    if (_box == null || !_box!.isOpen) {
      _box = await Hive.openBox<MistakeModel>(boxName);
    }
    if (_studentsBox == null || !_studentsBox!.isOpen) {
      _studentsBox = await Hive.openBox<String>(studentsBoxName);
    }
  }

  static bool get isInitialized =>
      _box != null && _box!.isOpen;

  static Box<MistakeModel> get box {
    if (_box == null) {
      throw Exception('MushafMistakeService not initialized. Call init() first.');
    }
    return _box!;
  }

  static Box<String> get studentsBox {
    if (_studentsBox == null) {
      throw Exception('MushafMistakeService not initialized. Call init() first.');
    }
    return _studentsBox!;
  }

  /// ValueListenable للواجهة — تُعيد رسم الصفحة/القائمة عند تغيّر الأخطاء.
  /// (مكشوفة هنا لأن Box.listenable امتداد من hive_flutter وليست جزءًا
  /// من Box نفسه، فلا داعي لاستيراد hive_flutter في كل ويدجت.)
  static ValueListenable<Box<MistakeModel>> listenable() =>
      box.listenable();

  // ── الأوضاع (3 تبديلات) ──────────────────────────────────────────────

  /// قراءة آمنة لمفتاح وضع: إن لم تكن SharedPreferences مهيأة بعد
  /// (اختبارات ويدجت مثلًا) نرجع false — أي بدون أي واجهة تعليم —
  /// بدل أن ينهار بناء الصفحة.
  static bool _modeFlag(String key) {
    try {
      return CacheHelper.prefs.getBool(key) ?? false;
    } catch (_) {
      return false;
    }
  }

  static bool get isTeacherMode => _modeFlag(teacherModeKey);

  static bool get isStudentMode => _modeFlag(studentModeKey);

  static bool get isGeneralMode => _modeFlag(generalModeKey);

  /// أي وضع مفعّل؟ إذا لم يكن أي وضع مفعّلًا يظهر المصحف بشكل طبيعي
  /// تمامًا — بدون أي واجهة تعليم.
  static bool get isMarkingEnabled =>
      isTeacherMode || isStudentMode || isGeneralMode;

  /// تفعيل وضع المعلم يطفئ وضع الطالب (متنافيان)، والعكس صحيح.
  /// الوضع العام يجمع مع أيٍّ منهما.
  static Future<void> setTeacherMode(bool value) async {
    await CacheHelper.prefs.setBool(teacherModeKey, value);
    if (value) {
      await CacheHelper.prefs.setBool(studentModeKey, false);
    }
  }

  static Future<void> setStudentMode(bool value) async {
    await CacheHelper.prefs.setBool(studentModeKey, value);
    if (value) {
      await CacheHelper.prefs.setBool(teacherModeKey, false);
    }
  }

  static Future<void> setGeneralMode(bool value) async {
    await CacheHelper.prefs.setBool(generalModeKey, value);
  }

  /// النطاقات المفعّلة حاليًا.
  static List<MistakeScope> get enabledScopes {
    final scopes = <MistakeScope>[];
    if (isGeneralMode) scopes.add(MistakeScope.general);
    if (isStudentMode) scopes.add(MistakeScope.student);
    if (isTeacherMode) scopes.add(MistakeScope.teacher);
    return scopes;
  }

  /// النطاق الأساسي الذي تُحفظ فيه الأخطاء الجديدة:
  /// المعلم أولًا، ثم الطالب، ثم العام.
  static MistakeScope get activeScope {
    if (isTeacherMode) return MistakeScope.teacher;
    if (isStudentMode) return MistakeScope.student;
    return MistakeScope.general;
  }

  // ── الطلاب (وضع المعلم) ─────────────────────────────────────────────

  static List<MushafStudent> getStudents() {
    if (_studentsBox == null || !_studentsBox!.isOpen) return [];
    final students = <MushafStudent>[];
    for (final raw in _studentsBox!.values) {
      try {
        students.add(
          MushafStudent.fromJson(jsonDecode(raw) as Map<String, dynamic>),
        );
      } catch (_) {
        // تجاهل سجل تالف واحد بدل كسر القائمة كلها.
      }
    }
    students.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return students;
  }

  static String? get activeStudentId {
    try {
      return CacheHelper.prefs.getString(activeStudentIdKey);
    } catch (_) {
      return null;
    }
  }

  static Future<void> setActiveStudentId(String? id) async {
    if (id == null) {
      await CacheHelper.prefs.remove(activeStudentIdKey);
    } else {
      await CacheHelper.prefs.setString(activeStudentIdKey, id);
    }
  }

  /// الطالب النشط: المحفوظ إن وُجد، وإلا أول طالب في القائمة.
  static MushafStudent? get activeStudent {
    final students = getStudents();
    if (students.isEmpty) return null;
    final id = activeStudentId;
    if (id != null) {
      for (final s in students) {
        if (s.id == id) return s;
      }
    }
    return students.first;
  }

  static Future<MushafStudent> addStudent(String name) async {
    final trimmed = name.trim();
    final student = MushafStudent(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: trimmed.isEmpty ? 'طالب' : trimmed,
    );
    await studentsBox.put(student.id, jsonEncode(student.toJson()));
    // أول طالب يضاف يصبح النشط تلقائيًا.
    if (activeStudentId == null) {
      await setActiveStudentId(student.id);
    }
    return student;
  }

  static Future<void> removeStudent(String id) async {
    await studentsBox.delete(id);
    if (activeStudentId == id) {
      await setActiveStudentId(null);
    }
    // حذف كل أخطاء هذا الطالب معه.
    final keys = box.keys
        .whereType<String>()
        .where((k) => k.startsWith('t_${id}_'))
        .toList();
    for (final key in keys) {
      await box.delete(key);
    }
  }

  // ── مفاتيح الصندوق ──────────────────────────────────────────────────

  static String keyFor({
    required int surah,
    required int ayah,
    required int wordPosition,
    required MistakeScope scope,
    String? studentId,
  }) {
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

  static String _primaryKey(int surah, int ayah, int wordPosition) {
    final scope = activeScope;
    return keyFor(
      surah: surah,
      ayah: ayah,
      wordPosition: wordPosition,
      scope: scope,
      studentId: scope == MistakeScope.teacher
          ? activeStudent?.id
          : null,
    );
  }

  // ── CRUD ────────────────────────────────────────────────────────────

  static Future<void> saveMistake(MistakeModel mistake) async {
    await box.put(mistake.uniqueKey, mistake);
  }

  static Future<void> deleteMistake(MistakeModel mistake) async {
    await box.delete(mistake.uniqueKey);
  }

  static Future<void> deleteByKey(String key) async {
    await box.delete(key);
  }

  /// خطأ الكلمة في نطاق معيّن (null إن لم يوجد).
  static MistakeModel? getMistake({
    required int surah,
    required int ayah,
    required int wordPosition,
    required MistakeScope scope,
    String? studentId,
  }) {
    return box.get(
      keyFor(
        surah: surah,
        ayah: ayah,
        wordPosition: wordPosition,
        scope: scope,
        studentId: studentId,
      ),
    );
  }

  /// خطأ الكلمة في النطاق الأساسي (الذي يحرّره شيت التعليم).
  static MistakeModel? getMistakeForActiveScope(
    int surah,
    int ayah,
    int wordPosition,
  ) {
    return box.get(_primaryKey(surah, ayah, wordPosition));
  }

  /// هل الكلمة معلَّمة في أي نطاق مفعّل؟ (يستخدم للتلوين الأحمر في الصفحة)
  static bool hasMistake(int surah, int ayah, int wordPosition) {
    return getMistakesForWord(surah, ayah, wordPosition).isNotEmpty;
  }

  /// أخطاء الكلمة في كل النطاقات المفعّلة (فارغة إن لم توجد).
  /// تستخدمها الصفحة لتقرير شكل التلوين: تشكيل فقط → حمراء التشكيل
  /// فقط؛ أي نوع آخر → خلفية حمراء للكلمة كلها (القاعدة 34).
  static List<MistakeModel> getMistakesForWord(
    int surah,
    int ayah,
    int wordPosition,
  ) {
    final mistakes = <MistakeModel>[];
    for (final scope in enabledScopes) {
      final mistake = getMistake(
        surah: surah,
        ayah: ayah,
        wordPosition: wordPosition,
        scope: scope,
        studentId: scope == MistakeScope.teacher
            ? activeStudent?.id
            : null,
      );
      if (mistake != null) mistakes.add(mistake);
    }
    return mistakes;
  }

  static List<MistakeModel> getAllMistakes() {
    return box.values.toList();
  }

  static List<MistakeModel> getMistakesForSurah(int surah) {
    return box.values.where((m) => m.surah == surah).toList();
  }

  static List<MistakeModel> getMistakesForStudent(String studentId) {
    return box.values
        .where((m) => m.scope == MistakeScope.teacher && m.studentId == studentId)
        .toList();
  }

  /// أخطاء النطاقات المفعّلة فقط — ما يظهر في القائمة افتراضيًا.
  static List<MistakeModel> getMistakesForEnabledScopes() {
    final scopes = enabledScopes.toSet();
    return box.values.where((m) => scopes.contains(m.scope)).toList();
  }

  static int get count => box.length;

  static Future<void> clearAll() async {
    await box.clear();
  }

  // ── إحصائيات القائمة ────────────────────────────────────────────────

  static MistakeType? mostFrequentType(List<MistakeModel> mistakes) {
    if (mistakes.isEmpty) return null;
    final counts = <MistakeType, int>{};
    for (final m in mistakes) {
      counts[m.mistakeType] = (counts[m.mistakeType] ?? 0) + 1;
    }
    MistakeType? top;
    var topCount = 0;
    counts.forEach((type, c) {
      if (c > topCount) {
        top = type;
        topCount = c;
      }
    });
    return top;
  }

  static int? surahWithMostMistakes(List<MistakeModel> mistakes) {
    if (mistakes.isEmpty) return null;
    final counts = <int, int>{};
    for (final m in mistakes) {
      counts[m.surah] = (counts[m.surah] ?? 0) + 1;
    }
    int? top;
    var topCount = 0;
    counts.forEach((surah, c) {
      if (c > topCount) {
        top = surah;
        topCount = c;
      }
    });
    return top;
  }

  // ── الكلمة باليونيكود + زخرفة نهاية الآية ───────────────────────────
  //
  // word.text في قاعدة بيانات المصحف رمز PUA واحد يُقرأ بخط QPC فقط.
  // اليونيكود موجود على مستوى الآية (باكدج quran المحلي عبر getVerse)،
  // فيُشتق بتقسيم نص الآية على المسافات.
  //
  // تم التحقق من التقسيم مقابل قاعدة البيانات (83,668 صفًا، 6,236 آية):
  // يطابق عدد كلمات المصحف الحقيقي في 6,230 آية من 6,236. الاستثناءات
  // الست (كلمة يونيكود واحدة تقابل كلمتين في المصحف أو العكس) مذكورة
  // أدناه مع عدد الكلمات الحقيقي من قاعدة البيانات، ويُرجع
  // unicodeWordFor فيها null بدل كلمة خاطئة بإزاحة موضع واحد.

  /// الآيات التي يختلف فيها تقسيم اليونيكود عن ترتيب كلمات المصحف،
  /// مع عدد الكلمات الحقيقي في المصحف (من قاعدة البيانات، MAX(word) - 1).
  static const Map<String, int> _splitExceptionRealWordCounts = {
    '15:7': 8, // "لَّوْمَا" كلمتان في المصحف
    '27:20': 12, // "مَالِيَ لَآ" كلمات المصحف أكثر بواحدة
    '36:22': 8, // "وَمَالِيَ لَآ" كلمات المصحف أكثر بواحدة
    '37:130': 3, // "إِلْ يَاسِينَ" كلمة واحدة في المصحف
    '37:164': 6, // "وَمَا مِنَّا" كلمتان في المصحف
    '41:47': 28, // "۞إِلَيْهِ" + "مَا مِنَّا" — إزاحة من أول الآية
  };

  static bool isUnicodeSplitReliable(int surah, int ayah) {
    return !_splitExceptionRealWordCounts.containsKey('$surah:$ayah');
  }

  /// عدد الكلمات الحقيقية في الآية (بدون زخرفة النهاية).
  /// يرجع 0 إن تعذّر تحديد الآية.
  static int realWordCount(int surah, int ayah) {
    final exception = _splitExceptionRealWordCounts['$surah:$ayah'];
    if (exception != null) return exception;
    try {
      final verse = quran.getVerse(surah, ayah);
      return verse.split(' ').where((w) => w.isNotEmpty).length;
    } catch (_) {
      return 0;
    }
  }

  /// الكلمة باليونيكود لموضع معيّن (الموضع يبدأ من 1).
  /// يرجع null في الآيات الست الاستثنائية أو خارج النطاق — فيُعرض
  /// بديل نصي (رقم الكلمة + السورة/الآية) بدل كلمة خاطئة.
  static String? unicodeWordFor(int surah, int ayah, int position) {
    if (position < 1) return null;
    if (!isUnicodeSplitReliable(surah, ayah)) return null;
    try {
      final words = quran
          .getVerse(surah, ayah)
          .split(' ')
          .where((w) => w.isNotEmpty)
          .toList();
      if (position > words.length) return null;
      return words[position - 1];
    } catch (_) {
      return null;
    }
  }

  /// هل هذا الصف هو زخرفة نهاية الآية ﴿n﴾ وليس كلمة حقيقية؟
  /// في قاعدة البيانات آخر صف في كل آية هو الزخرفة، وموضعه يساوي
  /// عدد كلمات الآية + 1 — ولا يجوز تعليمه أبدًا.
  static bool isAyahEndOrnament({
    required int surah,
    required int ayah,
    required int? position,
  }) {
    if (position == null) return true;
    final count = realWordCount(surah, ayah);
    if (count <= 0) return true;
    return position > count;
  }

  /// هل الكلمة قابلة للتعليم؟ (موضع حقيقي داخل الآية، وليس الزخرفة)
  static bool isWordMarkable({
    required int surah,
    required int ayah,
    required int? position,
  }) {
    if (position == null || position < 1) return false;
    return !isAyahEndOrnament(surah: surah, ayah: ayah, position: position);
  }
}
