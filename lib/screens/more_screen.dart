import 'dart:io';

import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter/material.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ibad_al_rahmann/core/app_colors.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';
import 'package:ibad_al_rahmann/services/background_service.dart';
import 'package:ibad_al_rahmann/screens/alarms_screen.dart'; // As Alarms
import 'package:ibad_al_rahmann/screens/settings_screen.dart';
import 'package:ibad_al_rahmann/screens/app_features_guide_screen.dart';
import 'package:ibad_al_rahmann/features/share_cards/ui/share_cards_screen.dart';
import 'package:ibad_al_rahmann/features/quran_reciters/data/models/reciter_model.dart';
import 'package:ibad_al_rahmann/features/quran_video/ui/quran_video_creator_screen.dart';
import 'package:ibad_al_rahmann/services/notification_service.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:ibad_al_rahmann/main.dart'; // To access scaffoldMessengerKey
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/widgets/app_loading_dialog.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';

class MoreScreen extends StatefulWidget {
  const MoreScreen({super.key});

  @override
  State<MoreScreen> createState() => _MoreScreenState();
}

class _MoreScreenState extends State<MoreScreen> {
  /// Bumped on every setState so pushed gathered screens (support,
  /// notification log) rendering this state's controls stay fresh.
  final ValueNotifier<int> _uiRevision = ValueNotifier<int>(0);

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _uiRevision.value++;
  }

  @override
  void initState() {
    super.initState();
    _enableNativeLogging =
        CacheHelper.prefs.getBool('enable_native_logging') ?? true;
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
        title: const Text(
          "المزيد",
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            color: Color(0xFFD0A871), // Keep Gold Title
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
        backgroundColor: Colors.transparent,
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
              MaterialPageRoute(
                builder: (_) => const AppFeaturesGuideScreen(),
              ),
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
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
          // ── الدعم (alone) ──────────────────────────────────────────
          // دليل المميزات is the first item at the top of المزيد.
          _buildSectionHeader(context, 'الدعم'),
          _buildMenuButton(
            context: context,
            title: 'الدعم والمساعدة',
            subtitle: 'الإبلاغ عن مشكلة، سجل الإشعارات والتشخيص',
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

  bool _enableNativeLogging = true;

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
        title: 'سجل الإشعارات',
        subtitle: _enableNativeLogging
            ? 'مفعّل • عرض السجل وتنظيفه'
            : 'مغلق • تفعيل التسجيل وعرضه وتنظيفه',
        icon: Icons.receipt_long_rounded,
        onTap: () => _openGathered('سجل الإشعارات', _logEntries),
      ),
      _buildMenuButton(
        context: context,
        title: 'تشخيص دقة أوقات الصلاة',
        subtitle:
            'عرض الإحداثيات وطريقة الحساب ووقت آخر تحديث للمقارنة مع التطبيقات الأخرى',
        icon: Icons.my_location_outlined,
        onTap: () => _showAccuracyDialog(context),
      ),
    ];
  }

  List<Widget> _logEntries() {
    return [
      _buildMenuButton(
        context: context,
        title: 'تفعيل سجل الإشعارات',
        subtitle: 'تسجيل أحداث الإشعارات للمساعدة في حل المشاكل',
        icon: Icons.receipt_long_rounded,
        trailing: Switch(
          value: _enableNativeLogging,
          activeThumbColor: const Color(0xFFD0A871),
          onChanged: _setNativeLogging,
        ),
        onTap: () => _setNativeLogging(!_enableNativeLogging),
      ),
      if (_enableNativeLogging)
        _buildMenuButton(
          context: context,
          title: 'عرض سجل الإشعارات',
          subtitle: 'قراءة سجل الإشعارات ونسخه',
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

  Future<void> _setNativeLogging(bool enabled) async {
    final prefs = CacheHelper.prefs;
    await prefs.setBool('enable_native_logging', enabled);
    if (enabled) {
      try {
        final dir = await getApplicationSupportDirectory();
        final file = File('${dir.path}/native_prayer_log.txt');
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
    if (mounted) setState(() => _enableNativeLogging = enabled);
  }

  Future<void> _reportIssueWithLog() async {
    final navigator = Navigator.of(context, rootNavigator: true);
    final loadingRoute = AppLoadingDialog.createRoute(
      context,
      message: 'جاري تجهيز تقرير السجل...',
    );
    navigator.push<void>(loadingRoute);

    String? nativeLog;
    Object? loadingError;
    try {
      nativeLog = await BackgroundService.getNativeLog(lines: 500);
    } catch (error) {
      loadingError = error;
    } finally {
      if (navigator.mounted && loadingRoute.isActive) {
        navigator.removeRoute(loadingRoute);
      }
    }

    if (!mounted) return;
    if (loadingError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تعذر تجهيز التقرير (${loadingError.runtimeType})'),
        ),
      );
      return;
    }

    try {
      await AppLogger.reportIssue(context, nativeLogContent: nativeLog);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر فتح المشاركة (${error.runtimeType})')),
      );
    }
  }

  Future<void> _showNativeLog() async {
    try {
      final dir = await getApplicationSupportDirectory();
      final file = File('${dir.path}/native_prayer_log.txt');
      final content = await file.exists()
          ? await file.readAsString()
          : 'لا يوجد سجل متاح حالياً.';
      if (!mounted) return;
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('سجل الإشعارات'),
          content: SingleChildScrollView(
            child: SelectableText(content, textDirection: TextDirection.ltr),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: content));
                if (!dialogContext.mounted || !mounted) return;
                Navigator.pop(dialogContext);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('تم نسخ السجل كله')),
                );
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر قراءة السجل (${error.runtimeType})')),
      );
    }
  }

  Future<void> _cleanLog() async {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('جاري تحليل السجل...')));
    final result = await AppLogger.smartClean();
    if (!mounted) return;
    final kept = result['kept'] ?? 0;
    final removed = result['removed'] ?? 0;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'تم التنظيف: حُذف $removed سطر روتيني، تبقى $kept سطر مهم',
        ),
        duration: const Duration(seconds: 4),
      ),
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
              color: const Color(0xFFD0A871),
            ),
          ),
          SizedBox(height: 5.h),
          Text(
            '• تنبيهات الصلاة على النبي مع ساعات الهدوء.\\n'
            '• استمرار تشغيل القرآن في الخلفية وتظليل الكلمات.\\n'
            '• توزيع أوراد الختمة على الصلوات تلقائياً.\\n'
            '• تحسين شاشة (حاسب نفسك) ومنطق الختمة.\\n'
            '• حذف إشعارات الصلوات الفارغة وتنظيفها.',
            style: TextStyle(fontSize: 13.sp, fontFamily: 'Cairo', height: 1.5),
          ),
        ],
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تعذر تحميل معلومات التطبيق (${error.runtimeType})'),
        ),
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = Theme.of(context).colorScheme.surface;
    final borderColor = isDark
        ? const Color(0xFFD0A871).withValues(alpha: 0.3)
        : Colors.grey.withAlpha(50);
    final textColor = Theme.of(context).colorScheme.onSurface;
    final double size = imageSize ?? 30.w;

    return Container(
      margin: EdgeInsets.only(bottom: 12.h),
      constraints: BoxConstraints(
        minHeight: subtitle == null && trailing == null ? 80.h : 96.h,
      ),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16.r),
        border: Border.all(color: borderColor),
        boxShadow: isDark
            ? []
            : [
                BoxShadow(
                  color: Colors.grey.withAlpha(20),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16.r),
          onTap: onTap,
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
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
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
      ),
    );
  }

  Future<void> _showAccuracyDialog(BuildContext context) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const gold = Color(0xFFD0A871);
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
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? Colors.black : Colors.white,
        title: Row(
          children: [
            const Icon(Icons.gps_fixed, color: gold),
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
              Container(
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.05)
                      : Colors.grey.shade50,
                  borderRadius: BorderRadius.circular(10.r),
                  border: Border.all(color: gold.withValues(alpha: 0.3)),
                ),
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
                                  color: isDark ? Colors.white : Colors.black87,
                                ),
                              ),
                              Text(
                                r[1] as String,
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 13.sp,
                                  fontWeight: FontWeight.bold,
                                  color: isDark ? Colors.white : Colors.black87,
                                ),
                              ),
                              Text(
                                (r[2] as int) == 0
                                    ? '—'
                                    : '${(r[2] as int) > 0 ? '+' : ''}${r[2]} د',
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 11.sp,
                                  color: Colors.grey,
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
                  color: Colors.grey,
                ),
                textDirection: TextDirection.rtl,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              'إغلاق',
              style: TextStyle(color: gold, fontFamily: 'Cairo'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _diagCard(bool isDark, String title, String body) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(10.w),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.05)
            : Colors.grey.shade50,
        borderRadius: BorderRadius.circular(10.r),
        border: Border.all(
          color: const Color(0xFFD0A871).withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 12.sp,
              color: const Color(0xFFD0A871),
              fontWeight: FontWeight.bold,
            ),
          ),
          SizedBox(height: 4.h),
          Text(
            body,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 12.sp,
              color: isDark ? Colors.white70 : Colors.black87,
            ),
          ),
        ],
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

