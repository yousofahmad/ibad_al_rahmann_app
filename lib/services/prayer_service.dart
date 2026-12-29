import 'package:flutter/widgets.dart';

import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform, visibleForTesting;
import 'package:adhan/adhan.dart';
import 'package:geolocator/geolocator.dart';

import 'prayer_location_resolver.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'notification_service.dart';
import 'notification_schedule_runner.dart';
import 'notification_schedule_helpers.dart';
import 'timing_edit_session.dart';
import 'home_widget_service.dart';

import 'package:home_widget/home_widget.dart';

import 'prayer_notification_platform_channel.dart';

import 'package:ibad_al_rahmann/features/locations/models/city_profile.dart';
import 'package:hijri/hijri_calendar.dart';

import 'dart:convert';

import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:geocoding/geocoding.dart';

import 'remote_config_service.dart';

import 'package:ibad_al_rahmann/services/app_logger.dart';
import 'package:firebase_core/firebase_core.dart';

import '../firebase_options.dart';

import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/helpers/app_formatters.dart';

import 'hijri_source_service.dart';
import 'egyptian_hijri_calendar.dart';
import 'egyptian_hijri_sync_runner.dart';

@pragma('vm:entry-point')
Future<void> backgroundWidgetUpdateCallback() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The alarm-manager background isolate is a fresh engine: no plugin is
  // registered until this runs. Without it even SharedPreferences and the
  // path provider throw MissingPluginException here. (The app-local
  // native_notifications plugin is NOT in GeneratedPluginRegistrant, so this
  // cannot register that channel — NotificationService treats its absence as
  // a logged, recoverable failure and persists the batch for replay.)
  DartPluginRegistrant.ensureInitialized();
  await initializeDateFormatting('ar', null);
  await initializeDateFormatting('en', null);
  await AndroidAlarmManager.initialize().catchError((e, stack) {
    AppLogger.logFailure(
      'PrayerService',
      'background_alarm_manager_init_failed',
      e,
      stack,
    );
    return false;
  });

  try {
    debugPrint("Background Task: Running Midnight Refresh...");
    await CacheHelper.init();
    await AppLogger.init();
    AppLogger.logEvent('PrayerService', 'background_refresh_started');
    // Re-arm the fixed night update (00:30 + 01:30): the midnight run is
    // the most reliable nightly anchor, so it re-arms the one-shots even
    // if the app has not been opened for days.
    await EgyptianHijriSyncRunner.armNightUpdate();
    // Official data must be ready before background scheduling decisions.
    try {
      await EgyptianHijriCalendar.instance.initialize();
    } catch (e, stack) {
      AppLogger.logFailure(
        'PrayerService',
        'background_hijri_calendar_unavailable',
        e,
        stack,
      );
    }
    // Firebase/Remote Config are optional; local notifications must continue.
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      await RemoteConfigService.init();
    } catch (e, stack) {
      AppLogger.logFailure(
        'PrayerService',
        'background_optional_firebase_unavailable',
        e,
        stack,
      );
    }
    HijriCalendar.setLocal('ar');
    Intl.defaultLocale = 'ar';

    final service = PrayerService();
    await service.init();
    await HijriSourceService.syncOffsetIfNeeded(rescheduleNotifications: false);
    // Background refresh, not a user action: native Azkar rescheduling is
    // delegated to the native schedulers (see NotificationService), and the
    // channel this would need is not registered in this isolate.
    await service.scheduleNotifications(isUserAction: false);
    AppLogger.logEvent('PrayerService', 'background_refresh_finished');
    debugPrint("Background Task: Refresh Complete.");
  } catch (e, stack) {
    AppLogger.logFailure(
      'PrayerService',
      'background_refresh_failed',
      e,
      stack,
    );
    try {
      final now = DateTime.now();
      final tomorrowMidnight = DateTime(now.year, now.month, now.day + 1, 0, 5);
      await AndroidAlarmManager.oneShotAt(
        tomorrowMidnight,
        9999,
        backgroundWidgetUpdateCallback,
        exact: true,
        wakeup: true,
        rescheduleOnReboot: true,
      );
      AppLogger.logEvent('PrayerService', 'background_refresh_retry_armed', {
        'alarmId': 9999,
      });
    } catch (e, stack) {
      AppLogger.logFailure(
        'PrayerService',
        'background_refresh_retry_arm_failed',
        e,
        stack,
        {'alarmId': 9999},
      );
    }
  } finally {
    await AppLogger.flushAndWait();
  }
}

@pragma('vm:entry-point')
Future<void> prayerLocationRefreshCallback() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await initializeDateFormatting('ar', null);
  await initializeDateFormatting('en', null);
  final callbackStartedAt = DateTime.now();
  PrayerService? service;
  String? prayerName;
  DateTime? expectedPrayerAt;
  try {
    await AndroidAlarmManager.initialize();
    await CacheHelper.init();
    await AppLogger.init();
    try {
      await EgyptianHijriCalendar.instance.initialize();
    } catch (error) {
      AppLogger.logEvent('PrayerLocationRefresh', 'calendar_init_failed', {
        'safe_failure_type': error.runtimeType.toString(),
      });
    }
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      await RemoteConfigService.init();
    } catch (error) {
      AppLogger.logEvent(
        'PrayerLocationRefresh',
        'optional_config_unavailable',
        {'safe_failure_type': error.runtimeType.toString()},
      );
    }
    HijriCalendar.setLocal('ar');
    Intl.defaultLocale = 'ar';
    final prefs = CacheHelper.prefs;
    prayerName = prefs.getString('prayer_location_refresh_expected_prayer');
    final expectedMillis = prefs.getInt(
      'prayer_location_refresh_expected_at_ms',
    );
    if (expectedMillis != null) {
      expectedPrayerAt = DateTime.fromMillisecondsSinceEpoch(expectedMillis);
    }
    service = PrayerService();
    await service._loadSettings();
    await service._refreshLocationInBackground(
      trigger: 'before_prayer',
      expectedPrayerAt: expectedPrayerAt,
      prayerName: prayerName,
    );
    await service._scheduleNextLocationRefresh(
      trigger: 'scheduled_refresh_completed',
    );
    AppLogger.logEvent('PrayerLocationRefresh', 'callback_finished', {
      'trigger': 'before_prayer',
      'expected_prayer': prayerName,
      'expected_prayer_at': expectedPrayerAt?.toIso8601String(),
      'actual_started_at': callbackStartedAt.toIso8601String(),
      'actual_finished_at': DateTime.now().toIso8601String(),
      'duration_ms': DateTime.now()
          .difference(callbackStartedAt)
          .inMilliseconds,
      'outcome': 'completed',
    });
  } catch (error) {
    AppLogger.logEvent('PrayerLocationRefresh', 'callback_failed', {
      'trigger': 'before_prayer',
      'expected_prayer': prayerName,
      'expected_prayer_at': expectedPrayerAt?.toIso8601String(),
      'actual_started_at': callbackStartedAt.toIso8601String(),
      'actual_finished_at': DateTime.now().toIso8601String(),
      'duration_ms': DateTime.now()
          .difference(callbackStartedAt)
          .inMilliseconds,
      'outcome': 'failed',
      'safe_failure_type': error.runtimeType.toString(),
    });
    try {
      await service?._scheduleNextLocationRefresh(
        trigger: 'callback_failure_recovery',
      );
    } catch (_) {}
  }
}

class PrayerService extends ChangeNotifier {
  static final PrayerService _instance = PrayerService._internal();
  factory PrayerService() => _instance;

  PrayerService._internal() {
    _loadSettingsSync();
  }

  void _loadSettingsSync() {
    try {
      final prefs = CacheHelper.prefs;
      double? lat = prefs.getDouble('last_lat') ?? prefs.getDouble('latitude');
      double? lng = prefs.getDouble('last_lng') ?? prefs.getDouble('longitude');
      if (lat != null && lng != null) {
        _coordinates = Coordinates(lat, lng);
      } else {
        _coordinates = Coordinates(30.0444, 31.2357);
      }
      _hijriOffset = prefs.getInt(keyHijriOffset) ?? 0;
      _localHijriDelta = prefs.getInt(keyLocalHijriDelta) ?? 0;
      _is24Hour = prefs.getBool(keyIs24Hour) ?? false;
      _currentCityName = prefs.getString('last_city_name') ?? "";
      String? methodKey = prefs.getString(keyMethod);
      if (methodKey != null) _method = _getMethodFromKey(methodKey);
      String? madhabKey = prefs.getString(keyMadhab);
      if (madhabKey != null) {
        _madhab = madhabKey == 'hanafi' ? Madhab.hanafi : Madhab.shafi;
      }
      _ramadanIshaDelayMode = prefs.getInt(keyRamadanCycle) ?? 0;
      const prayers = [
        'Fajr',
        'Sunrise',
        'Dhuhr',
        'Jumuah',
        'Asr',
        'Maghrib',
        'Isha',
      ];
      for (String p in prayers) {
        _adjustments[p] = prefs.getInt('$keyAdjustPrefix$p') ?? 0;
      }
    } catch (_) {}
  }

  Coordinates? _coordinates;
  CalculationMethod _method = CalculationMethod.egyptian;
  Madhab _madhab = Madhab.shafi;
  int _ramadanIshaDelayMode = 0; // 0=Original, 90=90min, 120=120min
  int _hijriOffset = 0; // Manual user correction (-2 to +2)
  int _localHijriDelta = 0; // Country-based delta (+1/-1) – no Firebase needed
  bool _is24Hour = false;

  // Multi-Location
  List<CityProfile> _savedCities = [];
  CityProfile? _activeCity;
  String _currentCityName = "";

  // Manual adjustments in minutes
  final Map<String, int> _adjustments = {
    'Fajr': 0,
    'Sunrise': 0,
    'Dhuhr': 0,
    'Jumuah': 0,
    'Asr': 0,
    'Maghrib': 0,
    'Isha': 0,
  };

  // Keys for SharedPreferences
  static const String keyMethod = 'calculation_method';
  static const String keyMadhab = 'madhab';

  /// Key for the user's manual Hijri correction (NEVER written by Firebase).
  static const String keyHijriOffset = 'hijri_offset_manual';

  /// Key for the country-based local delta (independent of Firebase).
  static const String keyLocalHijriDelta = 'hijri_local_delta';

  /// Stores the Hijri month in which the user last set the manual offset.
  /// On a new month the offset is auto-reset to 0.
  static const String keyHijriOffsetMonth = 'hijri_offset_month';

  /// Pure Kahf-window check, unit-testable: [now] against today's Maghrib.
  /// The window is Thursday-after-Maghrib → Friday-before-Maghrib.
  static bool isKahfTimeFor(DateTime now, DateTime maghribToday) {
    // Friday: Before Maghrib
    if (now.weekday == DateTime.friday) {
      return now.isBefore(maghribToday);
    }

    // Thursday: After Maghrib
    if (now.weekday == DateTime.thursday) {
      return now.isAfter(maghribToday);
    }

    return false;
  }

  /// Display gate for the Kahf checkbox in "حاسب نفسك" (proposal #4):
  /// the Kahf window when it is known, civil Friday as the fallback when
  /// prayer times are unavailable (P3-8: an unknown window keeps the old
  /// behaviour instead of hiding the row).
  static bool showKahfCheckbox({
    required bool? kahfTime,
    required DateTime now,
  }) {
    return kahfTime ?? now.weekday == DateTime.friday;
  }

  /// Returns true if it is currently the window for Surah Al-Kahf
  /// (From Thursday Maghrib to Friday Maghrib).
  bool isKahfTime() {
    return isKahfTimeOrNull() ?? false;
  }

  /// Like [isKahfTime], but null when prayer times are unavailable, so the
  /// caller can tell "unknown" from "outside the window" (P3-8: a Kahf
  /// completion is only blocked when the window is KNOWN to be closed).
  bool? isKahfTimeOrNull() {
    final now = DateTime.now();
    final times = getPrayerTimes();
    if (times == null) return null;

    final maghrib = times.timeForPrayer(Prayer.maghrib);
    if (maghrib == null) return null;

    return isKahfTimeFor(now, maghrib);
  }

  static const String keyIs24Hour = 'is_24_hour';
  static const String keyAdjustPrefix = 'adjust_';
  static const String keyRamadanCycle = 'ramadan_isha_delay';
  static const String keySavedCities = 'saved_cities';
  static const String keyActiveCityId = 'active_city_id';

  bool _isInitializing = false;
  bool _locationRefreshInProgress = false;
  DateTime? _lastInitTime;

  Future<void> saveSettingsToPrefs() async {
    // Full native sync, not a partial one: writing GPS coordinates
    // while a city is active (and skipping offset_*) let the
    // native schedule on app open arm the adhan at GPS coords with
    // city method/offsets — ~0.5 degree of longitude is ~2
    // minutes of adhan shift (2026-12-29 audit).
    await _syncNativeEngineConfig();
    await CacheHelper.prefs.setInt(
      'firebase_hijri_offset',
      RemoteConfigService.globalHijriOffset,
    );
  }

  Future<void> init() async {
    if (_isInitializing) return;
    if (_lastInitTime != null &&
        DateTime.now().difference(_lastInitTime!) <
            const Duration(seconds: 30)) {
      // If initialized recently, only update persistent elements without heavy rescheduling
      updatePersistentElements();
      return;
    }

    _isInitializing = true;
    _lastInitTime = DateTime.now();

    try {
      // Note: RemoteConfigService.init() is now handled in main() to avoid redundancy
      await _loadSettings();
      await Future.delayed(Duration.zero); // Yield

      // Non-blocking location acquisition: Use cached or default coordinates first,
      // then refresh in background.
      await _initializeLocationFromCache();

      // Save settings to prefs for native code
      await saveSettingsToPrefs();
      unawaited(
        _scheduleNextLocationRefresh(trigger: 'prayer_service_initialized'),
      );

      await Future.delayed(Duration.zero); // Yield

      // Defer heavy notification and alarm scheduling until after app startup
      Future.delayed(const Duration(seconds: 1), () {
        unawaited(
          _rebuildNotificationsFromAvailableCoordinates(
            trigger: 'app_startup',
            locationSource: 'saved_coordinates',
            fixAgeMs: _savedLocationAgeMs(),
          ),
        );
        if (WidgetsBinding.instance.lifecycleState ==
            AppLifecycleState.resumed) {
          _refreshLocationInBackground();
          // Also check if GPS is stale (> 7 days) and silently refresh in background
          refreshLocationIfStale();
        }
      });
    } finally {
      _isInitializing = false;
    }
  }

