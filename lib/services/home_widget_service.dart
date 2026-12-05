import 'package:home_widget/home_widget.dart';
import 'app_logger.dart';

/// IMPORTANT: This function MUST be:
///   1. A TOP-LEVEL Dart function (not inside any class).
///   2. Annotated with @pragma('vm:entry-point') so the AOT compiler
///      does NOT strip it — removing this annotation causes the
///      "Could not resolve main entrypoint function" crash in the
///      background isolate spawned by Android.
@pragma('vm:entry-point')
Future<void> interactiveCallback(Uri? uri) async {
  // IMPORTANT: This handles background widget interactions (Entrypoint).
  if (uri?.host == 'update') {
    // Optional: add logic here if needed
  }
}

class HomeWidgetService {
  // اسم التطبيق أو الحزمة للـ Group
  static const String appGroupId = 'group.app.ibad_al_rahmann';
  static const String smallWidgetName = 'PrayerWidgetProvider';
  static const String largeWidgetName = 'PrayerWidgetLargeProvider';
  static const String tasbihWidgetName = 'TasbihWidgetProvider';
  static const String dhikrWidgetName = 'DhikrWidgetProvider';

  static Future<void> initialize() async {
    // تهيئة الجروب ليتم التواصل مع الودجت
    await HomeWidget.setAppGroupId(appGroupId);

    // Register the background callback so Android can call into Dart
    // when the widget is interacted with while the app is not running.
    HomeWidget.registerInteractivityCallback(interactiveCallback);
  }

  /// وظيفة لتحديث الودجت الخاص بالصلاة ببيانات جديدة
  static Future<void> updatePrayerWidget({
    required String fajr,
    required String dhuhr,
    required String asr,
    required String maghrib,
    required String isha,
    required String nextName,
    required String countdown,
    required String hijri,
    required int hijriOffset,
    required int prayerIndex,
    required String prayerTime,
    int? nextPrayerEpoch,
    bool? isCountUp,
    bool? persistentEnabled,
    String? sunriseTime,
    String? locationName,
    // Add Epochs for native smart logic
    int? fajrEpoch,
    int? dhuhrEpoch,
    int? asrEpoch,
    int? maghribEpoch,
    int? ishaEpoch,
    int? sunriseEpoch,
  }) async {
    // حفظ البيانات في SharedPreferences الخاصة بالودجت
    await HomeWidget.saveWidgetData<String>('fajr', fajr);
    await HomeWidget.saveWidgetData<String>('dhuhr', dhuhr);
    await HomeWidget.saveWidgetData<String>('asr', asr);
    await HomeWidget.saveWidgetData<String>('maghrib', maghrib);
    await HomeWidget.saveWidgetData<String>('isha', isha);
    await HomeWidget.saveWidgetData<String>('nextName', nextName);
    await HomeWidget.saveWidgetData<String>('prayer_time', prayerTime);

    // Save Epochs
    if (fajrEpoch != null) {
      await HomeWidget.saveWidgetData<int>('fajr_epoch', fajrEpoch);
    }
    if (dhuhrEpoch != null) {
      await HomeWidget.saveWidgetData<int>('dhuhr_epoch', dhuhrEpoch);
    }
    if (asrEpoch != null) {
      await HomeWidget.saveWidgetData<int>('asr_epoch', asrEpoch);
    }
    if (maghribEpoch != null) {
      await HomeWidget.saveWidgetData<int>('maghrib_epoch', maghribEpoch);
    }
    if (ishaEpoch != null) {
      await HomeWidget.saveWidgetData<int>('isha_epoch', ishaEpoch);
    }
    if (sunriseEpoch != null) {
      await HomeWidget.saveWidgetData<int>('sunrise_epoch', sunriseEpoch);
    }

    // We keep countdown for legacy fallback but also pass the true Epoch target
    await HomeWidget.saveWidgetData<String>('countdown', countdown);
    if (nextPrayerEpoch != null) {
      await HomeWidget.saveWidgetData<int>(
        'next_prayer_time_epoch',
        nextPrayerEpoch,
      );
    }
    if (isCountUp != null) {
      await HomeWidget.saveWidgetData<bool>('is_count_up', isCountUp);
    }
    if (persistentEnabled != null) {
      await HomeWidget.saveWidgetData<bool>(
        'persistent_notification_enabled',
        persistentEnabled,
      );
    }

    await HomeWidget.saveWidgetData<String>('hijri', hijri);
    await HomeWidget.saveWidgetData<int>('hijriOffset', hijriOffset);
    await HomeWidget.saveWidgetData<int>('prayerIndex', prayerIndex);
    if (sunriseTime != null) {
      await HomeWidget.saveWidgetData<String>('sunrise_time', sunriseTime);
    }
    if (locationName != null) {
      await HomeWidget.saveWidgetData<String>('locationName', locationName);
    }

    // Update the existing prayer widgets without changing their layouts.
    await HomeWidget.updateWidget(
      name: smallWidgetName,
      androidName: smallWidgetName,
    );
    await HomeWidget.updateWidget(
      name: largeWidgetName,
      androidName: largeWidgetName,
    );
    await HomeWidget.updateWidget(
      name: 'PrayerWidgetWideProvider',
      androidName: 'PrayerWidgetWideProvider',
    );
  }

  static Future<void> updateGoldWidgetData({
    required int targetEpoch,
    required bool isCountUp,
  }) async {
    await HomeWidget.saveWidgetData<int>('gold_target_epoch', targetEpoch);
    await HomeWidget.saveWidgetData<bool>('gold_is_count_up', isCountUp);
    await HomeWidget.updateWidget(
      name: largeWidgetName,
      androidName: largeWidgetName,
    );
  }

  static Future<void> updateThirtyDaysData(String jsonString) async {
    await HomeWidget.saveWidgetData<String>('prayer_times_30d', jsonString);
  }

  /// Raddid #1+#2: refresh the home widgets so the tasbih counter shown
  /// on the home screen matches the in-app counter.
  ///
  /// The counter itself lives in SharedPreferences (see TasbihKeys in
  /// tasbih_keys.dart); the native providers read it directly from
  /// FlutterSharedPreferences, so this only triggers a widget redraw —
  /// no data is copied here and there is no second source of truth.
  static Future<void> refreshTasbihWidgets() async {
    try {
      AppLogger.logEvent('TasbihWidget', 'refresh_requested');
      await HomeWidget.updateWidget(
        name: smallWidgetName,
        androidName: smallWidgetName,
      );
      await HomeWidget.updateWidget(
        name: largeWidgetName,
        androidName: largeWidgetName,
      );
      await HomeWidget.updateWidget(
        name: 'PrayerWidgetWideProvider',
        androidName: 'PrayerWidgetWideProvider',
      );
      await HomeWidget.updateWidget(
        name: tasbihWidgetName,
        androidName: tasbihWidgetName,
      );
      await HomeWidget.updateWidget(
        name: dhikrWidgetName,
        androidName: dhikrWidgetName,
      );
    } catch (e) {
      AppLogger.log('TasbihWidget', 'refresh failed: ${e.runtimeType}');
    }
  }
}
