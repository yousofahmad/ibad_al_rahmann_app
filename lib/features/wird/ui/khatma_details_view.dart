import 'dart:io';

import '../../../core/theme/app_tokens.dart';

import 'package:ibad_al_rahmann/core/widgets/metallic_switch.dart';

import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';

import '../services/wird_completion_service.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:gal/gal.dart';
import 'package:intl/intl.dart';
import 'package:hijri/hijri_calendar.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/core/theme/quran_theme_extension.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:quran/quran.dart' as quran;
import 'package:share_plus/share_plus.dart';
import 'package:ibad_al_rahmann/core/helpers/fonts_helper.dart';
import 'package:ibad_al_rahmann/features/quran/data/db_helper.dart';

import '../bloc/khatma_cubit.dart';
import '../services/wird_opened.dart';
import '../../quran/bloc/quran/quran_cubit.dart';
import '../../quran/bloc/verse_player/verse_player_cubit.dart';
import '../../quran/data/repo/quran_repo.dart';
import '../../quran/ui/widgets/core/selected_mushaf_page_widget.dart';
import '../../../main.dart';
import 'isolated_wird_screen.dart';
import 'wird_list_screen.dart';
import 'khatma_stats_screen.dart';
import '../data/khatma_model.dart';
import '../../../services/prayer_service.dart';

import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';

class KhatmaDetailsView extends StatefulWidget {
  final KhatmaModel khatma;

  /// Set to true when this view is embedded inside a Scaffold that has an
  /// AppBar with extendBodyBehindAppBar=true, so extra top padding is added.
  final bool hasAppBar;

  const KhatmaDetailsView({
    super.key,
    required this.khatma,
    this.hasAppBar = false,
  });

  @override
  State<KhatmaDetailsView> createState() => _KhatmaDetailsViewState();
}

class _KhatmaDetailsViewState extends State<KhatmaDetailsView> {
  bool _isExporting = false;
  int _exportCompleted = 0;
  int _exportTotal = 0;
  double _selectedQuality = 5.0; // Default High

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final khatma = widget.khatma;
    final currentIndex = khatma.currentWirdIndex;
    final totalWirds = khatma.wirds.length;
    final progress = currentIndex / totalWirds;

    // Guard against out of bounds index
    final currentWirdIndex = currentIndex < totalWirds
        ? currentIndex
        : totalWirds - 1;
    final currentWird = khatma.wirds[currentWirdIndex];

    final daysLate = context.read<KhatmaCubit>().getDaysLate(khatma.id);

    // Key must match exactly what IsolatedWirdScreen writes:
    // 'wird_{startDate}_{wirdIndex}_current_page'
    // We use the khatma startDate formatted as yyyy-MM-dd as the stable key prefix.
    final savedPage =
        CacheHelper.prefs.getInt(
          'wird_${khatma.id}_${currentWirdIndex}_current_page',
        ) ??
        0;
    // D3 (Rule 11): the button reads "أكمل القراءة" once the Wird has been
    // opened, even on page 1 — the opened flag, not the saved page, decides.
    // savedPage > 0 stays as a fallback for Wirds already in progress.
    final hasStartedReading =
        isWirdOpened(khatma.id, currentWirdIndex) || savedPage > 0;
    // Wird card colour systems (Yousef 2026-12-21): the card itself is
    // black in dark / cream in light with gold edges and inner glow
    // only — never a gold background. Primary (metallic) buttons keep
    // dark text/icons in both modes; secondary buttons use bright
    // gold on the dark fill and deep gold on the cream fill, so icon
    // and text stay clearly visible in each mode separately.
    const primaryButtonFg = MetallicGold.onGold;
    final secondaryButtonFg = isDark
        ? MetallicGold.brightGold
        : AppTokens.goldOnLight;
    final wirdCardTitleFg = isDark ? MetallicGold.cream : AppTokens.warmBlack;

