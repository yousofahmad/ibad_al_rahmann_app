import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/app_colors.dart';
import 'package:ibad_al_rahmann/models/mistake_model.dart';
import 'package:ibad_al_rahmann/services/mistakes_share_service.dart';
import 'package:ibad_al_rahmann/services/mushaf_mistake_service.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';

/// وجهة أخطاء قابلة للمشاركة/الدمج: عام، أخطاء الطالب نفسه، أو طالب
/// معيّن عند المعلم.
class _MistakesTarget {
  final MistakeScope scope;
  final String? studentId;
  final String label;
  final int count;

  const _MistakesTarget({
    required this.scope,
    required this.studentId,
    required this.label,
    required this.count,
  });
}

List<_MistakesTarget> _allTargets() {
  int countFor(MistakeScope scope, String? studentId) =>
      MistakesShareService.mistakesForTarget(
        scope: scope,
        studentId: studentId,
      ).length;
  return [
    _MistakesTarget(
      scope: MistakeScope.general,
      studentId: null,
      label: 'أخطائي العامة',
      count: countFor(MistakeScope.general, null),
    ),
    _MistakesTarget(
      scope: MistakeScope.student,
      studentId: null,
      label: 'أخطائي كطالب',
      count: countFor(MistakeScope.student, null),
    ),
    for (final student in MushafMistakeService.getStudents())
      _MistakesTarget(
        scope: MistakeScope.teacher,
        studentId: student.id,
        label: 'الطالب: ${student.name}',
        count: countFor(MistakeScope.teacher, student.id),
      ),
  ];
}

const _cairo = TextStyle(fontFamily: 'cairo');

Future<void> _showMessage(
  BuildContext context, {
  required String title,
  required String body,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(
        title,
        textAlign: TextAlign.center,
        style: _cairo.copyWith(fontWeight: FontWeight.bold),
      ),
      content: Text(body, textAlign: TextAlign.center, style: _cairo),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('حسنًا', style: _cairo),
        ),
      ],
    ),
  );
}

Future<_MistakesTarget?> _pickTarget(
  BuildContext context, {
  required String title,
  required List<_MistakesTarget> targets,
  _MistakesTarget? initial,
}) {
  return showDialog<_MistakesTarget>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(
        title,
        textAlign: TextAlign.center,
        style: _cairo.copyWith(fontWeight: FontWeight.bold),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final target in targets)
            ListTile(
              leading: Icon(
                initial != null &&
                        initial.scope == target.scope &&
                        initial.studentId == target.studentId
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: AppColors.primaryGold,
              ),
              title: Text(target.label, style: _cairo),
              subtitle: Text('${target.count} خطأ', style: _cairo),
              onTap: () => Navigator.pop(context, target),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('إلغاء', style: _cairo),
        ),
      ],
    ),
  );
}

/// تصدير أخطاء وجهة مختارة إلى ملف JSON ومشاركته بنظام المشاركة —
/// المعلم يرسله للطالب أو الطالب يرسله لمعلمه بأي تطبيق.
Future<void> shareMistakesFile(BuildContext context) async {
  if (!MushafMistakeService.isInitialized) {
    await MushafMistakeService.init();
  }
  if (!context.mounted) return;
  final targets = _allTargets().where((t) => t.count > 0).toList();
  if (targets.isEmpty) {
    await _showMessage(
      context,
      title: 'لا توجد أخطاء للمشاركة',
      body: 'علّم خطأ واحدًا على الأقل في المصحف أولًا، ثم شارك ملف الأخطاء.',
    );
    return;
  }
  final target = targets.length == 1
      ? targets.first
      : await _pickTarget(
          context,
          title: 'مشاركة أخطاء مَن؟',
          targets: targets,
        );
  if (target == null || !context.mounted) return;

  final studentName = switch (target.scope) {
    MistakeScope.teacher => target.label.replaceFirst('الطالب: ', ''),
    MistakeScope.student => 'أخطائي كطالب',
    MistakeScope.general => 'أخطائي العامة',
  };
  final mistakes = MistakesShareService.mistakesForTarget(
    scope: target.scope,
    studentId: target.studentId,
  );
  var appVersion = '';
  try {
    appVersion = (await PackageInfo.fromPlatform()).version;
  } catch (_) {
    // إصدار التطبيق معلومة إضافية في الملف — غيابه لا يمنع المشاركة.
  }
  final now = DateTime.now();
  final json = MistakesShareService.buildExportJson(
    mistakes: mistakes,
    studentName: studentName,
    scope: target.scope,
    appVersion: appVersion,
    exportedAt: now,
  );
  try {
    final dir = await getTemporaryDirectory();
    final fileName = MistakesShareService.exportFileName(
      studentName: studentName,
      exportedAt: now,
    );
    final file = File('${dir.path}/$fileName');
    await file.writeAsString(json, encoding: utf8);
    if (!context.mounted) return;
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/json')],
        text:
            'ملف أخطاء المصحف الشخصي ($studentName) — '
            'افتحه من داخل تطبيق عباد الرحمن: المصحف الشخصي ← استيراد ملف أخطاء.',
      ),
    );
  } catch (_) {
    if (!context.mounted) return;
    await _showMessage(
      context,
      title: 'تعذّرت المشاركة',
      body: 'حدثت مشكلة أثناء تجهيز ملف الأخطاء. حاول مرة أخرى.',
    );
  }
}

