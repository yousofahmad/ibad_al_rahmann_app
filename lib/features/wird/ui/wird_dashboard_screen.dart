import 'package:hive_flutter/hive_flutter.dart';
import '../../../core/theme/app_tokens.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';
import 'package:ibad_al_rahmann/core/helpers/app_formatters.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/screens/nekhtem_screen.dart';
import 'package:ibad_al_rahmann/widgets/app_skeleton.dart';

import '../bloc/khatma_cubit.dart';
import '../data/khatma_model.dart';
import 'new_khatma_screen.dart';
import 'khatma_details_view.dart';
import 'khatma_details_screen.dart';
import 'khatma_stats_screen.dart';

import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';

class WirdDashboardScreen extends StatefulWidget {
  const WirdDashboardScreen({super.key});

  @override
  State<WirdDashboardScreen> createState() => _WirdDashboardScreenState();
}

class _WirdDashboardScreenState extends State<WirdDashboardScreen> {
  Future<void> _showPrayerOffsetsDialog(
    BuildContext context,
    KhatmaCubit cubit,
    KhatmaModel khatma,
  ) async {
    final map =
        khatma.notificationOffsetMinutesMap ??
        {
          'الفجر': khatma.notificationOffsetMinutes,
          'الظهر': khatma.notificationOffsetMinutes,
          'العصر': khatma.notificationOffsetMinutes,
          'المغرب': khatma.notificationOffsetMinutes,
          'العشاء': khatma.notificationOffsetMinutes,
        };
    final fajrCtrl = TextEditingController(
      text: (map['الفجر'] ?? 30).toString(),
    );
    final dhuhrCtrl = TextEditingController(
      text: (map['الظهر'] ?? 30).toString(),
    );
    final asrCtrl = TextEditingController(
      text: (map['العصر'] ?? 30).toString(),
    );
    final maghribCtrl = TextEditingController(
      text: (map['المغرب'] ?? 30).toString(),
    );
    final ishaCtrl = TextEditingController(
      text: (map['العشاء'] ?? 30).toString(),
    );

    final isDark = Theme.of(context).brightness == Brightness.dark;

    final result = await showDialog<Map<String, int>>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(
            'تعديل دقائق التأخير',
            style: TextStyle(
              color: isDark ? AppTokens.white : AppTokens.black,
              fontWeight: FontWeight.bold,
            ),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildOffsetField('الفجر', fajrCtrl, isDark),
                const SizedBox(height: 10),
                _buildOffsetField('الظهر', dhuhrCtrl, isDark),
                const SizedBox(height: 10),
                _buildOffsetField('العصر', asrCtrl, isDark),
                const SizedBox(height: 10),
                _buildOffsetField('المغرب', maghribCtrl, isDark),
                const SizedBox(height: 10),
                _buildOffsetField('العشاء', ishaCtrl, isDark),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                'إلغاء',
                style: TextStyle(
                  color: (Theme.of(context).brightness == Brightness.dark
                      ? AppTokens.goldCream
                      : AppTokens.goldOnLight),
                ),
              ),
            ),
            MetallicButton(
              onPressed: () {
                Navigator.pop(ctx, {
                  'الفجر':
                      int.tryParse(
                        AppFormatters.toEnglishDigits(fajrCtrl.text),
                      ) ??
                      30,
                  'الظهر':
                      int.tryParse(
                        AppFormatters.toEnglishDigits(dhuhrCtrl.text),
                      ) ??
                      30,
                  'العصر':
                      int.tryParse(
                        AppFormatters.toEnglishDigits(asrCtrl.text),
                      ) ??
                      30,
                  'المغرب':
                      int.tryParse(
                        AppFormatters.toEnglishDigits(maghribCtrl.text),
                      ) ??
                      30,
                  'العشاء':
                      int.tryParse(
                        AppFormatters.toEnglishDigits(ishaCtrl.text),
                      ) ??
                      30,
                });
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTokens.goldBright,
                foregroundColor: MetallicGold.onGold,
              ),
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );

