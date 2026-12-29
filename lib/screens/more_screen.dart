import 'package:flutter_svg/flutter_svg.dart';

import '../core/theme/app_tokens.dart';

import 'package:ibad_al_rahmann/core/widgets/metallic_switch.dart';
import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';
import 'package:ibad_al_rahmann/core/widgets/timing_save_toast.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:ibad_al_rahmann/core/app_colors.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';
import 'package:ibad_al_rahmann/screens/alarms_screen.dart'; // As Alarms
import 'package:ibad_al_rahmann/screens/settings_screen.dart';
import 'package:ibad_al_rahmann/screens/app_features_guide_screen.dart';
import 'package:ibad_al_rahmann/features/share_cards/ui/share_cards_screen.dart';
import 'package:ibad_al_rahmann/features/quran_reciters/data/models/reciter_model.dart';
import 'package:ibad_al_rahmann/features/quran_video/ui/quran_video_creator_screen.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';

import 'dart:io';

import 'package:path_provider/path_provider.dart';
// To access scaffoldMessengerKey
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/widgets/app_loading_dialog.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_dropdown_button.dart';

class MoreScreen extends StatefulWidget {
  const MoreScreen({super.key});

  @override
  State<MoreScreen> createState() => _MoreScreenState();
}

class _MoreScreenState extends State<MoreScreen> {
  /// Bumped on every setState so pushed gathered screens (support,
  /// app log) rendering this state's controls stay fresh.
  final ValueNotifier<int> _uiRevision = ValueNotifier<int>(0);

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _uiRevision.value++;
  }

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
  }

  @override
  void dispose() {
    _uiRevision.dispose();
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor, // Adaptive BG
      appBar: AppBar(
        title: Text(
          "المزيد",
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            color: context.goldText, // Keep Gold Title
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
        backgroundColor: AppTokens.transparent,
        elevation: 0,
        automaticallyImplyLeading: false,
      ),
      body: ListView(
        padding: EdgeInsets.all(16.w),
        children: [
          // دليل المميزات is the FIRST item in المزيد (Yousef 2026-12-17).
          _buildMenuButton(
            context: context,
            title: "دليل مميزات التطبيق",
            subtitle: 'استكشف جميع المميزات وطرق الوصول إليها',
            icon: Icons.explore_rounded,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AppFeaturesGuideScreen()),
            ),
          ),
          // ── أدوات ──────────────────────────────────────────────────
          _buildSectionHeader(context, 'أدوات'),
          _buildMenuButton(
            context: context,
            title: "المنبه",
            icon: Icons.alarm,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AlarmsScreen()),
            ),
          ),
          _buildMenuButton(
            context: context,
            title: "منشئ فيديو القرآن",
            icon: Icons.movie_creation_outlined,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => QuranVideoCreatorScreen(
                  initialReciter: ReciterAudioHelper.availableReciters.first,
                ),
              ),
            ),
          ),
          _buildMenuButton(
            context: context,
            title: "بطاقات المشاركة",
            icon: Icons.grid_view_rounded,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ShareCardsScreen()),
            ),
          ),
          // تنبيهات الصلاة على النبي moved here from the عبادة hub
          // (Yousef 2026-12-17); same dialog and settings behaviour.
          _buildMenuButton(
            context: context,
            title: "تنبيهات الصلاة على النبي",
            subtitle: 'تذكير دوري بالصلاة على النبي ﷺ',
            icon: Icons.notifications_active_rounded,
            onTap: () => showDialog(
              context: context,
              builder: (_) => const SalawatReminderDialog(),
            ),
          ),
          // ── الإعدادات (alone) ──────────────────────────────────────
          _buildSectionHeader(context, 'الإعدادات'),
          _buildMenuButton(
            context: context,
            title: "الإعدادات",
            icon: Icons.settings,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                settings: const RouteSettings(name: '/settings'),
                builder: (_) => const SettingsScreen(),
              ),
            ),
          ),
          // ── الدعم (alone) ──────────────────────────────────────────
          // دليل المميزات is the first item at the top of المزيد.
          _buildSectionHeader(context, 'الدعم'),
          _buildMenuButton(
            context: context,
            title: 'الدعم والمساعدة',
            subtitle: 'الإبلاغ عن مشكلة، سجل التطبيق والتشخيص',
            icon: Icons.support_agent_rounded,
            onTap: () => _openGathered('الدعم والمساعدة', _supportEntries),
          ),
          // ── عن التطبيق (alone) ─────────────────────────────────────
          _buildSectionHeader(context, 'عن التطبيق'),
          _buildMenuButton(
            context: context,
            title: 'عن التطبيق',
            icon: Icons.info_outline,
            onTap: _showAboutApp,
          ),
        ],
      ),
    );
  }

  Future<void> _openGathered(
    String title,
    List<Widget> Function() childrenBuilder,
  ) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _GatheredScreen(
          title: title,
          revision: _uiRevision,
          childrenBuilder: childrenBuilder,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  List<Widget> _supportEntries() {
    return [
      _buildMenuButton(
        context: context,
        title: 'الإبلاغ عن مشكلة ومشاركة السجل',
        subtitle: 'إرسال وصف المشكلة مع سجل التطبيق للمساعدة في التشخيص',
        icon: Icons.support_agent_rounded,
        onTap: _reportIssueWithLog,
      ),
      _buildMenuButton(
        context: context,
        title: 'سجل التطبيق',
        subtitle: 'مفعّل دائمًا • عرض السجل وتنظيفه',
        icon: Icons.receipt_long_rounded,
        onTap: () => _openGathered('سجل التطبيق', _logEntries),
      ),
      _buildMenuButton(
        context: context,
        title: 'تشخيص دقة أوقات الصلاة',
        subtitle: 'عرض الإحداثيات وطريقة الحساب ووقت آخر تحديث للمقارنة مع التطبيقات الأخرى',
        icon: Icons.my_location_outlined,
        onTap: () => _showAccuracyDialog(context),
      ),
    ];
  }

  List<Widget> _logEntries() {
    // Diagnostic logging is always on for every user by default
    // (Yousef, Dec 19 2026) — no toggle: the log must already exist
    // when a failure happens.
    return [
      _buildMenuButton(
        context: context,
        title: 'عرض سجل التطبيق',
        subtitle: 'التسجيل مفعّل دائمًا • قراءة سجل التطبيق ونسخه',
        icon: Icons.receipt_rounded,
        onTap: _showNativeLog,
      ),
      _buildMenuButton(
        context: context,
        title: 'تنظيف السجل',
        subtitle: 'الاحتفاظ بالأخطاء والتأخير وحذف السطور الروتينية',
        icon: Icons.auto_fix_high_outlined,
        onTap: _cleanLog,
      ),
    ];
  }

  Widget _buildSectionHeader(BuildContext context, String title) {
    return Padding(
      padding: EdgeInsets.only(top: 16.h, bottom: 8.h),
      child: Text(
        title,
        style: TextStyle(
          fontFamily: AppConsts.expoArabic,
          // Darkened gold in light mode for >= 4.5:1 text contrast.
          color: Theme.of(context).brightness == Brightness.dark
              ? AppColors.primaryGold
              : AppColors.goldOnLight,
          fontSize: 18.sp,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Future<void> _reportIssueWithLog() async {
    final navigator = Navigator.of(context, rootNavigator: true);
    final loadingRoute = AppLoadingDialog.createRoute(
      context,
      message: 'جاري تجهيز تقرير السجل...',
    );
    navigator.push<void>(loadingRoute);

    Object? loadingError;
    try {
      // One main log only; nothing separate to fetch.
      await AppLogger.tail(lines: 1);
    } catch (error) {
      loadingError = error;
    } finally {
      if (navigator.mounted && loadingRoute.isActive) {
        navigator.removeRoute(loadingRoute);
      }
    }

    if (!mounted) return;
    if (loadingError != null) {
      GoldToast.show(
        context,
        'تعذر تجهيز التقرير (${loadingError.runtimeType})',
        variant: GoldPopupVariant.error,
      );
      return;
    }

    try {
      await AppLogger.reportIssue(context);
    } catch (error) {
      if (!mounted) return;
      GoldToast.show(
        context,
        'تعذر فتح المشاركة (${error.runtimeType})',
        variant: GoldPopupVariant.error,
      );
    }
  }

  Future<void> _showNativeLog() async {
    try {
      final content = await AppLogger.tail(lines: 1000);
      if (!mounted) return;
      showDialog<void>(
        context: context,
        builder: (dialogContext) => GoldAlertDialog(
          title: const Text('سجل التطبيق'),
          content: SingleChildScrollView(
            child: SelectableText(content, textDirection: TextDirection.ltr),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: content));
                if (!dialogContext.mounted || !mounted) return;
                Navigator.pop(dialogContext);
                GoldToast.show(context, 'تم نسخ السجل كله');
              },
              child: const Text('نسخ السجل كله'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (!mounted) return;
      GoldToast.show(
        context,
        'تعذر قراءة السجل (${error.runtimeType})',
        variant: GoldPopupVariant.error,
      );
    }
  }

  Future<void> _cleanLog() async {
    GoldToast.show(context, 'جاري تحليل السجل...');
    final result = await AppLogger.smartClean();
    if (!mounted) return;
    final kept = result['kept'] ?? 0;
    final removed = result['removed'] ?? 0;
    GoldToast.show(
      context,
      'تم التنظيف: حُذف $removed سطر روتيني، تبقى $kept سطر مهم',
    );
  }

  Future<void> _showAboutApp() async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      if (!mounted) return;
      showAboutDialog(
        context: context,
        applicationName: 'عباد الرحمن',
        applicationVersion: '${packageInfo.version}+${packageInfo.buildNumber}',
        applicationIcon: SvgPicture.asset(
          'assets/images/logo.svg',
          width: 50.w,
          height: 50.w,
        ),
        children: [
          Text(
            'تطبيق إسلامي شامل يهدف لخدمة المسلمين في شتى بقاع الأرض.',
            style: TextStyle(fontSize: 14.sp, fontFamily: 'Cairo'),
          ),
          SizedBox(height: 10.h),
          Text(
            'التحديثات الأخيرة:',
            style: TextStyle(
              fontSize: 14.sp,
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              color: (Theme.of(context).brightness == Brightness.dark
                  ? AppTokens.goldBright
                  : AppTokens.goldOnLight),
            ),
          ),
          SizedBox(height: 5.h),
          Text(
            '• تنبيهات الصلاة على النبي مع ساعات الهدوء.\n'
            '• استمرار تشغيل القرآن في الخلفية وتظليل الكلمات.\n'
            '• توزيع أوراد الختمة على الصلوات تلقائياً.\n'
            '• تحسين شاشة (حاسب نفسك) ومنطق الختمة.\n'
            '• حذف إشعارات الصلوات الفارغة وتنظيفها.',
            style: TextStyle(fontSize: 13.sp, fontFamily: 'Cairo', height: 1.5),
          ),
        ],
      );
    } catch (error) {
      if (!mounted) return;
      GoldToast.show(
        context,
        'تعذر تحميل معلومات التطبيق (${error.runtimeType})',
        variant: GoldPopupVariant.error,
      );
    }
  }

  Widget _buildMenuButton({
    required BuildContext context,
    required String title,
    IconData? icon,
    Widget? iconWidget,
    required VoidCallback onTap,
    String? imagePath,
    double? imageSize,
    String? subtitle,
    Widget? trailing,
  }) {
    final textColor = Theme.of(context).colorScheme.onSurface;
    final double size = imageSize ?? 30.w;

    // Same GoldCard inner-glow treatment as home/settings
    // (Yousef 2026-12-20).
    return GoldCard(
      margin: EdgeInsets.only(bottom: 12.h),
      borderRadius: BorderRadius.circular(16.r),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: subtitle == null && trailing == null ? 80.h : 96.h,
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 20.w),
          child: Row(
            children: [
              if (imagePath != null)
                imagePath.endsWith('.svg')
                    ? SvgPicture.asset(
                        imagePath,
                        width: size,
                        height: size,
                        fit: BoxFit.contain,
                      )
                    : Image.asset(
                        imagePath,
                        width: size,
                        height: size,
                        fit: BoxFit.contain,
                      )
              else if (icon != null)
                Icon(
                  icon,
                  color: Theme.of(context).colorScheme.primary,
                  size: 30.w,
                )
              else if (iconWidget != null)
                iconWidget,
              SizedBox(width: 20.w),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppConsts.expoArabic,
                        color: textColor,
                        fontSize: subtitle == null ? 18.sp : 16.sp,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppConsts.cairo,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontSize: 11.sp,
                        ),
                      ),
                  ],
                ),
              ),
              if (trailing != null)
                trailing
              else
                Icon(
                  Icons.arrow_forward_ios,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  size: 20.w,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showAccuracyDialog(BuildContext context) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final gold = context.goldText;
    final ps = PrayerService();
    final prefs = CacheHelper.prefs;

    // Gather current settings
    final lat =
        prefs.getDouble('latitude') ?? prefs.getDouble('last_lat') ?? 0.0;
    final lng =
        prefs.getDouble('longitude') ?? prefs.getDouble('last_lng') ?? 0.0;
    final method = prefs.getString('calculation_method') ?? 'EGYPTIAN';
    final madhab = prefs.getString('madhab') ?? 'SHAFI';
    final lastGpsMs = prefs.getInt('last_gps_update_ms') ?? 0;
    final lastGpsDate = lastGpsMs == 0
        ? 'لم يتم بعد'
        : () {
            final dt = DateTime.fromMillisecondsSinceEpoch(lastGpsMs);
            final d =
                '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
            final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
            final m = dt.minute.toString().padLeft(2, '0');
            final s = dt.second.toString().padLeft(2, '0');
            final ampm = dt.hour >= 12 ? 'م' : 'ص';
            return '$d  الساعة  $h:$m:$s $ampm';
          }();

    final offsets = ps.adjustments;
    final times = ps.getPrayerTimes();

    String fmt(DateTime? dt) {
      if (dt == null) return '--:--';
      final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
      final m = dt.minute.toString().padLeft(2, '0');
      final s = dt.second.toString().padLeft(2, '0');
      final ampm = dt.hour >= 12 ? 'م' : 'ص';
      return '$h:$m:$s $ampm';
    }

    final rows = [
      ['الفجر', fmt(times?.fajr), offsets['Fajr'] ?? 0],
      ['الشروق', fmt(times?.sunrise), offsets['Sunrise'] ?? 0],
      ['الظهر', fmt(times?.dhuhr), offsets['Dhuhr'] ?? 0],
      ['العصر', fmt(times?.asr), offsets['Asr'] ?? 0],
      ['المغرب', fmt(times?.maghrib), offsets['Maghrib'] ?? 0],
      ['العشاء', fmt(times?.isha), offsets['Isha'] ?? 0],
    ];

    if (!context.mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => GoldAlertDialog(
        title: Row(
          children: [
            Icon(Icons.gps_fixed, color: gold),
            SizedBox(width: 8.w),
            Text(
              'دقة أوقات الصلاة',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 16.sp,
                color: gold,
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Coordinates
              _diagCard(
                isDark,
                'الإحداثيات المستخدمة',
                '${lat.toStringAsFixed(6)}° ،  ${lng.toStringAsFixed(6)}°\n'
                    'آخر تحديث GPS: $lastGpsDate',
              ),
              SizedBox(height: 8.h),
              // Method
              _diagCard(
                isDark,
                'طريقة الحساب والمذهب',
                '${_getMethodName(method.toLowerCase())}\n'
                    'المذهب: ${madhab == 'HANAFI' ? 'الحنفي' : 'الشافعي (الجمهور)'}',
              ),
              SizedBox(height: 8.h),
              // Times table
              GoldCard(
                borderRadius: BorderRadius.circular(10.r),
                padding: EdgeInsets.all(10.w),
                child: Column(
                  children: rows
                      .map<Widget>(
                        (r) => Padding(
                          padding: EdgeInsets.symmetric(vertical: 3.h),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                r[0] as String,
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 13.sp,
                                  color: isDark
                                      ? AppTokens.white
                                      : AppTokens.black87,
                                ),
                              ),
                              Text(
                                r[1] as String,
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 13.sp,
                                  fontWeight: FontWeight.bold,
                                  color: isDark
                                      ? AppTokens.white
                                      : AppTokens.black87,
                                ),
                              ),
                              Text(
                                (r[2] as int) == 0
                                    ? '—'
                                    : '${(r[2] as int) > 0 ? '+' : ''}${r[2]} د',
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 11.sp,
                                  color:
                                      (Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? AppTokens.goldCream
                                      : AppTokens.goldOnLight),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
              SizedBox(height: 8.h),
              Text(
                'ملاحظة: إذا كانت هناك فروق مع تطبيقات أخرى، تحقق من:\n'
                '• تطابق الإحداثيات\n'
                '• تطابق طريقة الحساب\n'
                '• التعديلات اليدوية (العمود الأيسر)',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 11.sp,
                  color: (Theme.of(context).brightness == Brightness.dark
                      ? AppTokens.goldCream
                      : AppTokens.goldOnLight),
                ),
                textDirection: TextDirection.rtl,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'إغلاق',
              style: TextStyle(color: gold, fontFamily: 'Cairo'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _diagCard(bool isDark, String title, String body) {
    return SizedBox(
      width: double.infinity,
      child: GoldCard(
        padding: EdgeInsets.all(10.w),
        borderRadius: BorderRadius.circular(10.r),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 12.sp,
                color: (Theme.of(context).brightness == Brightness.dark
                    ? AppTokens.goldBright
                    : AppTokens.goldOnLight),
                fontWeight: FontWeight.bold,
              ),
            ),
            SizedBox(height: 4.h),
            Text(
              body,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 12.sp,
                color: isDark ? AppTokens.white70 : AppTokens.black87,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _getMethodName(String method) {
    if (method.contains('egyptian')) return 'الهيئة المصرية العامة للمساحة';
    if (method.contains('umm_al_qura')) return 'أم القرى (مكة المكرمة)';
    if (method.contains('karachi')) return 'جامعة العلوم الإسلامية بكراتشي';
    if (method.contains('north_america')) return 'أمريكا الشمالية (ISNA)';
    if (method.contains('muslim_world_league')) return 'رابطة العالم الإسلامي';
    if (method.contains('dubai')) return 'دبي';
    if (method.contains('kuwait')) return 'الكويت';
    if (method.contains('qatar')) return 'قطر';
    return 'الهيئة المصرية العامة للمساحة';
  }
}

/// One gathered group (support, app log) opened from an
/// entry tile in المزيد, instead of every control expanded inline.
/// Renders the parent state's existing controls unchanged; [revision]
/// rebuilds it whenever the parent state changes.
class _GatheredScreen extends StatelessWidget {
  final String title;
  final ValueNotifier<int> revision;
  final List<Widget> Function() childrenBuilder;

  const _GatheredScreen({
    required this.title,
    required this.revision,
    required this.childrenBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppTokens.black : null;
    return Scaffold(
      backgroundColor: bgColor ?? Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(
          title,
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            color: (Theme.of(context).brightness == Brightness.dark
                ? AppTokens.goldBright
                : AppTokens.goldOnLight),
            fontWeight: FontWeight.bold,
            fontSize: 20.sp,
          ),
        ),
        centerTitle: true,
        backgroundColor: AppTokens.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: AppTokens.goldBright),
      ),
      body: AnimatedBuilder(
        animation: revision,
        builder: (context, _) => ListView(
          padding: EdgeInsets.all(16.w),
          children: childrenBuilder(),
        ),
      ),
    );
  }
}

class SalawatReminderDialog extends StatefulWidget {
  const SalawatReminderDialog({super.key});

  @override
  State<SalawatReminderDialog> createState() => _SalawatReminderDialogState();
}

class _SalawatReminderDialogState extends State<SalawatReminderDialog> {
  bool _isEnabled = false;
  String _unlockMode = 'none';
  bool _unlockEnabled = false; // explicit toggle for the unlock sound feature
  bool _useCustomVolume = false;
  double _unlockVolume = 1.0;
  String? _customSoundPath;
  String? _customSoundName;
  String _periodicSound = 'saly_3ala_mo7amad';

  final AudioPlayer _audioPlayer = AudioPlayer();
  String? _playingSound;

  final TextEditingController _controller = TextEditingController();
  List<int> _selectedDays = [DateTime.friday];
  TimeOfDay _quietHoursStart = const TimeOfDay(hour: 23, minute: 0);
  TimeOfDay _quietHoursEnd = const TimeOfDay(hour: 7, minute: 0);
  // Quiet-hours toggle (Rule 19): the switch lives ONLY in this dialog.
  bool _quietHoursEnabled = true;

  final Map<int, String> _daysMap = {
    DateTime.saturday: 'السبت',
    DateTime.sunday: 'الأحد',
    DateTime.monday: 'الاثنين',
    DateTime.tuesday: 'الثلاثاء',
    DateTime.wednesday: 'الأربعاء',
    DateTime.thursday: 'الخميس',
    DateTime.friday: 'الجمعة',
  };

  @override
  void initState() {
    super.initState();
    _loadSettings();
    _audioPlayer.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playingSound = null);
    });
  }

  @override
  void dispose() {
    _audioPlayer.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    final prefs = CacheHelper.prefs;
    final enabled = prefs.getBool('salawat_reminder_enabled') ?? false;
    final unlockMode = prefs.getString('salah_unlock_mode') ?? 'none';
    final useCustomVolume =
        prefs.getBool('salah_unlock_use_custom_volume') ?? false;
    final unlockVolume = prefs.getDouble('salah_unlock_volume') ?? 1.0;
    final customPath = prefs.getString('salah_unlock_custom_path');
    final customName = prefs.getString('salah_unlock_custom_name');
    final periodicSound =
        prefs.getString('salawat_periodic_sound') ?? 'saly_3ala_mo7amad';
    final minutes = prefs.getInt('salawat_reminder_minutes') ?? 60;
    final daysList =
        prefs.getStringList('salawat_reminder_days') ??
        [DateTime.friday.toString()];

    final qhStartHour = prefs.getInt('quiet_hours_start_hour') ?? 23;
    final qhStartMin = prefs.getInt('quiet_hours_start_minute') ?? 0;
    final qhEndHour = prefs.getInt('quiet_hours_end_hour') ?? 7;
    final qhEndMin = prefs.getInt('quiet_hours_end_minute') ?? 0;
    final qhEnabled = prefs.getBool('quiet_hours_enabled') ?? true;

    if (mounted) {
      setState(() {
        _isEnabled = enabled;
        _unlockMode = unlockMode;
        _unlockEnabled = unlockMode != 'none';
        _useCustomVolume = useCustomVolume;
        _unlockVolume = unlockVolume;
        _customSoundPath = customPath;
        _customSoundName = customName;
        _periodicSound = periodicSound;
        _controller.text = minutes.toString();
        _selectedDays = daysList.map((e) => int.parse(e)).toList();
        _quietHoursStart = TimeOfDay(hour: qhStartHour, minute: qhStartMin);
        _quietHoursEnd = TimeOfDay(hour: qhEndHour, minute: qhEndMin);
        _quietHoursEnabled = qhEnabled;
      });
    }
  }

  Future<void> _saveSettings() async {
    final prefs = CacheHelper.prefs;
    final minutes = int.tryParse(_controller.text) ?? 60;

    await prefs.setBool('salawat_reminder_enabled', _isEnabled);
    await prefs.setInt('salawat_reminder_minutes', minutes);
    await prefs.setString(
      'salah_unlock_mode',
      _unlockEnabled ? _unlockMode : 'none',
    );
    await prefs.setBool('salah_unlock_use_custom_volume', _useCustomVolume);
    await prefs.setDouble('salah_unlock_volume', _unlockVolume);
    if (_customSoundPath != null) {
      await prefs.setString('salah_unlock_custom_path', _customSoundPath!);
    }
    if (_customSoundName != null) {
      await prefs.setString('salah_unlock_custom_name', _customSoundName!);
    }
    await prefs.setString('salawat_periodic_sound', _periodicSound);
    await prefs.setStringList(
      'salawat_reminder_days',
      _selectedDays.map((e) => e.toString()).toList(),
    );
    await prefs.setInt('quiet_hours_start_hour', _quietHoursStart.hour);
    await prefs.setInt('quiet_hours_start_minute', _quietHoursStart.minute);
    await prefs.setInt('quiet_hours_end_hour', _quietHoursEnd.hour);
    await prefs.setInt('quiet_hours_end_minute', _quietHoursEnd.minute);
    await prefs.setBool('quiet_hours_enabled', _quietHoursEnabled);

    // Start or stop the ScreenUnlockService natively
    const platform = MethodChannel('app.ibad_al_rahmann/native_notifications');
    try {
      if (_unlockEnabled && _unlockMode != 'none') {
        await platform.invokeMethod('startScreenUnlockService', {
          'mode': _unlockMode,
          'volume': _unlockVolume,
        });
      } else {
        await platform.invokeMethod('stopScreenUnlockService');
      }
    } catch (e) {
      debugPrint('Failed to toggle ScreenUnlockService: $e');
    }

    if (mounted) {
      final rootOverlay = Overlay.of(context, rootOverlay: true);
      final reduceMotion = MediaQuery.disableAnimationsOf(context);
      final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
      Navigator.pop(context);
      // Full forced rebuild: salawat chain, quiet hours and every
      // sibling timing apply from the next occurrence, old deleted.
      TimingSaveToast.runOnOverlay(
        rootOverlay,
        () => PrayerService().saveTimingEditsNow(
          reasons: {'salawat_and_quiet_hours'},
        ),
        reduceMotion: reduceMotion,
        bottomInset: bottomInset,
      );
    }
  }

  Future<void> _pickCustomAudio() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.audio,
        allowMultiple: false,
      );
      if (result != null && result.files.single.path != null) {
        final pickedPath = result.files.single.path!;
        final name = result.files.single.name;
        // file_picker cache is deleted on next pick/cache clear:
        // copy into app documents so the custom sound survives.
        final docs = await getApplicationDocumentsDirectory();
        final dest = File('${docs.path}/custom_unlock_sound_$name');
        await File(pickedPath).copy(dest.path);
        final path = dest.path;
        setState(() {
          _customSoundPath = path;
          _customSoundName = name;
          _unlockMode = 'custom';
        });
      }
    } catch (e) {
      debugPrint("Error picking audio: $e");
    }
  }

  Future<void> _playSound(String soundName, {double volume = 1.0}) async {
    if (_playingSound == soundName) {
      await _audioPlayer.stop();
      setState(() => _playingSound = null);
    } else {
      await _audioPlayer.stop();
      setState(() => _playingSound = soundName);
      try {
        await _audioPlayer.setVolume(volume);
        if (soundName == 'custom' && _customSoundPath != null) {
          await _audioPlayer.play(DeviceFileSource(_customSoundPath!));
        } else {
          await _audioPlayer.play(AssetSource('audio/$soundName.mp3'));
        }
      } catch (e) {
        debugPrint('_playSound error: $e');
        setState(() => _playingSound = null);
      }
    }
  }

  Widget _buildSoundSelector({
    required String title,
    required String value,
    required ValueChanged<String?> onChanged,
    bool showNone = false,
    bool showBoth = false,
    bool showCustom = false,
    double previewVolume = 1.0,
  }) {
    final soundLabel = {
      'saly_3ala_mo7amad': 'صلي على محمد',
      'salah_2': 'اللهم صلي وسلم على نبينا محمد',
      'both': 'كلاهما (عشوائي)',
      'custom': _customSoundName != null
          ? 'صوت مخصص: $_customSoundName'
          : 'صوت مخصص من الهاتف',
      'none': 'إيقاف',
    };
    final previewKey = value == 'both' ? 'saly_3ala_mo7amad' : value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontFamily: AppConsts.expoArabic,
            fontWeight: FontWeight.bold,
          ),
        ),
        SizedBox(height: 8.h),
        GoldCard(
          padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 4.h),
          borderRadius: BorderRadius.circular(12.r),
          child: DropdownButtonHideUnderline(
            child: GoldDropdownButton<String>(
              alignment: AlignmentDirectional.center,
              value:
                  (showCustom && value == 'custom') ||
                      soundLabel.containsKey(value)
                  ? value
                  : 'saly_3ala_mo7amad',
              isExpanded: true,
              icon: Icon(Icons.keyboard_arrow_down, color: context.goldText),
              items: [
                if (showNone)
                  DropdownMenuItem(
                    value: 'none',
                    child: Text(
                      soundLabel['none']!,
                      style: TextStyle(
                        fontFamily: AppConsts.cairo,
                        fontSize: 13.sp,
                      ),
                    ),
                  ),
                DropdownMenuItem(
                  value: 'saly_3ala_mo7amad',
                  child: Text(
                    soundLabel['saly_3ala_mo7amad']!,
                    style: TextStyle(
                      fontFamily: AppConsts.cairo,
                      fontSize: 13.sp,
                    ),
                  ),
                ),
                DropdownMenuItem(
                  value: 'salah_2',
                  child: Text(
                    soundLabel['salah_2']!,
                    style: TextStyle(
                      fontFamily: AppConsts.cairo,
                      fontSize: 13.sp,
                    ),
                  ),
                ),
                if (showBoth)
                  DropdownMenuItem(
                    value: 'both',
                    child: Text(
                      soundLabel['both']!,
                      style: TextStyle(
                        fontFamily: AppConsts.cairo,
                        fontSize: 13.sp,
                      ),
                    ),
                  ),
                if (showCustom)
                  DropdownMenuItem(
                    value: 'custom',
                    child: Text(
                      soundLabel['custom']!,
                      style: TextStyle(
                        fontFamily: AppConsts.cairo,
                        fontSize: 13.sp,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
              ],
              onChanged: onChanged,
            ),
          ),
        ),
        if (showCustom && value == 'custom') ...[
          SizedBox(height: 8.h),
          SizedBox(
            width: double.infinity,
            child: MetallicOutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: AppTokens.goldBright),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10.r),
                ),
                padding: EdgeInsets.symmetric(vertical: 8.h),
              ),
              icon: Icon(
                Icons.file_upload_outlined,
                color: context.goldText,
                size: 18,
              ),
              label: Text(
                _customSoundName != null
                    ? 'تغيير الملف: $_customSoundName'
                    : 'اختيار ملف صوتي من الجهاز',
                style: TextStyle(
                  fontFamily: AppConsts.cairo,
                  fontSize: 12.sp,
                  color: (Theme.of(context).brightness == Brightness.dark
                      ? AppTokens.goldBright
                      : AppTokens.goldOnLight),
                ),
                overflow: TextOverflow.ellipsis,
              ),
              onPressed: _pickCustomAudio,
            ),
          ),
        ],
        if (value != 'none') ...[
          SizedBox(height: 8.h),
          Row(
            children: [
              Expanded(
                child: MetallicOutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _playingSound == previewKey
                        ? AppTokens.redBright
                        : AppTokens.goldBright,
                    side: BorderSide(
                      color: _playingSound == previewKey
                          ? AppTokens.redBright
                          : AppTokens.goldBright,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10.r),
                    ),
                    padding: EdgeInsets.symmetric(vertical: 10.h),
                  ),
                  icon: Icon(
                    _playingSound == previewKey ? Icons.stop : Icons.play_arrow,
                    size: 20,
                  ),
                  label: Text(
                    _playingSound == previewKey
                        ? 'إيقاف الصوت'
                        : (value == 'both' ? 'معاينة (الأول)' : 'معاينة الصوت'),
                    style: TextStyle(
                      fontFamily: AppConsts.cairo,
                      fontSize: 13.sp,
                    ),
                  ),
                  onPressed: () =>
                      _playSound(previewKey, volume: previewVolume),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Future<void> _pickTime(bool isStart) async {
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: isStart ? _quietHoursStart : _quietHoursEnd,
    );
    if (picked != null) {
      setState(() {
        if (isStart) {
          _quietHoursStart = picked;
        } else {
          _quietHoursEnd = picked;
        }
      });
    }
  }

  Widget _quietTimePicker(String label, TimeOfDay time, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(
              fontFamily: AppConsts.cairo,
              color: (Theme.of(context).brightness == Brightness.dark
                  ? AppTokens.goldCream
                  : AppTokens.goldOnLight),
            ),
          ),
          SizedBox(height: 4.h),
          GoldCard(
            padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
            borderRadius: BorderRadius.circular(10.r),
            child: Text(
              time.format(context),
              style: const TextStyle(
                fontFamily: AppConsts.expoArabic,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    return Dialog(
      backgroundColor: AppTokens.transparent,
      elevation: 0,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        child: GoldCard(
          borderRadius: BorderRadius.circular(20.r),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: EdgeInsets.symmetric(vertical: 16.h),
                decoration: BoxDecoration(
                  color:
                      (Theme.of(context).brightness == Brightness.dark
                              ? AppTokens.goldBright
                              : AppTokens.goldOnLight)
                          .withValues(alpha: 0.1),
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(20.r),
                  ),
                ),
                child: Center(
                  child: Text(
                    "تنبيهات الصلاة على النبي ﷺ",
                    style: TextStyle(
                      fontFamily: AppConsts.expoArabic,
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                      color: context.goldText,
                    ),
                  ),
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: EdgeInsets.all(20.w),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Section 1: Periodic Reminders
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: Text(
                              "تنبيهات دورية",
                              style: TextStyle(
                                fontFamily: AppConsts.expoArabic,
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                          ),
                          MetallicSwitch(
                            value: _isEnabled,
                            onChanged: (val) =>
                                setState(() => _isEnabled = val),
                          ),
                        ],
                      ),
                      if (_isEnabled) ...[
                        SizedBox(height: 16.h),
                        _buildSoundSelector(
                          title: "صوت التذكير الدوري:",
                          value: _periodicSound,
                          onChanged: (val) {
                            if (val != null) {
                              setState(() => _periodicSound = val);
                            }
                          },
                        ),
                        SizedBox(height: 16.h),
                        const Text(
                          "الأيام:",
                          style: TextStyle(
                            fontFamily: AppConsts.expoArabic,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        SizedBox(height: 8.h),
                        Wrap(
                          spacing: 8.w,
                          runSpacing: 8.h,
                          children: _daysMap.entries
                              .map(
                                (e) => MetallicChip(
                                  label: Text(
                                    e.value,
                                    style: TextStyle(
                                      fontFamily: AppConsts.cairo,
                                      fontSize: 12.sp,
                                    ),
                                  ),
                                  selected: _selectedDays.contains(e.key),
                                  showCheckmark: true,
                                  onSelected: (val) => setState(() {
                                    val
                                        ? _selectedDays.add(e.key)
                                        : _selectedDays.remove(e.key);
                                  }),
                                ),
                              )
                              .toList(),
                        ),
                        SizedBox(height: 16.h),
                        GoldCard(
                          borderRadius: BorderRadius.circular(12.r),
                          padding: EdgeInsets.symmetric(
                            horizontal: 12.w,
                            vertical: 6.h,
                          ),
                          child: TextField(
                            controller: _controller,
                            keyboardType: TextInputType.number,
                            style: TextStyle(
                              fontFamily: AppConsts.cairo,
                              color:
                                  Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? AppTokens.goldCream
                                  : AppTokens.warmBlack,
                            ),
                            decoration: InputDecoration(
                              contentPadding: EdgeInsets.symmetric(
                                vertical: 10.h,
                              ),
                              hintText: "تكرار كل (دقيقة)",
                              hintStyle: TextStyle(
                                fontFamily: AppConsts.cairo,
                                color:
                                    (Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? AppTokens.goldCream
                                    : AppTokens.goldOnLight),
                              ),
                              border: InputBorder.none,
                            ),
                          ),
                        ),
                        SizedBox(height: 16.h),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Expanded(
                              child: Text(
                                "ساعات الهدوء (لن يتم التنبيه خلالها):",
                                style: TextStyle(
                                  fontFamily: AppConsts.expoArabic,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            MetallicSwitch(
                              value: _quietHoursEnabled,
                              onChanged: (val) =>
                                  setState(() => _quietHoursEnabled = val),
                            ),
                          ],
                        ),
                        if (_quietHoursEnabled) ...[
                          SizedBox(height: 8.h),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              _quietTimePicker(
                                "من",
                                _quietHoursStart,
                                () => _pickTime(true),
                              ),
                              _quietTimePicker(
                                "إلى",
                                _quietHoursEnd,
                                () => _pickTime(false),
                              ),
                            ],
                          ),
                        ],
                      ],
                      Divider(
                        height: 40.h,
                        color: AppTokens.dividerGold.withValues(alpha: 0.2),
                      ),
                      // Section 2: Lock Screen
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: Text(
                              "عند فتح قفل الشاشة",
                              style: TextStyle(
                                fontFamily: AppConsts.expoArabic,
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                          ),
                          MetallicSwitch(
                            value: _unlockEnabled,
                            onChanged: (val) => setState(() {
                              _unlockEnabled = val;
                              if (val && _unlockMode == 'none') {
                                _unlockMode = 'saly_3ala_mo7amad';
                              }
                            }),
                          ),
                        ],
                      ),
                      SizedBox(height: 12.h),
                      if (_unlockEnabled) ...[
                        SizedBox(height: 4.h),
                        _buildSoundSelector(
                          title: "اختر الصوت:",
                          value: _unlockMode == 'none'
                              ? 'saly_3ala_mo7amad'
                              : _unlockMode,
                          showNone: false,
                          showBoth: true,
                          showCustom: true,
                          previewVolume: _unlockVolume,
                          onChanged: (val) {
                            if (val != null) setState(() => _unlockMode = val);
                          },
                        ),
                        SizedBox(height: 14.h),
                        // Case 28: explicit choice — raise the salawat
                        // volume temporarily to the level below, or
                        // leave the phone volume exactly as it is.
                        // (Persisted as salah_unlock_use_custom_volume.)
                        Text(
                          "مستوى صوت الصلاة على النبي عند فتح القفل:",
                          style: TextStyle(
                            fontFamily: AppConsts.cairo,
                            fontSize: 13.sp,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        SizedBox(height: 8.h),
                        Wrap(
                          spacing: 8.w,
                          children: [
                            MetallicChip(
                              label: const Text("سيبه زي ما هو"),
                              selected: !_useCustomVolume,
                              onSelected: (_) =>
                                  setState(() => _useCustomVolume = false),
                            ),
                            MetallicChip(
                              label: const Text("علّيه مؤقتًا"),
                              selected: _useCustomVolume,
                              onSelected: (_) =>
                                  setState(() => _useCustomVolume = true),
                            ),
                          ],
                        ),
                        if (_useCustomVolume) ...[
                          SizedBox(height: 8.h),
                          Row(
                            children: [
                              Icon(
                                Icons.volume_mute,
                                color:
                                    (Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? AppTokens.goldCream
                                    : AppTokens.goldOnLight),
                                size: 20,
                              ),
                              Expanded(
                                child: Slider(
                                  value: _unlockVolume,
                                  min: 0.1,
                                  max: 1.0,
                                  divisions: 9,
                                  onChanged: (val) =>
                                      setState(() => _unlockVolume = val),
                                ),
                              ),
                              Icon(
                                Icons.volume_up,
                                color: context.goldText,
                                size: 20,
                              ),
                              SizedBox(width: 6.w),
                              SizedBox(
                                width: 36.w,
                                child: Text(
                                  '${(_unlockVolume * 100).round()}%',
                                  style: TextStyle(
                                    fontFamily: AppConsts.cairo,
                                    fontSize: 12.sp,
                                    color:
                                        (Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? AppTokens.goldBright
                                        : AppTokens.goldOnLight),
                                    fontWeight: FontWeight.bold,
                                  ),
                                  textAlign: TextAlign.right,
                                ),
                              ),
                            ],
                          ),
                          Text(
                            "يتم تعلية الصوت مؤقتاً أثناء التنبيه ثم استعادة مستوى صوت النظام تلقائياً",
                            style: TextStyle(
                              fontFamily: AppConsts.cairo,
                              fontSize: 11.sp,
                              color:
                                  (Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? AppTokens.goldCream
                                  : AppTokens.goldOnLight),
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
              Container(
                key: const ValueKey('salawat-dialog-footer'),
                padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 12.h),
                decoration: BoxDecoration(
                  // Same GoldCard surface as the dialog body: no plain
                  // black/white strip reading as a separate piece.
                  gradient: GoldCardStyle.innerGradient(isDark),
                  border: Border(
                    top: BorderSide(
                      color:
                          (isDark
                                  ? MetallicGold.brightGold
                                  : MetallicGold.border)
                              .withValues(alpha: 0.55),
                    ),
                  ),
                  borderRadius: BorderRadius.vertical(
                    bottom: Radius.circular(20.r),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: MetallicOutlinedButton(
                        onPressed: () => Navigator.pop(context),
                        child: Text(
                          "إلغاء",
                          style: TextStyle(
                            fontFamily: AppConsts.expoArabic,
                            color:
                                (Theme.of(context).brightness == Brightness.dark
                                ? AppTokens.goldCream
                                : AppTokens.goldOnLight),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: 12.w),
                    Expanded(
                      flex: 2,
                      child: MetallicButton(
                        style: ElevatedButton.styleFrom(
                          foregroundColor: MetallicGold.onGold,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12.r),
                          ),
                          padding: EdgeInsets.symmetric(vertical: 12.h),
                        ),
                        onPressed: _saveSettings,
                        child: const Text(
                          "حفظ وتفعيل",
                          style: TextStyle(
                            fontFamily: AppConsts.expoArabic,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