  Future<void> _initializeLocationFromCache() async {
    final prefs = CacheHelper.prefs;
    double? lat = prefs.getDouble('last_lat');
    double? lng = prefs.getDouble('last_lng');

    if (lat != null && lng != null) {
      _coordinates = Coordinates(lat, lng);
      AppLogger.logEvent('PrayerLocationRefresh', 'cached_location_loaded', {
        'source': 'saved_coordinates',
        'coordinates_logged': false,
      });
    } else {
      // In-memory only: persisting the Cairo fallback as a GPS
      // fix made it indistinguishable from a real location and
      // shifted the adhan minutes for anyone east/west of Cairo.
      _coordinates = Coordinates(30.0444, 31.2357);
      AppLogger.logEvent(
        'PrayerLocationRefresh',
        'location_fallback_selected',
        {'source': 'default_cairo_coordinates', 'coordinates_logged': false},
      );
    }
  }

  Future<PrayerLocationResolution> _resolveLocationFix({
    required String trigger,
    Duration currentFixTimeout = const Duration(seconds: 15),
  }) async {
    final prefs = CacheHelper.prefs;
    final savedTimestampMs = prefs.getInt('last_gps_update_ms');
    final DateTime? newerThan = savedTimestampMs == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(savedTimestampMs);
    final resolution = await PrayerLocationResolver.resolve(
      newerThan: newerThan,
      // Manual update means the user explicitly wants a fresh GPS fix.
      preferFreshLastKnown: trigger != 'manual_update',
      getCurrentFix: () async {
        final accessCheckStartedAt = DateTime.now();
        bool? serviceEnabled;
        LocationPermission? permission;
        try {
          serviceEnabled = await Geolocator.isLocationServiceEnabled();
          permission = await Geolocator.checkPermission();
          if (!serviceEnabled) {
            throw const PrayerLocationAcquisitionException(
              'location_service_disabled',
            );
          }
          if (permission == LocationPermission.denied ||
              permission == LocationPermission.deniedForever) {
            throw const PrayerLocationAcquisitionException(
              'location_permission_unavailable',
            );
          }
          AppLogger.logEvent(
            'PrayerLocationRefresh',
            'location_access_check_finished',
            {
              'trigger': trigger,
              'duration_ms': DateTime.now()
                  .difference(accessCheckStartedAt)
                  .inMilliseconds,
              'service_enabled': serviceEnabled,
              'permission': permission.name,
              'outcome': 'allowed',
              'coordinates_logged': false,
            },
          );
        } catch (error) {
          AppLogger.logEvent(
            'PrayerLocationRefresh',
            'location_access_check_finished',
            {
              'trigger': trigger,
              'duration_ms': DateTime.now()
                  .difference(accessCheckStartedAt)
                  .inMilliseconds,
              'service_enabled': serviceEnabled,
              'permission': permission?.name,
              'outcome': 'failed',
              'safe_failure_type': error.runtimeType.toString(),
              'failure_reason': error is PrayerLocationAcquisitionException
                  ? error.reason
                  : null,
              'coordinates_logged': false,
            },
          );
          rethrow;
        }

        final currentFixStartedAt = DateTime.now();
        AppLogger.logEvent('PrayerLocationRefresh', 'current_fix_started', {
          'trigger': trigger,
          'accuracy': 'medium',
          'timeout_ms': currentFixTimeout.inMilliseconds,
          'coordinates_logged': false,
        });
        try {
          final position = await Geolocator.getCurrentPosition(
            locationSettings: LocationSettings(
              accuracy: LocationAccuracy.medium,
              timeLimit: currentFixTimeout,
            ),
          ).timeout(currentFixTimeout);
          AppLogger.logEvent('PrayerLocationRefresh', 'current_fix_finished', {
            'trigger': trigger,
            'duration_ms': DateTime.now()
                .difference(currentFixStartedAt)
                .inMilliseconds,
            'fix_age_ms': DateTime.now()
                .difference(position.timestamp)
                .inMilliseconds,
            'accuracy_m': position.accuracy,
            'outcome': 'success',
            'coordinates_logged': false,
          });
          return PrayerLocationFix(
            latitude: position.latitude,
            longitude: position.longitude,
            timestamp: position.timestamp,
            accuracy: position.accuracy,
          );
        } catch (error) {
          AppLogger.logEvent('PrayerLocationRefresh', 'current_fix_finished', {
            'trigger': trigger,
            'duration_ms': DateTime.now()
                .difference(currentFixStartedAt)
                .inMilliseconds,
            'outcome': 'failed',
            'safe_failure_type': error.runtimeType.toString(),
            'failure_reason': error is PrayerLocationAcquisitionException
                ? error.reason
                : null,
            'coordinates_logged': false,
          });
          rethrow;
        }
      },
      getLastKnownFix: () async {
        final lookupStartedAt = DateTime.now();
        AppLogger.logEvent(
          'PrayerLocationRefresh',
          'last_known_lookup_started',
          {'trigger': trigger, 'coordinates_logged': false},
        );
        try {
          final position = await Geolocator.getLastKnownPosition().timeout(
            const Duration(seconds: 3),
          );
          final ageMs = position == null
              ? null
              : DateTime.now().difference(position.timestamp).inMilliseconds;
          AppLogger.logEvent(
            'PrayerLocationRefresh',
            'last_known_lookup_finished',
            {
              'trigger': trigger,
              'duration_ms': DateTime.now()
                  .difference(lookupStartedAt)
                  .inMilliseconds,
              'outcome': position == null ? 'empty' : 'fallback_available',
              'source': PrayerLocationFixSource.lastKnownPosition.name,
              'is_stale': position != null,
              'fix_age_ms': ageMs,
              'accuracy_m': position?.accuracy,
              'coordinates_logged': false,
            },
          );
          if (position == null) return null;
          return PrayerLocationFix(
            latitude: position.latitude,
            longitude: position.longitude,
            timestamp: position.timestamp,
            accuracy: position.accuracy,
          );
        } catch (error) {
          AppLogger.logEvent(
            'PrayerLocationRefresh',
            'last_known_lookup_finished',
            {
              'trigger': trigger,
              'duration_ms': DateTime.now()
                  .difference(lookupStartedAt)
                  .inMilliseconds,
              'outcome': 'failed',
              'safe_failure_type': error.runtimeType.toString(),
              'source': PrayerLocationFixSource.lastKnownPosition.name,
              'coordinates_logged': false,
            },
          );
          rethrow;
        }
      },
    );

    final fix = resolution.fix;
    AppLogger.logEvent('PrayerLocationRefresh', 'fix_resolved', {
      'trigger': trigger,
      'outcome': fix == null
          ? 'failed'
          : resolution.source == PrayerLocationFixSource.lastKnownPosition
          ? 'fallback'
          : 'success',
      'source': resolution.source?.name ?? 'none',
      'is_stale':
          resolution.source == PrayerLocationFixSource.lastKnownPosition,
      'current_failure': resolution.currentFailure,
      'last_known_failure': resolution.lastKnownFailure,
      'fix_age_ms': fix?.timestamp == null
          ? null
          : DateTime.now().difference(fix!.timestamp!).inMilliseconds,
      'coordinates_logged': false,
    });
    return resolution;
  }

  Future<void> _updateCityNameFromCoordinates(
    double latitude,
    double longitude, {
    required String trigger,
  }) async {
    try {
      final placemarks = await placemarkFromCoordinates(
        latitude,
        longitude,
      ).timeout(const Duration(seconds: 5));
      if (placemarks.isEmpty) return;
      final place = placemarks.first;
      final city = place.locality?.isNotEmpty == true
          ? place.locality
          : place.subAdministrativeArea;
      final prefs = CacheHelper.prefs;
      if (city != null && city.isNotEmpty) {
        await prefs.setString('last_city_name', city);
        _currentCityName = city;
        notifyListeners();
      }
      final country = place.country;
      if (country != null && country.isNotEmpty) {
        await prefs.setString('last_country_name', country);
      }
      final isoCode = place.isoCountryCode;
      if (isoCode != null && isoCode.isNotEmpty) {
        await prefs.setString('last_iso_country_code', isoCode);
      }
    } catch (error) {
      AppLogger.logEvent('PrayerLocationRefresh', 'reverse_geocoding_failed', {
        'trigger': trigger,
        'safe_failure_type': error.runtimeType.toString(),
        'coordinates_logged': false,
      });
    }
  }

  int? _savedLocationAgeMs() {
    final savedTimestampMs = CacheHelper.prefs.getInt('last_gps_update_ms');
    if (savedTimestampMs == null) return null;
    return DateTime.now()
        .difference(DateTime.fromMillisecondsSinceEpoch(savedTimestampMs))
        .inMilliseconds;
  }

  Future<void> _rebuildNotificationsFromAvailableCoordinates({
    required String trigger,
    required String locationSource,
    int? fixAgeMs,
    String? currentFailure,
    String? lastKnownFailure,
  }) async {
    if (getPrayerTimes() == null) {
      AppLogger.logEvent(
        'PrayerLocationRefresh',
        'notification_rebuild_finished',
        {
          'trigger': trigger,
          'outcome': 'skipped_no_prayer_coordinates',
          'location_source': locationSource,
          'is_stale': true,
          'fix_age_ms': fixAgeMs,
          'current_failure': currentFailure,
          'last_known_failure': lastKnownFailure,
          'coordinates_logged': false,
        },
      );
      return;
    }

    // Don't rebuild from the same stale coordinates repeatedly: every
    // app open + every GPS timeout rebuilt the whole schedule on
    // 2026-12-23 (often twice within seconds: app_startup, then the
    // location fallback). Same civil day + same saved fix + same
    // source within 30 minutes is a duplicate; a new day, a newer fix
    // or a different source always rebuilds.
    final prefs = CacheHelper.prefs;
    // Source label and fix timestamp are deliberately excluded:
    // app_startup (saved_coordinates) followed seconds later by
    // app_start (lastKnownPosition) at the same coordinates rebuilt
    // twice. Coordinates/settings/day define the schedule.
    final signature =
        '${DateTime.now().year}-${DateTime.now().month}-${DateTime.now().day}'
        '|${_coordinates?.latitude.toStringAsFixed(4)}'
        '|${_coordinates?.longitude.toStringAsFixed(4)}'
        '|${_activeCity?.id ?? 'gps'}|${_method.name}|${_madhab.name}'
        '|${adjustments.values.join(',')}';
    final lastSignature = prefs.getString('last_stale_rebuild_signature');
    final lastAtMs = prefs.getInt('last_stale_rebuild_at_ms') ?? 0;
    if (lastSignature == signature &&
        DateTime.now().millisecondsSinceEpoch - lastAtMs <
            const Duration(minutes: 30).inMilliseconds) {
      AppLogger.logEvent(
        'PrayerLocationRefresh',
        'notification_rebuild_finished',
        {
          'trigger': trigger,
          'outcome': 'skipped_duplicate_stale_rebuild',
          'location_source': locationSource,
          'is_stale': true,
          'fix_age_ms': fixAgeMs,
          'current_failure': currentFailure,
          'last_known_failure': lastKnownFailure,
          'coordinates_logged': false,
        },
      );
      return;
    }
    // Cutoff choke point: no trigger (app open, manual, fallback)
    // may move an imminent adhan; defer the rebuild past it.
    final imminent = _imminentAdhanAt();
    if (imminent != null) {
      await _deferLocationRefreshPastAdhan(imminent);
      AppLogger.logEvent('PrayerLocationRefresh', 'adhan_cutoff', {
        'trigger': trigger,
        'outcome': 'rebuild_deferred_past_adhan',
        'coordinates_logged': false,
      });
      return;
    }
    final startedAt = DateTime.now();
    try {
      await scheduleNotifications(
        isUserAction: false,
        scheduleLocationRefresh: false,
        forceTimingSave: true,
      );
      await prefs.setString('last_stale_rebuild_signature', signature);
      await prefs.setInt(
        'last_stale_rebuild_at_ms',
        DateTime.now().millisecondsSinceEpoch,
      );
      AppLogger.logEvent(
        'PrayerLocationRefresh',
        'notification_rebuild_finished',
        {
          'trigger': trigger,
          'outcome': 'scheduled',
          'location_source': locationSource,
          'is_stale': true,
          'fix_age_ms': fixAgeMs,
          'current_failure': currentFailure,
          'last_known_failure': lastKnownFailure,
          'duration_ms': DateTime.now().difference(startedAt).inMilliseconds,
          'coordinates_logged': false,
        },
      );
    } catch (error) {
      AppLogger.logEvent(
        'PrayerLocationRefresh',
        'notification_rebuild_finished',
        {
          'trigger': trigger,
          'outcome': 'failed',
          'location_source': locationSource,
          'is_stale': true,
          'fix_age_ms': fixAgeMs,
          'current_failure': currentFailure,
          'last_known_failure': lastKnownFailure,
          'safe_failure_type': error.runtimeType.toString(),
          'duration_ms': DateTime.now().difference(startedAt).inMilliseconds,
          'coordinates_logged': false,
        },
      );
    }
  }

