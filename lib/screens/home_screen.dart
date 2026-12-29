import 'package:flutter/services.dart';
import 'package:ibad_al_rahmann/core/widgets/system_navigation_inset.dart';

import '../core/theme/app_tokens.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:ibad_al_rahmann/core/theme/app_images.dart';
import 'package:flutter_svg/flutter_svg.dart'; // Import flutter_svg
import 'package:adhan/adhan.dart';
import 'package:hijri/hijri_calendar.dart';
import 'package:intl/intl.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';

import '../services/prayer_service.dart';
import '../services/notification_schedule_helpers.dart';

import 'package:ibad_al_rahmann/core/helpers/app_formatters.dart';

import '../services/notification_service.dart';
import '../services/exact_alarm_reschedule.dart';

import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';

import '../services/app_logger.dart';
import 'prayer_times_screen.dart';
import 'muslim_azkar_screen.dart';
import 'azkar_page.dart';
import '../features/qiblah/qiblah_screen.dart';
import 'worship_hub_screen.dart';
import 'hisn_muslim_screen.dart'; // Import Hisn Screen
import 'nawawi_screen.dart';
import 'ramadan_screen.dart';
import 'widgets/prayer_ring_widget.dart';
import 'more_screen.dart'; // Import More Screen
import 'accountability_screen.dart';
import '../features/qadaa/ui/qadaa_screen.dart';
import 'prayer_focus_screen.dart';
import '../features/quran/ui/quran_screen.dart';

import 'package:ibad_al_rahmann/widgets/whats_new_dialog.dart';

import '../features/wird/ui/wird_dashboard_screen.dart';
import '../features/quran_audio/ui/widgets/mini_player_bar.dart';

import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';

import '../features/wird/ui/isolated_wird_screen.dart';
import '../features/wird/bloc/khatma_cubit.dart';
import '../services/daily_tracker_service.dart';
import '../services/update_check_service.dart';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/helpers/home_navigation_reset.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_bottom_nav.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';

class HomeScreen extends StatefulWidget {
  final int initialIndex;

