import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';
import 'package:ibad_al_rahmann/core/theme/app_tokens.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_switch.dart';
import 'package:ibad_al_rahmann/core/widgets/timing_edit_session_mixin.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';

import 'compact_minutes_picker.dart';

const prayerSilencePrayers = [
  ('fajr', 'الفجر'),
  ('dhuhr', 'الظهر'),
  ('asr', 'العصر'),
  ('maghrib', 'المغرب'),
  ('isha', 'العشاء'),
];

/// Optional split page for users who want a different silence window per
/// prayer. The main prayer-silence card stays one base field for all
/// prayers; this page writes the same long-standing per-prayer keys, so
/// existing settings migrate unchanged. A prayer with no explicit keys
/// follows the base field, and "استخدام الأساسي" removes its overrides.
class PrayerSilencePerPrayerScreen extends StatefulWidget {
  const PrayerSilencePerPrayerScreen({super.key});

  @override
  State<PrayerSilencePerPrayerScreen> createState() =>
      _PrayerSilencePerPrayerScreenState();
}

class _PrayerSilencePerPrayerScreenState
    extends State<PrayerSilencePerPrayerScreen>
    with TimingEditSessionMixin<PrayerSilencePerPrayerScreen> {
  late final _prefs = CacheHelper.prefs;
  late int _baseBefore;
  late int _baseAfter;
  final Map<String, bool> _enabled = {};
  final Map<String, int> _before = {};
  final Map<String, int> _after = {};

  @override
  void initState() {
    super.initState();
    _baseBefore = _prefs.getInt('prayer_silence_before_minutes') ?? 5;
    _baseAfter = _prefs.getInt('prayer_silence_after_minutes') ?? 30;
    for (final (key, _) in prayerSilencePrayers) {
      _enabled[key] = _prefs.getBool('prayer_silence_${key}_enabled') ?? true;
      _before[key] =
          _prefs.getInt('prayer_silence_${key}_before_minutes') ?? _baseBefore;
      _after[key] =
          _prefs.getInt('prayer_silence_${key}_after_minutes') ?? _baseAfter;
    }
  }

  bool _hasOverride(String key) =>
      _prefs.containsKey('prayer_silence_${key}_enabled') ||
      _prefs.containsKey('prayer_silence_${key}_before_minutes') ||
      _prefs.containsKey('prayer_silence_${key}_after_minutes');

  Future<void> _save(Future<void> Function() write) async {
    await write();
    // Session page: no native rebuild per tap; leaving the page
    // saves once and shows the saving state.
    PrayerService().scheduleNotificationsDebounced(
      reason: 'prayer_silence_per_prayer',
    );
  }

  Future<void> _useBase(String key) async {
    setState(() {
      _enabled[key] = true;
      _before[key] = _baseBefore;
      _after[key] = _baseAfter;
    });
    await _save(() async {
      await _prefs.remove('prayer_silence_${key}_enabled');
      await _prefs.remove('prayer_silence_${key}_before_minutes');
      await _prefs.remove('prayer_silence_${key}_after_minutes');
    });
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? AppTokens.white : AppTokens.black87;
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'تقسيم الصامت لكل صلاة',
          style: TextStyle(fontFamily: AppConsts.expoArabic),
        ),
        centerTitle: true,
      ),
      body: ListView(
        padding: EdgeInsets.all(16.w),
        children: [
          Text(
            'الأساسي لكل الصلوات: قبل الأذان بـ$_baseBefore دقائق '
            'وبعده بـ$_baseAfter دقيقة. عدّل هنا بس لو عايز صلاة مختلفة.',
            textDirection: TextDirection.rtl,
            style: TextStyle(
              fontFamily: AppConsts.cairo,
              fontSize: 12.sp,
              height: 1.5,
              color: textColor,
            ),
          ),
          SizedBox(height: 14.h),
          for (final (key, name) in prayerSilencePrayers) ...[
            GoldCard(
              padding: EdgeInsets.all(14.w),
              borderRadius: BorderRadius.circular(14.r),
              emphasized: _hasOverride(key),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          name,
                          style: TextStyle(
                            fontFamily: AppConsts.expoArabic,
                            fontSize: 14.sp,
                            fontWeight: FontWeight.bold,
                            color: textColor,
                          ),
                        ),
                      ),
                      if (_hasOverride(key))
                        TextButton(
                          onPressed: () => _useBase(key),
                          child: const Text('استخدام الأساسي'),
                        ),
                      MetallicSwitch(
                        value: _enabled[key] ?? true,
                        onChanged: (enabled) {
                          setState(() => _enabled[key] = enabled);
                          _save(
                            () => _prefs.setBool(
                              'prayer_silence_${key}_enabled',
                              enabled,
                            ),
                          ).then((_) {
                            if (mounted) setState(() {});
                          });
                        },
                      ),
                    ],
                  ),
                  if (_enabled[key] ?? true) ...[
                    SizedBox(height: 8.h),
                    Wrap(
                      spacing: 8.w,
                      runSpacing: 6.h,
                      children: [
                        CompactMinutesPickerWidget(
                          prefix: 'قبل بـ',
                          initialValue: _before[key] ?? _baseBefore,
                          min: 0,
                          max: 180,
                          step: 5,
                          goldColor: AppTokens.goldBright,
                          onChanged: (minutes) {
                            setState(() => _before[key] = minutes);
                            _save(
                              () => _prefs.setInt(
                                'prayer_silence_${key}_before_minutes',
                                minutes,
                              ),
                            ).then((_) {
                              if (mounted) setState(() {});
                            });
                          },
                        ),
                        CompactMinutesPickerWidget(
                          prefix: 'بعد بـ',
                          initialValue: _after[key] ?? _baseAfter,
                          min: 0,
                          max: 180,
                          step: 5,
                          goldColor: AppTokens.goldBright,
                          onChanged: (minutes) {
                            setState(() => _after[key] = minutes);
                            _save(
                              () => _prefs.setInt(
                                'prayer_silence_${key}_after_minutes',
                                minutes,
                              ),
                            ).then((_) {
                              if (mounted) setState(() {});
                            });
                          },
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            SizedBox(height: 10.h),
          ],
        ],
      ),
    );
  }
}

