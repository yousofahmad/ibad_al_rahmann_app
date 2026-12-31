import 'dart:async';

import 'package:ibad_al_rahmann/features/quran_audio/logic/audio_notification_style.dart';

import 'package:ibad_al_rahmann/features/quran_audio/logic/quran_player/quran_player_cubit.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/services.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'services/remote_config_service.dart';
import 'services/fcm_service.dart';

import 'package:ibad_al_rahmann/features/quran/data/models/selected_verse_model.dart';
import 'package:ibad_al_rahmann/features/quran/data/services/bookmark_service.dart';
import 'package:ibad_al_rahmann/models/mistake_model.dart';
import 'package:ibad_al_rahmann/services/mistakes_drive_link_service.dart';
import 'package:ibad_al_rahmann/services/mushaf_mistake_service.dart';
import 'package:ibad_al_rahmann/features/quran/data/db_helper.dart';
import 'package:ibad_al_rahmann/features/wird/bloc/khatma_cubit.dart';
import 'package:ibad_al_rahmann/features/quran_reciters/data/models/reciter_model.dart';
import 'package:ibad_al_rahmann/features/share_cards/services/share_cards_service.dart';
import 'package:ibad_al_rahmann/services/muezzin_catalog_service.dart';

import 'screens/bubble_overlay.dart';
import 'core/theme/app_themes.dart';
import 'services/notification_service.dart';
import 'services/nekhtem_overlay_handler.dart';
import 'services/daily_tracker_service.dart';
import 'services/egyptian_hijri_calendar.dart';
import 'services/egyptian_hijri_sync_runner.dart';
import 'services/prayer_service.dart';

import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';

import 'screens/tasbeeh_screen.dart';
import 'services/backup_service.dart';
import 'services/app_logger.dart';

import 'core/di/di.dart';
import 'core/helpers/tafsir_helper.dart';
import 'core/helpers/app_migration_helper.dart';
import 'core/helpers/home_navigation_reset.dart';
import 'core/helpers/mushaf_format_repository.dart';
import 'core/helpers/navigation_payload.dart';
import 'core/theme/theme_manager/theme_cubit.dart';

import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:ibad_al_rahmann/core/helpers/resource_update_gate.dart';

// Screens for Global Navigation
import 'package:ibad_al_rahmann/screens/azkar_page.dart';
import 'package:ibad_al_rahmann/screens/ruqyah_screen.dart';
import 'package:ibad_al_rahmann/services/hijri_source_service.dart';
import 'package:ibad_al_rahmann/features/wird/ui/wird_dashboard_screen.dart';
import 'package:ibad_al_rahmann/features/wird/ui/isolated_wird_screen.dart';
import 'package:ibad_al_rahmann/screens/fasting_days_screen.dart';
import 'package:ibad_al_rahmann/screens/prayer_times_screen.dart';
import 'package:ibad_al_rahmann/features/qadaa/ui/qadaa_screen.dart';
import 'package:ibad_al_rahmann/screens/ramadan_screen.dart';

import 'package:intl/date_symbol_data_local.dart';

import 'quran_app.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();
const platform = MethodChannel('app.ibad_al_rahmann/native_notifications');

Future<T> _runStartupStep<T>(
  String operation,
  Future<T> Function() action,
) async {
  final stopwatch = Stopwatch()..start();
  AppLogger.logEvent('Startup', 'step_started', {'operation': operation});
  try {
    final result = await action();
    stopwatch.stop();
    AppLogger.logEvent('Startup', 'step_finished', {
      'operation': operation,
      'outcome': 'success',
      'elapsedMs': stopwatch.elapsedMilliseconds,
    });
    return result;
  } catch (error) {
    stopwatch.stop();
    AppLogger.logEvent('Startup', 'step_finished', {
      'operation': operation,
      'outcome': 'failure',
      'elapsedMs': stopwatch.elapsedMilliseconds,
      'errorType': error.runtimeType,
    });
    rethrow;
  }
}

// NOTE: there is deliberately no hourly callbackDispatcher refresh here.
// The live background refresh is the midnight one-shot chain
// (backgroundWidgetUpdateCallback, alarm ids 999/9999, re-registered by
// PrayerService.updatePersistentElements on every schedule). A second hourly
// dispatcher would duplicate that work and re-run Dart-owned scheduling from
// an isolate whose native_notifications channel is never registered; a
// previous callbackDispatcher doing exactly that sat here dead (never
// scheduled) and was removed 2026-12-01. Background flush failures are
// logged and persisted for replay on the next foreground rebuild instead
// (see NotificationService._persistPendingBatch).

