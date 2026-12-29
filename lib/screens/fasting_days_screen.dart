import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';

import 'package:ibad_al_rahmann/core/widgets/metallic_switch.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/models/fasting_day.dart';
import 'package:ibad_al_rahmann/services/fasting_logic.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';
import 'package:ibad_al_rahmann/services/image_generation_service.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:hijri/hijri_calendar.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';

import '../core/helpers/share_helper.dart';

import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';

const List<String> fastingIntentions = [
  'الدخول من باب الريان',
  'الإخلاص وعمل السر',
  'الثبات على طاعة قدر المستطاع',
  'تحصيل التقوى',
  'البعد عن النار',
  'صيام الإثنين والخميس سنة عن رسول الله ﷺ وتعرض فيها الأعمال',
  'صيام الأيام البيض سنة عن رسول الله ﷺ ويعدل صيام الدهر',
  'الصوم يشفع للعبد',
  'طلب العفة ووقاية من الشهوة',
  'التقرب إلى منزلة حب الله',
  'اتباع سنة النبي ﷺ للنجاة من فتن الدنيا',
  'حسن الخاتمة ودخول الجنة',
  'الفرح عند لقاء الله',
  'الصيام ستر من النار',
  'رضا الله عز وجل لخلوف فم الصائم',
  'التقرب بأفضل الأعمال إلى الله',
  'تكفير الذنوب',
  'مجاهدة النفس لنيل الهداية',
  'إدراك بركة السحور',
  'إدراك الخيرية في تعجيل الفطر',
  'تزكية النفس وترويضها على الصبر',
  'شكر نعمة الصحة بالجوارح',
  'أن نكون من السبعة الذين يظلهم الله يوم القيامة',
  'اغتنام العمر ووقت الشباب في عبادة الله',
  'نيل المغفرة والأجر العظيم',
  'الصائم يبيع نفسه لله مقابل الجنة',
  'الفوز بدعوة مستجابة',
  'اتباع سنة النبي ﷺ في مخالفة الهوى والعادة',
  'الصوم مدرسة تربوية تربط بين حسن الخلق والتقوى وضبط النفس',
];

class FastingDaysScreen extends StatefulWidget {
  const FastingDaysScreen({super.key});

  @override
  State<FastingDaysScreen> createState() => _FastingDaysScreenState();
}

class _FastingDaysScreenState extends State<FastingDaysScreen> {
  late List<FastingDay> _fastingDays;
  final Set<FastingDay> _selectedForShare = {};
  late HijriCalendar _currentHijri;
  final GlobalKey _shareBoundaryKey = GlobalKey();
  bool _isCapturing = false;
  Color _shareBgColor = AppTokens.creamLight;
  bool _isVerticalShareLayout = false;
  bool _isTableShareLayout = false;
  bool _includeIntentions = false;
  bool _isStoryMode = true;

  final List<Color> _bgColors = [
    AppTokens.creamLight, // Warm Paper
    AppTokens.black, // Night Black
    AppTokens.black, // Deep Navy
    AppTokens.darkSurfaceWarm, // Dark Emerald
    AppTokens.white, // Pure White
    AppTokens.goldContainerLight, // Soft Green
    AppTokens.goldContainerLight, // Soft Blue
    AppTokens.cream, // Soft Orange
    AppTokens.goldContainerLight, // Soft Purple
  ];

  @override
  void initState() {
    super.initState();
    _currentHijri = PrayerService().getAdjustedHijri();
    _loadFastingDays();
  }

  void _loadFastingDays() {
    _fastingDays = FastingLogic.getFastingDaysForMonth(
      _currentHijri.hMonth,
      _currentHijri.hYear,
    );
  }

  void _changeMonth(int delta) {
    setState(() {
      int nextMonth = _currentHijri.hMonth + delta;
      int nextYear = _currentHijri.hYear;
      if (nextMonth > 12) {
        nextMonth = 1;
        nextYear++;
      } else if (nextMonth < 1) {
        nextMonth = 12;
        nextYear--;
      }

      // HijriCalendar() alone leaves longMonthName (late) uninitialised,
      // so flipping to any non-current month crashed to a white screen
      // when the selector read it. Build from a real date, then pin the
      // target month through hDate(), which sets the month names.
      HijriCalendar.setLocal('ar');
      _currentHijri = HijriCalendar.fromDate(
        PrayerService.hijriToGregorianDate(nextYear, nextMonth, 1),
      )..hDate(nextYear, nextMonth, 1);

      _loadFastingDays();
      _selectedForShare.clear();
    });
  }

  Future<void> _showQualityPicker(Function(double) onSelected) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final gold = context.goldText;
    double selectedQuality = 1.0; // الافتراضي 1080p مناسب تماماً للواتساب

