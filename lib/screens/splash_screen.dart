import 'dart:async';

import '../core/theme/app_tokens.dart';

import 'package:flutter/material.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/notification_service.dart';
import '../services/app_logger.dart';
import 'permissions_screen.dart';
import 'onboarding_screen.dart';
import 'home_screen.dart';
import 'settings_screen.dart';
import 'prayer_alarms_screen.dart';
import '../services/resume_state_service.dart';

import 'package:ibad_al_rahmann/main.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  bool _initialized = false;
  Future<void>? _imageReady;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;

      final imageStopwatch = Stopwatch()..start();
      AppLogger.logEvent('Splash', 'image_precache_started');
      // The mosque image IS the splash (Yousef 2026-12-25: it never
      // appeared). Wait for it to decode (asset now 1080px/67KB, was
      // 2896px/2.6MB taking 5.66s) before removing the native splash
      // or navigating, with a timeout so startup never hangs on it.
      final precacheFuture =
          precacheImage(
                const AssetImage('assets/images/mosque_bottom.webp'),
                context,
              )
              .then((_) {
                imageStopwatch.stop();
                AppLogger.logEvent('Splash', 'image_precache_finished', {
                  'outcome': 'success',
                  'elapsedMs': imageStopwatch.elapsedMilliseconds,
                });
              })
              .timeout(const Duration(milliseconds: 2500))
              .catchError((error) {
                imageStopwatch.stop();
                AppLogger.logEvent('Splash', 'image_precache_finished', {
                  'outcome': 'failure',
                  'elapsedMs': imageStopwatch.elapsedMilliseconds,
                  'errorType': error.runtimeType,
                });
                debugPrint(
                  'Splash image precache error type: ${error.runtimeType}',
                );
              });

      // Native splash stays until the image is ready (see above);
      // _checkUser is chained after precache settles.
      // The visible-duration clock starts only after the native
      // splash is removed and a frame with the decoded image has
      // actually been presented. Starting it in didChangeDependencies
      // let a slow first-install decode/startup consume the whole
      // window behind the native splash, so the mosque splash could
      // navigate away before the user ever saw it.
      _imageReady = precacheFuture.then((_) async {
        if (!mounted) {
          AppLogger.logEvent('Splash', 'reveal_skipped', {
            'reason': 'not_mounted',
          });
          return;
        }
        FlutterNativeSplash.remove();
        await WidgetsBinding.instance.endOfFrame;
        AppLogger.logEvent('Splash', 'revealed', {
          'elapsedMs': imageStopwatch.elapsedMilliseconds,
        });
      });
      unawaited(_checkUser());
    }
  }

  Future<void> _checkUser() async {
    final stopwatch = Stopwatch()..start();
    AppLogger.logEvent('Splash', 'check_started');
    NotificationService.nativeLog('SplashScreen._checkUser: started');

    // Splash stays visible at least 1.4s AFTER reveal (see above);
    // notification navigation is not delayed.
    final timerFuture = () async {
      if (_imageReady != null) await _imageReady;
      await Future.delayed(const Duration(milliseconds: 1400));
    }();

    final payloadFuture = NotificationService.checkLaunchPayload();
    final permissionFuture = Permission.notification.status;

    final results = await Future.wait([payloadFuture, permissionFuture]);
    AppLogger.logEvent('Splash', 'check_inputs_ready', {
      'elapsedMs': stopwatch.elapsedMilliseconds,
      'hasPayload': results[0] != null,
      'notificationPermission': (results[1] as PermissionStatus).name,
    });

    final String? startPayload = results[0] as String?;
    final PermissionStatus notificationStatus = results[1] as PermissionStatus;
    if (startPayload == null) await timerFuture;

    NotificationService.nativeLog(
      'SplashScreen._checkUser: startPayload=$startPayload',
    );

    final prefs = CacheHelper.prefs;

    if (!mounted) {
      NotificationService.nativeLog(
        'SplashScreen._checkUser: not mounted, abort',
      );
      return;
    }

    // A. Handle Payload (Click from notification) — FAST PATH (instant navigation)
    if (startPayload != null) {
      final payload = startPayload;
      NotificationService.nativeLog(
        'SplashScreen: fast-path navigation for payload=$payload',
      );
      AppLogger.log(
        'SplashScreen',
        'fast-path navigation for payload=$payload',
      );
      // Push HomeScreen underneath
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const HomeScreen()),
        (route) => false,
      );
      // Immediately navigate to payload on next frame without waiting
      WidgetsBinding.instance.addPostFrameCallback((_) {
        handleGlobalNavigation(payload);
      });
      return;
    }

    // B. Check Permissions
    final bool permissionDecided =
        prefs.getBool('notif_permission_decided') ?? false;
    if (!permissionDecided &&
        (notificationStatus.isDenied ||
            notificationStatus.isPermanentlyDenied)) {
      AppLogger.logEvent('Splash', 'navigation_decided', {
        'destination': 'permissions',
        'reason': 'notification_permission_not_decided',
        'elapsedMs': stopwatch.elapsedMilliseconds,
      });
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (context) => const PermissionsScreen()),
      );
      return;
    }

    // C. Check Onboarding
    bool seen = prefs.getBool('seenOnboarding') ?? false;

    if (!seen) {
      AppLogger.logEvent('Splash', 'navigation_decided', {
        'destination': 'onboarding',
        'reason': 'onboarding_not_seen',
        'elapsedMs': stopwatch.elapsedMilliseconds,
      });
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (context) => const OnboardingScreen()),
      );
      return;
    }

    // Case 51: cold resume restores the last home tab and, when the
    // user left a whitelisted screen open, that screen above home.
    // (Notification payloads took the fast path above and always win;
    // the Recents-swipe reset is native/HomeNavigationReset only.)
    final tab = ResumeStateService.lastHomeTab;
    final screen = ResumeStateService.lastScreen;
    ResumeStateService.logRestored(tab: tab, screen: screen);
    AppLogger.logEvent('Splash', 'navigation_decided', {
      'destination': 'home',
      'tab': tab,
      'restoredScreen': screen ?? 'none',
      'elapsedMs': stopwatch.elapsedMilliseconds,
    });
    final navigator = Navigator.of(context);
    navigator.pushReplacement(
      MaterialPageRoute(builder: (context) => HomeScreen(initialIndex: tab)),
    );
    final restored = switch (screen) {
      '/settings' => const SettingsScreen(),
      '/prayer_alarms' => const PrayerAlarmsScreen(),
      '/permissions' => const PermissionsScreen(),
      _ => null,
    };
    if (restored != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        navigator.push(
          MaterialPageRoute(
            settings: RouteSettings(name: screen),
            builder: (_) => restored,
          ),
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Transparent artwork over the theme background: cream in
      // light mode, pure black in dark — never always one colour
      // (Yousef, 2026-12-31).
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Stack(
        children: [
          // 1. الخلفية
          SizedBox(
            width: double.infinity,
            height: double.infinity,
            child: Image.asset(
              'assets/images/mosque_bottom.webp',
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) {
                return const SizedBox.expand();
              },
            ),
          ),

          // 2. المحتوى (الاسم والآية)
          // App name: bright METALLIC gold gradient in both modes
          // (Yousef 2026-12-23); the surface behind it follows the
          // theme, so the shadow flips with it.
          Center(
            child: ShaderMask(
              shaderCallback: (bounds) => const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  AppTokens.goldMetal1,
                  AppTokens.goldPale,
                  AppTokens.goldDeep,
                  AppTokens.goldPaleSoft,
                  AppTokens.goldMetal2,
                ],
              ).createShader(bounds),
              child: Text(
                'عِبَادُ الرَّحْمَٰن',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: AppConsts.motoNastaliq,
                  fontSize: 40,
                  fontWeight: FontWeight.bold,
                  color: AppTokens.white,
                  shadows: [
                    Shadow(
                      color: Theme.of(context).brightness == Brightness.dark
                          ? AppTokens.black
                          : AppTokens.cream,
                      blurRadius: 12,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