@pragma('vm:entry-point')
void overlayMain() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppThemes.goldLight,
      darkTheme: AppThemes.goldDark,
      home: const BubbleOverlay(),
    ),
  );
}

Future<void> main() async {
  WidgetsBinding widgetsBinding = WidgetsFlutterBinding.ensureInitialized();
  ResourceUpdateGate.contextProvider = () => navigatorKey.currentContext;
  FlutterNativeSplash.preserve(widgetsBinding: widgetsBinding);
  final startupStopwatch = Stopwatch()..start();
  AppLogger.installGlobalErrorHandlers();
  AppLogger.logEvent('Startup', 'main_started');

  // Keep the logger immediately after preferences, then initialize independent
  // local services concurrently so no one task serially holds the native splash.
  await _runStartupStep('shared_preferences', CacheHelper.init);
  // Cached remote catalogs are tiny JSON documents. Applying them before
  // the first frame makes the full reciter/tafsir/share/muezzin lists
  // visible everywhere on relaunch, including offline; the network refresh
  // below is background-only and never blocks startup.
  ReciterAudioHelper.loadCachedReciters();
  TafsirHelper.loadCachedBooks();
  ShareCardsService.loadCachedShareCards();
  MuezzinCatalogService.loadCachedCatalog();
  await _runStartupStep('app_logger', AppLogger.init);
  await Future.wait([
    _runStartupStep('date_formatting', () async {
      await initializeDateFormatting('ar', null);
    }),
    _runStartupStep('egyptian_hijri_calendar', () async {
      try {
        await EgyptianHijriCalendar.instance.initialize();
      } catch (error) {
        // Keep prayer times usable; date views show unavailable, never a
        // calculated replacement attributed to the Egyptian Survey Authority.
        AppLogger.logEvent('Startup', 'step_degraded', {
          'operation': 'egyptian_hijri_calendar',
          'errorType': error.runtimeType,
        });
        debugPrint('Official Egyptian Hijri calendar unavailable: $error');
      }
    }),
    _runStartupStep('hive_box', () async {
      await Hive.initFlutter();
      await Hive.openBox('appDataBox');
      if (!Hive.isAdapterRegistered(0)) {
        Hive.registerAdapter(VerseModelAdapter());
      }
      if (!Hive.isAdapterRegistered(1)) {
        Hive.registerAdapter(MistakeModelAdapter());
      }
    }),
    _runStartupStep('service_locator', serviceLocatorInit),
    // This handler must be ready before SplashScreen checks a cold-start payload.
    _runStartupStep('notification_channel', NotificationService.init),
  ]);

  // just_audio_background must be initialized BEFORE any AudioPlayer is
  // created (QuranPlayerCubit is created by runApp below and the audio
  // Mushaf crashed/closed the app when init was deferred seconds into
  // background startup, 2026-12-20). A failure degrades to in-app
  // playback instead of blocking startup, and is logged with its reason.
  await _runStartupStep('just_audio_background', () async {
    try {
      await JustAudioBackground.init(
        // Case 23: Arabic media channel name; new ID so Android
        // does not keep the old English-named channel.
        androidNotificationChannelId: 'app.ibad_al_rahmann.audio_v2',
        androidNotificationChannelName: 'تشغيل القرآن',
        // Fixed good customisation, no settings page (2026-12-30):
        // gold audio icon/accent, stays while paused.
        // Resume-on-click keeps the media notification detached in
        // the shade after the service stops (audio_service
        // STOP_FOREGROUND_DETACH), so the square stop button and the
        // in-app stop left a dead notification behind (2026-12-30).
        // False makes stop remove the notification completely.
        androidResumeOnClick: false,
        androidNotificationOngoing: AudioNotificationStyle.keepWhilePaused,
        androidStopForegroundOnPause: !AudioNotificationStyle.keepWhilePaused,
        androidNotificationIcon: AudioNotificationStyle.iconDrawable,
        notificationColor: AudioNotificationStyle.color,
      );
      AppLogger.logEvent('QuranAudio', 'background_audio_initialized', {
        'channel': 'app.ibad_al_rahmann.audio_v2',
        'icon': AudioNotificationStyle.iconDrawable,
        'ongoing': AudioNotificationStyle.keepWhilePaused,
        'stopForegroundOnPause': !AudioNotificationStyle.keepWhilePaused,
        'resumeOnClick': false,
        'notificationRemovedOnStop': true,
      });
    } catch (error, stack) {
      AppLogger.logFailure(
        'QuranAudio',
        'background_audio_init_failed',
        error,
        stack,
      );
    }
  });

  // Firebase is not used by the first screen. FCMService initializes it
  // itself before touching FirebaseMessaging.
  AppLogger.logEvent('Startup', 'run_app_called', {
    'elapsedMs': startupStopwatch.elapsedMilliseconds,
  });

  runApp(
    MultiBlocProvider(
      providers: [
        BlocProvider(create: (context) => ThemeCubit()),
        BlocProvider(create: (context) => QuranPlayerCubit()),
        BlocProvider(create: (context) => KhatmaCubit()..loadKhatma()),
      ],
      child: ChangeNotifierProvider<PrayerService>.value(
        value: PrayerService(),
        child: const QuranApp(showCustomSplash: true),
      ),
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) {
    startupStopwatch.stop();
    AppLogger.logEvent('Startup', 'first_frame', {
      'elapsedMs': startupStopwatch.elapsedMilliseconds,
    });
  });

  // 5. Background non-critical inits
  _runBackgroundInits();
}

