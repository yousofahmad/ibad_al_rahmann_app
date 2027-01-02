package app.ibad_al_rahmann

import android.app.AlarmManager
import android.app.NotificationManager
import android.content.Context
import android.media.AudioManager
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import java.util.Locale
import java.util.TimeZone

/**
 * Allowlisted, PII-free state for issue reports and startup/resume
 * transitions. No account, location, file path, notification text, or
 * user-entered content is included.
 */
object DiagnosticSnapshot {
    fun capture(context: Context): Map<String, Any?> {
        val values = linkedMapOf<String, Any?>()
        fun put(key: String, block: () -> Any?) {
            values[key] = try {
                block()
            } catch (e: Exception) {
                "unavailable_${e.javaClass.simpleName}"
            }
        }

        put("packageVersionName") {
            @Suppress("DEPRECATION")
            context.packageManager.getPackageInfo(context.packageName, 0).versionName
        }
        put("packageVersionCode") {
            val info = context.packageManager.getPackageInfo(context.packageName, 0)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                info.versionCode.toLong()
            }
        }
        put("androidSdk") { Build.VERSION.SDK_INT }
        put("deviceManufacturer") { Build.MANUFACTURER }
        put("deviceModel") { Build.MODEL }
        put("timeZone") { TimeZone.getDefault().id }
        put("locale") { Locale.getDefault().toLanguageTag() }
        put("screenInteractive") {
            val power = context.getSystemService(Context.POWER_SERVICE) as PowerManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT_WATCH) {
                power.isInteractive
            } else {
                @Suppress("DEPRECATION")
                power.isScreenOn
            }
        }
        put("batteryOptimizationsIgnored") {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val power = context.getSystemService(Context.POWER_SERVICE) as PowerManager
                power.isIgnoringBatteryOptimizations(context.packageName)
            } else {
                true
            }
        }
        put("overlayPermissionGranted") {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                Settings.canDrawOverlays(context)
            } else {
                true
            }
        }
        put("ringerMode") {
            (context.getSystemService(Context.AUDIO_SERVICE) as AudioManager).ringerMode
        }
        put("audioMode") {
            (context.getSystemService(Context.AUDIO_SERVICE) as AudioManager).mode
        }
        put("musicActive") {
            (context.getSystemService(Context.AUDIO_SERVICE) as AudioManager).isMusicActive
        }
        put("notificationsEnabled") {
            val manager =
                context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.areNotificationsEnabled()
        }
        put("interruptionFilter") {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val manager =
                    context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                manager.currentInterruptionFilter
            } else {
                -1
            }
        }
        put("notificationPolicyAccess") {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val manager =
                    context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                manager.isNotificationPolicyAccessGranted
            } else {
                true
            }
        }
        put("fullScreenIntentGranted") {
            if (Build.VERSION.SDK_INT >= 34) {
                val manager =
                    context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                manager.canUseFullScreenIntent()
            } else {
                true
            }
        }
        put("exactAlarmAccess") { ExactAlarmScheduler.exactAccessAvailable(context) }
        put("nextAlarmClockEpoch") {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                val manager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
                manager.nextAlarmClock?.triggerTime ?: 0L
            } else {
                0L
            }
        }
        put("activeNotificationCount") {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val manager =
                    context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                manager.activeNotifications.size
            } else {
                -1
            }
        }
        put("activeNotificationTypes") {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val manager =
                    context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                manager.activeNotifications
                    .map { "${it.id}:${NotificationLogPolicy.typeFor(it.id, null, null)}" }
                    .sorted()
                    .joinToString(",")
            } else {
                "unavailable"
            }
        }
        put("notificationChannels") {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val manager =
                    context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                manager.notificationChannels
                    .map { "${it.id}:${it.importance}" }
                    .sorted()
                    .joinToString(",")
            } else {
                "pre_o"
            }
        }

        val silencePrefs = try {
            context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
        } catch (_: Exception) {
            null
        }
        if (silencePrefs != null) {
            for (key in listOf(
                "prayer_silence_managed_kind",
                "prayer_silence_managed_prayer",
                "prayer_silence_managed_start_ms",
                "prayer_silence_managed_until_ms",
                "prayer_silence_managed_ringer_mode",
                "prayer_silence_original_ringer_mode",
                "prayer_silence_manual_cancel_start_ms",
                "prayer_silence_manual_cancel_until_ms",
                "prayer_silence_manual_quiet_until_ms",
                "prayer_silence_cancelled_window_prayer",
                "prayer_silence_cancelled_window_start_ms",
                "prayer_silence_cancelled_window_end_ms",
                "prayer_silence_needs_permission",
                "prayer_silence_last_failure_window",
                "prayer_silence_last_skip_window",
            )) {
                put(key) { silencePrefs.all[key] ?: "none" }
            }
        }
        // Fajr/adhan proof markers (2027-01-02: header had active
        // pre/iqama notifications but nothing proving whether the
        // adhan gate proceeded, verify ran, or Salati was armed).
        val nativePrefs = try {
            context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
        } catch (_: Exception) {
            null
        }
        if (nativePrefs != null) {
            for (key in listOf(
                "adhan_last_played_0_scheduled_epoch",
                "adhan_last_played_0_fired_ms",
                "alarm_100_last_fired_ms",
                "alarm_110_last_fired_ms",
                "alarm_100_scheduled_epoch",
                "alarm_5000_last_fired_ms",
            )) {
                put(key) { nativePrefs.all[key] ?: "none" }
            }
        }
        val flutterPrefs = try {
            context.getSharedPreferences(
                "FlutterSharedPreferences", Context.MODE_PRIVATE,
            )
        } catch (_: Exception) {
            null
        }
        if (flutterPrefs != null) {
            for (key in listOf(
                "flutter.last_prefajr_check_ms",
                "flutter.last_postfajr_check_ms",
                "pending_overlay_armed",
                "pending_overlay_prayer_name",
                "pending_overlay_armed_ms",
            )) {
                put(key) { flutterPrefs.all[key] ?: "none" }
            }
        }
        return values
    }

    fun log(context: Context, reason: String) {
        NativeLogger.logEvent(
            context,
            "diagnostic_state_snapshot",
            capture(context) + ("reason" to reason),
        )
    }
}
