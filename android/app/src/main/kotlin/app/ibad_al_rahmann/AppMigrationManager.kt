package app.ibad_al_rahmann

import android.app.NotificationManager
import android.content.Context
import android.os.Build

object AppMigrationManager {
    private const val CURRENT_NATIVE_VERSION = 10
    private const val KEY_MIGRATION = "native_migration_version"

    fun checkAndPerformMigration(context: Context) {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val lastVersion = prefs.getInt(KEY_MIGRATION, 0)

        if (lastVersion >= CURRENT_NATIVE_VERSION) {
            NativeLogger.logEvent(
                context, "migration_skipped",
                mapOf("reason" to "already_migrated", "version" to lastVersion),
            )
            return
        }
        if (lastVersion < CURRENT_NATIVE_VERSION) {
            NativeLogger.log(context, "🚀 AppMigrationManager: Migrating native state to v$CURRENT_NATIVE_VERSION...")

            // 1. Delete all old obsolete notification channels
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                val oldChannels = listOf(
                    "persistent_prayer_v1", "persistent_prayer_v2", "persistent_prayer_v3",
                    "persistent_prayer_v4", "persistent_prayer_v5", "persistent_prayer_v6",
                    "persistent_prayer_v7", "persistent_prayer_v8", "persistent_prayer_v9",
                    "persistent_prayer_v10", "persistent_prayer_v11", "persistent_prayer_v12",
                    "persistent_prayer_v13", "persistent_prayer_v14", "persistent_prayer_v15",
                    "persistent_prayer_v16", "persistent_prayer_v17", "persistent_prayer_v18",
                    "persistent_prayer_v19", "persistent_prayer_v20", "persistent_prayer_v21",
                    "persistent_prayer_v22", "prayer_sound_channel_v1", "prayer_sound_channel_v2",
                    "prayer_sound_channel_v10", "prayer_sound_channel_v11", "prayer_sound_channel_v12",
                    "prayer_sound_channel_v13",
                    "adhan_channel", "azkar_channel", "general_channel"
                )
                var deleted = 0
                var failed = 0
                for (ch in oldChannels) {
                    try {
                        nm.deleteNotificationChannel(ch)
                        deleted++
                    } catch (e: Exception) {
                        failed++
                        NativeLogger.logFailure(context, "migration_channel_delete_failed", e, mapOf("channel" to ch))
                    }
                }
                NativeLogger.logEvent(
                    context, "migration_channels_deleted",
                    mapOf("deleted" to deleted, "failed" to failed),
                )
            }

            // 2. Clear old widget preferences 30d cache so it calculates cleanly
            val groupPrefs = context.getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)
            groupPrefs.edit().remove("prayer_times_30d").apply()
            NativeLogger.logEvent(context, "migration_cache_cleared", mapOf("key" to "prayer_times_30d"))

            // 3. Regenerate 30-day cache immediately
            var cacheOutcome = "regenerated"
            try {
                NativePrayerManager.generateThirtyDayCache(context)
            } catch (e: Exception) {
                cacheOutcome = "failed"
                NativeLogger.logFailure(context, "migration_cache_regenerate_failed", e)
            }

            // 4. Mark migration complete
            prefs.edit().putInt(KEY_MIGRATION, CURRENT_NATIVE_VERSION).apply()
            NativeLogger.logEvent(
                context, "migration_completed",
                mapOf("version" to CURRENT_NATIVE_VERSION, "cacheOutcome" to cacheOutcome),
            )
        }
    }
}