Future<void> _bgStep(String name, Future<void> Function() action) async {
  AppLogger.log('BgInit', '$name start');
  try {
    await action();
    AppLogger.log('BgInit', '$name done');
  } catch (e, stack) {
    // One failed background step must never abort the later ones
    // (Drive scheduling, notification init and FCM used to die with it).
    AppLogger.logFailure('BgInit', 'step_failed', e, stack, {'step': name});
  }
}

Future<void> _runBackgroundInits() async {
  await WidgetsBinding.instance.endOfFrame;

  // Hijri sync first (Yousef, Dec 30 2026): a missing/stale ESA table
  // and today's Dar Al-Ifta value load immediately on app start, not
  // after catalog warming, delays and migrations. start() only kicks
  // off unawaited work, so nothing here blocks the first frame.
  try {
    EgyptianHijriSyncRunner.instance.start();
  } catch (e, stack) {
    AppLogger.logFailure('BgInit', 'step_failed', e, stack, {
      'step': 'EgyptianHijriSyncRunner.start',
    });
  }

  // Warm every remote catalog at startup, not only when its own screen is
  // opened. Reciters/tafsir/share cards share one app_config request via
  // RemoteCatalogCache; failures keep cached/bundled fallbacks silently.
  void warm(String catalog, Future<dynamic> future) {
    unawaited(
      future.then<void>(
        (_) {},
        onError: (e, stack) {
          AppLogger.logFailure('BgInit', 'catalog_warm_failed', e, stack, {
            'catalog': catalog,
          });
        },
      ),
    );
  }

  warm('reciters', ReciterAudioHelper.initializeCatalog());
  warm('tafsir', TafsirHelper.fetchRemoteBooks());
  warm('share_cards', ShareCardsService.initializeCatalog());
  warm('muezzins', MuezzinCatalogService.initializeCatalog());

  await Future.delayed(const Duration(milliseconds: 500));

  unawaited(
    MushafFormatRepository.instance.prepareBackgroundDownloads().catchError((
      e,
      stack,
    ) {
      AppLogger.logFailure('BgInit', 'mushaf_format_prepare_failed', e, stack);
    }),
  );

  AppLogger.log('BgInit', 'start');

  HomeNavigationReset.requests.addListener(resetNavigationToHome);

  NotificationService.nativeLog('_runBackgroundInits: registering listener');
  NotificationService.onNotificationTap.addListener(() {
    final payload = NotificationService.onNotificationTap.value;
    NotificationService.nativeLog('listener fired: payload=$payload');
    AppLogger.log('NavListener', 'payload=$payload');
    if (payload != null) {
      handleGlobalNavigation(payload);
      Future.microtask(() {
        NotificationService.onNotificationTap.value = null;
      });
    }
  });

  final pendingPayload = NotificationService.onNotificationTap.value;
  NotificationService.nativeLog(
    '_runBackgroundInits: pendingPayload=$pendingPayload',
  );
  if (pendingPayload != null) {
    debugPrint("Flushing pre-listener payload: $pendingPayload");
    AppLogger.log('BgInit', 'flushing pre-listener payload=$pendingPayload');
    handleGlobalNavigation(pendingPayload);
    NotificationService.onNotificationTap.value = null;
  }

  await _bgStep(
    'AppMigrationHelper check',
    AppMigrationHelper.checkAndPerformMigration,
  );

  await _bgStep('PrayerService.init', () => PrayerService().init());
  await _bgStep(
    'HijriSourceService.syncOffsetIfNeeded',
    HijriSourceService.syncOffsetIfNeeded,
  );
  await _bgStep('BookmarkService.init', BookmarkService.init);
  await _bgStep('MushafMistakeService.init', () async {
    await MushafMistakeService.init();
    // رفع أخطاء المصحف الشخصي تلقائيًا على ملفات درايف المرتبطة عند التعديل.
    MistakesDriveLinkService.startAutoUpload();
  });

  await Future.delayed(const Duration(milliseconds: 500));
  AppLogger.log('BgInit', 'AlarmManager.initialize start');
  final alarmManagerInitialized = await AndroidAlarmManager.initialize()
      .catchError((e) {
        AppLogger.log('BgInit', 'AlarmManager error: $e');
        debugPrint('AlarmManager error: $e');
        return false;
      });
  AppLogger.log(
    'BgInit',
    'AlarmManager.initialize completed: $alarmManagerInitialized',
  );

  await Future.delayed(const Duration(milliseconds: 500));
  await _bgStep(
    'DailyTrackerService.initStatsForToday',
    DailyTrackerService.initStatsForToday,
  );

  final prefs = CacheHelper.prefs;
  if (prefs.getBool('auto_sync_drive') == true) {
    await _bgStep(
      'BackupService.scheduleNextAutoSync',
      BackupService.scheduleNextAutoSync,
    );
    // مزامنة معلّقة بعد فشل خلفي بسبب غياب الجلسة — تتنفذ لما التطبيق يتفتح.
    unawaited(
      BackupService.maybeRunPendingAutoSync().catchError((e, stack) {
        AppLogger.logFailure('BgInit', 'pending_auto_sync_failed', e, stack);
      }),
    );
  }

  await Future.delayed(const Duration(milliseconds: 500));
  await _bgStep('NotificationService.init', NotificationService.init);

  await Future.delayed(const Duration(seconds: 2));
  AppLogger.log('BgInit', 'RemoteConfigService.init start');
  RemoteConfigService.init().catchError((e) {
    AppLogger.log('BgInit', 'RemoteConfig error: $e');
    debugPrint('RemoteConfig error: $e');
  });

  await Future.delayed(const Duration(seconds: 2));
  AppLogger.log('BgInit', 'FCMService.init start');
  FCMService.init().catchError((e) {
    AppLogger.log('BgInit', 'FCM error: $e');
    debugPrint('FCM error: $e');
  });

  // JustAudioBackground.init already ran before runApp (see main()).

  // Phase 3: Background Heavy Preloading
  await Future.delayed(const Duration(seconds: 20));
  TafsirHelper.initTafsir().catchError((e, stack) {
    AppLogger.logFailure('Startup', 'tafsir_init_failed', e, stack);
  });
  QuranWbwDbHelper.instance.preloadAllPagesInBackground();
}

