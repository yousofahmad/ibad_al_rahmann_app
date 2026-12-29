package app.ibad_al_rahmann

import android.content.Context
import android.content.SharedPreferences

/**
 * Native Azkar Scheduler — reschedules morning/evening Azkar and Ruqyah after reboot and native prayer refreshes.
 *
 * Native owns IDs 1, 3, 4, and 5 after reboot.
 * This reads the user settings from FlutterSharedPreferences and recreates those alarms
 * natively so they fire even if the Flutter engine never runs after boot or in a background isolate.
 *
 * Keys and IDs:
 *  flutter.azkar_morning_mode / flutter.time_azkar_morning → 1 (أذكار الصباح)
 *  flutter.azkar_evening_mode / flutter.time_azkar_evening → 3 (أذكار المساء)
 *  flutter.azkar_ruqyah_enabled / morning time → 4 (الرقية صباحًا, silent)
 *  flutter.azkar_ruqyah_enabled / evening time → 5 (الرقية مساءً, silent)
 *  flutter.azkar_after_prayer_mode / flutter.azkar_after_prayer_delay_minutes
 *      → 2900..2904 today + 2910..2914 tomorrow (أذكار بعد الصلاة,
 *        prayer time + configurable delay; see AfterPrayerAzkarPolicy)
 */
object NativeAzkarScheduler {

    // Serializes azkar/wird mutation: direct channel/receiver callers
    // racing the prayer rebuild tail used separate prefs editors
    // whose applies could resurrect a just-cancelled alarm.
    private val scheduleLock = Any()

    fun scheduleAzkar(context: Context, scheduleWirdAfter: Boolean = true) {
        synchronized(scheduleLock) {
            scheduleAzkarInternal(context, scheduleWirdAfter)
        }
    }

    private fun scheduleAzkarInternal(
        context: Context,
        scheduleWirdAfter: Boolean,
    ) {
        val fp = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val prefs = context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
        val editor = prefs.edit()
        // ── أذكار الصباح (ID 1) ──────────────────────────────────────────────
        val morningMode = fp.getString("flutter.azkar_morning_mode", "sound") ?: "sound"
        if (morningMode != "none") {
            val timeStr = fp.getString("flutter.time_azkar_morning", "06:00") ?: "06:00"
            val (mH, mM) = parseTime(context, timeStr)
            val sound = if (morningMode == "silent_notif") "silent_notif" else "sabah"
            scheduleDaily(
                context, editor, id = 1,
                hour = mH, minute = mM,
                title = "أذكار الصباح", body = "حان موعد أذكار الصباح",
                sound = sound, customSound = "sabah", payload = "sabah"
            )

        } else {
            cancelAlarm(context, editor, 1)
        }

        // ── الرقية صباحاً (ID 4) — مستقلة عن تفعيل أذكار الصباح ────────
        val ruqyahEnabled = safeBool(fp, "flutter.azkar_ruqyah_enabled", false)
        if (ruqyahEnabled) {
            val timeStr = fp.getString("flutter.time_azkar_morning", "06:00") ?: "06:00"
            val (mH, mM) = parseTime(context, timeStr)
            scheduleDaily(
                context, editor, id = RuqyahAlarmFallback.MORNING_ALARM_ID,
                hour = mH, minute = mM,
                title = "الرقية الشرعية", body = "لا تنس قراءة الرقية الشرعية صباحًا",
                sound = "silent_notif", customSound = null, payload = "ruqyah"
            )
        } else {
            cancelAlarm(context, editor, RuqyahAlarmFallback.MORNING_ALARM_ID)
        }

        // ── أذكار المساء (ID 3) ──────────────────────────────────────────────
        val eveningMode = fp.getString("flutter.azkar_evening_mode", "sound") ?: "sound"
        if (eveningMode != "none") {
            val timeStr = fp.getString("flutter.time_azkar_evening", "17:00") ?: "17:00"
            val (eH, eM) = parseTime(context, timeStr)
            val sound = if (eveningMode == "silent_notif") "silent_notif" else "masaa"
            scheduleDaily(
                context, editor, id = 3,
                hour = eH, minute = eM,
                title = "أذكار المساء", body = "حان موعد أذكار المساء",
                sound = sound, customSound = "masaa", payload = "masaa"
            )

        } else {
            cancelAlarm(context, editor, 3)
        }

        // ── الرقية مساءً (ID 5) — مستقلة عن تفعيل أذكار المساء ────────
        if (ruqyahEnabled) {
            val timeStr = fp.getString("flutter.time_azkar_evening", "17:00") ?: "17:00"
            val (eH, eM) = parseTime(context, timeStr)
            scheduleDaily(
                context, editor, id = RuqyahAlarmFallback.EVENING_ALARM_ID,
                hour = eH, minute = eM,
                title = "الرقية الشرعية", body = "لا تنس قراءة الرقية الشرعية مساءً",
                sound = "silent_notif", customSound = null, payload = "ruqyah"
            )
        } else {
            cancelAlarm(context, editor, RuqyahAlarmFallback.EVENING_ALARM_ID)
        }

        // ── أذكار بعد الصلاة (IDs 2900..2904 + 2910..2914) ──────────────
        scheduleAfterPrayerAzkar(context, editor, fp)

        // Dart owns the Kahf/Salawat window notifications. Remove only IDs used by
        // older versions; current Dart IDs live in a separate range and survive
        // app-open, reboot, and midnight rescheduling.
        LegacyKahfAlarmIds.all.forEach { id ->
            cancelAlarm(context, editor, id)
        }

        editor.apply()

        if (scheduleWirdAfter) {
            // ── ورد الختمة (Khatma Wird notifications) ──────────────────────
            // These are scheduled from Dart but lost on reboot.
            scheduleWird(context)
        }
    }

