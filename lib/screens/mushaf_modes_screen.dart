import 'package:flutter/material.dart';
import '../core/theme/app_tokens.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_switch.dart';
import 'package:ibad_al_rahmann/core/app_colors.dart';
import 'package:ibad_al_rahmann/core/theme/app_themes.dart';
import 'package:ibad_al_rahmann/models/mistake_model.dart';
import 'package:ibad_al_rahmann/screens/mistakes_list_screen.dart';
import 'package:ibad_al_rahmann/screens/widgets/mistakes_share_actions.dart';
import 'package:ibad_al_rahmann/services/mushaf_mistake_service.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';

/// شاشة أوضاع المصحف الشخصي.
///
/// التبديلات الثلاثة: معلم / طالب / عام. المعلم والطالب متنافيان
/// (تفعيل أحدهما يطفئ الآخر)، والعام يجمع مع أيٍّ منهما.
/// إذا لم يكن أي وضع مفعّلًا يظهر المصحف بشكل طبيعي بدون أي واجهة تعليم.
/// في وضع المعلم: إدارة قائمة الطلاب (إضافة/حذف) واختيار الطالب النشط
/// الذي تُعرض أخطاؤه وتُحرَّر. ومن هنا أيضًا الدخول إلى قائمة الأخطاء.
class MushafModesScreen extends StatefulWidget {
  const MushafModesScreen({super.key});

  @override
  State<MushafModesScreen> createState() => _MushafModesScreenState();
}

class _MushafModesScreenState extends State<MushafModesScreen> {
  final TextEditingController _studentNameController = TextEditingController();

  @override
  void dispose() {
    _studentNameController.dispose();
    super.dispose();
  }

  Future<void> _toggleTeacher(bool value) async {
    await MushafMistakeService.setTeacherMode(value);
    if (mounted) setState(() {});
  }

  Future<void> _toggleStudent(bool value) async {
    await MushafMistakeService.setStudentMode(value);
    if (mounted) setState(() {});
  }

  Future<void> _toggleGeneral(bool value) async {
    await MushafMistakeService.setGeneralMode(value);
    if (mounted) setState(() {});
  }

  Future<void> _addStudent() async {
    final name = _studentNameController.text.trim();
    if (name.isEmpty) return;
    await MushafMistakeService.addStudent(name);
    _studentNameController.clear();
    if (mounted) setState(() {});
  }

