import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:ibad_al_rahmann/services/backup_service.dart';
import 'package:ibad_al_rahmann/services/backup_verification.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';
import 'package:ibad_al_rahmann/core/app_colors.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';
import 'package:ibad_al_rahmann/services/prayer_notification_platform_channel.dart';
import 'package:ibad_al_rahmann/services/remote_config_service.dart';
import 'package:ibad_al_rahmann/screens/muezzin_selection_screen.dart';
import 'package:ibad_al_rahmann/screens/prayer_alarms_screen.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ibad_al_rahmann/core/theme/theme_manager/theme_cubit.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:ibad_al_rahmann/main.dart'; // To access scaffoldMessengerKey
import 'package:ibad_al_rahmann/core/helpers/azkar_font_helper.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/widgets/app_loading_dialog.dart';
import 'package:ibad_al_rahmann/screens/app_features_guide_screen.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with WidgetsBindingObserver {
  final PrayerService _prayerService = PrayerService();

  @override
  void dispose() {
    _uiRevision.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadSettings();
    }
  }

  late bool _is24Hour;
  int _hijriOffset = 0;
  int _localHijriDelta = 0;
  bool _persistentNotification = true;
  bool _autoSyncDrive = false;
  bool _isPersistentSwitchLoading = false;
  bool _flipToMute = false;
  bool _overrideSilent = false;
  bool _useCustomVolume = false;
  int _customVolume = 100;
  String _audioStream = 'alarm';
  String _hijriSystem = PrayerService.systemUmmAlQura;
  // Raddid #3: font used for the dhikr text in the azkar screens.
  String _azkarFontFamily = AppConsts.amiri;
  bool _isSyncingToDrive = false;
  String? _googleEmail;
  String? _lastSyncTime;

  /// Bumped on every setState so pushed group screens (which render
  /// this state's controls) rebuild with fresh values.
  final ValueNotifier<int> _uiRevision = ValueNotifier<int>(0);

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _uiRevision.value++;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _is24Hour = _prayerService.is24Hour;
    _hijriOffset = _prayerService.manualHijriOffset;
    _localHijriDelta = _prayerService.localHijriDelta;
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final prefs = CacheHelper.prefs;
    final email = await BackupService.getSignedInEmail();
    final syncTime = await BackupService.getLastSyncTime();
    if (context.mounted) {
      setState(() {
        _hijriSystem = PrayerService.hijriSystem;
        _persistentNotification =
            prefs.getBool('persistent_notification_enabled') ?? true;
        _autoSyncDrive = prefs.getBool('auto_sync_drive') ?? false;
        _flipToMute = prefs.getBool('flip_to_mute') ?? false;
        _overrideSilent = prefs.getBool('override_silent_mode') ?? false;
        _useCustomVolume = prefs.getBool('use_custom_notif_volume') ?? false;
        _customVolume = prefs.getInt('custom_notif_volume_level') ?? 100;
        _audioStream = prefs.getString('audio_stream_channel') ?? 'alarm';
        _azkarFontFamily = AzkarFontHelper.currentFamily();
        _googleEmail = email;
        _lastSyncTime = syncTime;
      });
    }
  }

  String _formatSyncTime(String? isoTime) {
    if (isoTime == null) return "لم يتم إجراء مزامنة بعد";
    try {
      final dt = DateTime.parse(isoTime);
      final now = DateTime.now();
      final diff = now.difference(dt);

      int h12 = dt.hour % 12;
      if (h12 == 0) h12 = 12;
      String amPm = dt.hour >= 12 ? 'م' : 'ص';
      String formattedTime =
          "$h12:${dt.minute.toString().padLeft(2, '0')} $amPm";

      if (diff.inMinutes < 1) return "الآن";
      if (diff.inHours < 1) return "منذ ${diff.inMinutes} دقيقة";
      if (diff.inDays < 1 && now.day == dt.day) {
        return "اليوم الساعة $formattedTime";
      } else if (diff.inDays < 2 && now.day != dt.day) {
        return "أمس الساعة $formattedTime";
      }
      return "منذ ${diff.inDays} يوم الساعة $formattedTime";
    } catch (e) {
      return "غير معروف";
    }
  }

  Future<void> _showHijriDialog() async {
    int tempManual = _hijriOffset;
    int tempLocal = _localHijriDelta;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const gold = Color(0xFFD0A871);

    await showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: isDark ? Colors.black : Colors.white,
              title: Text(
                "تعديل التاريخ الهجري",
                style: TextStyle(
                  color: gold,
                  fontFamily: 'Cairo',
                  fontSize: 18.sp,
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // ── Firebase offset (read-only) — مصر كمرجع ─────────────
                  Builder(
                    builder: (context) {
                      final remoteVal = RemoteConfigService.globalHijriOffset;
                      final remoteLabel = remoteVal > 0
                          ? '+$remoteVal'
                          : '$remoteVal';
                      return Container(
                        padding: EdgeInsets.symmetric(
                          vertical: 10.h,
                          horizontal: 14.w,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.05)
                              : Colors.grey.shade100,
                          borderRadius: BorderRadius.circular(10.r),
                          border: Border.all(
                            color: gold.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Row(
                          textDirection: TextDirection.rtl,
                          children: [
                            Icon(
                              Icons.public,
                              size: 16.sp,
                              color: const Color(0xFFD0A871),
                            ),
                            SizedBox(width: 8.w),
                            Expanded(
                              child: Text(
                                'التاريخ حسب مصر (من السيرفر)',
                                textDirection: TextDirection.rtl,
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 11.sp,
                                  color: isDark
                                      ? Colors.grey[400]
                                      : Colors.grey[600],
                                ),
                              ),
                            ),
                            Text(
                              remoteLabel,
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 18.sp,
                                fontWeight: FontWeight.bold,
                                color: const Color(0xFFD0A871),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),

                  SizedBox(height: 16.h),

                  // ── Manual correction (resets each month) ──────────────
                  Text(
                    "تعديل يدوي (يُصفَّر تلقائياً في بداية كل شهر)",
                    textDirection: TextDirection.rtl,
                    style: TextStyle(
                      color: isDark ? Colors.grey[400] : Colors.grey[700],
                      fontSize: 11.sp,
                      fontFamily: 'Cairo',
                    ),
                  ),
                  SizedBox(height: 8.h),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        icon: Icon(Icons.remove, color: gold, size: 24.sp),
                        onPressed: () => setDialogState(() => tempManual--),
                      ),
                      Text(
                        tempManual >= 0 ? '+$tempManual' : '$tempManual',
                        style: TextStyle(
                          color: isDark ? Colors.white : Colors.black,
                          fontSize: 20.sp,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Cairo',
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.add, color: gold, size: 24.sp),
                        onPressed: () => setDialogState(() => tempManual++),
                      ),
                    ],
                  ),

                  Divider(height: 24.h),

                  // ── Local country delta (permanent) ────────────────────
                  Text(
                    "تعديل دائم لاختلاف رؤية الهلال بحسب البلد",
                    textDirection: TextDirection.rtl,
                    style: TextStyle(
                      color: isDark ? Colors.grey[400] : Colors.grey[700],
                      fontSize: 11.sp,
                      fontFamily: 'Cairo',
                    ),
                  ),
                  SizedBox(height: 4.h),
                  Text(
                    "يبقى ثابتاً ولا يُصفَّر مع تغيّر الشهر",
                    textDirection: TextDirection.rtl,
                    style: TextStyle(
                      color: isDark ? Colors.grey[600] : Colors.grey[500],
                      fontSize: 10.sp,
                      fontFamily: 'Cairo',
                    ),
                  ),
                  SizedBox(height: 8.h),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        icon: Icon(Icons.remove, color: gold, size: 24.sp),
                        onPressed: () => setDialogState(() => tempLocal--),
                      ),
                      Text(
                        tempLocal >= 0 ? '+$tempLocal' : '$tempLocal',
                        style: TextStyle(
                          color: isDark ? Colors.white : Colors.black,
                          fontSize: 20.sp,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Cairo',
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.add, color: gold, size: 24.sp),
                        onPressed: () => setDialogState(() => tempLocal++),
                      ),
                    ],
                  ),

                  SizedBox(height: 8.h),
                  // Summary: remote + manual + local
                  Builder(
                    builder: (context) {
                      final remote = RemoteConfigService.globalHijriOffset;
                      final total = remote + tempManual + tempLocal;
                      final totalLabel = total >= 0 ? '+$total' : '$total';
                      return Container(
                        padding: EdgeInsets.symmetric(
                          vertical: 8.h,
                          horizontal: 12.w,
                        ),
                        decoration: BoxDecoration(
                          color: gold.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(8.r),
                          border: Border.all(
                            color: gold.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Text(
                          'المجموع الكلي (مصر + يدوي + البلد): $totalLabel يوم',
                          textDirection: TextDirection.rtl,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: gold,
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            fontSize: 13.sp,
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(
                  child: Text(
                    "إلغاء",
                    style: TextStyle(color: Colors.grey, fontSize: 14.sp),
                  ),
                  onPressed: () => Navigator.pop(context),
                ),
                TextButton(
                  child: Text(
                    "حفظ",
                    style: TextStyle(
                      color: gold,
                      fontWeight: FontWeight.bold,
                      fontSize: 14.sp,
                    ),
                  ),
                  onPressed: () async {
                    final navigator = Navigator.of(context);
                    await _prayerService.setHijriOffset(tempManual);
                    await _prayerService.setLocalHijriDelta(tempLocal);
                    setState(() {
                      _hijriOffset = tempManual;
                      _localHijriDelta = tempLocal;
                    });
                    if (mounted) navigator.pop();
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildHijriSystemOption({
    required String title,
    required String subtitle,
    required String value,
    required String selectedValue,
    required bool isDark,
    required Color gold,
    required VoidCallback onTap,
  }) {
    final isSelected = value == selectedValue;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12.r),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
        decoration: BoxDecoration(
          color: isSelected
              ? gold.withValues(alpha: 0.12)
              : (isDark
                    ? Colors.white.withValues(alpha: 0.04)
                    : Colors.black.withValues(alpha: 0.03)),
          borderRadius: BorderRadius.circular(12.r),
          border: Border.all(
            color: isSelected ? gold : Colors.transparent,
            width: 1.5,
          ),
        ),
        child: Row(
          children: [
            Icon(
              isSelected ? Icons.radio_button_checked : Icons.radio_button_off,
              color: isSelected
                  ? gold
                  : (isDark ? Colors.grey[500] : Colors.grey[400]),
              size: 20.sp,
            ),
            SizedBox(width: 12.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontFamily: AppConsts.cairo,
                      fontSize: 14.sp,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : Colors.black87,
                    ),
                  ),
                  SizedBox(height: 2.h),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontFamily: AppConsts.cairo,
                      fontSize: 11.sp,
                      color: isDark ? Colors.grey[400] : Colors.grey[600],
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

  Future<void> _showHijriSystemDialog() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const gold = Color(0xFFD0A871);

    await showDialog(
      context: context,
      builder: (context) {
        String selected = _hijriSystem;
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: isDark ? Colors.black : Colors.white,
              title: Text(
                "نظام التاريخ الهجري",
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: gold,
                  fontFamily: AppConsts.cairo,
                  fontSize: 18.sp,
                  fontWeight: FontWeight.bold,
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildHijriSystemOption(
                    title: "أم القرى (الافتراضي)",
                    subtitle: "حساب فلكي محلي مع إمكانية التعديل اليدوي",
                    value: PrayerService.systemUmmAlQura,
                    selectedValue: selected,
                    isDark: isDark,
                    gold: gold,
                    onTap: () => setDialogState(
                      () => selected = PrayerService.systemUmmAlQura,
                    ),
                  ),
                  SizedBox(height: 8.h),
                  _buildHijriSystemOption(
                    title: "المصري",
                    subtitle: "نظام طبقي تلقائي (دار الإفتاء وهيئة المساحة)",
                    value: PrayerService.systemEgyptian,
                    selectedValue: selected,
                    isDark: isDark,
                    gold: gold,
                    onTap: () => setDialogState(
                      () => selected = PrayerService.systemEgyptian,
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  child: Text(
                    "إلغاء",
                    style: TextStyle(
                      color: Colors.grey,
                      fontSize: 14.sp,
                      fontFamily: AppConsts.cairo,
                    ),
                  ),
                  onPressed: () => Navigator.pop(context),
                ),
                TextButton(
                  child: Text(
                    "حفظ",
                    style: TextStyle(
                      color: gold,
                      fontWeight: FontWeight.bold,
                      fontSize: 14.sp,
                      fontFamily: AppConsts.cairo,
                    ),
                  ),
                  onPressed: () async {
                    final navigator = Navigator.of(context);
                    await _prayerService.setHijriSystem(selected);
                    setState(() {
                      _hijriSystem = selected;
                    });
                    if (mounted) navigator.pop();
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF000000) : const Color(0xFFF5F5F5);

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: Text(
          "الإعدادات",
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            color: const Color(0xFFD0A871),
            fontWeight: FontWeight.bold,
            fontSize: 22.sp,
          ),
        ),
        centerTitle: true,
        backgroundColor: bgColor,
        elevation: 0,
        iconTheme: const IconThemeData(color: Color(0xFFD0A871)),
      ),
      body: ListView(
        padding: EdgeInsets.all(16.w),
        children: [
          _buildEntryTile(
            "عام والتاريخ الهجري",
            _hijriSystem == PrayerService.systemEgyptian
                ? "النظام المصري (طبقي تلقائي)"
                : "أم القرى (حساب فلكي محلي)",
            Icons.calendar_month_rounded,
            onTap: () => _openGroup("عام والتاريخ الهجري", _generalSettings),
          ),
          _buildEntryTile(
            "المظهر والخطوط",
            "الوضع الليلي ${isDark ? 'مفعّل' : 'غير مفعّل'} • خط الأذكار: ${AzkarFontHelper.labelFor(_azkarFontFamily)}",
            FontAwesomeIcons.moon.data,
            onTap: () => _openGroup("المظهر والخطوط", _appearanceSettings),
          ),
          _buildEntryTile(
            "طريقة الحساب والمذهب",
            "${_getMethodName(_prayerService.method.toString())} • ${_prayerService.madhab.toString().contains('hanafi') ? 'الحنفي' : 'الشافعي (الجمهور)'}",
            FontAwesomeIcons.calculator.data,
            onTap: () => _openGroup("طريقة الحساب والمذهب", _accountSettings),
          ),
          _buildEntryTile(
            "التنبيهات والأذان",
            "الإشعار الثابت ${_persistentNotification ? 'مفعّل' : 'مغلق'} • صوت الأذان ومواقيت الإقامة",
            FontAwesomeIcons.bell.data,
            onTap: () => _openGroup("التنبيهات والأذان", _notificationSettings),
          ),
          _buildEntryTile(
            "إعدادات متقدمة للتنبيهات",
            "تخطي الوضع الصامت ${_overrideSilent ? 'مفعّل' : 'مغلق'} • مستوى الصوت وقناة التشغيل",
            Icons.tune_rounded,
            onTap: () => _openGroup(
              "إعدادات متقدمة للتنبيهات",
              _advancedNotificationSettings,
            ),
          ),
          _buildEntryTile(
            "النسخ الاحتياطي والمزامنة",
            _googleEmail != null
                ? "مرتبط بـ: $_googleEmail\nآخر مزامنة: ${_formatSyncTime(_lastSyncTime)}"
                : "غير مرتبط بحساب • تصدير واستيراد ومزامنة جوجل درايف",
            FontAwesomeIcons.googleDrive.data,
            onTap: () =>
                _openGroup("النسخ الاحتياطي والمزامنة", _backupSettings),
          ),
          _buildListTile(
            "تواصل معنا",
            "أرسل لنا ملاحظاتك أو استفساراتك",
            Icons.mail_outline,
            onTap: () => _showContactSheet(),
          ),
        ],
      ),
    );
  }

  List<Widget> _generalSettings() {
    return [
      // 1. General
      _buildListTile(
        "دليل مميزات التطبيق",
        "استكشف جميع المميزات وطرق الوصول إليها وشرح كل ميزة",
        Icons.explore_rounded,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const AppFeaturesGuideScreen()),
        ),
      ),
      _buildListTile(
        "نظام التاريخ الهجري",
        _hijriSystem == PrayerService.systemEgyptian
            ? "المصري (نظام طبقي تلقائي)"
            : "أم القرى (حساب فلكي محلي مع تعديل يدوي)",
        FontAwesomeIcons.calendarDay.data,
        onTap: _showHijriSystemDialog,
      ),
      _buildListTile(
        "تحديث وضبط التاريخ الهجري",
        _hijriSystem == PrayerService.systemEgyptian
            ? "مزامنة مصرية، إعادة المحاولة، أو تحديد 30/غرة الشهر يدويًا"
            : "عرض تاريخ أم القرى وضبطه يدويًا",
        FontAwesomeIcons.calendarDays.data,
        onTap: () => Navigator.pushNamed(context, '/hijri_confirmation'),
      ),
    ];
  }

  List<Widget> _appearanceSettings() {
    return [
      // 2. Appearance
      BlocBuilder<ThemeCubit, ThemeState>(
        builder: (context, state) {
          // Fix: Check the actual brightness of the theme currently applied.
          // This covers ThemeMode.system when it resolves to dark.
          final isDarkMode = Theme.of(context).brightness == Brightness.dark;
          return _buildListTile(
            "الوضع الليلي",
            "تفعيل الوضع الداكن للتطبيق",
            FontAwesomeIcons.moon.data,
            trailing: Switch(
              value: isDarkMode,
              activeThumbColor: const Color(0xFFD0A871),
              onChanged: (val) {
                // Fix: Explicitly set the mode based on the new switch value.
                context.read<ThemeCubit>().forceThemeMode(
                  val ? ThemeMode.dark : ThemeMode.light,
                );
              },
            ),
          );
        },
      ),
      // Raddid #3: font used for the dhikr text in the azkar screens.
      _buildListTile(
        "خط الأذكار",
        AzkarFontHelper.labelFor(_azkarFontFamily),
        FontAwesomeIcons.font.data,
        onTap: _showAzkarFontDialog,
      ),
    ];
  }

  List<Widget> _accountSettings() {
    return [
      // 3. Account / Location
      _buildListTile(
        "طريقة الحساب",
        _getMethodName(_prayerService.method.toString()),
        FontAwesomeIcons.calculator.data,
        onTap: _showMethodDialog, // Implement helper for method selection
      ),
      _buildListTile(
        "المذهب الفقهي",
        _prayerService.madhab.toString().contains('hanafi')
            ? "الحنفي"
            : "الشافعي (الجمهور)",
        FontAwesomeIcons.personPraying.data,
        onTap: _showMadhabDialog,
      ),
    ];
  }

  List<Widget> _notificationSettings() {
    return [
      // 4. Notifications & Adjustments
      _buildListTile(
        "إمالة الهاتف للصمت",
        "إيقاف صوت الأذان أو التنبيه عند قلب الهاتف",
        Icons.phonelink_ring_rounded,
        trailing: Switch(
          value: _flipToMute,
          activeThumbColor: const Color(0xFFD0A871),
          onChanged: (val) async {
            final prefs = CacheHelper.prefs;
            await prefs.setBool('flip_to_mute', val);
            setState(() => _flipToMute = val);
          },
        ),
      ),
      _buildListTile(
        "الإشعار الثابت",
        "عرض أوقات الصلاة دائمًا في شريط الإشعارات",
        FontAwesomeIcons.mobileScreen.data,
        trailing: _isPersistentSwitchLoading
            ? const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Color(0xFFD0A871),
                ),
              )
            : Switch(
                value: _persistentNotification,
                activeThumbColor: const Color(0xFFD0A871),
                onChanged: (val) async {
                  if (_isPersistentSwitchLoading) return;
                  setState(() => _isPersistentSwitchLoading = true);
                  try {
                    await PrayerNotificationServiceHelper.setEnabled(
                      val,
                    ).timeout(const Duration(seconds: 12));
                  } catch (e) {
                    debugPrint('Persistent notification toggle failed: $e');
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'تعذر تحديث الإشعار الثابت، حاول مرة أخرى',
                          ),
                        ),
                      );
                    }
                  } finally {
                    if (mounted) {
                      setState(() {
                        _persistentNotification =
                            CacheHelper.prefs.getBool(
                              'persistent_notification_enabled',
                            ) ??
                            true;
                        _isPersistentSwitchLoading = false;
                      });
                    }
                  }
                },
              ),
      ),
      _buildListTile(
        "صوت الأذان",
        "اختر المؤذن المفضل لديك",
        FontAwesomeIcons.towerBroadcast.data,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const MuezzinSelectionScreen()),
        ),
      ),
      _buildListTile(
        "إشعارات الصلوات والأذان",
        "ضبط أصوات الأذان، الإقامة وتعديل المواقيت",
        FontAwesomeIcons.bell.data,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const PrayerAlarmsScreen()),
        ),
      ),
    ];
  }

  List<Widget> _advancedNotificationSettings() {
    return [
      // Advanced Notifications
      _buildListTile(
        "تخطي الوضع الصامت",
        "تشغيل صوت الأذان والتنبيهات حتى لو كان الهاتف صامتاً",
        Icons.volume_off_rounded,
        trailing: Switch(
          value: _overrideSilent,
          activeThumbColor: const Color(0xFFD0A871),
          onChanged: (val) async {
            final prefs = CacheHelper.prefs;
            await prefs.setBool('override_silent_mode', val);
            setState(() => _overrideSilent = val);
          },
        ),
      ),
      _buildListTile(
        "مستوى صوت مخصص",
        "تحديد مستوى صوت ثابت للتنبيهات واستعادته تلقائياً",
        Icons.volume_up_rounded,
        trailing: Switch(
          value: _useCustomVolume,
          activeThumbColor: const Color(0xFFD0A871),
          onChanged: (val) async {
            final prefs = CacheHelper.prefs;
            await prefs.setBool('use_custom_notif_volume', val);
            setState(() => _useCustomVolume = val);
          },
        ),
      ),
      if (_useCustomVolume)
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 8.h),
          child: Row(
            children: [
              Icon(Icons.volume_down, color: Colors.grey, size: 20.sp),
              Expanded(
                child: Slider(
                  value: _customVolume.toDouble(),
                  min: 0,
                  max: 100,
                  divisions: 10,
                  activeColor: const Color(0xFFD0A871),
                  label: "$_customVolume%",
                  onChanged: (val) async {
                    final prefs = CacheHelper.prefs;
                    await prefs.setInt(
                      'custom_notif_volume_level',
                      val.toInt(),
                    );
                    setState(() => _customVolume = val.toInt());
                  },
                ),
              ),
              Icon(
                Icons.volume_up,
                color: const Color(0xFFD0A871),
                size: 20.sp,
              ),
            ],
          ),
        ),
      Padding(
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "قناة تشغيل الأذان الأساسية",
              style: TextStyle(
                fontFamily: AppConsts.cairo,
                fontSize: 14.sp,
                fontWeight: FontWeight.bold,
              ),
            ),
            SizedBox(height: 4.h),
            Text(
              "اختر القناة التي سيعمل عليها الأذان. (ملاحظة: اختيار قناة الإشعارات سيجعل الأذان يعمل خارج السماعات أيضاً).",
              style: TextStyle(
                fontFamily: AppConsts.cairo,
                fontSize: 12.sp,
                color: Colors.grey,
              ),
            ),
            SizedBox(height: 8.h),
            DropdownButtonFormField<String>(
              initialValue: _audioStream,
              decoration: InputDecoration(
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 12.w,
                  vertical: 8.h,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12.r),
                ),
              ),
              items: const [
                DropdownMenuItem(
                  value: 'alarm',
                  child: Text(
                    "قناة المنبه (الافتراضي)",
                    style: TextStyle(fontFamily: AppConsts.cairo),
                  ),
                ),
                DropdownMenuItem(
                  value: 'media',
                  child: Text(
                    "قناة الوسائط (الميديا)",
                    style: TextStyle(fontFamily: AppConsts.cairo),
                  ),
                ),
                DropdownMenuItem(
                  value: 'ringtone',
                  child: Text(
                    "قناة الرنين / الإشعارات",
                    style: TextStyle(fontFamily: AppConsts.cairo),
                  ),
                ),
              ],
              onChanged: (val) async {
                if (val != null) {
                  setState(() => _audioStream = val);
                  final prefs = CacheHelper.prefs;
                  await prefs.setString('audio_stream_channel', val);
                }
              },
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _backupSettings() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return [
      // 5. Backup & Data
      _buildListTile(
        "تصدير البيانات",
        "حفظ الإعدادات والعلامات المرجعية في ملف",
        Icons.upload_file_rounded,
        onTap: () async {
          showModalBottomSheet(
            context: context,
            backgroundColor: isDark ? Colors.black : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
            ),
            isScrollControlled: true,
            builder: (context) {
              return _ExportSelectionBottomSheet(isDark: isDark);
            },
          );
        },
      ),
      _buildListTile(
        "استيراد البيانات",
        "استعادة الإعدادات من ملف نسخة احتياطية",
        Icons.file_download_rounded,
        onTap: () async {
          AppLoadingDialog.show(
            context,
            message: 'جاري استعادة النسخة الاحتياطية...',
          );

          final success = await BackupService.importBackup();

          // ignore: use_build_context_synchronously
          if (mounted) AppLoadingDialog.hide(context); // Close loading

          if (success) {
            scaffoldMessengerKey.currentState?.showSnackBar(
              const SnackBar(
                content: Text(
                  'تم استيراد البيانات بنجاح، يرجى إعادة تشغيل التطبيق',
                ),
              ),
            );
            setState(() {
              _is24Hour = _prayerService.is24Hour;
              _hijriOffset = _prayerService.manualHijriOffset;
              _localHijriDelta = _prayerService.localHijriDelta;
            });
            _loadSettings();
            _showRestartDialog();
          } else {
            scaffoldMessengerKey.currentState?.showSnackBar(
              const SnackBar(
                content: Text('فشل استيراد البيانات أو تم إلغاء العملية'),
              ),
            );
          }
        },
      ),
      _buildListTile(
        "نسخ احتياطي إلى جوجل درايف",
        _isSyncingToDrive
            ? "جاري المزامنة مع سحابة جوجل..."
            : _googleEmail != null
            ? "مرتبط بـ: $_googleEmail\nآخر مزامنة: ${_formatSyncTime(_lastSyncTime)}"
            : "حفظ الإعدادات والبيانات الحالية في سحابة جوجل",
        FontAwesomeIcons.googleDrive.data,
        onTap: _isSyncingToDrive
            ? null
            : () async {
                if (BackupService.isSyncing) {
                  scaffoldMessengerKey.currentState?.showSnackBar(
                    const SnackBar(
                      content: Text(
                        'يرجى الانتظار، هناك عملية مزامنة قيد التنفيذ.',
                      ),
                    ),
                  );
                  return;
                }
                setState(() => _isSyncingToDrive = true);
                try {
                  final success = await BackupService.syncToDrive();
                  final email = await BackupService.getSignedInEmail();
                  final syncTime = await BackupService.getLastSyncTime();
                  if (mounted) {
                    setState(() {
                      _googleEmail = email;
                      _lastSyncTime = syncTime;
                    });
                  }

                  if (success) {
                    scaffoldMessengerKey.currentState?.showSnackBar(
                      const SnackBar(
                        content: Text('تمت المزامنة مع جوجل درايف بنجاح'),
                      ),
                    );
                  } else {
                    scaffoldMessengerKey.currentState?.showSnackBar(
                      const SnackBar(
                        content: Text('فشلت المزامنة أو تم إلغاء العملية'),
                      ),
                    );
                  }
                } finally {
                  if (mounted) {
                    setState(() => _isSyncingToDrive = false);
                  }
                }
              },
      ),
      if (_googleEmail != null)
        _buildListTile(
          "إدارة حساب المزامنة",
          "تسجيل الخروج أو تبديل الحساب",
          Icons.manage_accounts,
          onTap: () async {
            showDialog(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text(
                  "تسجيل الخروج",
                  style: TextStyle(fontFamily: AppConsts.cairo),
                ),
                content: const Text(
                  "هل تريد تسجيل الخروج من حساب جوجل درايف الحالي؟",
                  style: TextStyle(fontFamily: AppConsts.cairo),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text(
                      "إلغاء",
                      style: TextStyle(fontFamily: AppConsts.cairo),
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      Navigator.pop(ctx);
                      await BackupService.signOut();
                      setState(() {
                        _googleEmail = null;
                        _lastSyncTime = null;
                      });
                      scaffoldMessengerKey.currentState?.showSnackBar(
                        const SnackBar(
                          content: Text('تم تسجيل الخروج من حساب المزامنة'),
                        ),
                      );
                    },
                    child: const Text(
                      "تسجيل الخروج",
                      style: TextStyle(
                        fontFamily: AppConsts.cairo,
                        color: Colors.red,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      _buildListTile(
        "استعادة من جوجل درايف",
        "تحميل آخر نسخة محفوظة من السحابة",
        Icons.cloud_download_rounded,
        onTap: () async {
          if (BackupService.isSyncing || _isSyncingToDrive) {
            scaffoldMessengerKey.currentState?.showSnackBar(
              const SnackBar(
                content: Text('يرجى الانتظار، هناك عملية مزامنة قيد التنفيذ.'),
              ),
            );
            return;
          }
          AppLoadingDialog.show(
            context,
            message: 'جاري استعادة النسخة الاحتياطية من السحاب...',
          );
          final success = await BackupService.syncFromDrive();
          final email = await BackupService.getSignedInEmail(forceCheck: true);
          final syncTime = await BackupService.getLastSyncTime();
          if (mounted) {
            // ignore: use_build_context_synchronously
            AppLoadingDialog.hide(context);

            setState(() {
              _googleEmail = email;
              _lastSyncTime = syncTime;
            });
          }

          if (success) {
            scaffoldMessengerKey.currentState?.showSnackBar(
              const SnackBar(
                content: Text('تمت استعادة البيانات من جوجل درايف بنجاح'),
              ),
            );
            setState(() {
              _is24Hour = _prayerService.is24Hour;
              _hijriOffset = _prayerService.manualHijriOffset;
              _localHijriDelta = _prayerService.localHijriDelta;
            });
            _loadSettings();
            _showRestartDialog();
          } else {
            scaffoldMessengerKey.currentState?.showSnackBar(
              const SnackBar(
                content: Text(
                  'لم يتم العثور على نسخة احتياطية سابقة على هذا الحساب، أو حدث خطأ في الاتصال.',
                ),
              ),
            );
          }
        },
      ),
      _buildListTile(
        "تحقق من النسخة",
        "عرض ملخص نسخة جوجل درايف دون تطبيق أي تغيير على بياناتك",
        Icons.fact_check_outlined,
        onTap: _verifyDriveBackup,
      ),
      _buildListTile(
        "المزامنة التلقائية يومياً",
        "حفظ الإعدادات تلقائياً في السحاب يومياً بعد صلاة العشاء بساعة",
        Icons.sync_rounded,
        trailing: Switch(
          value: _autoSyncDrive,
          activeThumbColor: const Color(0xFFD0A871),
          onChanged: (val) async {
            final prefs = CacheHelper.prefs;
            await prefs.setBool('auto_sync_drive', val);
            await BackupService.toggleAutoSync(val);
            setState(() => _autoSyncDrive = val);
            if (val && mounted) {
              final sTime = await BackupService.getNextAutoSyncTime();
              final timeStr =
                  "${sTime.hour > 12 ? sTime.hour - 12 : sTime.hour}:${sTime.minute.toString().padLeft(2, '0')} ${sTime.hour >= 12 ? 'م' : 'ص'}";
              scaffoldMessengerKey.currentState?.showSnackBar(
                SnackBar(
                  content: Text(
                    'تم تفعيل المزامنة التلقائية. ستعمل القادمة يوم ${sTime.day}/${sTime.month} الساعة $timeStr',
                  ),
                ),
              );
            }
          },
        ),
      ),

      _buildListTile(
        "تشخيص المزامنة",
        "عرض تقرير شامل عن حالة مزامنة Google Drive وآخر الأخطاء",
        Icons.bug_report_outlined,
        onTap: () async {
          AppLoadingDialog.show(
            context,
            message: 'جاري تجهيز تقرير التشخيص...',
          );
          final report = await BackupService.buildSyncDiagnosticsReport();
          if (!mounted) return;
          // ignore: use_build_context_synchronously
          AppLoadingDialog.hide(context);
          // ignore: use_build_context_synchronously
          showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text(
                "تشخيص المزامنة",
                style: TextStyle(fontFamily: AppConsts.cairo),
              ),
              content: SingleChildScrollView(
                child: SelectableText(
                  report,
                  style: const TextStyle(
                    fontFamily: AppConsts.cairo,
                    fontSize: 12,
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () async {
                    Navigator.pop(ctx);
                    await AppLogger.shareLog();
                  },
                  child: const Text(
                    "مشاركة اللوج",
                    style: TextStyle(fontFamily: AppConsts.cairo),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text(
                    "إغلاق",
                    style: TextStyle(fontFamily: AppConsts.cairo),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    ];
  }

  Future<void> _openGroup(
    String title,
    List<Widget> Function() childrenBuilder,
  ) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _SettingsGroupScreen(
          title: title,
          revision: _uiRevision,
          childrenBuilder: childrenBuilder,
        ),
      ),
    );
    // Refresh entry-tile state summaries (e.g. sync account) after
    // returning from a group screen.
    if (mounted) _loadSettings();
  }

  Widget _buildEntryTile(
    String title,
    String subtitle,
    IconData icon, {
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    return Container(
      margin: EdgeInsets.only(bottom: 10.h),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF000000) : Colors.white,
        borderRadius: BorderRadius.circular(14.r),
        border: Border.all(
          color: isDark
              ? const Color(0xFFD0A871).withValues(alpha: 0.35)
              : Colors.black12,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: ListTile(
          minTileHeight: 64,
          leading: Icon(icon, color: const Color(0xFFD0A871), size: 22.sp),
          title: Text(
            title,
            style: TextStyle(
              color: isDark ? Colors.white : Colors.black87,
              fontFamily: 'Cairo',
              fontWeight: FontWeight.w500,
              fontSize: 15.sp,
            ),
          ),
          subtitle: Text(
            subtitle,
            style: TextStyle(
              color: isDark ? Colors.grey[400] : Colors.grey[600],
              fontFamily: 'Cairo',
              fontSize: 12.sp,
            ),
          ),
          trailing: Icon(
            isRtl ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
            color: const Color(0xFFD0A871),
            size: 22.sp,
          ),
          onTap: onTap,
        ),
      ),
    );
  }

  // ── Contact bottom-sheet ────────────────────────────────────────────────
  void _showContactSheet() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF000000) : Colors.white;
    final textColor = isDark ? Colors.white : Colors.black87;
    final subColor = isDark ? Colors.grey[400]! : Colors.grey[600]!;

    showModalBottomSheet(
      context: context,
      backgroundColor: sheetBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20.w, 16.h, 20.w, 24.h),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // drag handle
                Container(
                  width: 40.w,
                  height: 4.h,
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(2.r),
                  ),
                ),
                SizedBox(height: 20.h),
                Text(
                  'تواصل معنا',
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    fontSize: 18.sp,
                    fontWeight: FontWeight.bold,
                    color: const Color(0xFFD0A871),
                  ),
                ),
                SizedBox(height: 6.h),
                Text(
                  'نسعد بسماع ملاحظاتك وأسئلتك',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12.sp,
                    color: subColor,
                  ),
                ),
                SizedBox(height: 24.h),

                // ── WhatsApp ──────────────────────────────────────────
                _contactTile(
                  icon: Icons.chat_rounded,
                  iconColor: const Color(0xFF25D366),
                  title: 'واتساب',
                  subtitle: '+201552323060',
                  textColor: textColor,
                  subColor: subColor,
                  onTap: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    final uri = Uri.parse(
                      'https://wa.me/201552323060'
                      '?text=${Uri.encodeComponent('السلام عليكم،\nأكتب إليكم من تطبيق عباد الرحمن.\n\n')}',
                    );
                    try {
                      await launchUrl(
                        uri,
                        mode: LaunchMode.externalApplication,
                      );
                    } catch (e) {
                      messenger.showSnackBar(
                        const SnackBar(
                          content: Text(
                            'لا يمكن فتح واتساب، يرجى التأكد من تثبيته.',
                          ),
                        ),
                      );
                    }
                  },
                ),
                SizedBox(height: 12.h),

                // ── Email ─────────────────────────────────────────────
                _contactTile(
                  icon: Icons.email_rounded,
                  iconColor: const Color(0xFFD0A871),
                  title: 'البريد الإلكتروني',
                  subtitle: 'yousefahmedfawzy@gmail.com',
                  textColor: textColor,
                  subColor: subColor,
                  onTap: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    final uri = Uri(
                      scheme: 'mailto',
                      path: 'yousefahmedfawzy@gmail.com',
                      queryParameters: {
                        'subject': 'ملاحظة من تطبيق عباد الرحمن',
                        'body': 'السلام عليكم،\nأكتب إليكم بخصوص:\n\n',
                      },
                    );
                    try {
                      await launchUrl(uri);
                    } catch (e) {
                      messenger.showSnackBar(
                        const SnackBar(
                          content: Text(
                            'لا يمكن فتح البريد، يرجى التأكد من تثبيت تطبيق بريد.',
                          ),
                        ),
                      );
                    }
                  },
                ),
                SizedBox(height: 8.h),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _contactTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required Color textColor,
    required Color subColor,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14.r),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF000000) : const Color(0xFFF8F8F8),
          borderRadius: BorderRadius.circular(14.r),
          border: Border.all(
            color: isDark
                ? const Color(0xFFD0A871).withValues(alpha: 0.3)
                : Colors.black.withValues(alpha: 0.06),
            width: 1.0.w,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 44.w,
              height: 44.w,
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: iconColor, size: 22.sp),
            ),
            SizedBox(width: 14.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 14.sp,
                      color: textColor,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 12.sp,
                      color: subColor,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.arrow_forward_ios_rounded,
              size: 14.sp,
              color: Colors.grey,
            ),
          ],
        ),
      ),
    );
  }

  /// «تحقق من النسخة» — downloads the Drive backup and shows a summary
  /// only. Read-only: nothing is applied and no live data is written
  /// (see BackupService.verifyDriveBackup).
  Future<void> _verifyDriveBackup() async {
    if (BackupService.isSyncing || _isSyncingToDrive) {
      scaffoldMessengerKey.currentState?.showSnackBar(
        const SnackBar(
          content: Text('يرجى الانتظار، هناك عملية مزامنة قيد التنفيذ.'),
        ),
      );
      return;
    }
    AppLoadingDialog.show(context, message: 'جاري تنزيل النسخة للتحقق منها...');
    final result = await BackupService.verifyDriveBackup();
    if (!mounted) return;
    AppLoadingDialog.hide(context);
    final summary = result.summary;
    if (summary == null) {
      scaffoldMessengerKey.currentState?.showSnackBar(
        SnackBar(content: Text(result.errorMessage ?? 'تعذر التحقق من النسخة')),
      );
      return;
    }
    _showBackupVerificationDialog(summary);
  }

  void _showBackupVerificationDialog(BackupVerificationSummary summary) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Darkened gold in light mode for >= 4.5:1 text contrast.
    final gold = isDark ? AppColors.primaryGold : AppColors.goldOnLight;
    String fmtDate(DateTime? dt) {
      if (dt == null) return 'غير معروف';
      final local = dt.toLocal();
      String two(int n) => n.toString().padLeft(2, '0');
      return '${two(local.day)}/${two(local.month)}/${local.year} '
          '${two(local.hour)}:${two(local.minute)}';
    }

    Widget row(String label, String value) => Padding(
      padding: EdgeInsets.symmetric(vertical: 8.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: TextStyle(
                fontFamily: AppConsts.cairo,
                fontSize: 14.sp,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          SizedBox(width: 16.w),
          Expanded(
            flex: 3,
            child: Text(
              value,
              style: TextStyle(
                fontFamily: AppConsts.cairo,
                fontSize: 14.sp,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16.r),
        ),
        title: Row(
          children: [
            Icon(Icons.fact_check_outlined, color: gold, size: 24.w),
            SizedBox(width: 8.w),
            Text(
              'ملخص النسخة الاحتياطية',
              style: TextStyle(
                fontFamily: AppConsts.expoArabic,
                fontWeight: FontWeight.bold,
                fontSize: 18.sp,
                color: gold,
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              row('تاريخ النسخة', fmtDate(summary.backupDate)),
              if (summary.remoteModifiedTime != null)
                row('آخر تعديل على درايف', fmtDate(summary.remoteModifiedTime)),
              if (summary.version != null)
                row('إصدار النسخة', summary.version!),
              row(
                'سجلات صلاتي',
                '${summary.salatiRecordCount} صلاة مسجلة '
                    'في ${summary.salatiDayCount} يوم',
              ),
              row(
                'سلسلة صلاتي (Streak)',
                summary.streak == null
                    ? 'غير موجودة في النسخة'
                    : '${summary.streak} يوم',
              ),
              if (summary.khatmas.isEmpty)
                row('الورد والختمات', 'لا توجد ختمات في النسخة')
              else
                for (final khatma in summary.khatmas)
                  row(
                    'ختمة: ${khatma.name}',
                    'الورد ${khatma.completedWirds} من ${khatma.totalWirds} '
                        '(${(khatma.progress * 100).round()}%)',
                  ),
              if (summary.completedKhatmasCount > 0)
                row('ختمات مكتملة', '${summary.completedKhatmasCount}'),
              SizedBox(height: 8.h),
              Text(
                'تحقق للقراءة فقط: لم يتم تطبيق أي تغيير على بياناتك الحالية.',
                style: TextStyle(
                  fontFamily: AppConsts.cairo,
                  fontSize: 13.sp,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        actions: [
          SizedBox(
            width: double.infinity,
            height: 48.h,
            child: MetallicButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primaryGold,
                // Black on gold clears 4.5:1; white on gold does not.
                foregroundColor: AppColors.black,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12.r),
                ),
              ),
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                'إغلاق',
                style: TextStyle(
                  fontFamily: AppConsts.cairo,
                  fontWeight: FontWeight.bold,
                  fontSize: 14.sp,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showRestartDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        backgroundColor: Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF1A1A1A)
            : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20.r),
        ),
        title: Text(
          "اكتملت الاستعادة",
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'Cairo',
            fontWeight: FontWeight.bold,
            fontSize: 18.sp,
            color: const Color(0xFFD0A871),
          ),
        ),
        content: Text(
          "تم استعادة البيانات والختمة والإعدادات بنجاح. يجب إغلاق التطبيق وإعادة فتحه ليتم تطبيق التغييرات وإعادة جدولة المنبهات.",
          textAlign: TextAlign.center,
          style: TextStyle(fontFamily: 'Cairo', fontSize: 14.sp),
        ),
        actions: [
          SizedBox(
            width: double.infinity,
            child: MetallicButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD0A871),
                foregroundColor: MetallicGold.onGold,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12.r),
                ),
              ),
              onPressed: () => exit(0),
              child: Text(
                "إغلاق التطبيق الآن",
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  fontSize: 14.sp,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildListTile(
    String title,
    String subtitle,
    IconData icon, {
    Widget? trailing,
    VoidCallback? onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      margin: EdgeInsets.only(bottom: 8.h),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF000000) : Colors.white,
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(
          color: isDark
              ? const Color(0xFFD0A871).withValues(alpha: 0.3)
              : Colors.black12,
          width: 1.0.w,
        ),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 5.r,
                  offset: Offset(0, 2.h),
                ),
              ],
      ),
      child: Material(
        color: Colors.transparent,
        child: ListTile(
          leading: Icon(icon, color: const Color(0xFFD0A871), size: 20.sp),
          title: Text(
            title,
            style: TextStyle(
              color: isDark ? Colors.white : Colors.black87,
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              fontSize: 14.sp,
            ),
          ),
          subtitle: Text(
            subtitle,
            style: TextStyle(
              color: isDark ? Colors.grey[400] : Colors.grey[600],
              fontFamily: 'Cairo',
              fontSize: 12.sp,
            ),
          ),
          trailing:
              trailing ??
              Icon(Icons.arrow_forward_ios, color: Colors.grey, size: 16.sp),
          onTap: onTap,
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

  Future<void> _showMethodDialog() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final methods = {
      'egypt': 'الهيئة المصرية العامة للمساحة',
      'makkah': 'أم القرى (مكة المكرمة)',
      'karachi': 'جامعة العلوم الإسلامية بكراتشي',
      'isna': 'أمريكا الشمالية (ISNA)',
      'mwl': 'رابطة العالم الإسلامي',
      'dubai': 'دبي',
      'kuwait': 'الكويت',
      'qatar': 'قطر',
    };

    await showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? const Color(0xFF000000) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
      ),
      builder: (context) {
        return ListView(
          shrinkWrap: true,
          padding: EdgeInsets.all(16.w),
          children: methods.entries.map((entry) {
            return ListTile(
              title: Text(
                entry.value,
                style: TextStyle(
                  color: isDark ? Colors.white : Colors.black87,
                  fontFamily: 'Cairo',
                  fontSize: 14.sp,
                ),
              ),
              onTap: () async {
                final navigator = Navigator.of(context);
                await _prayerService.saveMethod(entry.key);
                setState(() {});
                if (mounted) navigator.pop();
              },
            );
          }).toList(),
        );
      },
    );
  }

  Future<void> _showMadhabDialog() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final madhabs = {'shafi': 'الشافعي (الجمهور)', 'hanafi': 'الحنفي'};

    await showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? const Color(0xFF000000) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
      ),
      builder: (context) {
        return ListView(
          shrinkWrap: true,
          padding: EdgeInsets.all(16.w),
          children: madhabs.entries.map((entry) {
            return ListTile(
              title: Text(
                entry.value,
                style: TextStyle(
                  color: isDark ? Colors.white : Colors.black87,
                  fontFamily: 'Cairo',
                  fontSize: 14.sp,
                ),
              ),
              onTap: () async {
                final navigator = Navigator.of(context);
                await _prayerService.saveMadhab(entry.key);
                setState(() {});
                if (mounted) navigator.pop();
              },
            );
          }).toList(),
        );
      },
    );
  }

  /// Raddid #3: pick the font used for the dhikr text in the azkar screens.
  /// Each row previews its own font (label + a sample line), and the selected
  /// row gets a gold check. Gold theme only, no new colors (Rule 9).
  Future<void> _showAzkarFontDialog() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const gold = Color(0xFFD0A871);

    await showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? const Color(0xFF000000) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
      ),
      builder: (context) {
        return ListView(
          shrinkWrap: true,
          padding: EdgeInsets.all(16.w),
          children: AzkarFontHelper.options.map((option) {
            final selected = option.family == _azkarFontFamily;
            return ListTile(
              title: Text(
                option.label,
                style: TextStyle(
                  color: isDark ? Colors.white : Colors.black87,
                  fontFamily: option.family,
                  fontSize: 18.sp,
                ),
              ),
              subtitle: Text(
                'بسم الله الرحمن الرحيم',
                style: TextStyle(
                  color: isDark ? Colors.grey[400] : Colors.grey[600],
                  fontFamily: option.family,
                  fontSize: 14.sp,
                ),
              ),
              trailing: selected
                  ? const Icon(Icons.check_circle, color: gold)
                  : null,
              onTap: () async {
                final navigator = Navigator.of(context);
                await AzkarFontHelper.saveFamily(option.family);
                if (mounted) {
                  setState(() => _azkarFontFamily = option.family);
                }
                if (mounted) navigator.pop();
              },
            );
          }).toList(),
        );
      },
    );
  }
}