/// Ramadan Taraweeh silence, shown inside the standalone Ramadan screen itself
/// (not in the bottom bar), rather than the main prayer-silence card. Same preference keys as before, so
/// an existing Taraweeh setting carries over with no migration.
class TaraweehSilenceCard extends StatefulWidget {
  const TaraweehSilenceCard({super.key});

  @override
  State<TaraweehSilenceCard> createState() => _TaraweehSilenceCardState();
}

class _TaraweehSilenceCardState extends State<TaraweehSilenceCard> {
  late final _prefs = CacheHelper.prefs;
  late bool _enabled;
  late bool _tillFajr;
  late int _extraMinutes;

  @override
  void initState() {
    super.initState();
    _enabled = _prefs.getBool('prayer_silence_ramadan_enabled') ?? false;
    _tillFajr = _prefs.getBool('prayer_silence_ramadan_till_fajr') ?? false;
    _extraMinutes =
        _prefs.getInt('prayer_silence_ramadan_isha_extra_minutes') ?? 60;
  }

  Future<void> _save(Future<void> Function() write) async {
    await write();
    // Debounced forced rebuild: old silence boundaries are
    // replaced and the new window applies from the next prayer.
    PrayerService().scheduleNotificationsDebounced(reason: 'taraweeh_silence');
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? AppTokens.white : AppTokens.black87;
    final mainSilenceEnabled =
        _prefs.getBool('prayer_silence_enabled') ?? false;
    return GoldCard(
      padding: EdgeInsets.all(14.w),
      borderRadius: BorderRadius.circular(14.r),
      emphasized: _enabled,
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
                  'إطالة صمت العشاء (التراويح)',
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    fontSize: 14.sp,
                    fontWeight: FontWeight.bold,
                    color: textColor,
                  ),
                ),
              ),
              MetallicSwitch(
                value: _enabled,
                onChanged: (enabled) {
                  setState(() => _enabled = enabled);
                  _save(
                    () => _prefs.setBool(
                      'prayer_silence_ramadan_enabled',
                      enabled,
                    ),
                  );
                },
              ),
            ],
          ),
          Text(
            mainSilenceEnabled
                ? 'في رمضان يمتد صامت العشاء للتراويح، ويتبع نظام التاريخ '
                      'الهجري المختار (دار الإفتاء في النظام المصري).'
                : 'فعّل «الصامت حول الصلاة» الأول عشان إطالة التراويح تشتغل. '
                      'إعدادك هنا محفوظ زي ما هو.',
            textDirection: TextDirection.rtl,
            style: TextStyle(
              fontFamily: AppConsts.cairo,
              fontSize: 11.sp,
              height: 1.45,
              color: isDark ? AppTokens.mutedGold : AppTokens.mutedOnLight,
            ),
          ),
          if (_enabled) ...[
            Divider(height: 18.h),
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
                  value: _tillFajr,
                  onChanged: (enabled) {
                    setState(() => _tillFajr = enabled);
                    _save(
                      () => _prefs.setBool(
                        'prayer_silence_ramadan_till_fajr',
                        enabled,
                      ),
                    );
                  },
                ),
              ],
            ),
            if (!_tillFajr) ...[
              SizedBox(height: 8.h),
              CompactMinutesPickerWidget(
                prefix: 'إطالة إضافية بـ',
                initialValue: _extraMinutes,
                min: 0,
                // Case 9: no cap — up to 12 hours for long qiyam.
                max: 720,
                step: 15,
                goldColor: AppTokens.goldBright,
                onChanged: (minutes) {
                  setState(() => _extraMinutes = minutes);
                  _save(
                    () => _prefs.setInt(
                      'prayer_silence_ramadan_isha_extra_minutes',
                      minutes,
                    ),
                  );
                },
              ),
            ],
          ],
        ],
      ),
    );
  }
}
