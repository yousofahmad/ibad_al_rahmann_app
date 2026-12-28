import 'package:flutter/foundation.dart';

import '../core/theme/app_tokens.dart';

import 'package:ibad_al_rahmann/core/widgets/metallic_switch.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/widgets/app_skeleton.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';
import 'package:ibad_al_rahmann/services/prayer_silence_platform_channel.dart';
import 'package:permission_handler/permission_handler.dart';

import 'muezzin_selection_screen.dart';
import 'non_adhan_sound_picker_screen.dart';

import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/services/muezzin_catalog_service.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';

class PrayerAlarmsScreen extends StatefulWidget {
  const PrayerAlarmsScreen({super.key});

  @override
  State<PrayerAlarmsScreen> createState() => _PrayerAlarmsScreenState();
}

class _PrayerAlarmsScreenState extends State<PrayerAlarmsScreen> {
  bool _isLoading = true;
  late SharedPreferences _prefs;
  static const Color _gold = AppTokens.goldBright;

  final Map<String, bool> _fardEnabled = {
    'Fajr': false,
    'Dhuhr': false,
    'Jumuah': false,
    'Asr': false,
    'Maghrib': false,
    'Isha': false,
  };
  final Map<String, int> _fardMinutes = {};
  final Map<String, int> _iqamaMinutes = {};
  final Map<String, String> _adhanMode = {};
  final Map<String, String> _preMode = {};
  final Map<String, String> _iqamaMode = {};
  final Map<String, int> _adjustments = {};

  bool _hasChanges = false;
  bool _prayerSilenceEnabled = false;
  bool _silencePolicyGranted = true;
  bool _silenceNeedsPermission = false;
  bool _silenceManagedActive = false;
  int _silenceManagedUntilMs = 0;
  int _silenceBeforeMinutes = 5;
  int _silenceAfterMinutes = 30;
  String _silenceMode = 'silent';
  bool _silenceRamadanEnabled = false;
  bool _silenceRamadanTillFajr = false;
  int _silenceRamadanExtraMinutes = 60;
  bool _silenceOccasionsEnabled = false;
  int _silenceOccasionsExtraMinutes = 60;
  static const _silencePrayers = [
    ('fajr', 'الفجر'),
    ('dhuhr', 'الظهر'),
    ('asr', 'العصر'),
    ('maghrib', 'المغرب'),
    ('isha', 'العشاء'),
  ];
  final Map<String, bool> _silencePrayerEnabled = {};
  final Map<String, int> _silencePrayerBefore = {};
  final Map<String, int> _silencePrayerAfter = {};

  @override
  void initState() {
    super.initState();
    MuezzinCatalogService.loadCachedCatalog();
    MuezzinCatalogService.categoriesNotifier.addListener(_onMuezzinCatalog);
    _loadPrefs();
  }

