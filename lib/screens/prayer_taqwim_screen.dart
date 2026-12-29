import 'dart:io';
import '../core/theme/app_tokens.dart';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:intl/intl.dart';
import 'package:screenshot/screenshot.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import '../services/prayer_service.dart';
import '../services/egyptian_hijri_calendar.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../core/constants/daily_wisdoms.dart';
import '../widgets/app_skeleton.dart';
import '../widgets/egyptian_hijri_sync_status.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';

class PrayerTaqwimScreen extends StatefulWidget {
  const PrayerTaqwimScreen({super.key});

  @override
  State<PrayerTaqwimScreen> createState() => _PrayerTaqwimScreenState();
}

class _PrayerTaqwimScreenState extends State<PrayerTaqwimScreen> {
  late PageController _pageController;
  final ScreenshotController _screenshotController = ScreenshotController();
  final DateTime _today = DateTime.now();
  final int _initialPage = 5000;
  int _currentPage = 5000;
  bool _isSaving = false;
  Color? _customBgColor;

  final List<Color> _presetColors = [
    AppTokens.black, // Default Dark
    AppTokens.white,
    AppTokens.creamLight, // Warm Paper
    AppTokens.goldContainerLight, // Soft Green
    AppTokens.goldContainerLight, // Soft Blue
    AppTokens.cream, // Soft Orange
  ];

  @override
  void initState() {
    super.initState();
    EgyptianHijriCalendar.instance.addListener(_onCalendarChanged);
    _pageController = PageController(initialPage: _initialPage);
    _loadBgColor();
  }

  void _onCalendarChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadBgColor() async {
    final prefs = CacheHelper.prefs;
    final colorVal = prefs.getInt('taqwim_bg_color');
    if (colorVal != null) {
      setState(() => _customBgColor = Color(colorVal));
    }
  }

  Future<void> _saveBgColor(Color color) async {
    final prefs = CacheHelper.prefs;
    await prefs.setInt('taqwim_bg_color', color.toARGB32());
    setState(() => _customBgColor = color);
  }

  @override
  void dispose() {
    EgyptianHijriCalendar.instance.removeListener(_onCalendarChanged);
    _pageController.dispose();
    super.dispose();
  }

  DateTime _getDateForPage(int page) {
    return _today.add(Duration(days: page - _initialPage));
  }