    return Stack(
      children: [
        SingleChildScrollView(
          padding: EdgeInsets.only(
            left: 16.w,
            right: 16.w,
            top: 16.h,
            bottom: 180.h,
          ), // add bottom padding for FAB
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (daysLate > 0)
                // Late warning like the home reminder card (Yousef
                // 2026-12-21): red-tinted surface, red border and
                // red inner glow — not a gold frame — with a
                // yellow warning triangle edged in red and a red
                // exclamation. No duplicate ⚠️ emoji in the text.
                Container(
                  margin: const EdgeInsets.only(bottom: 32),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: AppTokens.redBright.withValues(
                      alpha: isDark ? 0.15 : 0.10,
                    ),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: AppTokens.redBright.withValues(alpha: 0.55),
                      width: 1.5,
                    ),
                  ),
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: GoldInnerGlow(
                          borderRadius: BorderRadius.circular(16),
                          color: context.redText,
                        ),
                      ),
                      Row(
                        children: [
                          SizedBox(
                            width: 30,
                            height: 30,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                FaIcon(
                                  FontAwesomeIcons.triangleExclamation,
                                  color: context.redText,
                                  size: 28,
                                ),
                                FaIcon(
                                  FontAwesomeIcons.triangleExclamation,
                                  color: isDark
                                      ? AppTokens.amber700
                                      : AppTokens.videoHighlight,
                                  size: 23,
                                ),
                                Padding(
                                  padding: const EdgeInsets.only(top: 5),
                                  child: Text(
                                    '!',
                                    style: TextStyle(
                                      color: context.redText,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w900,
                                      height: 1,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              daysLate == 1
                                  ? "أنت متأخر ورد واحد"
                                  : daysLate == 2
                                  ? "أنت متأخر وردين"
                                  : "أنت متأخر $daysLate أوراد",
                              style: TextStyle(
                                color: context.redText,
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                fontFamily: AppConsts.cairo,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                )
              else if (daysLate < 0)
                GoldCard(
                  margin: const EdgeInsets.only(bottom: 32),
                  borderRadius: BorderRadius.circular(16),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      const FaIcon(
                        FontAwesomeIcons.circleCheck,
                        color: MetallicGold.brightGold,
                        size: 22,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          daysLate == -1
                              ? "🌟 ممتاز! أنت سابق بـ ورد واحد"
                              : daysLate == -2
                              ? "🌟 ممتاز! أنت سابق بـ وردين"
                              : "🌟 ممتاز! أنت سابق بـ ${-daysLate} أوراد",
                          style: TextStyle(
                            color: isDark ? AppTokens.white : AppTokens.black87,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            fontFamily: AppConsts.cairo,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else
                GoldCard(
                  margin: const EdgeInsets.only(bottom: 32),
                  borderRadius: BorderRadius.circular(16),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      FaIcon(
                        FontAwesomeIcons.circleCheck,
                        color: isDark
                            ? AppTokens.goldBright
                            : AppTokens.goldOnLight,
                        size: 22,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          "أنت تسير بمعدل منتظم وممتاز!",
                          style: TextStyle(
                            color: isDark
                                ? AppTokens.goldBright
                                : AppTokens.goldOnLight,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            fontFamily: AppConsts.cairo,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              GoldCard(
                emphasized: true,
                borderRadius: BorderRadius.circular(20),
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Text(
                      khatma.name.isNotEmpty ? khatma.name : "الورد الحالي",
                      style: TextStyle(
                        color: wirdCardTitleFg,
                        fontSize: 22,
                        fontFamily: AppConsts.expoArabic,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 15),
                    if (currentWird.startSurahName.isNotEmpty) ...[
                      _buildWirdLine(
                        "من قوله تعالى:",
                        "سورة ${currentWird.startSurahName} - آية ${currentWird.startAyah}",
                        isDark: isDark,
                      ),
                      const SizedBox(height: 8),
                      _buildWirdLine(
                        "إلى قوله تعالى:",
                        "سورة ${currentWird.endSurahName} - آية ${currentWird.endAyah}",
                        isDark: isDark,
                      ),
                    ] else ...[
                      _buildWirdLine(
                        "الورد:",
                        "من صفحة ${currentWird.startPage} إلى صفحة ${currentWird.endPage}",
                        isDark: isDark,
                      ),
                    ],
                    const SizedBox(height: 15),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppTokens.white.withValues(alpha: 0.07)
                            : AppTokens.black.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: MetallicGold.border.withValues(alpha: 0.65),
                        ),
                      ),
                      child: Text(
                        "صفحة ${currentWird.startPage} إلى ${currentWird.endPage}",
                        style: TextStyle(
                          color: wirdCardTitleFg,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),

                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        Expanded(
                          child: MetallicButton.icon(
                            icon: const FaIcon(
                              FontAwesomeIcons.bookQuran,
                              color: primaryButtonFg,
                            ),
                            label: Text(
                              hasStartedReading ? "أكمل القراءة" : "اقرأ الورد",
                              style: const TextStyle(
                                color: primaryButtonFg,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            onPressed: () {
                              if (currentIndex >= totalWirds) return;
                              navigatorKey.currentState!
                                  .push(
                                    MaterialPageRoute(
                                      builder: (_) => IsolatedWirdScreen(
                                        isWirdMode: true,
                                        khatmaId: khatma.id,
                                        wirdIndex: currentWirdIndex,
                                        targetStartPage: currentWird.startPage,
                                        targetEndPage: currentWird.endPage,
                                      ),
                                    ),
                                  )
                                  .then((_) {
                                    if (mounted) setState(() {});
                                  });
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: MetallicOutlinedButton.icon(
                            icon: FaIcon(
                              FontAwesomeIcons.check,
                              color: secondaryButtonFg,
                            ),
                            label: Text(
                              "أتممت القراءة",
                              style: TextStyle(
                                color: secondaryButtonFg,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(
                                color: secondaryButtonFg,
                                width: 2,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            onPressed: () async {
                              if (currentIndex >= totalWirds) return;
                              final isFinished =
                                  await WirdCompletionService.complete(
                                    context: context,
                                    isWirdMode: true,
                                    khatmaId: khatma.id,
                                    wirdIndex: currentWirdIndex,
                                  );
                              CacheHelper.prefs.setInt(
                                'wird_${khatma.id}_${currentWirdIndex}_current_page',
                                0,
                              );
                              // D3 (Rule 11): the completed Wird is done, not
                              // "to continue" — clear its opened flag too.
                              unawaited(
                                clearWirdOpened(khatma.id, currentWirdIndex),
                              );
                              if (!context.mounted) return;
                              if (isFinished) {
                                await showKhatmaCompletionCelebrationDialog(
                                  context,
                                  khatmaName: khatma.name.isNotEmpty
                                      ? khatma.name
                                      : 'ختمة القرآن الكريم',
                                );
                                if (context.mounted &&
                                    Navigator.of(context).canPop()) {
                                  Navigator.of(context).pop();
                                }
                              } else {
                                GoldToast.show(
                                  context,
                                  'تقبل الله طاعتكم!',
                                  variant: GoldPopupVariant.celebration,
                                );
                              }
                            },
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 12),

                    Row(
                      children: [
                        Expanded(
                          child: MetallicOutlinedButton.icon(
                            icon: Icon(
                              Icons.share_rounded,
                              color: secondaryButtonFg,
                              size: 18,
                            ),
                            label: Text(
                              "مشاركة الورد",
                              style: TextStyle(
                                color: secondaryButtonFg,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(
                                color: secondaryButtonFg,
                                width: 1,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 10),
                            ),
                            onPressed: () {
                              if (currentIndex >= totalWirds) return;
                              _showExportConfirmationDialog(
                                isShare: true,
                                wirdIndex: currentWirdIndex,
                                startPage: currentWird.startPage,
                                endPage: currentWird.endPage,
                              );
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: MetallicOutlinedButton.icon(
                            icon: Icon(
                              Icons.download_rounded,
                              color: secondaryButtonFg,
                              size: 18,
                            ),
                            label: Text(
                              "حفظ صور الورد",
                              style: TextStyle(
                                color: secondaryButtonFg,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(
                                color: secondaryButtonFg,
                                width: 1,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 10),
                            ),
                            onPressed: () {
                              if (currentIndex >= totalWirds) return;
                              _showExportConfirmationDialog(
                                isShare: false,
                                wirdIndex: currentWirdIndex,
                                startPage: currentWird.startPage,
                                endPage: currentWird.endPage,
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // ── Share as TEXT button ────────────────────────────────
                    SizedBox(
                      width: double.infinity,
                      child: MetallicButton.icon(
                        icon: const Icon(
                          Icons.message_rounded,
                          color: primaryButtonFg,
                          size: 18,
                        ),
                        label: const Text(
                          "مشاركة نص الورد",
                          style: TextStyle(
                            color: primaryButtonFg,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          elevation: 0,
                        ),
                        onPressed: () {
                          if (currentIndex >= totalWirds) return;
                          _showTextShareDialog(
                            khatma: khatma,
                            wirdIndex: currentWirdIndex,
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 30),

              Text(
                "نسبة الإنجاز: ${(progress * 100).toStringAsFixed(1)}%",
                style: TextStyle(
                  fontSize: 18,
                  fontFamily: AppConsts.cairo,
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).textTheme.bodyLarge?.color,
                ),
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 12,
                  backgroundColor: isDark
                      ? MetallicGold.warmBlack
                      : AppTokens.goldContainerLight,
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    AppTokens.goldBright,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                "أتممت $currentIndex من أصل $totalWirds ورد",
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: (Theme.of(context).brightness == Brightness.dark
                      ? AppTokens.goldCream
                      : AppTokens.goldOnLight),
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FaIcon(
                    FontAwesomeIcons.calendarDay,
                    size: 13,
                    color: context.goldText,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    "تاريخ البدء: ${DateFormat('d MMMM yyyy', 'ar').format(khatma.startDate)}",
                    style: TextStyle(
                      color:
                          (Theme.of(context).brightness == Brightness.dark
                                  ? AppTokens.goldBright
                                  : AppTokens.goldOnLight)
                              .withValues(alpha: 0.8),
                      fontSize: 12.5,
                      fontFamily: AppConsts.cairo,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 24),

              Row(
                children: [
                  Expanded(
                    child: _buildNavButton(
                      context,
                      "الأوراد السابقة ($currentIndex)",
                      FontAwesomeIcons.clockRotateLeft.data,
                      () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => WirdListScreen(
                            khatmaId: khatma.id,
                            showPrevious: true,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 15),
                  Expanded(
                    child: _buildNavButton(
                      context,
                      "الأوراد القادمة (${totalWirds > currentIndex ? totalWirds - currentIndex - 1 : 0})",
                      FontAwesomeIcons.forwardFast.data,
                      () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => WirdListScreen(
                            khatmaId: khatma.id,
                            showPrevious: false,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (_isExporting)
          Container(
            color: AppTokens.black54,
            child: Center(
              child: GoldCard(
                borderRadius: BorderRadius.circular(20),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 40,
                    vertical: 32,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 20),
                      const Text(
                        'جاري التصدير...',
                        style: TextStyle(
                          fontFamily: AppConsts.cairo,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '$_exportCompleted / $_exportTotal',
                        style: TextStyle(
                          fontFamily: AppConsts.cairo,
                          fontSize: 14,
                          color: context.mutedText,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  void _showExportConfirmationDialog({
    required bool isShare,
    required int wirdIndex,
    required int startPage,
    required int endPage,
  }) {
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final gold = context.goldText;

          return GoldAlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(
                color: isDark ? MetallicGold.brightGold : MetallicGold.border,
                width: 1.2,
              ),
            ),
            title: Text(
              isShare ? 'مشاركة صور الورد' : 'حفظ صور الورد',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'cairo',
                fontWeight: FontWeight.bold,
                color: isDark
                    ? MetallicGold.brightGold
                    : MetallicGold.frameTextLight,
              ),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Info Box
                GoldCard(
                  borderRadius: BorderRadius.circular(12),
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline_rounded, color: gold, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'سيتم تصدير ${endPage - startPage + 1} صفحة. يرجى اختيار الجودة المناسبة لجهازك.',
                          style: TextStyle(
                            fontFamily: 'cairo',
                            fontSize: 12,
                            color: isDark
                                ? AppTokens.white70
                                : AppTokens.black87,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Quality Selector
                const Text(
                  'اختر جودة الصور:',
                  style: TextStyle(
                    fontFamily: 'cairo',
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _buildQualityChip(
                      label: 'عالية',
                      value: 5.0,
                      isSelected: _selectedQuality == 5.0,
                      onTap: () => setDlgState(() => _selectedQuality = 5.0),
                    ),
                    const SizedBox(width: 8),
                    _buildQualityChip(
                      label: 'متوسطة',
                      value: 3.0,
                      isSelected: _selectedQuality == 3.0,
                      onTap: () => setDlgState(() => _selectedQuality = 3.0),
                    ),
                    const SizedBox(width: 8),
                    _buildQualityChip(
                      label: 'منخفضة',
                      value: 1.0,
                      isSelected: _selectedQuality == 1.0,
                      onTap: () => setDlgState(() => _selectedQuality = 1.0),
                    ),
                  ],
                ),

                const SizedBox(height: 25),
                SizedBox(
                  width: double.infinity,
                  child: MetallicButton.icon(
                    style: ElevatedButton.styleFrom(
                      foregroundColor: MetallicGold.onGold,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _exportWirdPages(
                        wirdIndex: wirdIndex,
                        startPage: startPage,
                        endPage: endPage,
                        saveToGallery: !isShare,
                        quality: _selectedQuality,
                      );
                    },
                    icon: Icon(
                      isShare ? Icons.share_rounded : Icons.download_rounded,
                    ),
                    label: Text(
                      isShare ? 'مشاركة الآن' : 'حفظ في الجهاز الآن',
                      style: const TextStyle(fontFamily: 'cairo', fontSize: 15),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildQualityChip({
    required String label,
    required double value,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return MetallicChip(
      selected: isSelected,
      onSelected: (_) => onTap(),
      label: Text(
        label,
        style: const TextStyle(
          fontFamily: 'cairo',
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    );
  }

  Future<void> _exportWirdPages({
    required int wirdIndex,
    required int startPage,
    required int endPage,
    required bool saveToGallery,
    double quality = 5.0,
  }) async {
    final startedAt = DateTime.now();
    final stopwatch = Stopwatch()..start();
    final totalPages = (endPage - startPage + 1).clamp(0, 604);
    var outcome = 'failed';
    var reason = 'unexpected_termination';
    AppLogger.logEvent('WirdImageExport', 'operation_started', {
      'trigger': 'user_action',
      'mode': saveToGallery ? 'save_to_gallery' : 'share',
      'startPage': startPage,
      'endPage': endPage,
      'requestedPages': totalPages,
      'quality': quality,
      'startedAt': startedAt.toIso8601String(),
    });
    try {
      if (saveToGallery) {
        try {
          final hasAccess = await Gal.hasAccess(toAlbum: true);
          if (!hasAccess) {
            final granted = await Gal.requestAccess(toAlbum: true);
            if (!granted) {
              outcome = 'skipped';
              reason = 'gallery_permission_denied';
              if (mounted) {
                _showTopNotification(
                  context,
                  'يرجى إعطاء صلاحية الوصول للصور لحفظ صفحات الورد في المعرض',
                  isError: true,
                );
              }
              return;
            }
          }
        } catch (e) {
          AppLogger.logEvent(
            'WirdImageExport',
            'gallery_permission_check_failed',
            {'reason': 'exception_${e.runtimeType}'},
          );
          debugPrint('Gal access check error type: ${e.runtimeType}');
        }
      }

      setState(() {
        _isExporting = true;
        _exportCompleted = 0;
        _exportTotal = totalPages;
      });

      final wurde = widget.khatma.wirds[wirdIndex];
      final isPartial = wurde.isPartial;
      final completer = Completer<List<String>>();

      navigatorKey.currentState!.push(
        MaterialPageRoute(
          builder: (_) => MultiBlocProvider(
            providers: [
              BlocProvider(create: (context) => QuranCubit(QuranRepo())),
              BlocProvider(create: (context) => VersePlayerCubit()),
            ],
            child: _ExportWirdRenderer(
              startPage: startPage,
              endPage: endPage,
              startSuraNumber: isPartial ? wurde.startSuraNumber : null,
              startAyah: isPartial ? wurde.startAyah : null,
              endSuraNumber: isPartial ? wurde.endSuraNumber : null,
              endAyah: isPartial ? wurde.endAyah : null,
              quality: quality,
              onProgress: (completed, total) {
                if (mounted) {
                  setState(() {
                    _exportCompleted = completed;
                    _exportTotal = total;
                  });
                }
              },
              onComplete: (paths) {
                completer.complete(paths);
              },
            ),
          ),
        ),
      );

      final capturedPaths = await completer.future;

      if (!mounted) {
        outcome = 'cancelled';
        reason = 'view_unmounted_after_capture';
        return;
      }

      setState(() => _isExporting = false);

      if (capturedPaths.isEmpty) {
        outcome = 'failed';
        reason = 'no_pages_captured';
        _showTopNotification(context, 'لم يتم التقاط أي صفحة', isError: true);
        return;
      }

      if (saveToGallery) {
        try {
          int savedCount = 0;
          int failedCount = 0;
          for (var index = 0; index < capturedPaths.length; index++) {
            final path = capturedPaths[index];
            try {
              // Sequential saving with fallback if custom album fails on some Android versions
              try {
                await Gal.putImage(path, album: 'عباد الرحمن');
              } catch (_) {
                await Gal.putImage(path);
              }
              savedCount++;
              AppLogger.logEvent('WirdImageExport', 'gallery_image_saved', {
                'imageNumber': index + 1,
                'totalImages': capturedPaths.length,
              });

              // Small delay between gal saves
              await Future.delayed(const Duration(milliseconds: 100));
            } catch (e) {
              failedCount++;
              AppLogger.logEvent('WirdImageExport', 'gallery_image_failed', {
                'imageNumber': index + 1,
                'reason': 'exception_${e.runtimeType}',
              });
              debugPrint(
                'Failed to save exported Wird image type: ${e.runtimeType}',
              );
            }
          }
          outcome = savedCount == capturedPaths.length
              ? 'success'
              : savedCount > 0
              ? 'partial_success'
              : 'failed';
          reason =
              'saved=$savedCount failed=$failedCount captured=${capturedPaths.length}';

          if (mounted) {
            _showTopNotification(
              context,
              savedCount > 0
                  ? '✅ تم حفظ $savedCount صفحة في المعرض بنجاح'
                  : '❌ فشل حفظ الصور في المعرض',
              isError: savedCount == 0,
            );
          }
        } catch (e) {
          outcome = 'failed';
          reason = 'gallery_save_exception_${e.runtimeType}';
          AppLogger.logEvent('WirdImageExport', 'gallery_save_failed', {
            'reason': reason,
            'imageCount': capturedPaths.length,
          });
          if (mounted) {
            _showTopNotification(
              context,
              'خطأ عام أثناء الحفظ: $e',
              isError: true,
            );
          }
        }
      } else {
        try {
          await SharePlus.instance.share(
            ShareParams(
              files: capturedPaths.map((p) => XFile(p)).toList(),
              text: 'ورد اليوم — من تطبيق عِبَادُ الرَّحْمَٰن 📖',
            ),
          );
          outcome = 'share_sheet_returned';
          reason = 'share_request_returned_without_error';
          AppLogger.logEvent('WirdImageExport', 'share_request_returned', {
            'imageCount': capturedPaths.length,
          });
        } catch (e) {
          outcome = 'failed';
          reason = 'share_exception_${e.runtimeType}';
          AppLogger.logEvent('WirdImageExport', 'share_request_failed', {
            'imageCount': capturedPaths.length,
            'reason': reason,
          });
          if (mounted) {
            _showTopNotification(
              context,
              'خطأ أثناء المشاركة: $e',
              isError: true,
            );
          }
        }
      }
    } catch (error) {
      outcome = 'failed';
      reason = 'exception_${error.runtimeType}';
      AppLogger.logEvent('WirdImageExport', 'operation_error', {
        'reason': reason,
        'mode': saveToGallery ? 'save_to_gallery' : 'share',
      });
      rethrow;
    } finally {
      AppLogger.logEvent('WirdImageExport', 'operation_finished', {
        'outcome': outcome,
        'reason': reason,
        'mode': saveToGallery ? 'save_to_gallery' : 'share',
        'startPage': startPage,
        'endPage': endPage,
        'requestedPages': totalPages,
        'startedAt': startedAt.toIso8601String(),
        'finishedAt': DateTime.now().toIso8601String(),
        'durationMs': stopwatch.elapsedMilliseconds,
      });
    }
  }

  static void _showTopNotification(
    BuildContext context,
    String message, {
    bool isError = false,
  }) {
    GoldToast.show(
      context,
      message.replaceAll('✅ ', '').replaceAll('❌ ', ''),
      variant: isError ? GoldPopupVariant.error : GoldPopupVariant.success,
    );
  }

  Widget _buildWirdLine(String title, String subtitle, {required bool isDark}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          title,
          style: TextStyle(
            color: isDark ? MetallicGold.brightGold : AppTokens.goldOnLight,
            fontSize: 14,
          ),
        ),
        const SizedBox(width: 8),
        Text(
          subtitle,
          style: TextStyle(
            color: isDark ? AppTokens.white : AppTokens.warmBlack,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }

  Widget _buildNavButton(
    BuildContext context,
    String title,
    IconData icon,
    VoidCallback onTap,
  ) {
    return GoldCard(
      onTap: onTap,
      borderRadius: BorderRadius.circular(15),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
      // Full card width (Yousef 2026-12-21): the bare Column shrank
      // to its widest child and GoldCard's Stack parked it at the
      // start edge, so icon + text hugged one side instead of
      // sitting truly centred in the button.
      child: SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(
              icon,
              color: (Theme.of(context).brightness == Brightness.dark
                  ? AppTokens.goldBright
                  : AppTokens.goldOnLight),
              size: 30,
            ),
            const SizedBox(height: 10),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Theme.of(context).textTheme.bodyLarge?.color,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Text Share helpers injected into separate section ─────────────────────

extension _WirdTextShare on _KhatmaDetailsViewState {
  String _toArabicDigits(int n) {
    const map = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
    return n.toString().split('').map((c) {
      final d = int.tryParse(c);
      return d != null ? map[d] : c;
    }).join();
  }

  String _wirdTimeLabel(KhatmaModel khatma, int wirdIndex) {
    final type = khatma.notificationType;
    if (type == 'prayer') {
      const prayers = ['الفجر', 'الضحى', 'الظهر', 'العصر', 'المغرب', 'العشاء'];
      return prayers[wirdIndex % prayers.length];
    }
    if (type == 'daily' && khatma.dailyTime != null) return khatma.dailyTime!;
    return 'اليومي';
  }

  String _hijriMonthName(int month) {
    const names = [
      '',
      'مُحَرَّم',
      'صَفَر',
      'رَبِيع الأَوَّل',
      'رَبِيع الثَّانِي',
      'جُمَادَى الأُولَى',
      'جُمَادَى الآخِرَة',
      'رَجَب',
      'شَعْبَان',
      'رَمَضَان',
      'شَوَّال',
      'ذُو القَعْدَة',
      'ذُو الحِجَّة',
    ];
    return month >= 1 && month <= 12 ? names[month] : '';
  }

  // Returns 2 share text variants (Simple, Detailed).
  (String, String) _buildWirdShareTexts(KhatmaModel khatma, int wirdIndex) {
    final wurde = khatma.wirds[wirdIndex];
    HijriCalendar.setLocal('ar');
    // Use the offset-adjusted Hijri date so the shared text matches the app UI.
    final hijri = PrayerService().getAdjustedHijri();
    final now = DateTime.now();
    final dayName = DateFormat('EEEE', 'ar').format(now);
    final today = _toArabicDigits(hijri.hDay);
    final yearH = _toArabicDigits(hijri.hYear);
    final monthName = _hijriMonthName(hijri.hMonth);
    final wirdTime = _wirdTimeLabel(khatma, wirdIndex);
    final startPage = _toArabicDigits(wurde.startPage);
    final endPage = _toArabicDigits(wurde.endPage);
    final pageCount = _toArabicDigits(wurde.endPage - wurde.startPage + 1);

    // Build the full list of Surah names covered by this wird.
    final List<String> surahNames = [];
    final int sStart = wurde.startSuraNumber.clamp(1, 114);
    final int sEnd = wurde.endSuraNumber.clamp(1, 114);
    for (int n = sStart; n <= sEnd; n++) {
      surahNames.add(quran.getSurahNameArabic(n));
    }
    // Compact first→last for formatted.
    final surahShort = surahNames.length == 1
        ? surahNames.first
        : '${surahNames.first} ← ${surahNames.last}';

    // Page range e.g. "٣٩٩ و ٤٠٠" or "٣٩٩ - ٤٠١"
    final pageRange = wurde.startPage == wurde.endPage
        ? startPage
        : (wurde.endPage - wurde.startPage == 1)
        ? '$startPage و $endPage'
        : '$startPage - $endPage';

    // ── Format 1: simple compact ────────────────────────────────────────
    final simple =
        '*وِرد اليوم $today $monthName $yearHهـ*\n'
        '*صفحة $pageRange*';

    // ── Format 2: full formatted (no app name) ──────────────────────
    final formatted =
        '*• الـوِرد الـيَـومِـي لِشَهْرِ $monthName لِعام $yearH هـ :*\n\n'
        '*📅 — الـيوم : " $dayName ( $today $monthName ) "*\n'
        '*📖 — إسـم السورة : ( $surahShort )*\n'
        '*🕋 — وِرد : ( $wirdTime )*\n'
        '*$pageCount — الصفحات مِـن : \' $startPage  -  $endPage \'*';

    return (simple, formatted);
  }

  void _showTextShareDialog({
    required KhatmaModel khatma,
    required int wirdIndex,
  }) {
    final texts = _buildWirdShareTexts(khatma, wirdIndex);
    int selected = 0; // 0: simple, 1: detailed
    bool withLink = true;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          // Metallic system (2026-12-17): selected tile = metallic
          // gradient + dark text, unselected = outlined bright
          // gold + cream text. The old custom tile was flat tan
          // (#D0A871 @220) with white text.
          Widget chip(int idx, String label, IconData icon) {
            return SizedBox(
              width: 100,
              child: MetallicChip(
                selected: selected == idx,
                onSelected: (_) => setDlg(() => selected = idx),
                vertical: true,
                icon: Icon(icon, size: 20),
                label: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: AppConsts.cairo,
                    fontSize: 12,
                  ),
                ),
                padding: const EdgeInsets.symmetric(
                  vertical: 12,
                  horizontal: 4,
                ),
                borderRadius: BorderRadius.circular(10),
              ),
            );
          }

          final baseText = selected == 0 ? texts.$1 : texts.$2;
          const linkText =
              '\n\nتطبيق عِبَادُ الرَّحْمَٰن:\nhttps://play.google.com/store/apps/details?id=app.ibad_al_rahmann';
          final displayText = withLink ? '$baseText$linkText' : baseText;

          return GoldAlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(
                color: isDark ? MetallicGold.brightGold : MetallicGold.border,
                width: 1.2,
              ),
            ),
            title: Row(
              children: [
                Icon(
                  Icons.message_outlined,
                  color: isDark
                      ? MetallicGold.brightGold
                      : MetallicGold.frameTextLight,
                ),
                const SizedBox(width: 8),
                Text(
                  'مشاركة نص الورد',
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    color: isDark
                        ? MetallicGold.brightGold
                        : MetallicGold.frameTextLight,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      chip(0, 'صيغة بسيطة', Icons.flash_on_outlined),
                      const SizedBox(width: 12),
                      chip(1, 'صيغة مفصلة', Icons.format_list_bulleted_rounded),
                    ],
                  ),
                  const SizedBox(height: 14),
                  MetallicSwitchListTile(
                    title: const Text(
                      'إدراج اسم ورابط التطبيق',
                      style: TextStyle(
                        fontFamily: AppConsts.cairo,
                        fontSize: 13,
                      ),
                    ),
                    value: withLink,
                    onChanged: (v) => setDlg(() => withLink = v),
                    contentPadding: EdgeInsets.zero,
                  ),
                  const SizedBox(height: 8),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: SizedBox(
                      key: ValueKey(selected.toString() + withLink.toString()),
                      width: double.infinity,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 220),
                        child: GoldCard(
                          borderRadius: BorderRadius.circular(12),
                          padding: const EdgeInsets.all(14),
                          child: SingleChildScrollView(
                            child: Text(
                              displayText,
                              textAlign: TextAlign.right,
                              textDirection: ui.TextDirection.rtl,
                              style: TextStyle(
                                fontFamily: AppConsts.cairo,
                                fontSize: 13,
                                height: 1.9,
                                color: isDark
                                    ? AppTokens.white
                                    : AppTokens.black87,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: MetallicOutlinedButton.icon(
                          icon: const Icon(Icons.copy_outlined, size: 16),
                          label: const Text('نسخ'),
                          style: OutlinedButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            textStyle: const TextStyle(
                              fontFamily: AppConsts.cairo,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: displayText));
                            if (ctx.mounted &&
                                (ModalRoute.of(ctx)?.isCurrent ?? false)) {
                              Navigator.pop(ctx);
                            }
                            GoldToast.show(context, 'تم نسخ النص');
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: MetallicButton.icon(
                          icon: const Icon(Icons.share_outlined, size: 16),
                          label: const Text('مشاركة'),
                          style: ElevatedButton.styleFrom(
                            foregroundColor: MetallicGold.onGold,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            textStyle: const TextStyle(
                              fontFamily: AppConsts.cairo,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          onPressed: () {
                            Navigator.pop(ctx);
                            SharePlus.instance.share(
                              ShareParams(text: displayText),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ExportWirdRenderer extends StatefulWidget {
  final int startPage;
  final int endPage;
  final int? startSuraNumber;
  final int? startAyah;
  final int? endSuraNumber;
  final int? endAyah;
  final double quality;
  final void Function(int completed, int total) onProgress;
  final void Function(List<String> paths) onComplete;

  const _ExportWirdRenderer({
    required this.startPage,
    required this.endPage,
    this.startSuraNumber,
    this.startAyah,
    this.endSuraNumber,
    this.endAyah,
    required this.quality,
    required this.onProgress,
    required this.onComplete,
  });

  @override
  State<_ExportWirdRenderer> createState() => _ExportWirdRendererState();
}

class _ExportWirdRendererState extends State<_ExportWirdRenderer> {
  final GlobalKey _captureKey = GlobalKey();
  late int _currentPage;
  int _totalPages = 0;
  int _currentCapturingIndex = 0;
  Completer<void>? _pageLoadCompleter;

  @override
  void initState() {
    super.initState();
    _currentPage = widget.startPage;
    _totalPages = (widget.endPage - widget.startPage + 1).clamp(0, 604);
    WidgetsBinding.instance.addPostFrameCallback((_) => _startCapture());
  }

  Future<void> _startCapture() async {
    final cubit = context.read<QuranCubit>();
    final List<String> capturedPaths = [];
    final captureStartedAt = DateTime.now();
    final captureStopwatch = Stopwatch()..start();
    var failedPages = 0;
    var preloadWarnings = 0;

    AppLogger.logEvent('WirdImageExport', 'capture_started', {
      'startPage': widget.startPage,
      'endPage': widget.endPage,
      'requestedPages': _totalPages,
      'quality': widget.quality,
      'startedAt': captureStartedAt.toIso8601String(),
    });
    AppLogger.log(
      "ExportWird",
      "Starting export for pages ${widget.startPage} to ${widget.endPage} (total: $_totalPages pages, quality: ${widget.quality})",
    );

    // 1. Preload all fonts and DB data for all pages before capturing
    for (int p = widget.startPage; p <= widget.endPage; p++) {
      try {
        final family = FontsHelper.getFontFamily(p);
        if (!FontsHelper.isFontLoaded(family)) {
          await FontsHelper.loadFontFromFamily(family);
        }
        await QuranWbwDbHelper.instance.getPageLines(p);
        await QuranWbwDbHelper.instance.getPageWords(p);
      } catch (e) {
        preloadWarnings++;
        AppLogger.logEvent('WirdImageExport', 'page_preload_failed', {
          'page': p,
          'reason': 'exception_${e.runtimeType}',
        });
        AppLogger.log(
          'ExportWird',
          'Preload warning for page $p, error type: ${e.runtimeType}',
        );
      }
    }

    cubit.toggleExporting(true);

    // 2. Sequential render and capture
    for (int p = widget.startPage; p <= widget.endPage; p++) {
      final index = p - widget.startPage + 1;
      _pageLoadCompleter = Completer<void>();

      if (mounted) {
        setState(() {
          _currentPage = p;
          _currentCapturingIndex = index;
        });
      }

      // Await page loading signal with safety timeout
      try {
        await _pageLoadCompleter!.future.timeout(
          const Duration(milliseconds: 2500),
          onTimeout: () {
            AppLogger.log("ExportWird", "Page $p load timeout fallback");
          },
        );
      } catch (_) {}

      // Wait for layout and repaint frames
      await WidgetsBinding.instance.endOfFrame;
      await Future<void>.delayed(const Duration(milliseconds: 150));
      await WidgetsBinding.instance.endOfFrame;

      try {
        RenderRepaintBoundary? boundary;
        final currentCtx = _captureKey.currentContext;
        if (currentCtx != null && currentCtx.mounted) {
          final ro = currentCtx.findRenderObject();
          if (ro is RenderRepaintBoundary &&
              ro.hasSize &&
              ro.size.width > 0 &&
              ro.size.height > 0) {
            boundary = ro;
          }
        }

        if (boundary == null) {
          failedPages++;
          AppLogger.log(
            "ExportWird",
            "ERROR: RenderRepaintBoundary not ready for page $p!",
          );
        } else {
          AppLogger.log(
            "ExportWird",
            "Page $p ready for capture (size: ${boundary.size}, quality: ${widget.quality})",
          );

          ui.Image? image;
          try {
            image = await boundary.toImage(pixelRatio: widget.quality);
          } catch (e) {
            AppLogger.log(
              "ExportWird",
              "High-res capture failed at ratio ${widget.quality}, error type: ${e.runtimeType}; retrying with lower ratio...",
            );
            if (widget.quality > 2.0) {
              image = await boundary.toImage(pixelRatio: 2.0);
              AppLogger.logEvent('WirdImageExport', 'capture_fallback', {
                'page': p,
                'requestedQuality': widget.quality,
                'fallbackQuality': 2.0,
                'outcome': 'success',
              });
            }
          }

          if (image != null) {
            final byteData = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            if (byteData != null) {
              final buffer = byteData.buffer.asUint8List();
              final directory = await getTemporaryDirectory();
              final fileName =
                  'wird_page_${p}_${DateTime.now().millisecondsSinceEpoch}.png';
              final filePath = '${directory.path}/$fileName';
              final file = File(filePath);
              await file.writeAsBytes(buffer);
              capturedPaths.add(filePath);
              AppLogger.logEvent('WirdImageExport', 'page_captured', {
                'page': p,
                'imageBytes': buffer.length,
                'quality': widget.quality,
              });

              AppLogger.log(
                "ExportWird",
                "Successfully captured page $p (${buffer.length} bytes)",
              );
            } else {
              failedPages++;
              AppLogger.log(
                "ExportWird",
                "ERROR: toByteData returned null for page $p",
              );
            }
          } else {
            failedPages++;
            AppLogger.logEvent('WirdImageExport', 'page_capture_failed', {
              'page': p,
              'reason': 'image_capture_returned_null',
            });
          }
        }
      } catch (e) {
        failedPages++;
        AppLogger.logEvent('WirdImageExport', 'page_capture_failed', {
          'page': p,
          'reason': 'exception_${e.runtimeType}',
        });
        AppLogger.log(
          'ExportWird',
          'Page capture error on page $p, type: ${e.runtimeType}',
        );
      }

      widget.onProgress(index, _totalPages);
    }

    cubit.toggleExporting(false);

    AppLogger.log(
      "ExportWird",
      "Finished export. Total captured: ${capturedPaths.length} / $_totalPages",
    );
    AppLogger.logEvent('WirdImageExport', 'capture_finished', {
      'outcome': failedPages == 0 && capturedPaths.length == _totalPages
          ? 'success'
          : capturedPaths.isNotEmpty
          ? 'partial_success'
          : 'failed',
      'capturedPages': capturedPaths.length,
      'failedPages': failedPages,
      'preloadWarnings': preloadWarnings,
      'requestedPages': _totalPages,
      'startedAt': captureStartedAt.toIso8601String(),
      'finishedAt': DateTime.now().toIso8601String(),
      'durationMs': captureStopwatch.elapsedMilliseconds,
    });

    if (mounted && navigatorKey.currentState!.canPop()) {
      navigatorKey.currentState!.pop();
    }
    widget.onComplete(capturedPaths);
  }

  @override
  Widget build(BuildContext context) {
    final int? wirdColorVal = CacheHelper.prefs.getInt('wird_paper_color');
    final Color? savedColor = (wirdColorVal != null && wirdColorVal != -1)
        ? Color(wirdColorVal)
        : null;

    final quranTheme = Theme.of(context).extension<QuranThemeColors>();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final Color effectivePaperColor =
        savedColor ??
        (isDark
            ? (quranTheme?.paperColorDark ?? AppTokens.black)
            : (quranTheme?.paperColorLight ?? AppTokens.white));

    final textColor = effectivePaperColor.computeLuminance() < 0.5
        ? AppTokens.white
        : AppTokens.black;

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: effectivePaperColor,
        body: Stack(
          children: [
            SizedBox(
              width: MediaQuery.of(context).size.width,
              height: MediaQuery.of(context).size.height,
              child: RepaintBoundary(
                key: _captureKey,
                child: SelectedMushafPageWidget(
                  key: ValueKey('export_page_$_currentPage'),
                  pageNumber: _currentPage,
                  startSuraNumber: widget.startSuraNumber,
                  startAyah: widget.startAyah,
                  endSuraNumber: widget.endSuraNumber,
                  endAyah: widget.endAyah,
                  isZoomEnabled: false,
                  paperColorOverride: savedColor,
                  textColorOverride: textColor,
                  onPageLoaded: () {
                    if (_pageLoadCompleter != null &&
                        !_pageLoadCompleter!.isCompleted) {
                      _pageLoadCompleter!.complete();
                    }
                  },
                ),
              ),
            ),
            // Progress Overlay to avoid blank/white canvas appearance
            Container(
              color: AppTokens.black.withValues(alpha: 0.7),
              child: Center(
                child: GoldCard(
                  margin: const EdgeInsets.symmetric(horizontal: 32),
                  borderRadius: BorderRadius.circular(20),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 28,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: context.goldText),
                      const SizedBox(height: 20),
                      Text(
                        'جاري تجهيز وتصدير صفحات الورد...',
                        style: TextStyle(
                          fontFamily: AppConsts.cairo,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: isDark ? AppTokens.white : AppTokens.black87,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '$_currentCapturingIndex / $_totalPages',
                        style: TextStyle(
                          fontFamily: AppConsts.cairo,
                          fontSize: 15,
                          color: context.goldText,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