/// One gathered settings group (backup/sync, notifications…)
/// opened from an entry tile, so the main Settings list stays short
/// instead of everything expanded inline. Renders the parent state's
/// existing controls unchanged; [revision] rebuilds it whenever the
/// parent state changes.
class _SettingsGroupScreen extends StatelessWidget {
  final String title;
  final ValueNotifier<int> revision;
  final List<Widget> Function() childrenBuilder;

  const _SettingsGroupScreen({
    required this.title,
    required this.revision,
    required this.childrenBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF000000) : const Color(0xFFF5F5F5);
    return Scaffold(
      backgroundColor: bgColor,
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
        backgroundColor: bgColor,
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

class _ExportSelectionBottomSheet extends StatefulWidget {
  final bool isDark;
  const _ExportSelectionBottomSheet({required this.isDark});

  @override
  State<_ExportSelectionBottomSheet> createState() =>
      _ExportSelectionBottomSheetState();
}

class _ExportSelectionBottomSheetState
    extends State<_ExportSelectionBottomSheet> {
  final Set<BackupCategory> _selected = {
    BackupCategory.bookmarks,
    BackupCategory.khatmas,
    BackupCategory.prayers,
    BackupCategory.tracker,
    BackupCategory.settings,
  };

  void _toggleAll(bool select) {
    setState(() {
      if (select) {
        _selected.addAll(BackupCategory.values);
      } else {
        _selected.clear();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    const goldColor = Color(0xFFD0A871);
    final isDark = widget.isDark;
    final allSelected = _selected.length == BackupCategory.values.length;

    final categories = [
      (
        BackupCategory.bookmarks,
        'علامات القرآن المرجعية',
        Icons.bookmark_added_rounded,
      ),
      (
        BackupCategory.khatmas,
        'الختمات والورد القرآني',
        Icons.menu_book_rounded,
      ),
      (
        BackupCategory.prayers,
        'مواقيت الصلاة والأذان والتنبيهات',
        Icons.mosque_rounded,
      ),
      (
        BackupCategory.tracker,
        'سجل المحاسبة والصلوات والعبادات',
        Icons.checklist_rounded,
      ),
      (
        BackupCategory.settings,
        'إعدادات التطبيق العامة والمظهر',
        Icons.settings_suggest_rounded,
      ),
    ];

    return Padding(
      padding: EdgeInsets.only(
        left: 20.w,
        right: 20.w,
        top: 20.h,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24.h,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'تصدير نسخة احتياطية',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 16.sp,
                    fontWeight: FontWeight.bold,
                    color: goldColor,
                  ),
                ),
                TextButton(
                  onPressed: () => _toggleAll(!allSelected),
                  child: Text(
                    allSelected ? 'إلغاء التحديد' : 'تحديد الكل',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 12.sp,
                      color: goldColor,
                    ),
                  ),
                ),
              ],
            ),
            Text(
              'اختر الأقسام التي ترغب في تضمينها داخل النسخة الاحتياطية:',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 12.sp,
                color: Colors.grey,
              ),
            ),
            SizedBox(height: 10.h),
            Container(
              padding: EdgeInsets.all(12.w),
              decoration: BoxDecoration(
                color: Colors.amber.withOpacity(0.10),
                borderRadius: BorderRadius.circular(10.r),
                border: Border.all(color: Colors.amber.withOpacity(0.45)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.privacy_tip_outlined,
                    color: Colors.amber.shade700,
                    size: 18.sp,
                  ),
                  SizedBox(width: 8.w),
                  Expanded(
                    child: Text(
                      'تنبيه خصوصية: ملف النسخة غير مشفّر بصيغة JSON وقد يتضمن موقعك وسجل المتابعة. اختر ما تحتاجه فقط، وشاركه أو احفظه في مكان تثق به.',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 11.sp,
                        color: isDark ? Colors.white70 : Colors.black87,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: 12.h),
            ...categories.map((item) {
              final cat = item.$1;
              final title = item.$2;
              final icon = item.$3;
              final isChecked = _selected.contains(cat);

              return InkWell(
                onTap: () {
                  setState(() {
                    if (isChecked) {
                      _selected.remove(cat);
                    } else {
                      _selected.add(cat);
                    }
                  });
                },
                borderRadius: BorderRadius.circular(10.r),
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 6.h, horizontal: 4.w),
                  child: Row(
                    children: [
                      Icon(
                        icon,
                        color: isChecked ? goldColor : Colors.grey,
                        size: 20.sp,
                      ),
                      SizedBox(width: 12.w),
                      Expanded(
                        child: Text(
                          title,
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 13.sp,
                            color: isChecked
                                ? (isDark ? Colors.white : Colors.black87)
                                : Colors.grey,
                          ),
                        ),
                      ),
                      Checkbox(
                        value: isChecked,
                        activeColor: goldColor,
                        onChanged: (val) {
                          setState(() {
                            if (val == true) {
                              _selected.add(cat);
                            } else {
                              _selected.remove(cat);
                            }
                          });
                        },
                      ),
                    ],
                  ),
                ),
              );
            }),
            SizedBox(height: 16.h),
            Row(
              children: [
                Expanded(
                  child: MetallicButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: goldColor,
                      foregroundColor: Colors.black87,
                      padding: EdgeInsets.symmetric(vertical: 12.h),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12.r),
                      ),
                    ),
                    icon: const Icon(Icons.share_rounded, size: 18),
                    label: Text(
                      'مشاركة الملف',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 13.sp,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    onPressed: _selected.isEmpty
                        ? null
                        : () async {
                            Navigator.pop(context);
                            final categoriesToExport = Set<BackupCategory>.from(
                              _selected,
                            );
                            final success = await BackupService.exportBackup(
                              categories: categoriesToExport,
                            );
                            if (success) {
                              scaffoldMessengerKey.currentState?.showSnackBar(
                                const SnackBar(
                                  content: Text('تم فتح نافذة المشاركة'),
                                ),
                              );
                            } else {
                              scaffoldMessengerKey.currentState?.showSnackBar(
                                const SnackBar(
                                  content: Text('فشل تصدير البيانات'),
                                ),
                              );
                            }
                          },
                  ),
                ),
                SizedBox(width: 12.w),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: goldColor,
                      side: const BorderSide(color: goldColor),
                      padding: EdgeInsets.symmetric(vertical: 12.h),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12.r),
                      ),
                    ),
                    icon: const Icon(Icons.save_alt_rounded, size: 18),
                    label: Text(
                      'حفظ بالجهاز',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 13.sp,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    onPressed: _selected.isEmpty
                        ? null
                        : () async {
                            Navigator.pop(context);
                            final categoriesToExport = Set<BackupCategory>.from(
                              _selected,
                            );
                            final success =
                                await BackupService.saveBackupToDevice(
                                  categories: categoriesToExport,
                                );
                            if (success) {
                              scaffoldMessengerKey.currentState?.showSnackBar(
                                const SnackBar(
                                  content: Text('تم حفظ البيانات بنجاح'),
                                ),
                              );
                            }
                          },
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