  Future<void> _removeStudent(MushafStudent student) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(
          'حذف الطالب؟',
          textAlign: TextAlign.center,
          style: TextStyle(fontFamily: 'cairo', fontWeight: FontWeight.bold),
        ),
        content: Text(
          'سيُحذف الطالب "${student.name}" مع كل أخطائه.',
          textAlign: TextAlign.center,
          style: const TextStyle(fontFamily: 'cairo'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء', style: TextStyle(fontFamily: 'cairo')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              'حذف',
              style: TextStyle(fontFamily: 'cairo', color: AppTokens.redBright),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await MushafMistakeService.removeStudent(student.id);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final isTeacher = MushafMistakeService.isTeacherMode;
    final isStudent = MushafMistakeService.isStudentMode;
    final isGeneral = MushafMistakeService.isGeneralMode;
    final students = MushafMistakeService.getStudents();
    final activeStudent = MushafMistakeService.activeStudent;

    return Theme(
      data: AppThemes.mushafThemeFromPrefs(),
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'أوضاع المصحف الشخصي',
            style: TextStyle(fontFamily: 'cairo', fontWeight: FontWeight.bold),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'فعّل وضعًا واحدًا على الأقل لتظهر أزرار تعليم الأخطاء في المصحف. '
              'إذا لم تفعّل أي وضع، يظهر المصحف بشكل طبيعي بدون أي تعليم.',
              style: TextStyle(fontFamily: 'cairo', fontSize: 14),
            ),
            const SizedBox(height: 16),
            _modeTile(
              title: 'وضع المعلم',
              subtitle:
                  'تعلّم أخطاء طلابك أثناء التسميع — كل طالب له قائمة أخطاء خاصة به.',
              value: isTeacher,
              onChanged: _toggleTeacher,
            ),
            _modeTile(
              title: 'وضع الطالب',
              subtitle: 'علّم أخطاءك أنت أثناء التسميع والمراجعة.',
              value: isStudent,
              onChanged: _toggleStudent,
            ),
            _modeTile(
              title: 'الوضع العام',
              subtitle:
                  'علّم أخطاءك في قراءتك اليومية. يجمع مع وضع المعلم أو الطالب.',
              value: isGeneral,
              onChanged: _toggleGeneral,
            ),
            if (isTeacher) ...[
              const SizedBox(height: 8),
              const Divider(),
              const SizedBox(height: 8),
              const Text(
                'الطلاب',
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'اضغط على طالب لاختياره كطالب نشط — أخطاؤه هي التي تُعرض وتُحرَّر.',
                style: TextStyle(fontFamily: 'cairo', fontSize: 13),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _studentNameController,
                      textAlign: TextAlign.right,
                      decoration: InputDecoration(
                        hintText: 'اسم الطالب الجديد',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onSubmitted: (_) => _addStudent(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  MetallicButton(
                    onPressed: _addStudent,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryGold,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      'إضافة',
                      style: TextStyle(
                        fontFamily: 'cairo',
                        color: MetallicGold.onGold,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (students.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'لا يوجد طلاب بعد — أضف أول طالب لتفعيل التعليم في وضع المعلم.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontFamily: 'cairo'),
                  ),
                )
              else
                ...students.map((student) {
                  final isActive = activeStudent?.id == student.id;
                  final mistakeCount =
                      MushafMistakeService.getMistakesForStudent(
                        student.id,
                      ).length;
                  return Card(
                    child: ListTile(
                      leading: Icon(
                        isActive
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        color: isActive ? AppColors.primaryGold : null,
                      ),
                      title: Text(
                        student.name,
                        style: const TextStyle(
                          fontFamily: 'cairo',
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      subtitle: Text(
                        '$mistakeCount خطأ',
                        style: const TextStyle(fontFamily: 'cairo'),
                      ),
                      trailing: IconButton(
                        tooltip: 'حذف الطالب وأخطائه',
                        icon: const Icon(
                          Icons.delete_outline,
                          color: AppTokens.redBright,
                        ),
                        onPressed: () => _removeStudent(student),
                      ),
                      onTap: () async {
                        await MushafMistakeService.setActiveStudentId(
                          student.id,
                        );
                        if (mounted) setState(() {});
                      },
                    ),
                  );
                }),
            ],
            const SizedBox(height: 24),
            MetallicButton.icon(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const MistakesListScreen()),
                );
              },
              icon: const Icon(
                Icons.list_alt_rounded,
                color: MetallicGold.onGold,
              ),
              label: const Text(
                'عرض قائمة الأخطاء',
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
            const SizedBox(height: 24),
            const Divider(),
            const SizedBox(height: 8),
            const Text(
              'مشاركة الأخطاء بين المعلم والطالب',
              style: TextStyle(
                fontFamily: 'cairo',
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'شارك ملف أخطاء طالب (أو أخطاءك) بأي تطبيق مراسلة، '
              'وعند الاستيراد تُدمج الأخطاء الجديدة فقط — الموجود لا يُمسح أبدًا.',
              style: TextStyle(fontFamily: 'cairo', fontSize: 13),
            ),
            const SizedBox(height: 12),
            const MistakesShareButtons(),
            const MistakesDriveLinkSection(),
          ],
        ),
      ),
    );
  }

  Widget _modeTile({
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Card(
      child: MetallicSwitchListTile(
        title: Text(
          title,
          style: const TextStyle(
            fontFamily: 'cairo',
            fontWeight: FontWeight.bold,
          ),
        ),
        subtitle: Text(subtitle, style: const TextStyle(fontFamily: 'cairo')),
        value: value,
        onChanged: onChanged,
      ),
    );
  }
}