  Future<void> _refreshLocationInBackground({
    String trigger = 'app_start',
    DateTime? expectedPrayerAt,
    String? prayerName,
  }) async {
    final startedAt = DateTime.now();
    void logFinished(
      String outcome, {
      String? reason,
      String? distanceBucket,
      String? currentFailure,
      String? lastKnownFailure,
      String? locationSource,
      bool isStale = false,
      int? fixAgeMs,
    }) {
      AppLogger.logEvent('PrayerLocationRefresh', 'attempt_finished', {
        'trigger': trigger,
        'expected_prayer': prayerName,
        'expected_prayer_at': expectedPrayerAt?.toIso8601String(),
        'actual_started_at': startedAt.toIso8601String(),
        'actual_finished_at': DateTime.now().toIso8601String(),
        'duration_ms': DateTime.now().difference(startedAt).inMilliseconds,
        'outcome': outcome,
        'reason': reason,
        'distance_bucket': distanceBucket,
        'current_failure': currentFailure,
        'last_known_failure': lastKnownFailure,
        'location_source': locationSource,
        'is_stale': isStale,
        'fix_age_ms': fixAgeMs,
        'coordinates_logged': false,
      });
    }

    AppLogger.logEvent('PrayerLocationRefresh', 'attempt_started', {
      'trigger': trigger,
      'expected_prayer': prayerName,
      'expected_prayer_at': expectedPrayerAt?.toIso8601String(),
      'actual_started_at': startedAt.toIso8601String(),
      'outcome': 'attempted',
      'coordinates_logged': false,
    });
    if (_locationRefreshInProgress) {
      logFinished('skipped', reason: 'refresh_already_in_progress');
      return;
    }
    // Case 42: never move an imminent adhan — defer past it,
    // whatever the trigger (app open/manual included).
    final cutoffAt = expectedPrayerAt ?? _imminentAdhanAt();
    if (_adhanCutoffActive(cutoffAt)) {
      await _deferLocationRefreshPastAdhan(cutoffAt!);
      logFinished('skipped', reason: 'adhan_cutoff_deferred_past_prayer');
      return;
    }
    _locationRefreshInProgress = true;
    try {
      // Background (before-prayer alarm) GPS needs the "always"
      // location grant. With while-in-use only, Android denies the
      // fix in the background: attempting it just burned the timeout
      // and spammed failures before every prayer. Use the saved
      // coordinates immediately instead; the foreground app-open
      // refresh still updates them under while-in-use.
      if (trigger == 'before_prayer') {
        LocationPermission? permission;
        try {
          permission = await Geolocator.checkPermission();
        } catch (_) {}
        if (permission != LocationPermission.always) {
          await _rebuildNotificationsFromAvailableCoordinates(
            trigger: trigger,
            locationSource: 'saved_coordinates',
            fixAgeMs: _savedLocationAgeMs(),
            currentFailure: 'background_location_not_granted',
          );
          logFinished(
            'fallback',
            reason:
                'background_gps_skipped_permission_${permission?.name ?? 'unknown'}_saved_coordinates_used',
            locationSource: 'saved_coordinates',
            isStale: true,
            fixAgeMs: _savedLocationAgeMs(),
          );
          return;
        }
      }
      if (_activeCity != null) {
        logFinished('skipped', reason: 'manual_city_override');
        return;
      }
      final resolution = await _resolveLocationFix(trigger: trigger);
      final fix = resolution.fix;
      if (fix == null) {
        final savedAgeMs = _savedLocationAgeMs();
        final hasSavedPrayerTimes = getPrayerTimes() != null;
        await _rebuildNotificationsFromAvailableCoordinates(
          trigger: trigger,
          locationSource: 'saved_coordinates',
          fixAgeMs: savedAgeMs,
          currentFailure: resolution.currentFailure,
          lastKnownFailure: resolution.lastKnownFailure,
        );
        logFinished(
          hasSavedPrayerTimes ? 'fallback' : 'failed',
          reason: hasSavedPrayerTimes
              ? 'gps_and_last_known_unavailable_notifications_rebuilt_from_saved_coordinates'
              : 'current_and_last_known_positions_unavailable',
          currentFailure: resolution.currentFailure,
          lastKnownFailure: resolution.lastKnownFailure,
          locationSource: hasSavedPrayerTimes ? 'saved_coordinates' : null,
          isStale: hasSavedPrayerTimes,
          fixAgeMs: savedAgeMs,
        );
        return;
      }

      final fixAgeMs = fix.timestamp == null
          ? null
          : DateTime.now().difference(fix.timestamp!).inMilliseconds;
      if (resolution.source == PrayerLocationFixSource.lastKnownPosition) {
        _coordinates = Coordinates(fix.latitude, fix.longitude);
        // Persist a newer, fresh, accurate last-known fix. Previously
        // it was used for one rebuild but last_gps_update_ms stayed
        // 5-6 days old, so every open treated location as stale and
        // rebuilt again.
        final prefs = CacheHelper.prefs;
        final savedMs = prefs.getInt('last_gps_update_ms') ?? 0;
        final fixMs = fix.timestamp?.millisecondsSinceEpoch;
        final freshEnough =
            fixMs != null &&
            fixMs > savedMs &&
            DateTime.now().difference(fix.timestamp!) <=
                const Duration(minutes: 10) &&
            (fix.accuracy == null || fix.accuracy! <= 500);
        if (freshEnough) {
          await prefs.setDouble('last_lat', fix.latitude);
          await prefs.setDouble('last_lng', fix.longitude);
          await prefs.setDouble('latitude', fix.latitude);
          await prefs.setDouble('longitude', fix.longitude);
          await prefs.setInt('last_gps_update_ms', fixMs);
          AppLogger.logEvent('PrayerLocationRefresh', 'last_known_persisted', {
            'trigger': trigger,
            'fix_age_ms': fixAgeMs,
            'coordinates_logged': false,
          });
        }
        await _rebuildNotificationsFromAvailableCoordinates(
          trigger: trigger,
          locationSource: resolution.source!.name,
          fixAgeMs: fixAgeMs,
          currentFailure: resolution.currentFailure,
          lastKnownFailure: resolution.lastKnownFailure,
        );
        logFinished(
          'fallback',
          reason: 'last_known_position_used_and_notifications_rebuilt',
          currentFailure: resolution.currentFailure,
          lastKnownFailure: resolution.lastKnownFailure,
          locationSource: resolution.source?.name,
          isStale: true,
          fixAgeMs: fixAgeMs,
        );
        return;
      }

      final prefs = CacheHelper.prefs;
      final savedTimestampMs = prefs.getInt('last_gps_update_ms');
      final incomingTimestampMs = fix.timestamp?.millisecondsSinceEpoch;
      if (incomingTimestampMs == null ||
          (savedTimestampMs != null &&
              incomingTimestampMs <= savedTimestampMs)) {
        final savedAgeMs = _savedLocationAgeMs();
        await _rebuildNotificationsFromAvailableCoordinates(
          trigger: trigger,
          locationSource: 'saved_coordinates',
          fixAgeMs: savedAgeMs,
          currentFailure: incomingTimestampMs == null
              ? 'current_fix_timestamp_unavailable'
              : 'current_fix_not_newer_than_saved',
          lastKnownFailure: resolution.lastKnownFailure,
        );
        logFinished(
          'fallback',
          reason: incomingTimestampMs == null
              ? 'current_fix_timestamp_unavailable_notifications_rebuilt_from_saved_coordinates'
              : 'current_fix_not_newer_than_saved_notifications_rebuilt_from_saved_coordinates',
          currentFailure: incomingTimestampMs == null
              ? 'current_fix_timestamp_unavailable'
              : 'current_fix_not_newer_than_saved',
          lastKnownFailure: resolution.lastKnownFailure,
          locationSource: 'saved_coordinates',
          isStale: true,
          fixAgeMs: savedAgeMs,
        );
        return;
      }

      // A coarse fix (>500 m) can shift the adhan by minutes;
      // keep the saved coordinates instead of rescheduling on it.
      if (fix.accuracy != null && fix.accuracy! > 500) {
        await _rebuildNotificationsFromAvailableCoordinates(
          trigger: trigger,
          locationSource: 'saved_coordinates',
          fixAgeMs: _savedLocationAgeMs(),
          currentFailure: 'fix_accuracy_too_coarse',
        );
        logFinished(
          'fallback',
          reason: 'fix_accuracy_too_coarse_saved_coordinates_used',
          locationSource: 'saved_coordinates',
          isStale: true,
          fixAgeMs: _savedLocationAgeMs(),
        );
        return;
      }
      final oldLat = _coordinates?.latitude;
      final oldLng = _coordinates?.longitude;
      _coordinates = Coordinates(fix.latitude, fix.longitude);
      await prefs.setDouble('last_lat', fix.latitude);
      await prefs.setDouble('last_lng', fix.longitude);
      await prefs.setDouble('latitude', fix.latitude);
      await prefs.setDouble('longitude', fix.longitude);
      await prefs.setInt('last_gps_update_ms', incomingTimestampMs);

      bool shouldReschedule = true;
      double? distanceMeters;
      if (oldLat != null && oldLng != null) {
        distanceMeters = Geolocator.distanceBetween(
          oldLat,
          oldLng,
          fix.latitude,
          fix.longitude,
        );
        if (distanceMeters < 1000) {
          shouldReschedule = false;
        }
      }

      if (shouldReschedule &&
          _adhanCutoffActive(expectedPrayerAt ?? _imminentAdhanAt())) {
        // Coordinates are saved above for the NEXT prayer; this
        // adhan keeps its armed time. Rebuild after it fires.
        await _deferLocationRefreshPastAdhan(
          (expectedPrayerAt ?? _imminentAdhanAt())!,
        );
        AppLogger.logEvent('PrayerLocationRefresh', 'adhan_cutoff', {
          'trigger': trigger,
          'expected_prayer': prayerName,
          'outcome': 'coordinates_saved_rebuild_deferred_past_adhan',
        });
      } else if (shouldReschedule) {
        await scheduleNotifications(
          isUserAction: false,
          scheduleLocationRefresh: false,
        );
      } else {
        await updatePersistentElements();
      }

      // Display must move with the armed epoch, never diverge.
      notifyListeners();
      unawaited(
        _updateCityNameFromCoordinates(
          fix.latitude,
          fix.longitude,
          trigger: trigger,
        ),
      );
      logFinished(
        'success',
        reason: 'location_current_position',
        currentFailure: resolution.currentFailure,
        lastKnownFailure: resolution.lastKnownFailure,
        locationSource: resolution.source?.name,
        fixAgeMs: fixAgeMs,
        distanceBucket: distanceMeters == null
            ? null
            : _locationDistanceBucket(distanceMeters),
      );
    } catch (e) {
      logFinished('failed', reason: 'processing_exception_${e.runtimeType}');
    } finally {
      _locationRefreshInProgress = false;
    }
  }

  // ── Periodic Location Refresh ─────────────────────────────────────────────
  // Called on every app open (via init()) to refresh GPS if stale (> 24h).
  // Keeps saved coordinates for calculations but never reports them as a fresh update.
  Future<void> refreshLocationIfStale() async {
    // Skip when an active city is selected (user's explicit override)
    if (_activeCity != null) return;

    final prefs = CacheHelper.prefs;
    final lastMs = prefs.getInt('last_gps_update_ms') ?? 0;
    final daysSinceLast = DateTime.now()
        .difference(DateTime.fromMillisecondsSinceEpoch(lastMs))
        .inDays;

    if (DateTime.now().millisecondsSinceEpoch - lastMs <
        const Duration(hours: 24).inMilliseconds) {
      return; // Still fresh — no need to refresh
    }

    debugPrint(
      'PrayerService: GPS stale ($daysSinceLast days old). Requesting fresh fix...',
    );
    AppLogger.logEvent('PrayerLocationRefresh', 'stale_refresh_due', {
      'age_days_before_update': daysSinceLast,
      'coordinates_logged': false,
    });
    await _refreshLocationInBackground(trigger: 'app_open_stale_check');
  }

  Future<void> _syncNativeEngineConfig() async {
    final prefs = CacheHelper.prefs;

    // Write effective coordinates so NativePrayerManager can read them even if an active city is selected
    if (_activeCity != null) {
      await prefs.setDouble('latitude', _activeCity!.latitude);
      await prefs.setDouble('longitude', _activeCity!.longitude);
      await prefs.setString(
        'calculation_method',
        _activeCity!.calculationMethod,
      );
      await prefs.setString('madhab', _activeCity!.madhab);
    } else if (_coordinates != null) {
      await prefs.setDouble('latitude', _coordinates!.latitude);
      await prefs.setDouble('longitude', _coordinates!.longitude);
    }

    // Write effective adjustments (offsets)
    final effectiveAdjustments = adjustments;
    await prefs.setInt('offset_Fajr', effectiveAdjustments['Fajr'] ?? 0);
    await prefs.setInt('offset_Sunrise', effectiveAdjustments['Sunrise'] ?? 0);
    await prefs.setInt('offset_Dhuhr', effectiveAdjustments['Dhuhr'] ?? 0);
    await prefs.setInt('offset_Jumuah', effectiveAdjustments['Jumuah'] ?? 0);
    await prefs.setInt('offset_Asr', effectiveAdjustments['Asr'] ?? 0);
    await prefs.setInt('offset_Maghrib', effectiveAdjustments['Maghrib'] ?? 0);
    await prefs.setInt('offset_Isha', effectiveAdjustments['Isha'] ?? 0);
    await prefs.setInt('hijri_offset', hijriOffset);
    // Publish the civil-date Hijri contract before any native calculation.
    await cacheHijriDatesForNative(hijriOffset);
  }

  final _notificationScheduleRunner = NotificationScheduleRunner();
  final _timingEditSessions = TimingEditSessionCoordinator();
  bool _cityOffsetsDirty = false;

  /// Opens a page-level timing-edit session (prayer alarms page):
  /// edits inside it only mark the session dirty, so no rebuild
  /// runs behind the taps while the user adjusts offsets/minutes.
  void beginTimingEditSession() => _timingEditSessions.begin();

  /// Closes one session frame; returns the dirty reasons when a
  /// save is due on leaving the page, otherwise null.
  Set<String>? finishTimingEditSession() => _timingEditSessions.finish();

  bool get timingEditSessionActive => _timingEditSessions.isActive;

  /// Marks a timing edit dirty inside an open session. Returns
  /// false when no session is open (caller schedules immediately).
  bool markTimingEditDirty(String reason) {
    final marked = _timingEditSessions.markDirty(reason);
    if (marked) {
      _debounceTimer?.cancel();
      AppLogger.logEvent('TimingSave', 'timing_edit_deferred_to_page_exit', {
        'reason': reason,
        'dirty_reasons': _timingEditSessions.dirtyReasons.join(','),
      });
    }
    return marked;
  }

