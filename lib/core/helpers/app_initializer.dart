import 'dart:async';

import 'package:ibad_al_rahmann/core/widgets/system_navigation_inset.dart';

import '../../core/theme/app_tokens.dart';

import 'package:ibad_al_rahmann/features/quran/data/db_helper.dart';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ibad_al_rahmann/core/di/di.dart';
import 'package:ibad_al_rahmann/core/helpers/tafsir_helper.dart';
import 'package:ibad_al_rahmann/features/quran/data/models/selected_verse_model.dart';
import 'package:ibad_al_rahmann/features/quran/data/services/bookmark_service.dart';
import 'package:ibad_al_rahmann/models/mistake_model.dart';
import 'package:ibad_al_rahmann/services/mushaf_mistake_service.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'package:ibad_al_rahmann/core/services/quran_metadata_service.dart';

import '../../bloc_observer.dart';
import '../services/prayer_times_cache.dart';

class AppInitializer {
  static Future<void> mainInit() async {
    setupGetIt();
    Bloc.observer = CustomBlocObserver();
    await Future.wait([
      _initHive(),
      _handleOrientation(),
      _handleFullScreen(),
      QuranMetadataService.instance.init(),
      JustAudioBackground.init(
        // Case 23: Arabic media channel name + new ID (matches main.dart).
        androidNotificationChannelId: 'app.ibad_al_rahmann.audio_v2',
        androidNotificationChannelName: 'تشغيل القرآن',
        androidResumeOnClick: false,
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: false,
        androidNotificationIcon: 'drawable/ic_stat_audio',
        notificationColor: AppTokens.goldFrame,
      ),
    ]);

    await PrayerTimesCache.clearStaleEntries();
    // Start preloading the Quran strictly to RAM the exact moment the app launches
    QuranWbwDbHelper.instance.preloadAllPagesInBackground();
  }

  static Future<void> _initHive() async {
    Hive.registerAdapter(VerseModelAdapter());
    Hive.registerAdapter(MistakeModelAdapter());
    await Hive.initFlutter();
  }

  static void homeInit() {
    Future.wait([
      TafsirHelper.initTafsir(),
      BookmarkService.init(),
      MushafMistakeService.init(),
    ]);
  }

  static Future<void> _handleFullScreen() async {
    SystemUiModeGate.setMode(SystemUiMode.edgeToEdge);

    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarBrightness: Brightness.light,
        statusBarIconBrightness: Brightness.light,
      ),
    );
  }

  static Future<void> _handleOrientation() async {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
  }

  // static Future<void> _handleScheduleNotifications() async {
  //   final repo = PrayerTimesRepo();
  //   Future<void> getPrayerTimes() async {
  //     switch (CacheHelper.prefs.getString(AppConsts.locationMethod)) {}
  //   }
  // }
}

// @pragma('vm:entry-point')
// void callbackDispatcher() {
//   Workmanager().executeTask((task, inputData) async {
//     switch (task) {
//       case 'schedule_notifications':
//         await LocalNotificationService.instance.scheduleAt();
//         break;
//     }

//     return Future.value(true);
//   });
// }
