import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';

import '../services/egyptian_hijri_calendar.dart';
import '../services/egyptian_hijri_sync.dart';
import '../services/app_logger.dart';
import '../services/prayer_service.dart';

class EgyptianHijriSyncStatus extends StatefulWidget {
  const EgyptianHijriSyncStatus({super.key});

  @override
  State<EgyptianHijriSyncStatus> createState() =>
      _EgyptianHijriSyncStatusState();
}

class _EgyptianHijriSyncStatusState extends State<EgyptianHijriSyncStatus> {
  static bool _confirmationDialogOpen = false;

  bool _refreshing = false;
  bool _dialogScheduled = false;

  EgyptianHijriCalendar get _calendar => EgyptianHijriCalendar.instance;
  EgyptianHijriSync get _sync => EgyptianHijriSync.instance;

  @override
  void initState() {
    super.initState();
    _calendar.addListener(_onCalendarChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scheduleAutomaticConfirmation();
    });
  }

  @override
  void dispose() {
    _calendar.removeListener(_onCalendarChanged);
    super.dispose();
  }

  void _onCalendarChanged() {
    if (!mounted) return;
    setState(() {});
    _scheduleAutomaticConfirmation();
  }

  void _scheduleAutomaticConfirmation() {
    if (_dialogScheduled || !mounted) return;
    final pending = _calendar.pendingConfirmation;
    if (!_calendar.shouldPromptConfirmation || pending == null) return;
    _dialogScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _dialogScheduled = false;
      if (!mounted || !_calendar.shouldPromptConfirmation) return;
      if (_calendar.pendingConfirmation == null) return;
      if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
      _showConfirmationDialog();
    });
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      // Manual update waits longer and retries: one transient timeout
      // must not leave "آخر محاولة لم تكتمل" on the prayer-times page.
      for (var attempt = 1; attempt <= 3; attempt++) {
        AppLogger.logEvent(
          'EgyptianHijriSyncStatus',
          'manual_refresh_attempt',
          {'attempt': attempt, 'attemptsTotal': 3},
        );
        await _sync.refresh(
          force: true,
          patient: true,
          trigger: 'manual_prayer_times_calendar_refresh',
        );
        final error = _calendar.lastError;
        AppLogger.logEvent('EgyptianHijriSyncStatus', 'manual_refresh_result', {
          'attempt': attempt,
          'outcome': error == null ? 'success' : 'failed',
          'error': error,
        });
        if (error == null || attempt == 3) break;
        await Future<void>.delayed(Duration(seconds: attempt * 5));
      }
      PrayerService().scheduleNotificationsDebounced(
        reason: 'egyptian_hijri_refresh',
      );
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _showConfirmationDialog() async {
    if (!mounted || _confirmationDialogOpen) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    final pending = _calendar.pendingConfirmation;
    if (pending == null) return;

    _confirmationDialogOpen = true;
    try {
      final selected = await showDialog<_HijriChoice>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) =>
            _buildConfirmationDialog(dialogContext, pending),
      );
      if (!mounted || selected == null) return;
      if (selected.adjustment == null) {
        try {
          await _sync.deferConfirmation();
        } catch (error) {
          if (mounted) {
            GoldToast.show(
              context,
              'تعذر حفظ تأجيل التأكيد: $error',
              variant: GoldPopupVariant.error,
            );
          }
        }
        return;
      }
      try {
        await _sync.confirmDate(
          civilDate: pending.civilDate,
          displayedDate: pending.displayedDate,
          adjustment: selected.adjustment!,
        );
        // Occasion/Ramadan/Eid alarms follow the confirmed date:
        // rebuild forced so old dates are deleted and the new
        // timing applies from the next upcoming occurrence.
        PrayerService().scheduleNotificationsDebounced(
          reason: 'egyptian_hijri_confirmation',
        );
      } catch (error) {
        if (mounted) {
          GoldToast.show(
            context,
            'تعذر حفظ تأكيد التاريخ: $error',
            variant: GoldPopupVariant.error,
          );
        }
      }
    } finally {
      _confirmationDialogOpen = false;
    }
  }

  Widget _buildConfirmationDialog(
    BuildContext dialogContext,
    PendingHijriConfirmation pending,
  ) {
    final calendar = _calendar;
    final displayed = pending.displayedDate;
    _HijriChoice choice(String prefix, int adjustment) {
      final date = calendar.choiceForAdjustment(
        pending.civilDate,
        displayed,
        adjustment,
      );
      return _HijriChoice(
        label: date == null ? prefix : '$prefix ${_arabicDate(date)}',
        adjustment: adjustment,
        date: date,
      );
    }

    final choices = <_HijriChoice>[
      choice('صحيح —', 0),
      choice('أقل بيوم —', -1),
      choice('أكثر بيوم —', 1),
    ];

    final boundaryText = displayed.hDay >= 29
        ? 'سنعيد التحقق عند حد الشهر.'
        : 'سنستخدم تأكيدك حتى يوم ٢٩ ثم نعيد التحقق.';
    return GoldAlertDialog(
      title: const Text('تأكيد التاريخ الهجري'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'تأكيد تاريخ اليوم في مصر: ${_arabicDigits('${pending.civilDate.day}/${pending.civilDate.month}/${pending.civilDate.year}')}',
            ),
            const SizedBox(height: 8),
            const Text(
              'قد ينتج الاختلاف عن تأخر تحديث المصدر، وليس دليلًا أن المساحة مخطئة.',
            ),
            const SizedBox(height: 12),
            if (pending.surveyDate != null)
              Text('قيمة المساحة: ${_arabicDate(pending.surveyDate!)}'),
            if (pending.darDate != null)
              Text('قيمة دار الإفتاء: ${_arabicDate(pending.darDate!)}'),
            if (pending.surveyDate == null && pending.darDate == null)
              Text('المصدر المتاح: ${_arabicDate(displayed)}'),
            if (pending.reason.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('سبب المراجعة: ${_reasonLabel(pending.reason)}'),
            ],
            const SizedBox(height: 12),
            Text('التاريخ المعروض ${_arabicDate(displayed)}، تؤكده أم تعدله؟'),
            const SizedBox(height: 8),
            for (final choice in choices)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: MetallicOutlinedButton(
                  onPressed: choice.date == null
                      ? null
                      : () => Navigator.of(dialogContext).pop(choice),
                  child: Text(choice.label),
                ),
              ),
            Text(boundaryText),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(
            const _HijriChoice(label: 'لاحقًا', adjustment: null, date: null),
          ),
          child: const Text('لاحقًا'),
        ),
      ],
    );
  }

  String _arabicDate(EgyptianHijriDate date) => _arabicDigits(date.format);

  String _reasonLabel(String reason) => switch (reason) {
    'manual_recheck' => 'بلغ تأكيدك السابق حد يوم ٢٩ أو انتهت مدته.',
    'sources_disagree' => 'المصدران يعرضان تاريخين مختلفين.',
    'survey_unavailable' => 'جدول المساحة غير متاح لهذا اليوم.',
    'verification_unavailable' => 'تعذر حسم اختلاف سابق من المصادر الآن.',
    _ => 'نحتاج مراجعة تاريخ اليوم.',
  };

  String _arabicDigits(String value) => value.replaceAllMapped(
    RegExp(r'[0-9]'),
    (match) => '٠١٢٣٤٥٦٧٨٩'[int.parse(match.group(0)!)],
  );

  @override
  Widget build(BuildContext context) {
    final calendar = _calendar;
    final pending = calendar.pendingConfirmation;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              calendar.lastError != null
                  ? '${calendar.verificationStatus ?? 'نحتفظ بآخر بيانات متاحة.'} آخر محاولة للمصادر لم تكتمل.'
                  : (calendar.verificationStatus ??
                        'التاريخ موحد لكل مصر؛ جارٍ التحقق من المصدر الرسمي.'),
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ),
          if (pending != null)
            TextButton(
              onPressed: _showConfirmationDialog,
              child: const Text('تأكيد التاريخ'),
            ),
          if (_refreshing)
            const Padding(
              padding: EdgeInsets.all(12),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            IconButton(
              onPressed: _refresh,
              tooltip: 'التحقق من تاريخ دار الإفتاء وجدول المساحة',
              icon: const Icon(Icons.sync, size: 20),
            ),
        ],
      ),
    );
  }
}

class _HijriChoice {
  final String label;
  final int? adjustment;
  final EgyptianHijriDate? date;

  const _HijriChoice({
    required this.label,
    required this.adjustment,
    required this.date,
  });
}