  /// One forced background rebuild for a user timing edit: old
  /// schedules are cancelled/replaced and the new timing applies
  /// from the next upcoming occurrence (native debounce bypassed).
  Future<void> saveTimingEditsNow({Set<String>? reasons}) async {
    _debounceTimer?.cancel();
    final effectiveReasons = <String>{
      ...?reasons,
      ..._timingEditSessions.consumeDirty(),
    };
    final startedAt = DateTime.now();
    AppLogger.logEvent('TimingSave', 'timing_save_started', {
      'reasons': effectiveReasons.join(','),
    });
    try {
      if (_cityOffsetsDirty) {
        await _saveCities();
        _cityOffsetsDirty = false;
      } else if (_activeCity == null) {
        final prefs = CacheHelper.prefs;
        for (final entry in _adjustments.entries) {
          await prefs.setInt('$keyAdjustPrefix${entry.key}', entry.value);
        }
      }
      notifyListeners();
      await scheduleNotifications(isUserAction: true, forceTimingSave: true);
      AppLogger.logEvent('TimingSave', 'timing_save_finished', {
        'reasons': effectiveReasons.join(','),
        'duration_ms': DateTime.now().difference(startedAt).inMilliseconds,
        'outcome': 'next_occurrence_uses_new_timing_old_schedules_replaced',
      });
    } catch (error, stack) {
      AppLogger.logFailure('TimingSave', 'timing_save_failed', error, stack, {
        'reasons': effectiveReasons.join(','),
      });
      rethrow;
    }
  }

  /// Discrete timing edit outside a page session: rebuild now in
  /// the background. Inside a session it only marks dirty and the
  /// page-exit save applies it.
  Future<void> _applyTimingEdit(String reason) async {
    if (markTimingEditDirty(reason)) return;
    await saveTimingEditsNow(reasons: {reason});
  }

  Future<void> scheduleNotifications({
    bool isUserAction = true,
    bool scheduleLocationRefresh = true,
    bool forceTimingSave = false,
  }) async {
    await _notificationScheduleRunner.run(
      (userAction, force) async {
        await _syncNativeEngineConfig();
        final times = getPrayerTimes();
        if (times == null) {
          AppLogger.logEvent('PrayerService', 'schedule_skipped', {
            'reason': 'no_prayer_times',
            'isUserAction': userAction,
            'force': force,
          });
          if (force) {
            throw StateError('timing_save_no_prayer_times');
          }
          return;
        }
        await NotificationService.schedulePrayerNotifications(
          times,
          isUserAction: userAction,
          forceTimingSave: force,
        );
        try {
          await updatePersistentElements();
        } catch (error, stack) {
          // Alarms are already replaced; a widget/bar refresh
          // failure must not report the timing save as failed.
          AppLogger.logFailure(
            'PrayerService',
            'persistent_elements_update_failed',
            error,
            stack,
          );
        }
      },
      isUserAction: isUserAction,
      force: forceTimingSave,
    );
    if (scheduleLocationRefresh) {
      unawaited(
        _scheduleNextLocationRefresh(trigger: 'prayer_notification_schedule'),
      );
    }
  }

  static const int _prayerLocationRefreshAlarmId = 724618;

  /// Case 42: refresh 20 minutes before the earliest pre-alert
  /// (pre-prayer sound `time_pre_*`, default 15, or the Salati
  /// pre-adhan reminder), i.e. inside the 15-30 minute window
  /// before the pre-alert — not 10 minutes before the adhan,
  /// which was after the pre-alert had already fired with the
  /// old location.
  Duration get _locationRefreshLeadTime {
    final prefs = CacheHelper.prefs;
    var preAlertMinutes = prefs.getInt('pre_adhan_reminder_minutes') ?? 0;
    for (final name in const ['Fajr', 'Dhuhr', 'Asr', 'Maghrib', 'Isha']) {
      final minutes = prefs.getInt('time_pre_$name') ?? 15;
      if (minutes > preAlertMinutes) preAlertMinutes = minutes;
    }
    return Duration(minutes: preAlertMinutes + 20);
  }

  /// Case 42 late cutoff: inside 10 minutes of the expected adhan
  /// (or after it), a location rebuild must never move that adhan.
  /// The refresh is deferred until just after the prayer instead.
  /// The adhan inside the cutoff window right now, if any —
  /// derived from current times so every trigger is covered, not
  /// only the before-prayer alarm that knows its expected time.
  DateTime? _imminentAdhanAt() {
    final times = getPrayerTimes();
    if (times == null) return null;
    final now = DateTime.now();
    for (final prayer in const [
      Prayer.fajr,
      Prayer.dhuhr,
      Prayer.asr,
      Prayer.maghrib,
      Prayer.isha,
    ]) {
      final at = times.timeForPrayer(prayer);
      if (at != null && _adhanCutoffActive(at)) return at;
    }
    // Just after Isha the next Fajr is tomorrow; the window only
    // matters within 10 minutes, which today's Fajr cannot be.
    if (now.hour < 1) return null;
    return null;
  }

  bool _adhanCutoffActive(DateTime? expectedPrayerAt) {
    if (expectedPrayerAt == null) return false;
    final now = DateTime.now();
    // Window: [adhan-10m, adhan+2m]. After that the adhan has
    // fired and the deferred refresh must run, not defer again.
    return !now.isBefore(
          expectedPrayerAt.subtract(const Duration(minutes: 10)),
        ) &&
        now.isBefore(expectedPrayerAt.add(const Duration(minutes: 2)));
  }

  Future<void> _deferLocationRefreshPastAdhan(DateTime expectedPrayerAt) async {
    try {
      await AndroidAlarmManager.oneShotAt(
        expectedPrayerAt.add(const Duration(minutes: 3)),
        _prayerLocationRefreshAlarmId,
        prayerLocationRefreshCallback,
        exact: true,
        wakeup: true,
        rescheduleOnReboot: true,
      );
    } catch (_) {}
  }

  Future<void> _scheduleNextLocationRefresh({required String trigger}) async {
    final requestedAt = DateTime.now();
    try {
      if (defaultTargetPlatform != TargetPlatform.android) {
        AppLogger.logEvent('PrayerLocationRefresh', 'schedule_skipped', {
          'trigger': trigger,
          'platform': defaultTargetPlatform.name,
          'reason': 'android_alarm_manager_unavailable_on_platform',
          'requested_at': requestedAt.toIso8601String(),
          'actual_at': DateTime.now().toIso8601String(),
          'delivery': 'unsupported_platform',
          'outcome': 'skipped',
        });
        return;
      }
      if (_activeCity != null) {
        final cancelled = await AndroidAlarmManager.cancel(
          _prayerLocationRefreshAlarmId,
        );
        AppLogger.logEvent('PrayerLocationRefresh', 'schedule_skipped', {
          'trigger': trigger,
          'reason': 'manual_city_override',
          'actual_at': DateTime.now().toIso8601String(),
          'cancelled_previous_alarm': cancelled,
          'outcome': 'skipped',
        });
        return;
      }

      // No background-location grant -> no background GPS alarm at
      // all (see _refreshLocationInBackground). Re-armed automatically
      // by the next scheduleNotifications after the user grants
      // "always"; until then saved coordinates + foreground refresh
      // carry the schedule.
      try {
        final permission = await Geolocator.checkPermission();
        if (permission != LocationPermission.always) {
          final cancelled = await AndroidAlarmManager.cancel(
            _prayerLocationRefreshAlarmId,
          );
          AppLogger.logEvent('PrayerLocationRefresh', 'schedule_skipped', {
            'trigger': trigger,
            'reason': 'background_location_not_granted_use_saved',
            'permission': permission.name,
            'cancelled_previous_alarm': cancelled,
            'outcome': 'skipped',
          });
          return;
        }
      } catch (_) {
        // Permission check unavailable (non-Android isolate): fall
        // through to the existing platform guard below.
      }

      final now = DateTime.now();
      final todayTimes = getPrayerTimes();
      if (todayTimes == null) {
        AppLogger.logEvent('PrayerLocationRefresh', 'schedule_skipped', {
          'trigger': trigger,
          'reason': 'prayer_times_unavailable',
          'requested_at': requestedAt.toIso8601String(),
          'actual_at': DateTime.now().toIso8601String(),
          'outcome': 'skipped',
        });
        return;
      }

      final today = <MapEntry<Prayer, DateTime>>[
        MapEntry(Prayer.fajr, todayTimes.fajr),
        MapEntry(Prayer.dhuhr, todayTimes.dhuhr),
        MapEntry(Prayer.asr, todayTimes.asr),
        MapEntry(Prayer.maghrib, todayTimes.maghrib),
        MapEntry(Prayer.isha, todayTimes.isha),
      ];
      final tomorrow = NotificationScheduleHelpers.addCivilDays(now, 1);
      final tomorrowTimes = getPrayerTimesForDate(tomorrow);
      final candidates = <MapEntry<Prayer, DateTime>>[
        ...today,
        if (tomorrowTimes != null) ...[
          MapEntry(Prayer.fajr, tomorrowTimes.fajr),
          MapEntry(Prayer.dhuhr, tomorrowTimes.dhuhr),
          MapEntry(Prayer.asr, tomorrowTimes.asr),
          MapEntry(Prayer.maghrib, tomorrowTimes.maghrib),
          MapEntry(Prayer.isha, tomorrowTimes.isha),
        ],
      ];
      final scheduledAt =
          NotificationScheduleHelpers.firstFuturePrayerRefreshAt(
            now: now,
            prayerTimes: candidates.map((entry) => entry.value),
            leadTime: _locationRefreshLeadTime,
          );
      if (scheduledAt == null) {
        AppLogger.logEvent('PrayerLocationRefresh', 'schedule_skipped', {
          'trigger': trigger,
          'reason': 'no_future_refresh_window',
          'requested_at': requestedAt.toIso8601String(),
          'actual_at': DateTime.now().toIso8601String(),
          'outcome': 'skipped',
        });
        return;
      }

      final nextPrayer = candidates.firstWhere(
        (entry) =>
            entry.value.subtract(_locationRefreshLeadTime) == scheduledAt,
      );
      final prayerKey = _locationPrayerKey(nextPrayer.key);
      final expectedAt = nextPrayer.value;
      final prefs = CacheHelper.prefs;
      await prefs.setString(
        'prayer_location_refresh_expected_prayer',
        prayerKey,
      );
      await prefs.setInt(
        'prayer_location_refresh_expected_at_ms',
        expectedAt.millisecondsSinceEpoch,
      );
      final scheduled = await AndroidAlarmManager.oneShotAt(
        scheduledAt,
        _prayerLocationRefreshAlarmId,
        prayerLocationRefreshCallback,
        exact: true,
        wakeup: true,
        rescheduleOnReboot: true,
      );
      AppLogger.logEvent('PrayerLocationRefresh', 'schedule_finished', {
        'trigger': trigger,
        'expected_prayer': prayerKey,
        'expected_prayer_at': expectedAt.toIso8601String(),
        'requested_at': requestedAt.toIso8601String(),
        'requested_run_at': scheduledAt.toIso8601String(),
        'actual_schedule_result_at': DateTime.now().toIso8601String(),
        'delivery': 'best_effort_inexact_alarm',
        'outcome': scheduled ? 'scheduled' : 'failed',
        'reason': scheduled ? null : 'platform_rejected_alarm',
      });
    } catch (error) {
      AppLogger.logEvent('PrayerLocationRefresh', 'schedule_failed', {
        'trigger': trigger,
        'requested_at': requestedAt.toIso8601String(),
        'actual_at': DateTime.now().toIso8601String(),
        'outcome': 'failed',
        'safe_failure_type': error.runtimeType.toString(),
      });
    }
  }

  String _locationPrayerKey(Prayer prayer) => switch (prayer) {
    Prayer.fajr => 'fajr',
    Prayer.dhuhr => 'dhuhr',
    Prayer.asr => 'asr',
    Prayer.maghrib => 'maghrib',
    Prayer.isha => 'isha',
    _ => 'unknown',
  };

  String _locationDistanceBucket(double meters) => meters < 1000
      ? 'under_1km'
      : meters < 10000
      ? '1_10km'
      : 'over_10km';

  static const String _ltr = '\u200E';

  /// Minutes the gold countdown counts UP after a prayer before flipping
  /// to the countdown to the next prayer. Single source of truth for BOTH
  /// the count-up decision and the alarm-999 re-arm in
  /// [updatePersistentElements]: they MUST agree. When the re-arm used a
  /// shorter window (Maghrib: 20 min) than the count-up decision (half the
  /// Maghrib->Isha gap, 41 min on 2026-12-06), the re-arm landed inside
  /// the count-up window — in the past — and AndroidAlarmManager fires a
  /// past exact alarm immediately, so the refresh re-armed the same past
  /// time again: 121 refreshes in 12 min.
  static int countUpWindowMinutesFor(Prayer prayer, PrayerTimes times) {
    switch (prayer) {
      case Prayer.fajr: // Fajr: 60-minute count-up window
      case Prayer.isha: // Isha: 60-minute count-up window
        return 60;
      case Prayer.maghrib:
        return times.isha.difference(times.maghrib).inMinutes ~/ 2;
      default:
        return 45;
    }
  }