    /**
     * Reads all KhatmaModel entries and schedules their Wird notifications natively.
     * Looks in TWO places:
     *  1. Regular SharedPreferences: key = "khatma_<id>" (written as mirror by Flutter's rescheduleWird)
     *  2. FlutterSharedPreferences:  key = "flutter.khatma_<id>" (legacy / direct Flutter writes)
     * Called after every reboot / scheduleAzkar call.
     */
    fun scheduleWird(context: Context) {
        val scheduleStartedAt = System.currentTimeMillis()
        NativeLogger.log(
            context,
            "scheduleWird: START actualStartedAt=${java.time.Instant.ofEpochMilli(scheduleStartedAt)}",
        )
        val prefs = context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
        val editor = prefs.edit()
        val now = System.currentTimeMillis()

        // Collect all khatma entries from both sources
        val khatmaEntries = mutableMapOf<String, String>() // cleanKey -> json

        // Source 1: FlutterSharedPreferences - handles both flutter.khatma_ and plain khatma_ keys
        val spFlutter = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        for ((key, value) in spFlutter.all) {
            val cleanKey = if (key.startsWith("flutter.")) key.removePrefix("flutter.") else key
            if (cleanKey.startsWith("khatma_") && value is String) {
                khatmaEntries[cleanKey] = value
            }
        }
        // Source 2: AzkarNativePrefs (written directly by native mirror logic)
        val spPlain = context.getSharedPreferences("AzkarNativePrefs", Context.MODE_PRIVATE)
        for ((key, value) in spPlain.all) {
            if (key.startsWith("khatma_") && value is String) {
                if (!khatmaEntries.containsKey(key)) khatmaEntries[key] = value
            }
        }

        NativeLogger.log(context, "scheduleWird: found ${khatmaEntries.size} khatma entries to process")

        if (khatmaEntries.isEmpty()) {
            NativeLogger.log(context, "scheduleWird: no khatma data found in SharedPreferences — Wird alarms NOT scheduled. Ensure Flutter has run rescheduleWird() at least once.")
        }

        var scheduledCount = 0
        for ((khatmaKey, value) in khatmaEntries) {
            try {
                val json = org.json.JSONObject(value)
                val khatmaId   = json.optString("id", khatmaKey)
                val cleanId    = if (khatmaId.startsWith("khatma_")) khatmaId.removePrefix("khatma_") else khatmaId
                // P3-9: prefer the persistent per-khatma slot allocated by
                // Dart (NotificationService.khatmaIdBaseFor, stored as
                // flutter.khatma_alarm_slot_<cleanId>); fall back to the
                // legacy hash base for khatmas with no slot yet (created
                // before the slot change, or Dart has not run
                // rescheduleWird since). Same 80-wide spacing as Dart.
                val slotNumber = spFlutter.all["flutter.khatma_alarm_slot_$cleanId"] as? Number
                val idBase = if (slotNumber != null) {
                    100000 + (slotNumber.toInt() % 6250) * 80
                } else {
                    100000 + (cleanId.hashCode().let { if (it < 0) -it else it } % 40000) * 10
                }

                // Cancel previous alarms for this khatma first to avoid duplicate notifications.
                // Sweep the full 80-id slot span (Dart cancels 80 too).
                for (c in 0..79) {
                    cancelAlarm(context, editor, idBase + c)
                }

                if (!json.optBoolean("enableNotifications", true)) {
                    NativeLogger.log(context, "scheduleWird: notifications disabled for one entry, skipping")
                    continue
                }

                val khatmaName = json.optString("name", "الختمة")
                val notifType  = json.optString("notificationType", "daily")
                val offsetMins = json.optInt("notificationOffsetMinutes", 30)
                val offsetMap = json.optJSONObject("notificationOffsetMinutesMap")

                // Build a full deep-link payload that includes the current wird index + page range
                val wirdsArray   = json.optJSONArray("wirds")
                val wirdIdx      = json.optInt("currentWirdIndex", 0)
                val clampedIdx   = if (wirdsArray != null) wirdIdx.coerceIn(0, wirdsArray.length() - 1) else 0
                val currentWird  = wirdsArray?.optJSONObject(clampedIdx)
                val startPage    = currentWird?.optInt("startPage", 1) ?: 1
                val endPage      = currentWird?.optInt("endPage", 604) ?: 604
                val payload      = "khatma_${cleanId}_${clampedIdx}_${startPage}_${endPage}"
                val pageInfo     = if (currentWird != null) " (ص$startPage–$endPage)" else ""

                NativeLogger.log(context, "scheduleWird: processing enabled entry (type=$notifType)")

                val startDateStr = json.optString("startDate", "")
                val daysSinceStart = getDaysSinceStart(startDateStr)
                val currentWirdIndex = json.optInt("currentWirdIndex", 0)
                val startPrayerOffset = json.optInt("startPrayerOffset", 0)

                if (notifType == "daily") {
                    val timeStr = json.optString("dailyTime", "22:00")
                    val (h, m) = parseTime(context, timeStr)
                    for (i in 0..2) {
                        val cal = java.util.Calendar.getInstance()
                        cal.set(java.util.Calendar.HOUR_OF_DAY, h)
                        cal.set(java.util.Calendar.MINUTE, m)
                        cal.set(java.util.Calendar.SECOND, 0)
                        cal.set(java.util.Calendar.MILLISECOND, 0)
                        cal.add(java.util.Calendar.DAY_OF_YEAR, i)
                        if (cal.timeInMillis <= now) continue

                        val targetDaysSinceStart = daysSinceStart + i
                        var passedPeriods = targetDaysSinceStart
                        if (passedPeriods < 0) passedPeriods = 0
                        val delayedWirds = passedPeriods - currentWirdIndex
                        val bodyPrefix = if (delayedWirds > 0) "⚠️ أنت متأخر بمقدار $delayedWirds ورد .. "
                                         else if (delayedWirds < 0) "🌟 أنت متقدم بمقدار ${-delayedWirds} ورد .. "
                                         else ""
                        val finalBody = bodyPrefix + "حان وقت وردك اليومي$pageInfo"

                        val scheduledId = idBase + i
                        val outcome = MainActivity.scheduleAlarmInternal(
                            context, editor, scheduledId,
                            year = cal.get(java.util.Calendar.YEAR),
                            month = cal.get(java.util.Calendar.MONTH) + 1,
                            day = cal.get(java.util.Calendar.DAY_OF_MONTH),
                            hour = h, minute = m,
                            soundName = "ibad_al_rahmann_tone",
                            title = "ورد $khatmaName",
                            body = finalBody,
                            payload = payload,
                            isRepeating = false,
                            audioPath = null,
                            intervalMinutes = 0,
                            customSoundName = "ibad_al_rahmann_tone"
                        )
                        if (outcome != "dropped_past" && outcome != "failed") scheduledCount++
                        NativeLogger.logEvent(context, "wird_alarm_schedule_result", mapOf("alarmId" to scheduledId, "outcome" to outcome, "nextEpoch" to cal.timeInMillis))
                    }
                } else if (notifType == "prayer") {
                    val prayerNames = arrayOf("الفجر", "الظهر", "العصر", "المغرب", "العشاء")
                    for (i in 0..1) {
                        val targetDate = java.util.Date(now + i * 86_400_000L)
                        val times = NativePrayerManager.calculatePrayerTimes(context, targetDate)
                        if (times == null) {
                            NativeLogger.log(context, "scheduleWird: prayer times null for day+$i, skipping")
                            continue
                        }
                        val prayerTimes = arrayOf(
                            times.fajr.time, times.dhuhr.time, times.asr.time,
                            times.maghrib.time, times.isha.time
                        )
                        val dayCal = java.util.Calendar.getInstance()
                        dayCal.time = targetDate
                        for (pIdx in 0..4) {
                            val prayerOffsetMins = offsetMap?.optInt(prayerNames[pIdx], offsetMins) ?: offsetMins
                            val pEpoch = prayerTimes[pIdx] + prayerOffsetMins * 60_000L
                            if (pEpoch <= now) continue

                            val targetDaysSinceStart = daysSinceStart + i
                            var passedPeriods = (targetDaysSinceStart * 5 + pIdx - startPrayerOffset)
                            if (passedPeriods < 0) passedPeriods = 0
                            val delayedWirds = passedPeriods - currentWirdIndex
                            val bodyPrefix = if (delayedWirds > 0) "⚠️ أنت متأخر بمقدار $delayedWirds ورد .. "
                                             else if (delayedWirds < 0) "🌟 أنت متقدم بمقدار ${-delayedWirds} ورد .. "
                                             else ""
                            val finalBody = bodyPrefix + "حان وقت وردك بعد صلاة ${prayerNames[pIdx]}"

                            val pCal = java.util.Calendar.getInstance()
                            pCal.timeInMillis = pEpoch
                            val scheduledId = idBase + (i * 10) + pIdx
                            val outcome = MainActivity.scheduleAlarmInternal(
                                context, editor, scheduledId,
                                year = pCal.get(java.util.Calendar.YEAR),
                                month = pCal.get(java.util.Calendar.MONTH) + 1,
                                day = pCal.get(java.util.Calendar.DAY_OF_MONTH),
                                hour = pCal.get(java.util.Calendar.HOUR_OF_DAY),
                                minute = pCal.get(java.util.Calendar.MINUTE),
                                soundName = "ibad_al_rahmann_tone",
                                title = "ورد $khatmaName",
                                body = finalBody,
                                payload = payload,
                                isRepeating = false,
                                audioPath = null,
                                intervalMinutes = 0,
                                customSoundName = "ibad_al_rahmann_tone"
                            )
                            if (outcome != "dropped_past" && outcome != "failed") scheduledCount++
                            NativeLogger.logEvent(context, "wird_alarm_schedule_result", mapOf("alarmId" to scheduledId, "outcome" to outcome, "nextEpoch" to pEpoch))
                        }
                    }
                    NativeLogger.log(context, "scheduleWird: scheduled prayer-based wird for one entry")
                }
            } catch (e: Exception) {
                NativeLogger.log(context, "scheduleWird: ERROR processing entry — ${e.javaClass.simpleName}")
            }
        }
        editor.apply()
        NativeLogger.log(
            context,
            "scheduleWird: FINISHED scheduledCount=$scheduledCount finishedAt=${java.time.Instant.now()} durationMs=${System.currentTimeMillis() - scheduleStartedAt}",
        )
    }