/// Returns a surviving warm Flutter stack to its root route after Android
/// recreates MainActivity following Recents removal. HomeScreen listens to
/// the same request and selects its Home tab. Background services and alarms
/// are deliberately untouched.
void resetNavigationToHome({int retryCount = 0}) {
  final navigator = navigatorKey.currentState;
  if (navigator == null) {
    if (retryCount >= 10) {
      NotificationService.nativeLog(
        'resetNavigationToHome: navigator unavailable after bounded retries',
      );
      return;
    }
    Future.delayed(const Duration(milliseconds: 500), () {
      resetNavigationToHome(retryCount: retryCount + 1);
    });
    return;
  }

  navigator.popUntil((route) => route.isFirst);
  NotificationService.nativeLog(
    'resetNavigationToHome: navigation stack reset to root',
  );
}

/// Public so that SplashScreen can call it directly on cold start.
Future<void> handleGlobalNavigation(
  String payload, {
  int retryCount = 0,
}) async {
  NotificationService.nativeLog(
    'handleGlobalNavigation: payload=$payload, state=${navigatorKey.currentState != null ? "ready" : "null"}',
  );

  // Use currentState directly — more reliable than context lookup mid-transition
  if (navigatorKey.currentState == null) {
    if (retryCount >= 10) {
      NotificationService.nativeLog(
        'handleGlobalNavigation: navigator unavailable after bounded retries',
      );
      return;
    }
    NotificationService.nativeLog(
      'handleGlobalNavigation: state null, retrying in 500ms ($retryCount/10)',
    );
    Future.delayed(const Duration(milliseconds: 500), () {
      handleGlobalNavigation(payload, retryCount: retryCount + 1);
    });
    return;
  }

  final nav = navigatorKey.currentState!;
  NotificationService.nativeLog(
    'handleGlobalNavigation: calling nav.push for $payload',
  );
  switch (payload) {
    case 'sabah':
    case 'morning':
      nav.push(
        MaterialPageRoute(
          builder: (_) => const AzkarPage(
            title: 'أذكار الصباح',
            jsonFile: 'morning.json',
            image: 'assets/images/morning.jpg',
          ),
        ),
      );
      break;
    case 'masaa':
    case 'night':
      nav.push(
        MaterialPageRoute(
          builder: (_) => const AzkarPage(
            title: 'أذكار المساء',
            jsonFile: 'evening.json',
            image: 'assets/images/night.jpg',
          ),
        ),
      );
      break;
    case 'azkar_after_prayer':
      // Same reader as the الأذكار hub tile.
      nav.push(
        MaterialPageRoute(
          builder: (_) => const AzkarPage(
            title: 'الأذكار بعد الصلاة',
            jsonFile: 'prayer.json',
            image: 'assets/images/mosque.jpg',
          ),
        ),
      );
      break;
    case 'ruqyah':
      nav.push(MaterialPageRoute(builder: (_) => const RuqyahScreen()));
      break;
    case 'khatma':
    case 'wird':
      nav.push(MaterialPageRoute(builder: (_) => const WirdDashboardScreen()));
      break;
    case 'hijri_confirmation':
      nav.pushNamed('/hijri_confirmation');
      break;
    case 'jumuah':
    case 'kahf':
      nav.push(
        MaterialPageRoute(
          builder: (_) => const IsolatedWirdScreen(
            isKahfMode: true,
            targetStartPage: 293,
            targetEndPage: 304,
          ),
        ),
      );
      break;
    case 'fasting':
      nav.push(MaterialPageRoute(builder: (_) => const FastingDaysScreen()));
      break;
    case 'salawat':
      nav.push(MaterialPageRoute(builder: (_) => const TasbeehScreen()));
      break;
    case 'qadaa':
      nav.push(MaterialPageRoute(builder: (_) => const QadaaScreen()));
      break;
    case 'ramadan':
    case 'eid':
      nav.push(MaterialPageRoute(builder: (_) => const RamadanScreen()));
      break;
    case 'prayer':
    case 'prayer_times':
      nav.push(MaterialPageRoute(builder: (_) => const PrayerTimesScreen()));
      break;

    case 'home':
    default:
      // Queued ayah-overlay payloads (engine was dead when the overlay
      // acted): nekhtem:<surah>_<ayah> persists the position, and
      // nekhtem_play:<surah>_<ayah> opens the Nekhtem screen and plays.
      if (await NekhtemOverlayHandler.handleNavigationPayload(payload, nav)) {
        break;
      }
      if (payload.startsWith('khatma_')) {
        // Payload format: khatma_{id}_{wirdIdx}_{startPage}_{endPage}
        // The khatma ID itself may contain underscores (e.g. a timestamp like 1783413467488),
        // so we split from the right: last 3 segments are wirdIdx, startPage, endPage.
        final parts = payload.substring('khatma_'.length).split('_');
        final parsed = KhatmaNavigationPayload.parse(payload);
        if (parts.length >= 4 && parsed != null) {
          nav.push(
            MaterialPageRoute(
              builder: (_) => IsolatedWirdScreen(
                isWirdMode: true,
                khatmaId: parsed.khatmaId,
                wirdIndex: parsed.wirdIndex,
                targetStartPage: parsed.targetStartPage,
                targetEndPage: parsed.targetEndPage,
              ),
            ),
          );
        } else if (parts.length >= 4) {
          // Do not turn malformed/huge page values into a misleading route.
          nav.popUntil((route) => route.isFirst);
        } else {
          // Fallback for old-format payloads without page info
          final khatmaId = parts.join('_');
          nav.push(
            MaterialPageRoute(
              builder: (_) =>
                  IsolatedWirdScreen(isWirdMode: true, khatmaId: khatmaId),
            ),
          );
        }
      } else {
        nav.popUntil((route) => route.isFirst);
      }
      break;
  }
}