  Future<void> updatePersistentElements({bool updateThirtyDays = false}) async {
    final times = getPrayerTimes();
    if (times == null) return;

    final now = DateTime.now();

    Prayer nextPrayer = times.nextPrayer();
    if (nextPrayer == Prayer.sunrise) {
      nextPrayer = Prayer.dhuhr;
    }

    DateTime? nextTime;

    if (nextPrayer != Prayer.none) {
      nextTime = times.timeForPrayer(nextPrayer);
    } else {
      final tomorrow = NotificationScheduleHelpers.addCivilDays(now, 1);
      final tomorrowTimes = getPrayerTimesForDate(tomorrow);
      if (tomorrowTimes != null) {
        nextTime = tomorrowTimes.fajr;
        nextPrayer = Prayer.fajr;
      }
    }

    if (nextTime == null) return;

    Prayer currentPrayer = times.currentPrayer();
    if (currentPrayer == Prayer.sunrise) {
      currentPrayer = Prayer.fajr;
    }

    DateTime? currentTime;
    if (currentPrayer != Prayer.none) {
      currentTime = times.timeForPrayer(currentPrayer);
    } else {
      final yesterday = NotificationScheduleHelpers.addCivilDays(now, -1);
      final yesterdayTimes = getPrayerTimesForDate(yesterday);
      currentTime = yesterdayTimes?.isha;
    }

    int goldTargetEpoch = nextTime.millisecondsSinceEpoch;
    bool goldIsCountUp = false;

    if (currentTime != null) {
      final elapsed = now.difference(currentTime);
      final int countUpWindowMinutes = countUpWindowMinutesFor(
        currentPrayer,
        times,
      );
      if (elapsed.inMinutes >= 0 && elapsed.inMinutes < countUpWindowMinutes) {
        goldTargetEpoch = currentTime.millisecondsSinceEpoch;
        goldIsCountUp = true;
      }
    }

    DateTime countdownTargetTime = nextTime;
    Prayer goldNextPrayer = nextPrayer;
    DateTime? goldNextTime = nextTime;

    int highlightedPrayerIndex;
    if (goldIsCountUp) {
      highlightedPrayerIndex = _prayerToIndex(currentPrayer);
    } else {
      highlightedPrayerIndex = _prayerToIndex(goldNextPrayer);
    }

    String countdownStr;
    String goldNextName;

    if (goldIsCountUp && currentTime != null) {
      final elapsed = now.difference(currentTime);
      final hours = elapsed.inHours;
      final minutes = elapsed.inMinutes.remainder(60);
      final seconds = elapsed.inSeconds.remainder(60);
      countdownStr =
          "$_ltr${AppFormatters.twoDigits(hours)}:${AppFormatters.twoDigits(minutes)}:${AppFormatters.twoDigits(seconds)}$_ltr";

      final cName = (currentPrayer == Prayer.none ? Prayer.isha : currentPrayer)
          .arabicName;
      goldNextName = "مضى على $cName";
    } else {
      final diff = countdownTargetTime.difference(now);
      final hours = diff.inHours;
      final minutes = diff.inMinutes.remainder(60);
      final seconds = diff.inSeconds.remainder(60);
      countdownStr =
          "$_ltr${AppFormatters.twoDigits(hours)}:${AppFormatters.twoDigits(minutes)}:${AppFormatters.twoDigits(seconds)}$_ltr";

      final gn = (goldNextPrayer == Prayer.none ? Prayer.fajr : goldNextPrayer)
          .arabicName;
      goldNextName = "متبقي على $gn";
    }

    HijriCalendar.setLocal('ar');
    final hDate = PrayerService.getHijriWithOffset(hijriOffset);
    String hijriStr =
        "\u200F${hDate.hDay} ${hDate.longMonthName} ${hDate.hYear}\u200F";

    countdownStr = AppFormatters.toArabicDigits(countdownStr);
    hijriStr = AppFormatters.toArabicDigits(hijriStr);

    await cacheHijriDatesForNative(hijriOffset);

    final prefs = CacheHelper.prefs;
    final persistentEnabled =
        prefs.getBool('persistent_notification_enabled') ?? true;

    DateTime nextTriggerTime;
    if (goldIsCountUp && currentTime != null) {
      // Same window as the count-up decision (countUpWindowMinutesFor):
      // the re-arm must land at/after the end of the count-up window,
      // never inside it.
      nextTriggerTime = currentTime.add(
        Duration(minutes: countUpWindowMinutesFor(currentPrayer, times)),
      );
    } else {
      nextTriggerTime = countdownTargetTime;
    }
    // Never arm alarm 999 in the past: a past exact alarm fires at once
    // and the refresh would re-arm the same past time forever.
    if (!nextTriggerTime.isAfter(now)) {
      nextTriggerTime = countdownTargetTime.isAfter(now)
          ? countdownTargetTime
          : now.add(const Duration(minutes: 1));
    }

    await AndroidAlarmManager.oneShotAt(
      nextTriggerTime.add(const Duration(seconds: 1)),
      999,
      backgroundWidgetUpdateCallback,
      exact: true,
      wakeup: true,
      rescheduleOnReboot: true,
    );

    final tomorrowMidnight = DateTime(now.year, now.month, now.day + 1, 0, 1);
    await AndroidAlarmManager.oneShotAt(
      tomorrowMidnight,
      9999,
      backgroundWidgetUpdateCallback,
      exact: true,
      wakeup: true,
      rescheduleOnReboot: true,
    );

    if (persistentEnabled) {
      await PrayerNotificationServiceHelper.updateNotification(
        fajr: toArabicDigits(_ltrWrap(formatTime(times.fajr))),
        dhuhr: toArabicDigits(_ltrWrap(formatTime(times.dhuhr))),
        asr: toArabicDigits(_ltrWrap(formatTime(times.asr))),
        maghrib: toArabicDigits(_ltrWrap(formatTime(times.maghrib))),
        isha: toArabicDigits(_ltrWrap(formatTime(times.isha))),
        nextName: goldNextName,
        countdown: countdownStr,
        hijri: hijriStr,
        prayerIndex: highlightedPrayerIndex,
        nextPrayerEpoch: (goldIsCountUp && currentTime != null)
            ? currentTime.millisecondsSinceEpoch
            : countdownTargetTime.millisecondsSinceEpoch,
        isCountUp: goldIsCountUp,
      );
    } else {
      await PrayerNotificationServiceHelper.stopNotification();
    }

    await HomeWidgetService.updatePrayerWidget(
      fajr: toArabicDigits(_ltrWrap(formatTime(times.fajr))),
      dhuhr: toArabicDigits(_ltrWrap(formatTime(times.dhuhr))),
      asr: toArabicDigits(_ltrWrap(formatTime(times.asr))),
      maghrib: toArabicDigits(_ltrWrap(formatTime(times.maghrib))),
      isha: toArabicDigits(_ltrWrap(formatTime(times.isha))),
      nextName: goldNextName,
      countdown: countdownStr,
      hijri: hijriStr,
      hijriOffset: hijriOffset,
      prayerIndex: highlightedPrayerIndex,
      prayerTime: toArabicDigits(_ltrWrap(formatTime(goldNextTime))),
      nextPrayerEpoch: (goldIsCountUp && currentTime != null)
          ? currentTime.millisecondsSinceEpoch
          : countdownTargetTime.millisecondsSinceEpoch,
      sunriseTime: toArabicDigits(_ltrWrap(formatTime(times.sunrise))),
      locationName:
          _activeCity?.name ??
          (_currentCityName.isNotEmpty ? _currentCityName : "الموقع الحالي"),
      isCountUp: goldIsCountUp,
      persistentEnabled: persistentEnabled,
      fajrEpoch: times.fajr.millisecondsSinceEpoch,
      dhuhrEpoch: times.dhuhr.millisecondsSinceEpoch,
      asrEpoch: times.asr.millisecondsSinceEpoch,
      maghribEpoch: times.maghrib.millisecondsSinceEpoch,
      ishaEpoch: times.isha.millisecondsSinceEpoch,
      sunriseEpoch: times.sunrise.millisecondsSinceEpoch,
    );

    await HomeWidgetService.updateGoldWidgetData(
      targetEpoch: goldTargetEpoch,
      isCountUp: goldIsCountUp,
    );

    await HomeWidget.saveWidgetData<int>(
      'highlighted_prayer_index',
      highlightedPrayerIndex,
    );

    if (updateThirtyDays) {
      Future.delayed(const Duration(milliseconds: 500), () async {
        Map<String, dynamic> thirtyDays = {};
        for (int i = 0; i < 30; i++) {
          DateTime d = NotificationScheduleHelpers.addCivilDays(now, i);
          var t = getPrayerTimesForDate(d);
          if (t != null) {
            String dateKey = DateFormat('yyyy-MM-dd', 'en').format(d);
            thirtyDays[dateKey] = {
              "f": t.fajr.millisecondsSinceEpoch,
              "d": t.dhuhr.millisecondsSinceEpoch,
              "a": t.asr.millisecondsSinceEpoch,
              "m": t.maghrib.millisecondsSinceEpoch,
              "i": t.isha.millisecondsSinceEpoch,
              "s": t.sunrise.millisecondsSinceEpoch,
              "f_str": toArabicDigits(_ltrWrap(formatTime(t.fajr))),
              "d_str": toArabicDigits(_ltrWrap(formatTime(t.dhuhr))),
              "a_str": toArabicDigits(_ltrWrap(formatTime(t.asr))),
              "m_str": toArabicDigits(_ltrWrap(formatTime(t.maghrib))),
              "i_str": toArabicDigits(_ltrWrap(formatTime(t.isha))),
              "s_str": toArabicDigits(_ltrWrap(formatTime(t.sunrise))),
            };
          }
          if (i % 5 == 0) await Future.delayed(Duration.zero);
        }
        await HomeWidgetService.updateThirtyDaysData(jsonEncode(thirtyDays));
      });
    }
  }

  static String toArabicDigits(dynamic input) =>
      AppFormatters.toArabicDigits(input);
  String _ltrWrap(String value) => AppFormatters.wrapLtr(value);

  int _prayerToIndex(Prayer p) {
    switch (p) {
      case Prayer.fajr:
        return 0;
      case Prayer.sunrise:
        return 1;
      case Prayer.dhuhr:
        return 1;
      case Prayer.asr:
        return 2;
      case Prayer.maghrib:
        return 3;
      case Prayer.isha:
        return 4;
      default:
        return -1;
    }
  }

  Future<void> _loadSettings() async {
    final prefs = CacheHelper.prefs;
    await _loadCities(prefs);
    await _loadActiveCity(prefs);
    _hijriOffset = prefs.getInt(keyHijriOffset) ?? 0;
    _localHijriDelta = prefs.getInt(keyLocalHijriDelta) ?? 0;
    _is24Hour = prefs.getBool(keyIs24Hour) ?? false;
    _currentCityName = prefs.getString('last_city_name') ?? "";
    final currentHijriMonth = getHijriWithOffset(
      hijriOffset,
      DateTime.now(),
    ).hMonth;
    final savedOffsetMonth = prefs.getInt(keyHijriOffsetMonth);
    if (savedOffsetMonth != null && savedOffsetMonth != currentHijriMonth) {
      _hijriOffset = 0;
      await prefs.setInt(keyHijriOffset, 0);
      await prefs.setInt(keyHijriOffsetMonth, currentHijriMonth);
    }
    String? methodKey = prefs.getString(keyMethod);
    if (methodKey != null) _method = _getMethodFromKey(methodKey);
    String? madhabKey = prefs.getString(keyMadhab);
    if (madhabKey != null) {
      _madhab = madhabKey == 'hanafi' ? Madhab.hanafi : Madhab.shafi;
    }
    _ramadanIshaDelayMode = prefs.getInt(keyRamadanCycle) ?? 0;
    const prayers = [
      'Fajr',
      'Sunrise',
      'Dhuhr',
      'Jumuah',
      'Asr',
      'Maghrib',
      'Isha',
    ];
    for (String p in prayers) {
      _adjustments[p] = prefs.getInt('$keyAdjustPrefix$p') ?? 0;
    }
  }

  CalculationMethod _getMethodFromKey(String key) => _methodFromKeyStatic(key);

  Future<void> updateLocation() async {
    final startedAt = DateTime.now();
    AppLogger.logEvent('PrayerLocationRefresh', 'manual_update_started', {
      'accuracy': 'medium',
      'timeout_ms': const Duration(seconds: 15).inMilliseconds,
      'coordinates_logged': false,
    });
    final resolution = await _getLocation();
    final fix = resolution?.fix;
    final source = resolution?.source;
    if (resolution == null || fix == null || source == null) {
      final savedAgeMs = _savedLocationAgeMs();
      final hasSavedPrayerTimes = getPrayerTimes() != null;
      await _rebuildNotificationsFromAvailableCoordinates(
        trigger: 'manual_update',
        locationSource: 'saved_coordinates',
        fixAgeMs: savedAgeMs,
        currentFailure: resolution?.currentFailure,
        lastKnownFailure: resolution?.lastKnownFailure,
      );
      AppLogger.logEvent('PrayerLocationRefresh', 'manual_update_complete', {
        'outcome': hasSavedPrayerTimes ? 'fallback' : 'failed',
        'duration_ms': DateTime.now().difference(startedAt).inMilliseconds,
        'reason': hasSavedPrayerTimes
            ? 'current_and_last_known_positions_unavailable_notifications_rebuilt_from_saved_coordinates'
            : 'current_and_last_known_positions_unavailable',
        'source': hasSavedPrayerTimes ? 'saved_coordinates' : null,
        'is_stale': hasSavedPrayerTimes,
        'fix_age_ms': savedAgeMs,
        'current_failure': resolution?.currentFailure,
        'last_known_failure': resolution?.lastKnownFailure,
        'coordinates_logged': false,
      });
      return;
    }

    final scheduleStartedAt = DateTime.now();
    final isCurrentFix = source == PrayerLocationFixSource.currentPosition;
    try {
      if (isCurrentFix) {
        await scheduleNotifications(isUserAction: false);
        AppLogger.logEvent(
          'PrayerLocationRefresh',
          'manual_update_schedule_finished',
          {
            'outcome': 'scheduled',
            'source': source.name,
            'is_stale': false,
            'duration_ms': DateTime.now()
                .difference(scheduleStartedAt)
                .inMilliseconds,
          },
        );
      } else {
        await _rebuildNotificationsFromAvailableCoordinates(
          trigger: 'manual_update',
          locationSource: source.name,
          fixAgeMs: fix.timestamp == null
              ? null
              : DateTime.now().difference(fix.timestamp!).inMilliseconds,
          currentFailure: resolution.currentFailure,
          lastKnownFailure: resolution.lastKnownFailure,
        );
        AppLogger.logEvent(
          'PrayerLocationRefresh',
          'manual_update_schedule_finished',
          {
            'outcome': 'scheduled_from_fallback',
            'reason': 'last_known_position_used_and_notifications_rebuilt',
            'source': source.name,
            'is_stale': true,
            'fix_age_ms': fix.timestamp == null
                ? null
                : DateTime.now().difference(fix.timestamp!).inMilliseconds,
            'duration_ms': DateTime.now()
                .difference(scheduleStartedAt)
                .inMilliseconds,
          },
        );
      }
    } catch (error) {
      AppLogger.logEvent(
        'PrayerLocationRefresh',
        'manual_update_schedule_finished',
        {
          'outcome': 'failed',
          'source': source.name,
          'is_stale': !isCurrentFix,
          'duration_ms': DateTime.now()
              .difference(scheduleStartedAt)
              .inMilliseconds,
          'safe_failure_type': error.runtimeType.toString(),
        },
      );
      rethrow;
    }
    AppLogger.logEvent('PrayerLocationRefresh', 'manual_update_complete', {
      'outcome': isCurrentFix ? 'success' : 'fallback',
      'source': source.name,
      'is_stale': !isCurrentFix,
      'fix_age_ms': fix.timestamp == null
          ? null
          : DateTime.now().difference(fix.timestamp!).inMilliseconds,
      'current_failure': resolution.currentFailure,
      'last_known_failure': resolution.lastKnownFailure,
      'duration_ms': DateTime.now().difference(startedAt).inMilliseconds,
      'coordinates_logged': false,
    });
  }