/// One gathered group (support, notification log) opened from an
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
    final bgColor = isDark ? const Color(0xFF000000) : null;
    return Scaffold(
      backgroundColor: bgColor ?? Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(
          title,
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            color: const Color(0xFFD0A871),
            fontWeight: FontWeight.bold,
            fontSize: 20.sp,
          ),
        ),
        centerTitle: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Color(0xFFD0A871)),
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
      Navigator.pop(context);
      scaffoldMessengerKey.currentState?.showSnackBar(
        SnackBar(
          content: const Text(
            'تم حفظ الإعدادات بنجاح',
            style: TextStyle(fontFamily: AppConsts.expoArabic),
          ),
          backgroundColor: const Color(0xFFD0A871),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10.r),
          ),
        ),
      );
    }

    if (_isEnabled && minutes > 0 && _selectedDays.isNotEmpty) {
      NotificationService.scheduleSalawatReminders(minutes, _selectedDays);
    } else {
      NotificationService.scheduleSalawatReminders(0, []);
    }
  }

  Future<void> _pickCustomAudio() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.audio,
        allowMultiple: false,
      );
      if (result != null && result.files.single.path != null) {
        final path = result.files.single.path!;
        final name = result.files.single.name;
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
    bool isDark = Theme.of(context).brightness == Brightness.dark;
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
        Container(
          padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 4.h),
          decoration: BoxDecoration(
            color: isDark ? Colors.black : Colors.grey[100],
            borderRadius: BorderRadius.circular(12.r),
            border: Border.all(
              color: const Color(0xFFD0A871).withValues(alpha: 0.3),
            ),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value:
                  (showCustom && value == 'custom') ||
                      soundLabel.containsKey(value)
                  ? value
                  : 'saly_3ala_mo7amad',
              isExpanded: true,
              icon: const Icon(
                Icons.keyboard_arrow_down,
                color: Color(0xFFD0A871),
              ),
              dropdownColor: isDark ? Colors.black : Colors.white,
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
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Color(0xFFD0A871)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10.r),
                ),
                padding: EdgeInsets.symmetric(vertical: 8.h),
              ),
              icon: const Icon(
                Icons.file_upload_outlined,
                color: Color(0xFFD0A871),
                size: 18,
              ),
              label: Text(
                _customSoundName != null
                    ? 'تغيير الملف: $_customSoundName'
                    : 'اختيار ملف صوتي من الجهاز',
                style: TextStyle(
                  fontFamily: AppConsts.cairo,
                  fontSize: 12.sp,
                  color: const Color(0xFFD0A871),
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
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _playingSound == previewKey
                        ? Colors.red
                        : const Color(0xFFD0A871),
                    side: BorderSide(
                      color: _playingSound == previewKey
                          ? Colors.red
                          : const Color(0xFFD0A871),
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
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: const ColorScheme.light(
            primary: Color(0xFFD0A871),
            onPrimary: Colors.white,
            onSurface: Colors.black,
          ),
        ),
        child: Directionality(textDirection: TextDirection.rtl, child: child!),
      ),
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
    bool isDark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Text(
            label,
            style: const TextStyle(
              fontFamily: AppConsts.cairo,
              color: Colors.grey,
            ),
          ),
          SizedBox(height: 4.h),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
            decoration: BoxDecoration(
              color: isDark ? Colors.black : Colors.grey[200],
              borderRadius: BorderRadius.circular(10.r),
            ),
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
      backgroundColor: isDark ? Colors.black : Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20.r)),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: EdgeInsets.symmetric(vertical: 16.h),
              decoration: BoxDecoration(
                color: const Color(0xFFD0A871).withValues(alpha: 0.1),
                borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
              ),
              child: const Center(
                child: Text(
                  "تنبيهات الصلاة على النبي ﷺ",
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                    color: Color(0xFFD0A871),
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
                        const Text(
                          "تنبيهات دورية",
                          style: TextStyle(
                            fontFamily: AppConsts.expoArabic,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        Switch(
                          value: _isEnabled,
                          activeThumbColor: const Color(0xFFD0A871),
                          onChanged: (val) => setState(() => _isEnabled = val),
                        ),
                      ],
                    ),
                    if (_isEnabled) ...[
                      SizedBox(height: 16.h),
                      _buildSoundSelector(
                        title: "صوت التذكير الدوري:",
                        value: _periodicSound,
                        onChanged: (val) {
                          if (val != null) setState(() => _periodicSound = val);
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
                              (e) => FilterChip(
                                label: Text(
                                  e.value,
                                  style: TextStyle(
                                    fontFamily: AppConsts.cairo,
                                    fontSize: 12.sp,
                                    color: _selectedDays.contains(e.key)
                                        ? Colors.white
                                        : (isDark
                                              ? Colors.white70
                                              : Colors.black87),
                                  ),
                                ),
                                selected: _selectedDays.contains(e.key),
                                onSelected: (val) => setState(() {
                                  val
                                      ? _selectedDays.add(e.key)
                                      : _selectedDays.remove(e.key);
                                }),
                                selectedColor: const Color(0xFFD0A871),
                                checkmarkColor: Colors.white,
                              ),
                            )
                            .toList(),
                      ),
                      SizedBox(height: 16.h),
                      TextField(
                        controller: _controller,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: "تكرار كل (دقيقة)",
                          labelStyle: const TextStyle(
                            fontFamily: AppConsts.cairo,
                            color: Colors.grey,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12.r),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderSide: const BorderSide(
                              color: Color(0xFFD0A871),
                            ),
                            borderRadius: BorderRadius.circular(12.r),
                          ),
                        ),
                      ),
                      SizedBox(height: 16.h),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            "ساعات الهدوء (لن يتم التنبيه خلالها):",
                            style: TextStyle(
                              fontFamily: AppConsts.expoArabic,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Switch(
                            value: _quietHoursEnabled,
                            activeThumbColor: const Color(0xFFD0A871),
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
                      color: Colors.grey.withValues(alpha: 0.2),
                    ),
                    // Section 2: Lock Screen
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          "عند فتح قفل الشاشة",
                          style: TextStyle(
                            fontFamily: AppConsts.expoArabic,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        Switch(
                          value: _unlockEnabled,
                          activeThumbColor: const Color(0xFFD0A871),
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
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              "تخصيص مستوى الصوت (تعلية مؤقتة)",
                              style: TextStyle(
                                fontFamily: AppConsts.cairo,
                                fontSize: 13.sp,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Switch(
                            value: _useCustomVolume,
                            activeThumbColor: const Color(0xFFD0A871),
                            onChanged: (val) =>
                                setState(() => _useCustomVolume = val),
                          ),
                        ],
                      ),
                      if (_useCustomVolume) ...[
                        SizedBox(height: 8.h),
                        Row(
                          children: [
                            const Icon(
                              Icons.volume_mute,
                              color: Colors.grey,
                              size: 20,
                            ),
                            Expanded(
                              child: Slider(
                                value: _unlockVolume,
                                min: 0.1,
                                max: 1.0,
                                divisions: 9,
                                activeColor: const Color(0xFFD0A871),
                                inactiveColor: const Color(
                                  0xFFD0A871,
                                ).withValues(alpha: 0.2),
                                onChanged: (val) =>
                                    setState(() => _unlockVolume = val),
                              ),
                            ),
                            const Icon(
                              Icons.volume_up,
                              color: Color(0xFFD0A871),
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
                                  color: const Color(0xFFD0A871),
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
                            color: Colors.grey,
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 12.h),
              decoration: BoxDecoration(
                color: isDark ? Colors.black : Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 10,
                    offset: const Offset(0, -5),
                  ),
                ],
                borderRadius: BorderRadius.vertical(
                  bottom: Radius.circular(20.r),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text(
                        "إلغاء",
                        style: TextStyle(
                          fontFamily: AppConsts.expoArabic,
                          color: Colors.grey,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 12.w),
                  Expanded(
                    flex: 2,
                    child: MetallicButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFD0A871),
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
    );
  }
}