  /// [initialIndex] -1 (default) restores the last tab (case 51);
  /// an explicit index (e.g. 0 from a notification) always wins.
  const HomeScreen({super.key, this.initialIndex = -1});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  late int _currentIndex;
  final PrayerService _prayerService = PrayerService();
  PrayerTimes? _prayerTimes;
  Prayer? _nextPrayer;
  Prayer? _currentPrayer;
  bool _isCountUp = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _prayerService.init().then((_) {
        if (mounted) {
          _loadPrayerTimes();
          _updateCountdown();
          _checkDailyTasks();
        }
      });
    }
  }

  void _resetToHomeTab() {
    unawaited(CacheHelper.prefs.setInt('last_home_tab_index', 0));
    if (!mounted || _currentIndex == 0) return;
    setState(() {
      _currentIndex = 0;
    });
    _loadPrayerTimes();
  }

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex >= 0
        ? widget.initialIndex.clamp(0, 5)
        : (CacheHelper.prefs.getInt('last_home_tab_index') ?? 0).clamp(0, 5);
    HomeNavigationReset.requests.addListener(_resetToHomeTab);
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
    SystemUiModeGate.setMode(SystemUiMode.edgeToEdge);

    // Add listener to prayer service to handle cases where it initializes late
    _prayerService.addListener(_loadPrayerTimes);

    _loadPrayerTimes();
    _startTimer();

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Small delay to ensure UI is stable
      await Future.delayed(const Duration(seconds: 2));
      if (mounted &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        // Request essential permissions on startup
        try {
          final prefs = CacheHelper.prefs;
          final notif = prefs.getBool('notif_permission_asked') == true
              ? await Permission.notification.status
              : await Permission.notification.request();
          await prefs.setBool('notif_permission_asked', true);
          AppLogger.logEvent('Permissions', 'permission_request_result', {
            'permission': 'notification',
            'status': notif.name,
            'source': 'home_startup',
          });
          // Re-ask on every home open while denied: without exact
          // access Android batches the adhan minutes late, and a
          // one-time ask left it permanently degraded (2026-12-29).
          if (await Permission.scheduleExactAlarm.isDenied) {
            await prefs.setBool('exact_alarm_asked', true);
            final exact = await Permission.scheduleExactAlarm.request();
            AppLogger.logEvent('Permissions', 'permission_request_result', {
              'permission': 'exactAlarm',
              'status': exact.name,
              'source': 'home_startup',
            });
            if (exact.isGranted) {
              // Grant force-reschedules the inexact-armed alarms
              // now; toast reports the verified armed state, not
              // the permission alone.
              final check = await forceRescheduleAfterExactGrant();
              AppLogger.logEvent(
                'Permissions',
                'exact_alarm_grant_reschedule',
                {
                  'healthy': check.healthy,
                  'missing': check.missing.join(','),
                  'inexact': check.inexact.join(','),
                  'iqamaMissing': check.iqamaMissing.join(','),
                  'iqamaInexact': check.iqamaInexact.join(','),
                  'source': 'home_startup',
                },
              );
              if (mounted) {
                GoldToast.show(
                  context,
                  check.toastMessage,
                  variant: check.toastIsError
                      ? GoldPopupVariant.error
                      : GoldPopupVariant.success,
                );
              }
            }
          }
        } catch (e, stack) {
          AppLogger.logFailure(
            'Permissions',
            'permission_request_failed',
            e,
            stack,
            {'source': 'home_startup'},
          );
        }
        if (mounted) {
          NotificationService.checkAndRequestBatteryPermission(context);
        }
      }
      // What's-new must show on first install / first open of a new
      // version even if the lifecycle was not `resumed` at the 2s mark
      // (permission sheet, splash handover); checkAndShow itself waits
      // for `resumed` before presenting (Yousef 2026-12-25).
      if (mounted) {
        await WhatsNewDialog.checkAndShow(context);
      }
      // Case 52: dismissible Remote-Config update check, after
      // what's-new so the two never stack.
      if (mounted) {
        await UpdateCheckService.checkAndShow(context);
      }
    });

    _checkDailyTasks();
  }

  bool _isMorningAzkarDone = false;
  bool _isEveningAzkarDone = false;
  bool _isMorningAzkarStarted = false;
  bool _isEveningAzkarStarted = false;
  bool _isKahfDone = false;
  int? _kahfProgressPage;

  void _checkDailyTasks() async {
    final mDone = await DailyTrackerService.isDone('morning_azkar');
    final eDone = await DailyTrackerService.isDone('evening_azkar');
    final mStarted = await DailyTrackerService.isStarted('morning_azkar');
    final eStarted = await DailyTrackerService.isStarted('evening_azkar');
    final kDone = await DailyTrackerService.isKahfDone();
    final kProgress = await DailyTrackerService.getKahfProgress();

    if (mounted) {
      setState(() {
        _isMorningAzkarDone = mDone;
        _isEveningAzkarDone = eDone;
        _isMorningAzkarStarted = mStarted;
        _isEveningAzkarStarted = eStarted;
        _isKahfDone = kDone;
        _kahfProgressPage = kProgress;
      });
    }
  }

  void _loadPrayerTimes() {
    setState(() {
      _prayerTimes = _prayerService.getPrayerTimes();
      _nextPrayer = _prayerTimes?.nextPrayer();
    });
  }

  Timer? _timer;
  Duration _timeUntilNext = Duration.zero;
  double _progressValue = 1.0;

  @override
  void dispose() {
    HomeNavigationReset.requests.removeListener(_resetToHomeTab);
    WidgetsBinding.instance.removeObserver(this);
    _prayerService.removeListener(_loadPrayerTimes);
    _timer?.cancel();
    super.dispose();
  }

  bool _showHijri29Banner = false;
  String? _hijriNotificationForDate;

  void _checkHijri29() {
    final prefs = CacheHelper.prefs;
    final currentHijriDay = prefs.getInt('current_hijri_day') ?? 0;
    if (currentHijriDay == 29) {
      final todayStr = DateTime.now().toString().substring(0, 10);
      final confirmedDate = prefs.getString('local_hijri_confirmed_date');
      if (confirmedDate != todayStr) {
        final notificationKey = 'hijri_confirmation_notified_$todayStr';
        if (_hijriNotificationForDate != todayStr &&
            prefs.getBool(notificationKey) != true) {
          _hijriNotificationForDate = todayStr;
          prefs.setBool(notificationKey, true);
          NotificationService.showImmediateNotification(
            title: 'تأكيد التاريخ الهجري',
            body: 'قد يبدأ الشهر الهجري الجديد بعد ثبوت الرؤية. اضغط للتأكد من التاريخ.',
            payload: 'hijri_confirmation',
          );
        }
        if (!_showHijri29Banner) {
          setState(() {
            _showHijri29Banner = true;
          });
        }
        return;
      }
    }
    if (_showHijri29Banner) {
      setState(() {
        _showHijri29Banner = false;
      });
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (mounted) {
        _updateCountdown();
        _checkHijri29();
      }
    });

    // Check daily tasks every 5 minutes instead of every second
    Timer.periodic(const Duration(minutes: 5), (timer) {
      if (mounted) {
        _checkDailyTasks();
      } else {
        timer.cancel();
      }
    });
  }

  Future<void> _updateCountdown() async {
    if (_prayerTimes == null) return;

    final now = DateTime.now();

    // 1. Determine Current and Next
    _currentPrayer = _prayerTimes!.currentPrayer();
    if (_currentPrayer == Prayer.sunrise) _currentPrayer = Prayer.fajr;

    _nextPrayer = _prayerTimes!.nextPrayer();
    if (_nextPrayer == Prayer.sunrise) _nextPrayer = Prayer.dhuhr;

    DateTime? nextTime;
    if (_nextPrayer != Prayer.none) {
      nextTime = _prayerTimes!.timeForPrayer(_nextPrayer!);
    } else {
      // It's after Isha
      final tomorrow = NotificationScheduleHelpers.addCivilDays(now, 1);
      final tomorrowTimes = _prayerService.getPrayerTimesForDate(tomorrow);
      nextTime = tomorrowTimes?.fajr;
      _nextPrayer = Prayer.fajr;
    }

    // 2. 45-Minute Rule (and general interval start)
    DateTime? currentTime;
    if (_currentPrayer != Prayer.none) {
      currentTime = _prayerTimes!.timeForPrayer(_currentPrayer!);
    } else {
      // If before Fajr, previous was yesterday's Isha
      final yesterday = NotificationScheduleHelpers.addCivilDays(now, -1);
      final yesterdayTimes = _prayerService.getPrayerTimesForDate(yesterday);
      currentTime = yesterdayTimes?.isha;
    }

    // Calculate progress (Gold = remaining time)
    if (currentTime != null && nextTime != null) {
      final total = nextTime.difference(currentTime).inSeconds;
      final remaining = nextTime.difference(now).inSeconds;
      if (total > 0) {
        setState(() {
          _progressValue = (remaining / total).clamp(0.0, 1.0);
        });
      }
    }

    _isCountUp = false;
    if (currentTime != null) {
      final elapsed = now.difference(currentTime);
      if (elapsed.inMinutes >= 0 && elapsed.inMinutes < 45) {
        _isCountUp = true;
        if (mounted) {
          setState(() {
            _timeUntilNext = elapsed;
          });
        }
        return;
      }
    }

    // 3. Standard Countdown
    if (nextTime != null) {
      if (mounted) {
        setState(() {
          _timeUntilNext = nextTime!.difference(now);
        });
      }
    } else {
      _loadPrayerTimes();
    }
  }

  Widget _buildHeader() {
    HijriCalendar.setLocal('ar');
    final now = DateTime.now();
    final hijri = PrayerService().getAdjustedHijri();
    final nextPrayerName = _nextPrayer != null
        ? _getPrayerName(_nextPrayer!)
        : "الفجر";

    String twoDigits(int n) => n.toString().padLeft(2, '0');
    final countdownStr =
        "${twoDigits(_timeUntilNext.inHours)}:${twoDigits(_timeUntilNext.inMinutes.remainder(60))}:${twoDigits(_timeUntilNext.inSeconds.remainder(60))}";

    final dateText =
        "${hijri.toFormat("dd MMMM yyyy")} | ${DateFormat("EEEE", 'ar').format(now)}";

    return Container(
      width: double.infinity,
      padding: EdgeInsets.only(left: 20.w, right: 20.w, bottom: 10.h, top: 5.h),
      child: Column(
        children: [
          Text(
            dateText,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: (Theme.of(context).brightness == Brightness.dark
                  ? AppTokens.goldBright
                  : AppTokens.goldOnLight),
              fontSize: 11.sp,
              fontFamily: AppConsts.cairo,
            ),
          ),
          SizedBox(height: 4.h),
          Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 250.w,
                height: 250.w,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color:
                          (Theme.of(context).brightness == Brightness.dark
                                  ? AppTokens.goldBright
                                  : AppTokens.goldOnLight)
                              .withValues(alpha: 0.1),
                      blurRadius: 20.r,
                      spreadRadius: 5.r,
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 230.w,
                height: 230.w,
                child: PrayerRingWidget(
                  percent: _progressValue,
                  color: (Theme.of(context).brightness == Brightness.dark
                      ? AppTokens.goldBright
                      : AppTokens.goldOnLight),
                ),
              ),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 28.w),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _isCountUp ? "مضى على" : "الصلاة القادمة",
                      style: TextStyle(
                        color: AppTokens.mutedGold,
                        fontSize: 13.sp,
                        fontFamily: AppConsts.expoArabic,
                      ),
                    ),
                    SizedBox(height: 6.h),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _isCountUp
                            ? _getPrayerName(
                                _currentPrayer == Prayer.none ||
                                        _currentPrayer == null
                                    ? Prayer.isha
                                    : _currentPrayer!,
                              )
                            : nextPrayerName,
                        style: TextStyle(
                          color: Theme.of(context).textTheme.bodyLarge?.color,
                          fontSize: 26.sp,
                          fontWeight: FontWeight.bold,
                          fontFamily: AppConsts.expoArabic,
                        ),
                      ),
                    ),
                    SizedBox(height: 6.h),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        AppFormatters.toArabicDigits(countdownStr),
                        style: TextStyle(
                          color:
                              (Theme.of(context).brightness == Brightness.dark
                              ? AppTokens.goldBright
                              : AppTokens.goldOnLight),
                          fontSize: 28.sp,
                          fontWeight: FontWeight.bold,
                          fontFamily: AppConsts.expoArabic,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _getPrayerName(Prayer p) => p.arabicName;

  Widget _buildGridItem(
    String title,
    IconData icon,
    Widget page, {
    String? imagePath,
    double? customIconSize,
    double textOffset = 0.0,
    bool hideTitle = false,
    bool clipImage = false,
  }) {
    final double iconSize = customIconSize ?? 60.w;
    // Home cards carry the same inner illumination as the عبادة
    // cards (Yousef 2026-12-19): GoldCard frame + inner glow.
    return GoldCard(
      borderRadius: BorderRadius.circular(20.r),
      onTap: () {
        Navigator.push(context, MaterialPageRoute(builder: (context) => page));
      },
      // SizedBox.expand: the card content must take the full card
      // width or the Column shrink-wraps to its widest child and
      // anchors to the RTL start (right), pushing icons/labels off
      // centre (Yousef screenshot 2026-12-20).
      child: SizedBox.expand(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (imagePath != null)
              imagePath.endsWith('.svg')
                  ? SvgPicture.asset(
                      imagePath,
                      width: iconSize,
                      height: iconSize,
                      fit: BoxFit.contain,
                    )
                  : clipImage
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(14.r),
                      child: Image.asset(
                        imagePath,
                        width: iconSize,
                        height: iconSize,
                        fit: BoxFit.contain,
                      ),
                    )
                  : Image.asset(
                      imagePath,
                      width: hideTitle ? 100.w : iconSize,
                      height: hideTitle ? 100.w : iconSize,
                      fit: BoxFit.contain,
                    )
            else
              Icon(
                icon,
                size: 40.w,
                color: (Theme.of(context).brightness == Brightness.dark
                    ? AppTokens.goldBright
                    : AppTokens.goldOnLight),
              ),
            if (!hideTitle) ...[
              SizedBox(height: 12.h),
              Transform.translate(
                offset: Offset(0, textOffset.h),
                child: ShaderMask(
                  blendMode: BlendMode.srcIn,
                  shaderCallback: (bounds) =>
                      LinearGradient(
                        colors: Theme.of(context).brightness == Brightness.dark
                            ? const [
                                AppTokens.goldLight,
                                AppTokens.goldBright,
                                AppTokens.goldFrame,
                              ]
                            : const [
                                AppTokens.goldOnLight,
                                AppTokens.goldOnLight,
                                AppTokens.goldOnLight,
                              ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ).createShader(
                        Rect.fromLTWH(0, 0, bounds.width, bounds.height + 10.h),
                      ),
                  child: Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: (Theme.of(context).brightness == Brightness.dark
                          ? AppTokens.goldBright
                          : AppTokens.goldOnLight),
                      fontWeight: FontWeight.bold,
                      fontSize: 16.sp,
                      fontFamily: 'Cairo',
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildReminderCards() {
    return BlocBuilder<KhatmaCubit, KhatmaState>(
      builder: (context, state) {
        final times = _prayerService.getPrayerTimes();
        final now = DateTime.now();

        // ─── أذكار الصباح ───
        // عادي (ذهبي): الفجر → الظهر
        // متأخر (أحمر): الظهر → العصر
        bool showMorningDelayed = false;
        bool showMorningInProgress = false;
        if (times != null && !_isMorningAzkarDone) {
          if (now.isAfter(times.fajr) && now.isBefore(times.dhuhr)) {
            // وقت عادي: الفجر للظهر
            showMorningInProgress = true;
          } else if (now.isAfter(times.dhuhr) && now.isBefore(times.asr)) {
            // متأخر: الظهر للعصر
            showMorningDelayed = true;
          }
        }

        // ─── أذكار المساء ───
        // عادي (ذهبي): العصر → المغرب
        // متأخر (أحمر): المغرب → الفجر
        bool showEveningDelayed = false;
        bool showEveningInProgress = false;
        if (times != null && !_isEveningAzkarDone) {
          if (now.isAfter(times.asr) && now.isBefore(times.maghrib)) {
            // وقت عادي: العصر للمغرب
            showEveningInProgress = true;
          } else if (now.isAfter(times.maghrib) || now.isBefore(times.fajr)) {
            // متأخر: بعد المغرب أو قبل الفجر
            showEveningDelayed = true;
          }
        }

        // ─── الورد القرآني ───
        List<Widget> lateWirdCards = [];
        List<Widget> inProgressWirdCards = [];

        if (state is KhatmaLoaded) {
          for (final khatma in state.khatmas) {
            final delayedWirds = context.read<KhatmaCubit>().getDaysLate(
              khatma.id,
            );
            if (delayedWirds > 0) {
              lateWirdCards.add(
                _buildReminderCard(
                  "لديك تأخير في ${khatma.name} بمقدار $delayedWirds ورد",
                  () {
                    final w = khatma.wirds[khatma.currentWirdIndex];
                    final cubit = context.read<KhatmaCubit>();
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => IsolatedWirdScreen(
                          isWirdMode: true,
                          khatmaId: khatma.id,
                          wirdIndex: khatma.currentWirdIndex,
                          targetStartPage: w.startPage,
                          targetEndPage: w.endPage,
                        ),
                      ),
                    ).then((_) {
                      if (!mounted) return;
                      _checkDailyTasks();
                      cubit.loadKhatma();
                    });
                  },
                  isDelayed: true,
                ),
              );
            } else if (delayedWirds <= 0) {
              final target = context.read<KhatmaCubit>().getCurrentTargetWird(
                khatma.id,
              );
              if (target != null && !target.isCompleted) {
                inProgressWirdCards.add(
                  _buildReminderCard(
                    delayedWirds < 0
                        ? "أنت متقدم في ${khatma.name} بمقدار ${-delayedWirds} ورد"
                        : "أكمل قراءة الورد الحالي: ${khatma.name}",
                    () {
                      final w = khatma.wirds[khatma.currentWirdIndex];
                      final cubit = context.read<KhatmaCubit>();
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => IsolatedWirdScreen(
                            isWirdMode: true,
                            khatmaId: khatma.id,
                            wirdIndex: khatma.currentWirdIndex,
                            targetStartPage: w.startPage,
                            targetEndPage: w.endPage,
                          ),
                        ),
                      ).then((_) {
                        if (!mounted) return;
                        _checkDailyTasks();
                        cubit.loadKhatma();
                      });
                    },
                    isDelayed: false,
                  ),
                );
              }
            }
          }
        }

        if (!showMorningDelayed &&
            !showMorningInProgress &&
            !showEveningDelayed &&
            !showEveningInProgress &&
            lateWirdCards.isEmpty &&
            inProgressWirdCards.isEmpty) {
          return const SizedBox.shrink();
        }

        return Padding(
          padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 8.h),
          child: Column(
            children: [
              // 🔴 المتأخر يطلع الأول باللون الأحمر 🔴
              ...lateWirdCards,

              if (showMorningDelayed)
                _buildReminderCard("أذكار الصباح فات وقتها المفضل!", () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const AzkarPage(
                        title: "أذكار الصباح",
                        jsonFile: "morning.json",
                        image: "assets/images/morning.jpg",
                      ),
                    ),
                  ).then((_) => _checkDailyTasks());
                }, isDelayed: true),

              if (showEveningDelayed)
                _buildReminderCard("أذكار المساء فات وقتها المفضل!", () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const AzkarPage(
                        title: "أذكار المساء",
                        jsonFile: "evening.json",
                        image: "assets/images/night.jpg",
                      ),
                    ),
                  ).then((_) => _checkDailyTasks());
                }, isDelayed: true),

              // 🟡 الجاري تنفيذه باللون الذهبي 🟡
              if (_prayerService.isKahfTime() && !_isKahfDone)
                _buildReminderCard(
                  _kahfProgressPage != null && _kahfProgressPage! > 0
                      ? "أكمل قراءة سورة الكهف"
                      : "اقرأ سورة الكهف لنيل النور بين الجمعتين",
                  () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const IsolatedWirdScreen(
                          isKahfMode: true,
                          targetStartPage: 293,
                          targetEndPage: 304,
                        ),
                      ),
                    ).then((_) => _checkDailyTasks());
                  },
                  isDelayed: false,
                  isKahf: true,
                ),

              ...inProgressWirdCards,

              if (showMorningInProgress)
                _buildReminderCard(
                  _isMorningAzkarStarted
                      ? "أكمل أذكار الصباح"
                      : "اقرأ أذكار الصباح",
                  () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const AzkarPage(
                          title: "أذكار الصباح",
                          jsonFile: "morning.json",
                          image: "assets/images/morning.jpg",
                        ),
                      ),
                    ).then((_) => _checkDailyTasks());
                  },
                  isDelayed: false,
                ),

              if (showEveningInProgress)
                _buildReminderCard(
                  _isEveningAzkarStarted
                      ? "أكمل أذكار المساء"
                      : "اقرأ أذكار المساء",
                  () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const AzkarPage(
                          title: "أذكار المساء",
                          jsonFile: "evening.json",
                          image: "assets/images/night.jpg",
                        ),
                      ),
                    ).then((_) => _checkDailyTasks());
                  },
                  isDelayed: false,
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildReminderCard(
    String title,
    VoidCallback onTap, {
    bool isDelayed = true,
    bool isKahf = false,
  }) {
    final goldColor = context.goldText;
    // Kahf alert header: full metallic-gold gradient with dark ink,
    // never the flat brown-leaning gold text colour (2026-12-25).
    final themeColor = isKahf
        ? AppTokens.inkOnGold
        : (isDelayed ? context.redText : goldColor);
    final bgColor = isDelayed
        ? AppTokens.redBright.withValues(alpha: 0.15)
        : goldColor.withValues(alpha: 0.15);
    final borderColor = isKahf
        ? AppTokens.goldFrame
        : (isDelayed
              ? AppTokens.redBright.withValues(alpha: 0.5)
              : goldColor.withValues(alpha: 0.5));

    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: EdgeInsets.only(bottom: 8.h),
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 12.h),
        decoration: BoxDecoration(
          color: isKahf ? null : bgColor,
          gradient: isKahf ? MetallicGold.gradient() : null,
          borderRadius: BorderRadius.circular(15.r),
          border: Border.all(color: borderColor, width: 1.5.w),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: GoldInnerGlow(
                borderRadius: BorderRadius.circular(15.r),
                // Late warning glows the same red as its text/icon,
                // not gold; on-time reminders keep the gold glow.
                color: isDelayed
                    ? context.redText
                    : (isKahf ? AppTokens.transparent : null),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Row(
                    children: [
                      Icon(
                        isDelayed
                            ? FontAwesomeIcons.circleExclamation.data
                            : FontAwesomeIcons.clockRotateLeft.data,
                        color: themeColor,
                        size: 20.sp,
                      ),
                      SizedBox(width: 12.w),
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: AppConsts.cairo,
                            fontWeight: FontWeight.bold,
                            fontSize: 14.sp,
                            color: themeColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 8.w),
                Icon(Icons.arrow_forward_ios, color: themeColor, size: 16.sp),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Screens for BottomNav
    final List<Widget> bottomScreens = [
      // 0: Home (Grid)
      AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          statusBarIconBrightness:
              Theme.of(context).brightness == Brightness.dark
              ? Brightness.light
              : Brightness.dark,
          statusBarBrightness: Theme.of(context).brightness == Brightness.dark
              ? Brightness.dark
              : Brightness.light,
        ),
        // ── Use a plain Column so content fills ALL the way to the top
        // edge of the screen (under the status bar). We manually add
        // padding equal to the status-bar height so nothing is hidden.
        child: CustomScrollView(
          slivers: [
            // Status-bar spacer
            SliverToBoxAdapter(
              child: SizedBox(height: MediaQuery.of(context).padding.top),
            ),
            if (_showHijri29Banner)
              SliverToBoxAdapter(
                child: Container(
                  margin: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
                  padding: EdgeInsets.symmetric(
                    horizontal: 12.w,
                    vertical: 8.h,
                  ),
                  decoration: BoxDecoration(
                    color: AppTokens.redBright.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12.r),
                    border: Border.all(
                      color: AppTokens.redAccent.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.warning_amber_rounded, color: context.redText),
                      SizedBox(width: 10.w),
                      Expanded(
                        child: Text(
                          "يرجى تأكيد التاريخ الهجري لليوم الجديد",
                          style: TextStyle(
                            fontFamily: AppConsts.cairo,
                            color: context.redText,
                            fontSize: 13.sp,
                          ),
                        ),
                      ),
                      MetallicButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTokens.redDeep,
                          padding: EdgeInsets.symmetric(horizontal: 16.w),
                          minimumSize: Size(0, 36.h),
                        ),
                        onPressed: () {
                          Navigator.pushNamed(context, '/hijri_confirmation');
                        },
                        child: const Text(
                          "تأكيد",
                          style: TextStyle(color: AppTokens.white),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            // Reminder cards (Alerts)
            SliverToBoxAdapter(child: _buildReminderCards()),
            // Header (Countdown)
            SliverToBoxAdapter(child: _buildHeader()),
            // Grid items
            SliverPadding(
              padding: EdgeInsets.only(left: 16.w, right: 16.w, bottom: 18.h),
              sliver: SliverGrid.count(
                crossAxisCount: 2,
                crossAxisSpacing: 16.w,
                mainAxisSpacing: 16.h,
                childAspectRatio: 1.3,
                children: [
                  _buildGridItem(
                    "القرآن الكريم",
                    FontAwesomeIcons.bookQuran.data,
                    const QuranScreen(),
                    // Approved gold Mushaf image (2026-12-17).
                    imagePath: AppImages.goldMushaf,
                    customIconSize: 72.w,
                    clipImage: true,
                  ),
                  _buildGridItem(
                    "الأذكار",
                    FontAwesomeIcons.handsPraying.data,
                    const MuslimAzkarScreen(),
                    // Approved fortress-gate + tasbih hub image
                    // (Yousef 2026-12-19), not the old crescent.
                    imagePath: AppImages.goldHubAzkar,
                    customIconSize: 72.w,
                  ),
                  _buildGridItem(
                    "حاسب نفسك",
                    FontAwesomeIcons.clipboardCheck.data,
                    const AccountabilityScreen(),
                    imagePath: "assets/images/accountability_card.png",
                  ),
                  // «عبادة» hub replaces the standalone السبحة tile; the
                  // tasbih (and azkar) live inside it, together with the
                  // worship entries moved out of المزيد.
                  _buildGridItem(
                    "عبادة",
                    Icons.mosque_rounded,
                    const WorshipHubScreen(),
                    // Approved gold image tile, not an icon.
                    imagePath: AppImages.goldWorship,
                    customIconSize: 72.w,
                    clipImage: true,
                  ),
                  _buildGridItem(
                    "القضاء",
                    Icons.history_rounded,
                    const QadaaScreen(),
                    imagePath: "assets/images/qadaa_card.png",
                    hideTitle: true,
                  ),
                  _buildGridItem(
                    "صلاتي",
                    Icons.mosque_rounded,
                    const PrayerFocusScreen(),
                    imagePath: "assets/images/salati_card.png",
                  ),
                  _buildGridItem(
                    "حصن المسلم",
                    FontAwesomeIcons.shieldHalved.data,
                    const HisnMuslimScreen(),
                    imagePath: "assets/images/hisn_muslim_card.png",
                    hideTitle: true,
                  ),
                  _buildGridItem(
                    "الأربعين النووية",
                    FontAwesomeIcons.bookOpenReader.data,
                    const NawawiScreen(),
                    imagePath: "assets/images/nawawi_card.png",
                    hideTitle: true,
                  ),
                  // «الحفظ والتسميع» tile removed 2026-12-11: Nekhtem is
                  // the ayah overlay only; its settings/stats/downloads
                  // live in the الورد اليومي tab («آية عند فتح القفل»).
                ],
              ),
            ),
          ],
        ),
      ),

      // 1: Mawaqit (Prayer Times)
      const PrayerTimesScreen(),

      // 2: Wird Dashboard
      const WirdDashboardScreen(),

      // 3: Qibla
      const QiblahScreen(),

      // 4: Ramadan
      const RamadanScreen(),

      // 5: More
      const MoreScreen(),
    ];

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      // Wrap the body or use Scaffold properties carefully to avoid layout errors
      body: bottomScreens[_currentIndex],
      // Mini-player sits directly above the bottom bar whenever a
      // surah is loaded (it shrinks to nothing otherwise).
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const MiniPlayerBar(),
          GoldBottomNav(
            currentIndex: _currentIndex,
            onTap: (index) async {
              setState(() {
                _currentIndex = index;
                if (index == 0) _loadPrayerTimes();
              });
              final prefs = CacheHelper.prefs;
              await prefs.setInt('last_home_tab_index', index);
            },
            items: const [
              GoldBottomNavItem(
                icon: FaIcon(FontAwesomeIcons.house),
                label: "الرئيسية",
              ),
              GoldBottomNavItem(
                icon: FaIcon(FontAwesomeIcons.clock),
                label: "مواقيت",
              ),
              GoldBottomNavItem(
                icon: FaIcon(FontAwesomeIcons.bookOpen),
                label: "الورد اليومي",
              ),
              GoldBottomNavItem(
                icon: FaIcon(FontAwesomeIcons.compass),
                activeIcon: FaIcon(FontAwesomeIcons.solidCompass),
                label: "القبلة",
              ),
              GoldBottomNavItem(
                icon: FaIcon(FontAwesomeIcons.moon),
                activeIcon: FaIcon(FontAwesomeIcons.solidMoon),
                label: "رمضان",
              ),
              GoldBottomNavItem(
                icon: FaIcon(FontAwesomeIcons.ellipsis),
                label: "المزيد",
              ),
            ],
          ),
        ],
      ),
    );
  }
}
