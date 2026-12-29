import 'package:flutter/material.dart';
import '../core/theme/app_tokens.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_switch.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/services/custom_reminder_service.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';

/// Custom reminders screen — Raddid comparison item #6.
///
/// Up to 12 reminders, each at a fixed clock time with a label/dhikr
/// text. Gold theme (Rule 9). The cap is enforced here (add disabled at
/// 12) and in [CustomReminderService] (service-level guard).
class CustomRemindersScreen extends StatefulWidget {
  const CustomRemindersScreen({super.key});

  @override
  State<CustomRemindersScreen> createState() => _CustomRemindersScreenState();
}

class _CustomRemindersScreenState extends State<CustomRemindersScreen> {
  List<CustomReminder> _reminders = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _load();
    // Re-assert the native alarms on open (idempotent safety net for
    // e.g. a migration that marked alarms inactive; boot restore is the
    // primary path — see CustomReminderService).
    CustomReminderService.rescheduleAll();
  }

  Future<void> _load() async {
    final reminders = await CustomReminderService.loadReminders();
    if (!mounted) return;
    setState(() {
      _reminders = reminders;
      _isLoading = false;
    });
  }

  Future<void> _refresh() async {
    final reminders = await CustomReminderService.loadReminders();
    if (!mounted) return;
    setState(() => _reminders = reminders);
  }

  bool get _isFull => _reminders.length >= CustomReminderService.maxReminders;

  Future<void> _showEditor({CustomReminder? existing}) async {
    final labelController = TextEditingController(text: existing?.label ?? '');
    var time = existing != null
        ? TimeOfDay(hour: existing.hour, minute: existing.minute)
        : const TimeOfDay(hour: 8, minute: 0);
    var sound = existing?.sound ?? true;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => GoldAlertDialog(
          title: Text(
            existing == null ? 'تذكير جديد' : 'تعديل التذكير',
            style: TextStyle(
              fontFamily: AppConsts.expoArabic,
              fontWeight: FontWeight.bold,
              color: context.goldText,
            ),
            textDirection: TextDirection.rtl,
          ),
          content: Directionality(
            textDirection: TextDirection.rtl,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                GoldCard(
                  borderRadius: BorderRadius.circular(14.r),
                  padding: EdgeInsets.symmetric(horizontal: 12.w),
                  child: TextField(
                    controller: labelController,
                    autofocus: true,
                    maxLength: 120,
                    maxLines: 2,
                    minLines: 1,
                    textAlign: TextAlign.right,
                    style: const TextStyle(fontFamily: AppConsts.cairo),
                    decoration: const InputDecoration(
                      labelText: 'نص التذكير / الذكر',
                      hintText: 'مثال: سبحان الله وبحمده',
                      border: InputBorder.none,
                    ),
                  ),
                ),
                SizedBox(height: 12.h),
                GoldCard(
                  borderRadius: BorderRadius.circular(14.r),
                  child: ListTile(
                    contentPadding: EdgeInsets.symmetric(horizontal: 12.w),
                    leading: Icon(Icons.access_time, color: context.goldText),
                    title: const Text(
                      'وقت التذكير',
                      style: TextStyle(fontFamily: AppConsts.cairo),
                    ),
                    trailing: Text(
                      time.format(context),
                      style: TextStyle(
                        fontFamily: AppConsts.cairo,
                        fontWeight: FontWeight.bold,
                        color: context.goldText,
                      ),
                    ),
                    onTap: () async {
                      final picked = await showTimePicker(
                        context: context,
                        initialTime: time,
                      );
                      if (picked != null) {
                        setDialogState(() => time = picked);
                      }
                    },
                  ),
                ),
                SizedBox(height: 12.h),
                GoldCard(
                  borderRadius: BorderRadius.circular(14.r),
                  child: MetallicSwitchListTile(
                    contentPadding: EdgeInsets.symmetric(horizontal: 12.w),
                    secondary: Icon(
                      sound ? Icons.volume_up : Icons.notifications_outlined,
                      color: context.goldText,
                    ),
                    title: const Text(
                      'صوت التنبيه',
                      style: TextStyle(fontFamily: AppConsts.cairo),
                    ),
                    subtitle: Text(
                      'إيقاف الصوت يجعل التذكير مرئيًا فقط',
                      style: TextStyle(
                        fontFamily: AppConsts.cairo,
                        color: (Theme.of(context).brightness == Brightness.dark
                            ? AppTokens.goldCream
                            : AppTokens.goldOnLight),
                        fontSize: 12,
                      ),
                    ),
                    value: sound,
                    onChanged: (v) => setDialogState(() => sound = v),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                'إلغاء',
                style: TextStyle(
                  fontFamily: AppConsts.cairo,
                  color: (Theme.of(context).brightness == Brightness.dark
                      ? AppTokens.goldCream
                      : AppTokens.goldOnLight),
                ),
              ),
            ),
            TextButton(
              onPressed: () {
                if (labelController.text.trim().isEmpty) {
                  GoldToast.show(ctx, 'اكتب نص التذكير أولًا');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: Text(
                'حفظ',
                style: TextStyle(
                  fontFamily: AppConsts.cairo,
                  color: context.goldText,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    if (saved != true || !mounted) return;
    final label = labelController.text.trim();
    if (label.isEmpty) return;

    try {
      if (existing == null) {
        final added = await CustomReminderService.addReminder(
          label: label,
          hour: time.hour,
          minute: time.minute,
          sound: sound,
        );
        if (!mounted) return;
        GoldToast.show(
          context,
          added == null ? 'وصلت إلى الحد الأقصى: 12 تذكيرًا' : 'تم حفظ التذكير',
        );
      } else {
        await CustomReminderService.updateReminder(
          existing.id,
          label: label,
          hour: time.hour,
          minute: time.minute,
          sound: sound,
        );
        if (!mounted) return;
        GoldToast.show(context, 'تم حفظ التذكير');
      }
    } catch (_) {
      if (!mounted) return;
      GoldToast.show(
        context,
        'تعذّر الحفظ، حاول مرة أخرى',
        variant: GoldPopupVariant.error,
      );
    }
    await _refresh();
  }

  Future<void> _confirmDelete(CustomReminder reminder) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => GoldAlertDialog(
        title: Text(
          'حذف التذكير؟',
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            fontWeight: FontWeight.bold,
            color: context.goldText,
          ),
          textDirection: TextDirection.rtl,
        ),
        content: Text(
          reminder.label,
          style: const TextStyle(fontFamily: AppConsts.cairo),
          textDirection: TextDirection.rtl,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'إلغاء',
              style: TextStyle(
                fontFamily: AppConsts.cairo,
                color: (Theme.of(context).brightness == Brightness.dark
                    ? AppTokens.goldCream
                    : AppTokens.goldOnLight),
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'حذف',
              style: TextStyle(
                fontFamily: AppConsts.cairo,
                color: context.redText,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await CustomReminderService.deleteReminder(reminder.id);
      await _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(
          'تذكيرات مخصصة',
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            color: context.goldText,
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: AppTokens.transparent,
        elevation: 0,
        centerTitle: true,
        iconTheme: IconThemeData(color: context.goldText),
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: context.goldText))
          : _reminders.isEmpty
          ? _emptyState()
          : ListView(
              padding: EdgeInsets.all(16.w),
              children: [
                _countBanner(),
                SizedBox(height: 12.h),
                ..._reminders.map(
                  (reminder) => _reminderCard(reminder, isDark),
                ),
                SizedBox(height: 16.h),
                _addButton(),
                SizedBox(height: 8.h),
                Center(
                  child: Text(
                    'تتكرر التذكيرات يوميًا في نفس الوقت، حتى بدون فتح التطبيق، وتُحترم ساعات الهدوء.',
                    style: TextStyle(
                      fontFamily: AppConsts.cairo,
                      fontSize: 11,
                      color: (Theme.of(context).brightness == Brightness.dark
                          ? AppTokens.goldCream
                          : AppTokens.goldOnLight),
                    ),
                    textDirection: TextDirection.rtl,
                    textAlign: TextAlign.center,
                  ),
                ),
                SizedBox(height: 30.h),
              ],
            ),
      floatingActionButton: _reminders.isEmpty || _isFull
          ? null
          : FloatingActionButton(
              onPressed: () => _showEditor(),
              child: const Icon(Icons.add),
            ),
    );
  }

  Widget _emptyState() {
    return Padding(
      padding: EdgeInsets.all(24.w),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.notifications_active_outlined,
            size: 64.sp,
            color: context.goldText.withAlpha(150),
          ),
          SizedBox(height: 16.h),
          const Text(
            'لا توجد تذكيرات بعد',
            style: TextStyle(
              fontFamily: AppConsts.expoArabic,
              fontWeight: FontWeight.bold,
              fontSize: 18,
            ),
            textDirection: TextDirection.rtl,
          ),
          SizedBox(height: 8.h),
          Text(
            'أضف تذكيرًا في وقت ثابت — مثلاً ذكرًا بعد العصر أو وردًا قبل النوم — وسيصلك كل يوم في نفس الوقت.',
            style: TextStyle(
              fontFamily: AppConsts.cairo,
              color: (Theme.of(context).brightness == Brightness.dark
                  ? AppTokens.goldCream
                  : AppTokens.goldOnLight),
            ),
            textDirection: TextDirection.rtl,
            textAlign: TextAlign.center,
          ),
          SizedBox(height: 20.h),
          MetallicButton(
            onPressed: () => _showEditor(),
            style: ElevatedButton.styleFrom(
              padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 12.h),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14.r),
              ),
            ),
            child: const Text(
              'إضافة أول تذكير',
              style: TextStyle(
                fontFamily: AppConsts.expoArabic,
                fontWeight: FontWeight.bold,
                color: MetallicGold.onGold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _countBanner() {
    return GoldCard(
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 10.h),
      borderRadius: BorderRadius.circular(12.r),
      child: Text(
        '${_reminders.length} من ${CustomReminderService.maxReminders} تذكيرات',
        style: TextStyle(
          fontFamily: AppConsts.cairo,
          fontWeight: FontWeight.bold,
          color: context.goldText,
        ),
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.center,
      ),
    );
  }

  Widget _addButton() {
    if (_isFull) {
      return GoldCard(
        padding: EdgeInsets.all(12.w),
        borderRadius: BorderRadius.circular(14.r),
        child: Text(
          'وصلت إلى الحد الأقصى (12 تذكيرًا) — احذف تذكيرًا لإضافة غيره',
          style: TextStyle(
            fontFamily: AppConsts.cairo,
            color: (Theme.of(context).brightness == Brightness.dark
                ? AppTokens.goldCream
                : AppTokens.goldOnLight),
          ),
          textDirection: TextDirection.rtl,
          textAlign: TextAlign.center,
        ),
      );
    }
    return MetallicButton.icon(
      onPressed: () => _showEditor(),
      icon: const Icon(Icons.add, color: MetallicGold.onGold),
      label: const Text(
        'إضافة تذكير',
        style: TextStyle(
          fontFamily: AppConsts.expoArabic,
          fontWeight: FontWeight.bold,
          color: MetallicGold.onGold,
        ),
      ),
      style: ElevatedButton.styleFrom(
        padding: EdgeInsets.symmetric(vertical: 14.h),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14.r),
        ),
      ),
    );
  }

  Widget _reminderCard(CustomReminder reminder, bool isDark) {
    final time = TimeOfDay(hour: reminder.hour, minute: reminder.minute);
    return GoldCard(
      margin: EdgeInsets.only(bottom: 10.h),
      borderRadius: BorderRadius.circular(14.r),
      emphasized: reminder.enabled,
      child: ListTile(
        contentPadding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 4.h),
        leading: Container(
          padding: EdgeInsets.all(8.w),
          decoration: BoxDecoration(
            color: context.goldText.withAlpha(30),
            shape: BoxShape.circle,
          ),
          child: Icon(
            reminder.sound
                ? Icons.notifications_active_outlined
                : Icons.notifications_off_outlined,
            color: context.goldText,
            size: 20.sp,
          ),
        ),
        title: Text(
          reminder.label,
          style: TextStyle(
            fontFamily: AppConsts.cairo,
            fontWeight: FontWeight.bold,
            color: reminder.enabled
                ? (isDark ? AppTokens.white : AppTokens.black87)
                : AppTokens.dividerGold,
          ),
          textDirection: TextDirection.rtl,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          'كل يوم ${time.format(context)}'
          '${reminder.sound ? '' : ' • صامت'}',
          style: TextStyle(
            fontFamily: AppConsts.cairo,
            color: (Theme.of(context).brightness == Brightness.dark
                ? AppTokens.goldCream
                : AppTokens.goldOnLight),
            fontSize: 12,
          ),
          textDirection: TextDirection.rtl,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            MetallicSwitch(
              value: reminder.enabled,
              onChanged: (v) async {
                await CustomReminderService.updateReminder(
                  reminder.id,
                  enabled: v,
                );
                await _refresh();
              },
            ),
            PopupMenuButton<String>(
              icon: Icon(
                Icons.more_vert,
                color: (Theme.of(context).brightness == Brightness.dark
                    ? AppTokens.goldCream
                    : AppTokens.goldOnLight),
              ),
              onSelected: (value) {
                if (value == 'edit') {
                  _showEditor(existing: reminder);
                } else if (value == 'delete') {
                  _confirmDelete(reminder);
                }
              },
              itemBuilder: (ctx) => const [
                PopupMenuItem(
                  value: 'edit',
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.edit_rounded, size: 20),
                      SizedBox(width: 8),
                      Text(
                        'تعديل',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: AppConsts.cairo,
                          fontWeight: FontWeight.bold,
                        ),
                        textDirection: TextDirection.rtl,
                      ),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.delete_rounded,
                        size: 20,
                        color: AppTokens.redBright,
                      ),
                      SizedBox(width: 8),
                      Text(
                        'حذف',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: AppConsts.cairo,
                          fontWeight: FontWeight.bold,
                          color: AppTokens.redBright,
                        ),
                        textDirection: TextDirection.rtl,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
