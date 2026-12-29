import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';

import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';

import 'splash_screen.dart';

import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';

import '../core/widgets/gold_popup.dart';
import '../services/exact_alarm_reschedule.dart';

class PermissionsScreen extends StatefulWidget {
  const PermissionsScreen({super.key});

  @override
  State<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends State<PermissionsScreen> {
  bool isNotificationGranted = false;
  bool isExactAlarmGranted = true;
  bool isFullScreenGranted = true;
  static const _channel = MethodChannel(
    'app.ibad_al_rahmann/native_notifications',
  );

  @override
  void initState() {
    super.initState();
    _checkPermissions();
  }

  // ── Status Check ────────────────────────────────────────────────────────────
  Future<void> _checkPermissions() async {
    PermissionStatus notifStatus;
    PermissionStatus exactStatus;
    try {
      notifStatus = await Permission.notification.status;
      exactStatus = await Permission.scheduleExactAlarm.status;
    } catch (e, stack) {
      AppLogger.logFailure('Permissions', 'permission_check_failed', e, stack);
      return;
    }
    var fsi = true;
    var fsiCheckFailed = false;
    try {
      fsi =
          await _channel.invokeMethod<bool>(
            'checkFullScreenIntentPermission',
          ) ??
          true;
    } catch (e, stack) {
      fsiCheckFailed = true;
      AppLogger.logFailure('Permissions', 'permission_check_failed', e, stack, {
        'permission': 'fullScreenIntent',
      });
    }
    AppLogger.logEvent('Permissions', 'permission_check', {
      'notification': notifStatus.name,
      'exactAlarm': exactStatus.name,
      'fullScreenIntent': fsi,
      'fullScreenIntentCheckFailed': fsiCheckFailed,
    });
    if (!mounted) return;
    setState(() {
      isNotificationGranted = notifStatus.isGranted;
      isExactAlarmGranted = exactStatus.isGranted;
      isFullScreenGranted = fsi;
    });

    // Auto-proceed when both are granted
    if (isNotificationGranted && isExactAlarmGranted) {
      final prefs = CacheHelper.prefs;
      await prefs.setBool('notif_permission_decided', true);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const SplashScreen()),
      );
    }
  }

  // ── Request: POST_NOTIFICATIONS ─────────────────────────────────────────────
  Future<void> _requestNotification() async {
    // Rationale dialog before the system dialog
    if (mounted) {
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => GoldAlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15.r),
          ),
          title: Text(
            'تنويه هام',
            style: TextStyle(
              fontFamily: AppConsts.expoArabic,
              fontWeight: FontWeight.bold,
              color: (Theme.of(context).brightness == Brightness.dark
                  ? AppTokens.goldBright
                  : AppTokens.goldOnLight),
              fontSize: 18.sp,
            ),
            textDirection: TextDirection.rtl,
          ),
          content: Text(
            'نحتاج إذن الإشعارات فقط لتذكيرك بأوقات الصلاة والأذكار.\n\n'
            'تطبيقنا يحترم خصوصيتك ولا يجمع أي بيانات، وهذا الإذن ضروري لخدمتك.',
            style: TextStyle(
              fontFamily: AppConsts.expoArabic,
              color: Theme.of(context).brightness == Brightness.dark
                  ? AppTokens.white70
                  : AppTokens.black87,
              fontSize: 14.sp,
            ),
            textDirection: TextDirection.rtl,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                'استمرار',
                style: TextStyle(
                  fontFamily: AppConsts.expoArabic,
                  color: (Theme.of(context).brightness == Brightness.dark
                      ? AppTokens.goldBright
                      : AppTokens.goldOnLight),
                  fontWeight: FontWeight.bold,
                  fontSize: 14.sp,
                ),
              ),
            ),
          ],
        ),
      );
    }

    PermissionStatus status;
    try {
      status = await Permission.notification.request();
    } catch (e, stack) {
      AppLogger.logFailure(
        'Permissions',
        'permission_request_failed',
        e,
        stack,
        {'permission': 'notification'},
      );
      return;
    }
    AppLogger.logEvent('Permissions', 'permission_request_result', {
      'permission': 'notification',
      'status': status.name,
    });

    if (status.isPermanentlyDenied && mounted) {
      await showDialog(
        context: context,
        builder: (ctx) => GoldAlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15.r),
          ),
          title: Text(
            'الإذن مطلوب',
            style: TextStyle(
              fontFamily: AppConsts.expoArabic,
              fontWeight: FontWeight.bold,
              fontSize: 18.sp,
            ),
            textDirection: TextDirection.rtl,
          ),
          content: Text(
            'يجب تفعيل الإشعارات من إعدادات الهاتف لضمان عمل التطبيق.',
            style: TextStyle(fontFamily: AppConsts.expoArabic, fontSize: 14.sp),
            textDirection: TextDirection.rtl,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                'إلغاء',
                style: TextStyle(
                  fontFamily: AppConsts.expoArabic,
                  color: Theme.of(context).brightness == Brightness.dark
                      ? AppTokens.goldCream
                      : AppTokens.mutedGoldOnLight,
                  fontSize: 14.sp,
                ),
              ),
            ),
            TextButton(
              onPressed: () async {
                Navigator.pop(ctx);
                final opened = await openAppSettings();
                AppLogger.logEvent(
                  'Permissions',
                  'permission_settings_opened',
                  {'permission': 'notification', 'opened': opened},
                );
              },
              child: Text(
                'الإعدادات',
                style: TextStyle(
                  fontFamily: AppConsts.expoArabic,
                  color: (Theme.of(context).brightness == Brightness.dark
                      ? AppTokens.goldBright
                      : AppTokens.goldOnLight),
                  fontWeight: FontWeight.bold,
                  fontSize: 14.sp,
                ),
              ),
            ),
          ],
        ),
      );
    } else {
      await _checkPermissions();
    }
  }

  // ── Request: SCHEDULE_EXACT_ALARM ───────────────────────────────────────────
  Future<void> _requestExactAlarm() async {
    PermissionStatus status;
    try {
      status = await Permission.scheduleExactAlarm.request();
    } catch (e, stack) {
      AppLogger.logFailure(
        'Permissions',
        'permission_request_failed',
        e,
        stack,
        {'permission': 'exactAlarm'},
      );
      return;
    }
    AppLogger.logEvent('Permissions', 'permission_request_result', {
      'permission': 'exactAlarm',
      'status': status.name,
    });
    if (status.isGranted) {
      // Grant force-reschedules inexact-armed adhan/iqama alarms
      // now; the toast reports the verified armed state.
      final check = await forceRescheduleAfterExactGrant();
      AppLogger.logEvent('Permissions', 'exact_alarm_grant_reschedule', {
        'healthy': check.healthy,
        'missing': check.missing.join(','),
        'inexact': check.inexact.join(','),
        'iqamaMissing': check.iqamaMissing.join(','),
        'iqamaInexact': check.iqamaInexact.join(','),
        'source': 'permissions_screen',
      });
      if (mounted) {
        GoldToast.show(
          context,
          check.toastMessage,
          variant: check.toastIsError
              ? GoldPopupVariant.error
              : GoldPopupVariant.success,
        );
      }
      await _checkPermissions();
    } else {
      // On Android 12+ the system may send to settings directly.
      // If still denied, open settings manually.
      final opened = await openAppSettings();
      AppLogger.logEvent('Permissions', 'permission_settings_opened', {
        'permission': 'exactAlarm',
        'opened': opened,
      });
    }
  }

  // ── Build ────────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.all(24.w),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Header icon
              Container(
                padding: EdgeInsets.all(20.w),
                decoration: BoxDecoration(
                  color:
                      (Theme.of(context).brightness == Brightness.dark
                              ? AppTokens.goldBright
                              : AppTokens.goldOnLight)
                          .withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.security_rounded,
                  size: 60.sp,
                  color: context.goldText,
                ),
              ),
              SizedBox(height: 20.h),
              Text(
                'الإعدادات المطلوبة',
                style: TextStyle(
                  fontFamily: AppConsts.expoArabic,
                  fontSize: 22.sp,
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              SizedBox(height: 8.h),
              Text(
                'إذنان فقط لضمان وصول الأذان في موعده',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: AppConsts.expoArabic,
                  fontSize: 14.sp,
                  color: Theme.of(context).brightness == Brightness.dark
                      ? AppTokens.goldCream
                      : AppTokens.mutedGoldOnLight,
                ),
              ),
              SizedBox(height: 32.h),

              // ── Card 1: Notifications ──
              _PermissionCard(
                icon: Icons.notifications_active_rounded,
                iconColor: context.greenText,
                title: 'إشعارات الصلاة والأذكار',
                subtitle: 'ضروري لإعلامك بأوقات الأذان والأذكار اليومية',
                isGranted: isNotificationGranted,
                buttonLabel: 'سماح بالإشعارات',
                onTap: isNotificationGranted ? null : _requestNotification,
              ),
              SizedBox(height: 14.h),

              // ── Card 2: Exact Alarm ──
              _PermissionCard(
                icon: Icons.alarm_on_rounded,
                iconColor: context.goldText,
                title: 'دقة مواعيد الأذان',
                subtitle:
                    'يضمن وصول الأذان في وقته الدقيق حتى في وضع توفير الطاقة',
                isGranted: isExactAlarmGranted,
                buttonLabel: 'سماح بالتنبيه الدقيق',
                onTap: isExactAlarmGranted ? null : _requestExactAlarm,
              ),
              if (!isFullScreenGranted) ...[
                SizedBox(height: 14.h),
                _PermissionCard(
                  icon: Icons.fullscreen_rounded,
                  iconColor: context.goldText,
                  title: 'ظهور الأذان على الشاشة المقفلة',
                  subtitle:
                      'أندرويد 14+ قد يحتاج تفعيله يدويًا لظهور الأذان كاملًا',
                  isGranted: false,
                  buttonLabel: 'تفعيل الظهور الكامل',
                  onTap: () async {
                    try {
                      await _channel.invokeMethod(
                        'requestFullScreenIntentPermission',
                      );
                      AppLogger.logEvent(
                        'Permissions',
                        'permission_settings_opened',
                        {'permission': 'fullScreenIntent'},
                      );
                    } catch (e, stack) {
                      AppLogger.logFailure(
                        'Permissions',
                        'permission_request_failed',
                        e,
                        stack,
                        {'permission': 'fullScreenIntent'},
                      );
                    }
                    await _checkPermissions();
                  },
                ),
              ],
              SizedBox(height: 32.h),

              // ── Proceed Button ──
              SizedBox(
                width: double.infinity,
                height: 50.h,
                child: MetallicButton(
                  onPressed: isNotificationGranted
                      ? () async {
                          final nav = Navigator.of(context);
                          final prefs = CacheHelper.prefs;
                          await prefs.setBool('notif_permission_decided', true);
                          if (!mounted) return;
                          nav.pushReplacement(
                            MaterialPageRoute(
                              builder: (_) => const SplashScreen(),
                            ),
                          );
                        }
                      : null,
                  style: ElevatedButton.styleFrom(
                    disabledBackgroundColor: AppTokens.skeletonBaseLight,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12.r),
                    ),
                  ),
                  child: Text(
                    isNotificationGranted
                        ? 'متابعة'
                        : 'يرجى السماح بالإشعارات أولاً',
                    style: TextStyle(
                      fontFamily: AppConsts.expoArabic,
                      color: isNotificationGranted
                          ? AppTokens.inkOnGold
                          : AppTokens.black54,
                      fontSize: 16.sp,
                    ),
                  ),
                ),
              ),
              SizedBox(height: 12.h),

              // ── Skip link ──
              TextButton(
                onPressed: () async {
                  final nav = Navigator.of(context);
                  final prefs = CacheHelper.prefs;
                  await prefs.setBool('notif_permission_decided', true);
                  if (!mounted) return;
                  nav.pushReplacement(
                    MaterialPageRoute(builder: (_) => const SplashScreen()),
                  );
                },
                child: Text(
                  'دخول التطبيق بدون تنبيهات',
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    color: Theme.of(context).brightness == Brightness.dark
                        ? AppTokens.goldCream
                        : AppTokens.mutedGoldOnLight,
                    fontSize: 13.sp,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Reusable Permission Card Widget ──────────────────────────────────────────
class _PermissionCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final bool isGranted;
  final String buttonLabel;
  final VoidCallback? onTap;

  const _PermissionCard({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.isGranted,
    required this.buttonLabel,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GoldCard(
      padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
      borderRadius: BorderRadius.circular(14.r),
      emphasized: isGranted,
      child: Row(
        children: [
          // Icon badge
          Container(
            width: 44.w,
            height: 44.w,
            decoration: BoxDecoration(
              color: isGranted
                  ? AppTokens.greenBright.withValues(alpha: 0.12)
                  : iconColor.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(
              isGranted ? Icons.check_circle_rounded : icon,
              color: isGranted ? context.greenText : iconColor,
              size: 24.sp,
            ),
          ),
          SizedBox(width: 12.w),
          // Text
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    fontWeight: FontWeight.bold,
                    fontSize: 14.sp,
                    color: isDark ? AppTokens.white : AppTokens.black87,
                  ),
                  textDirection: TextDirection.rtl,
                ),
                SizedBox(height: 3.h),
                Text(
                  isGranted ? 'تم السماح ✓' : subtitle,
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    fontSize: 12.sp,
                    color: isGranted
                        ? (isDark
                              ? AppTokens.greenBright
                              : AppTokens.greenOnTime)
                        : (isDark
                              ? AppTokens.goldCream
                              : AppTokens.mutedOnLight),
                  ),
                  textDirection: TextDirection.rtl,
                ),
              ],
            ),
          ),
          // Action button
          if (!isGranted) ...[
            SizedBox(width: 8.w),
            TextButton(
              onPressed: onTap,
              style: TextButton.styleFrom(
                backgroundColor: iconColor.withValues(alpha: 0.1),
                padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 6.h),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8.r),
                ),
              ),
              child: Text(
                buttonLabel,
                style: TextStyle(
                  fontFamily: AppConsts.expoArabic,
                  color: iconColor,
                  fontSize: 11.sp,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