  Future<PrayerLocationResolution?> _getLocation() async {
    final startedAt = DateTime.now();
    try {
      final resolution = await _resolveLocationFix(trigger: 'manual_update');
      final fix = resolution.fix;
      final source = resolution.source;
      if (fix == null || source == null) {
        AppLogger.logEvent('PrayerLocationRefresh', 'manual_update_finished', {
          'outcome': 'failed',
          'reason': resolution.currentFailure ?? 'current_position_unavailable',
          'duration_ms': DateTime.now().difference(startedAt).inMilliseconds,
          'current_failure': resolution.currentFailure,
          'last_known_failure': resolution.lastKnownFailure,
          'coordinates_logged': false,
        });
        return null;
      }

      final prefs = CacheHelper.prefs;
      final isCurrentFix = source == PrayerLocationFixSource.currentPosition;
      final incomingTimestampMs = fix.timestamp?.millisecondsSinceEpoch;
      if (isCurrentFix) {
        final savedTimestampMs = prefs.getInt('last_gps_update_ms');
        if (incomingTimestampMs == null ||
            (savedTimestampMs != null &&
                incomingTimestampMs <= savedTimestampMs)) {
          AppLogger.logEvent(
            'PrayerLocationRefresh',
            'manual_update_finished',
            {
              'outcome': 'failed',
              'reason': incomingTimestampMs == null
                  ? 'current_fix_timestamp_unavailable'
                  : 'current_fix_not_newer_than_saved',
              'duration_ms': DateTime.now()
                  .difference(startedAt)
                  .inMilliseconds,
              'current_failure': incomingTimestampMs == null
                  ? 'current_fix_timestamp_unavailable'
                  : 'current_fix_not_newer_than_saved',
              'last_known_failure': resolution.lastKnownFailure,
              'coordinates_logged': false,
            },
          );
          return null;
        }

        await prefs.setDouble('last_lat', fix.latitude);
        await prefs.setDouble('last_lng', fix.longitude);
        await prefs.setDouble('latitude', fix.latitude);
        await prefs.setDouble('longitude', fix.longitude);
        await prefs.setInt('last_gps_update_ms', incomingTimestampMs);
        unawaited(
          _updateCityNameFromCoordinates(
            fix.latitude,
            fix.longitude,
            trigger: 'manual_update',
          ),
        );
      }

      _coordinates = Coordinates(fix.latitude, fix.longitude);
      notifyListeners();
      AppLogger.logEvent('PrayerLocationRefresh', 'manual_update_finished', {
        'outcome': isCurrentFix ? 'success' : 'fallback',
        'source': source.name,
        'is_stale': !isCurrentFix,
        'fix_age_ms': fix.timestamp == null
            ? null
            : DateTime.now().difference(fix.timestamp!).inMilliseconds,
        'current_failure': resolution.currentFailure,
        'last_known_failure': resolution.lastKnownFailure,
        'duration_ms': DateTime.now().difference(startedAt).inMilliseconds,
        'coordinates_logged': false,
      });
      return resolution;
    } catch (error) {
      AppLogger.logEvent('PrayerLocationRefresh', 'manual_update_finished', {
        'outcome': 'failed',
        'safe_failure_type': error.runtimeType.toString(),
        'duration_ms': DateTime.now().difference(startedAt).inMilliseconds,
        'current_failure': null,
        'last_known_failure': null,
        'coordinates_logged': false,
      });
      return null;
    }
  }

  PrayerTimes _buildPrayerTimesWithRamadanIsha(
    Coordinates coordinates,
    DateTime date,
    CalculationParameters params,
  ) {
    final base = PrayerTimes(
      coordinates,
      DateComponents(date.year, date.month, date.day),
      params,
    );
    if (_ramadanIshaDelayMode > 0 && isRamadanNightForDate(date)) {
      final desiredIsha = base.maghrib.add(
        Duration(minutes: _ramadanIshaDelayMode),
      );
      params.adjustments.isha += desiredIsha.difference(base.isha).inMinutes;
      return PrayerTimes(
        coordinates,
        DateComponents(date.year, date.month, date.day),
        params,
      );
    }
    return base;
  }

  PrayerTimes? getPrayerTimes() {
    if (_activeCity != null) {
      final coords = Coordinates(_activeCity!.latitude, _activeCity!.longitude);
      final method = _getMethodFromKey(_activeCity!.calculationMethod);
      final params = method.getParameters();
      params.madhab = _activeCity!.madhab == 'hanafi'
          ? Madhab.hanafi
          : Madhab.shafi;
      final now = DateTime.now();
      params.adjustments.fajr = _activeCity!.offsets['Fajr'] ?? 0;
      params.adjustments.sunrise = _activeCity!.offsets['Sunrise'] ?? 0;
      // Friday: Dhuhr IS Jumuah — its تعديل الوقت is adjust_Jumuah
      // (the city Jumuah offset), not the Dhuhr adjustment.
      params.adjustments.dhuhr = now.weekday == DateTime.friday
          ? _activeCity!.offsets['Jumuah'] ?? 0
          : _activeCity!.offsets['Dhuhr'] ?? 0;
      params.adjustments.asr = _activeCity!.offsets['Asr'] ?? 0;
      params.adjustments.maghrib = _activeCity!.offsets['Maghrib'] ?? 0;
      params.adjustments.isha = _activeCity!.offsets['Isha'] ?? 0;
      return _buildPrayerTimesWithRamadanIsha(coords, now, params);
    }
    if (_coordinates == null) return null;
    final params = _method.getParameters();
    params.madhab = _madhab;
    final now = DateTime.now();
    params.adjustments.fajr = _adjustments['Fajr'] ?? 0;
    params.adjustments.sunrise = _adjustments['Sunrise'] ?? 0;
    params.adjustments.dhuhr = now.weekday == DateTime.friday
        ? _adjustments['Jumuah'] ?? 0
        : _adjustments['Dhuhr'] ?? 0;
    params.adjustments.asr = _adjustments['Asr'] ?? 0;
    params.adjustments.maghrib = _adjustments['Maghrib'] ?? 0;
    params.adjustments.isha = _adjustments['Isha'] ?? 0;
    return _buildPrayerTimesWithRamadanIsha(_coordinates!, now, params);
  }

  PrayerTimes? getPrayerTimesForDate(DateTime date) {
    if (_activeCity != null) {
      final coords = Coordinates(_activeCity!.latitude, _activeCity!.longitude);
      final method = _getMethodFromKey(_activeCity!.calculationMethod);
      final params = method.getParameters();
      params.madhab = _activeCity!.madhab == 'hanafi'
          ? Madhab.hanafi
          : Madhab.shafi;
      params.adjustments.fajr = _activeCity!.offsets['Fajr'] ?? 0;
      params.adjustments.sunrise = _activeCity!.offsets['Sunrise'] ?? 0;
      params.adjustments.dhuhr = date.weekday == DateTime.friday
          ? _activeCity!.offsets['Jumuah'] ?? 0
          : _activeCity!.offsets['Dhuhr'] ?? 0;
      params.adjustments.asr = _activeCity!.offsets['Asr'] ?? 0;
      params.adjustments.maghrib = _activeCity!.offsets['Maghrib'] ?? 0;
      params.adjustments.isha = _activeCity!.offsets['Isha'] ?? 0;
      return _buildPrayerTimesWithRamadanIsha(coords, date, params);
    }
    if (_coordinates == null) return null;
    final params = _method.getParameters();
    params.madhab = _madhab;
    params.adjustments.fajr = _adjustments['Fajr'] ?? 0;
    params.adjustments.sunrise = _adjustments['Sunrise'] ?? 0;
    params.adjustments.dhuhr = date.weekday == DateTime.friday
        ? _adjustments['Jumuah'] ?? 0
        : _adjustments['Dhuhr'] ?? 0;
    params.adjustments.asr = _adjustments['Asr'] ?? 0;
    params.adjustments.maghrib = _adjustments['Maghrib'] ?? 0;
    params.adjustments.isha = _adjustments['Isha'] ?? 0;
    return _buildPrayerTimesWithRamadanIsha(_coordinates!, date, params);
  }

  static Future<PrayerTimes?> getPrayerTimesForDateStatic(DateTime date) async {
    final prefs = CacheHelper.prefs;
    CityProfile? activeCity;
    final activeCityId = prefs.getString(keyActiveCityId);
    final jsonStr = prefs.getString(keySavedCities);
    if (activeCityId != null && jsonStr != null) {
      try {
        final cities = (jsonDecode(jsonStr) as List)
            .map((e) => CityProfile.fromJson(e as Map<String, dynamic>))
            .toList();
        activeCity = cities.firstWhere((c) => c.id == activeCityId);
      } catch (_) {}
    }

    final coords = activeCity == null
        ? Coordinates(
            prefs.getDouble('last_lat') ??
                prefs.getDouble('latitude') ??
                30.0444,
            prefs.getDouble('last_lng') ??
                prefs.getDouble('longitude') ??
                31.2357,
          )
        : Coordinates(activeCity.latitude, activeCity.longitude);
    final methodKey =
        activeCity?.calculationMethod ?? prefs.getString(keyMethod) ?? 'egypt';
    final params = _methodFromKeyStatic(methodKey).getParameters();
    final madhabKey =
        activeCity?.madhab ?? prefs.getString(keyMadhab) ?? 'shafi';
    params.madhab = madhabKey.trim().toLowerCase() == 'hanafi'
        ? Madhab.hanafi
        : Madhab.shafi;
    final offsets =
        activeCity?.offsets ??
        {
          for (final prayer in [
            'Fajr',
            'Sunrise',
            'Dhuhr',
            'Jumuah',
            'Asr',
            'Maghrib',
            'Isha',
          ])
            prayer: prefs.getInt('$keyAdjustPrefix$prayer') ?? 0,
        };
    params.adjustments.fajr = offsets['Fajr'] ?? 0;
    params.adjustments.sunrise = offsets['Sunrise'] ?? 0;
    params.adjustments.dhuhr = date.weekday == DateTime.friday
        ? offsets['Jumuah'] ?? 0
        : offsets['Dhuhr'] ?? 0;
    params.adjustments.asr = offsets['Asr'] ?? 0;
    params.adjustments.maghrib = offsets['Maghrib'] ?? 0;
    params.adjustments.isha = offsets['Isha'] ?? 0;
    final base = PrayerTimes(
      coords,
      DateComponents(date.year, date.month, date.day),
      params,
    );
    final ramadanDelay = prefs.getInt(keyRamadanCycle) ?? 0;
    if (ramadanDelay > 0 && isRamadanNightForDate(date)) {
      params.adjustments.isha += base.maghrib
          .add(Duration(minutes: ramadanDelay))
          .difference(base.isha)
          .inMinutes;
      return PrayerTimes(
        coords,
        DateComponents(date.year, date.month, date.day),
        params,
      );
    }
    return base;
  }

  static CalculationMethod _methodFromKeyStatic(String key) {
    switch (key.trim().toLowerCase()) {
      case 'makkah':
      case 'umm_al_qura':
      case 'ummal_qura':
      case 'ummalqura':
        return CalculationMethod.umm_al_qura;
      case 'karachi':
        return CalculationMethod.karachi;
      case 'dubai':
        return CalculationMethod.dubai;
      case 'kuwait':
        return CalculationMethod.kuwait;
      case 'qatar':
        return CalculationMethod.qatar;
      case 'moonsighting':
      case 'moon_sighting_committee':
        return CalculationMethod.moon_sighting_committee;
      case 'singapore':
        return CalculationMethod.singapore;
      case 'turkey':
        return CalculationMethod.turkey;
      case 'tehran':
        return CalculationMethod.tehran;
      case 'isna':
      case 'north_america':
        return CalculationMethod.north_america;
      case 'mwl':
      case 'muslim_world_league':
        return CalculationMethod.muslim_world_league;
      case 'egypt':
      case 'egyptian':
      default:
        return CalculationMethod.egyptian;
    }
  }

  Prayer? getNextPrayer() {
    final times = getPrayerTimes();
    return times?.nextPrayer();
  }

  Future<void> saveMethod(String methodKey) async {
    final prefs = CacheHelper.prefs;
    await prefs.setString(keyMethod, methodKey);
    _method = _getMethodFromKey(methodKey);
    await _applyTimingEdit('calculation_method');
  }

  Future<void> saveMadhab(String madhabKey) async {
    final prefs = CacheHelper.prefs;
    await prefs.setString(keyMadhab, madhabKey);
    _madhab = madhabKey == 'hanafi' ? Madhab.hanafi : Madhab.shafi;
    await _applyTimingEdit('madhab');
  }

  Timer? _debounceTimer;

