import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';

import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';
import 'package:provider/provider.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';

import '../services/egyptian_hijri_calendar.dart';
import '../services/egyptian_hijri_sync.dart';

import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';

class HijriConfirmationScreen extends StatefulWidget {
  const HijriConfirmationScreen({super.key});

  @override
  State<HijriConfirmationScreen> createState() =>
      _HijriConfirmationScreenState();
}

class _HijriConfirmationScreenState extends State<HijriConfirmationScreen> {
  bool _isLoading = false;

  Future<void> _syncOnline() async {
    setState(() => _isLoading = true);
    final success = await EgyptianHijriSync.instance.refresh(
      force: true,
      trigger: 'manual_hijri_confirmation_screen',
    );
    if (!mounted) return;
    setState(() => _isLoading = false);

    if (success) {
      if (!mounted) return;
      GoldToast.show(
        context,
        'تم تحديث جدول الهيئة ومقارنته بقراءة دار الإفتاء بنجاح.',
      );
      Navigator.pop(context);
    } else {
      if (!mounted) return;
      GoldToast.show(
        context,
        'لم يكتمل التحديث من المصدرين؛ نحتفظ بآخر جدول ناجح ولا نستبدله بتاريخ المكتبة.',
      );
    }
  }

  Future<void> _manualConfirm(bool isNewMonth) async {
    if (PrayerService.isEgyptianSystem) return;
    // Umm al-Qura stays library-based; the manual adjustment remains separate.
    final prefs = CacheHelper.prefs;
    final prayerService = Provider.of<PrayerService>(context, listen: false);
    final currentAdjustment = prefs.getInt('manual_day_adjustment') ?? 0;
    await prefs.setInt(
      'manual_day_adjustment',
      currentAdjustment + (isNewMonth ? 1 : 0),
    );
    prayerService.refreshUI();
    prayerService.scheduleNotificationsDebounced(
      reason: 'hijri_manual_adjustment',
    );

    if (!mounted) return;
    GoldToast.show(context, 'تم تسجيل التأكيد اليدوي بنجاح.');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEgyptian = PrayerService.isEgyptianSystem;
    final calendar = EgyptianHijriCalendar.instance;
    final officialDate = isEgyptian
        ? calendar.lookup(EgyptianHijriSync.cairoToday())
        : null;
    final currentDateText = isEgyptian
        ? (officialDate?.format ?? 'غير متاح من جدول الهيئة')
        : Provider.of<PrayerService>(context).getAdjustedHijriString();

    // For manual adjustment display
    final currentManualAdjustment =
        CacheHelper.prefs.getInt('manual_day_adjustment') ?? 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'تأكيد التاريخ الهجري',
          style: TextStyle(fontFamily: AppConsts.cairo),
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(
              Icons.calendar_today_rounded,
              size: 64,
              color: context.goldText,
            ),
            const SizedBox(height: 24),
            Text(
              'التاريخ المعروض الآن: $currentDateText',
              style: TextStyle(
                fontSize: 16,
                fontFamily: AppConsts.cairo,
                fontWeight: FontWeight.bold,
                color: context.goldText,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Text(
              isEgyptian
                  ? calendar.lastError == null
                        ? calendar.verificationStatus ?? 'التاريخ المصري يعتمد على جدول الهيئة؛ لا نستبدله بتاريخ المكتبة.'
                        : [
                            calendar.verificationStatus ??
                                'نحتفظ بآخر جدول هيئة ناجح.',
                            'تعذر آخر تحديث؛ لا نستبدل البيانات المحفوظة بتاريخ المكتبة.',
                          ].join(' ')
                  : 'يعرض هذا النظام تاريخ أم القرى المحسوب بالمكتبة. التعديلات اليدوية تبقى محلية ولا تحتاج إلى اتصال بالإنترنت.',
              style: TextStyle(
                fontSize: 16,
                fontFamily: AppConsts.cairo,
                height: 1.5,
                color: isDark ? AppTokens.white70 : AppTokens.black87,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 32),
            if (isEgyptian) ...[
              MetallicButton.icon(
                onPressed: _isLoading ? null : _syncOnline,
                icon: _isLoading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: MetallicGold.onGold,
                        ),
                      )
                    : const Icon(Icons.sync),
                label: const Text(
                  'تحديث جدول الهيئة والتحقق اليومي الآن',
                  style: TextStyle(fontFamily: AppConsts.cairo, fontSize: 16),
                ),
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.all(16),
                  foregroundColor: MetallicGold.onGold,
                ),
              ),
              const SizedBox(height: 48),
            ],
            if (!isEgyptian) ...[
              const Divider(),
              const SizedBox(height: 16),
              const Text(
                "أو أكّد بنفسك (الخطة البديلة):",
                style: TextStyle(
                  fontSize: 18,
                  fontFamily: AppConsts.cairo,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: MetallicOutlinedButton(
                      onPressed: () => _manualConfirm(false),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.all(16),
                      ),
                      child: const Text(
                        'لسه يوم 29\n(الشهر مخلصش)',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontFamily: AppConsts.cairo),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: MetallicOutlinedButton(
                      onPressed: () => _manualConfirm(true),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.all(16),
                      ),
                      child: const Text(
                        'بدأ الشهر الجديد\n(غرة شهر جديد)',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontFamily: AppConsts.cairo),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 48),
              const Divider(),
              const SizedBox(height: 16),
              const Text(
                "ضبط يدوي إضافي",
                style: TextStyle(
                  fontSize: 18,
                  fontFamily: AppConsts.cairo,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                "في حالة وجود خطأ دائم، يمكنك تعديل التاريخ يدوياً.",
                style: TextStyle(
                  fontSize: 14,
                  fontFamily: AppConsts.cairo,
                  color: (Theme.of(context).brightness == Brightness.dark
                      ? AppTokens.goldCream
                      : AppTokens.goldOnLight),
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    onPressed: () {
                      CacheHelper.prefs.setInt(
                        'manual_day_adjustment',
                        currentManualAdjustment + 1,
                      );
                      Provider.of<PrayerService>(
                        context,
                        listen: false,
                      ).refreshUI();
                      PrayerService().scheduleNotificationsDebounced(
                        reason: 'hijri_manual_adjustment',
                      );
                      setState(() {});
                    },
                    icon: const Icon(Icons.add_circle_outline),
                    color: (Theme.of(context).brightness == Brightness.dark
                        ? AppTokens.goldBright
                        : AppTokens.goldOnLight),
                    iconSize: 32,
                  ),
                  const SizedBox(width: 16),
                  Column(
                    children: [
                      Text(
                        "التاريخ: ${Provider.of<PrayerService>(context).getAdjustedHijriString()}",
                        style: TextStyle(
                          fontSize: 18,
                          fontFamily: AppConsts.cairo,
                          fontWeight: FontWeight.bold,
                          color: context.goldText,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        "التعديل: $currentManualAdjustment يوم",
                        style: const TextStyle(
                          fontSize: 14,
                          fontFamily: AppConsts.cairo,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 16),
                  IconButton(
                    onPressed: () {
                      CacheHelper.prefs.setInt(
                        'manual_day_adjustment',
                        currentManualAdjustment - 1,
                      );
                      Provider.of<PrayerService>(
                        context,
                        listen: false,
                      ).refreshUI();
                      PrayerService().scheduleNotificationsDebounced(
                        reason: 'hijri_manual_adjustment',
                      );
                      setState(() {});
                    },
                    icon: const Icon(Icons.remove_circle_outline),
                    color: (Theme.of(context).brightness == Brightness.dark
                        ? AppTokens.goldBright
                        : AppTokens.goldOnLight),
                    iconSize: 32,
                  ),
                ],
              ),
              if (currentManualAdjustment != 0) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () {
                    CacheHelper.prefs.setInt('manual_day_adjustment', 0);
                    Provider.of<PrayerService>(
                      context,
                      listen: false,
                    ).refreshUI();
                    PrayerService().scheduleNotificationsDebounced(
                      reason: 'hijri_manual_adjustment',
                    );
                    setState(() {});
                  },
                  child: Text(
                    "إعادة ضبط",
                    style: TextStyle(
                      fontFamily: AppConsts.cairo,
                      color: context.redText,
                    ),
                  ),
                ),
              ],
            ],
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }
}