    if (result != null) {
      try {
        await cubit.updatePrayerOffsets(khatma.id, result);
        if (context.mounted) {
          GoldToast.show(context, 'تم الحفظ');
        }
      } catch (_) {
        if (context.mounted) {
          GoldToast.show(
            context,
            'تعذّر الحفظ، حاول مرة أخرى',
            variant: GoldPopupVariant.error,
          );
        }
      }
    }
  }

  Widget _buildOffsetField(
    String label,
    TextEditingController ctrl,
    bool isDark,
  ) {
    return Row(
      children: [
        SizedBox(
          width: 80,
          child: Text(
            label,
            style: TextStyle(
              color: isDark ? AppTokens.white : AppTokens.black,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        Expanded(
          child: TextField(
            controller: ctrl,
            keyboardType: TextInputType.number,
            style: TextStyle(color: isDark ? AppTokens.white : AppTokens.black),
            decoration: InputDecoration(
              suffixText: 'دقيقة',
              suffixStyle: TextStyle(
                color: (Theme.of(context).brightness == Brightness.dark
                    ? AppTokens.goldCream
                    : AppTokens.goldOnLight),
                fontSize: 12,
              ),
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _showStartDatePickerDialog(
    BuildContext context,
    KhatmaCubit cubit,
    DateTime currentStartDate,
    String kId,
  ) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: currentStartDate,
      firstDate: DateTime(now.year - 2, 1, 1),
      lastDate: DateTime(now.year + 2, 12, 31),
      helpText: 'تعديل تاريخ بدء الختمة',
    );
    if (picked != null) {
      await cubit.updateKhatmaStartDate(kId, picked);
      if (context.mounted) {
        GoldToast.show(
          context,
          'تم تعديل تاريخ بدء الختمة وتحديث جدول التأخير بنجاح',
        );
      }
    }
  }

  Future<void> _showTimePickerDialog(
    BuildContext context,
    KhatmaCubit cubit,
    String? currentTime,
    String khatmaId,
  ) async {
    final parts = (currentTime ?? '20:00').split(':');
    final initialTime = TimeOfDay(
      hour: int.tryParse(parts[0]) ?? 20,
      minute: int.tryParse(parts.length > 1 ? parts[1] : '0') ?? 0,
    );
    final picked = await showTimePicker(
      context: context,
      initialTime: initialTime,
      helpText: 'وقت التنبيه اليومي',
      builder: (ctx, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
    );
    if (picked != null) {
      final newTime =
          '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
      await cubit.updateDailyTime(khatmaId, newTime);
      if (context.mounted) {
        GoldToast.show(
          context,
          'تم ضبط وقت التنبيه اليومي على الساعة $newTime بنجاح',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppTokens.black : AppTokens.cFFF5F5F5;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: AppTokens.transparent,
        statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: bgColor,
        extendBodyBehindAppBar: false,
        appBar: AppBar(
          title: Text(
            "الورد اليومي",
            style: TextStyle(
              color: context.goldText,
              fontFamily: AppConsts.expoArabic,
              fontWeight: FontWeight.bold,
            ),
          ),
          backgroundColor: AppTokens.transparent,
          elevation: 0,
          centerTitle: true,
          scrolledUnderElevation: 0,
          actions: [
            IconButton(
              tooltip: 'إحصائيات وسجل الختمات',
              icon: FaIcon(
                FontAwesomeIcons.chartPie,
                color: context.goldText,
                size: 18,
              ),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const KhatmaStatsScreen()),
                );
              },
            ),
            BlocBuilder<KhatmaCubit, KhatmaState>(
              builder: (context, state) {
                if (state is KhatmaLoaded && state.khatmas.length == 1) {
                  final khatma = state.khatmas.first;
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'تعديل تاريخ بدء الختمة',
                        icon: FaIcon(
                          FontAwesomeIcons.calendarDay,
                          color: context.goldText,
                          size: 18,
                        ),
                        onPressed: () => _showStartDatePickerDialog(
                          context,
                          context.read<KhatmaCubit>(),
                          khatma.startDate,
                          khatma.id,
                        ),
                      ),
                      IconButton(
                        tooltip: 'تعديل وقت التنبيه',
                        icon: FaIcon(
                          FontAwesomeIcons.clock,
                          color: context.goldText,
                          size: 18,
                        ),
                        onPressed: () {
                          if (khatma.notificationType == 'prayer') {
                            _showPrayerOffsetsDialog(
                              context,
                              context.read<KhatmaCubit>(),
                              khatma,
                            );
                          } else {
                            _showTimePickerDialog(
                              context,
                              context.read<KhatmaCubit>(),
                              khatma.dailyTime,
                              khatma.id,
                            );
                          }
                        },
                      ),
                    ],
                  );
                }
                return const SizedBox.shrink();
              },
            ),
          ],
        ),
        body: Column(
          children: [
            // Ayah-on-unlock entry (Yousef, 2026-12-14): it is a khatma read
            // ayah-by-ayah on unlock, so its door sits here in the الورد
            // tab, above the khatmas — visible in every state (empty,
            // one khatma, list). This is its only entry point.
            _buildNekhtemCard(context, isDark),
            Expanded(
              child: ValueListenableBuilder(
                valueListenable: Hive.box('appDataBox').listenable(),
                builder: (context, box, _) {
                  // Force reload in case the cubit missed the update
                  final localState = context.read<KhatmaCubit>().state;
                  if (localState is KhatmaLoaded) {
                    // Try to reload from Hive silently to ensure sync
                    context.read<KhatmaCubit>().loadKhatma();
                  }
                  return BlocBuilder<KhatmaCubit, KhatmaState>(
                    builder: (context, state) {
                      if (state is KhatmaLoading) {
                        return Padding(
                          padding: EdgeInsets.only(top: 20.h),
                          child: AppSkeleton.card(height: 200.h),
                        );
                      } else if (state is KhatmaEmpty) {
                        return _buildEmptyState(context);
                      } else if (state is KhatmaLoaded) {
                        if (state.khatmas.isEmpty) {
                          return _buildEmptyState(context);
                        }
                        if (state.khatmas.length == 1) {
                          return KhatmaDetailsView(khatma: state.khatmas.first);
                        } else {
                          return _buildKhatmaList(
                            context,
                            state.khatmas,
                            isDark,
                          );
                        }
                      } else if (state is KhatmaError) {
                        return Center(
                          child: Text(
                            state.message,
                            style: TextStyle(color: context.redText),
                          ),
                        );
                      }
                      return const SizedBox.shrink();
                    },
                  );
                },
              ),
            ),
          ],
        ),
        floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
        floatingActionButton: BlocBuilder<KhatmaCubit, KhatmaState>(
          builder: (context, state) {
            if (state is KhatmaLoaded && state.khatmas.isNotEmpty) {
              if (state.khatmas.length == 1) {
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    // Delete keeps its RED meaning, metallic finish
                    // like the gold button beside it (Yousef
                    // 2026-12-23 «معدني برضو»): MetallicRed gradient,
                    // dark text ≥4.6:1 on every stop.
                    MetallicButton.icon(
                      variant: MetallicButtonVariant.red,
                      onPressed: () =>
                          _showDeleteDialog(context, state.khatmas.first.id),
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 16,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        textStyle: const TextStyle(
                          fontFamily: AppConsts.cairo,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      icon: const FaIcon(FontAwesomeIcons.trashCan, size: 18),
                      label: const Text(
                        "حذف",
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          fontFamily: AppConsts.cairo,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    // New-khatma is metallic gold in the new
                    // button shape (Yousef 2026-12-21); delete
                    // beside it is the only red button.
                    MetallicButton.icon(
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const NewKhatmaScreen(),
                          ),
                        );
                      },
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 16,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        textStyle: const TextStyle(
                          fontFamily: AppConsts.cairo,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      icon: const Icon(Icons.add),
                      label: const Text(
                        "ختمة جديدة",
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          fontFamily: AppConsts.cairo,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                );
              } else {
                // Same metallic gold new-khatma button as the
                // paired one above (Yousef 2026-12-21); red is
                // only for delete.
                return MetallicButton.icon(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const NewKhatmaScreen(),
                      ),
                    );
                  },
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 16,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    textStyle: const TextStyle(
                      fontFamily: AppConsts.cairo,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  icon: const Icon(Icons.add),
                  label: const Text(
                    "ختمة جديدة",
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontFamily: AppConsts.cairo,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                );
              }
            }
            return const SizedBox.shrink();
          },
        ),
      ),
    );
  }

  /// Ayah-on-unlock door in the الورد tab: opens [NekhtemScreen]
  /// (overlay enable, position,
  /// stats, downloads). Gold card matching this dashboard's style.
  Widget _buildNekhtemCard(BuildContext context, bool isDark) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16.w, 12.h, 16.w, 4.h),
      child: GoldCard(
        borderRadius: BorderRadius.circular(16.r),
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const NekhtemScreen()),
          );
        },
        child: Row(
          children: [
            FaIcon(
              FontAwesomeIcons.bookOpenReader,
              color: context.goldText,
              size: 26,
            ),
            SizedBox(width: 14.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'آية عند فتح القفل',
                    style: TextStyle(
                      fontFamily: AppConsts.expoArabic,
                      fontWeight: FontWeight.bold,
                      fontSize: 16.sp,
                      color: isDark ? AppTokens.white : AppTokens.black87,
                    ),
                  ),
                  SizedBox(height: 2.h),
                  Text(
                    'آية من وردك تظهر عند فتح القفل — التفعيل والإحصائيات والتنزيل',
                    style: TextStyle(
                      fontFamily: AppConsts.cairo,
                      fontSize: 12.sp,
                      color: (Theme.of(context).brightness == Brightness.dark
                          ? AppTokens.goldCream
                          : AppTokens.goldOnLight),
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.arrow_forward_ios, color: context.goldText, size: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FaIcon(
            FontAwesomeIcons.bookOpenReader,
            size: 80,
            color: context.goldText,
          ),
          const SizedBox(height: 20),
          Text(
            "لا توجد ختمة نشطة حالياً",
            style: TextStyle(
              fontSize: 22,
              fontFamily: AppConsts.expoArabic,
              color: Theme.of(context).textTheme.bodyLarge?.color,
            ),
          ),
          const SizedBox(height: 30),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTokens.cFFD0A871,
              foregroundColor: AppTokens.warmBlack,
              padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(30),
              ),
            ),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const NewKhatmaScreen()),
              );
            },
            child: const Text(
              "بدء ختمة جديدة",
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppTokens.warmBlack,
              ),
            ),
          ),
          Builder(
            builder: (ctx) {
              final completedCount = ctx
                  .watch<KhatmaCubit>()
                  .totalCompletedCount;
              if (completedCount <= 0) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 16),
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppTokens.goldBright),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  icon: FaIcon(
                    FontAwesomeIcons.trophy,
                    size: 15,
                    color: context.goldText,
                  ),
                  label: Text(
                    "عرض إحصائيات وسجل الختمات ($completedCount)",
                    style: TextStyle(
                      fontFamily: AppConsts.cairo,
                      fontWeight: FontWeight.bold,
                      color: context.goldText,
                    ),
                  ),
                  onPressed: () {
                    Navigator.push(
                      ctx,
                      MaterialPageRoute(
                        builder: (_) => const KhatmaStatsScreen(),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildKhatmaList(
    BuildContext context,
    List<KhatmaModel> khatmas,
    bool isDark,
  ) {
    return ListView.builder(
      padding: const EdgeInsets.only(left: 16, right: 16, top: 16, bottom: 80),
      itemCount: khatmas.length,
      itemBuilder: (context, index) {
        final khatma = khatmas[index];
        final progress =
            khatma.currentWirdIndex /
            (khatma.wirds.isNotEmpty ? khatma.wirds.length : 1);

        final delayedWirds = context.read<KhatmaCubit>().getDaysLate(khatma.id);
        final bool isLate = delayedWirds > 0;
        final bool isAhead = delayedWirds < 0;

        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: GoldCard(
            emphasized: isLate,
            glowColor: isLate ? AppTokens.redAccent : null,
            borderRadius: BorderRadius.circular(15),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => KhatmaDetailsScreen(khatmaId: khatma.id),
                ),
              );
            },
            child: ClipRRect(
              borderRadius: BorderRadius.circular(15),
              child: Stack(
                children: [
                  // Background Fill Progress
                  Positioned.fill(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FractionallySizedBox(
                        widthFactor: progress.clamp(0.0, 1.0),
                        child: Container(
                          color:
                              (isLate
                                      ? AppTokens.redAccent
                                      : isAhead
                                      ? AppTokens.greenBright
                                      : AppTokens.goldBright)
                                  .withValues(alpha: isDark ? 0.15 : 0.1),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                khatma.name.isNotEmpty
                                    ? khatma.name
                                    : "الختمة ${index + 1}",
                                style: TextStyle(
                                  color: context.goldText,
                                  fontSize: 18,
                                  fontFamily: AppConsts.expoArabic,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            if (isLate)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTokens.redDeep,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  "متأخر بمقدار $delayedWirds ورد",
                                  style: const TextStyle(
                                    color: AppTokens.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    fontFamily: AppConsts.cairo,
                                  ),
                                ),
                              )
                            else if (isAhead)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTokens.greenOnTime,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  "سابق بمقدار ${-delayedWirds} ورد",
                                  style: const TextStyle(
                                    color: AppTokens.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    fontFamily: AppConsts.cairo,
                                  ),
                                ),
                              )
                            else
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTokens.goldBright.withValues(
                                    alpha: 0.2,
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color:
                                        (Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? AppTokens.goldBright
                                        : AppTokens.goldOnLight),
                                  ),
                                ),
                                child: Text(
                                  "منتظم (عادي)",
                                  style: TextStyle(
                                    color: context.goldText,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    fontFamily: AppConsts.cairo,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              "عدد الأوراد المقروءة: ${khatma.currentWirdIndex} من أصل ${khatma.wirds.length}",
                              style: TextStyle(
                                fontSize: 14,
                                color:
                                    (Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? AppTokens.goldCream
                                    : AppTokens.goldOnLight),
                              ),
                            ),
                            Text(
                              "${(progress * 100).toInt()}%",
                              style: TextStyle(
                                fontFamily: AppConsts.cairo,
                                fontWeight: FontWeight.bold,
                                color: isLate
                                    ? context.redText
                                    : isAhead
                                    ? context.greenText
                                    : context.goldText,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _showDeleteDialog(BuildContext context, String khatmaId) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          "تنبيه",
          style: TextStyle(
            color: context.redText,
            fontWeight: FontWeight.bold,
            fontFamily: AppConsts.cairo,
          ),
        ),
        content: const Text(
          "هل أنت متأكد؟ سيتم حذف الختمة الحالية ولن تتمكن من استرجاعها.",
          style: TextStyle(fontFamily: AppConsts.cairo),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("إلغاء"),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTokens.redDeep,
              foregroundColor: AppTokens.white,
            ),
            onPressed: () {
              Navigator.pop(ctx);
              context.read<KhatmaCubit>().deleteKhatma(khatmaId);
            },
            child: const Text(
              "نعم، متأكد",
              style: TextStyle(color: AppTokens.white),
            ),
          ),
        ],
      ),
    );
  }
}