  /// Timing edits from stepper/toggle controls. Inside a page
  /// session this only marks dirty (the exit save rebuilds once);
  /// outside, taps debounce for 800ms and then one forced rebuild
  /// applies the new timing from the next occurrence.
  Future<void> scheduleNotificationsDebounced({
    bool isUserAction = true,
    String reason = 'notification_timing_edit',
  }) async {
    if (markTimingEditDirty(reason)) return;
    if (_debounceTimer?.isActive ?? false) _debounceTimer!.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 800), () {
      unawaited(
        saveTimingEditsNow(reasons: {reason}).catchError((Object error) {
          AppLogger.logEvent('TimingSave', 'debounced_timing_save_failed', {
            'reason': reason,
            'safe_failure_type': error.runtimeType.toString(),
          });
        }),
      );
    });
  }

  /// Per-prayer time offset (تعديل وقت الصلاة). While the alarms
  /// page session is open this is memory-only: no prefs write, no
  /// listener storm, no rebuild behind the taps. The page-exit
  /// save persists and rebuilds once in the background.
  Future<void> saveAdjustment(String prayer, int minutes) async {
    if (_activeCity != null) {
      _activeCity!.offsets[prayer] = minutes;
      _cityOffsetsDirty = true;
    } else {
      _adjustments[prayer] = minutes;
    }
    if (markTimingEditDirty('prayer_time_offset')) return;
    notifyListeners();
    await scheduleNotificationsDebounced(
      isUserAction: true,
      reason: 'prayer_time_offset',
    );
  }

  Future<void> saveRamadanIshaDelay(int mode) async {
    final prefs = CacheHelper.prefs;
    await prefs.setInt(keyRamadanCycle, mode);
    _ramadanIshaDelayMode = mode;
    await _applyTimingEdit('ramadan_isha_delay');
  }

  Map<String, int> get adjustments =>
      _activeCity != null ? _activeCity!.offsets : _adjustments;
  CalculationMethod get method => _activeCity != null
      ? _getMethodFromKey(_activeCity!.calculationMethod)
      : _method;
  Madhab get madhab => _activeCity != null
      ? (_activeCity!.madhab == 'hanafi' ? Madhab.hanafi : Madhab.shafi)
      : _madhab;
  int get ramadanIshaDelayMode => _ramadanIshaDelayMode;
  List<CityProfile> get savedCities => _savedCities;
  CityProfile? get activeCity => _activeCity;
  String get cityName =>
      _activeCity?.name ??
      (_currentCityName.isNotEmpty ? _currentCityName : "الموقع الحالي");

  Future<void> addCity(CityProfile city) async {
    _savedCities.add(city);
    await _saveCities();
    if (_savedCities.length == 1) await setActiveCity(city.id);
  }

  Future<void> updateCity(CityProfile city) async {
    int index = _savedCities.indexWhere((c) => c.id == city.id);
    if (index != -1) {
      _savedCities[index] = city;
      await _saveCities();
      if (_activeCity?.id == city.id) {
        _activeCity = city;
        await _applyTimingEdit('city_offsets');
      }
    }
  }

  Future<void> removeCity(String id) async {
    _savedCities.removeWhere((c) => c.id == id);
    await _saveCities();
    if (_activeCity?.id == id) {
      _activeCity = null;
      final prefs = CacheHelper.prefs;
      await prefs.remove(keyActiveCityId);
      await _applyTimingEdit('active_city_removed');
    }
  }

  Future<void> setActiveCity(String? id) async {
    final prefs = CacheHelper.prefs;
    if (id == null) {
      _activeCity = null;
      await prefs.remove(keyActiveCityId);
    } else {
      try {
        _activeCity = _savedCities.firstWhere((c) => c.id == id);
        await prefs.setString(keyActiveCityId, id);
      } catch (_) {
        _activeCity = null;
      }
    }
    await _applyTimingEdit('active_city');
  }

  Future<void> _loadCities(SharedPreferences prefs) async {
    String? jsonStr = prefs.getString(keySavedCities);
    if (jsonStr != null) {
      try {
        List<dynamic> list = jsonDecode(jsonStr);
        _savedCities = list.map((e) => CityProfile.fromJson(e)).toList();
      } catch (_) {}
    }
  }

  Future<void> _saveCities() async {
    final prefs = CacheHelper.prefs;
    await prefs.setString(
      keySavedCities,
      jsonEncode(_savedCities.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> _loadActiveCity(SharedPreferences prefs) async {
    String? id = prefs.getString(keyActiveCityId);
    if (id != null) {
      try {
        _activeCity = _savedCities.firstWhere((c) => c.id == id);
      } catch (_) {
        await prefs.remove(keyActiveCityId);
      }
    }
  }

  Future<List<ExtendedPrayer>> getExtendedPrayers({DateTime? date}) async {
    final targetDate = date ?? DateTime.now();
    final times = getPrayerTimesForDate(targetDate);
    final nextDayTimes = getPrayerTimesForDate(
      NotificationScheduleHelpers.addCivilDays(targetDate, 1),
    );
    if (times == null || nextDayTimes == null) return [];

    DateTime fajr = times.fajr;
    DateTime sunrise = times.sunrise;
    DateTime dhuhr = times.dhuhr;
    DateTime asr = times.asr;
    DateTime maghrib = times.maghrib;
    DateTime isha = times.isha;
    DateTime duha = sunrise.add(const Duration(minutes: 15));
    DateTime nextFajr = nextDayTimes.fajr;
    Duration nightDuration = nextFajr.difference(maghrib);
    DateTime midnight = maghrib.add(
      Duration(seconds: (nightDuration.inSeconds / 2).round()),
    );
    DateTime firstThird = maghrib.add(
      Duration(seconds: (nightDuration.inSeconds / 3).round()),
    );
    DateTime lastThird = nextFajr.subtract(
      Duration(seconds: (nightDuration.inSeconds / 3).round()),
    );

    return [
      ExtendedPrayer(
        id: 'fajr',
        name: 'الفجر',
        time: fajr,
        prayer: Prayer.fajr,
      ),
      ExtendedPrayer(
        id: 'sunrise',
        name: 'الشروق',
        time: sunrise,
        prayer: Prayer.sunrise,
      ),
      ExtendedPrayer(id: 'duha', name: 'الضحى', time: duha, prayer: null),
      ExtendedPrayer(
        id: 'dhuhr',
        name: 'الظهر',
        time: dhuhr,
        prayer: Prayer.dhuhr,
      ),
      ExtendedPrayer(id: 'asr', name: 'العصر', time: asr, prayer: Prayer.asr),
      ExtendedPrayer(
        id: 'maghrib',
        name: 'المغرب',
        time: maghrib,
        prayer: Prayer.maghrib,
      ),
      ExtendedPrayer(
        id: 'isha',
        name: 'العشاء',
        time: isha,
        prayer: Prayer.isha,
      ),
      ExtendedPrayer(
        id: 'first_third',
        name: 'ثلث الليل الأول',
        time: firstThird,
        prayer: null,
      ),
      ExtendedPrayer(
        id: 'midnight',
        name: 'منتصف الليل',
        time: midnight,
        prayer: null,
      ),
      ExtendedPrayer(
        id: 'last_third',
        name: 'ثلث الليل الأخير',
        time: lastThird,
        prayer: null,
      ),
    ];
  }

  /// The Islamic night starts at Maghrib of the preceding civil fasting date.
  /// Fajr/iftar still use the civil fasting date itself.
  static bool isRamadanNightForDate(DateTime date) {
    final next = getNotificationHijriForDate(
      NotificationScheduleHelpers.addCivilDays(date, 1),
    );
    if (next != null) return next.hMonth == 9;
    // A lunar month cannot finish before 29. This infers only the night,
    // never an unconfirmed 29/30-day month boundary or a new fasting date.
    final current = getNotificationHijriForDate(date);
    return current != null && current.hMonth == 9 && current.hDay < 29;
  }

  /// Set when a [getNotificationHijriForDate] lookup did not use the Survey
  /// Authority row for the civil date — Dar Al-Ifta was primary for the
  /// day, the month was bridged from a Dar observation, or the conversion
  /// library was the last resort — so the UI/log can show which source the
  /// notification date came from. 'dar_al_ifta' is authoritative (a real
  /// observation); 'dar_bridge' and 'hijri_library' are approximate. Stays
  /// set until a Survey row is used again for the same civil date; the
  /// AppLogger event is the durable per-date record.
  static bool notificationHijriFallbackActive = false;

  /// Where the non-Survey value came from: 'dar_al_ifta' (Dar Al-Ifta's
  /// cached value for the requested civil day — primary), 'dar_bridge'
  /// (days continued from the latest Dar observation past the end of the
  /// loaded table), or 'hijri_library' (conversion library with the active
  /// day adjustment). Null when no fallback is active.
  static String? notificationHijriFallbackSource;

  /// The civil date that last fell back, or null when no fallback is active.
  static DateTime? notificationHijriFallbackDate;

  static final Set<String> _fallbackLoggedKeys = {};

  @visibleForTesting
  static void resetNotificationHijriFallbackForTesting() {
    notificationHijriFallbackActive = false;
    notificationHijriFallbackSource = null;
    notificationHijriFallbackDate = null;
    _fallbackLoggedKeys.clear();
  }

  /// Strict source used by notification/Ramadan decisions.
  /// Precedence for Egypt (Dar Al-Ifta is PRIMARY when online, the Survey
  /// Authority table is the backup):
  /// 1. An active user confirmation — the user's own explicit choice.
  /// 2. A fresh Dar Al-Ifta value for the exact civil day (fetched that day
  ///    by the sync engine): it overrides the Survey row, so a Survey table
  ///    that is wrong at month start cannot shift notifications.
  /// 3. The Survey Authority row for the day.
  /// 4. Past the end of the loaded table only: the days of the current
  ///    month are continued from the latest verified Dar observation (the
  ///    bridge until the new Survey table is published). A lunar month is
  ///    never assumed to have 30 days: when the count reaches day 29 the
  ///    next day stays unknown (null), so the night-boundary inference in
  ///    [isRamadanNightForDate] keeps working. With no Dar observation at
  ///    all, the Hijri conversion library is the last resort.
  /// A missing row *inside* the table's coverage stays null: the
  /// night-boundary inference depends on it, and the codebase never guesses
  /// a 29/30-day month boundary (see choiceForAdjustment). Display/result
  /// paths stay strict: see [getEgyptianResultHijriForDate], which still
  /// returns null here.
  static HijriCalendar? getNotificationHijriForDate(DateTime date) {
    HijriCalendar.setLocal('ar');
    if (isEgyptianSystem) {
      final calendar = EgyptianHijriCalendar.instance;
      // 1. The user's own explicit confirmation outranks both sources.
      final confirmed = calendar.userConfirmation?.lookup(date);
      if (confirmed != null) {
        _clearNotificationHijriFallbackFor(date);
        return _hijriCalendarFromEgyptianDate(confirmed, date);
      }
      // 2. Dar Al-Ifta is primary for the exact civil day it was fetched
      // for: a real observation, not a table row or a conversion.
      final dar = _cachedDarAlIftaForDate(date);
      if (dar != null) {
        final hijri = _hijriCalendarFromEgyptianDate(dar, date);
        _recordNotificationHijriSource(date, 'dar_al_ifta', hijri);
        return hijri;
      }
      // 3. The Survey Authority table is the backup.
      final surveyRow =
          calendar.surveyDates[EgyptianHijriCalendar.civilKey(date)];
      if (surveyRow != null) {
        _clearNotificationHijriFallbackFor(date);
        return _hijriCalendarFromEgyptianDate(surveyRow, date);
      }
      // 4. No Survey row. Inside the table's coverage that means
      // "unknown — don't fabricate". Past the table's end the official
      // data is exhausted, so bridge the month from the latest Dar
      // observation; with no Dar observation at all, the conversion
      // library is the offline last resort.
      if (!_isBeyondSurveyTableEnd(date)) return null;
      final bridged = _bridgeFromDarAnchor(date);
      if (bridged != null) {
        final hijri = _hijriCalendarFromEgyptianDate(bridged, date);
        _recordNotificationHijriSource(date, 'dar_bridge', hijri);
        return hijri;
      }
      if (_cachedDarAnchor() != null) {
        // A Dar observation exists but the month boundary past it is
        // unknown (the count reached day 29): stay strict null instead of
        // guessing day 30 or a new month through the conversion library.
        return null;
      }
      final fallback = _notificationHijriFallback(date);
      if (fallback == null) return null;
      _recordNotificationHijriSource(date, fallback.$2, fallback.$1);
      return fallback.$1;
    }
    return getHijriWithOffset(
      RemoteConfigService.globalHijriOffset +
          (CacheHelper.prefs.getInt(keyHijriOffset) ?? 0) +
          (CacheHelper.prefs.getInt(keyLocalHijriDelta) ?? 0),
      date,
    );
  }

  /// Records that the notification date for [date] did not come from the
  /// Survey row, and logs the `notification_hijri_fallback` event once per
  /// civil date (the durable per-date record of which source was used).
  static void _recordNotificationHijriSource(
    DateTime date,
    String source,
    HijriCalendar value,
  ) {
    notificationHijriFallbackActive = true;
    notificationHijriFallbackSource = source;
    notificationHijriFallbackDate = date;
    final civilKey = EgyptianHijriCalendar.civilKey(date);
    // Remember every logged date+source, not only the last one:
    // scheduling interleaves civil dates, so a single last-key
    // re-logged each date hundreds of times (508 lines, 2026-12-29).
    if (_fallbackLoggedKeys.add('$civilKey|$source')) {
      if (_fallbackLoggedKeys.length > 64) {
        _fallbackLoggedKeys.remove(_fallbackLoggedKeys.first);
      }
      AppLogger.logEvent('PrayerService', 'notification_hijri_fallback', {
        'civilDate': civilKey,
        'source': source,
        'hijriDate': '${value.hDay}/${value.hMonth}/${value.hYear}',
      });
    }
  }

  /// Clears the non-Survey flag once a Survey row is used again for the
  /// same civil date (e.g. after the annual Survey fetch lands).
  static void _clearNotificationHijriFallbackFor(DateTime date) {
    if (notificationHijriFallbackDate != null &&
        EgyptianHijriCalendar.civilKey(date) ==
            EgyptianHijriCalendar.civilKey(notificationHijriFallbackDate!)) {
      notificationHijriFallbackActive = false;
      notificationHijriFallbackSource = null;
      notificationHijriFallbackDate = null;
    }
  }

  /// True when [date] is past every row in the loaded survey table and the
  /// table reaches at least the end of the bundled asset — i.e. the official
  /// table is genuinely exhausted, not merely missing a row. A snapshot that
  /// never loaded a bundle (or ends before the bundle does) never qualifies.
  static bool _isBeyondSurveyTableEnd(DateTime date) {
    final calendar = EgyptianHijriCalendar.instance;
    final bundleLast = calendar.bundleLastDate;
    final surveyLast = calendar.surveyLastDate;
    if (bundleLast == null || surveyLast == null) return false;
    if (surveyLast.isBefore(bundleLast)) return false;
    return EgyptianHijriCalendar.civilKey(date)
            .compareTo(EgyptianHijriCalendar.civilKey(surveyLast)) >
        0;
  }

  /// Approximate Hijri date for a civil day with no official Egyptian row.
  /// Prefers Dar Al-Ifta's cached value for that exact civil day (it is a
  /// real observation, not a conversion); otherwise converts with the active
  /// day adjustment. Returns null only if even the conversion fails.
  static (HijriCalendar, String)? _notificationHijriFallback(DateTime date) {
    final dar = _cachedDarAlIftaForDate(date);
    if (dar != null) {
      return (_hijriCalendarFromEgyptianDate(dar, date), 'dar_al_ifta');
    }
    try {
      final adjusted = NotificationScheduleHelpers.addCivilDays(
        date,
        effectiveHijriDayAdjustment,
      );
      return (HijriCalendar.fromDate(adjusted), 'hijri_library');
    } catch (_) {
      return null;
    }
  }

  /// The latest verified Dar Al-Ifta observation, whatever civil day it was
  /// fetched for: (civil date, Hijri value). The sync engine stores a single
  /// observation — the day it was fetched — so this is the anchor the 2027
  /// bridge counts forward from. Same provenance checks as the sync engine:
  /// only from a dar-alifta.org URL, only with a valid verification
  /// timestamp. Null when Dar has never been fetched successfully.
  static (DateTime, EgyptianHijriDate)? _cachedDarAnchor() {
    try {
      final raw = CacheHelper.prefs.getString(egyptianHijriStateKey);
      if (raw == null) return null;
      final state = jsonDecode(raw);
      if (state is! Map) return null;
      final dayKey = state['darSuccessDay'];
      if (dayKey is! String) return null;
      final day = EgyptianHijriCalendar.parseCivilKey(dayKey);
      final uri = Uri.parse(state['lastDarSourceUrl'] as String);
      if (!['http', 'https'].contains(uri.scheme) ||
          !(uri.host == 'dar-alifta.org' ||
              uri.host.endsWith('.dar-alifta.org')) ||
          DateTime.tryParse(state['lastDarVerifiedAt'] as String) == null) {
        return null;
      }
      final value = EgyptianHijriCalendar.parseDates({
        dayKey: state['lastDarValue'],
      })[dayKey];
      if (value == null) return null;
      return (day, value);
    } catch (_) {
      return null;
    }
  }

  /// Reads the last verified Dar Al-Ifta observation out of the sync state
  /// (same provenance checks as the sync engine). The Dar value covers one
  /// civil day only, so it is returned only for the exact day it was
  /// fetched for; any other date falls through to the Survey row (or the
  /// bridge, past the table's end).
  static EgyptianHijriDate? _cachedDarAlIftaForDate(DateTime date) {
    final anchor = _cachedDarAnchor();
    if (anchor == null) return null;
    if (EgyptianHijriCalendar.civilKey(anchor.$1) !=
        EgyptianHijriCalendar.civilKey(date)) {
      return null;
    }
    return anchor.$2;
  }

  /// Continues the days of the current Hijri month from the latest verified
  /// Dar Al-Ifta observation, bridging the gap until the new Survey table
  /// is published (e.g. January 2027 with only the 2026 bundle). Counts
  /// forward one civil day at a time from the anchor; a lunar month is
  /// never assumed to have 30 days — when the count reaches day 29 the
  /// next day is unknown (day 30 or new-month day 1) and this returns null,
  /// so the night-boundary inference in [isRamadanNightForDate] keeps
  /// working. A day-30 anchor is certain (the month has 30 days), so the
  /// next day is new-month day 1. Returns null when there is no Dar
  /// observation at all, or when [date] is before the anchor.
  static EgyptianHijriDate? _bridgeFromDarAnchor(DateTime date) {
    final anchor = _cachedDarAnchor();
    if (anchor == null) return null;
    final anchorCivil = DateTime(
      anchor.$1.year,
      anchor.$1.month,
      anchor.$1.day,
    );
    final target = DateTime(date.year, date.month, date.day);
    final offset = target.difference(anchorCivil).inDays;
    if (offset < 0) return null;
    var day = anchor.$2.hDay;
    var month = anchor.$2.hMonth;
    var year = anchor.$2.hYear;
    for (var i = 0; i < offset; i++) {
      if (day == 29) return null;
      if (day == 30) {
        day = 1;
        month += 1;
        if (month > 12) {
          month = 1;
          year += 1;
        }
      } else {
        day += 1;
      }
    }
    return EgyptianHijriDate(hDay: day, hMonth: month, hYear: year);
  }

  static HijriCalendar getHijriWithOffset(int remoteOffset, [DateTime? date]) {
    HijriCalendar.setLocal('ar');
    final baseDate = date ?? DateTime.now();
    final isEgyptian = isEgyptianSystem;
    final egyptianDate = isEgyptian
        ? EgyptianHijriCalendar.instance.lookup(baseDate)
        : null;

    // تأكيد المستخدم النشط يتقدم على صف الهيئة؛ والجدول هو المرجع المعتاد.
    final localOffset = isEgyptian
        ? CacheHelper.prefs.getInt('local_hijri_offset')
        : null;
    final manualAdjustment = isEgyptian
        ? 0
        : (CacheHelper.prefs.getInt('manual_day_adjustment') ?? 0);

    // عند غياب أي تاريخ مصري موثوق نرجع إلى الإزاحة المحلية أو البعيدة.
    // أم القرى تستخدم التحويل الفلكي مع التعديل اليدوي.
    final offsetDays = (localOffset != null)
        ? localOffset
        : (isEgyptian ? remoteOffset : remoteOffset + manualAdjustment);

    final effectiveDate = egyptianDate == null
        ? NotificationScheduleHelpers.addCivilDays(baseDate, offsetDays)
        : baseDate;

    final h = egyptianDate == null
        ? HijriCalendar.fromDate(effectiveDate)
        : _hijriCalendarFromEgyptianDate(egyptianDate, baseDate);
    final hijriStr = "\u200F${h.hDay} ${h.longMonthName} ${h.hYear}\u200F";
    final gDateStr =
        "${baseDate.year}-${baseDate.month.toString().padLeft(2, '0')}-${baseDate.day.toString().padLeft(2, '0')}";
    CacheHelper.prefs.setString('shared_hijri_date', hijriStr);
    CacheHelper.prefs.setString('shared_hijri_date_$gDateStr', hijriStr);
    // No per-call log here: the home countdown calls this every second
    // and the spam rotated native silence/fired lines out of the
    // unified log (2026-12-20 report). Hijri sync decisions are logged
    // by EgyptianHijriSync instead.
    return h;
  }

  /// Uses an active user confirmation first, then the published Egyptian row;
  /// offset conversion remains the fallback when neither has a date.
  static HijriCalendar getDisplayHijriForDate(
    int remoteOffset, [
    DateTime? date,
  ]) {
    return getHijriWithOffset(remoteOffset, date);
  }

  /// The Egyptian calendar on the result card is not a conversion fallback:
  /// show the active user confirmation or the published ESA row only.
  static HijriCalendar? getEgyptianResultHijriForDate(DateTime date) {
    final official = EgyptianHijriCalendar.instance.lookup(date);
    if (official == null) return null;
    return _hijriCalendarFromEgyptianDate(official, date);
  }

  static HijriCalendar _hijriCalendarFromEgyptianDate(
    EgyptianHijriDate date,
    DateTime civilDate,
  ) {
    final hijri = HijriCalendar.fromDate(civilDate);
    hijri.hDate(date.hYear, date.hMonth, date.hDay);
    return hijri;
  }

  int get hijriOffset =>
      RemoteConfigService.globalHijriOffset + _hijriOffset + _localHijriDelta;
  int get manualHijriOffset => _hijriOffset;
  int get localHijriDelta => _localHijriDelta;
  bool get is24Hour => _is24Hour;

  void refreshUI() => notifyListeners();

  Future<void> setHijriOffset(int offset) async {
    _hijriOffset = offset;
    final prefs = CacheHelper.prefs;
    await prefs.setInt(keyHijriOffset, offset);
    final hDate = getHijriWithOffset(offset);
    await prefs.setInt(keyHijriOffsetMonth, hDate.hMonth);
    await prefs.setString(
      'shared_hijri_date',
      "\u200F${hDate.hDay} ${hDate.longMonthName} ${hDate.hYear}\u200F",
    );
    notifyListeners();
    try {
      await _applyTimingEdit('hijri_offset');
    } catch (_) {}
  }

  Future<void> setLocalHijriDelta(int delta) async {
    _localHijriDelta = delta;
    final prefs = CacheHelper.prefs;
    await prefs.setInt(keyLocalHijriDelta, delta);
    notifyListeners();
    try {
      await _applyTimingEdit('hijri_local_delta');
    } catch (_) {}
  }

  static const String keyHijriSystem = 'hijri_system';
  static const String systemUmmAlQura = 'umm_alqura';
  static const String systemEgyptian = 'egyptian';

  static String get hijriSystem =>
      CacheHelper.prefs.getString(keyHijriSystem) ?? systemUmmAlQura;

  static bool get isEgyptianSystem => hijriSystem == systemEgyptian;

  /// Fallback day adjustment when no confirmed or published Egyptian row exists.
  static int get effectiveHijriDayAdjustment {
    final prefs = CacheHelper.prefs;
    final generalOffset =
        RemoteConfigService.globalHijriOffset +
        (prefs.getInt(keyHijriOffset) ?? 0) +
        (prefs.getInt(keyLocalHijriDelta) ?? 0);
    if (isEgyptianSystem) {
      return prefs.getInt('local_hijri_offset') ?? generalOffset;
    }
    return generalOffset + (prefs.getInt('manual_day_adjustment') ?? 0);
  }

  static DateTime hijriToGregorianDate(int year, int month, int day) {
    if (isEgyptianSystem) {
      final calendar = EgyptianHijriCalendar.instance;
      final confirmation = calendar.userConfirmation;
      if (confirmation != null) {
        for (var offset = 0; offset <= 29; offset++) {
          final civilDate = DateTime(
            confirmation.anchorDate.year,
            confirmation.anchorDate.month,
            confirmation.anchorDate.day + offset,
          );
          final confirmed = confirmation.lookup(civilDate);
          if (confirmed == null) break;
          if (confirmed.hYear == year &&
              confirmed.hMonth == month &&
              confirmed.hDay == day) {
            return DateTime(civilDate.year, civilDate.month, civilDate.day);
          }
        }
      }
      for (final entry in calendar.surveyDates.entries) {
        final civilDate = EgyptianHijriCalendar.parseCivilKey(entry.key);
        final hijri = calendar.lookup(civilDate);
        if (hijri != null &&
            hijri.hYear == year &&
            hijri.hMonth == month &&
            hijri.hDay == day) {
          return civilDate;
        }
      }
    }
    final calculated = HijriCalendar().hijriToGregorian(year, month, day);
    return NotificationScheduleHelpers.addCivilDays(
      calculated,
      -effectiveHijriDayAdjustment,
    );
  }

  Future<void> setHijriSystem(String system) async {
    final prefs = CacheHelper.prefs;
    await prefs.setString(keyHijriSystem, system);
    if (system == systemEgyptian) {
      try {
        await HijriSourceService.syncOffsetIfNeeded(
          rescheduleNotifications: false,
        );
      } catch (_) {}
    }
    notifyListeners();
    try {
      await _applyTimingEdit('hijri_system');
    } catch (_) {}
  }

  HijriCalendar getAdjustedHijri() => getHijriWithOffset(hijriOffset);

  String getAdjustedHijriString() {
    HijriCalendar.setLocal('ar');
    final h = getAdjustedHijri();
    return '${h.hDay} ${h.longMonthName} ${h.hYear} هـ';
  }

  Future<void> setIs24Hour(bool value) async {
    _is24Hour = value;
    final prefs = CacheHelper.prefs;
    await prefs.setBool(keyIs24Hour, value);
    notifyListeners();
  }

  String formatTime(DateTime time) => _is24Hour
      ? DateFormat('HH:mm').format(time)
      : DateFormat.jm('ar').format(time);

  static Future<void> cacheHijriDatesForNative(int offset) async {
    final prefs = CacheHelper.prefs;
    final egyptianSystem = isEgyptianSystem;
    final now = DateTime.now();
    final todayStart = DateTime(
      now.year,
      now.month,
      now.day,
    ).millisecondsSinceEpoch;
    await prefs.setInt('hijri_cache_start_epoch', todayStart);
    // Native look-ahead needs 30 days; one extra boundary cushion is retained.
    for (int i = 0; i < 33; i++) {
      final targetDate = DateTime(now.year, now.month, now.day + i);
      final hDate = getNotificationHijriForDate(targetDate);
      final civilKey = EgyptianHijriCalendar.civilKey(targetDate);
      final key = 'notification_hijri_$civilKey';
      final sourceKey = 'local_hijri_confirmed_source_$civilKey';
      if (hDate == null) {
        await prefs.remove(key);
        if (egyptianSystem) await prefs.remove(sourceKey);
      } else {
        // Stable numeric contract consumed by NativePrayerManager.
        await prefs.setString(
          key,
          '${hDate.hDay},${hDate.hMonth},${hDate.hYear}',
        );
        if (egyptianSystem) {
          final isManual =
              EgyptianHijriCalendar.instance.userConfirmation?.lookup(
                targetDate,
              ) !=
              null;
          await prefs.setString(
            sourceKey,
            isManual ? 'user_confirmation' : 'survey_authority_annual_calendar',
          );
        } else {
          await prefs.remove(sourceKey);
        }
      }
    }
  }
}

class ExtendedPrayer {
  final String id;
  final String name;
  final DateTime time;
  final Prayer? prayer;
  ExtendedPrayer({
    required this.id,
    required this.name,
    required this.time,
    this.prayer,
  });
}
