import 'dart:convert';

import '../core/theme/app_tokens.dart';

import 'package:ibad_al_rahmann/core/widgets/metallic_switch.dart';

import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/core/widgets/salati_status_button.dart';
import 'package:ibad_al_rahmann/features/accountability/accountability_sync_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/prayer_service.dart';
import '../services/exact_alarm_reschedule.dart';

import 'package:intl/intl.dart' hide TextDirection;

import '../core/helpers/prayer_day_helper.dart';
import '../core/helpers/prayer_focus_helpers.dart';
import '../core/helpers/prayer_streak.dart';
import '../core/design/widgets/gold_card.dart';

import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_dropdown_button.dart';

/// شاشة "صلاتي" — التركيز للصلاة
/// • Streak موحد لجميع الصلوات (سلسلة واحدة)
/// • تقويم شهري بنقاط ملونة
/// • إحصائيات: في وقتها / متأخراً / فائتة
class PrayerFocusScreen extends StatefulWidget {
  const PrayerFocusScreen({super.key});

  @override
  State<PrayerFocusScreen> createState() => _PrayerFocusScreenState();
}

class _PrayerFocusScreenState extends State<PrayerFocusScreen>
    with WidgetsBindingObserver {
  static const _channel = MethodChannel(
    'app.ibad_al_rahmann/native_notifications',
  );

  // أسماء الصلوات
  static const _prayers = ['الفجر', 'الظهر', 'العصر', 'المغرب', 'العشاء'];

  // أيقونات الصلوات — يوم الجمعة تظهر صورة الجمعة بدل الظهر
  List<String> get _prayerImages {
    final isFriday = DateTime.now().weekday == DateTime.friday;
    return [
      'assets/images/ic_fajr.png',
      isFriday
          ? 'assets/images/ic_jumuah_prayer.png'
          : 'assets/images/ic_dhuhr.png',
      'assets/images/ic_asr.png',
      'assets/images/ic_maghrib.png',
      'assets/images/ic_isha.png',
    ];
  }

  bool _isEnabled = false;
  bool _hasOverlayPermission = false;

  // Set when the user taps enable without overlay permission: after they
  // grant it in Settings and come back, the feature enables itself instead
  // of staying OFF because of the old fixed 2-second wait.
  bool _pendingEnableAfterPermission = false;

  // Streak موحد لجميع الصلوات
  int _unifiedStreak = 0;
  // تاريخ بدء التتبع الفعلي (لا نحسب الأيام قبله كفائتة أو متأخرة)
  DateTime _trackingStartDate = DateTime.now();
  // حالة صلوات اليوم: قيم ممكنة: null (لم يُصلَّ) / 'ontime' / 'late'
  final Map<String, String?> _todayStatus = {};

  // سجل 60 يوم: { 'yyyy-MM-dd' → { 'الفجر' → 'ontime'/'late'/null } }
  final Map<String, Map<String, String?>> _monthLog = {};

  // للتنقل بين الشهور في التقويم
  int _calendarMonthOffset = 0;
  DateTime _selectedCalendarDate = DateTime.now();

  // إعدادات شاشة التركيز
  int _preAdhanMinutes = 0; // 0 = معطّل
  int _snoozeDuration = 5; // دقائق التأجيل الافتراضية

  // منبّهات أذان مفقودة عند فتح الشاشة (من checkAdhanAlarms) — يظهر
  // تنبيه مرئي إذا كان أذان الفجر (100) أو أي أذان مفعّل غير مجدول.
  List<int> _missingAdhanAlarms = [];
  List<int> _inexactAdhanAlarms = [];
  List<int> _missingIqamaAlarms = [];
  List<int> _inexactIqamaAlarms = [];
  // Proposal #17: متى عمل تحديث منتصف الليل آخر مرة (يكتبها Native عند
  // تشغيل التحديث 9999 في `flutter.last_midnight_refresh_ms`)، وهل فشل
  // فحص المنبهات نفسه (قناة غير متوفرة) فتكون حالة التسلح غير معروفة.
  int? _lastMidnightRefreshMs;
  bool _adhanCheckFailed = false;
  // Proposal #8: زر "أعد الجدولة الآن" قيد التنفيذ.
  bool _isReschedulingAdhan = false;
  // Proposal #9: حالة تأكيد جدولة التذكير قبل الأذان — 'idle' / 'pending' /
  // 'done'. الجدولة الأصلية مؤجلة 12 ثانية داخل Kotlin، فلا يُعرض "تمت
  // الجدولة" إلا بعد تأكيدها من الطابع الزمني الذي يكتبه Native.
  String _preAdhanScheduleState = 'idle';
  int _preAdhanChangeMs = 0;
  // Proposal #10: الصلاة المختارة لمعاينة نافذة التنبيه (الافتراضي العصر،
  // كما كان قبل إضافة الاختيار).
  int _previewPrayerIndex = 2;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    for (var p in _prayers) {
      _todayStatus[p] = null;
    }
    _unifiedStreak = 0;
    _loadData();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Reload data when the app comes back from the background
      // This ensures that if the user pressed "Prayed" on the native overlay,
      // the Flutter UI updates immediately.
      _onResumed();
    }
  }

  /// After returning to the app (e.g. from the overlay-permission Settings
  /// screen): reload, then finish enabling صلاتي if the user just granted
  /// the permission. This replaces the old fixed 2-second wait, which raced
  /// the user and left the switch OFF even after granting.
  Future<void> _onResumed() async {
    await _loadData();
    if (!mounted) return;
    if (_pendingEnableAfterPermission) {
      _pendingEnableAfterPermission = false;
      if (_hasOverlayPermission && !_isEnabled) {
        await _toggleFeature(true);
      }
    }
  }

  // ─── Loading ────────────────────────────────────────────────────────────────

  Future<void> _loadData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload(); // 🔥 ضروري لسحب التعديلات من Native (نافذة التنبيه)

    // صلاحية overlay
    bool hasPerm = true;
    try {
      hasPerm = await _channel.invokeMethod('checkOverlayPermission') ?? true;
    } on MissingPluginException catch (e) {
      // P2-12 (Rule 28): a missing channel must leave Dart-side evidence.
      AppLogger.log(
        'PrayerFocusOverlay',
        'checkOverlayPermission FAILED MissingPluginException: $e',
      );
    } catch (e) {
      AppLogger.log(
        'PrayerFocusOverlay',
        'checkOverlayPermission FAILED ${e.runtimeType}: $e',
      );
    }

    // تشغيل الميزة
    final enabled = prefs.getBool('prayer_focus_enabled') ?? false;

    // صلوات الدورة النشطة الحالية
    final activeDate = PrayerDayHelper.getActivePrayerCycleDate();
    final todayStatus = <String, String?>{};
    final todayLog = _parseLog(prefs, activeDate);
    for (final p in _prayers) {
      todayStatus[p] = todayLog[p];
    }

    // سجل 60 يوم (شهرين) لدعم التنقل
    final monthLog = <String, Map<String, String?>>{};
    for (int i = 0; i < 62; i++) {
      final d = DateTime.now().subtract(Duration(days: i));
      final key = DateFormat('yyyy-MM-dd').format(d);
      monthLog[key] = _parseLog(prefs, key);
    }
    // اليوم الحالي / الدورة النشطة من todayStatus
    monthLog[activeDate] = Map.from(todayStatus);

    // تحميل إعدادات شاشة التركيز
    final preAdhanMinutes = prefs.getInt('pre_adhan_reminder_minutes') ?? 0;
    final snoozeDuration = prefs.getInt('focus_snooze_duration') ?? 5;

    // فحص منبّهات الأذان (Proposal #8 يعيد استخدام الفحص نفسه من زر
    // "أعد الجدولة الآن"). تحذير مرئي إذا كان أذان الفجر (100) أو أي أذان
    // مفعّل غير مجدول عند فتح الشاشة (قد يحدث إذا رُفض إذن المنبهات
    // الدقيقة أو فشلت الجدولة). يُعاد الفحص عند كل استئناف للتطبيق.
    final adhanCheck = await _checkAdhanAlarms();
    final missingAdhanAlarms = adhanCheck.missing;
    final inexactAdhanAlarms = adhanCheck.inexact;
    final missingIqamaAlarms = adhanCheck.iqamaMissing;
    final inexactIqamaAlarms = adhanCheck.iqamaInexact;
    final adhanCheckFailed = adhanCheck.failed;

    // Proposal #17: آخر تحديث لمنتصف الليل (يكتبه Native عند تشغيل
    // التحديث 9999؛ غائب = لم يعمل بعد على هذا الجهاز).
    final lastMidnightRefreshMs = prefs.getInt('last_midnight_refresh_ms');

    final realStreak = await _recalculateTrueStreak(prefs);

    // تحديد تاريخ بدء التتبع الفعلي
    DateTime trackingStart = DateTime.now();
    final nowD = DateTime.now();
    final todayNorm = DateTime(nowD.year, nowD.month, nowD.day);
    DateTime? earliestDate;

    for (final k in prefs.getKeys()) {
      if (k.startsWith('prayer_focus_log_') ||
          k.startsWith('flutter.prayer_focus_log_')) {
        final dStr = k
            .replaceFirst('flutter.prayer_focus_log_', '')
            .replaceFirst('prayer_focus_log_', '');
        try {
          final d = DateTime.parse(dStr);
          final val = prefs.getString(k);
          if (val != null && val.isNotEmpty && val != '{}') {
            final parsed = json.decode(val);
            if (parsed is Map &&
                parsed.values.any((v) => v != null && v != false)) {
              if (earliestDate == null || d.isBefore(earliestDate)) {
                earliestDate = DateTime(d.year, d.month, d.day);
              }
            }
          }
        } catch (_) {}
      }
    }

    final savedStartDateStr = prefs.getString('prayer_focus_start_date');
    if (savedStartDateStr != null) {
      try {
        final sd = DateTime.parse(savedStartDateStr);
        final sdNorm = DateTime(sd.year, sd.month, sd.day);
        trackingStart = (earliestDate != null && earliestDate.isBefore(sdNorm))
            ? earliestDate
            : sdNorm;
      } catch (_) {
        trackingStart = earliestDate ?? todayNorm;
      }
    } else {
      trackingStart = earliestDate ?? todayNorm;
      await prefs.setString(
        'prayer_focus_start_date',
        DateFormat('yyyy-MM-dd').format(trackingStart),
      );
    }

    if (mounted) {
      setState(() {
        _isEnabled = enabled;
        _hasOverlayPermission = hasPerm;
        _todayStatus.addAll(todayStatus);
        _monthLog
          ..clear()
          ..addAll(monthLog);
        _unifiedStreak = realStreak;
        _trackingStartDate = trackingStart;
        _preAdhanMinutes = preAdhanMinutes;
        _snoozeDuration = snoozeDuration;
        _missingAdhanAlarms = missingAdhanAlarms;
        _inexactAdhanAlarms = inexactAdhanAlarms;
        _missingIqamaAlarms = missingIqamaAlarms;
        _inexactIqamaAlarms = inexactIqamaAlarms;
        _adhanCheckFailed = adhanCheckFailed;
        _lastMidnightRefreshMs = lastMidnightRefreshMs;
      });
    }
  }

  /// Shared adhan check used by [_loadData] and by the banner's
  /// "أعد الجدولة الآن" button (Proposal #8). The native side re-drives
  /// `scheduleToday` itself when anything is missing before answering,
  /// so a re-check right after a reschedule settles the banner.
  /// Returns the missing adhan ids and whether the check itself failed
  /// (channel unavailable — the armed state is then unknown, not "armed").
  Future<ExactAlarmCheckResult> _checkAdhanAlarms() async {
    try {
      final answer = await _channel.invokeMethod('checkAdhanAlarms');
      final result = ExactAlarmCheckResult.fromAnswer(answer);
      if (!result.healthy) {
        AppLogger.log(
          'PrayerFocusOverlay',
          'checkAdhanAlarms missing=${result.missing} '
              'inexact=${result.inexact} '
              'iqamaMissing=${result.iqamaMissing} '
              'iqamaInexact=${result.iqamaInexact} '
              'exactAccess=${result.exactAccess} '
              'rescheduled=${result.rescheduled} (may fire minutes late)',
        );
      }
      return result;
    } on MissingPluginException catch (e) {
      AppLogger.log(
        'PrayerFocusOverlay',
        'checkAdhanAlarms FAILED MissingPluginException: $e',
      );
      return const ExactAlarmCheckResult.failed();
    } catch (e) {
      AppLogger.log(
        'PrayerFocusOverlay',
        'checkAdhanAlarms FAILED ${e.runtimeType}: $e',
      );
      return const ExactAlarmCheckResult.failed();
    }
  }

  /// Proposal #8: the banner's "أعد الجدولة الآن" — calls the reschedule
  /// directly (native `checkAdhanAlarms` re-drives `scheduleToday` when
  /// anything is missing) instead of telling the user to close and
  /// reopen the app.
  Future<void> _rescheduleAdhanNow() async {
    if (_isReschedulingAdhan) return;
    setState(() => _isReschedulingAdhan = true);
    final check = await _checkAdhanAlarms();
    if (!mounted) return;
    // The check may have run while a newer load finished; reload the
    // midnight-refresh timestamp too so the #17 status stays in sync.
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final lastRefresh = prefs.getInt('last_midnight_refresh_ms');
    if (!mounted) return;
    setState(() {
      _missingAdhanAlarms = check.missing;
      _inexactAdhanAlarms = check.inexact;
      _missingIqamaAlarms = check.iqamaMissing;
      _inexactIqamaAlarms = check.iqamaInexact;
      _adhanCheckFailed = check.failed;
      _lastMidnightRefreshMs = lastRefresh;
      _isReschedulingAdhan = false;
    });
    if (!mounted) return;
    // Truthful toast: success only when adhan AND iqama are all
    // present and armed exactly; inexact/missing iqama included.
    GoldToast.show(
      context,
      check.toastMessage,
      variant: check.toastIsError
          ? GoldPopupVariant.error
          : GoldPopupVariant.success,
    );
  }

  /// Proposal #10: preview the overlay for the prayer picked in the
  /// dropdown (alarm ids 100–104), not the hardcoded Asr/102.
  Future<void> _previewSelectedPrayer() async {
    final prayerName =
        (_prayers[_previewPrayerIndex] == 'الظهر' &&
            DateTime.now().weekday == DateTime.friday)
        ? 'الجمعة'
        : _prayers[_previewPrayerIndex];
    final alarmId = 100 + _previewPrayerIndex;
    // P2-12 (Rule 28): log the preview trigger and its outcome
    // (prayer + alarm id + streak + next prayer where the prayer
    // service can compute it) so a missing overlay has
    // Dart-side evidence; distinguish a missing channel.
    AppLogger.log(
      'PrayerFocusOverlay',
      'preview triggered prayer=$prayerName alarmId=$alarmId streak=$_unifiedStreak ${_nextPrayerSummary()}',
    );
    try {
      await _channel.invokeMethod('showFocusOverlayPreview', {
        'prayerName': prayerName,
        'alarmId': alarmId,
        'streak': _unifiedStreak,
      });
      AppLogger.log(
        'PrayerFocusOverlay',
        'preview shown prayer=$prayerName alarmId=$alarmId',
      );
    } on MissingPluginException catch (e) {
      AppLogger.log(
        'PrayerFocusOverlay',
        'preview FAILED MissingPluginException: $e',
      );
    } catch (e) {
      AppLogger.log(
        'PrayerFocusOverlay',
        'preview FAILED ${e.runtimeType}: $e',
      );
    }
  }

  /// Proposal #9 — confirm the pre-adhan reschedule actually landed.
  /// JUDGMENT CALL (D7): the native `scheduleToday` is debounced 12s
  /// inside Kotlin, so awaiting the method-channel call does NOT confirm
  /// the reschedule. Instead of showing a blind timed "تمت الجدولة",
  /// this waits for the debounce to land and checks the timestamp Kotlin
  /// persists when a `scheduleToday` run actually completes
  /// (`flutter.last_schedule_today_ms`): only a run newer than the change
  /// counts as confirmed. If no run lands within ~20s the pending state
  /// just clears silently — the missing-adhan banner covers the failure
  /// on the next screen load.
  Future<void> _confirmPreAdhanScheduled(int changeMs) async {
    // 13s covers the 12s debounce + scheduling; one retry at ~20s.
    for (final wait in [13, 7]) {
      await Future.delayed(Duration(seconds: wait));
      if (!mounted ||
          _preAdhanScheduleState != 'pending' ||
          _preAdhanChangeMs != changeMs) {
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final lastScheduleMs = prefs.getInt('last_schedule_today_ms') ?? 0;
      if (PrayerFocusHelpers.isRescheduleConfirmed(lastScheduleMs, changeMs)) {
        if (!mounted) return;
        setState(() => _preAdhanScheduleState = 'done');
        AppLogger.log(
          'PrayerFocusOverlay',
          'pre-adhan reschedule confirmed last_schedule_today_ms=$lastScheduleMs changeMs=$changeMs',
        );
        await Future.delayed(const Duration(seconds: 4));
        if (mounted &&
            _preAdhanScheduleState == 'done' &&
            _preAdhanChangeMs == changeMs) {
          setState(() => _preAdhanScheduleState = 'idle');
        }
        return;
      }
    }
    if (mounted &&
        _preAdhanScheduleState == 'pending' &&
        _preAdhanChangeMs == changeMs) {
      setState(() => _preAdhanScheduleState = 'idle');
    }
  }

  Map<String, String?> _parseLog(SharedPreferences prefs, String date) {
    final raw =
        prefs.getString('prayer_focus_log_$date') ??
        prefs.getString('flutter.prayer_focus_log_$date');
    if (raw == null) return {for (var p in _prayers) p: null};
    try {
      final decoded = json.decode(raw) as Map<String, dynamic>;
      return {
        for (var p in _prayers)
          p: () {
            dynamic val = decoded[p];
            if (p == 'الظهر' && (val == null || val == false)) {
              if (decoded.containsKey('الجمعة')) val = decoded['الجمعة'];
            }
            if (p == 'الجمعة' && (val == null || val == false)) {
              if (decoded.containsKey('الظهر')) val = decoded['الظهر'];
            }
            if (val == null) return null;
            if (val is Map) {
              final st = (val['status'] as String?) ?? 'ontime';
              if (st == 'present' || st == 'on_time') return 'ontime';
              return st;
            }
            if (val is bool) return val ? 'ontime' : null;
            if (val is String) {
              if (val == 'present' || val == 'on_time') return 'ontime';
              return val.isNotEmpty ? val : null;
            }
            return 'ontime';
          }(),
      };
    } catch (_) {
      return {for (var p in _prayers) p: null};
    }
  }

  /// Unified streak (Rule 21). The counting itself lives in the pure,
  /// tested `PrayerStreak.calculate` (single source of truth with the
  /// Kotlin twin); this only loads the logs and persists the result.
  /// The `prayer_streak_unified` pref is written for parity with the
  /// overlay but read by nobody (dead pref, harmless).
  Future<int> _recalculateTrueStreak(SharedPreferences prefs) async {
    final streak = PrayerStreak.calculate(
      now: DateTime.now(),
      logForDay: (dateKey) => _parseLog(prefs, dateKey),
      timesForDay: (day) => PrayerService().getPrayerTimesForDate(day),
    );
    await prefs.setInt('prayer_streak_unified', streak);
    return streak;
  }

  /// The active prayer-cycle day and how many of its five prayers have
  /// already passed (Rule 9 + Rule 26, D1). Before Fajr the active day is
  /// yesterday and all five of its prayers have passed; the civil "today"
  /// contributes 0 until its Fajr. Used by the weekly cards and the monthly
  /// stats card so the night's prayers are counted under the cycle day
  /// instead of vanishing (P1-4).
  ({String activeKey, int passedCount}) _activeCycleDay() {
    final now = DateTime.now();
    final activeKey = PrayerDayHelper.getActivePrayerCycleDate();
    final cycleTimes = PrayerDayHelper.getActiveCyclePrayerTimes();
    return (
      activeKey: activeKey,
      passedCount: PrayerDayHelper.passedCountFor(now, cycleTimes),
    );
  }

  /// Next-prayer summary for overlay diagnostics (P2-12, Rule 28):
  /// "next=<name> at=<HH:mm>" — or "" when prayer times are unavailable.
  /// Prayer name + time only, no prayer content beyond what the native log
  /// already records.
  String _nextPrayerSummary() {
    try {
      final times = PrayerService().getPrayerTimes();
      if (times == null) return '';
      final next = times.nextPrayer();
      if (next.name == 'none') return '';
      final at = times.timeForPrayer(next);
      if (at == null) return '';
      return 'next=${next.name} at=${DateFormat('HH:mm').format(at)}';
    } catch (_) {
      return '';
    }
  }

  // ─── Actions ────────────────────────────────────────────────────────────────

  Future<void> _toggleFeature(bool value) async {
    if (value && !_hasOverlayPermission) {
      _requestOverlayPermission();
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('prayer_focus_enabled', value);
    try {
      await _channel.invokeMethod('setPrayerFocusEnabled', {'enabled': value});
      AppLogger.log(
        'PrayerFocusOverlay',
        'setPrayerFocusEnabled ok enabled=$value',
      );
    } on MissingPluginException catch (e) {
      // P2-12 (Rule 28): log the channel failure with its type.
      AppLogger.log(
        'PrayerFocusOverlay',
        'setPrayerFocusEnabled FAILED MissingPluginException enabled=$value: $e',
      );
    } catch (e) {
      AppLogger.log(
        'PrayerFocusOverlay',
        'setPrayerFocusEnabled FAILED ${e.runtimeType} enabled=$value: $e',
      );
    }
    setState(() => _isEnabled = value);
  }

  Future<void> _requestOverlayPermission() async {
    // Remember the user was enabling: when they come back from Settings,
    // _onResumed() enables the feature if permission was granted — no fixed
    // wait, however long they take in Settings.
    _pendingEnableAfterPermission = true;
    try {
      await _channel.invokeMethod('requestOverlayPermission');
      AppLogger.log(
        'PrayerFocusOverlay',
        'requestOverlayPermission ok (waiting for user in Settings)',
      );
    } on MissingPluginException catch (e) {
      // P2-12 (Rule 28): log the channel failure with its type.
      AppLogger.log(
        'PrayerFocusOverlay',
        'requestOverlayPermission FAILED MissingPluginException: $e',
      );
      _pendingEnableAfterPermission = false;
      return;
    } catch (e) {
      AppLogger.log(
        'PrayerFocusOverlay',
        'requestOverlayPermission FAILED ${e.runtimeType}: $e',
      );
      _pendingEnableAfterPermission = false;
      return;
    }
    // Fallback for devices where Settings opens without pausing the app:
    // poll the permission for up to ~30s so the switch still turns on.
    // _onResumed() clears the flag on return, so this stops by itself.
    for (var i = 0; i < 15; i++) {
      await Future.delayed(const Duration(seconds: 2));
      if (!mounted || !_pendingEnableAfterPermission) return;
      bool hasPerm = false;
      try {
        hasPerm =
            await _channel.invokeMethod('checkOverlayPermission') ?? false;
      } catch (_) {}
      if (hasPerm) {
        _pendingEnableAfterPermission = false;
        setState(() => _hasOverlayPermission = true);
        if (mounted) await _toggleFeature(true);
        return;
      }
    }
  }

  /// تسجيل صلاة يدوياً → يُظهر dialog "في وقتها / متأخراً"
  Future<void> _markPrayer(String prayer) async {
    final current = _todayStatus[prayer];
    // لو مصلية → يلغيها
    if (current != null) {
      await _savePrayerStatus(prayer, null);
      return;
    }
    // D4 (hard block): a prayer whose time has not arrived in the active
    // cycle cannot be marked — refuse and record nothing.
    if (!PrayerDayHelper.hasPrayerTimeArrived(prayer)) {
      if (!mounted) return;
      GoldToast.show(context, 'لم يحن وقتها بعد');
      return;
    }
    // يسأل: في وقتها أم متأخراً؟
    if (!mounted) return;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => _buildConfirmDialog(prayer, ctx),
    );
    if (result != null) await _savePrayerStatus(prayer, result);
  }

  Future<void> _savePrayerStatusForDate(
    String prayer,
    String? status,
    String dateKey,
  ) async {
    final prefs = await SharedPreferences.getInstance();

    final logKey = 'prayer_focus_log_$dateKey';
    final existing = prefs.getString(logKey);
    Map<String, dynamic> logMap = {};
    if (existing != null) {
      try {
        logMap = json.decode(existing) as Map<String, dynamic>;
      } catch (_) {}
    }
    if (status == null) {
      logMap.remove(prayer);
    } else {
      logMap[prayer] = {
        'status': status,
        'ts': DateTime.now().millisecondsSinceEpoch,
      };
    }
    await prefs.setString(logKey, json.encode(logMap));

    final activeKey = PrayerDayHelper.getActivePrayerCycleDate();
    final todayCivil = DateFormat('yyyy-MM-dd').format(DateTime.now());
    if (dateKey == activeKey || dateKey == todayCivil) {
      final tempRaw = prefs.getString('temp_prayers');
      final tempMap = <String, dynamic>{};
      if (tempRaw != null) {
        try {
          tempMap.addAll(json.decode(tempRaw) as Map<String, dynamic>);
        } catch (_) {}
      }
      String actualKey = prayer;
      if (actualKey == 'الجمعة') actualKey = 'الظهر';
      if (status == null || status == 'missed') {
        tempMap[actualKey] = false;
      } else {
        tempMap[actualKey] = true;
      }
      AppLogger.log(
        "PrayerFocus",
        "writing prayer_focus_log_$dateKey: ${json.encode(logMap)} AND temp_prayers: ${json.encode(tempMap)}",
      );
      await prefs.setString('temp_prayers', json.encode(tempMap));
    } else {
      AppLogger.log(
        "PrayerFocus",
        "writing prayer_focus_log_$dateKey: ${json.encode(logMap)} (NOT active day)",
      );
    }

    await AccountabilitySyncService.syncAndSaveTodayStats();

    // إعادة حساب الاستريك الفعلي من السجل
    final newStreak = await _recalculateTrueStreak(prefs);

    final updatedLog = Map<String, String?>.from(_monthLog[dateKey] ?? {})
      ..[prayer] = status;

    if (mounted) {
      setState(() {
        if (dateKey == activeKey) {
          _todayStatus[prayer] = status;
        }
        _unifiedStreak = newStreak;
        _monthLog[dateKey] = updatedLog;
      });
    }
  }

  Future<void> _savePrayerStatus(String prayer, String? status) async {
    final dateKey = PrayerDayHelper.getPrayerDateKey(prayer);
    await _savePrayerStatusForDate(prayer, status, dateKey);
  }

  // ─── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Bright metallic gold in dark, deeper readable gold in light —
    // never the pale tan #D0A871 (Yousef, 2026-12-19).
    final gold = isDark ? MetallicGold.brightGold : MetallicGold.frameTextLight;
    final cardBg = isDark ? AppTokens.black : AppTokens.white;
    final textColor = isDark ? AppTokens.white : AppTokens.warmBlack;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: CustomScrollView(
        slivers: [
          // ─── SliverAppBar ──────────────────────────────────────────────────
          // Yousef 2026-12-30: restore the old Salati top — mosque
          // image inside a light-gold glowing semicircle dome, with
          // «صلاتي» in the distinctive Nastaliq font.
          SliverAppBar(
            expandedHeight: 205.h,
            pinned: true,
            iconTheme: const IconThemeData(color: AppTokens.white),
            flexibleSpace: FlexibleSpaceBar(
              titlePadding: EdgeInsets.only(bottom: 6.h),
              title: Text(
                'صلاتي',
                style: TextStyle(
                  fontFamily: AppConsts.motoNastaliq,
                  fontWeight: FontWeight.bold,
                  color: MetallicGold.brightGold,
                  fontSize: 26.sp,
                  height: 1.6,
                  shadows: const [
                    Shadow(color: Color(0x66F0CD7E), blurRadius: 18),
                  ],
                ),
              ),
              centerTitle: true,
              background: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [AppTokens.darkSurfaceWarm, AppTokens.black],
                  ),
                ),
                child: Stack(
                  alignment: Alignment.bottomCenter,
                  children: [
                    // Light-gold glowing semicircle dome behind the
                    // mosque image, flat side down at the header base.
                    Positioned(
                      bottom: 44.h,
                      child: Container(
                        width: 250.w,
                        height: 125.w,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.only(
                            topLeft: Radius.circular(125.w),
                            topRight: Radius.circular(125.w),
                          ),
                          gradient: const RadialGradient(
                            center: Alignment.bottomCenter,
                            radius: 1.1,
                            colors: [
                              Color(0x38FCF6BA),
                              Color(0x1FF0CD7E),
                              Color(0x00F0CD7E),
                            ],
                            stops: [0.0, 0.55, 1.0],
                          ),
                          border: Border.all(
                            color: const Color(0x66F0CD7E),
                            width: 1.2,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x40F0CD7E),
                              blurRadius: 42,
                              spreadRadius: 6,
                            ),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      bottom: 52.h,
                      child: Image.asset(
                        'assets/images/header_salati.png',
                        width: 150.w,
                        height: 110.w,
                        fit: BoxFit.contain,
                        errorBuilder: (context, error, stackTrace) {
                          return Text('🕌', style: TextStyle(fontSize: 52.sp));
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          SliverPadding(
            padding: EdgeInsets.all(16.w),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                // ── 0. تحذير منبّه أذان مفقود ─────────────────────────────
                if (_missingAdhanAlarms.isNotEmpty ||
                    _inexactAdhanAlarms.isNotEmpty ||
                    _missingIqamaAlarms.isNotEmpty ||
                    _inexactIqamaAlarms.isNotEmpty) ...[
                  _buildMissingAdhanWarning(isDark),
                  SizedBox(height: 16.h),
                ],

                // ── 0b. حالة تحديث منتصف الليل (Proposal #17) ──────────────
                _buildMidnightRefreshStatus(isDark, cardBg, gold, textColor),
                SizedBox(height: 16.h),

                // ── 1. بطاقة التفعيل ──────────────────────────────────────
                _buildFeatureCard(isDark, cardBg, gold, textColor),
                SizedBox(height: 16.h),

                // ── 2. صلوات اليوم + السلسلة الموحدة ──────────────────────
                _buildTodayCard(isDark, cardBg, gold, textColor),
                SizedBox(height: 16.h),

                // ── 3. تقويم الشهر التفاعلي ─────────────────────────────────
                _buildCalendarCard(isDark, cardBg, gold, textColor),
                SizedBox(height: 16.h),

                // ── 4. رسم بياني: إتمام الصلاة الأسبوعي ──────────────────
                _buildWeeklyCompletionCard(isDark, cardBg, gold, textColor),
                SizedBox(height: 16.h),

                // ── 5. أعمدة الانتظام: ما مدى انتظامك؟ ───────────────────
                _buildWeeklyConsistencyCard(isDark, cardBg, gold, textColor),
                SizedBox(height: 16.h),

                // ── 6. تحليل أسباب التأخير وتفاصيل الصلوات ──────────────
                _buildDelayHabitsCard(isDark, cardBg, gold, textColor),
                SizedBox(height: 16.h),

                // ── 7. إحصائيات الشهر الإجمالية ───────────────────────────
                _buildStatsCard(isDark, cardBg, gold, textColor),
                SizedBox(height: 32.h),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  // ─── Missing Adhan Warning ──────────────────────────────────────────────

  /// تحذير مرئي عند غياب منبّه أذان مفعّل (خاصة الفجر 100) عند فتح الشاشة.
  /// Proposal #8: زر "أعد الجدولة الآن" يستدعي إعادة الجدولة مباشرة
  /// بدلاً من مطالبة المستخدم بإغلاق التطبيق وإعادة فتحه.
  Widget _buildMissingAdhanWarning(bool isDark) {
    final missingFajr = _missingAdhanAlarms.contains(100);
    return GoldCard(
      borderRadius: BorderRadius.circular(16.r),
      child: Padding(
        padding: EdgeInsets.all(14.w),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  color: (isDark
                      ? AppTokens.orangeBright
                      : AppTokens.orangeDeep),
                  size: 24.sp,
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: Text(
                    missingFajr
                        ? 'تنبيه: منبّه أذان الفجر غير مجدول حالياً، وقد لا يصلك الأذان. تأكد من منح إذن المنبهات الدقيقة.'
                        : _missingAdhanAlarms.isNotEmpty
                        ? 'تنبيه: بعض منبّهات الأذان غير مجدولة (${_missingAdhanAlarms.join('، ')}).'
                        : _missingIqamaAlarms.isNotEmpty
                        ? 'تنبيه: بعض منبّهات الإقامة غير مجدولة (${_missingIqamaAlarms.join('، ')}).'
                        : 'تنبيه: الأذان قد يتأخر دقائق، والإقامة كذلك، لأن المنبهات مسلّحة بشكل غير دقيق — فعّل إذن المنبهات الدقيقة ليصلك في موعده تماماً.',
                    style: TextStyle(
                      fontFamily: AppConsts.expoArabic,
                      fontSize: 13.sp,
                      color: isDark ? AppTokens.white : AppTokens.goldOnLight,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 10.h),
            Align(
              alignment: Alignment.centerLeft,
              child: MetallicButton.icon(
                onPressed: _isReschedulingAdhan
                    ? null
                    : () async {
                        if (_inexactAdhanAlarms.isNotEmpty ||
                            _inexactIqamaAlarms.isNotEmpty) {
                          final status = await Permission.scheduleExactAlarm
                              .request();
                          AppLogger.logEvent(
                            'Permissions',
                            'permission_request_result',
                            {
                              'permission': 'exactAlarm',
                              'status': status.name,
                              'source': 'salati_banner',
                            },
                          );
                          if (status.isGranted) {
                            // Grant must re-arm the inexact alarms
                            // now, not at the next rebuild.
                            await forceRescheduleAfterExactGrant();
                          }
                        }
                        await _rescheduleAdhanNow();
                      },
                icon: _isReschedulingAdhan
                    ? SizedBox(
                        width: 14.w,
                        height: 14.w,
                        child: const CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(Icons.refresh_rounded, size: 16.sp),
                label: Text(
                  _isReschedulingAdhan
                      ? 'جارٍ إعادة الجدولة…'
                      : 'أعد الجدولة الآن',
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTokens.orangeDeep,
                  foregroundColor: AppTokens.white,
                  disabledBackgroundColor: AppTokens.orangeBright.withValues(
                    alpha: 0.5,
                  ),
                  disabledForegroundColor: AppTokens.white70,
                  padding: EdgeInsets.symmetric(
                    horizontal: 14.w,
                    vertical: 8.h,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10.r),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── Midnight Refresh Status (Proposal #17) ─────────────────────────────

  /// Shows the healthy state too, not just the missing case the banner
  /// covers: when the last midnight refresh ran, and whether Fajr (100)
  /// is currently armed (from `checkAdhanAlarms`).
  Widget _buildMidnightRefreshStatus(
    bool isDark,
    Color cardBg,
    Color gold,
    Color textColor,
  ) {
    final lastRefresh = _lastMidnightRefreshMs;
    final fajrArmed = !_missingAdhanAlarms.contains(100);
    final refreshLabel = PrayerFocusHelpers.lastRefreshLabel(lastRefresh ?? 0);
    final Color fajrColor;
    final String fajrText;
    if (_adhanCheckFailed) {
      fajrColor = textColor.withValues(alpha: 0.6);
      fajrText = 'تعذّر فحص المنبهات';
    } else if (fajrArmed) {
      fajrColor = gold;
      fajrText = 'أذان الفجر مجدول ✓';
    } else {
      fajrColor = (isDark ? AppTokens.orangeBright : AppTokens.orangeDeep);
      fajrText = 'أذان الفجر غير مجدول ⚠';
    }
    return GoldCard(
      borderRadius: BorderRadius.circular(14.r),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 10.h),
        child: Row(
          children: [
            Icon(Icons.alarm_rounded, color: gold, size: 18.sp),
            SizedBox(width: 8.w),
            Expanded(
              child: Text(
                'آخر تحديث لمنتصف الليل: $refreshLabel',
                style: TextStyle(
                  fontFamily: AppConsts.expoArabic,
                  fontSize: 12.sp,
                  color: textColor.withValues(alpha: 0.75),
                ),
              ),
            ),
            Text(
              fajrText,
              style: TextStyle(
                fontFamily: AppConsts.expoArabic,
                fontSize: 12.sp,
                fontWeight: FontWeight.bold,
                color: fajrColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── Feature Card ───────────────────────────────────────────────────────────

  Widget _buildFeatureCard(
    bool isDark,
    Color cardBg,
    Color gold,
    Color textColor,
  ) {
    // Same GoldCard inner glow as صلوات اليوم (Yousef, 2026-12-19).
    return GoldCard(
      borderRadius: BorderRadius.circular(20.r),
      child: Column(
        children: [
          Container(
            padding: EdgeInsets.all(16.w),
            decoration: BoxDecoration(
              color: gold.withValues(alpha: 0.12),
              borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
            ),
            child: Row(
              children: [
                Icon(Icons.mosque_rounded, color: gold, size: 24.sp),
                SizedBox(width: 12.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'شاشة التركيز للصلاة',
                        style: TextStyle(
                          fontFamily: AppConsts.expoArabic,
                          fontSize: 16.sp,
                          fontWeight: FontWeight.bold,
                          color: gold,
                        ),
                      ),
                      Text(
                        'تظهر فوق التطبيقات عند كل أذان',
                        style: TextStyle(
                          fontFamily: AppConsts.expoArabic,
                          fontSize: 12.sp,
                          color: textColor.withValues(alpha: 0.7),
                        ),
                      ),
                    ],
                  ),
                ),
                MetallicSwitch(value: _isEnabled, onChanged: _toggleFeature),
              ],
            ),
          ),
          if (!_hasOverlayPermission)
            InkWell(
              onTap: _requestOverlayPermission,
              child: Container(
                padding: EdgeInsets.all(14.w),
                decoration: BoxDecoration(
                  color: AppTokens.goldBright.withValues(alpha: 0.08),
                  border: Border(
                    top: BorderSide(
                      color: AppTokens.goldBright.withValues(alpha: 0.3),
                    ),
                  ),
                  borderRadius: BorderRadius.vertical(
                    bottom: Radius.circular(20.r),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      color: isDark
                          ? AppTokens.goldBright
                          : AppTokens.goldOnLight,
                      size: 18.sp,
                    ),
                    SizedBox(width: 8.w),
                    Expanded(
                      child: Text(
                        'اضغط لمنح صلاحية الظهور فوق التطبيقات',
                        style: TextStyle(
                          fontFamily: AppConsts.expoArabic,
                          fontSize: 13.sp,
                          color: isDark
                              ? AppTokens.goldOnLight
                              : AppTokens.goldOnLight,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.arrow_forward_ios_rounded,
                      color: isDark
                          ? AppTokens.goldBright
                          : AppTokens.goldOnLight,
                      size: 13.sp,
                    ),
                  ],
                ),
              ),
            ),
          if (_hasOverlayPermission) ...[
            // إعداد: التذكير قبل الأذان
            _buildSettingRow(
              icon: Icons.notifications_active_outlined,
              label: 'تذكير قبل الأذان',
              gold: gold,
              textColor: textColor,
              isDark: isDark,
              child: GoldDropdownButton<int>(
                alignment: AlignmentDirectional.center,
                value: _preAdhanMinutes,
                underline: const SizedBox(),
                style: TextStyle(
                  fontFamily: AppConsts.cairo,
                  fontSize: 13.sp,
                  color: gold,
                ),
                items: const [
                  DropdownMenuItem(value: 0, child: Text('معطّل')),
                  DropdownMenuItem(value: 5, child: Text('5 دق')),
                  DropdownMenuItem(value: 10, child: Text('10 دق')),
                  DropdownMenuItem(value: 15, child: Text('15 دق')),
                  DropdownMenuItem(value: 20, child: Text('20 دق')),
                  DropdownMenuItem(value: 30, child: Text('30 دق')),
                ],
                onChanged: (v) async {
                  if (v == null) return;
                  // Proposal #9: the reschedule is silent and debounced
                  // 12s inside Kotlin — show a pending state now and
                  // confirm it from the native timestamp (see
                  // _confirmPreAdhanScheduled), never from the channel
                  // return alone.
                  final changeMs = DateTime.now().millisecondsSinceEpoch;
                  setState(() {
                    _preAdhanMinutes = v;
                    _preAdhanScheduleState = 'pending';
                    _preAdhanChangeMs = changeMs;
                  });
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setInt('pre_adhan_reminder_minutes', v);
                  try {
                    await _channel.invokeMethod('setPreAdhanReminderMinutes', {
                      'minutes': v,
                    });
                    // P2-12 (Rule 28): this reschedules the 6000+i
                    // pre-adhan overlay alarms; log the outcome with the
                    // failure type so a stale reminder has Dart-side evidence.
                    AppLogger.log(
                      'PrayerFocusOverlay',
                      'setPreAdhanReminderMinutes ok minutes=$v (pre-adhan alarms 6000+i)',
                    );
                  } on MissingPluginException catch (e) {
                    AppLogger.log(
                      'PrayerFocusOverlay',
                      'setPreAdhanReminderMinutes FAILED MissingPluginException minutes=$v: $e',
                    );
                    if (mounted) {
                      setState(() => _preAdhanScheduleState = 'idle');
                    }
                    return;
                  } catch (e) {
                    AppLogger.log(
                      'PrayerFocusOverlay',
                      'setPreAdhanReminderMinutes FAILED ${e.runtimeType} minutes=$v: $e',
                    );
                    if (mounted) {
                      setState(() => _preAdhanScheduleState = 'idle');
                    }
                    return;
                  }
                  _confirmPreAdhanScheduled(changeMs);
                },
              ),
            ),
            // Proposal #9: subtle scheduling state under the pre-adhan
            // row — pending while the native 12s debounce is in flight,
            // "تمت الجدولة" once confirmed (auto-hides after a few seconds).
            if (_preAdhanScheduleState != 'idle')
              Container(
                width: double.infinity,
                padding: EdgeInsets.fromLTRB(46.w, 0, 14.w, 8.h),
                child: Text(
                  _preAdhanScheduleState == 'done'
                      ? 'تمت الجدولة ✓'
                      : 'جارٍ جدولة التذكير…',
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    fontSize: 11.sp,
                    color: _preAdhanScheduleState == 'done'
                        ? gold
                        : textColor.withValues(alpha: 0.7),
                  ),
                ),
              ),
            // إعداد: وقت التأجيل
            _buildSettingRow(
              icon: Icons.snooze_rounded,
              label: 'تأجيل التذكير',
              gold: gold,
              textColor: textColor,
              isDark: isDark,
              child: GoldDropdownButton<int>(
                alignment: AlignmentDirectional.center,
                value: _snoozeDuration,
                underline: const SizedBox(),
                style: TextStyle(
                  fontFamily: AppConsts.cairo,
                  fontSize: 13.sp,
                  color: gold,
                ),
                items: const [
                  DropdownMenuItem(value: 3, child: Text('3 دق')),
                  DropdownMenuItem(value: 5, child: Text('5 دق')),
                  DropdownMenuItem(value: 10, child: Text('10 دق')),
                  DropdownMenuItem(value: 15, child: Text('15 دق')),
                ],
                onChanged: (v) async {
                  if (v == null) return;
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setInt('focus_snooze_duration', v);
                  setState(() => _snoozeDuration = v);
                },
              ),
            ),
            // زر معاينة نافذة التنبيه الحديثة — Proposal #10: اختيار
            // الصلاة المراد معاينتها بدلاً من العصر الثابتة (102).
            Container(
              padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 6.h),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: gold.withValues(alpha: 0.12)),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: _previewSelectedPrayer,
                      child: Row(
                        children: [
                          Icon(
                            Icons.remove_red_eye_outlined,
                            size: 16.sp,
                            color: gold,
                          ),
                          SizedBox(width: 8.w),
                          Text(
                            'معاينة نافذة التنبيه',
                            style: TextStyle(
                              fontFamily: AppConsts.expoArabic,
                              fontSize: 13.sp,
                              color: gold,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const Spacer(),
                          Icon(
                            Icons.arrow_forward_ios_rounded,
                            size: 12.sp,
                            color: gold,
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(width: 8.w),
                  GoldDropdownButton<int>(
                    alignment: AlignmentDirectional.center,
                    value: _previewPrayerIndex,
                    underline: const SizedBox(),
                    style: TextStyle(
                      fontFamily: AppConsts.cairo,
                      fontSize: 13.sp,
                      color: gold,
                    ),
                    items: List.generate(_prayers.length, (i) {
                      final name =
                          (_prayers[i] == 'الظهر' &&
                              DateTime.now().weekday == DateTime.friday)
                          ? 'الجمعة'
                          : _prayers[i];
                      return DropdownMenuItem(value: i, child: Text(name));
                    }),
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() => _previewPrayerIndex = v);
                    },
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSettingRow({
    required IconData icon,
    required String label,
    required Color gold,
    required Color textColor,
    required bool isDark,
    required Widget child,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 8.h),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: gold.withValues(alpha: 0.12))),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16.sp, color: gold),
          SizedBox(width: 8.w),
          Text(
            label,
            style: TextStyle(
              fontFamily: AppConsts.expoArabic,
              fontSize: 13.sp,
              color: textColor.withValues(alpha: 0.8),
            ),
          ),
          const Spacer(),
          child,
        ],
      ),
    );
  }

  // ─── Today Prayers Card ─────────────────────────────────────────────────────

  Widget _buildTodayCard(
    bool isDark,
    Color cardBg,
    Color gold,
    Color textColor,
  ) {
    final doneCount = _todayStatus.values.where((s) => s != null).length;
    // Streak section gets the GoldCard inner lighting (Yousef,
    // 2026-12-17): bright gold frame + warm inner glow separating it
    // from the pure-black page, same treatment as the app cards.
    return GoldCard(
      borderRadius: BorderRadius.circular(20.r),
      child: Column(
        children: [
          // Header
          Container(
            padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
            decoration: BoxDecoration(
              color: gold.withValues(alpha: 0.1),
              borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
            ),
            child: Row(
              children: [
                Icon(Icons.check_circle_outline, color: gold, size: 22.sp),
                SizedBox(width: 10.w),
                Text(
                  'صلوات اليوم',
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    fontSize: 16.sp,
                    fontWeight: FontWeight.bold,
                    color: gold,
                  ),
                ),
                const Spacer(),
                Text(
                  '$doneCount / 5',
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    fontSize: 14.sp,
                    fontWeight: FontWeight.bold,
                    color: gold,
                  ),
                ),
              ],
            ),
          ),

          // 5 صلوات — السلسلة موحدة لجميع الصلوات (Proposal #12: لم يعد
          // لكل صلاة streak مستقل)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 16.h, horizontal: 8.w),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: List.generate(_prayers.length, (i) {
                final prayer = _prayers[i];
                final status = _todayStatus[prayer];
                final isDone = status != null;
                final isOnTime = status == 'ontime';
                final circleColor = isDone
                    ? (isOnTime
                          ? gold
                          : (isDark
                                ? AppTokens.orangeBright
                                : AppTokens.orangeDeep))
                    : gold.withValues(alpha: 0.12);
                final borderColor = isDone
                    ? (isOnTime
                          ? gold
                          : (isDark
                                ? AppTokens.orangeBright
                                : AppTokens.orangeDeep))
                    : gold.withValues(alpha: 0.4);

                return Column(
                  children: [
                    // دائرة الصلاة
                    GestureDetector(
                      onTap: () => _markPrayer(prayer),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        width: 58.w,
                        height: 58.w,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: circleColor,
                          border: Border.all(color: borderColor, width: 2),
                          boxShadow: isDone
                              ? [
                                  BoxShadow(
                                    color: borderColor.withValues(alpha: 0.35),
                                    blurRadius: 8,
                                    spreadRadius: 1,
                                  ),
                                ]
                              : [],
                        ),
                        child: Center(
                          child: Stack(
                            clipBehavior: Clip.none,
                            alignment: Alignment.center,
                            children: [
                              Image.asset(
                                _prayerImages[i],
                                width: 30.w,
                                height: 30.w,
                                errorBuilder: (context, error, stackTrace) =>
                                    Icon(
                                      Icons.mosque,
                                      size: 22.sp,
                                      color: isDone ? AppTokens.white : gold,
                                    ),
                              ),
                              if (isDone)
                                Positioned(
                                  bottom: -4,
                                  right: -4,
                                  child: Container(
                                    padding: EdgeInsets.all(2.w),
                                    decoration: BoxDecoration(
                                      color: isOnTime
                                          ? gold
                                          : (isDark
                                                ? AppTokens.orangeBright
                                                : AppTokens.orangeDeep),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: circleColor,
                                        width: 1.5,
                                      ),
                                    ),
                                    child: Text(
                                      isOnTime ? '✓' : '⏳',
                                      style: TextStyle(
                                        color: AppTokens.white,
                                        fontSize: 8.sp,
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
                    SizedBox(height: 6.h),
                    // اسم الصلاة
                    Text(
                      (prayer == 'الظهر' &&
                              DateTime.now().weekday == DateTime.friday)
                          ? 'الجمعة'
                          : prayer,
                      style: TextStyle(
                        fontFamily: AppConsts.expoArabic,
                        fontSize: 10.sp,
                        color: isDone
                            ? borderColor
                            : textColor.withValues(alpha: 0.7),
                        fontWeight: isDone
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
                    SizedBox(height: 14.h),
                  ],
                );
              }),
            ),
          ),

          // Progress bar
          Padding(
            padding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 16.h),
            child: Column(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6.r),
                  child: LinearProgressIndicator(
                    value: doneCount / 5.0,
                    backgroundColor: gold.withValues(alpha: 0.1),
                    valueColor: AlwaysStoppedAnimation(gold),
                    minHeight: 7.h,
                  ),
                ),
                SizedBox(height: 6.h),
                Text(
                  _progressMessage(doneCount),
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    fontSize: 11.sp,
                    color: textColor.withValues(alpha: 0.7),
                  ),
                  textAlign: TextAlign.center,
                ),
                // Proposal #2/#6: one streak, labelled — the same number
                // the overlay/modal show, displayed on the screen too
                // instead of only `doneCount / 5`.
                SizedBox(height: 10.h),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 14.w,
                    vertical: 6.h,
                  ),
                  decoration: BoxDecoration(
                    color: gold.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(20.r),
                  ),
                  child: Text(
                    PrayerFocusHelpers.streakLabel(_unifiedStreak),
                    style: TextStyle(
                      fontFamily: AppConsts.expoArabic,
                      fontSize: 13.sp,
                      fontWeight: FontWeight.bold,
                      color: gold,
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

  // ─── Helpers for Hijri and Dates ──────────────────────────────────────────

  String _getHijriDateString(DateTime date) {
    try {
      final prayerService = PrayerService();
      final h = PrayerService.getHijriWithOffset(
        prayerService.hijriOffset,
        date,
      );
      return '${h.hDay} ${h.longMonthName} ${h.hYear} هـ';
    } catch (_) {
      return '';
    }
  }

  int _getDayDoneCount(DateTime date) {
    final key = DateFormat('yyyy-MM-dd').format(date);
    final log = _monthLog[key];
    if (log == null) return 0;
    return log.values.where((v) => v != null).length;
  }

  // ─── Calendar Card ──────────────────────────────────────────────────────────

  Widget _buildCalendarCard(
    bool isDark,
    Color cardBg,
    Color gold,
    Color textColor,
  ) {
    final now = DateTime.now();
    final displayMonth = DateTime(
      now.year,
      now.month + _calendarMonthOffset,
      1,
    );
    final daysInMonth = DateUtils.getDaysInMonth(
      displayMonth.year,
      displayMonth.month,
    );
    final firstWeekday = DateTime(
      displayMonth.year,
      displayMonth.month,
      1,
    ).weekday;

    final arabicMonths = [
      '',
      'يناير',
      'فبراير',
      'مارس',
      'أبريل',
      'مايو',
      'يونيو',
      'يوليو',
      'أغسطس',
      'سبتمبر',
      'أكتوبر',
      'نوفمبر',
      'ديسمبر',
    ];
    final shortDays = ['إث', 'ثل', 'أر', 'خم', 'جم', 'سب', 'أح'];

    final selectedDayStr = DateFormat(
      'EEEE، d MMMM yyyy',
      'ar',
    ).format(_selectedCalendarDate);
    final selectedHijriStr = _getHijriDateString(_selectedCalendarDate);
    final selectedDoneCount = _getDayDoneCount(_selectedCalendarDate);

    // Same GoldCard inner glow as صلوات اليوم (Yousef, 2026-12-19).
    return GoldCard(
      borderRadius: BorderRadius.circular(20.r),
      child: Column(
        children: [
          // Header: Navigation
          Container(
            padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
            decoration: BoxDecoration(
              color: gold.withValues(alpha: 0.1),
              borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
            ),
            child: Row(
              children: [
                Icon(Icons.calendar_month_rounded, color: gold, size: 22.sp),
                SizedBox(width: 10.w),
                Text(
                  '${arabicMonths[displayMonth.month]} ${displayMonth.year}',
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    fontSize: 16.sp,
                    fontWeight: FontWeight.bold,
                    color: gold,
                  ),
                ),
                const Spacer(),
                IconButton(
                  // Right button = previous month; chevron_left mirrors
                  // to point right in RTL.
                  icon: Icon(Icons.chevron_left, color: gold, size: 22.sp),
                  onPressed: () => setState(() => _calendarMonthOffset--),
                  padding: EdgeInsets.zero,
                  constraints: BoxConstraints(minWidth: 32.w, minHeight: 32.w),
                ),
                IconButton(
                  icon: Icon(
                    // Left button = next month; chevron_right mirrors
                    // to point left in RTL.
                    Icons.chevron_right,
                    color: _calendarMonthOffset < 0
                        ? gold
                        : gold.withValues(alpha: 0.3),
                    size: 22.sp,
                  ),
                  onPressed: _calendarMonthOffset < 0
                      ? () => setState(() => _calendarMonthOffset++)
                      : null,
                  padding: EdgeInsets.zero,
                  constraints: BoxConstraints(minWidth: 32.w, minHeight: 32.w),
                ),
              ],
            ),
          ),

          // Selected Day Header Display (Matching Image 1)
          Container(
            width: double.infinity,
            margin: EdgeInsets.fromLTRB(14.w, 14.h, 14.w, 8.h),
            padding: EdgeInsets.all(12.w),
            decoration: BoxDecoration(
              color: gold.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(14.r),
              border: Border.all(color: gold.withValues(alpha: 0.15)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        selectedDayStr,
                        style: TextStyle(
                          fontFamily: AppConsts.expoArabic,
                          fontSize: 14.sp,
                          fontWeight: FontWeight.bold,
                          color: textColor,
                        ),
                      ),
                      if (selectedHijriStr.isNotEmpty) ...[
                        SizedBox(height: 2.h),
                        Text(
                          selectedHijriStr,
                          style: TextStyle(
                            fontFamily: AppConsts.cairo,
                            fontSize: 11.5.sp,
                            color: gold,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 10.w,
                    vertical: 6.h,
                  ),
                  decoration: BoxDecoration(
                    color: selectedDoneCount == 5
                        ? gold.withValues(alpha: 0.2)
                        : (selectedDoneCount > 0
                              ? gold.withValues(alpha: 0.15)
                              : gold.withValues(alpha: 0.08)),
                    borderRadius: BorderRadius.circular(10.r),
                  ),
                  child: Text(
                    '$selectedDoneCount / 5 صلوات',
                    style: TextStyle(
                      fontFamily: AppConsts.expoArabic,
                      fontSize: 11.sp,
                      fontWeight: FontWeight.bold,
                      color: selectedDoneCount == 5
                          ? gold
                          : (selectedDoneCount > 0
                                ? gold
                                : textColor.withValues(alpha: 0.6)),
                    ),
                  ),
                ),
              ],
            ),
          ),

          Padding(
            padding: EdgeInsets.all(12.w),
            child: Column(
              children: [
                // أيام الأسبوع
                Row(
                  children: shortDays
                      .map(
                        (d) => Expanded(
                          child: Center(
                            child: Text(
                              d,
                              style: TextStyle(
                                fontFamily: AppConsts.expoArabic,
                                fontSize: 10.sp,
                                color: textColor.withValues(alpha: 0.7),
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
                SizedBox(height: 8.h),

                // الشبكة
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 7,
                    childAspectRatio: 0.9,
                  ),
                  itemCount: firstWeekday - 1 + daysInMonth,
                  itemBuilder: (ctx, index) {
                    if (index < firstWeekday - 1) return const SizedBox();
                    final day = index - (firstWeekday - 1) + 1;
                    final dayDate = DateTime(
                      displayMonth.year,
                      displayMonth.month,
                      day,
                    );
                    final key = DateFormat('yyyy-MM-dd').format(dayDate);
                    final log = _monthLog[key];
                    final isToday =
                        dayDate.year == now.year &&
                        dayDate.month == now.month &&
                        day == now.day;
                    final isSelected =
                        dayDate.year == _selectedCalendarDate.year &&
                        dayDate.month == _selectedCalendarDate.month &&
                        dayDate.day == _selectedCalendarDate.day;
                    final isFuture = dayDate.isAfter(now);

                    int ontime = 0, late = 0;
                    if (log != null) {
                      for (final v in log.values) {
                        if (v == 'ontime') ontime++;
                        if (v == 'late') late++;
                      }
                    }
                    final total = ontime + late;

                    Color dotColor;
                    if (isFuture || total == 0) {
                      dotColor = AppTokens.transparent;
                    } else if (total == 5 && ontime == 5) {
                      dotColor = isDark
                          ? AppTokens.greenBright
                          : AppTokens.greenOnTime;
                    } else if (total == 5) {
                      dotColor = isDark
                          ? AppTokens.orangeBright
                          : AppTokens.orangeDeep;
                    } else if (total > 0) {
                      dotColor = AppTokens.redBright;
                    } else {
                      dotColor = AppTokens.transparent;
                    }

                    return InkWell(
                      onTap: () {
                        setState(() => _selectedCalendarDate = dayDate);
                        _showDayDetails(
                          context,
                          dayDate,
                          log,
                          isDark,
                          cardBg,
                          gold,
                          textColor,
                        );
                      },
                      borderRadius: BorderRadius.circular(20.r),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 30.w,
                            height: 30.w,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isSelected
                                  ? gold
                                  : (isToday
                                        ? gold.withValues(alpha: 0.25)
                                        : AppTokens.transparent),
                              border: isToday && !isSelected
                                  ? Border.all(color: gold, width: 1.5)
                                  : null,
                            ),
                            child: Center(
                              child: Text(
                                '$day',
                                style: TextStyle(
                                  fontFamily: AppConsts.expoArabic,
                                  fontSize: 11.sp,
                                  color: isSelected
                                      ? AppTokens.white
                                      : (isToday
                                            ? gold
                                            : textColor.withValues(alpha: 0.7)),
                                  fontWeight: (isToday || isSelected)
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: 2.h),
                          Container(
                            width: 6.w,
                            height: 6.w,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: dotColor,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),

                // Legend
                SizedBox(height: 8.h),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _legendDot(
                      isDark ? AppTokens.greenBright : AppTokens.greenOnTime,
                      'في وقتها',
                    ),
                    SizedBox(width: 14.w),
                    _legendDot(
                      isDark ? AppTokens.orangeBright : AppTokens.orangeDeep,
                      'متأخر',
                    ),
                    SizedBox(width: 14.w),
                    _legendDot(AppTokens.redBright, 'فروض ناقصة'),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ─── Weekly Completion Curve Card (Matching Image 2) ────────────────────────

  Widget _buildWeeklyCompletionCard(
    bool isDark,
    Color cardBg,
    Color gold,
    Color textColor,
  ) {
    final now = DateTime.now();
    final displayMonth = DateTime(
      now.year,
      now.month + _calendarMonthOffset,
      1,
    );
    final daysInMonth = DateUtils.getDaysInMonth(
      displayMonth.year,
      displayMonth.month,
    );

    // P1-4: expected counts come from the active prayer cycle, not the
    // civil day. Before Fajr the active day is yesterday, so last night's
    // prayers count under yesterday and the civil "today" is still ahead.
    final cycleDay = _activeCycleDay();
    final activeDay = DateTime.parse(cycleDay.activeKey);

    // Proposal #13: weeks are Saturday–Friday, not calendar slices
    // (days 1–7, 8–14…) — shared helper, tested in
    // prayer_focus_helpers_test.dart.
    final buckets = PrayerFocusHelpers.weekBucketsForMonth(
      displayMonth.year,
      displayMonth.month,
    );

    final List<double> weeklyRates = [];

    for (int w = 0; w < 5; w++) {
      final startDay = buckets[w].startDay;
      final endDay = buckets[w].endDay;
      if (startDay <= 0 || startDay > daysInMonth) {
        weeklyRates.add(0.0);
        continue;
      }

      int completed = 0;
      int expected = 0;

      for (int d = startDay; d <= endDay; d++) {
        final date = DateTime(displayMonth.year, displayMonth.month, d);
        if (date.isBefore(_trackingStartDate)) continue;
        // In cycle terms the days after the active cycle day have not
        // happened yet — including the civil "today" before Fajr.
        if (date.isAfter(activeDay)) continue;

        final key = DateFormat('yyyy-MM-dd').format(date);
        final bool isCycleDay = key == cycleDay.activeKey;
        final int dayExpected = isCycleDay ? cycleDay.passedCount : 5;
        if (dayExpected <= 0) continue;

        expected += dayExpected;
        final log = _monthLog[key];
        if (log != null) {
          completed += log.values.where((v) => v != null).length;
        }
      }

      final rate = expected > 0 ? (completed / expected) * 100.0 : 0.0;
      weeklyRates.add(rate);
    }

    // Same GoldCard inner glow as صلوات اليوم (Yousef, 2026-12-19).
    return GoldCard(
      borderRadius: BorderRadius.circular(20.r),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
            decoration: BoxDecoration(
              color: gold.withValues(alpha: 0.1),
              borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
            ),
            child: Row(
              children: [
                Icon(Icons.show_chart_rounded, color: gold, size: 22.sp),
                SizedBox(width: 10.w),
                Text(
                  'إتمام الصلاة الأسبوعي',
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    fontSize: 16.sp,
                    fontWeight: FontWeight.bold,
                    color: gold,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(16.w, 16.h, 16.w, 12.h),
            child: SizedBox(
              height: 180.h,
              child: CustomPaint(
                size: Size.infinite,
                painter: WeeklyCompletionSplinePainter(
                  weeklyRates: weeklyRates,
                  isDark: isDark,
                  primaryColor: gold,
                  textColor: textColor,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ─── Weekly Consistency Bar Chart (Matching Image 2 & 3) ───────────────────

  Widget _buildWeeklyConsistencyCard(
    bool isDark,
    Color cardBg,
    Color gold,
    Color textColor,
  ) {
    final now = DateTime.now();
    final displayMonth = DateTime(
      now.year,
      now.month + _calendarMonthOffset,
      1,
    );
    final daysInMonth = DateUtils.getDaysInMonth(
      displayMonth.year,
      displayMonth.month,
    );

    // P1-4: expected counts come from the active prayer cycle, not the
    // civil day. Before Fajr the active day is yesterday, so last night's
    // prayers count under yesterday and the civil "today" is still ahead.
    final cycleDay = _activeCycleDay();
    final activeDay = DateTime.parse(cycleDay.activeKey);

    // Proposal #13: weeks are Saturday–Friday, not calendar slices
    // (days 1–7, 8–14…) — shared helper, tested in
    // prayer_focus_helpers_test.dart.
    final buckets = PrayerFocusHelpers.weekBucketsForMonth(
      displayMonth.year,
      displayMonth.month,
    );

    final List<int> onTimeList = [];
    final List<int> lateList = [];
    final List<int> missedList = [];

    for (int w = 0; w < 5; w++) {
      final startDay = buckets[w].startDay;
      final endDay = buckets[w].endDay;
      if (startDay <= 0 || startDay > daysInMonth) {
        onTimeList.add(0);
        lateList.add(0);
        missedList.add(0);
        continue;
      }

      int ot = 0;
      int lt = 0;
      int expected = 0;

      for (int d = startDay; d <= endDay; d++) {
        final date = DateTime(displayMonth.year, displayMonth.month, d);
        if (date.isBefore(_trackingStartDate)) continue;
        // In cycle terms the days after the active cycle day have not
        // happened yet — including the civil "today" before Fajr.
        if (date.isAfter(activeDay)) continue;

        final key = DateFormat('yyyy-MM-dd').format(date);
        final bool isCycleDay = key == cycleDay.activeKey;
        final int dayExpected = isCycleDay ? cycleDay.passedCount : 5;
        if (dayExpected <= 0) continue;

        expected += dayExpected;
        final log = _monthLog[key];
        if (log != null) {
          for (var v in log.values) {
            if (v == 'ontime') ot++;
            if (v == 'late') lt++;
          }
        }
      }

      final ms = (expected - (ot + lt)).clamp(0, expected);
      onTimeList.add(ot);
      lateList.add(lt);
      missedList.add(ms);
    }

    // Same GoldCard inner glow as صلوات اليوم (Yousef, 2026-12-19).
    return GoldCard(
      borderRadius: BorderRadius.circular(20.r),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
            decoration: BoxDecoration(
              color: gold.withValues(alpha: 0.1),
              borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
            ),
            child: Row(
              children: [
                Icon(Icons.equalizer_rounded, color: gold, size: 22.sp),
                SizedBox(width: 10.w),
                Text(
                  'ما مدى انتظامك؟',
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    fontSize: 16.sp,
                    fontWeight: FontWeight.bold,
                    color: gold,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(16.w, 16.h, 16.w, 8.h),
            child: SizedBox(
              height: 180.h,
              child: CustomPaint(
                size: Size.infinite,
                painter: WeeklyConsistencyBarPainter(
                  onTimeList: onTimeList,
                  lateList: lateList,
                  missedList: missedList,
                  isDark: isDark,
                  textColor: textColor,
                  onTimeColor: isDark
                      ? AppTokens.greenBright
                      : AppTokens.greenOnTime,
                  lateColor: isDark
                      ? AppTokens.orangeBright
                      : AppTokens.orangeDeep,
                  missedColor: AppTokens.redBright,
                ),
              ),
            ),
          ),
          // Legend (Matching Image 3)
          Padding(
            padding: EdgeInsets.only(bottom: 14.h),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _barLegendItem(AppTokens.redBright, 'فاتتني (Missed)'),
                SizedBox(width: 14.w),
                _barLegendItem(
                  isDark ? AppTokens.orangeBright : AppTokens.orangeDeep,
                  'متأخراً (Late)',
                ),
                SizedBox(width: 14.w),
                _barLegendItem(
                  isDark ? AppTokens.greenBright : AppTokens.greenOnTime,
                  'في وقتها (On Time)',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _barLegendItem(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12.w,
          height: 12.w,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3.r),
          ),
        ),
        SizedBox(width: 5.w),
        Text(
          label,
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            fontSize: 10.sp,
            color: context.isDarkMode
                ? AppTokens.disabledOnLight
                : AppTokens.mutedGoldOnLight,
          ),
        ),
      ],
    );
  }

  // ─── Delay Habits Card (Matching Image 3) ───────────────────────────────────

  Widget _buildDelayHabitsCard(
    bool isDark,
    Color cardBg,
    Color gold,
    Color textColor,
  ) {
    final Map<String, int> prayerDelayCount = {};
    final Map<String, int> prayerOnTimeCount = {};
    for (var p in _prayers) {
      prayerDelayCount[p] = 0;
      prayerOnTimeCount[p] = 0;
    }

    for (var log in _monthLog.values) {
      for (var p in _prayers) {
        final status = log[p];
        if (status == 'late') {
          prayerDelayCount[p] = (prayerDelayCount[p] ?? 0) + 1;
        } else if (status == 'ontime') {
          prayerOnTimeCount[p] = (prayerOnTimeCount[p] ?? 0) + 1;
        }
      }
    }

    String? mostDelayedPrayer;
    int maxDelay = 0;
    for (var entry in prayerDelayCount.entries) {
      if (entry.value > maxDelay) {
        maxDelay = entry.value;
        mostDelayedPrayer = entry.key;
      }
    }

    final bool hasDelays = maxDelay > 0 && mostDelayedPrayer != null;

    // Same GoldCard inner glow as صلوات اليوم (Yousef, 2026-12-19).
    return GoldCard(
      borderRadius: BorderRadius.circular(20.r),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
            decoration: BoxDecoration(
              color: gold.withValues(alpha: 0.1),
              borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
            ),
            child: Row(
              children: [
                Icon(Icons.psychology_alt_outlined, color: gold, size: 22.sp),
                SizedBox(width: 10.w),
                Text(
                  'تحليل وتوقيت الصلوات',
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    fontSize: 16.sp,
                    fontWeight: FontWeight.bold,
                    color: gold,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.all(16.w),
            child: Column(
              children: [
                Container(
                  padding: EdgeInsets.all(12.w),
                  decoration: BoxDecoration(
                    color: hasDelays
                        ? AppTokens.redBright.withValues(alpha: 0.08)
                        : gold.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12.r),
                    border: Border.all(
                      color: hasDelays
                          ? AppTokens.redBright.withValues(alpha: 0.2)
                          : gold.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        hasDelays
                            ? Icons.lightbulb_outline_rounded
                            : Icons.check_circle_outline_rounded,
                        color: hasDelays ? AppTokens.redBright : gold,
                        size: 20.sp,
                      ),
                      SizedBox(width: 10.w),
                      Expanded(
                        child: Text(
                          hasDelays
                              ? 'أكثر صلاة بحاجة لمزيد من الحرص: $mostDelayedPrayer'
                              : 'أحسنت! لا يوجد تأخير مسجل في صلواتك',
                          style: TextStyle(
                            fontFamily: AppConsts.expoArabic,
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.bold,
                            color: hasDelays ? AppTokens.redBright : gold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 14.h),
                ..._prayers.map((p) {
                  final ot = prayerOnTimeCount[p] ?? 0;
                  final dl = prayerDelayCount[p] ?? 0;
                  final total = ot + dl;
                  final onTimePct = total > 0 ? (ot / total) : 1.0;

                  return Padding(
                    padding: EdgeInsets.only(bottom: 10.h),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              p,
                              style: TextStyle(
                                fontFamily: AppConsts.expoArabic,
                                fontSize: 12.sp,
                                color: textColor,
                              ),
                            ),
                            Text(
                              total > 0
                                  ? '${(onTimePct * 100).round()}% في وقتها'
                                  : 'لم تُسجل بعد',
                              style: TextStyle(
                                fontFamily: AppConsts.cairo,
                                fontSize: 11.sp,
                                color: total == 0
                                    ? textColor.withValues(alpha: 0.7)
                                    : (onTimePct >= 0.7
                                          ? gold
                                          : (isDark
                                                ? AppTokens.orangeBright
                                                : AppTokens.orangeDeep)),
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 4.h),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4.r),
                          child: LinearProgressIndicator(
                            value: total > 0 ? onTimePct : 0.0,
                            minHeight: 6.h,
                            backgroundColor:
                                (total > 0 ? AppTokens.redBright : textColor)
                                    .withValues(alpha: 0.15),
                            valueColor: AlwaysStoppedAnimation(
                              onTimePct >= 0.7 ? gold : AppTokens.goldOnLight,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ─── Day Details Dialog ─────────────────────────────────────────────────────

  void _showDayDetails(
    BuildContext context,
    DateTime date,
    Map<String, String?>? initialLog,
    bool isDark,
    Color cardBg,
    Color gold,
    Color textColor,
  ) {
    final dateKey = DateFormat('yyyy-MM-dd').format(date);
    final dateStr = DateFormat('yyyy-MM-dd', 'ar').format(date);
    final now = DateTime.now();

    showModalBottomSheet(
      context: context,
      backgroundColor: cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final currentLog = _monthLog[dateKey] ?? {};

            return Padding(
              padding: EdgeInsets.all(20.w),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    "سجل يوم $dateStr",
                    style: TextStyle(
                      fontFamily: AppConsts.expoArabic,
                      fontSize: 16.sp,
                      color: gold,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  SizedBox(height: 16.h),
                  ..._prayers.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final p = entry.value;
                    final status = currentLog[p];

                    String statusText = "اضغط للتسجيل";
                    Color statusColor = textColor.withValues(alpha: 0.7);
                    IconData iconData = Icons.radio_button_unchecked;

                    if (status == 'ontime') {
                      statusText = "في وقتها";
                      statusColor = gold;
                      iconData = Icons.check_circle;
                    } else if (status == 'late') {
                      statusText = "متأخراً";
                      statusColor = (isDark
                          ? AppTokens.orangeBright
                          : AppTokens.orangeDeep);
                      iconData = Icons.access_time_filled;
                    }

                    return InkWell(
                      onTap: () async {
                        if (date.isAfter(now)) return;

                        if (status != null) {
                          await _savePrayerStatusForDate(p, null, dateKey);
                          setModalState(() {});
                        } else {
                          final result = await showDialog<String>(
                            context: context,
                            builder: (dialogCtx) =>
                                _buildConfirmDialog(p, dialogCtx),
                          );
                          if (result != null) {
                            await _savePrayerStatusForDate(p, result, dateKey);
                            setModalState(() {});
                          }
                        }
                      },
                      borderRadius: BorderRadius.circular(10.r),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: 12.h,
                          horizontal: 8.w,
                        ),
                        child: Row(
                          children: [
                            Image.asset(
                              _prayerImages[idx],
                              width: 20.w,
                              height: 20.w,
                              errorBuilder: (context, error, stackTrace) =>
                                  Icon(Icons.mosque, size: 20.sp, color: gold),
                            ),
                            SizedBox(width: 12.w),
                            Text(
                              p,
                              style: TextStyle(
                                fontFamily: AppConsts.expoArabic,
                                fontSize: 14.sp,
                                color: textColor,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              statusText,
                              style: TextStyle(
                                fontFamily: AppConsts.cairo,
                                fontSize: 12.sp,
                                color: statusColor,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            SizedBox(width: 6.w),
                            Icon(iconData, color: statusColor, size: 18.sp),
                          ],
                        ),
                      ),
                    );
                  }),
                  SizedBox(height: 16.h),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _legendDot(Color color, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8.w,
          height: 8.w,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color),
        ),
        SizedBox(width: 4.w),
        Text(
          text,
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            fontSize: 9.sp,
            color: context.isDarkMode
                ? AppTokens.disabledOnLight
                : AppTokens.mutedGoldOnLight,
          ),
        ),
      ],
    );
  }

  // ─── Stats Card ─────────────────────────────────────────────────────────────

  Widget _buildStatsCard(
    bool isDark,
    Color cardBg,
    Color gold,
    Color textColor,
  ) {
    int totalOnTime = 0, totalLate = 0, totalMissed = 0;
    final now = DateTime.now();
    final displayMonth = DateTime(
      now.year,
      now.month + _calendarMonthOffset,
      1,
    );

    int expectedPrayers = 0;
    final monthStart = DateTime(displayMonth.year, displayMonth.month, 1);
    final monthEnd = DateTime(
      displayMonth.year,
      displayMonth.month,
      DateUtils.getDaysInMonth(displayMonth.year, displayMonth.month),
    );

    if (!monthEnd.isBefore(_trackingStartDate)) {
      final effectiveStart = _trackingStartDate.isAfter(monthStart)
          ? _trackingStartDate
          : monthStart;
      final effectiveEnd = now.isBefore(monthEnd)
          ? DateTime(now.year, now.month, now.day)
          : monthEnd;

      if (!effectiveStart.isAfter(effectiveEnd)) {
        if (displayMonth.year == now.year && displayMonth.month == now.month) {
          final daysBeforeToday = (DateTime(
            now.year,
            now.month,
            now.day,
          ).difference(effectiveStart).inDays).clamp(0, 31);
          expectedPrayers += daysBeforeToday * 5;

          // P1-4: today's expected count comes from the active prayer
          // cycle — the number of the cycle day's prayers whose time has
          // actually passed — not from civil `currentPrayer()`, which
          // reports Isha at 03:00 (adding 5 phantom "missed") and only
          // Fajr at 06:00. Before Fajr the active day is yesterday and
          // yesterday is already counted in `daysBeforeToday * 5`, so
          // today contributes 0.
          final cycleDay = _activeCycleDay();
          final todayCivilKey = DateFormat('yyyy-MM-dd').format(now);
          if (cycleDay.activeKey == todayCivilKey) {
            expectedPrayers += cycleDay.passedCount;
          }
        } else {
          final totalDays = (effectiveEnd.difference(effectiveStart).inDays + 1)
              .clamp(0, 31);
          expectedPrayers += totalDays * 5;
        }
      }
    }

    final monthEntries = _monthLog.entries.where((e) {
      try {
        final d = DateTime.parse(e.key);
        return d.year == displayMonth.year && d.month == displayMonth.month;
      } catch (_) {
        return false;
      }
    }).toList();

    for (final entry in monthEntries) {
      for (final status in entry.value.values) {
        if (status == 'ontime') {
          totalOnTime++;
        } else if (status == 'late') {
          totalLate++;
        }
      }
    }
    totalMissed = (expectedPrayers - (totalOnTime + totalLate)).clamp(
      0,
      expectedPrayers,
    );

    // Number of active tracking days in the current display month
    int trackedDaysInMonth = 0;
    for (
      int d = 1;
      d <= DateUtils.getDaysInMonth(displayMonth.year, displayMonth.month);
      d++
    ) {
      final date = DateTime(displayMonth.year, displayMonth.month, d);
      if (!date.isAfter(now) && !date.isBefore(_trackingStartDate)) {
        trackedDaysInMonth++;
      }
    }

    // Same GoldCard inner glow as صلوات اليوم (Yousef, 2026-12-19).
    return GoldCard(
      borderRadius: BorderRadius.circular(20.r),
      child: Column(
        children: [
          Container(
            padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
            decoration: BoxDecoration(
              color: gold.withValues(alpha: 0.1),
              borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
            ),
            child: Row(
              children: [
                Icon(Icons.bar_chart_rounded, color: gold, size: 22.sp),
                SizedBox(width: 10.w),
                Text(
                  'إحصائيات الشهر',
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    fontSize: 16.sp,
                    fontWeight: FontWeight.bold,
                    color: gold,
                  ),
                ),
              ],
            ),
          ),

          Padding(
            padding: EdgeInsets.all(16.w),
            child: Column(
              children: [
                Row(
                  children: [
                    _statBubble(
                      'في وقتها',
                      totalOnTime,
                      isDark ? AppTokens.greenBright : AppTokens.greenOnTime,
                      textColor,
                    ),
                    SizedBox(width: 8.w),
                    _statBubble(
                      'متأخراً',
                      totalLate,
                      (isDark ? AppTokens.orangeBright : AppTokens.orangeDeep),
                      textColor,
                    ),
                    SizedBox(width: 8.w),
                    _statBubble(
                      'فائتة',
                      totalMissed,
                      AppTokens.redBright,
                      textColor,
                    ),
                  ],
                ),
                SizedBox(height: 20.h),
                ..._prayers.map((prayer) {
                  int pOnTime = 0, pLate = 0;
                  for (final entry in monthEntries) {
                    final s = entry.value[prayer];
                    if (s == 'ontime') {
                      pOnTime++;
                    } else if (s == 'late') {
                      pLate++;
                    }
                  }
                  final pDone = pOnTime + pLate;
                  final pct = trackedDaysInMonth > 0
                      ? (pDone / trackedDaysInMonth)
                      : (pDone > 0 ? 1.0 : 0.0);

                  return Padding(
                    padding: EdgeInsets.only(bottom: 12.h),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 46.w,
                          child: Text(
                            prayer,
                            style: TextStyle(
                              fontFamily: AppConsts.expoArabic,
                              fontSize: 11.sp,
                              color: textColor.withValues(alpha: 0.65),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Stack(
                            children: [
                              Container(
                                height: 10.h,
                                decoration: BoxDecoration(
                                  color: textColor.withValues(alpha: 0.06),
                                  borderRadius: BorderRadius.circular(6.r),
                                ),
                              ),
                              FractionallySizedBox(
                                widthFactor: pct.clamp(0.0, 1.0),
                                child: Container(
                                  height: 10.h,
                                  decoration: BoxDecoration(
                                    color: pct > 0.8
                                        ? gold
                                        : pct > 0.4
                                        ? AppTokens.goldOnLight
                                        : (isDark
                                              ? AppTokens.orangeBright
                                              : AppTokens.orangeDeep),
                                    borderRadius: BorderRadius.circular(6.r),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statBubble(String label, int count, Color color, Color textColor) {
    return Expanded(
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 12.h),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(14.r),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '$count',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: AppConsts.expoArabic,
                fontSize: 22.sp,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: AppConsts.expoArabic,
                fontSize: 10.sp,
                color: textColor.withValues(alpha: 0.6),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── Confirm Dialog ─────────────────────────────────────────────────────────

  Widget _buildConfirmDialog(String prayer, BuildContext ctx) {
    // Unified GoldPopup shape (Yousef 2026-12-18: صلاتي popups
    // included) with polished status buttons keeping their colours.
    final dark = Theme.of(ctx).brightness == Brightness.dark;
    return Dialog(
      backgroundColor: AppTokens.transparent,
      surfaceTintColor: AppTokens.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: GoldCard(
        borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 26, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const GoldMedallion(icon: Icons.mosque_rounded),
              const SizedBox(height: 16),
              Text(
                'صلاة $prayer',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: AppConsts.expoArabic,
                  fontSize: 20.sp,
                  fontWeight: FontWeight.bold,
                  color: dark ? MetallicGold.cream : AppTokens.darkCardWarm,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'هل صليتَها في وقتها أم متأخراً؟',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: AppConsts.expoArabic,
                  fontSize: 15.sp,
                  color: dark
                      ? MetallicGold.cream.withValues(alpha: 0.78)
                      : AppTokens.mutedGoldOnLight,
                ),
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: SalatiStatusButton(
                      status: SalatiStatus.onTime,
                      icon: Icons.check_rounded,
                      label: 'في وقتها',
                      onPressed: () => Navigator.pop(ctx, 'ontime'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SalatiStatusButton(
                      status: SalatiStatus.late,
                      icon: Icons.hourglass_bottom_rounded,
                      label: 'متأخراً',
                      onPressed: () => Navigator.pop(ctx, 'late'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ─── Helpers ────────────────────────────────────────────────────────────────

  String _progressMessage(int count) {
    if (count == 0) return 'لم تُسجَّل أي صلاة بعد — اضغط على الدائرة لتسجيل';
    if (count == 5) return 'أتممتَ الصلوات الخمس! تقبّل الله طاعتك';
    return 'باقي ${5 - count} صلاة';
  }
}

// ─── Custom Chart Painters ──────────────────────────────────────────────────

class WeeklyCompletionSplinePainter extends CustomPainter {
  final List<double> weeklyRates;
  final bool isDark;
  final Color primaryColor;
  final Color textColor;

  WeeklyCompletionSplinePainter({
    required this.weeklyRates,
    required this.isDark,
    required this.primaryColor,
    required this.textColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const double leftPadding = 16.0;
    const double rightPadding = 48.0;
    const double topPadding = 16.0;
    const double bottomPadding = 36.0;

    final double chartWidth = size.width - leftPadding - rightPadding;
    final double chartHeight = size.height - topPadding - bottomPadding;

    final gridPaint = Paint()
      ..color = textColor.withValues(alpha: 0.12)
      ..strokeWidth = 1.0;

    final textPainter = TextPainter(textDirection: TextDirection.rtl);

    for (int i = 0; i <= 5; i++) {
      final pct = (100 - i * 20);
      final y = topPadding + (i / 5.0) * chartHeight;
      canvas.drawLine(
        Offset(leftPadding, y),
        Offset(leftPadding + chartWidth, y),
        gridPaint,
      );

      final textSpan = TextSpan(
        text: '$pct\n%',
        style: TextStyle(
          fontFamily: AppConsts.cairo,
          fontSize: 9.5.sp,
          height: 1.0,
          color: textColor.withValues(alpha: 0.7),
        ),
      );
      textPainter.text = textSpan;
      textPainter.layout();
      textPainter.paint(
        canvas,
        Offset(leftPadding + chartWidth + 6.0, y - (textPainter.height / 2)),
      );
    }

    if (weeklyRates.isEmpty) return;

    final points = <Offset>[];
    for (int i = 0; i < 5; i++) {
      final double x = leftPadding + (i / 4.0) * chartWidth;
      final double rate = (i < weeklyRates.length ? weeklyRates[i] : 0.0).clamp(
        0.0,
        100.0,
      );
      final double y = topPadding + (1.0 - (rate / 100.0)) * chartHeight;
      points.add(Offset(x, y));
    }

    final path = Path();
    path.moveTo(points.first.dx, points.first.dy);

    for (int i = 0; i < points.length - 1; i++) {
      final p0 = points[i];
      final p1 = points[i + 1];
      final midX = (p0.dx + p1.dx) / 2;
      final cp1 = Offset((midX + p0.dx) / 2, p0.dy);
      final cp2 = Offset((midX + p1.dx) / 2, p1.dy);
      path.cubicTo(cp1.dx, cp1.dy, cp2.dx, cp2.dy, p1.dx, p1.dy);
    }

    final fillPath = Path.from(path)
      ..lineTo(points.last.dx, topPadding + chartHeight)
      ..lineTo(points.first.dx, topPadding + chartHeight)
      ..close();

    final fillPaint = Paint()
      ..shader =
          LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              primaryColor.withValues(alpha: 0.35),
              primaryColor.withValues(alpha: 0.0),
            ],
          ).createShader(
            Rect.fromLTWH(leftPadding, topPadding, chartWidth, chartHeight),
          );

    canvas.drawPath(fillPath, fillPaint);

    final strokePaint = Paint()
      ..color = primaryColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(path, strokePaint);

    final dotPaint = Paint()..color = primaryColor;
    final dotBorderPaint = Paint()
      ..color = isDark ? AppTokens.black : AppTokens.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;

    for (int i = 0; i < points.length; i++) {
      final pt = points[i];
      canvas.drawCircle(pt, 5.0, dotPaint);
      canvas.drawCircle(pt, 5.0, dotBorderPaint);

      final textSpan = TextSpan(
        text: '${i + 1}',
        style: TextStyle(
          fontFamily: AppConsts.expoArabic,
          fontSize: 12.sp,
          fontWeight: FontWeight.bold,
          color: textColor.withValues(alpha: 0.75),
        ),
      );
      textPainter.text = textSpan;
      textPainter.layout();
      textPainter.paint(
        canvas,
        Offset(pt.dx - (textPainter.width / 2), topPadding + chartHeight + 6.0),
      );
    }

    final weekLabelSpan = TextSpan(
      text: 'أسبوع',
      style: TextStyle(
        fontFamily: AppConsts.expoArabic,
        fontSize: 11.sp,
        color: textColor.withValues(alpha: 0.7),
      ),
    );
    textPainter.text = weekLabelSpan;
    textPainter.layout();
    textPainter.paint(
      canvas,
      Offset(
        (leftPadding + (chartWidth / 2)) - (textPainter.width / 2),
        topPadding + chartHeight + 20.0,
      ),
    );
  }

  @override
  bool shouldRepaint(covariant WeeklyCompletionSplinePainter oldDelegate) =>
      true;
}

class WeeklyConsistencyBarPainter extends CustomPainter {
  final List<int> onTimeList;
  final List<int> lateList;
  final List<int> missedList;
  final bool isDark;
  final Color textColor;
  final Color onTimeColor;
  final Color lateColor;
  final Color missedColor;

  WeeklyConsistencyBarPainter({
    required this.onTimeList,
    required this.lateList,
    required this.missedList,
    required this.isDark,
    required this.textColor,
    required this.onTimeColor,
    required this.lateColor,
    required this.missedColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const double leftPadding = 16.0;
    const double rightPadding = 36.0;
    const double topPadding = 16.0;
    const double bottomPadding = 36.0;

    final double chartWidth = size.width - leftPadding - rightPadding;
    final double chartHeight = size.height - topPadding - bottomPadding;

    final gridPaint = Paint()
      ..color = textColor.withValues(alpha: 0.1)
      ..strokeWidth = 1.0;

    final textPainter = TextPainter(textDirection: TextDirection.rtl);

    int maxVal = 10;
    for (int i = 0; i < 5; i++) {
      final ot = i < onTimeList.length ? onTimeList[i] : 0;
      final lt = i < lateList.length ? lateList[i] : 0;
      final ms = i < missedList.length ? missedList[i] : 0;
      final m = [ot, lt, ms].reduce((a, b) => a > b ? a : b);
      if (m > maxVal) maxVal = m;
    }
    maxVal = ((maxVal + 4) ~/ 5) * 5;
    if (maxVal < 10) maxVal = 10;

    final steps = [
      maxVal,
      (maxVal * 0.7).round(),
      (maxVal * 0.5).round(),
      (maxVal * 0.2).round(),
      0,
    ];
    for (int step in steps) {
      final y = topPadding + (1.0 - (step / maxVal)) * chartHeight;
      canvas.drawLine(
        Offset(leftPadding, y),
        Offset(leftPadding + chartWidth, y),
        gridPaint,
      );

      final textSpan = TextSpan(
        text: '$step',
        style: TextStyle(
          fontFamily: AppConsts.cairo,
          fontSize: 9.5.sp,
          color: textColor.withValues(alpha: 0.7),
        ),
      );
      textPainter.text = textSpan;
      textPainter.layout();
      textPainter.paint(
        canvas,
        Offset(leftPadding + chartWidth + 6.0, y - (textPainter.height / 2)),
      );
    }

    final barGroupWidth = chartWidth / 5.0;
    final singleBarWidth = 6.5.w;

    final onTimePaint = Paint()..color = onTimeColor;
    final latePaint = Paint()..color = lateColor;
    final missedPaint = Paint()..color = missedColor;

    for (int i = 0; i < 5; i++) {
      final centerX = leftPadding + (i * barGroupWidth) + (barGroupWidth / 2);
      final ot = (i < onTimeList.length ? onTimeList[i] : 0).clamp(0, maxVal);
      final lt = (i < lateList.length ? lateList[i] : 0).clamp(0, maxVal);
      final ms = (i < missedList.length ? missedList[i] : 0).clamp(0, maxVal);

      final baseY = topPadding + chartHeight;

      if (ot > 0) {
        final otHeight = (ot / maxVal) * chartHeight;
        final otRect = Rect.fromLTWH(
          centerX - singleBarWidth * 1.5 - 2,
          baseY - otHeight,
          singleBarWidth,
          otHeight,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(otRect, Radius.circular(3.r)),
          onTimePaint,
        );
      }

      if (lt > 0) {
        final ltHeight = (lt / maxVal) * chartHeight;
        final ltRect = Rect.fromLTWH(
          centerX - singleBarWidth * 0.5,
          baseY - ltHeight,
          singleBarWidth,
          ltHeight,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(ltRect, Radius.circular(3.r)),
          latePaint,
        );
      }

      if (ms > 0) {
        final msHeight = (ms / maxVal) * chartHeight;
        final msRect = Rect.fromLTWH(
          centerX + singleBarWidth * 0.5 + 2,
          baseY - msHeight,
          singleBarWidth,
          msHeight,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(msRect, Radius.circular(3.r)),
          missedPaint,
        );
      }

      final textSpan = TextSpan(
        text: '${i + 1}',
        style: TextStyle(
          fontFamily: AppConsts.expoArabic,
          fontSize: 12.sp,
          fontWeight: FontWeight.bold,
          color: textColor.withValues(alpha: 0.75),
        ),
      );
      textPainter.text = textSpan;
      textPainter.layout();
      textPainter.paint(
        canvas,
        Offset(centerX - (textPainter.width / 2), baseY + 6.0),
      );
    }

    final weekLabelSpan = TextSpan(
      text: 'أسبوع',
      style: TextStyle(
        fontFamily: AppConsts.expoArabic,
        fontSize: 11.sp,
        color: textColor.withValues(alpha: 0.7),
      ),
    );
    textPainter.text = weekLabelSpan;
    textPainter.layout();
    textPainter.paint(
      canvas,
      Offset(
        (leftPadding + (chartWidth / 2)) - (textPainter.width / 2),
        topPadding + chartHeight + 20.0,
      ),
    );
  }

  @override
  bool shouldRepaint(covariant WeeklyConsistencyBarPainter oldDelegate) => true;
}