  void _changePage(int delta) {
    _pageController.animateToPage(
      _currentPage + delta,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  void _showTopNotification(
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

  Future<void> _showQualityPicker(Function(double) onSelected) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final gold = context.goldText;
    double selectedQuality = 3.0;

    final qualities = [
      {
        'title': 'فائقة (4K Ultra HD)',
        'subtitle': 'أعلى وضوح ونقاء فائق لجدول المواقيت',
        'value': 5.0,
        'badge': 'أفضل نقاء 🌟',
      },
      {
        'title': 'عالية (QHD)',
        'subtitle': 'دقة ممتازة وسريعة في الحفظ والمشاركة',
        'value': 3.0,
        'badge': 'سريعة ومتوازنة ⚡',
      },
      {
        'title': 'قياسية (Full HD)',
        'subtitle': 'حجم مناسب ومثالي للمشاركة السريعة',
        'value': 1.5,
        'badge': 'خفيفة وسريعة 📱',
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
                  'اختر دقة صورة جدول المواقيت',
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
                  onTap: () => setDlgState(() => selectedQuality = val),
                  margin: EdgeInsets.symmetric(vertical: 5.h),
                  padding: EdgeInsets.all(12.w),
                  borderRadius: BorderRadius.circular(16.r),
                  emphasized: isSelected,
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
                                Text(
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
                                const Spacer(),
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

  Future<void> _saveAsImage() async {
    await _showQualityPicker((quality) async {
      setState(() => _isSaving = true);
      try {
        final Uint8List? imageBytes = await _screenshotController.capture(
          pixelRatio: quality, // High resolution for sharing
        );
        if (imageBytes != null) {
          final directory = await getTemporaryDirectory();
          final imagePath =
              '${directory.path}/taqwim_${DateTime.now().millisecondsSinceEpoch}.png';
          final imageFile = File(imagePath);
          await imageFile.writeAsBytes(imageBytes);

          if (!await Gal.hasAccess(toAlbum: true)) {
            await Gal.requestAccess(toAlbum: true);
          }
          await Gal.putImage(imagePath);

          if (mounted) {
            _showTopNotification(context, 'تم حفظ النتيجة في المعرض بنجاح');
          }
        }
      } catch (e) {
        if (mounted) {
          _showTopNotification(context, 'خطأ أثناء الحفظ: $e', isError: true);
        }
      } finally {
        if (mounted) setState(() => _isSaving = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final goldColor = context.goldText;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(
          "النتيجة اليومية",
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            color: goldColor,
            fontWeight: FontWeight.bold,
            fontSize: 18.sp,
          ),
        ),
        centerTitle: true,
        backgroundColor: AppTokens.transparent,
        elevation: 0,
        iconTheme: IconThemeData(color: goldColor),
        actions: [
          IconButton(
            icon: const Icon(Icons.palette_outlined),
            onPressed: _showColorPicker,
            tooltip: 'تغيير لون الخلفية',
          ),
          if (_isSaving)
            Padding(
              padding: EdgeInsets.all(12.w),
              child: AppSkeleton(width: 24.w, height: 24.w, borderRadius: 12),
            )
          else
            IconButton(
              icon: const Icon(Icons.share_rounded),
              onPressed: _saveAsImage,
              tooltip: 'حفظ كصورة',
            ),
        ],
      ),
      body: Column(
        children: [
          const EgyptianHijriSyncStatus(),
          // Navigation Bar
          _buildNavBar(isDark, goldColor),

          Expanded(
            child: PageView.builder(
              controller: _pageController,
              onPageChanged: (page) => setState(() => _currentPage = page),
              itemBuilder: (context, page) {
                final pageContent = _TaqwimPage(
                  date: _getDateForPage(page),
                  forcedBgColor: _customBgColor,
                );
                // Only wrap the active page with Screenshot to avoid Duplicate GlobalKey error
                // when PageView pre-builds adjacent pages.
                if (page == _currentPage) {
                  return Center(
                    child: Screenshot(
                      controller: _screenshotController,
                      child: pageContent,
                    ),
                  );
                }
                return Center(child: pageContent);
              },
            ),
          ),
        ],
      ),
    );
  }

  void _showColorPicker() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
        side: BorderSide(
          color: Theme.of(context).brightness == Brightness.dark
              ? AppTokens.goldBright
              : AppTokens.goldFrame,
          width: 1.5,
        ),
      ),
      builder: (ctx) => Container(
        padding: EdgeInsets.all(20.w),
        height: 220.h,
        child: Column(
          children: [
            Text(
              "اختر لون خلفية النتيجة",
              style: TextStyle(
                fontFamily: AppConsts.expoArabic,
                fontWeight: FontWeight.bold,
                fontSize: 16.sp,
              ),
            ),
            SizedBox(height: 20.h),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ..._presetColors.map(
                    (color) => GestureDetector(
                      onTap: () {
                        _saveBgColor(color);
                        Navigator.pop(ctx);
                      },
                      child: Container(
                        width: 40.w,
                        height: 40.w,
                        margin: EdgeInsets.symmetric(horizontal: 5.w),
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _customBgColor == color
                                ? AppTokens.goldBright
                                : AppTokens.dividerGold.withValues(alpha: 0.3),
                            width: _customBgColor == color ? 3.w : 1.w,
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Custom Color Picker Button
                  GestureDetector(
                    onTap: () {
                      Navigator.pop(ctx);
                      _pickCustomColor();
                    },
                    child: Container(
                      width: 40.w,
                      height: 40.w,
                      margin: EdgeInsets.symmetric(horizontal: 5.w),
                      decoration: BoxDecoration(
                        gradient: const SweepGradient(
                          colors: [
                            AppTokens.redBright,
                            AppTokens.sharePresetYellow,
                            AppTokens.greenBright,
                            AppTokens.sharePresetBlue,
                            AppTokens.sharePresetPurple,
                            AppTokens.redBright,
                          ],
                        ),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppTokens.dividerGold.withValues(alpha: 0.3),
                          width: 1.w,
                        ),
                      ),
                      child: Icon(
                        Icons.colorize,
                        color: AppTokens.white,
                        size: 20.sp,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _pickCustomColor() {
    showDialog(
      context: context,
      builder: (ctx) => GoldAlertDialog(
        title: Text(
          'اختر لوناً مخصصاً',
          style: TextStyle(fontFamily: 'Cairo', fontSize: 18.sp),
        ),
        content: SingleChildScrollView(
          child: ColorPicker(
            pickerColor: _customBgColor ?? AppTokens.black,
            onColorChanged: (color) {
              setState(() => _customBgColor = color);
            },
            pickerAreaHeightPercent: 0.8,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              if (_customBgColor != null) _saveBgColor(_customBgColor!);
              Navigator.pop(ctx);
            },
            child: Text(
              'تم',
              style: TextStyle(
                color: (Theme.of(context).brightness == Brightness.dark
                    ? AppTokens.goldBright
                    : AppTokens.goldOnLight),
                fontWeight: FontWeight.bold,
                fontSize: 16.sp,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNavBar(bool isDark, Color goldColor) {
    return GoldCard(
      margin: EdgeInsets.symmetric(horizontal: 24.w, vertical: 8.h),
      padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 4.h),
      borderRadius: BorderRadius.circular(20.r),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: Icon(Icons.arrow_back_ios, color: goldColor, size: 20.sp),
            onPressed: () => _changePage(-1),
          ),
          Text(
            "تغيير اليوم",
            style: TextStyle(
              fontFamily: AppConsts.cairo,
              color: goldColor,
              fontSize: 14.sp,
              fontWeight: FontWeight.bold,
            ),
          ),
          IconButton(
            icon: Icon(Icons.arrow_forward_ios, color: goldColor, size: 20.sp),
            onPressed: () => _changePage(1),
          ),
        ],
      ),
    );
  }
}

class _TaqwimPage extends StatelessWidget {
  final DateTime date;
  final Color? forcedBgColor;

  const _TaqwimPage({required this.date, this.forcedBgColor});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hijri = PrayerService.getEgyptianResultHijriForDate(date);
    final hijriSource = EgyptianHijriCalendar.instance.dateSourceLabel(date);

    final dayName = DateFormat('EEEE', 'ar').format(date);
    final gregDay = date.day.toString();
    final gregMonthYear = DateFormat('MMMM yyyy', 'ar').format(date);

    final isFriday = date.weekday == DateTime.friday;

    // Use forced color if provided, otherwise theme-based default
    final cardBg =
        forcedBgColor ?? (isDark ? AppTokens.black : AppTokens.white);

    // Smart text color adjustment based on background luminance
    final bool isLightBg = cardBg.computeLuminance() > 0.18;
    final goldColor = isLightBg ? AppTokens.goldOnLight : AppTokens.goldBright;
    final textColor = isLightBg ? AppTokens.black87 : AppTokens.white;
    final subTextColor = isLightBg ? AppTokens.black54 : AppTokens.white70;

    return AspectRatio(
      aspectRatio: 1 / 1.6, // Fixed professional ratio
      child: Container(
        width: 320.w,
        margin: EdgeInsets.all(5.w),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(25.r),
          border: Border.all(
            color: goldColor.withValues(alpha: 0.5),
            width: 2.w,
          ),
          boxShadow: [
            BoxShadow(
              color: isLightBg
                  ? AppTokens.black.withAlpha(20)
                  : goldColor.withValues(alpha: 0.2),
              blurRadius: 20.r,
              spreadRadius: 2.r,
            ),
          ],
        ),
        child: Column(
          children: [
            // Elegant Header
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(vertical: 12.h),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    goldColor.withValues(alpha: 0.8),
                    AppTokens.goldOnLight,
                    goldColor.withValues(alpha: 0.8),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.vertical(top: Radius.circular(23.r)),
              ),
              child: Column(
                children: [
                  const Text(
                    "عِبَادُ الرَّحْمَٰن",
                    style: TextStyle(
                      fontFamily: AppConsts.motoNastaliq,
                      fontSize: 16,
                      color: AppTokens.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    dayName,
                    style: TextStyle(
                      fontFamily: AppConsts.expoArabic,
                      fontSize: 20.sp,
                      fontWeight: FontWeight.bold,
                      color: AppTokens.white,
                    ),
                  ),
                ],
              ),
            ),

            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: 15.w,
                    vertical: 10.h,
                  ),
                  child: Column(
                    children: [
                      // Dates Section
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          _buildDateSide(
                            hijri?.hDay.toString() ?? '—',
                            hijri?.longMonthName ?? 'التاريخ الرسمي غير متاح',
                            hijri == null ? '' : '${hijri.hYear} هـ',
                            isFriday ? AppTokens.redAccent : goldColor,
                            textColor,
                          ),
                          Container(
                            height: 40.h,
                            width: 1.w,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  AppTokens.transparent,
                                  goldColor.withValues(alpha: 0.5),
                                  AppTokens.transparent,
                                ],
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                              ),
                            ),
                          ),
                          _buildDateSide(
                            gregDay,
                            gregMonthYear,
                            "",
                            isLightBg ? AppTokens.black87 : AppTokens.white,
                            textColor,
                          ),
                        ],
                      ),
                      SizedBox(height: 3.h),
                      Text(
                        hijriSource,
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 9.sp, color: subTextColor),
                      ),

                      SizedBox(height: 5.h),
                      Divider(
                        color: goldColor,
                        thickness: 0.5.h,
                        indent: 40.w,
                        endIndent: 40.w,
                      ),
                      SizedBox(height: 5.h),

                      // Prayer Times List
                      FutureBuilder<List<ExtendedPrayer>>(
                        future: PrayerService().getExtendedPrayers(date: date),
                        builder: (context, snapshot) {
                          if (!snapshot.hasData) {
                            return Column(
                              children: List.generate(
                                6,
                                (index) => AppSkeleton.prayerRow(),
                              ),
                            );
                          }

                          final prayers = snapshot.data!
                              .where(
                                (p) =>
                                    p.id == 'fajr' ||
                                    p.id == 'sunrise' ||
                                    p.id == 'dhuhr' ||
                                    p.id == 'asr' ||
                                    p.id == 'maghrib' ||
                                    p.id == 'isha',
                              )
                              .toList();

                          return Column(
                            children: prayers
                                .map(
                                  (p) => _buildLuxuriousRow(
                                    p,
                                    isLightBg,
                                    goldColor,
                                    textColor,
                                    subTextColor,
                                  ),
                                )
                                .toList(),
                          );
                        },
                      ),

                      SizedBox(height: 10.h),

                      // Wisdom Section
                      _WisdomSection(
                        date: date,
                        isLightBg: isLightBg,
                        goldColor: goldColor,
                        textColor: textColor,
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

  Widget _buildDateSide(
    String day,
    String month,
    String year,
    Color mainColor,
    Color textColor,
  ) {
    return Expanded(
      child: Column(
        children: [
          Text(
            day,
            style: TextStyle(
              fontSize: 38.sp,
              fontWeight: FontWeight.bold,
              color: mainColor,
              height: 1.1,
              shadows: [
                Shadow(
                  color: mainColor.withValues(alpha: 0.3),
                  blurRadius: 10.r,
                ),
              ],
            ),
          ),
          Text(
            month,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: AppConsts.expoArabic,
              fontSize: 13.sp,
              fontWeight: FontWeight.bold,
              color: mainColor.withValues(alpha: 0.8),
            ),
          ),
          if (year.isNotEmpty)
            Text(
              year,
              style: TextStyle(
                fontSize: 11.sp,
                color: mainColor.withValues(alpha: 0.5),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildLuxuriousRow(
    ExtendedPrayer p,
    bool isLightBg,
    Color goldColor,
    Color textColor,
    Color subTextColor,
  ) {
    // Result cards (Yousef 2026-12-20): luxurious metallic-gold frame
    // + inner glow like every GoldCard, while keeping the user's
    // chosen result background (light or dark) readable.
    final radius = BorderRadius.circular(14.r);
    return Container(
      margin: EdgeInsets.only(bottom: 10.h),
      padding: const EdgeInsets.all(1.5),
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppTokens.goldPale,
            AppTokens.goldFrameSoft,
            AppTokens.goldDeep,
            AppTokens.goldBright,
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: goldColor.withValues(alpha: isLightBg ? 0.18 : 0.22),
            blurRadius: 10.r,
            offset: Offset(0, 3.h),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12.5.r),
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: isLightBg
                        ? const [AppTokens.white, AppTokens.cream]
                        : const [
                            AppTokens.cardInnerDarkMid,
                            AppTokens.darkSurfaceWarm,
                            AppTokens.black,
                          ],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: GoldInnerGlow(
                borderRadius: BorderRadius.circular(12.5.r),
                intensity: 1.35,
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(vertical: 10.h, horizontal: 14.w),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    p.name,
                    style: TextStyle(
                      fontFamily: AppConsts.expoArabic,
                      fontSize: 15.sp,
                      fontWeight: FontWeight.bold,
                      color: textColor,
                    ),
                  ),
                  Text(
                    PrayerService().formatTime(p.time),
                    style: TextStyle(
                      fontFamily: AppConsts.expoArabic,
                      fontSize: 15.sp,
                      fontWeight: FontWeight.bold,
                      color: isLightBg ? AppTokens.goldOnLight : goldColor,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WisdomSection extends StatelessWidget {
  final DateTime date;
  final bool isLightBg;
  final Color goldColor;
  final Color textColor;

  const _WisdomSection({
    required this.date,
    required this.isLightBg,
    required this.goldColor,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    final isFriday = date.weekday == DateTime.friday;

    String wisdom;
    if (isFriday) {
      wisdom = fridayWisdoms[date.day % fridayWisdoms.length];
    } else {
      wisdom = dailyWisdoms[date.day % dailyWisdoms.length];
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(1.5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16.r),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppTokens.goldPale,
            AppTokens.goldFrameSoft,
            AppTokens.goldDeep,
            AppTokens.goldBright,
          ],
        ),
      ),
      child: Container(
        padding: EdgeInsets.all(15.w),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14.5.r),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: isLightBg
                ? const [AppTokens.white, AppTokens.cream]
                : const [
                    AppTokens.cardInnerDarkMid,
                    AppTokens.darkSurfaceWarm,
                    AppTokens.black,
                  ],
          ),
          image: DecorationImage(
            image: const AssetImage('assets/images/mosque_bottom.webp'),
            opacity: isLightBg ? 0.03 : 0.05,
            fit: BoxFit.cover,
          ),
        ),
        child: Column(
          children: [
            Icon(Icons.format_quote_rounded, color: goldColor, size: 20.sp),
            SizedBox(height: 8.h),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                wisdom,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: AppConsts.expoArabic,
                  fontSize: 12.sp,
                  color: isLightBg
                      ? AppTokens.black87
                      : AppTokens.white.withValues(alpha: 0.9),
                  height: 1.6,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