    /**
     * أذكار بعد الصلاة: one alarm per prayer at prayer time + the user's
     * delay, for today and tomorrow. Prayer times move daily, so these
     * are dated one-shots (never the fixed-clock daily chain); they are
     * re-armed on every scheduleAzkar pass — midnight refresh, boot,
     * package replace, timezone change, prayer-time/settings change via
     * NativePrayerScheduler, and after each after-prayer alarm fires
     * (AlarmReceiver chaining top-up). All ten deterministic IDs are
     * cancelled first, so a reschedule can never stack duplicates and
     * disabling cancels everything. Quiet hours do not apply (Rule 19:
     * azkar are exempt, like morning/evening); silent mode and device
     * silent/vibrate are honoured downstream like the siblings.
     */
    private fun scheduleAfterPrayerAzkar(
        context: Context,
        editor: SharedPreferences.Editor,
        fp: SharedPreferences,
    ) {
        // Cancel-before-schedule for the whole deterministic range.
        AfterPrayerAzkarPolicy.allIds().forEach { id ->
            cancelAlarm(context, editor, id)
        }

        val mode = fp.getString(AfterPrayerAzkarPolicy.MODE_KEY, null)
        val legacyEnabled = if (fp.contains(AfterPrayerAzkarPolicy.ENABLED_KEY)) {
            safeBool(fp, AfterPrayerAzkarPolicy.ENABLED_KEY, true)
        } else {
            null
        }
        if (!AfterPrayerAzkarPolicy.isEnabled(mode, legacyEnabled)) return

        val delayMinutes = AfterPrayerAzkarPolicy.clampDelayMinutes(
            safeInt(fp, AfterPrayerAzkarPolicy.DELAY_KEY),
        )
        val silent = AfterPrayerAzkarPolicy.isSilent(mode)
        val sound = if (silent) "silent_notif" else "ibad_al_rahmann_tone"
        val now = System.currentTimeMillis()

        for (dayOffset in 0 until AfterPrayerAzkarPolicy.DAYS_AHEAD) {
            val targetDate = java.util.Date(now + dayOffset * 86_400_000L)
            val times = NativePrayerManager.calculatePrayerTimes(context, targetDate)
            if (times == null) {
                NativeLogger.log(
                    context,
                    "scheduleAfterPrayerAzkar: prayer times null for day+$dayOffset, skipping",
                )
                continue
            }
            val prayerEpochs = listOf(
                times.fajr.time, times.dhuhr.time, times.asr.time,
                times.maghrib.time, times.isha.time,
            )
            val dayCal = java.util.Calendar.getInstance().apply { time = targetDate }
            val isFriday =
                dayCal.get(java.util.Calendar.DAY_OF_WEEK) == java.util.Calendar.FRIDAY
            val planned = AfterPrayerAzkarPolicy.planDay(
                dayOffset, prayerEpochs, delayMinutes, now,
            )
            for (alarm in planned) {
                val prayerName = if (alarm.prayerIndex == 1 && isFriday) {
                    "الجمعة"
                } else {
                    AfterPrayerAzkarPolicy.PRAYER_NAMES[alarm.prayerIndex]
                }
                val cal = java.util.Calendar.getInstance().apply {
                    timeInMillis = alarm.fireEpochMs
                }
                try {
                    MainActivity.scheduleAlarmInternal(
                        context, editor, alarm.id,
                        year = cal.get(java.util.Calendar.YEAR),
                        month = cal.get(java.util.Calendar.MONTH) + 1,
                        day = cal.get(java.util.Calendar.DAY_OF_MONTH),
                        hour = cal.get(java.util.Calendar.HOUR_OF_DAY),
                        minute = cal.get(java.util.Calendar.MINUTE),
                        soundName = sound,
                        title = "أذكار بعد الصلاة",
                        body = "لا تنس أذكار بعد صلاة $prayerName",
                        payload = AfterPrayerAzkarPolicy.PAYLOAD,
                        isRepeating = false,
                        audioPath = null,
                        intervalMinutes = 0,
                        customSoundName = if (silent) null else "ibad_al_rahmann_tone",
                    )
                } catch (error: Exception) {
                    editor.putBoolean("alarm_${alarm.id}_active", false)
                    NativeLogger.log(
                        context,
                        "After-prayer azkar scheduling failed for alarm ${alarm.id}: ${error.message}",
                    )
                }
            }
        }
    }