  void _onMuezzinCatalog() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    MuezzinCatalogService.categoriesNotifier.removeListener(_onMuezzinCatalog);
    if (_hasChanges) {
      PrayerService().scheduleNotificationsDebounced(isUserAction: true);
    }
    super.dispose();
  }

  Future<void> _loadPrefs() async {
    _prefs = CacheHelper.prefs;
    setState(() {
      _prayerSilenceEnabled = _prefs.getBool('prayer_silence_enabled') ?? false;
      _silenceBeforeMinutes =
          _prefs.getInt('prayer_silence_before_minutes') ?? 5;
      _silenceAfterMinutes =
          _prefs.getInt('prayer_silence_after_minutes') ?? 30;
      _silenceMode = _prefs.getString('prayer_silence_mode') ?? 'silent';
      _silenceRamadanEnabled =
          _prefs.getBool('prayer_silence_ramadan_enabled') ?? false;
      _silenceRamadanExtraMinutes =
          _prefs.getInt('prayer_silence_ramadan_isha_extra_minutes') ?? 60;
      _silenceRamadanTillFajr =
          _prefs.getBool('prayer_silence_ramadan_till_fajr') ?? false;
      _silenceOccasionsEnabled =
          _prefs.getBool('prayer_silence_occasions_enabled') ?? false;
      _silenceOccasionsExtraMinutes =
          _prefs.getInt('prayer_silence_occasions_extra_minutes') ?? 60;
      for (final (key, _) in _silencePrayers) {
        _silencePrayerEnabled[key] =
            _prefs.getBool('prayer_silence_${key}_enabled') ?? true;
        _silencePrayerBefore[key] =
            _prefs.getInt('prayer_silence_${key}_before_minutes') ??
            _silenceBeforeMinutes;
        _silencePrayerAfter[key] =
            _prefs.getInt('prayer_silence_${key}_after_minutes') ??
            _silenceAfterMinutes;
      }
      for (var key in _fardEnabled.keys) {
        final lower = key.toLowerCase();
        _adhanMode[key] =
            _prefs.getString('adhan_mode_$key') ??
            ((_prefs.getBool('notif_prayer_$lower') ?? true)
                ? 'sound'
                : 'none');
        _preMode[key] =
            _prefs.getString('pre_mode_$key') ??
            ((_prefs.getBool('notif_pre_$key') ?? false) ? 'sound' : 'none');
        _iqamaMode[key] =
            _prefs.getString('iqama_mode_$key') ??
            ((_prefs.getBool('iqama_enabled_$key') ?? false)
                ? 'sound'
                : 'none');
        _fardEnabled[key] = _prefs.getBool('notif_pre_$key') ?? false;
        _fardMinutes[key] = _prefs.getInt('time_pre_$key') ?? 15;
        _iqamaMinutes[key] = _prefs.getInt('iqama_minutes_$key') ?? 15;
        _adjustments[key] = _prefs.getInt('adjust_$key') ?? 0;
      }
      _isLoading = false;
    });
    if (_prayerSilenceEnabled &&
        defaultTargetPlatform == TargetPlatform.android) {
      await PrayerSilencePlatformChannel.reschedule();
    }
    await _refreshSilenceStatus();
  }

  Future<void> _refreshSilenceStatus() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final status = await PrayerSilencePlatformChannel.status();
      if (!mounted) return;
      setState(() {
        _silencePolicyGranted = status.policyGranted;
        _silenceNeedsPermission = status.needsPermission;
        _silenceManagedActive = status.managedActive;
        _silenceManagedUntilMs = status.managedUntilMs;
      });
    } catch (_) {}
  }

  Future<void> _setPrayerSilenceEnabled(bool enabled) async {
    await _prefs.setBool('prayer_silence_enabled', enabled);
    if (!mounted) return;
    setState(() => _prayerSilenceEnabled = enabled);
    if (defaultTargetPlatform == TargetPlatform.android) {
      await PrayerSilencePlatformChannel.reschedule();
      await _refreshSilenceStatus();
      // Yousef 2026-12-19: never fail silently. Stream muting needs
      // no request; true silent ringer needs one system grant, so
      // offer it once here with a direct button (صامت بس، مش عدم
      // إزعاج — granting access does not turn DND on).
      // Case 5: silence boundaries are exact alarms — without the
      // exact-alarm grant the end boundary can be deferred and the
      // phone stays silent. Prompt for it when enabling, deep-
      // linked to this app's entry via permission_handler.
      if (enabled && mounted) {
        final exactStatus = await Permission.scheduleExactAlarm.status;
        if (!exactStatus.isGranted && mounted) {
          final open = await GoldPopup.show<bool>(
            context,
            title: 'الصامت محتاج إذن المنبهات الدقيقة',
            message:
                'عشان الصامت يبدأ وينتهي في مواعيده بالظبط حوالين الصلاة، '
                'فعّل إذن «المنبهات والتذكيرات» لعباد الرحمن من إعدادات النظام.',
            variant: GoldPopupVariant.info,
            icon: Icons.alarm_rounded,
            primaryLabel: 'افتح الإعدادات',
            secondaryLabel: 'تمام كده',
          );
          if (open == true) {
            final status = await Permission.scheduleExactAlarm.request();
            AppLogger.logEvent('Permissions', 'permission_request_result', {
              'permission': 'scheduleExactAlarm',
              'status': status.name,
              'source': 'prayer_alarms_screen',
            });
            if (mounted) {
              await PrayerSilencePlatformChannel.reschedule();
              await _refreshSilenceStatus();
            }
          }
        }
      }
      if (enabled && mounted && !_silencePolicyGranted) {
        final open = await GoldPopup.show<bool>(
          context,
          title: 'الصامت محتاج إذن مرة واحدة',
          message:
              'عشان الهاتف يتحول للوضع الصامت حول الصلاة ويرجع بعدها، '
              'فعّل إذن «الوصول إلى عدم الإزعاج» لعباد الرحمن من إعدادات '
              'النظام — ده مش هيشغّل عدم الإزعاج، هو بس بيسمح بالصامت.',
          variant: GoldPopupVariant.info,
          icon: Icons.volume_off_rounded,
          primaryLabel: 'افتح الإعدادات',
          secondaryLabel: 'تمام كده',
        );
        if (open == true) {
          await PrayerSilencePlatformChannel.openNotificationPolicySettings();
        }
      }
    }
  }

  Future<void> _setPrayerSilenceDuration({
    required bool beforePrayer,
    required int minutes,
  }) async {
    setState(() {
      if (beforePrayer) {
        _silenceBeforeMinutes = minutes;
      } else {
        _silenceAfterMinutes = minutes;
      }
    });
    await _prefs.setInt(
      beforePrayer
          ? 'prayer_silence_before_minutes'
          : 'prayer_silence_after_minutes',
      minutes,
    );
    if (_prayerSilenceEnabled &&
        defaultTargetPlatform == TargetPlatform.android) {
      await PrayerSilencePlatformChannel.reschedule();
    }
    await _refreshSilenceStatus();
  }

  Future<void> _saveSilenceSetting(Future<void> Function() write) async {
    await write();
    if (_prayerSilenceEnabled &&
        defaultTargetPlatform == TargetPlatform.android) {
      await PrayerSilencePlatformChannel.reschedule();
    }
    await _refreshSilenceStatus();
  }

  Future<void> _checkNotificationPermission() async {
    final status = await Permission.notification.status;
    if (status.isGranted) return;
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          "تفعيل الإشعارات",
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            color: context.goldText,
          ),
          textDirection: TextDirection.rtl,
        ),
        content: const Text(
          "لن تصلك هذه التنبيهات بدون إذن الإشعارات.\nهل تريد تفعيله الآن؟",
          style: TextStyle(fontFamily: AppConsts.expoArabic),
          textDirection: TextDirection.rtl,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              "لا، شكراً",
              style: TextStyle(
                color: (Theme.of(context).brightness == Brightness.dark
                    ? AppTokens.goldCream
                    : AppTokens.goldOnLight),
              ),
            ),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final result = await Permission.notification.request();
              AppLogger.logEvent('Permissions', 'permission_request_result', {
                'permission': 'notification',
                'status': result.name,
                'source': 'prayer_alarms_screen',
              });
              if (result.isPermanentlyDenied) await openAppSettings();
            },
            child: Text(
              "تفعيل",
              style: TextStyle(
                color: context.goldText,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _savePrayerMode(
    String modeKey,
    String legacyBoolKey,
    String value,
  ) async {
    _hasChanges = true;
    await _prefs.setString(modeKey, value);
    await _prefs.setBool(legacyBoolKey, value != 'none');
    if (value != 'none') await _checkNotificationPermission();
    PrayerService().scheduleNotificationsDebounced();
  }

  Future<void> _openSoundPicker(String prefsKey, String title) async {
    _hasChanges = true;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) =>
            MuezzinSelectionScreen(prefsKey: prefsKey, title: title),
      ),
    );
    if (!mounted) return;
    setState(() {}); // Refresh to show new sound name
    PrayerService().scheduleNotificationsDebounced();
  }

  /// Non-adhan sounds (pre-prayer / iqama): original sounds + the
  /// user's own file. The muezzin list is for the adhan only.
  Future<void> _openNonAdhanSoundPicker(
    String prefsKey,
    String title,
    String originalSoundId,
    String originalSoundName,
  ) async {
    _hasChanges = true;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => NonAdhanSoundPickerScreen(
          prefsKey: prefsKey,
          title: title,
          originalSoundId: originalSoundId,
          originalSoundName: originalSoundName,
        ),
      ),
    );
    if (!mounted) return;
    setState(() {});
    PrayerService().scheduleNotificationsDebounced();
  }

  /// Maps a raw sound ID to a human-readable Arabic name for display.
  String _soundDisplayName(String id) {
    const Map<String, String> names = {
      // الأذان
      'nafis': 'أحمد النفيس',
      'mishary': 'مشاري العفاسي (1)',
      'mishary_2': 'مشاري العفاسي (2)',
      'abdulbasit': 'عبد الباسط (1)',
      'abdulbasit_2': 'عبد الباسط (2)',
      'abdulbasit_isha': 'عبد الباسط (العشاء)',
      'abdulbasit_cairo': 'عبد الباسط (القاهرة)',
      'rifat': 'محمد رفعت',
      'banna': 'محمود علي البنا',
      'mustafa_ismail': 'مصطفى إسماعيل',
      'shaisha': 'أبو العينين شعيشع',
      'hussary': 'محمود خليل الحصري',
      'minshawi': 'المنشاوي (1)',
      'minshawi_2': 'المنشاوي (2)',
      'naina_cairo': 'أحمد نعينع',
      'metwalli': 'السيد متولي',
      'nawaf': 'أحمد نواف',
      'mulla': 'علي ملا (مكة)',
      'raml': 'محمد رمل',
      'makkah_16': 'أذان مكة (16)',
      'makkah_19': 'أذان مكة (19)',
      'makkah_20': 'أذان مكة (20)',
      'makkah_3': 'أذان مكة (قديم 1)',
      'makkah_4': 'أذان مكة (قديم 2)',
      'bishi': 'مهدي البيشي',
      'saleh': 'عبد الرزاق صالح',
      'madinah': 'أذان المدينة',
      'madinah_18': 'أذان المدينة (18)',
      'madinah_2': 'أذان المدينة (2)',
      'surayhi': 'السريحي',
      'quds': 'أذان القدس',
      'aqsa_qazzaz': 'ناجي قزاز (1)',
      'aqsa_qazzaz_2': 'ناجي قزاز (2)',
      'turkey_1': 'تركيا (1)',
      'turkey_2': 'تركيا (2)',
      'duman': 'حسين إيرك (تركيا)',
      'syria': 'سوريا',
      'algeria': 'الجزائر',
      'tunisia': 'تونس',
      'kuwait_3': 'الكويت',
      'dubai': 'دبي',
      'oman': 'مسقط',
      'india': 'الهند',
      'pakistan': 'باكستان',
      'indonesia': 'إندونيسيا',
      'malaysia': 'ماليزيا',
      'brunei_1': 'بروني',
      'maldives': 'جزر المالديف',
      'rajhi': 'جامع الراجحي (1)',
      'rajhi_2': 'جامع الراجحي (2)',
      'halabiya': 'حمزة الحلبية',
      'emadi': 'أحمد العمادي',
      'taresh': 'زهير طارش',
      'ajman': 'عجمان',
      'georgia': 'جورجيا',
      'fajr_makkah': 'فجر مكة',
      'fajr_madinah': 'فجر المدينة',
      'fajr_egypt': 'فجر مصر',
      'fajr_quds': 'فجر القدس',
      'fajr_kuwait_1': 'فجر الكويت',
      'fajr_mishary_1': 'فجر مشاري (1)',
      'fajr_mishary_2': 'فجر مشاري (2)',
      'fajr_abdulbasit': 'فجر عبد الباسط',
      // قبل الأذان — الصوت المخصص لكل صلاة
      'pre_adhan': 'تنبيه عام قبل الأذان',
      'pre_fajr': 'تنبيه قبل الفجر',
      'pre_dhuhr': 'تنبيه قبل الظهر',
      'pre_asr': 'تنبيه قبل العصر',
      'pre_maghrib': 'تنبيه قبل المغرب',
      'pre_isha': 'تنبيه قبل العشاء',
      // الإقامة
      'iqama': 'الإقامة الافتراضية',
      'full_adhan_makkah': 'أذان مكة الكامل',
      'full_adhan_madina': 'أذان المدينة الكامل',
      'takbeer_makkah': 'تكبيرات مكة',
      'takbeer_madina': 'تكبيرات المدينة',
      // التكبيرات
      'eid_takbeerat': 'تكبيرات العيد',
      // الأذكار
      'sabah': 'أذكار الصباح',
      'masaa': 'أذكار المساء',
      'saly_3ala_mo7amad': 'صلاة على النبي ﷺ',
      // ساعات الليل
      'night_last': 'ثلث الليل الأخير',
      'night_first': 'ثلث الليل الأول',
      'night_mid': 'منتصف الليل',
      // نهار
      'time_duha': 'صلاة الضحى',
      'time_shurooq': 'الشروق',
      // رمضان
      'time_suhoor': 'تنبيه السحور',
      'pre_iftar': 'تنبيه الإفطار',
      // التطبيق
      'ibad_al_rahmann_tone': 'نغمة التطبيق الافتراضية',
      'default': 'نغمة النظام',
    };
    if (id.startsWith('custom:')) return '🎵 صوتي: ${id.substring(7)}';
    return '🎵 ${MuezzinCatalogService.nameForId(id) ?? names[id] ?? id}';
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        body: ListView.builder(
          padding: EdgeInsets.all(16.w),
          itemCount: 6,
          itemBuilder: (_, __) => AppSkeleton.card(height: 100.h),
        ),
      );
    }
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(
          "إشعارات الصلوات",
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
        actions: [
          if (_hasChanges)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 12.w),
              child: Center(
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 4.h),
                  decoration: BoxDecoration(
                    color: _gold.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(8.r),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.check_circle_outline,
                        color: context.goldText,
                        size: 14.sp,
                      ),
                      SizedBox(width: 4.w),
                      Text(
                        'محفوظ',
                        style: TextStyle(
                          fontFamily: AppConsts.cairo,
                          fontSize: 11.sp,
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
      body: ListView(
        padding: EdgeInsets.all(16.w),
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 8.h),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _modeLegend(Icons.volume_up, 'صوت', context.goldText),
                SizedBox(width: 14.w),
                _modeLegend(
                  Icons.notifications_outlined,
                  'صامت',
                  AppTokens.blueGrey,
                ),
                SizedBox(width: 14.w),
                _modeLegend(Icons.block_outlined, 'إيقاف', context.redText),
              ],
            ),
          ),
          SizedBox(height: 10.h),
          if (defaultTargetPlatform == TargetPlatform.android)
            _buildPrayerSilenceCard(),
          ..._buildPrayerCards(),
        ],
      ),
    );
  }

  String _formatClock(int epochMs) {
    final time = DateTime.fromMillisecondsSinceEpoch(epochMs);
    final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
    final minute = time.minute.toString().padLeft(2, '0');
    final marker = time.hour >= 12 ? 'م' : 'ص';
    return '$hour:$minute $marker';
  }

  Widget _buildPrayerSilenceCard() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? AppTokens.white : AppTokens.black87;
    return GoldCard(
      margin: EdgeInsets.only(bottom: 14.h),
      padding: EdgeInsets.all(14.w),
      borderRadius: BorderRadius.circular(14.r),
      emphasized: _prayerSilenceEnabled,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.volume_off_rounded,
                color: context.goldText,
                size: 22.sp,
              ),
              SizedBox(width: 8.w),
              Expanded(
                child: Text(
                  'وضع الهاتف على الصامت حول الصلاة',
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    fontSize: 14.sp,
                    fontWeight: FontWeight.bold,
                    color: textColor,
                  ),
                ),
              ),
              MetallicSwitch(
                value: _prayerSilenceEnabled,
                onChanged: _setPrayerSilenceEnabled,
              ),
            ],
          ),
          Text(
            'يحوّل رنين الهاتف الفعلي إلى الوضع الصامت من المدة المحددة قبل الأذان حتى المدة المحددة بعده، '
            'ثم يعيد وضع الرنين السابق. لا يغيّر وضع عدم الإزعاج ولا مستوى صوت المنبهات.',
            textDirection: TextDirection.rtl,
            style: TextStyle(
              fontFamily: AppConsts.cairo,
              fontSize: 11.sp,
              height: 1.45,
              color: isDark ? AppTokens.cFF7D6A45 : AppTokens.grey600,
            ),
          ),
          if (_prayerSilenceEnabled && !_silencePolicyGranted) ...[
            SizedBox(height: 10.h),
            MetallicOutlinedButton.icon(
              label: Text(
                _silenceNeedsPermission ? 'فعّل إذن الصامت' : 'فعّل إذن الصامت',
              ),
              icon: const Icon(Icons.volume_off_rounded),
              onPressed: () async {
                await PrayerSilencePlatformChannel.openNotificationPolicySettings();
              },
            ),
          ],
          if (_prayerSilenceEnabled && _silenceManagedActive) ...[
            SizedBox(height: 10.h),
            // Case 1: end the current managed silence now. Native
            // restores the ringer and remembers this window as
            // cancelled; the next prayer's window still applies.
            MetallicOutlinedButton.icon(
              label: Text(
                _silenceManagedUntilMs > 0
                    ? 'إنهاء الصامت الآن (حتى ${_formatClock(_silenceManagedUntilMs)})'
                    : 'إنهاء الصامت الآن',
              ),
              icon: const Icon(Icons.volume_up_rounded),
              onPressed: () async {
                await PrayerSilencePlatformChannel.endSilenceNow();
                await _refreshSilenceStatus();
              },
            ),
          ],
          if (_prayerSilenceEnabled) ...[
            Divider(height: 18.h),
            CompactMinutesPickerWidget(
              prefix: 'قبل الأذان بـ',
              initialValue: _silenceBeforeMinutes,
              min: 0,
              max: 180,
              step: 5,
              goldColor: _gold,
              onChanged: (minutes) => _setPrayerSilenceDuration(
                beforePrayer: true,
                minutes: minutes,
              ),
            ),
            SizedBox(height: 6.h),
            CompactMinutesPickerWidget(
              prefix: 'بعد الأذان بـ',
              initialValue: _silenceAfterMinutes,
              min: 0,
              max: 180,
              step: 5,
              goldColor: _gold,
              onChanged: (minutes) => _setPrayerSilenceDuration(
                beforePrayer: false,
                minutes: minutes,
              ),
            ),
            if (_silenceBeforeMinutes == 0 && _silenceAfterMinutes == 0)
              Padding(
                padding: EdgeInsets.only(top: 6.h),
                child: Text(
                  'اختر مدة واحدة على الأقل لتفعيل الكتم حول الصلاة.',
                  style: TextStyle(
                    fontFamily: AppConsts.cairo,
                    fontSize: 10.sp,
                    color: AppTokens.orangeBright,
                  ),
                ),
              ),
            Divider(height: 18.h),
            Text(
              'وضع الكتم',
              style: TextStyle(
                fontFamily: AppConsts.expoArabic,
                fontSize: 12.sp,
                fontWeight: FontWeight.bold,
                color: textColor,
              ),
            ),
            SizedBox(height: 6.h),
            Wrap(
              spacing: 8.w,
              children: [
                for (final (value, label) in const [
                  ('silent', 'صامت'),
                  ('vibrate', 'اهتزاز'),
                  ('dnd_alarms', 'عدم إزعاج (المنبهات فقط)'),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: _silenceMode == value,
                    selectedColor: AppTokens.goldBright.withValues(alpha: 0.35),
                    labelStyle: TextStyle(
                      fontFamily: AppConsts.cairo,
                      fontSize: 11.sp,
                      color: textColor,
                    ),
                    onSelected: (_) {
                      setState(() => _silenceMode = value);
                      _saveSilenceSetting(
                        () => _prefs.setString('prayer_silence_mode', value),
                      );
                    },
                  ),
              ],
            ),
            Divider(height: 18.h),
            Text(
              'لكل صلاة على حدة',
              style: TextStyle(
                fontFamily: AppConsts.expoArabic,
                fontSize: 12.sp,
                fontWeight: FontWeight.bold,
                color: textColor,
              ),
            ),
            for (final (key, name) in _silencePrayers) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      name,
                      style: TextStyle(
                        fontFamily: AppConsts.cairo,
                        fontSize: 12.sp,
                        color: textColor,
                      ),
                    ),
                  ),
                  MetallicSwitch(
                    value: _silencePrayerEnabled[key] ?? true,
                    onChanged: (enabled) {
                      setState(() => _silencePrayerEnabled[key] = enabled);
                      _saveSilenceSetting(
                        () => _prefs.setBool(
                          'prayer_silence_${key}_enabled',
                          enabled,
                        ),
                      );
                    },
                  ),
                ],
              ),
              if (_silencePrayerEnabled[key] ?? true)
                Wrap(
                  spacing: 8.w,
                  runSpacing: 6.h,
                  children: [
                    CompactMinutesPickerWidget(
                      prefix: 'قبل بـ',
                      initialValue:
                          _silencePrayerBefore[key] ?? _silenceBeforeMinutes,
                      min: 0,
                      max: 180,
                      step: 5,
                      goldColor: _gold,
                      onChanged: (minutes) {
                        setState(() => _silencePrayerBefore[key] = minutes);
                        _saveSilenceSetting(
                          () => _prefs.setInt(
                            'prayer_silence_${key}_before_minutes',
                            minutes,
                          ),
                        );
                      },
                    ),
                    CompactMinutesPickerWidget(
                      prefix: 'بعد بـ',
                      initialValue:
                          _silencePrayerAfter[key] ?? _silenceAfterMinutes,
                      min: 0,
                      max: 180,
                      step: 5,
                      goldColor: _gold,
                      onChanged: (minutes) {
                        setState(() => _silencePrayerAfter[key] = minutes);
                        _saveSilenceSetting(
                          () => _prefs.setInt(
                            'prayer_silence_${key}_after_minutes',
                            minutes,
                          ),
                        );
                      },
                    ),
                  ],
                ),
            ],
            Divider(height: 18.h),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'رمضان: إطالة صمت العشاء (التراويح)',
                    style: TextStyle(
                      fontFamily: AppConsts.cairo,
                      fontSize: 12.sp,
                      color: textColor,
                    ),
                  ),
                ),
                MetallicSwitch(
                  value: _silenceRamadanEnabled,
                  onChanged: (enabled) {
                    setState(() => _silenceRamadanEnabled = enabled);
                    _saveSilenceSetting(
                      () => _prefs.setBool(
                        'prayer_silence_ramadan_enabled',
                        enabled,
                      ),
                    );
                  },
                ),
              ],
            ),
            if (_silenceRamadanEnabled) ...[
              // Case 9: whole-night qiyam — silence Isha/Taraweeh all
              // the way to Fajr, or pick a duration with no 4h cap.
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'لحد الفجر (قيام الليل كله)',
                      style: TextStyle(
                        fontFamily: AppConsts.cairo,
                        fontSize: 12.sp,
                        color: textColor,
                      ),
                    ),
                  ),
                  MetallicSwitch(
                    value: _silenceRamadanTillFajr,
                    onChanged: (enabled) {
                      setState(() => _silenceRamadanTillFajr = enabled);
                      _saveSilenceSetting(
                        () => _prefs.setBool(
                          'prayer_silence_ramadan_till_fajr',
                          enabled,
                        ),
                      );
                    },
                  ),
                ],
              ),
              if (!_silenceRamadanTillFajr)
                CompactMinutesPickerWidget(
                  prefix: 'إطالة إضافية بـ',
                  initialValue: _silenceRamadanExtraMinutes,
                  min: 0,
                  // Case 9: no cap — up to 12 hours for long qiyam.
                  max: 720,
                  step: 15,
                  goldColor: _gold,
                  onChanged: (minutes) {
                    setState(() => _silenceRamadanExtraMinutes = minutes);
                    _saveSilenceSetting(
                      () => _prefs.setInt(
                        'prayer_silence_ramadan_isha_extra_minutes',
                        minutes,
                      ),
                    );
                  },
                ),
            ],
            Row(
              children: [
                Expanded(
                  child: Text(
                    'المناسبات (العيدان وعرفة وعاشوراء): إطالة صمت الفجر',
                    style: TextStyle(
                      fontFamily: AppConsts.cairo,
                      fontSize: 12.sp,
                      color: textColor,
                    ),
                  ),
                ),
                MetallicSwitch(
                  value: _silenceOccasionsEnabled,
                  onChanged: (enabled) {
                    setState(() => _silenceOccasionsEnabled = enabled);
                    _saveSilenceSetting(
                      () => _prefs.setBool(
                        'prayer_silence_occasions_enabled',
                        enabled,
                      ),
                    );
                  },
                ),
              ],
            ),
            if (_silenceOccasionsEnabled)
              CompactMinutesPickerWidget(
                prefix: 'إطالة إضافية بـ',
                initialValue: _silenceOccasionsExtraMinutes,
                min: 0,
                max: 240,
                step: 15,
                goldColor: _gold,
                onChanged: (minutes) {
                  setState(() => _silenceOccasionsExtraMinutes = minutes);
                  _saveSilenceSetting(
                    () => _prefs.setInt(
                      'prayer_silence_occasions_extra_minutes',
                      minutes,
                    ),
                  );
                },
              ),
            Text(
              'رمضان والمناسبات يتبعان نظام التاريخ الهجري المختار (دار الإفتاء في النظام المصري).',
              textDirection: TextDirection.rtl,
              style: TextStyle(
                fontFamily: AppConsts.cairo,
                fontSize: 10.sp,
                color: isDark ? AppTokens.cFF7D6A45 : AppTokens.grey600,
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildPrayerCards() {
    const prayers = [
      ('Fajr', 'الفجر', Icons.brightness_3_outlined),
      ('Dhuhr', 'الظهر', Icons.wb_sunny_outlined),
      ('Jumuah', 'الجمعة', Icons.group_outlined),
      ('Asr', 'العصر', Icons.brightness_5_outlined),
      ('Maghrib', 'المغرب', Icons.nights_stay_outlined),
      ('Isha', 'العشاء', Icons.dark_mode_outlined),
    ];
    return prayers
        .map((p) => _buildSinglePrayerCard(p.$1, p.$2, p.$3))
        .toList();
  }

  Widget _buildSinglePrayerCard(String key, String name, IconData icon) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? AppTokens.white : AppTokens.black87;
    final divColor = isDark
        ? AppTokens.goldBright.withValues(alpha: 0.3)
        : AppTokens.greyMaterial.withAlpha(30);
    final preEnabled = _preMode[key] != 'none';
    final iqamaEnabled = _iqamaMode[key] != 'none';
    final adhanEnabled = _adhanMode[key] != 'none';
    final preMins = _fardMinutes[key] ?? 15;
    final iqamaMins = _iqamaMinutes[key] ?? 15;

    return GoldCard(
      margin: EdgeInsets.only(bottom: 10.h),
      borderRadius: BorderRadius.circular(14.r),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 10.h),
            child: Row(
              children: [
                Icon(icon, color: context.goldText, size: 18.sp),
                SizedBox(width: 8.w),
                Text(
                  name,
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    fontWeight: FontWeight.bold,
                    fontSize: 14.sp,
                    color: textColor,
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1.h, color: divColor),

          // ─ قبل ─
          _notifSubRow(
            label: 'قبل الأذان',
            icon: Icons.alarm_outlined,
            mode: _preMode[key]!,
            soundName:
                _prefs.getString('pre_sound_$key') ??
                'pre_${key.toLowerCase()}',
            onSoundTap: () => _openNonAdhanSoundPicker(
              'pre_sound_$key',
              'صوت تنبيه قبل الأذان',
              'pre_${key.toLowerCase()}',
              'تنبيه قبل $name',
            ),
            textColor: textColor,
            onModeChanged: (v) {
              setState(() {
                _preMode[key] = v;
                _fardEnabled[key] = v != 'none';
              });
              _savePrayerMode('pre_mode_$key', 'notif_pre_$key', v);
            },
          ),
          if (preEnabled)
            Padding(
              padding: EdgeInsets.only(left: 14.w, right: 14.w, bottom: 10.h),
              child: CompactMinutesPickerWidget(
                prefix: 'قبل الأذان بـ',
                initialValue: preMins,
                min: 1,
                max: 60,
                step: 1,
                goldColor: _gold,
                onChanged: (v) {
                  _fardMinutes[key] = v;
                  _prefs.setInt('time_pre_$key', v);
                  PrayerService().scheduleNotificationsDebounced();
                },
              ),
            ),
          Divider(height: 1.h, color: divColor),

          // ─ أذان ─
          _notifSubRow(
            label: 'الأذان',
            icon: Icons.surround_sound_outlined,
            mode: _adhanMode[key]!,
            soundName:
                _prefs.getString('adhan_sound_$key') ??
                (_prefs.getString('adhan_muezzin_id') ?? 'nafis'),
            onSoundTap: () =>
                _openSoundPicker('adhan_sound_$key', 'صوت الأذان'),
            textColor: textColor,
            onModeChanged: (v) {
              setState(() => _adhanMode[key] = v);
              _savePrayerMode(
                'adhan_mode_$key',
                'notif_prayer_${key.toLowerCase()}',
                v,
              );
            },
          ),
          if (adhanEnabled)
            Padding(
              padding: EdgeInsets.only(left: 14.w, right: 14.w, bottom: 10.h),
              child: CompactMinutesPickerWidget(
                prefix: 'تعديل الوقت (دقيقة)',
                initialValue: _adjustments[key] ?? 0,
                min: -60,
                max: 60,
                step: 1,
                goldColor: _gold,
                onChanged: (v) {
                  _adjustments[key] = v;
                  _hasChanges = true;
                  PrayerService().saveAdjustment(key, v);
                },
              ),
            ),
          Divider(height: 1.h, color: divColor),

          // ─ إقامة ─
          _notifSubRow(
            label: 'الإقامة',
            icon: Icons.timer_outlined,
            mode: _iqamaMode[key]!,
            soundName: _prefs.getString('iqama_sound_$key') ?? 'iqama',
            onSoundTap: () => _openNonAdhanSoundPicker(
              'iqama_sound_$key',
              'صوت الإقامة',
              'iqama',
              'الإقامة',
            ),
            textColor: textColor,
            onModeChanged: (v) {
              setState(() => _iqamaMode[key] = v);
              _savePrayerMode('iqama_mode_$key', 'iqama_enabled_$key', v);
            },
          ),
          if (iqamaEnabled)
            Padding(
              padding: EdgeInsets.only(left: 14.w, right: 14.w, bottom: 10.h),
              child: CompactMinutesPickerWidget(
                prefix: 'بعد الأذان بـ',
                initialValue: iqamaMins,
                min: 1,
                max: 60,
                step: 1,
                goldColor: _gold,
                onChanged: (v) {
                  _iqamaMinutes[key] = v;
                  _prefs.setInt('iqama_minutes_$key', v);
                  PrayerService().scheduleNotificationsDebounced();
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _notifSubRow({
    required String label,
    required IconData icon,
    required String mode,
    required Color textColor,
    String? soundName,
    VoidCallback? onSoundTap,
    required Function(String) onModeChanged,
  }) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 8.h),
      child: Column(
        children: [
          Row(
            children: [
              Icon(
                icon,
                size: 16.sp,
                color: (Theme.of(context).brightness == Brightness.dark
                    ? AppTokens.goldCream
                    : AppTokens.goldOnLight),
              ),
              SizedBox(width: 8.w),
              Text(
                label,
                style: TextStyle(
                  fontFamily: AppConsts.cairo,
                  fontSize: 13.sp,
                  color: textColor,
                ),
              ),
              const Spacer(),
              _modeToggle(mode, onModeChanged),
            ],
          ),
          if (mode != 'none' && soundName != null) ...[
            SizedBox(height: 4.h),
            InkWell(
              onTap: onSoundTap,
              child: Row(
                children: [
                  SizedBox(width: 24.w),
                  Icon(Icons.audiotrack, size: 12.sp, color: context.goldText),
                  SizedBox(width: 4.w),
                  Expanded(
                    child: Text(
                      _soundDisplayName(soundName),
                      style: TextStyle(
                        fontFamily: AppConsts.cairo,
                        fontSize: 11.sp,
                        color: context.goldText,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _modeToggle(String currentMode, Function(String) onChanged) {
    return Container(
      padding: EdgeInsets.all(2.w),
      decoration: BoxDecoration(
        color: Theme.of(context).brightness == Brightness.dark
            ? AppTokens.white10
            : AppTokens.greyMaterial.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20.r),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _modeIconBtn(
            Icons.volume_up,
            'sound',
            currentMode,
            context.goldText,
            onChanged,
          ),
          _modeIconBtn(
            Icons.notifications_outlined,
            'silent_notif',
            currentMode,
            AppTokens.blueGrey,
            onChanged,
          ),
          _modeIconBtn(
            Icons.block_outlined,
            'none',
            currentMode,
            context.redText,
            onChanged,
          ),
        ],
      ),
    );
  }

  Widget _modeIconBtn(
    IconData icon,
    String val,
    String currentMode,
    Color activeColor,
    Function(String) onChanged,
  ) {
    final isActive = val == currentMode;
    return InkWell(
      onTap: () => onChanged(val),
      borderRadius: BorderRadius.circular(20.r),
      child: Container(
        padding: EdgeInsets.all(6.w),
        decoration: BoxDecoration(
          color: isActive
              ? activeColor.withValues(alpha: 0.2)
              : AppTokens.transparent,
          shape: BoxShape.circle,
        ),
        child: Icon(
          icon,
          size: 16.sp,
          color: isActive ? activeColor : AppTokens.cFF7D6A45,
        ),
      ),
    );
  }

  Widget _modeLegend(IconData icon, String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14.sp, color: color),
        SizedBox(width: 4.w),
        Text(
          label,
          style: TextStyle(
            fontFamily: AppConsts.cairo,
            fontSize: 11.sp,
            color: (Theme.of(context).brightness == Brightness.dark
                ? AppTokens.goldCream
                : AppTokens.goldOnLight),
          ),
        ),
      ],
    );
  }
}

class CompactMinutesPickerWidget extends StatefulWidget {
  final String prefix;
  final int initialValue;
  final int min;
  final int max;
  final int step;
  final Color goldColor;
  final ValueChanged<int> onChanged;

  const CompactMinutesPickerWidget({
    super.key,
    required this.prefix,
    required this.initialValue,
    required this.min,
    required this.max,
    required this.step,
    required this.goldColor,
    required this.onChanged,
  });

  @override
  State<CompactMinutesPickerWidget> createState() =>
      _CompactMinutesPickerWidgetState();
}

class _CompactMinutesPickerWidgetState
    extends State<CompactMinutesPickerWidget> {
  late int _val;

  @override
  void initState() {
    super.initState();
    _val = widget.initialValue;
  }

  @override
  void didUpdateWidget(covariant CompactMinutesPickerWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialValue != widget.initialValue) {
      _val = widget.initialValue;
    }
  }

  @override
  Widget build(BuildContext context) {
    return GoldCard(
      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 4.h),
      borderRadius: BorderRadius.circular(8.r),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.prefix,
            style: TextStyle(
              fontFamily: AppConsts.cairo,
              fontSize: 12.sp,
              color: (Theme.of(context).brightness == Brightness.dark
                  ? AppTokens.goldCream
                  : AppTokens.goldOnLight),
            ),
          ),
          const Spacer(),
          InkWell(
            onTap: () {
              if (_val > widget.min) {
                setState(() => _val -= widget.step);
                widget.onChanged(_val);
              }
            },
            child: Icon(
              Icons.remove_circle_outline,
              color: widget.goldColor,
              size: 20.sp,
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 8.w),
            child: Text(
              '$_val دق',
              style: TextStyle(
                fontFamily: AppConsts.cairo,
                fontSize: 13.sp,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          InkWell(
            onTap: () {
              if (_val < widget.max) {
                setState(() => _val += widget.step);
                widget.onChanged(_val);
              }
            },
            child: Icon(
              Icons.add_circle_outline,
              color: widget.goldColor,
              size: 20.sp,
            ),
          ),
        ],
      ),
    );
  }
}