    final qualities = [
      {
        'title': 'قياسية (1080p Full HD)',
        'subtitle':
            'مطابقة 100% لمقاس ستوري الواتساب وتمنع البكسلة (1080×1920)',
        'value': 1.0,
        'badge': 'مثالية للواتس 📱',
      },
      {
        'title': 'عالية (QHD)',
        'subtitle': 'دقة ممتازة وسريعة في الحفظ والمشاركة (1620×2880)',
        'value': 1.5,
        'badge': 'سريعة ومتوازنة ⚡',
      },
      {
        'title': 'فائقة (4K Ultra HD)',
        'subtitle': 'أعلى نقاء ووضوح فائق للشاشات الكبيرة (2160×3840)',
        'value': 2.0,
        'badge': 'أفضل نقاء 🌟',
      },
    ];

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => GoldAlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24.r),
          ),
          titlePadding: EdgeInsets.fromLTRB(20.w, 20.h, 20.w, 10.h),
          contentPadding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 6.h),
          actionsPadding: EdgeInsets.fromLTRB(16.w, 10.h, 16.w, 16.h),
          title: Row(
            children: [
              Container(
                padding: EdgeInsets.all(8.w),
                decoration: BoxDecoration(
                  color: gold.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.photo_filter_rounded,
                  color: gold,
                  size: 22.sp,
                ),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: Text(
                  'اختر دقة حفظ الصورة',
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    fontWeight: FontWeight.bold,
                    fontSize: 16.sp,
                    color: gold,
                  ),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: qualities.map((q) {
                final double val = q['value'] as double;
                final bool isSelected = selectedQuality == val;
                return GoldCard(
                  emphasized: isSelected,
                  onTap: () => setDlgState(() => selectedQuality = val),
                  margin: EdgeInsets.symmetric(vertical: 5.h),
                  borderRadius: BorderRadius.circular(16.r),
                  padding: EdgeInsets.all(12.w),
                  child: Row(
                    children: [
                      Icon(
                        isSelected
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_off_rounded,
                        color: isSelected ? gold : AppTokens.mutedGold,
                        size: 20.sp,
                      ),
                      SizedBox(width: 10.w),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    q['title'] as String,
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13.sp,
                                      color: isSelected
                                          ? gold
                                          : (isDark
                                                ? AppTokens.white
                                                : AppTokens.black87),
                                    ),
                                  ),
                                ),
                                SizedBox(width: 6.w),
                                Container(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 6.w,
                                    vertical: 2.h,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? gold.withValues(alpha: 0.2)
                                        : AppTokens.dividerGold.withValues(
                                            alpha: 0.15,
                                          ),
                                    borderRadius: BorderRadius.circular(6.r),
                                  ),
                                  child: Text(
                                    q['badge'] as String,
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 10.sp,
                                      fontWeight: FontWeight.bold,
                                      color: isSelected
                                          ? gold
                                          : AppTokens.mutedGold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            SizedBox(height: 2.h),
                            Text(
                              q['subtitle'] as String,
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 11.sp,
                                color: isDark
                                    ? AppTokens.disabledOnDark
                                    : AppTokens.mutedOnLight,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
          actions: [
            Row(
              children: [
                Expanded(
                  child: MetallicOutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: EdgeInsets.symmetric(vertical: 12.h),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12.r),
                      ),
                      side: BorderSide(
                        color: AppTokens.dividerGold.withValues(alpha: 0.4),
                      ),
                    ),
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(
                      'إلغاء',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 13.sp,
                        color: (Theme.of(context).brightness == Brightness.dark
                            ? AppTokens.goldCream
                            : AppTokens.goldOnLight),
                      ),
                    ),
                  ),
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: MetallicButton(
                    style: ElevatedButton.styleFrom(
                      foregroundColor: MetallicGold.onGold,
                      padding: EdgeInsets.symmetric(vertical: 12.h),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12.r),
                      ),
                      elevation: 0,
                    ),
                    onPressed: () {
                      onSelected(selectedQuality);
                      Navigator.pop(ctx);
                    },
                    child: Text(
                      'متابعة',
                      style: TextStyle(
                        fontFamily: AppConsts.expoArabic,
                        fontWeight: FontWeight.bold,
                        fontSize: 13.sp,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _shareImage() async {
    if (_selectedForShare.isEmpty) {
      setState(() {
        _selectedForShare.addAll(_fastingDays);
      });
      ShareHelper.showTopNotification(
        context,
        'تم تحديد جميع أيام صيام هذا الشهر تلقائياً للمشاركة',
      );
    }

    await _showQualityPicker((quality) async {
      setState(() => _isCapturing = true);
      await Future.delayed(const Duration(milliseconds: 100));

      try {
        final bytes = await ImageGenerationService.captureAsPng(
          _shareBoundaryKey,
          pixelRatio: quality,
        );
        final path = await ImageGenerationService.saveTempAndGetPath(
          bytes,
          filename: 'fasting_reminder.png',
        );

        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(path, mimeType: 'image/png')],
            text: 'تذكير بصيام',
          ),
        );
      } catch (e) {
        if (mounted) {
          ShareHelper.showTopNotification(
            context,
            'حدث خطأ أثناء إنشاء الصورة: $e',
            isError: true,
          );
        }
      } finally {
        if (mounted) setState(() => _isCapturing = false);
      }
    });
  }

  Future<void> _saveImage() async {
    if (_selectedForShare.isEmpty) {
      setState(() {
        _selectedForShare.addAll(_fastingDays);
      });
      ShareHelper.showTopNotification(
        context,
        'تم تحديد جميع أيام صيام هذا الشهر تلقائياً للحفظ',
      );
    }

    await _showQualityPicker((quality) async {
      setState(() => _isCapturing = true);
      await Future.delayed(const Duration(milliseconds: 100));

      try {
        final bytes = await ImageGenerationService.captureAsPng(
          _shareBoundaryKey,
          pixelRatio: quality,
        );
        await ImageGenerationService.saveToGallery(bytes);

        if (mounted) {
          ShareHelper.showTopNotification(
            context,
            'تم حفظ الصورة في المعرض بنجاح ✓',
          );
        }
      } catch (e) {
        if (mounted) {
          ShareHelper.showTopNotification(
            context,
            'حدث خطأ أثناء الحفظ: $e',
            isError: true,
          );
        }
      } finally {
        if (mounted) setState(() => _isCapturing = false);
      }
    });
  }

  void _showIntentionsDialog() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final gold = context.goldText;
    // Body text paired to the GoldCard inner surface in each mode
    // (cream on the warm-black inner, deep brown on the cream inner),
    // never inherited theme text on a plain white/black box.
    final bodyColor = isDark ? MetallicGold.cream : AppTokens.darkCardWarm;

    // New gold shape (Yousef 2026-12-21): the unified popup frame —
    // metallic-gold gradient border, warm inner glow, double-ring
    // medallion — instead of the old plain white/black Dialog.
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: AppTokens.transparent,
        surfaceTintColor: AppTokens.transparent,
        elevation: 0,
        insetPadding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 24.h),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 460,
            maxHeight: MediaQuery.of(context).size.height * 0.84,
          ),
          child: GoldCard(
            emphasized: true,
            borderRadius: BorderRadius.circular(24.r),
            padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 20.h),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const GoldMedallion(icon: Icons.favorite_rounded, size: 52),
                    SizedBox(width: 12.w),
                    Expanded(
                      child: Text(
                        'نوايا صيام التطوع (29 نية)',
                        style: TextStyle(
                          fontFamily: AppConsts.expoArabic,
                          fontSize: 16.sp,
                          fontWeight: FontWeight.bold,
                          color: gold,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.close_rounded, color: gold),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                Divider(
                  height: 24,
                  thickness: 1,
                  color: gold.withValues(alpha: 0.45),
                ),
                Expanded(
                  child: ListView.separated(
                    itemCount: fastingIntentions.length,
                    separatorBuilder: (_, __) => SizedBox(height: 10.h),
                    itemBuilder: (context, index) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 28.w,
                            height: 28.w,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: gold.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(8.r),
                              border: Border.all(
                                color: gold.withValues(alpha: 0.55),
                              ),
                            ),
                            child: Text(
                              '${index + 1}',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 12.sp,
                                fontWeight: FontWeight.bold,
                                color: gold,
                              ),
                            ),
                          ),
                          SizedBox(width: 10.w),
                          Expanded(
                            child: Text(
                              fastingIntentions[index],
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 13.sp,
                                fontWeight: FontWeight.w600,
                                height: 1.4,
                                color: bodyColor,
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                SizedBox(height: 16.h),
                SizedBox(
                  width: double.infinity,
                  child: MetallicButton(
                    style: ElevatedButton.styleFrom(
                      foregroundColor: MetallicGold.onGold,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14.r),
                      ),
                      padding: EdgeInsets.symmetric(vertical: 12.h),
                    ),
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(
                      'إغلاق',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: AppConsts.expoArabic,
                        fontSize: 14.sp,
                        fontWeight: FontWeight.bold,
                        color: MetallicGold.onGold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showCustomizationSheet() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final gold = context.goldText;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark
          ? AppTokens.darkSurfaceWarm
          : AppTokens.goldContainerLight,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
        side: BorderSide(
          color: isDark ? AppTokens.goldBright : AppTokens.goldFrame,
          width: 1.5,
        ),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20.w, 16.h, 20.w, 24.h),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Drag handle
                  Center(
                    child: Container(
                      width: 40.w,
                      height: 4.h,
                      decoration: BoxDecoration(
                        color: AppTokens.dividerGold.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(2.r),
                      ),
                    ),
                  ),
                  SizedBox(height: 16.h),
                  Row(
                    children: [
                      Container(
                        padding: EdgeInsets.all(8.w),
                        decoration: BoxDecoration(
                          color: gold.withValues(alpha: 0.15),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.tune_rounded,
                          color: gold,
                          size: 22.sp,
                        ),
                      ),
                      SizedBox(width: 10.w),
                      Text(
                        'تخصيص تصميم صورة الصيام',
                        style: TextStyle(
                          fontFamily: AppConsts.expoArabic,
                          fontSize: 17.sp,
                          fontWeight: FontWeight.bold,
                          color: gold,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const Divider(height: 24),

                  // 1. Image Aspect Ratio / Mode
                  Text(
                    '📐 مقاس وشكل الصورة',
                    style: TextStyle(
                      fontFamily: AppConsts.expoArabic,
                      fontSize: 14.sp,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  SizedBox(height: 10.h),
                  Row(
                    children: [
                      Expanded(
                        child: _buildChoiceCard(
                          title: 'ستوري واتساب (9:16)',
                          subtitle: 'شاشة كاملة للقصص والحالات',
                          icon: Icons.stay_current_portrait_rounded,
                          isSelected: _isStoryMode,
                          isDark: isDark,
                          gold: gold,
                          onTap: () {
                            setState(() => _isStoryMode = true);
                            setSheetState(() {});
                          },
                        ),
                      ),
                      SizedBox(width: 10.w),
                      Expanded(
                        child: _buildChoiceCard(
                          title: 'بطاقة مربعة / بوست',
                          subtitle: 'مناسبة للمنشورات والمجموعات',
                          icon: Icons.aspect_ratio_rounded,
                          isSelected: !_isStoryMode,
                          isDark: isDark,
                          gold: gold,
                          onTap: () {
                            setState(() => _isStoryMode = false);
                            setSheetState(() {});
                          },
                        ),
                      ),
                    ],
                  ),

                  SizedBox(height: 18.h),

                  // 2. Arrangement Layout
                  Text(
                    '🔲 طريقة ترتيب بطاقات الأيام',
                    style: TextStyle(
                      fontFamily: AppConsts.expoArabic,
                      fontSize: 14.sp,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  SizedBox(height: 10.h),
                  Row(
                    children: [
                      Expanded(
                        child: _buildChoiceCard(
                          title: 'قائمة طولية',
                          subtitle: 'بطاقات متتالية رأسياً',
                          icon: Icons.view_agenda_rounded,
                          isSelected:
                              _isVerticalShareLayout && !_isTableShareLayout,
                          isDark: isDark,
                          gold: gold,
                          onTap: () {
                            setState(() {
                              _isVerticalShareLayout = true;
                              _isTableShareLayout = false;
                            });
                            setSheetState(() {});
                          },
                        ),
                      ),
                      SizedBox(width: 10.w),
                      Expanded(
                        child: _buildChoiceCard(
                          title: 'شبكة متجاورة',
                          subtitle: 'أيام متقابلة في صفين',
                          icon: Icons.grid_view_rounded,
                          isSelected:
                              !_isVerticalShareLayout && !_isTableShareLayout,
                          isDark: isDark,
                          gold: gold,
                          onTap: () {
                            setState(() {
                              _isVerticalShareLayout = false;
                              _isTableShareLayout = false;
                            });
                            setSheetState(() {});
                          },
                        ),
                      ),
                    ],
                  ),

                  SizedBox(height: 10.h),
                  _buildChoiceCard(
                    title: 'جدول الصيام الشهري',
                    subtitle: 'هجري ويوم وميلادي ونوع وخانة متابعة، والأيام البيض مميزة',
                    icon: Icons.table_chart_rounded,
                    isSelected: _isTableShareLayout,
                    isDark: isDark,
                    gold: gold,
                    onTap: () {
                      setState(() => _isTableShareLayout = true);
                      setSheetState(() {});
                    },
                  ),
                  if (_isTableShareLayout) ...[
                    SizedBox(height: 12.h),
                    Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: FastingShareDesign(
                          selectedDays:
                              (_selectedForShare.isEmpty
                                    ? _fastingDays
                                    : _selectedForShare.toList())
                                ..sort((a, b) => a.date.compareTo(b.date)),
                          hijriMonthName: _currentHijri.longMonthName,
                          primaryColor: gold,
                          backgroundColor: _shareBgColor,
                          isTableLayout: true,
                          includeIntentions: false,
                          isStoryMode: false,
                        ),
                      ),
                    ),
                  ],

                  SizedBox(height: 18.h),

                  // 3. Background Color
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '🎨 لون خلفية الصورة',
                        style: TextStyle(
                          fontFamily: AppConsts.expoArabic,
                          fontSize: 14.sp,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _pickCustomColor();
                        },
                        icon: const Icon(Icons.colorize_rounded, size: 16),
                        label: const Text(
                          'لون مخصص',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 8.h),
                  SizedBox(
                    height: 52.h,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        ..._bgColors.map((color) {
                          final isSelected = _shareBgColor == color;
                          return GestureDetector(
                            onTap: () {
                              setState(() => _shareBgColor = color);
                              setSheetState(() {});
                            },
                            child: Container(
                              width: 44.w,
                              height: 44.w,
                              margin: EdgeInsets.symmetric(horizontal: 4.w),
                              decoration: BoxDecoration(
                                color: color,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: isSelected
                                      ? gold
                                      : AppTokens.dividerGold.withValues(
                                          alpha: 0.3,
                                        ),
                                  width: isSelected ? 3.5.w : 1.w,
                                ),
                                boxShadow: isSelected
                                    ? [
                                        BoxShadow(
                                          color: gold.withValues(alpha: 0.4),
                                          blurRadius: 8,
                                          spreadRadius: 1,
                                        ),
                                      ]
                                    : null,
                              ),
                              child: isSelected
                                  ? Icon(
                                      Icons.check_rounded,
                                      size: 20.sp,
                                      color: color.computeLuminance() < 0.5
                                          ? AppTokens.white
                                          : AppTokens.black87,
                                    )
                                  : null,
                            ),
                          );
                        }),
                      ],
                    ),
                  ),

                  SizedBox(height: 18.h),

                  // 4. Intentions inclusion
                  GoldCard(
                    emphasized: _includeIntentions,
                    borderRadius: BorderRadius.circular(16.r),
                    padding: EdgeInsets.symmetric(
                      horizontal: 14.w,
                      vertical: 8.h,
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.favorite_rounded, color: gold, size: 22.sp),
                        SizedBox(width: 10.w),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'إرفاق نوايا صيام التطوع',
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 13.sp,
                                  fontWeight: FontWeight.bold,
                                  color: _includeIntentions ? gold : null,
                                ),
                              ),
                              Text(
                                'إضافة 29 نية مباركة أسفل الصورة',
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 11.sp,
                                  color: isDark
                                      ? AppTokens.disabledOnDark
                                      : AppTokens.mutedOnLight,
                                ),
                              ),
                            ],
                          ),
                        ),
                        MetallicSwitch(
                          value: _includeIntentions,
                          onChanged: (val) {
                            setState(() => _includeIntentions = val);
                            setSheetState(() {});
                          },
                        ),
                      ],
                    ),
                  ),

                  SizedBox(height: 20.h),

                  // Done button
                  SizedBox(
                    width: double.infinity,
                    child: MetallicButton(
                      style: ElevatedButton.styleFrom(
                        foregroundColor: MetallicGold.onGold,
                        padding: EdgeInsets.symmetric(vertical: 12.h),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14.r),
                        ),
                      ),
                      onPressed: () => Navigator.pop(ctx),
                      child: Text(
                        'تم الاعتماد ✓',
                        style: TextStyle(
                          fontFamily: AppConsts.expoArabic,
                          fontSize: 14.sp,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildChoiceCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required bool isSelected,
    required bool isDark,
    required Color gold,
    required VoidCallback onTap,
  }) {
    return GoldCard(
      emphasized: isSelected,
      onTap: onTap,
      borderRadius: BorderRadius.circular(14.r),
      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 10.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                icon,
                color: isSelected ? gold : AppTokens.mutedGold,
                size: 18.sp,
              ),
              SizedBox(width: 6.w),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12.sp,
                    fontWeight: FontWeight.bold,
                    color: isSelected
                        ? gold
                        : (isDark ? AppTokens.white : AppTokens.black87),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 4.h),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 10.sp,
              color: isDark ? AppTokens.mutedGold : context.mutedText,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = context.goldText;

    return Scaffold(
      backgroundColor: isDark
          ? AppTokens.black
          : Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text(
          "أيام الصيام",
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
        backgroundColor: AppTokens.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.tune_rounded, color: AppTokens.goldBright),
            tooltip: 'تخصيص التصميم والألوان',
            onPressed: _showCustomizationSheet,
          ),
        ],
      ),
      bottomNavigationBar: _buildBottomExportBar(isDark),
      body: Stack(
        children: [
          Column(
            children: [
              _buildMonthSelector(primary),
              _buildTopControlBar(isDark),
              Expanded(
                child: _fastingDays.isEmpty
                    ? const Center(
                        child: Text("لا توجد أيام صيام محددة لهذا الشهر"),
                      )
                    : ListView.builder(
                        padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 16.h),
                        itemCount: _fastingDays.length,
                        itemBuilder: (context, index) {
                          final day = _fastingDays[index];
                          final isSelected = _selectedForShare.contains(day);
                          return _buildFastingCard(day, isSelected);
                        },
                      ),
              ),
            ],
          ),

          // Hidden RepaintBoundary for high-res capture
          Positioned(
            left: -5000,
            child: RepaintBoundary(
              key: _shareBoundaryKey,
              child: FastingShareDesign(
                selectedDays: _selectedForShare.toList()
                  ..sort((a, b) => a.date.compareTo(b.date)),
                hijriMonthName: _currentHijri.longMonthName,
                primaryColor: primary,
                backgroundColor: _shareBgColor,
                isVerticalLayout: _isVerticalShareLayout,
                isTableLayout: _isTableShareLayout,
                includeIntentions: _includeIntentions,
                isStoryMode: _isStoryMode,
              ),
            ),
          ),

          if (_isCapturing)
            Container(
              color: AppTokens.black54,
              child: const Center(
                child: CircularProgressIndicator(color: AppTokens.goldBright),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTopControlBar(bool isDark) {
    // Yousef 2026-12-23: «نوايا الصيام» + its neighbour were tiny
    // (11sp + scale-down) — enlarged to 14sp/20sp icons, taller
    // tap targets; FittedBox remains only as overflow safety.
    final gold = context.goldText;
    final allSelected =
        _fastingDays.isNotEmpty &&
        _selectedForShare.length == _fastingDays.length;

    return GoldCard(
      margin: EdgeInsets.symmetric(horizontal: 16.w, vertical: 6.h),
      borderRadius: BorderRadius.circular(16.r),
      padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 10.h),
      child: Row(
        children: [
          // Select all / Deselect all
          InkWell(
            onTap: () {
              setState(() {
                if (allSelected) {
                  _selectedForShare.clear();
                } else {
                  _selectedForShare.addAll(_fastingDays);
                }
              });
            },
            borderRadius: BorderRadius.circular(8.r),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 4.h),
              child: Row(
                children: [
                  Icon(
                    allSelected
                        ? Icons.check_box_rounded
                        : (_selectedForShare.isNotEmpty
                              ? Icons.indeterminate_check_box_rounded
                              : Icons.check_box_outline_blank_rounded),
                    color: gold,
                    size: 24.sp,
                  ),
                  SizedBox(width: 6.w),
                  Text(
                    allSelected
                        ? 'إلغاء الكل'
                        : (_selectedForShare.isEmpty
                              ? 'تحديد الكل'
                              : 'تحديد (${_selectedForShare.length})'),
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 14.sp,
                      fontWeight: FontWeight.bold,
                      color: gold,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Spacer(),
          // Intentions button
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: InkWell(
                onTap: _showIntentionsDialog,
                borderRadius: BorderRadius.circular(8.r),
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 9.h),
                  decoration: BoxDecoration(
                    color: gold.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10.r),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.favorite_outline_rounded,
                        size: 20.sp,
                        color: gold,
                      ),
                      SizedBox(width: 4.w),
                      Text(
                        'نوايا الصيام',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 14.sp,
                          fontWeight: FontWeight.bold,
                          color: gold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SizedBox(width: 8.w),
          // Customization button
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: InkWell(
                onTap: _showCustomizationSheet,
                borderRadius: BorderRadius.circular(8.r),
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 9.h),
                  decoration: BoxDecoration(
                    color: gold.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10.r),
                    border: Border.all(color: gold.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.tune_rounded, size: 20.sp, color: gold),
                      SizedBox(width: 4.w),
                      Text(
                        'تخصيص التصميم 🎨',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 14.sp,
                          fontWeight: FontWeight.bold,
                          color: gold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomExportBar(bool isDark) {
    final gold = context.goldText;
    final count = _selectedForShare.length;

    return Container(
      padding: EdgeInsets.fromLTRB(16.w, 10.h, 16.w, 14.h),
      decoration: BoxDecoration(
        // Same GoldCard surface as the screen cards: no plain
        // black/white strip reading as a separate piece.
        gradient: GoldCardStyle.innerGradient(isDark),
        border: Border(
          top: BorderSide(
            color: (isDark ? AppTokens.goldBright : AppTokens.goldFrame)
                .withValues(alpha: 0.55),
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: AppTokens.goldFrame.withValues(alpha: isDark ? 0.25 : 0.18),
            blurRadius: 10,
            offset: const Offset(0, -3),
          ),
        ],
        borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            // Customize button (quick access)
            IconButton.filledTonal(
              style: IconButton.styleFrom(
                backgroundColor: gold.withValues(alpha: 0.15),
                foregroundColor: gold,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14.r),
                ),
                padding: EdgeInsets.all(12.w),
              ),
              icon: const Icon(Icons.tune_rounded),
              tooltip: 'تخصيص شكل ولون الصورة',
              onPressed: _showCustomizationSheet,
            ),
            SizedBox(width: 10.w),
            // Save to gallery button
            Expanded(
              flex: 4,
              child: MetallicOutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: gold,
                  side: BorderSide(color: gold, width: 1.5),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14.r),
                  ),
                  padding: EdgeInsets.symmetric(vertical: 12.h),
                ),
                icon: const Icon(Icons.download_rounded, size: 20),
                label: Text(
                  'حفظ بالمعرض',
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    fontSize: 13.sp,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                onPressed: _saveImage,
              ),
            ),
            SizedBox(width: 10.w),
            // Share image button
            Expanded(
              flex: 5,
              child: MetallicButton.icon(
                style: ElevatedButton.styleFrom(
                  foregroundColor: MetallicGold.onGold,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14.r),
                  ),
                  padding: EdgeInsets.symmetric(vertical: 12.h),
                ),
                icon: const Icon(Icons.share_rounded, size: 20),
                label: Text(
                  count > 0 ? 'مشاركة ($count) 📤' : 'مشاركة الصورة 📤',
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    fontSize: 13.sp,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                onPressed: _shareImage,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMonthSelector(Color primary) {
    return Container(
      padding: EdgeInsets.symmetric(vertical: 10.h, horizontal: 20.w),
      decoration: BoxDecoration(color: primary.withValues(alpha: 0.1)),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // RTL navigation logic everywhere: right = previous month,
          // left = next month. arrow_back_ios mirrors to point right
          // in RTL, arrow_forward_ios mirrors to point left.
          IconButton(
            icon: const Icon(Icons.arrow_back_ios),
            tooltip: 'الشهر السابق',
            onPressed: () => _changeMonth(-1),
          ),
          Text(
            "${_currentHijri.longMonthName} ${_currentHijri.hYear} هـ",
            style: TextStyle(
              fontFamily: AppConsts.expoArabic,
              fontSize: 18.sp,
              fontWeight: FontWeight.bold,
              color: primary,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.arrow_forward_ios),
            tooltip: 'الشهر التالي',
            onPressed: () => _changeMonth(1),
          ),
        ],
      ),
    );
  }

  Widget _buildFastingCard(FastingDay day, bool isSelected) {
    final primary = context.goldText;
    final dateFormat = DateFormat('EEEE, d MMMM yyyy', 'ar');

    // Check if the day is in the past
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final isPast = day.date.isBefore(today);

    return GoldCard(
      margin: EdgeInsets.only(bottom: 12.h),
      borderRadius: BorderRadius.circular(15.r),
      emphasized: isSelected,
      child: InkWell(
        onTap: () {
          setState(() {
            if (_selectedForShare.contains(day)) {
              _selectedForShare.remove(day);
            } else {
              _selectedForShare.add(day);
            }
          });
        },
        borderRadius: BorderRadius.circular(15.r),
        child: Opacity(
          opacity: isPast ? 0.85 : 1.0,
          child: Padding(
            padding: EdgeInsets.all(12.w),
            child: Row(
              children: [
                Container(
                  width: 50.w,
                  height: 50.w,
                  decoration: BoxDecoration(
                    color: isPast
                        ? AppTokens.dividerGold.withValues(alpha: 0.1)
                        : primary.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Text(
                      day.hijriDate.hDay.toString(),
                      style: TextStyle(
                        fontSize: 20.sp,
                        fontWeight: FontWeight.bold,
                        color: isPast ? AppTokens.mutedGold : primary,
                      ),
                    ),
                  ),
                ),
                SizedBox(width: 15.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        day.title,
                        style: TextStyle(
                          fontFamily: AppConsts.expoArabic,
                          fontSize: 16.sp,
                          fontWeight: FontWeight.bold,
                          color: isPast ? AppTokens.mutedGold : null,
                        ),
                      ),
                      Text(
                        dateFormat.format(day.date),
                        style: TextStyle(
                          fontSize: 12.sp,
                          color:
                              (Theme.of(context).brightness == Brightness.dark
                              ? AppTokens.goldCream
                              : AppTokens.goldOnLight),
                        ),
                      ),
                    ],
                  ),
                ),
                Checkbox(
                  value: isSelected,
                  onChanged: (val) {
                    setState(() {
                      if (val == true) {
                        _selectedForShare.add(day);
                      } else {
                        _selectedForShare.remove(day);
                      }
                    });
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _pickCustomColor() {
    showDialog(
      context: context,
      builder: (ctx) => GoldAlertDialog(
        title: const Text(
          'اختر لوناً مخصصاً',
          style: TextStyle(fontFamily: 'Cairo'),
        ),
        content: SingleChildScrollView(
          child: ColorPicker(
            pickerColor: _shareBgColor,
            onColorChanged: (color) {
              setState(() => _shareBgColor = color);
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              'تم',
              style: TextStyle(color: AppTokens.goldBright),
            ),
          ),
        ],
      ),
    );
  }
}

class FastingShareDesign extends StatelessWidget {
  final List<FastingDay> selectedDays;
  final String hijriMonthName;
  final Color primaryColor;
  final Color backgroundColor;
  final bool isVerticalLayout;
  final bool isTableLayout;
  final bool includeIntentions;
  final bool isStoryMode;

  const FastingShareDesign({
    super.key,
    required this.selectedDays,
    required this.hijriMonthName,
    required this.primaryColor,
    required this.backgroundColor,
    this.isVerticalLayout = false,
    this.isTableLayout = false,
    this.includeIntentions = false,
    this.isStoryMode = true,
  });

  @override
  Widget build(BuildContext context) {
    const double width = 1080;
    final isDarkBg = backgroundColor.computeLuminance() < 0.5;
    final gold = isDarkBg ? AppTokens.goldBright : AppTokens.goldOnLight;

    final textColor = isDarkBg
        ? AppTokens.white.withValues(alpha: 0.95)
        : AppTokens.darkCardWarm;
    final cardBg = isDarkBg ? AppTokens.black : AppTokens.white;
    final cardTitleColor = isDarkBg ? AppTokens.cream : AppTokens.darkCardWarm;
    final cardDateColor = isDarkBg ? AppTokens.white70 : AppTokens.black54;
    final hadithBg = gold.withValues(alpha: isDarkBg ? 0.14 : 0.08);
    final hadithTextColor = isDarkBg ? AppTokens.cream : AppTokens.goldOnLight;

    return Container(
      width: width,
      constraints: isStoryMode
          ? const BoxConstraints(minWidth: width, minHeight: 1920)
          : const BoxConstraints(minWidth: width),
      decoration: BoxDecoration(color: backgroundColor),
      child: Stack(
        children: [
          // Outer decorative border
          Positioned.fill(
            child: Container(
              margin: const EdgeInsets.all(36),
              decoration: BoxDecoration(
                border: Border.all(
                  color: gold.withValues(alpha: isDarkBg ? 0.45 : 0.35),
                  width: 3.5,
                ),
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
          // Inner decorative border
          Positioned.fill(
            child: Container(
              margin: const EdgeInsets.all(56),
              decoration: BoxDecoration(
                border: Border.all(
                  color: gold.withValues(alpha: isDarkBg ? 0.8 : 0.6),
                  width: 2,
                ),
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),

          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 80,
              // Table layout (Yousef 2026-12-21 spacing pass): the
              // header block was eating the story height and leaving
              // dead bands above/below the table, so the table image
              // gets tighter outer padding and spends the space on
              // roomier rows instead.
              vertical: isTableLayout ? 72 : (isStoryMode ? 100 : 80),
            ),
            child: Column(
              mainAxisAlignment: isStoryMode
                  ? MainAxisAlignment.spaceBetween
                  : MainAxisAlignment.start,
              mainAxisSize: isStoryMode ? MainAxisSize.max : MainAxisSize.min,
              children: [
                // Top Header Section. Nastaliq titles use height 1.55
                // (was 2.1): same font and sizes, but the three title
                // lines sit close instead of floating far apart, while
                // 1.55 still clears the script's ascenders/descenders.
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SvgPicture.asset(
                          'assets/images/logo.svg',
                          width: 85,
                          height: 85,
                        ),
                        const SizedBox(width: 20),
                        Text(
                          "عباد الرحمن",
                          style: TextStyle(
                            fontFamily: AppConsts.motoNastaliq,
                            fontSize: 54,
                            fontWeight: FontWeight.normal,
                            color: gold,
                            letterSpacing: 1.2,
                            height: 1.55,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      "تذكير بصيام",
                      style: TextStyle(
                        fontFamily: AppConsts.motoNastaliq,
                        fontSize: 42,
                        color: textColor,
                        fontWeight: FontWeight.normal,
                        height: 1.55,
                      ),
                    ),
                    Text(
                      hijriMonthName,
                      style: TextStyle(
                        fontFamily: AppConsts.motoNastaliq,
                        fontSize: 72,
                        fontWeight: FontWeight.normal,
                        color: gold,
                        height: 1.55,
                      ),
                    ),
                    SizedBox(height: isTableLayout ? 6 : 10),
                    Divider(
                      color: gold,
                      thickness: 2.5,
                      indent: 140,
                      endIndent: 140,
                    ),
                  ],
                ),

                // Middle Fasting Days Section
                Padding(
                  padding: EdgeInsets.only(
                    top: isTableLayout ? 36 : 28,
                    bottom: isTableLayout ? 34 : 28,
                  ),
                  child: isTableLayout
                      ? _buildMonthlyTable(
                          cardBg: cardBg,
                          titleColor: cardTitleColor,
                          dateColor: cardDateColor,
                          isDarkBg: isDarkBg,
                        )
                      : isVerticalLayout
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          children: selectedDays
                              .map(
                                (day) => Padding(
                                  padding: const EdgeInsets.only(bottom: 22),
                                  child: _buildDayItem(
                                    day,
                                    isFullWidth: true,
                                    cardBg: cardBg,
                                    titleColor: cardTitleColor,
                                    dateColor: cardDateColor,
                                    isDarkBg: isDarkBg,
                                  ),
                                ),
                              )
                              .toList(),
                        )
                      : Wrap(
                          spacing: 28,
                          runSpacing: 28,
                          alignment: WrapAlignment.center,
                          children: selectedDays
                              .map(
                                (day) => _buildDayItem(
                                  day,
                                  isFullWidth: false,
                                  cardBg: cardBg,
                                  titleColor: cardTitleColor,
                                  dateColor: cardDateColor,
                                  isDarkBg: isDarkBg,
                                ),
                              )
                              .toList(),
                        ),
                ),

                // Optional Intentions Section
                if (includeIntentions) ...[
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 28),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 32,
                      vertical: 28,
                    ),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(22),
                      boxShadow: [
                        BoxShadow(
                          color: isDarkBg
                              ? AppTokens.black.withValues(alpha: 0.5)
                              : gold.withValues(alpha: 0.15),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                      border: Border.all(
                        color: gold.withValues(alpha: isDarkBg ? 0.4 : 0.3),
                        width: 1.5,
                      ),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(height: 2, width: 50, color: gold),
                            const SizedBox(width: 16),
                            Padding(
                              padding: const EdgeInsets.only(top: 4, bottom: 6),
                              child: Text(
                                "نوايا صيام التطوع",
                                style: TextStyle(
                                  fontFamily: AppConsts.motoNastaliq,
                                  fontSize: 36,
                                  fontWeight: FontWeight.normal,
                                  color: isDarkBg
                                      ? gold
                                      : AppTokens.goldOnLight,
                                  height: 1.55,
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Container(height: 2, width: 50, color: gold),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Right column (items 1 to 15)
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: List.generate(15, (index) {
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${index + 1}. ',
                                          style: TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 18,
                                            fontWeight: FontWeight.bold,
                                            color: gold,
                                          ),
                                        ),
                                        Expanded(
                                          child: Text(
                                            fastingIntentions[index],
                                            style: TextStyle(
                                              fontFamily: 'Cairo',
                                              fontSize: 17,
                                              fontWeight: FontWeight.w600,
                                              color: isDarkBg
                                                  ? AppTokens.white.withValues(
                                                      alpha: 0.9,
                                                    )
                                                  : AppTokens.darkCardWarm,
                                              height: 1.3,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                              ),
                            ),
                            const SizedBox(width: 24),
                            // Left column (items 16 to 29)
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: List.generate(14, (i) {
                                  final index = i + 15;
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${index + 1}. ',
                                          style: TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 18,
                                            fontWeight: FontWeight.bold,
                                            color: gold,
                                          ),
                                        ),
                                        Expanded(
                                          child: Text(
                                            fastingIntentions[index],
                                            style: TextStyle(
                                              fontFamily: 'Cairo',
                                              fontSize: 17,
                                              fontWeight: FontWeight.w600,
                                              color: isDarkBg
                                                  ? AppTokens.white.withValues(
                                                      alpha: 0.9,
                                                    )
                                                  : AppTokens.darkCardWarm,
                                              height: 1.3,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],

                // Bottom Hadith Section
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 32,
                    vertical: 26,
                  ),
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: hadithBg,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: gold.withValues(alpha: isDarkBg ? 0.35 : 0.2),
                      width: 1.5,
                    ),
                  ),
                  child: Text(
                    "«مَنْ صَامَ يَوْمًا فِي سَبِيلِ اللَّهِ بَعَّدَ اللَّهُ وَجْهَهُ عَنْ النَّارِ سَبْعِينَ خَرِيفًا»",
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: AppConsts.amiri,
                      fontSize: 30,
                      fontWeight: FontWeight.bold,
                      color: hadithTextColor,
                      height: 1.6,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Monthly fasting table (Yousef 2026-12-21): Hijri date, weekday,
  /// Gregorian date, fasting type and an empty follow-up checkbox the
  /// recipient can tick on paper/screenshot. White days (13-15 Hijri)
  /// are highlighted with a filled metallic-gold row (no duplicate
  /// badge under an identical title — spacing pass 2026-12-21).
  Widget _buildMonthlyTable({
    required Color cardBg,
    required Color titleColor,
    required Color dateColor,
    required bool isDarkBg,
  }) {
    final gold = isDarkBg ? AppTokens.goldBright : AppTokens.goldOnLight;
    // Gregorian date on the alternating tinted row: the shared
    // black54 fell under 4.5:1 on the light tint, so the table uses
    // a deep brown there (white70 already clears it on black).
    final tableDateColor = isDarkBg ? dateColor : AppTokens.goldOnLight;
    final weekdayFormat = DateFormat('EEEE', 'ar');
    final gregorianFormat = DateFormat('d MMMM yyyy', 'ar');
    final days = [...selectedDays]..sort((a, b) => a.date.compareTo(b.date));

    Widget cell(
      String text, {
      required Color color,
      double size = 26,
      FontWeight weight = FontWeight.w700,
      double verticalPadding = 20,
    }) => Padding(
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: verticalPadding),
      child: Text(
        text,
        textAlign: TextAlign.center,
        softWrap: true,
        style: TextStyle(
          fontFamily: 'Cairo',
          fontSize: size,
          fontWeight: weight,
          color: color,
          height: 1.35,
        ),
      ),
    );

    return Container(
      width: 920,
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: gold, width: 3),
        boxShadow: [
          BoxShadow(
            color: gold.withValues(alpha: 0.30),
            blurRadius: 32,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Table(
          // Every cell vertically centred in its row — the checkbox
          // and short cells used to hug the top of taller rows.
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          columnWidths: const {
            0: FlexColumnWidth(1.35), // Hijri
            1: FlexColumnWidth(1.0), // weekday
            2: FlexColumnWidth(1.8), // Gregorian
            3: FlexColumnWidth(1.8), // type
            4: FlexColumnWidth(0.75), // follow checkbox
          },
          border: TableBorder.symmetric(
            inside: BorderSide(
              color: gold.withValues(alpha: isDarkBg ? 0.4 : 0.5),
              width: 1.3,
            ),
          ),
          children: [
            TableRow(
              // Metallic header band; the dark header text clears
              // 4.5:1 even on the darkest stop (#B38728, 5.58:1).
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerRight,
                  end: Alignment.centerLeft,
                  colors: [
                    AppTokens.goldBright,
                    AppTokens.goldFrame,
                    AppTokens.goldDeep,
                  ],
                ),
              ),
              children: [
                cell(
                  'التاريخ الهجري',
                  color: AppTokens.inkOnGold,
                  size: 24,
                  weight: FontWeight.w800,
                  verticalPadding: 18,
                ),
                cell(
                  'اليوم',
                  color: AppTokens.inkOnGold,
                  size: 24,
                  weight: FontWeight.w800,
                  verticalPadding: 18,
                ),
                cell(
                  'التاريخ الميلادي',
                  color: AppTokens.inkOnGold,
                  size: 24,
                  weight: FontWeight.w800,
                  verticalPadding: 18,
                ),
                cell(
                  'نوع الصيام',
                  color: AppTokens.inkOnGold,
                  size: 24,
                  weight: FontWeight.w800,
                  verticalPadding: 18,
                ),
                cell(
                  'تابعت؟',
                  color: AppTokens.inkOnGold,
                  size: 24,
                  weight: FontWeight.w800,
                  verticalPadding: 18,
                ),
              ],
            ),
            for (final day in days)
              () {
                final isWhiteDay =
                    day.hijriDate.hDay >= 13 && day.hijriDate.hDay <= 15;
                final rowText = isWhiteDay ? AppTokens.inkOnGold : titleColor;
                final rowDate = isWhiteDay
                    ? AppTokens.warmBlack
                    : tableDateColor;
                return TableRow(
                  decoration: BoxDecoration(
                    color: isWhiteDay
                        ? AppTokens.goldBright
                        : (days.indexOf(day).isEven
                              ? AppTokens.transparent
                              : gold.withValues(alpha: isDarkBg ? 0.10 : 0.14)),
                  ),
                  children: [
                    cell(
                      '${day.hijriDate.hDay} $hijriMonthName',
                      color: rowText,
                      weight: FontWeight.w800,
                    ),
                    cell(weekdayFormat.format(day.date), color: rowText),
                    cell(
                      gregorianFormat.format(day.date),
                      color: rowDate,
                      size: 24,
                    ),
                    // One line, same height as every other row: the
                    // filled gold row already marks the white days,
                    // so no second identical badge underneath.
                    cell(day.title, color: rowText, weight: FontWeight.w800),
                    TableCell(
                      verticalAlignment: TableCellVerticalAlignment.middle,
                      child: Center(
                        child: Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: isWhiteDay
                                ? AppTokens.creamLight
                                : AppTokens.transparent,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isWhiteDay ? AppTokens.inkOnGold : gold,
                              width: 3.5,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              }(),
          ],
        ),
      ),
    );
  }

  Widget _buildDayItem(
    FastingDay day, {
    required bool isFullWidth,
    required Color cardBg,
    required Color titleColor,
    required Color dateColor,
    required bool isDarkBg,
  }) {
    final gold = isDarkBg ? AppTokens.goldBright : AppTokens.goldOnLight;
    final dateFormat = DateFormat('EEEE, d MMMM yyyy', 'ar');

    return Container(
      width: isFullWidth ? 880 : 410,
      height: isFullWidth ? null : 250,
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: isDarkBg
                ? AppTokens.black.withValues(alpha: 0.45)
                : gold.withValues(alpha: 0.15),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
        border: Border.all(
          color: gold.withValues(alpha: isDarkBg ? 0.35 : 0.2),
          width: 1.5,
        ),
      ),
      child: isFullWidth
          ? Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2, bottom: 4),
                        child: Text(
                          day.title,
                          style: TextStyle(
                            fontFamily: AppConsts.motoNastaliq,
                            fontSize: 34,
                            fontWeight: FontWeight.normal,
                            color: titleColor,
                            height: 1.55,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        dateFormat.format(day.date),
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 20,
                          color: dateColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: gold.withValues(alpha: isDarkBg ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: gold.withValues(alpha: 0.35),
                      width: 1,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      "${day.hijriDate.hDay} $hijriMonthName",
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: AppConsts.motoNastaliq,
                        fontSize: 24,
                        color: gold,
                        fontWeight: FontWeight.normal,
                        height: 1.55,
                      ),
                    ),
                  ),
                ),
              ],
            )
          : Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: 4),
                  child: Text(
                    day.title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: AppConsts.motoNastaliq,
                      fontSize: 28,
                      fontWeight: FontWeight.normal,
                      color: titleColor,
                      height: 1.55,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: gold.withValues(alpha: isDarkBg ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: gold.withValues(alpha: 0.35),
                      width: 1,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      "${day.hijriDate.hDay} $hijriMonthName",
                      style: TextStyle(
                        fontFamily: AppConsts.motoNastaliq,
                        fontSize: 20,
                        color: gold,
                        fontWeight: FontWeight.normal,
                        height: 1.55,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  dateFormat.format(day.date),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 17,
                    color: dateColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
    );
  }
}
