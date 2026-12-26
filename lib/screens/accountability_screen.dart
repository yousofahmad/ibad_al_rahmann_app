import 'dart:async';
import '../core/theme/app_tokens.dart';

import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ibad_al_rahmann/features/wird/bloc/khatma_cubit.dart';
import 'package:ibad_al_rahmann/features/wird/ui/isolated_wird_screen.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/core/helpers/islamic_day.dart';
import 'package:ibad_al_rahmann/core/helpers/prayer_day_helper.dart';
import 'package:ibad_al_rahmann/core/helpers/prayer_focus_helpers.dart';
import 'package:ibad_al_rahmann/widgets/app_skeleton.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';

import 'stats_screen.dart';
import '../services/daily_tracker_service.dart';

// To access scaffoldMessengerKey
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/int_extensions.dart';
import 'package:ibad_al_rahmann/features/accountability/accountability_prayer_status.dart';
import 'package:ibad_al_rahmann/services/app_route_observer.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';

class AccountabilityScreen extends StatefulWidget {
  const AccountabilityScreen({super.key});

  @override
  State<AccountabilityScreen> createState() => _AccountabilityScreenState();
}

class _AccountabilityScreenState extends State<AccountabilityScreen>
    with WidgetsBindingObserver, RouteAware {
  bool _isPrayerPast(String prayerName) {
    // Due times are the active cycle day's (before Fajr: yesterday's), so
    // at 03:00 last night's Isha still counts as due (P2-3).
    final times = PrayerDayHelper.getActiveCyclePrayerTimes();
    return AccountabilityPrayerStatus.isPast(prayerName, times);
  }

  final List<String> _defaultPrayers = [
    'الفجر',
    'الظهر',
    'العصر',
    'المغرب',
    'العشاء',
    'الضحى',
    'القيام',
    'السنن',
  ];

  final List<String> _defaultQuran = [
    'ورد التلاوة',
    'حفظ جديد',
    'مراجعة',
    'سماع قرآن',
  ];

  final List<String> _defaultAzkar = [
    'أذكار الصباح',
    'أذكار المساء',
    'أذكار النوم',
    'أذكار الصلاة',
  ];

  final List<String> _defaultGoodDeeds = [
    'بر الوالدين',
    'صدقة',
    'صلة رحم',
    'إطعام مسكين',
    'زيارة مريض',
    'طلب علم',
  ];

  final Map<String, bool> _prayers = {};
  final Map<String, bool> _quran = {};
  final Map<String, bool> _azkar = {};
  final Map<String, bool> _goodDeeds = {};
  final Map<String, bool> _dynamicWirds = {};
  // صلاتي status per obligatory prayer ('ontime'/'late'), for the
  // checkmark colour meaning: green في وقتها, orange متأخراً.
  final Map<String, String> _prayerStatuses = {};

  bool _isLoading = true;
  bool _isKahfDone = false;
  // Proposal #4: the Kahf checkbox shows for the whole Kahf window
  // (Thu after Maghrib → Fri before Maghrib), not civil-Friday-only.
  bool _isKahfTime = false;
  int _salawatCount = 0;
  // Proposal #5: yesterday's final Salawat count, shown next to today's
  // counter (display-only — the counter itself is untouched).
  int _yesterdaySalawatCount = 0;

  double _todayTotalScore = 0.0;
  double _todayPrayerScore = 0.0;
  double _todayQuranScore = 0.0;
  double _todayAzkarScore = 0.0;
  double _todayDeedsScore = 0.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadDailyProgress();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic>) {
      appRouteObserver.subscribe(this, route);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    appRouteObserver.unsubscribe(this);
    super.dispose();
  }

  @override
  void didPopNext() {
    unawaited(_loadDailyProgress());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadDailyProgress();
    }
  }

  void _initSectionItems(
    SharedPreferences prefs,
    String storageKey,
    List<String> defaultList,
    Map<String, bool> targetMap,
  ) {
    final custom = prefs.getStringList('custom_items_$storageKey') ?? [];
    final deleted = (prefs.getStringList('deleted_items_$storageKey') ?? [])
        .toSet();
    final items = [
      ...defaultList.where((e) => !deleted.contains(e)),
      ...custom.where((e) => !deleted.contains(e)),
    ];
    targetMap.clear();
    for (var item in items) {
      targetMap[item] = false;
    }
  }

  // 🔥 دالة تحميل البيانات المحفوظة لليوم الحالي 🔥
  Future<void> _loadDailyProgress() async {
    final prefs = CacheHelper.prefs;
    await prefs.reload();

    // ✅ التأكد من تهيئة بيانات اليوم وعمل Reset لو يوم جديد
    await DailyTrackerService.initStatsForToday();

    await prefs.reload();

    // تهيئة القوائم بالبنود الافتراضية والمخصصة
    _initSectionItems(prefs, 'temp_prayers', _defaultPrayers, _prayers);
    _initSectionItems(prefs, 'temp_quran', _defaultQuran, _quran);
    _initSectionItems(prefs, 'temp_azkar', _defaultAzkar, _azkar);
    _initSectionItems(prefs, 'temp_deeds', _defaultGoodDeeds, _goodDeeds);

    // ✅ استرجاع العلامات التي علمناها لليوم الحالي
    _loadMapFromPrefs(prefs, 'temp_prayers', _prayers);
    _loadMapFromPrefs(prefs, 'temp_quran', _quran);
    _loadMapFromPrefs(prefs, 'temp_azkar', _azkar);
    _loadMapFromPrefs(prefs, 'temp_deeds', _goodDeeds);

    // ✅ دمج الصلوات المسجلة في صلاتي (Prayer Focus) لليوم الحالي / الدورة النشطة
    final todayKey = await IslamicDay.todayKey();
    final activeKey = PrayerDayHelper.getActivePrayerCycleDate();
    final focusLogRaw =
        prefs.getString('prayer_focus_log_$activeKey') ??
        prefs.getString('prayer_focus_log_$todayKey');
    if (focusLogRaw != null) {
      try {
        final Map<String, dynamic> focusMap = json.decode(focusLogRaw);
        AccountabilityPrayerStatus.applyFocusLog(_prayers, focusMap);
        _prayerStatuses.clear();
        focusMap.forEach((name, entry) {
          if (entry is Map && entry['status'] is String) {
            _prayerStatuses[name] = entry['status'] as String;
          }
        });
        await prefs.setString('temp_prayers', json.encode(_prayers));
      } catch (_) {}
    }

    // Load Azkar from Service + Prefs
    if (_azkar.containsKey('أذكار الصباح')) {
      final done = await DailyTrackerService.isDone('morning_azkar');
      if (done) _azkar['أذكار الصباح'] = true;
    }
    if (_azkar.containsKey('أذكار المساء')) {
      final done = await DailyTrackerService.isDone('evening_azkar');
      if (done) _azkar['أذكار المساء'] = true;
    }
    if (_azkar.containsKey('أذكار الصلاة')) {
      final done = await DailyTrackerService.isDone('prayer_azkar');
      if (done) _azkar['أذكار الصلاة'] = true;
    }

    // Load others from manual prefs if exists
    String? jsonStr = prefs.getString('temp_azkar');
    if (jsonStr != null) {
      Map<String, dynamic> decoded = json.decode(jsonStr);
      decoded.forEach((k, v) {
        if (_azkar.containsKey(k) && v is bool) {
          _azkar[k] = v;
        }
      });
    }

    if (mounted) {
      // Load Kahf (Kahf window, proposal #4) and Wird tracking
      _isKahfTime = PrayerService.showKahfCheckbox(
        kahfTime: PrayerService().isKahfTimeOrNull(),
        now: DateTime.now(),
      );
      if (_isKahfTime) {
        _isKahfDone = await DailyTrackerService.isKahfDone();
      }
      _salawatCount = prefs.getInt('salawat_count_$activeKey') ?? 0;
      // Proposal #5: yesterday's final count (the previous cycle day's
      // key) for the carry-over display next to today's counter.
      _yesterdaySalawatCount =
          prefs.getInt(
            'salawat_count_${PrayerFocusHelpers.previousDayKey(activeKey)}',
          ) ??
          0;

      await _refreshDynamicWirds();
      // A wird completed in the Mushaf reflects on the manual item too.
      if (_dynamicWirds.values.any((done) => done) &&
          _quran.containsKey('ورد التلاوة')) {
        _quran['ورد التلاوة'] = true;
        await prefs.setString('temp_quran', json.encode(_quran));
      }
      await _saveStatsSilent();

      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _refreshDynamicWirds() async {
    _dynamicWirds.clear();
    // Wirds recorded outside this screen live in prefs; merge them first
    // so they show even before the KhatmaCubit finishes loading.
    _dynamicWirds.addAll(DailyTrackerService.wirdDoneFlagsForDay());
    final khatmaState = context.read<KhatmaCubit>().state;
    if (khatmaState is KhatmaLoaded) {
      for (final k in khatmaState.khatmas) {
        final label = k.accountabilityLabel.isNotEmpty
            ? k.accountabilityLabel
            : 'ورد التلاوة';
        if (k.notificationType == 'prayer') {
          for (final p in ['الفجر', 'الظهر', 'العصر', 'المغرب', 'العشاء']) {
            final key = '$label - $p';
            _dynamicWirds[key] = await DailyTrackerService.isWirdDone(key);
          }
        } else {
          _dynamicWirds[label] = await DailyTrackerService.isWirdDone(label);
        }
      }
    }
  }

  Future<void> _updateSalawatCount(int newCount) async {
    if (newCount < 0) newCount = 0;
    setState(() {
      _salawatCount = newCount;
    });
    final prefs = CacheHelper.prefs;
    // Rule 26 (D1): the Salawat counter is keyed by the active (Fajr) day,
    // so it no longer resets at Maghrib (P2-7).
    final activeKey = PrayerDayHelper.getActivePrayerCycleDate();
    await prefs.setInt('salawat_count_$activeKey', newCount);
  }

  // دالة مساعدة لفك تشفير الماب المحفوظة
  void _loadMapFromPrefs(
    SharedPreferences prefs,
    String key,
    Map<String, bool> targetMap,
  ) {
    String? jsonStr = prefs.getString(key);
    if (jsonStr != null) {
      Map<String, dynamic> decoded = json.decode(jsonStr);
      decoded.forEach((k, v) {
        String actualKey = k;
        if (k == 'الجمعة' && targetMap.containsKey('الظهر')) {
          actualKey = 'الظهر';
        }
        if (targetMap.containsKey(actualKey) && v is bool) {
          targetMap[actualKey] = v;
        }
      });
    }
  }

  // 🔥 دالة الحفظ اللحظي (عشان لما تعلم ومتقفلش يفضل محفوظ) 🔥
  Future<void> _updateStateAndSave(
    Map<String, bool> map,
    String key,
    String itemKey,
    bool value,
  ) async {
    // D4 (hard block, obligatory prayers only): a prayer whose time has
    // not arrived in the active cycle cannot be ticked — refuse and record
    // nothing. Unchecking is always allowed.
    if (value &&
        key == 'temp_prayers' &&
        AccountabilityPrayerStatus.isObligatoryPrayer(itemKey) &&
        !PrayerDayHelper.hasPrayerTimeArrived(itemKey)) {
      GoldToast.show(context, 'لم يحن وقتها بعد');
      return;
    }

    // Yousef 2026-12-22: recording an obligatory prayer here asks
    // في وقتها ولا متأخراً (he may be recording it late) and the
    // choice is what صلاتي saves. Dismissing records nothing.
    String? chosenStatus;
    if (value &&
        key == 'temp_prayers' &&
        AccountabilityPrayerStatus.isObligatoryPrayer(itemKey)) {
      final onTime = await GoldPopup.show<bool>(
        context,
        title: 'سجلت $itemKey؟',
        message: 'صليتها في وقتها ولا متأخر؟',
        variant: GoldPopupVariant.confirm,
        icon: Icons.mosque_rounded,
        primaryLabel: 'في وقتها',
        secondaryLabel: 'متأخراً',
      );
      if (onTime == null || !mounted) return;
      chosenStatus = onTime ? 'ontime' : 'late';
    }

    setState(() {
      map[itemKey] = value;
      if (chosenStatus != null) {
        _prayerStatuses[itemKey] = chosenStatus;
      } else if (!value) {
        _prayerStatuses.remove(itemKey);
      }
    });

    final prefs = CacheHelper.prefs;
    await prefs.setString(key, json.encode(map));

    // Rule 15: If checking/unchecking prayers, write back to prayer_focus_log_$dateKey
    if (key == 'temp_prayers') {
      final dateKey = PrayerDayHelper.getPrayerDateKey(itemKey);
      final logKey = 'prayer_focus_log_$dateKey';
      final existing = prefs.getString(logKey);
      Map<String, dynamic> focusMap = {};
      if (existing != null) {
        try {
          focusMap = json.decode(existing) as Map<String, dynamic>;
        } catch (_) {}
      }
      if (value) {
        // Only the five obligatory prayers go into the focus log, with
        // the status Yousef chose in the popup (في وقتها/متأخراً).
        // الضحى/القيام/السنن stay in temp_prayers only — readers only
        // look at the 5 prayers.
        if (AccountabilityPrayerStatus.isObligatoryPrayer(itemKey)) {
          final prayerTime = PrayerDayHelper.scheduledTimeOf(itemKey);
          final status =
              chosenStatus ??
              (prayerTime == null
                  ? 'ontime'
                  : AccountabilityPrayerStatus.deriveTickStatus(
                      prayerTime,
                      windowEnd: PrayerDayHelper.windowEndOf(itemKey),
                    ));
          focusMap[itemKey] = {
            'status': status,
            'ts': DateTime.now().millisecondsSinceEpoch,
          };
        }
      } else {
        focusMap.remove(itemKey);
      }
      await prefs.setString(logKey, json.encode(focusMap));
    }

    // Sync back to the service both ways, so a manual tick/un-tick here
    // persists and reflects everywhere (and never resurrects on reload).
    if (itemKey == 'أذكار الصباح') {
      await DailyTrackerService.setDone('morning_azkar', value);
    }
    if (itemKey == 'أذكار المساء') {
      await DailyTrackerService.setDone('evening_azkar', value);
    }
    if (itemKey == 'أذكار الصلاة') {
      await DailyTrackerService.setDone('prayer_azkar', value);
    }

    // ✅ حفظ فوري للإحصائيات وحساب نسبة الإنجاز فوراً
    await _saveStatsSilent();
  }

  /// Wird/Kahf completion is never manual from حاسب نفسك (Yousef
  /// 2026-12-20): tapping explains and offers their own window, where
  /// completion is recorded by actually reading.
  Future<void> _showWirdBlockedPopup() async {
    final go = await GoldPopup.confirm(
      context,
      title: 'الورد بيتم من نافذته',
      message:
          'مينفعش تسجل الورد يدوي من هنا. افتح نافذة الورد واقرأه، '
          'وهيتسجل لوحده لما تخلصه.',
      confirmLabel: 'افتح الورد',
      cancelLabel: 'إلغاء',
      icon: Icons.auto_stories_rounded,
    );
    if (!go || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const IsolatedWirdScreen(isWirdMode: true),
      ),
    );
    if (!mounted) return;
    await _refreshDynamicWirds();
    if (_dynamicWirds.values.any((done) => done) &&
        _quran.containsKey('ورد التلاوة')) {
      _quran['ورد التلاوة'] = true;
    }
    await _saveStatsSilent();
    if (mounted) setState(() {});
  }

  Future<void> _showKahfBlockedPopup() async {
    final go = await GoldPopup.confirm(
      context,
      title: 'الكهف بتتم من نافذتها',
      message:
          'مينفعش تسجل سورة الكهف يدوي من هنا. افتح نافذة الكهف '
          'واقرأها، وهتتسجل لوحدها لما تخلصها.',
      confirmLabel: 'اقرأ الكهف',
      cancelLabel: 'إلغاء',
      icon: Icons.menu_book_rounded,
    );
    if (!go || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const IsolatedWirdScreen(isKahfMode: true),
      ),
    );
    if (!mounted) return;
    _isKahfDone = await DailyTrackerService.isKahfDone();
    await _saveStatsSilent();
    if (mounted) setState(() {});
  }

  // دالة حفظ الإحصائيات (بدون رسالة)
  Future<void> _saveStatsSilent() async {
    final pastPrayers = _prayers.keys.where((k) => _isPrayerPast(k)).toList();
    int totalPrayerItems = pastPrayers.length;
    int checkedPrayerItems = pastPrayers
        .where((k) => _prayers[k] == true)
        .length;

    double prayerScore = totalPrayerItems == 0
        ? 0.0
        : (checkedPrayerItems / totalPrayerItems) * 100.0;

    // When dynamic khatma wirds exist, the manual 'ورد التلاوة' item is
    // the same wird — excluded from the score to avoid double counting
    // (same rule as AccountabilitySyncService).
    final manualQuran = Map<String, bool>.from(_quran);
    if (_dynamicWirds.isNotEmpty) manualQuran.remove('ورد التلاوة');
    int totalQuranItems =
        manualQuran.length + _dynamicWirds.length + (_isKahfTime ? 1 : 0);
    int checkedQuranItems =
        manualQuran.values.where((e) => e).length +
        _dynamicWirds.values.where((e) => e).length +
        (_isKahfTime && _isKahfDone ? 1 : 0);
    double quranScore = totalQuranItems == 0
        ? 0.0
        : (checkedQuranItems / totalQuranItems) * 100.0;

    int totalAzkarItems = _azkar.length;
    int checkedAzkarItems = _azkar.values.where((e) => e).length;
    double azkarScore = totalAzkarItems == 0
        ? 0.0
        : (checkedAzkarItems / totalAzkarItems) * 100.0;

    int totalDeedsItems = _goodDeeds.length;
    int checkedDeedsItems = _goodDeeds.values.where((e) => e).length;
    double deedsScore = totalDeedsItems == 0
        ? 0.0
        : (checkedDeedsItems / totalDeedsItems) * 100.0;

    int totalAllItems =
        totalPrayerItems + totalQuranItems + totalAzkarItems + totalDeedsItems;
    int totalAllChecked =
        checkedPrayerItems +
        checkedQuranItems +
        checkedAzkarItems +
        checkedDeedsItems;

    double totalScore = totalAllItems == 0
        ? 0.0
        : (totalAllChecked / totalAllItems) * 100.0;

    final String dateKey = PrayerDayHelper.getActivePrayerCycleDate();
    Map<String, dynamic> dailyData = {
      'date': dateKey,
      'prayer': prayerScore,
      'quran': quranScore,
      'azkar': azkarScore,
      'deeds': deedsScore,
      'total': totalScore,
    };

    final prefs = CacheHelper.prefs;
    // Stats are written under the active (Fajr) key only (Rule 26, D1).
    await prefs.setString('stats_$dateKey', json.encode(dailyData));

    if (mounted) {
      setState(() {
        _todayTotalScore = totalScore;
        _todayPrayerScore = prayerScore;
        _todayQuranScore = quranScore;
        _todayAzkarScore = azkarScore;
        _todayDeedsScore = deedsScore;
      });
    }

    // ✅ Streak بنسبة 50%: لو الأذكار وصلت 50%+ تُحسب في الاستريك حتى لو ما اكتملت
    if (azkarScore >= 50.0) {
      final morningDone = _azkar['أذكار الصباح'] ?? false;
      final eveningDone = _azkar['أذكار المساء'] ?? false;
      if (morningDone) await DailyTrackerService.markAsDone('morning_azkar');
      if (eveningDone) await DailyTrackerService.markAsDone('evening_azkar');
    }
  }

  Future<void> _reviewOldEntry() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    DateTime? pickedDate = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(2024),
      lastDate: DateTime.now(),
    );

    if (pickedDate != null) {
      final String dateKey = DateFormat('yyyy-MM-dd').format(pickedDate);
      final String formattedKey = DateFormat('yyyy-M-d').format(pickedDate);

      final prefs = CacheHelper.prefs;
      String? jsonStr =
          prefs.getString('stats_$formattedKey') ??
          prefs.getString('stats_$dateKey');

      if (mounted) {
        if (jsonStr != null) {
          Map<String, dynamic> data = json.decode(jsonStr);
          showDialog(
            context: context,
            builder: (ctx) {
              final textColor = isDark ? AppTokens.white : AppTokens.black87;
              return AlertDialog(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20.r),
                ),
                title: Text(
                  "إنجاز يوم $dateKey",
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    fontSize: 18.sp,
                    fontWeight: FontWeight.bold,
                    color: (Theme.of(context).brightness == Brightness.dark
                        ? AppTokens.goldBright
                        : AppTokens.goldOnLight),
                  ),
                ),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildStatRow("الصلاة", data['prayer'] ?? 0, textColor),
                    _buildStatRow(
                      "القرآن الكريم",
                      data['quran'] ?? 0,
                      textColor,
                    ),
                    _buildStatRow("الأذكار", data['azkar'] ?? 0, textColor),
                    _buildStatRow("الطاعات", data['deeds'] ?? 0, textColor),
                    const Divider(color: AppTokens.goldBright),
                    _buildStatRow(
                      "المجموع الكلي",
                      data['total'] ?? 0,
                      AppTokens.goldBright,
                      isTotal: true,
                    ),
                  ],
                ),
                actions: [
                  Center(
                    child: TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: Text(
                        "إغلاق",
                        style: TextStyle(
                          fontFamily: AppConsts.expoArabic,
                          fontSize: 14.sp,
                          fontWeight: FontWeight.bold,
                          color:
                              (Theme.of(context).brightness == Brightness.dark
                              ? AppTokens.goldBright
                              : AppTokens.goldOnLight),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        } else {
          GoldToast.show(
            context,
            "لا توجد بيانات مسجلة لهذا اليوم",
            variant: GoldPopupVariant.error,
          );
        }
      }
    }
  }

  Widget _buildStatRow(
    String title,
    dynamic value,
    Color color, {
    bool isTotal = false,
  }) {
    double val = (value is double) ? value : (value as int).toDouble();
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 6.h),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: TextStyle(
              fontFamily: AppConsts.expoArabic,
              fontSize: isTotal ? 16.sp : 14.sp,
              fontWeight: isTotal ? FontWeight.bold : FontWeight.w500,
              color: color,
            ),
          ),
          Text(
            "${val.round().toArabicNums}%",
            style: TextStyle(
              fontFamily: AppConsts.expoArabic,
              fontSize: isTotal ? 16.sp : 14.sp,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  void _showEditSectionDialog(
    String sectionTitle,
    String storageKey,
    List<String> defaultList,
    Map<String, bool> dataMap,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? AppTokens.black : AppTokens.white;
    final textColor = isDark ? AppTokens.white : AppTokens.black87;
    final textController = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTokens.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          return Container(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20.h,
              top: 20.h,
              left: 20.w,
              right: 20.w,
            ),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.vertical(top: Radius.circular(25.r)),
              border: Border.all(
                color:
                    (Theme.of(context).brightness == Brightness.dark
                            ? AppTokens.goldBright
                            : AppTokens.goldOnLight)
                        .withValues(alpha: 0.4),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      "تخصيص بنود $sectionTitle",
                      style: TextStyle(
                        fontFamily: AppConsts.expoArabic,
                        fontSize: 18.sp,
                        fontWeight: FontWeight.bold,
                        color: (Theme.of(context).brightness == Brightness.dark
                            ? AppTokens.goldBright
                            : AppTokens.goldOnLight),
                      ),
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.close,
                        color: (Theme.of(context).brightness == Brightness.dark
                            ? AppTokens.goldCream
                            : AppTokens.goldOnLight),
                      ),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                SizedBox(height: 12.h),

                // حقل إضافة بند جديد
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: textController,
                        decoration: InputDecoration(
                          hintText: "أضف بنداً جديداً (مثل: ذكر، هدف...)",
                          hintStyle: TextStyle(
                            fontFamily: AppConsts.expoArabic,
                            fontSize: 13.sp,
                            color:
                                (Theme.of(context).brightness == Brightness.dark
                                ? AppTokens.goldCream
                                : AppTokens.goldOnLight),
                          ),
                          filled: true,
                          fillColor: isDark
                              ? AppTokens.black54
                              : AppTokens.grey100,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 14.w,
                            vertical: 10.h,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12.r),
                            borderSide: BorderSide.none,
                          ),
                        ),
                        style: TextStyle(
                          fontFamily: AppConsts.expoArabic,
                          fontSize: 14.sp,
                          color: textColor,
                        ),
                      ),
                    ),
                    SizedBox(width: 8.w),
                    MetallicButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTokens.goldBright,
                        foregroundColor: MetallicGold.onGold,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12.r),
                        ),
                        padding: EdgeInsets.symmetric(
                          horizontal: 14.w,
                          vertical: 12.h,
                        ),
                      ),
                      onPressed: () async {
                        final text = textController.text.trim();
                        if (text.isEmpty) return;
                        if (dataMap.containsKey(text)) {
                          GoldToast.show(context, "هذا البند موجود بالفعل");
                          return;
                        }

                        final prefs = CacheHelper.prefs;
                        final customList =
                            prefs.getStringList('custom_items_$storageKey') ??
                            [];
                        customList.add(text);
                        await prefs.setStringList(
                          'custom_items_$storageKey',
                          customList,
                        );

                        final deleted =
                            (prefs.getStringList('deleted_items_$storageKey') ??
                                    [])
                                .toSet();
                        deleted.remove(text);
                        await prefs.setStringList(
                          'deleted_items_$storageKey',
                          deleted.toList(),
                        );

                        setState(() {
                          dataMap[text] = false;
                        });
                        await prefs.setString(storageKey, json.encode(dataMap));
                        await _saveStatsSilent();

                        textController.clear();
                        setModalState(() {});
                      },
                      child: const Icon(Icons.add, color: MetallicGold.onGold),
                    ),
                  ],
                ),

                SizedBox(height: 16.h),
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: 250.h),
                  child: ListView(
                    shrinkWrap: true,
                    children: dataMap.keys.map((item) {
                      return GoldCard(
                        margin: EdgeInsets.symmetric(vertical: 4.h),
                        borderRadius: BorderRadius.circular(10.r),
                        padding: EdgeInsets.symmetric(
                          horizontal: 12.w,
                          vertical: 6.h,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              item == 'أذكار الصلاة'
                                  ? 'الأذكار بعد الصلاة'
                                  : item,
                              style: TextStyle(
                                fontFamily: AppConsts.expoArabic,
                                fontSize: 14.sp,
                                color: textColor,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            IconButton(
                              icon: Icon(
                                Icons.delete_outline,
                                color: context.redText,
                                size: 20,
                              ),
                              onPressed: () async {
                                final prefs = CacheHelper.prefs;

                                final customList =
                                    prefs.getStringList(
                                      'custom_items_$storageKey',
                                    ) ??
                                    [];
                                customList.remove(item);
                                await prefs.setStringList(
                                  'custom_items_$storageKey',
                                  customList,
                                );

                                final deleted =
                                    (prefs.getStringList(
                                              'deleted_items_$storageKey',
                                            ) ??
                                            [])
                                        .toSet();
                                deleted.add(item);
                                await prefs.setStringList(
                                  'deleted_items_$storageKey',
                                  deleted.toList(),
                                );

                                setState(() {
                                  dataMap.remove(item);
                                });
                                await prefs.setString(
                                  storageKey,
                                  json.encode(dataMap),
                                );
                                await _saveStatsSilent();

                                setModalState(() {});
                              },
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = Theme.of(context).scaffoldBackgroundColor;
    final textColor = isDark ? AppTokens.white : AppTokens.black87;

    return BlocListener<KhatmaCubit, KhatmaState>(
      listener: (context, state) async {
        await _refreshDynamicWirds();
        await _saveStatsSilent();
        if (mounted) setState(() {});
      },
      child: Scaffold(
        backgroundColor: bgColor,
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          title: const Text(
            'حاسب نفسك',
            style: TextStyle(
              fontFamily: AppConsts.expoArabic,
              fontWeight: FontWeight.bold,
              color: AppTokens.inkOnGold,
            ),
          ),
          centerTitle: true,
          iconTheme: const IconThemeData(color: AppTokens.inkOnGold),
          backgroundColor: AppTokens.transparent,
          elevation: 0,
          flexibleSpace: Container(
            decoration: BoxDecoration(
              // Full metallic-gold gradient strip (same recipe as the
              // buttons/bottom bar), not a flat pale-gold wash.
              gradient: MetallicGold.gradient(),
              borderRadius: BorderRadius.vertical(
                bottom: Radius.circular(30.r),
              ),
            ),
          ),
        ),
        body: SafeArea(
          child: _isLoading
              ? ListView.builder(
                  padding: EdgeInsets.only(top: 20.h),
                  itemCount: 5,
                  itemBuilder: (_, __) => AppSkeleton.card(height: 60.h),
                )
              : SingleChildScrollView(
                  padding: EdgeInsets.only(top: 14.h),
                  child: Column(
                    children: [
                      // الشريط العلوي (أزرار التحكم)
                      Container(
                        margin: EdgeInsets.symmetric(
                          horizontal: 20.w,
                          vertical: 6.h,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: MetallicButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppTokens.goldBright,
                                  foregroundColor: MetallicGold.onGold,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(15.r),
                                  ),
                                  elevation: 4,
                                  padding: EdgeInsets.symmetric(vertical: 12.h),
                                ),
                                onPressed: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) => const StatsScreen(),
                                    ),
                                  );
                                },
                                icon: Icon(Icons.bar_chart, size: 20.sp),
                                label: Text(
                                  "الإحصائيات",
                                  style: TextStyle(
                                    fontFamily: AppConsts.expoArabic,
                                    fontSize: 14.sp,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(width: 15.w),
                            Expanded(
                              child: MetallicOutlinedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: isDark
                                      ? AppTokens.cFF455A64
                                      : AppTokens.blueGrey,
                                  foregroundColor: MetallicGold.frameTextDark,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(15.r),
                                  ),
                                  elevation: 4,
                                  padding: EdgeInsets.symmetric(vertical: 12.h),
                                ),
                                onPressed: _reviewOldEntry,
                                icon: Icon(Icons.calendar_month, size: 20.sp),
                                label: Text(
                                  "مراجعة",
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

                      // ✅ بطاقة الإنجاز اليومي اللحظي
                      _buildDailyAchievementCard(isDark, textColor),

                      // باقي محتوى الصفحة (الـ Checkboxes)
                      Padding(
                        padding: EdgeInsets.all(16.w),
                        child: Column(
                          children: [
                            _buildSection(
                              "الصلاة",
                              "الصلاة نور وبرهان",
                              _prayers,
                              "temp_prayers",
                              _defaultPrayers,
                            ),

                            // ✅ القرآن الكريم مدمج مع الأوراد وسورة الكهف
                            _buildQuranAndWirdSection(isDark, textColor),

                            // ✅ عداد الصلاة على النبي ﷺ
                            _buildSalawatCounterCard(isDark, textColor),

                            _buildSection(
                              "الأذكار",
                              "ألا بذكر الله تطمئن القلوب",
                              _azkar,
                              "temp_azkar",
                              _defaultAzkar,
                            ),
                            _buildSection(
                              "الطاعات",
                              "وسارعوا إلى مغفرة",
                              _goodDeeds,
                              "temp_deeds",
                              _defaultGoodDeeds,
                            ),

                            SizedBox(height: 10.h),

                            // مؤشر الحفظ التلقائي
                            SizedBox(
                              width: double.infinity,
                              child: GoldCard(
                                borderRadius: BorderRadius.circular(15.r),
                                padding: EdgeInsets.symmetric(
                                  vertical: 14.h,
                                  horizontal: 16.w,
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.check_circle_outline_rounded,
                                      color: context.goldText,
                                      size: 22,
                                    ),
                                    SizedBox(width: 8.w),
                                    Text(
                                      "يتم حفظ إنجازك وسجل اليوم تلقائياً",
                                      style: TextStyle(
                                        fontFamily: AppConsts.expoArabic,
                                        fontSize: 14.sp,
                                        color:
                                            (Theme.of(context).brightness ==
                                                Brightness.dark
                                            ? AppTokens.goldBright
                                            : AppTokens.goldOnLight),
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            SizedBox(height: 20.h),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildDailyAchievementCard(bool isDark, Color textColor) {
    final progressInt = _todayTotalScore.round();

    return GoldCard(
      margin: EdgeInsets.symmetric(horizontal: 20.w, vertical: 6.h),
      borderRadius: BorderRadius.circular(20.r),
      padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
      child: Column(
        children: [
          // App-name strip: metallic-gold gradient header for the
          // daily-result card (Yousef 2026-12-25).
          Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 6.h),
            decoration: BoxDecoration(
              gradient: MetallicGold.gradient(),
              borderRadius: BorderRadius.circular(999.r),
            ),
            child: Text(
              'عباد الرحمن',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: AppConsts.expoArabic,
                fontSize: 14.sp,
                fontWeight: FontWeight.bold,
                color: AppTokens.inkOnGold,
              ),
            ),
          ),
          SizedBox(height: 12.h),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: EdgeInsets.all(8.w),
                    decoration: BoxDecoration(
                      color:
                          (Theme.of(context).brightness == Brightness.dark
                                  ? AppTokens.goldBright
                                  : AppTokens.goldOnLight)
                              .withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.emoji_events_rounded,
                      color: (Theme.of(context).brightness == Brightness.dark
                          ? AppTokens.goldBright
                          : AppTokens.goldOnLight),
                      size: 20.sp,
                    ),
                  ),
                  SizedBox(width: 10.w),
                  Text(
                    "نسبة الإنجاز اليومي",
                    style: TextStyle(
                      fontFamily: AppConsts.expoArabic,
                      fontSize: 15.sp,
                      fontWeight: FontWeight.bold,
                      color: (Theme.of(context).brightness == Brightness.dark
                          ? AppTokens.goldBright
                          : AppTokens.goldOnLight),
                    ),
                  ),
                ],
              ),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 4.h),
                decoration: BoxDecoration(
                  color:
                      (Theme.of(context).brightness == Brightness.dark
                              ? AppTokens.goldBright
                              : AppTokens.goldOnLight)
                          .withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12.r),
                  border: Border.all(
                    color:
                        (Theme.of(context).brightness == Brightness.dark
                                ? AppTokens.goldBright
                                : AppTokens.goldOnLight)
                            .withValues(alpha: 0.3),
                  ),
                ),
                child: Text(
                  "${progressInt.toArabicNums}%",
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    fontSize: 16.sp,
                    fontWeight: FontWeight.bold,
                    color: (Theme.of(context).brightness == Brightness.dark
                        ? AppTokens.goldBright
                        : AppTokens.goldOnLight),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 12.h),
          ClipRRect(
            borderRadius: BorderRadius.circular(10.r),
            child: LinearProgressIndicator(
              value: (_todayTotalScore / 100.0).clamp(0.0, 1.0),
              minHeight: 10.h,
              backgroundColor: isDark ? AppTokens.black : AppTokens.grey200,
              valueColor: AlwaysStoppedAnimation<Color>(context.goldText),
            ),
          ),
          SizedBox(height: 10.h),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildMiniScore("الصلاة", _todayPrayerScore),
              _buildMiniScore("القرآن", _todayQuranScore),
              _buildMiniScore("الأذكار", _todayAzkarScore),
              _buildMiniScore("الطاعات", _todayDeedsScore),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMiniScore(String label, double score) {
    return Column(
      children: [
        Text(
          label,
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            fontSize: 11.sp,
            color: (Theme.of(context).brightness == Brightness.dark
                ? AppTokens.goldCream
                : AppTokens.goldOnLight),
          ),
        ),
        SizedBox(height: 2.h),
        Text(
          "${score.round().toArabicNums}%",
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            fontSize: 12.sp,
            fontWeight: FontWeight.bold,
            color: (Theme.of(context).brightness == Brightness.dark
                ? AppTokens.goldBright
                : AppTokens.goldOnLight),
          ),
        ),
      ],
    );
  }

  Widget _buildQuranAndWirdSection(bool isDark, Color textColor) {
    final subTextColor = context.mutedText;

    return GoldCard(
      margin: EdgeInsets.only(bottom: 20.h),
      borderRadius: BorderRadius.circular(20.r),
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(horizontal: 15.w, vertical: 14.h),
            decoration: BoxDecoration(
              color:
                  (Theme.of(context).brightness == Brightness.dark
                          ? AppTokens.goldBright
                          : AppTokens.goldOnLight)
                      .withValues(alpha: 0.15),
              borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
            ),
            child: Row(
              children: [
                IconButton(
                  icon: Icon(
                    Icons.edit_outlined,
                    color: (Theme.of(context).brightness == Brightness.dark
                        ? AppTokens.goldBright
                        : AppTokens.goldOnLight),
                    size: 20.sp,
                  ),
                  onPressed: () => _showEditSectionDialog(
                    "القرآن الكريم",
                    "temp_quran",
                    _defaultQuran,
                    _quran,
                  ),
                  tooltip: "تخصيص بنود القرآن الكريم",
                ),
                Expanded(
                  child: Column(
                    children: [
                      Padding(
                        padding: EdgeInsets.only(top: 4.h, bottom: 8.h),
                        child: Text(
                          "القرآن الكريم",
                          style: TextStyle(
                            fontFamily: AppConsts.motoNastaliq,
                            fontSize: 23.sp,
                            fontWeight: FontWeight.normal,
                            color:
                                (Theme.of(context).brightness == Brightness.dark
                                ? AppTokens.goldBright
                                : AppTokens.goldOnLight),
                          ),
                        ),
                      ),
                      SizedBox(height: 4.h),
                      Text(
                        "القرآن شفيع لأصحابه",
                        style: TextStyle(
                          fontFamily: AppConsts.expoArabic,
                          fontSize: 12.sp,
                          color: subTextColor,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 40.w),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.all(10.w),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_quran.isEmpty)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 16.h),
                    child: Center(
                      child: Text(
                        "لا توجد بنود مضافة. اضغط على القلم ✏️ لإضافة بنود",
                        style: TextStyle(
                          fontFamily: AppConsts.expoArabic,
                          fontSize: 13.sp,
                          color:
                              (Theme.of(context).brightness == Brightness.dark
                              ? AppTokens.goldCream
                              : AppTokens.goldOnLight),
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                else
                  Wrap(
                    spacing: 10.w,
                    runSpacing: 10.h,
                    children: _quran.keys.map((key) {
                      return SizedBox(
                        width: MediaQuery.of(context).size.width / 2.5,
                        child: Theme(
                          data: Theme.of(
                            context,
                          ).copyWith(unselectedWidgetColor: context.goldText),
                          child: CheckboxListTile(
                            activeColor:
                                Theme.of(context).brightness == Brightness.dark
                                ? AppTokens.goldBright
                                : AppTokens.goldOnLight,
                            checkColor:
                                Theme.of(context).brightness == Brightness.dark
                                ? AppTokens.inkOnGold
                                : AppTokens.cream,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              key,
                              style: TextStyle(
                                fontFamily: AppConsts.expoArabic,
                                fontSize: 14.sp,
                                color: textColor,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            value: _quran[key] ?? false,
                            onChanged: (val) {
                              if (key == 'ورد التلاوة') {
                                _showWirdBlockedPopup();
                                return;
                              }
                              _updateStateAndSave(
                                _quran,
                                "temp_quran",
                                key,
                                val ?? false,
                              );
                            },
                          ),
                        ),
                      );
                    }).toList(),
                  ),

                // ── الأوراد من الختمات النشطة ──
                if (_dynamicWirds.isNotEmpty) ...[
                  SizedBox(height: 12.h),
                  Divider(
                    color:
                        (Theme.of(context).brightness == Brightness.dark
                                ? AppTokens.goldBright
                                : AppTokens.goldOnLight)
                            .withValues(alpha: 0.3),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: 4.w,
                      vertical: 8.h,
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: EdgeInsets.all(6.w),
                          decoration: BoxDecoration(
                            color: AppTokens.goldBright.withValues(alpha: 0.15),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.auto_stories_rounded,
                            color:
                                (Theme.of(context).brightness == Brightness.dark
                                ? AppTokens.goldBright
                                : AppTokens.goldOnLight),
                            size: 18.sp,
                          ),
                        ),
                        SizedBox(width: 8.w),
                        Padding(
                          padding: EdgeInsets.only(top: 4.h, bottom: 6.h),
                          child: Text(
                            "أوراد الختمات النشطة",
                            style: TextStyle(
                              fontFamily: AppConsts.motoNastaliq,
                              fontSize: 18.sp,
                              fontWeight: FontWeight.normal,
                              color:
                                  (Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? AppTokens.goldBright
                                  : AppTokens.goldOnLight),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  ..._dynamicWirds.keys.map((key) {
                    final isDone = _dynamicWirds[key] ?? false;
                    return GoldCard(
                      emphasized: isDone,
                      onTap: _showWirdBlockedPopup,
                      margin: EdgeInsets.symmetric(
                        vertical: 4.h,
                        horizontal: 2.w,
                      ),
                      borderRadius: BorderRadius.circular(14.r),
                      padding: EdgeInsets.symmetric(
                        horizontal: 12.w,
                        vertical: 10.h,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 24.w,
                            height: 24.w,
                            decoration: BoxDecoration(
                              color: isDone
                                  ? AppTokens.goldBright
                                  : AppTokens.transparent,
                              borderRadius: BorderRadius.circular(6.r),
                              border: Border.all(
                                color:
                                    (Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? AppTokens.goldBright
                                    : AppTokens.goldOnLight),
                                width: 2.0,
                              ),
                            ),
                            child: isDone
                                ? const Icon(
                                    Icons.check,
                                    size: 18,
                                    color: AppTokens.inkOnGold,
                                  )
                                : null,
                          ),
                          SizedBox(width: 12.w),
                          Expanded(
                            child: Text(
                              key,
                              style: TextStyle(
                                fontFamily: AppConsts.expoArabic,
                                fontSize: 14.sp,
                                fontWeight: FontWeight.bold,
                                color: isDone ? context.goldText : textColor,
                              ),
                            ),
                          ),
                          if (isDone)
                            Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: 8.w,
                                vertical: 3.h,
                              ),
                              decoration: BoxDecoration(
                                color: AppTokens.goldBright.withValues(
                                  alpha: 0.15,
                                ),
                                borderRadius: BorderRadius.circular(8.r),
                              ),
                              child: Text(
                                "مكتمل ✓",
                                style: TextStyle(
                                  fontFamily: AppConsts.expoArabic,
                                  fontSize: 11.sp,
                                  fontWeight: FontWeight.bold,
                                  color:
                                      (Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? AppTokens.goldBright
                                      : AppTokens.goldOnLight),
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  }),
                ],

                // ── سورة الكهف (ليلة الجمعة / يوم الجمعة) ──
                if (_isKahfTime) ...[
                  SizedBox(height: 10.h),
                  Divider(
                    color:
                        (Theme.of(context).brightness == Brightness.dark
                                ? AppTokens.goldBright
                                : AppTokens.goldOnLight)
                            .withValues(alpha: 0.3),
                  ),
                  CheckboxListTile(
                    activeColor: Theme.of(context).brightness == Brightness.dark
                        ? AppTokens.goldBright
                        : AppTokens.goldOnLight,
                    checkColor: Theme.of(context).brightness == Brightness.dark
                        ? AppTokens.inkOnGold
                        : AppTokens.cream,
                    contentPadding: EdgeInsets.symmetric(horizontal: 4.w),
                    value: _isKahfDone,
                    onChanged: (_) => _showKahfBlockedPopup(),
                    title: Padding(
                      padding: EdgeInsets.only(top: 2.h, bottom: 4.h),
                      child: Text(
                        'قراءة سورة الكهف 📖',
                        style: TextStyle(
                          fontFamily: AppConsts.motoNastaliq,
                          fontSize: 18.sp,
                          fontWeight: FontWeight.normal,
                          color:
                              (Theme.of(context).brightness == Brightness.dark
                              ? AppTokens.goldBright
                              : AppTokens.goldOnLight),
                        ),
                      ),
                    ),
                    subtitle: Text(
                      'من قرأ سورة الكهف في يوم الجمعة أضاء له النور',
                      style: TextStyle(
                        fontFamily: AppConsts.expoArabic,
                        fontSize: 11.sp,
                        color: (Theme.of(context).brightness == Brightness.dark
                            ? AppTokens.goldBright
                            : AppTokens.goldOnLight),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSalawatCounterCard(bool isDark, Color textColor) {
    return GoldCard(
      margin: EdgeInsets.only(bottom: 20.h),
      borderRadius: BorderRadius.circular(20.r),
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
            decoration: BoxDecoration(
              color:
                  (Theme.of(context).brightness == Brightness.dark
                          ? AppTokens.goldBright
                          : AppTokens.goldOnLight)
                      .withValues(alpha: 0.15),
              borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
            ),
            child: Row(
              children: [
                SizedBox(width: 48.w, height: 48.h),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Text(
                          "الصلاة على النبي",
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                            fontFamily: AppConsts.motoNastaliq,
                            fontSize: 18.sp,
                            height: 1.0,
                            fontWeight: FontWeight.normal,
                            color:
                                (Theme.of(context).brightness == Brightness.dark
                                ? AppTokens.goldBright
                                : AppTokens.goldOnLight),
                          ),
                        ),
                        SizedBox(width: 4.w),
                        Text(
                          "صلى الله عليه وسلم",
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                            fontFamily: AppConsts.expoArabic,
                            fontSize: 12.sp,
                            height: 1.0,
                            color:
                                (Theme.of(context).brightness == Brightness.dark
                                ? AppTokens.goldBright
                                : AppTokens.goldOnLight),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(
                  width: 48.w,
                  height: 48.h,
                  child: _salawatCount > 0
                      ? IconButton(
                          icon: Icon(
                            Icons.refresh,
                            size: 20.sp,
                            color:
                                (Theme.of(context).brightness == Brightness.dark
                                ? AppTokens.goldCream
                                : AppTokens.goldOnLight),
                          ),
                          tooltip: "إعادة ضبط العداد",
                          onPressed: () => _updateSalawatCount(0),
                        )
                      : null,
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(16.w, 14.h, 16.w, 16.h),
            child: Column(
              children: [
                SizedBox(
                  width: double.infinity,
                  child: GoldCard(
                    onTap: () => _updateSalawatCount(_salawatCount + 1),
                    borderRadius: BorderRadius.circular(16.r),
                    padding: EdgeInsets.symmetric(vertical: 18.h),
                    child: Column(
                      children: [
                        Text(
                          _salawatCount.toArabicNums,
                          style: TextStyle(
                            fontFamily: AppConsts.expoArabic,
                            fontSize: 34.sp,
                            fontWeight: FontWeight.bold,
                            color:
                                (Theme.of(context).brightness == Brightness.dark
                                ? AppTokens.goldBright
                                : AppTokens.goldOnLight),
                          ),
                        ),
                        // Proposal #5: yesterday's final count next to
                        // today's counter (display-only).
                        if (_yesterdaySalawatCount > 0) ...[
                          SizedBox(height: 2.h),
                          Text(
                            'أمس: ${_yesterdaySalawatCount.toArabicNums}',
                            style: TextStyle(
                              fontFamily: AppConsts.expoArabic,
                              fontSize: 12.sp,
                              color: isDark
                                  ? AppTokens.white54
                                  : AppTokens.black54,
                            ),
                          ),
                        ],
                        SizedBox(height: 4.h),
                        Text(
                          "اضغط هنا لزيادة العداد +1",
                          style: TextStyle(
                            fontFamily: AppConsts.expoArabic,
                            fontSize: 11.5.sp,
                            color: isDark
                                ? AppTokens.white60
                                : AppTokens.black54,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(height: 12.h),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _buildQuickSalawatBtn("+10", 10),
                    _buildQuickSalawatBtn("+33", 33),
                    _buildQuickSalawatBtn("+100", 100),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickSalawatBtn(String label, int add) {
    return InkWell(
      onTap: () => _updateSalawatCount(_salawatCount + add),
      borderRadius: BorderRadius.circular(12.r),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 8.h),
        decoration: BoxDecoration(
          color:
              (Theme.of(context).brightness == Brightness.dark
                      ? AppTokens.goldBright
                      : AppTokens.goldOnLight)
                  .withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(12.r),
          border: Border.all(
            color:
                (Theme.of(context).brightness == Brightness.dark
                        ? AppTokens.goldBright
                        : AppTokens.goldOnLight)
                    .withValues(alpha: 0.4),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            fontSize: 13.sp,
            fontWeight: FontWeight.bold,
            color: (Theme.of(context).brightness == Brightness.dark
                ? AppTokens.goldBright
                : AppTokens.goldOnLight),
          ),
        ),
      ),
    );
  }

  Widget _buildSection(
    String title,
    String subtitle,
    Map<String, bool> dataMap,
    String storageKey,
    List<String> defaultList,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? AppTokens.white : AppTokens.black87;
    final subTextColor = context.mutedText;

    return GoldCard(
      margin: EdgeInsets.only(bottom: 20.h),
      borderRadius: BorderRadius.circular(20.r),
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(horizontal: 15.w, vertical: 14.h),
            decoration: BoxDecoration(
              color:
                  (Theme.of(context).brightness == Brightness.dark
                          ? AppTokens.goldBright
                          : AppTokens.goldOnLight)
                      .withValues(alpha: 0.15),
              borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
            ),
            child: Row(
              children: [
                IconButton(
                  icon: Icon(
                    Icons.edit_outlined,
                    color: (Theme.of(context).brightness == Brightness.dark
                        ? AppTokens.goldBright
                        : AppTokens.goldOnLight),
                    size: 20.sp,
                  ),
                  onPressed: () => _showEditSectionDialog(
                    title,
                    storageKey,
                    defaultList,
                    dataMap,
                  ),
                  tooltip: "تخصيص بنود $title",
                ),
                Expanded(
                  child: Column(
                    children: [
                      Padding(
                        padding: EdgeInsets.only(top: 4.h, bottom: 8.h),
                        child: Text(
                          title,
                          style: TextStyle(
                            fontFamily: AppConsts.motoNastaliq,
                            fontSize: 23.sp,
                            fontWeight: FontWeight.normal,
                            color:
                                (Theme.of(context).brightness == Brightness.dark
                                ? AppTokens.goldBright
                                : AppTokens.goldOnLight),
                          ),
                        ),
                      ),
                      SizedBox(height: 4.h),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontFamily: AppConsts.expoArabic,
                          fontSize: 12.sp,
                          color: subTextColor,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 40.w,
                ), // Balance spacing opposite to the edit button
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.all(10.w),
            child: dataMap.isEmpty
                ? Padding(
                    padding: EdgeInsets.symmetric(vertical: 16.h),
                    child: Text(
                      "لا توجد بنود مضافة. اضغط على القلم ✏️ لإضافة بنود",
                      style: TextStyle(
                        fontFamily: AppConsts.expoArabic,
                        fontSize: 13.sp,
                        color: (Theme.of(context).brightness == Brightness.dark
                            ? AppTokens.goldCream
                            : AppTokens.goldOnLight),
                      ),
                      textAlign: TextAlign.center,
                    ),
                  )
                : Wrap(
                    spacing: 10.w,
                    runSpacing: 10.h,
                    children: dataMap.keys.map((key) {
                      // Proposal #3 (display-only): grey out the
                      // الضحى/القيام/السنن rows with their time window
                      // until that window arrives. Tapping still works
                      // and scoring is untouched — only the look changes.
                      final notYetDue =
                          storageKey == 'temp_prayers' &&
                          AccountabilityPrayerStatus.isNotYetDue(
                            key,
                            PrayerDayHelper.getActiveCyclePrayerTimes(),
                          );
                      final windowLabel =
                          AccountabilityPrayerStatus.dueWindowLabel(key);
                      return Opacity(
                        opacity: notYetDue ? 0.75 : 1.0,
                        child: SizedBox(
                          width: MediaQuery.of(context).size.width / 2.5,
                          child: Theme(
                            data: Theme.of(
                              context,
                            ).copyWith(unselectedWidgetColor: context.goldText),
                            child: CheckboxListTile(
                              // Unified meaning colours, never the
                              // default colour (Yousef 2026-12-22):
                              // obligatory prayer = green في وقتها /
                              // orange متأخراً, everything else gold.
                              activeColor:
                                  storageKey == 'temp_prayers' &&
                                      AccountabilityPrayerStatus.isObligatoryPrayer(
                                        key,
                                      )
                                  ? (_prayerStatuses[key] == 'late'
                                        ? AppTokens.cFFD84315
                                        : AppTokens.greenOnTime)
                                  : (Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? AppTokens.goldBright
                                        : AppTokens.goldOnLight),
                              checkColor:
                                  storageKey == 'temp_prayers' &&
                                      AccountabilityPrayerStatus.isObligatoryPrayer(
                                        key,
                                      )
                                  ? AppTokens.white
                                  : (Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? AppTokens.inkOnGold
                                        : AppTokens.cream),
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                key == 'أذكار الصلاة'
                                    ? 'الأذكار بعد الصلاة'
                                    : key,
                                style: TextStyle(
                                  fontFamily: AppConsts.expoArabic,
                                  fontSize: 14.sp,
                                  color: textColor,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: notYetDue && windowLabel != null
                                  ? Text(
                                      'يبدأ $windowLabel',
                                      style: TextStyle(
                                        fontFamily: AppConsts.expoArabic,
                                        fontSize: 11.sp,
                                        color:
                                            (Theme.of(context).brightness ==
                                                Brightness.dark
                                            ? AppTokens.goldCream
                                            : AppTokens.goldOnLight),
                                      ),
                                    )
                                  : null,
                              value: dataMap[key] ?? false,
                              onChanged: (val) {
                                _updateStateAndSave(
                                  dataMap,
                                  storageKey,
                                  key,
                                  val ?? false,
                                );
                              },
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
          ),
        ],
      ),
    );
  }
}