    // ── helpers ──────────────────────────────────────────────────────────────

    private fun scheduleDaily(
        context: Context,
        editor: SharedPreferences.Editor,
        id: Int,
        hour: Int,
        minute: Int,
        title: String,
        body: String,
        sound: String,
        customSound: String?,
        payload: String
    ) {
        // year=-1, month=-1, day=-1 tells scheduleAlarmInternal this is a daily alarm
        try {
            MainActivity.scheduleAlarmInternal(
                context, editor, id,
                year = -1, month = -1, day = -1,
                hour = hour, minute = minute,
                soundName = sound,
                title = title, body = body, payload = payload,
                isRepeating = false,
                audioPath = null,
                intervalMinutes = 0,
                customSoundName = customSound,
                allowedDays = null
            )
        } catch (error: Exception) {
            editor.putBoolean("alarm_${id}_active", false)
            NativeLogger.logFailure(
                context,
                "alarm_schedule_failed",
                error,
                mapOf(
                    "alarmId" to id,
                    "type" to NotificationLogPolicy.typeFor(id, payload, title),
                    "reason" to "native_azkar_scheduler",
                ),
            )
        }
    }

    private fun cancelAlarm(context: Context, editor: SharedPreferences.Editor, id: Int) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as android.app.AlarmManager
        val intent = android.content.Intent(context, AlarmReceiver::class.java)
        val pi = android.app.PendingIntent.getBroadcast(
            context, id, intent,
            android.app.PendingIntent.FLAG_IMMUTABLE or android.app.PendingIntent.FLAG_NO_CREATE
        )
        if (pi != null) {
            alarmManager.cancel(pi)
            pi.cancel()
        }
        editor.putBoolean("alarm_${id}_active", false)
        NativeLogger.logEvent(context, "alarm_cancelled", mapOf("alarmId" to id, "type" to NotificationLogPolicy.typeFor(id, null, null), "existed" to (pi != null), "reason" to "azkar_disabled_or_reschedule"))
    }

    private fun parseTime(context: Context, timeStr: String): Pair<Int, Int> {
        return try {
            val parts = timeStr.split(":")
            Pair(parts[0].toInt(), parts[1].toInt())
        } catch (e: Exception) {
            NativeLogger.logEvent(context, "azkar_time_parse_failed", mapOf("reason" to "malformed_time", "fallback" to "06:00", "errorType" to e.javaClass.simpleName))
            Pair(6, 0)
        }
    }

    private fun getDaysSinceStart(startDateStr: String): Int {
        if (startDateStr.isEmpty()) return 0
        try {
            val parts = startDateStr.split("T")
            val dParts = parts[0].split("-")
            if (dParts.size >= 3) {
                val startCal = java.util.Calendar.getInstance()
                startCal.set(dParts[0].toInt(), dParts[1].toInt()-1, dParts[2].toInt(), 0,0,0)
                startCal.set(java.util.Calendar.MILLISECOND, 0)
                
                val todayCal = java.util.Calendar.getInstance()
                todayCal.set(java.util.Calendar.HOUR_OF_DAY, 0)
                todayCal.set(java.util.Calendar.MINUTE, 0)
                todayCal.set(java.util.Calendar.SECOND, 0)
                todayCal.set(java.util.Calendar.MILLISECOND, 0)
                
                val diff = todayCal.timeInMillis - startCal.timeInMillis
                val days = (diff / (1000 * 60 * 60 * 24)).toInt()
                return if (days < 0) 0 else days
            }
        } catch (_: Exception) {}
        return 0
    }

    /** 
     * Reads a boolean safely from FlutterSharedPreferences.
     * Flutter stores booleans as actual booleans, but be defensive just in case.
     */
    /** Flutter stores ints as Longs; read defensively like [safeBool]. */
    private fun safeInt(prefs: android.content.SharedPreferences, key: String): Int? {
        return when (val v = prefs.all[key]) {
            is Number -> v.toInt()
            is String -> v.toIntOrNull()
            else -> null
        }
    }

    private fun safeBool(prefs: android.content.SharedPreferences, key: String, default: Boolean): Boolean {
        return when (val v = prefs.all[key]) {
            is Boolean -> v
            is String  -> v.lowercase() == "true" || v == "1"
            is Int     -> v != 0
            else       -> default
        }
    }
}
