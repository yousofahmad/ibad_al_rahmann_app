import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ibad_al_rahmann/core/app_colors.dart';
import 'package:ibad_al_rahmann/models/mistake_model.dart';
import 'package:ibad_al_rahmann/services/mistakes_drive_link_service.dart';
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

String _targetStudentName(_MistakesTarget target) => switch (target.scope) {
  MistakeScope.teacher => target.label.replaceFirst('الطالب: ', ''),
  MistakeScope.student => 'أخطائي كطالب',
  MistakeScope.general => 'أخطائي العامة',
};

Future<bool> _confirmDriveScope(BuildContext context) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text(
        'ربط بملف درايف ثابت',
        textAlign: TextAlign.center,
        style: _cairo,
      ),
      content: const Text(
        'سيُنشأ ملف أخطاء واحد على درايف بلينك ثابت لا يتغير، '
        'والطرف الثاني يلصق اللينك مرة واحدة فقط ليربط، وبعدها '
        'تتحدث الأخطاء على نفس الملف تلقائيًا.\n\n'
        'لأن الملف يحرّره حساب آخر عبر اللينك، سيطلب التطبيق صلاحية '
        'وصول أوسع إلى درايف وقت الربط فقط. ومن يملك اللينك يستطيع '
        'تعديل الملف، فلا تنشره علنًا.',
        style: _cairo,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('إلغاء', style: _cairo),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('متابعة', style: _cairo),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// قسم ربط المعلم والطالب بملف درايف ثابت: إنشاء لينك، لصق لينك مرة
/// واحدة، حالة المزامنة، نسخ اللينك، وفك الربط.
class MistakesDriveLinkSection extends StatefulWidget {
  const MistakesDriveLinkSection({super.key});

  @override
  State<MistakesDriveLinkSection> createState() =>
      _MistakesDriveLinkSectionState();
}

class _MistakesDriveLinkSectionState extends State<MistakesDriveLinkSection> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    MistakesDriveLinkService.startAutoUpload();
    // تنزيل ودمج آخر نسخة عند فتح المصحف الشخصي، بهدوء.
    MistakesDriveLinkService.syncAllQuiet().then((_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } on MistakesDriveException catch (e) {
      if (mounted) {
        await _showMessage(context, title: 'ربط درايف', body: e.message);
      }
    } catch (_) {
      if (mounted) {
        await _showMessage(
          context,
          title: 'ربط درايف',
          body: 'حدثت مشكلة غير متوقعة. أخطاؤك عندك لم تتغير، حاول مرة أخرى.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _create() async {
    if (!await _confirmDriveScope(context) || !mounted) return;
    final target = await _pickTarget(
      context,
      title: 'إنشاء ملف درايف لأخطاء مَن؟',
      targets: _allTargets(),
    );
    if (target == null || !mounted) return;
    await _run(() async {
      final binding = await MistakesDriveLinkService.createLink(
        scope: target.scope,
        studentId: target.studentId,
        studentName: _targetStudentName(target),
      );
      if (!mounted) return;
      await SharePlus.instance.share(
        ShareParams(
          text:
              'لينك ملف أخطاء المصحف الشخصي (${binding.studentName}):\n'
              '${binding.shareLink}\n'
              'الصقه مرة واحدة في تطبيق عباد الرحمن: المصحف الشخصي ← '
              'ربط بلينك درايف، وبعدها تتحدث الأخطاء تلقائيًا.',
        ),
      );
    });
  }

  Future<void> _join() async {
    if (!await _confirmDriveScope(context) || !mounted) return;
    final controller = TextEditingController();
    final link = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(
          'الصق لينك درايف',
          textAlign: TextAlign.center,
          style: _cairo,
        ),
        content: TextField(
          controller: controller,
          textDirection: TextDirection.ltr,
          decoration: const InputDecoration(
            hintText: 'https://drive.google.com/file/d/...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء', style: _cairo),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('ربط', style: _cairo),
          ),
        ],
      ),
    );
    if (link == null || link.trim().isEmpty || !mounted) return;
    final target = await _pickTarget(
      context,
      title: 'تُدمج الأخطاء في أي وجهة؟',
      targets: _allTargets(),
    );
    if (target == null || !mounted) return;
    await _run(() async {
      final result = await MistakesDriveLinkService.joinLink(
        link: link,
        scope: target.scope,
        studentId: target.studentId,
        studentName: _targetStudentName(target),
      );
      if (!mounted) return;
      await _showMessage(
        context,
        title: 'تم الربط',
        body:
            'ارتبطت بملف درايف، وأُضيف ${result.merge.added} خطأ'
            '${result.merge.skipped > 0 ? ' وتُخطي ${result.merge.skipped} لأنه موجود أصلًا' : ''}. '
            'بعد كده الأخطاء تتحدث على نفس الملف تلقائيًا من غير لينكات تانية.',
      );
    });
  }

  Future<void> _unlink(MistakesDriveBinding binding) async {
    var revoke = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text(
            'فك الربط؟',
            textAlign: TextAlign.center,
            style: _cairo,
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'ستتوقف المزامنة التلقائية مع هذا الملف، وأخطاؤك عندك '
                'ستبقى كما هي.',
                style: _cairo,
              ),
              if (binding.isOwner)
                CheckboxListTile(
                  value: revoke,
                  onChanged: (v) => setDialogState(() => revoke = v ?? false),
                  title: const Text(
                    'إلغاء صلاحية اللينك أيضًا (يصبح الملف خاصًا)',
                    style: _cairo,
                  ),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء', style: _cairo),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('فك الربط', style: _cairo),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(
      () => MistakesDriveLinkService.unlink(binding, revokeLink: revoke),
    );
  }

  String _bindingLabel(MistakesDriveBinding binding) => switch (binding.scope) {
    MistakeScope.teacher => 'الطالب: ${binding.studentName}',
    MistakeScope.student => 'أخطائي كطالب',
    MistakeScope.general => 'أخطائي العامة',
  };

  @override
  Widget build(BuildContext context) {
    final bindings = MistakesDriveLinkService.bindings();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        const Text(
          'ربط ثابت بملف درايف',
          style: TextStyle(
            fontFamily: 'cairo',
            fontWeight: FontWeight.bold,
            fontSize: 16,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'ملف واحد بلينك ثابت: الطرف الثاني يلصق اللينك مرة واحدة، '
          'وبعدها تتحدث الأخطاء على نفس الملف تلقائيًا.',
          style: TextStyle(fontFamily: 'cairo', fontSize: 13),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: MetallicButton.icon(
                onPressed: _busy ? null : _create,
                icon: const Icon(
                  Icons.link_rounded,
                  color: MetallicGold.onGold,
                ),
                label: const Text(
                  'إنشاء لينك درايف',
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
                onPressed: _busy ? null : _join,
                icon: const Icon(Icons.add_link_rounded),
                label: const Text(
                  'ربط بلينك درايف',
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
        ),
        if (_busy) ...[
          const SizedBox(height: 12),
          const Center(child: CircularProgressIndicator()),
        ],
        for (final binding in bindings) ...[
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _bindingLabel(binding),
                    style: const TextStyle(
                      fontFamily: 'cairo',
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    binding.lastSyncAt == null
                        ? 'مرتبط — لم تتم مزامنة بعد'
                        : 'آخر مزامنة: ${binding.lastSyncAt!.day}/${binding.lastSyncAt!.month} '
                              '${binding.lastSyncAt!.hour.toString().padLeft(2, '0')}:${binding.lastSyncAt!.minute.toString().padLeft(2, '0')}',
                    style: const TextStyle(fontFamily: 'cairo', fontSize: 13),
                  ),
                  Row(
                    children: [
                      TextButton.icon(
                        onPressed: _busy
                            ? null
                            : () => _run(() async {
                                final merge =
                                    await MistakesDriveLinkService.syncBinding(
                                      binding,
                                      prompt: true,
                                    );
                                if (!context.mounted) return;
                                await _showMessage(
                                  context,
                                  title: 'تمت المزامنة',
                                  body:
                                      'أُضيف ${merge.added} خطأ جديد'
                                      '${merge.skipped > 0 ? '، وتُخطي ${merge.skipped} موجود أصلًا' : ''}.',
                                );
                              }),
                        icon: const Icon(Icons.sync_rounded),
                        label: const Text('مزامنة الآن', style: _cairo),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: binding.shareLink),
                          );
                          if (!context.mounted) return;
                          await _showMessage(
                            context,
                            title: 'نُسخ اللينك',
                            body: binding.shareLink,
                          );
                        },
                        icon: const Icon(Icons.copy_rounded),
                        label: const Text('نسخ اللينك', style: _cairo),
                      ),
                      TextButton.icon(
                        onPressed: _busy ? null : () => _unlink(binding),
                        icon: const Icon(Icons.link_off_rounded),
                        label: const Text('فك الربط', style: _cairo),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