/// استيراد ملف أخطاء مُرسل ودمجه في وجهة يختارها المستخدم — الدمج
/// يضيف الجديد فقط ولا يمسح أو يستبدل أي خطأ موجود.
Future<void> importMistakesFile(BuildContext context) async {
  if (!MushafMistakeService.isInitialized) {
    await MushafMistakeService.init();
  }
  if (!context.mounted) return;

  final FilePickerResult? result;
  try {
    result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
      withData: true,
    );
  } catch (_) {
    if (!context.mounted) return;
    await _showMessage(
      context,
      title: 'تعذّر فتح الملف',
      body: 'حدثت مشكلة أثناء اختيار الملف. حاول مرة أخرى.',
    );
    return;
  }
  if (result == null || result.files.isEmpty || !context.mounted) return;

  final picked = result.files.single;
  final bytes = picked.bytes;
  if (bytes == null) {
    await _showMessage(
      context,
      title: 'تعذّر قراءة الملف',
      body: 'لم نتمكن من قراءة الملف المختار. حاول مرة أخرى.',
    );
    return;
  }
  if (bytes.length > MistakesShareService.maxFileBytes) {
    await _showMessage(
      context,
      title: 'الملف كبير جدًا',
      body: 'هذا الملف أكبر من أن يكون ملف أخطاء. تأكد أنك اخترت الملف الصحيح.',
    );
    return;
  }

  final ParsedMistakesFile parsed;
  try {
    parsed = MistakesShareService.parseAndValidate(utf8.decode(bytes));
  } on MistakesShareException catch (e) {
    if (!context.mounted) return;
    await _showMessage(context, title: 'ملف غير صالح', body: e.message);
    return;
  } catch (_) {
    if (!context.mounted) return;
    await _showMessage(
      context,
      title: 'ملف غير صالح',
      body: 'هذا الملف ليس ملف أخطاء من تطبيق عباد الرحمن.',
    );
    return;
  }
  if (!context.mounted) return;

  if (parsed.mistakes.isEmpty) {
    await _showMessage(
      context,
      title: 'الملف فارغ',
      body: 'ملف الأخطاء هذا لا يحتوي على أي أخطاء.',
    );
    return;
  }

  // الوجهة الافتراضية: طالب عند المعلم يطابق اسمه اسم الملف، وإلا
  // الطالب النشط في وضع المعلم، وإلا أخطاء المستخدم كطالب/عام.
  final targets = _allTargets();
  _MistakesTarget? initial;
  if (MushafMistakeService.isTeacherMode) {
    for (final t in targets) {
      if (t.scope == MistakeScope.teacher &&
          t.label == 'الطالب: ${parsed.studentName}') {
        initial = t;
        break;
      }
    }
    initial ??= targets
        .where(
          (t) =>
              t.scope == MistakeScope.teacher &&
              t.studentId == MushafMistakeService.activeStudent?.id,
        )
        .firstOrNull;
  }
  initial ??= targets
      .where(
        (t) =>
            t.scope ==
            (MushafMistakeService.isStudentMode
                ? MistakeScope.student
                : MistakeScope.general),
      )
      .firstOrNull;

  final exportedDate = parsed.exportedAt == null
      ? ''
      : '\nتاريخ الإرسال: ${parsed.exportedAt!.day}/${parsed.exportedAt!.month}/${parsed.exportedAt!.year}';
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text(
        'استيراد ملف أخطاء',
        textAlign: TextAlign.center,
        style: TextStyle(fontFamily: 'cairo', fontWeight: FontWeight.bold),
      ),
      content: Text(
        'الملف باسم: ${parsed.studentName.isEmpty ? 'غير معروف' : parsed.studentName}'
        '\nعدد الأخطاء في الملف: ${parsed.mistakes.length}$exportedDate'
        '\n\nسيُدمج في: ${initial?.label ?? 'أخطائي العامة'}'
        '\nالأخطاء الموجودة أصلًا لن تُمسح أو تُستبدل.',
        textAlign: TextAlign.center,
        style: _cairo,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('إلغاء', style: _cairo),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('دمج الأخطاء', style: _cairo),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;

  // اختيار وجهة أخرى إن أراد — القائمة تظهر دائمًا عند وجود أكثر من
  // وجهة ممكنة (طلاب عند المعلم مثلًا) حتى لا تذهب الأخطاء لطالب خطأ.
  var destination = initial;
  if (targets.length > 1) {
    destination = await _pickTarget(
      context,
      title: 'دمج الأخطاء في أخطاء مَن؟',
      targets: targets,
      initial: initial,
    );
    if (destination == null || !context.mounted) return;
  }
  destination ??= targets.first;

  final merge = await MistakesShareService.mergeInto(
    file: parsed,
    targetScope: destination.scope,
    targetStudentId: destination.studentId,
  );
  if (!context.mounted) return;
  await _showMessage(
    context,
    title: 'تم الاستيراد',
    body:
        'أُضيف ${merge.added} خطأ إلى «${destination.label}»'
        '${merge.skipped > 0 ? '، وتُخطي ${merge.skipped} لأنه موجود أصلًا' : ''}.',
  );
}

/// زرا مشاركة/استيراد ملف الأخطاء — يُستخدمان في شاشة أوضاع المصحف
/// الشخصي وقائمة الأخطاء.
class MistakesShareButtons extends StatelessWidget {
  const MistakesShareButtons({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: MetallicButton.icon(
            onPressed: () => shareMistakesFile(context),
            icon: const Icon(Icons.share_rounded, color: MetallicGold.onGold),
            label: const Text(
              'مشاركة ملف الأخطاء',
              style: TextStyle(
                fontFamily: 'cairo',
                color: MetallicGold.onGold,
                fontWeight: FontWeight.bold,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryGold,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => importMistakesFile(context),
            icon: const Icon(Icons.file_download_rounded),
            label: const Text(
              'استيراد ملف أخطاء',
              style: TextStyle(
                fontFamily: 'cairo',
                fontWeight: FontWeight.bold,
              ),
            ),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              side: const BorderSide(color: AppColors.primaryGold),
            ),
          ),
        ),
      ],
    );
  }
}
