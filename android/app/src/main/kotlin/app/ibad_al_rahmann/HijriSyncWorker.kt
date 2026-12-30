package app.ibad_al_rahmann

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.work.CoroutineWorker
import androidx.work.WorkerParameters
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.time.LocalDate
import java.time.ZoneId
import kotlin.math.floor

/**
 * Egyptian Hijri date sync, intentionally isolated from prayer alarms.
 * It reads/writes the same FlutterSharedPreferences keys as HijriSourceService.
 */
class HijriSyncWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        val actualStartedAt = System.currentTimeMillis()
        val trigger = inputData.getString(INPUT_REASON)
            ?: if (runAttemptCount > 0) "work_manager_retry" else "scheduled_or_app_check"
        var outcome = "unknown"
        var reason = "unclassified_exit"
        NativeLogger.log(
            applicationContext,
            "HijriSyncWorker: START actualStartedAt=${Date(actualStartedAt).toInstant()} trigger=$trigger runAttempt=$runAttemptCount",
        )
        return try {
            withContext(Dispatchers.IO) {
        val prefs = applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        if (prefs.getString(KEY_SYSTEM, "umm_alqura") != "egyptian") {
            outcome = "skipped"
            reason = "non_egyptian_calendar"
            return@withContext Result.success()
        }

        val cairoDate = LocalDate.now(ZoneId.of("Africa/Cairo"))
        val todayKey = cairoDate.toString()
        val today = Date.from(cairoDate.atStartOfDay(ZoneId.systemDefault()).toInstant())
        val online = hasValidatedInternet()
        val manualDate = HijriSyncDatePolicy.parseUserConfirmation(
            prefs.getString(key(KEY_USER_CONFIRMATION), null),
            todayKey,
        )
        val esaDate = HijriSyncDatePolicy.parseAnnualEsaDate(
            prefs.getString(key(KEY_EGYPTIAN_SYNC_STATE), null),
            todayKey,
            prefs.getString(key("notification_hijri_$todayKey"), null),
            prefs.getString(key("local_hijri_confirmed_source_$todayKey"), null),
        )
        val yesterdayKey = cairoDate.minusDays(1).toString()
        val yesterdayEsaDate = HijriSyncDatePolicy.parseAnnualEsaDate(
            prefs.getString(key(KEY_EGYPTIAN_SYNC_STATE), null),
            yesterdayKey,
            prefs.getString(key("notification_hijri_$yesterdayKey"), null),
            prefs.getString(key("local_hijri_confirmed_source_$yesterdayKey"), null),
        )
        val selection = HijriSyncDatePolicy.select(manualDate, esaDate)
        NativeLogger.log(
            applicationContext,
            "HijriSyncWorker: SOURCE_LOOKUP civilDate=$todayKey manualAvailable=${manualDate != null} esaAnnualAvailable=${esaDate != null} selectedSource=${selection?.source ?: "unavailable"} selectedDate=${selection?.date?.let { "${it.day}/${it.month}/${it.year}" } ?: "unavailable"}",
        )
        if (selection == null) {
            // No ESA row and no manual confirmation (e.g. boot catch-up
            // before the app ever fetched the table): keep retrying
            // hourly and warn at month end instead of giving up silently.
            // The Dart sync fetches the ESA table on app start / night
            // update; this worker keeps Dar checking meanwhile.
            if (!online) HijriSyncScheduler.enqueueConnectedRetry(applicationContext)
            HijriSyncScheduler.enqueueHourlyRetry(applicationContext, "esa_row_missing")
            maybeNotifyMonthEndFailure(prefs, todayKey, null, yesterdayEsaDate?.day)
            outcome = "skipped"
            reason = if (online) "esa_annual_row_not_cached_hourly_retry" else "offline_no_cached_esa_row_hourly_retry"
            return@withContext Result.success()
        }

        val lastFetchDate = prefs.getString(key(KEY_LAST_FETCH), null)
        val previousDate = readStoredDate(prefs)
        val darVerifiedToday =
            prefs.getString(key(KEY_DAR_VERIFIED_DAY), null) == todayKey
        if (lastFetchDate == todayKey &&
            previousDate?.sameAs(selection.date) == true &&
            selection.source == prefs.getString(key(KEY_DATE_SOURCE), null) &&
            (darVerifiedToday || selection.source == "user_confirmation")
        ) {
            outcome = "skipped"
            reason = "selected_date_already_applied_today"
            return@withContext Result.success()
        }

        val lastAttemptRaw = prefs.getString(key(KEY_LAST_ATTEMPT), null)
        val lastAttemptKey = lastAttemptRaw?.take(10)
        val lastAttemptMillis = lastAttemptRaw
            ?.let { runCatching { java.time.Instant.parse(it).toEpochMilli() }.getOrNull() }
            ?: 0L
        val previousAttemptOnline = prefs.getBoolean(key(KEY_LAST_ATTEMPT_ONLINE), false)
        if (runAttemptCount == 0 && lastAttemptKey == todayKey &&
            System.currentTimeMillis() - lastAttemptMillis < RETRY_THROTTLE_MS &&
            (!online || previousAttemptOnline)) {
            if (previousDate?.sameAs(selection.date) != true ||
                selection.source != prefs.getString(key(KEY_DATE_SOURCE), null)
            ) {
                applySelectedDate(prefs, today, todayKey, selection)
            }
            if (!online) HijriSyncScheduler.enqueueConnectedRetry(applicationContext)
            if (!darVerifiedToday && selection.source != "user_confirmation") {
                HijriSyncScheduler.enqueueHourlyRetry(applicationContext, "dar_not_verified_today")
            }
            outcome = "skipped"
            reason = if (online) "retry_throttle_active_cached_date_applied" else "offline_cached_date_applied"
            return@withContext Result.success()
        }

        prefs.edit()
            .putString(key(KEY_LAST_ATTEMPT), Date().toInstant().toString())
            .putBoolean(key(KEY_LAST_ATTEMPT_ONLINE), online)
            .apply()
        if (!online) {
            applySelectedDate(prefs, today, todayKey, selection)
            HijriSyncScheduler.enqueueConnectedRetry(applicationContext)
            HijriSyncScheduler.enqueueHourlyRetry(applicationContext, "offline_dar_unverified")
            maybeNotifyMonthEndFailure(prefs, todayKey, selection.date.day, yesterdayEsaDate?.day)
            outcome = "success"
            reason = "cached_${selection.source}_applied_offline"
            return@withContext Result.success()
        }

        // Apply the official/manual date before any network comparison; Dar
        // al-Ifta availability must never delay Egyptian notifications.
        applySelectedDate(prefs, today, todayKey, selection)
        val darDate = fetchDarAlIfta()
        // A Dar value identical to yesterday's Hijri date has not rolled
        // over to the new civil day yet: it is stale, never an override,
        // and the check retries hourly until Dar updates.
        val darUnchanged = darDate != null && yesterdayEsaDate != null &&
            darDate.sameAs(yesterdayEsaDate)
        if (darUnchanged) {
            NativeLogger.log(
                applicationContext,
                "HijriSyncWorker: DAR_UNCHANGED_NOT_UPDATED civilDate=$todayKey darDate=${darDate!!.day}/${darDate.month}/${darDate.year} yesterdayDate=${yesterdayEsaDate!!.day}/${yesterdayEsaDate.month}/${yesterdayEsaDate.year} retry=hourly",
            )
        }
        val comparisonOutcome = when {
            darDate == null -> "unavailable"
            darUnchanged -> "unchanged_from_yesterday_not_updated"
            darDate.sameAs(selection.date) -> "matches_selected_egyptian_date"
            else -> "differs_from_selected_egyptian_date"
        }
        NativeLogger.log(
            applicationContext,
            "HijriSyncWorker: COMPARISON source=dar_alifta_daily_comparison_only civilDate=$todayKey outcome=$comparisonOutcome comparisonDate=${darDate?.let { "${it.day}/${it.month}/${it.year}" } ?: "unavailable"} selectedSource=${selection.source} selectedDate=${selection.date.day}/${selection.date.month}/${selection.date.year}",
        )
        if (darDate != null && !darUnchanged) {
            prefs.edit().putString(key(KEY_DAR_VERIFIED_DAY), todayKey).apply()
        }
        if (selection.source != "user_confirmation" &&
            darDate != null &&
            !darUnchanged &&
            !darDate.sameAs(selection.date)
        ) {
            // Dar Al-Ifta issues the crescent sighting: for the Egyptian
            // system a fresh Dar value is authoritative when it differs
            // from the cached Survey row (Yousef, Dec 9 2026). Apply it
            // as a correction so the boot catch-up also fixes a missed
            // month boundary without opening the app. A manual user
            // confirmation is never overridden here.
            NativeLogger.log(
                applicationContext,
                "HijriSyncWorker: DAR_OVERRIDE civilDate=$todayKey darDate=${darDate.day}/${darDate.month}/${darDate.year} previousSource=${selection.source} previousDate=${selection.date.day}/${selection.date.month}/${selection.date.year}",
            )
            applySelectedDate(
                prefs,
                today,
                todayKey,
                HijriSyncDatePolicy.Selection(darDate, "dar_alifta"),
            )
            outcome = "success"
            reason = "date_corrected_to_dar_alifta_dar_overrides_esa"
        } else if (darDate == null || darUnchanged) {
            // Not updated / unreachable: Survey row stays applied, retry
            // hourly, and warn the user at the end of the Hijri month.
            HijriSyncScheduler.enqueueHourlyRetry(
                applicationContext,
                if (darUnchanged) "dar_unchanged_not_updated" else "dar_unavailable",
            )
            maybeNotifyMonthEndFailure(prefs, todayKey, selection.date.day, yesterdayEsaDate?.day)
            outcome = "partial_failure"
            reason = "date_applied_source_${selection.source}_dar_comparison_${comparisonOutcome}_hourly_retry"
        } else {
            outcome = "success"
            reason = "date_applied_source_${selection.source}_dar_comparison_$comparisonOutcome"
        }
        Result.success()
            }
        } catch (error: Exception) {
            outcome = "exception"
            reason = "exception_${error.javaClass.simpleName}"
            throw error
        } finally {
            val actualFinishedAt = System.currentTimeMillis()
            NativeLogger.log(
                applicationContext,
                "HijriSyncWorker: FINISHED actualFinishedAt=${Date(actualFinishedAt).toInstant()} outcome=$outcome reason=$reason trigger=$trigger runAttempt=$runAttemptCount durationMs=${actualFinishedAt - actualStartedAt}",
            )
        }
    }

    private fun hasValidatedInternet(): Boolean {
        val manager = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            ?: return false
        val network = manager.activeNetwork ?: return false
        val capabilities = manager.getNetworkCapabilities(network) ?: return false
        return capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
            (Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
                capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED))
    }

    private fun applySelectedDate(
        prefs: android.content.SharedPreferences,
        today: Date,
        todayKey: String,
        selection: HijriSyncDatePolicy.Selection,
    ) {
        val chosen = selection.date
        val previousDate = readStoredDate(prefs)
        val previousTemporary = prefs.getBoolean(key(KEY_TEMPORARY), false)
        val oldOffset = readInt(prefs, key(KEY_LOCAL_OFFSET))
            ?: readInt(prefs, key("hijri_offset"))
            ?: 0
        val offset = resolveOffset(chosen, today)
        val correctionNeeded = previousDate == null || !chosen.sameAs(previousDate)
        val edit = prefs.edit()
            .putLong(key(KEY_LOCKED_MONTH), chosen.month.toLong())
            .putLong(key(KEY_LOCKED_YEAR), chosen.year.toLong())
            .putString(key(KEY_LAST_FETCH), todayKey)
            .putString(key(KEY_DATE_SOURCE), selection.source)
            .putString(key(KEY_ANCHOR_DATE), todayKey)
            .putLong(key(KEY_OFFICIAL_DAY), chosen.day.toLong())
            .putLong(key(KEY_OFFICIAL_MONTH), chosen.month.toLong())
            .putLong(key(KEY_OFFICIAL_YEAR), chosen.year.toLong())
            .putBoolean(key(KEY_TEMPORARY), false)
            .putBoolean(
                key(KEY_NATIVE_RESCHEDULE),
                correctionNeeded || (offset != null && oldOffset != offset),
            )
            .putString(key("local_hijri_confirmed_source_$todayKey"), selection.source)
            .putString(
                key("notification_hijri_$todayKey"),
                "${chosen.day},${chosen.month},${chosen.year}",
            )
        if (offset != null) edit.putLong(key(KEY_LOCAL_OFFSET), offset.toLong())

        if (selection.source == "user_confirmation") {
            val confirmation = prefs.getString(key(KEY_USER_CONFIRMATION), null)
            val cairoToday = LocalDate.parse(todayKey)
            for (daysAhead in 1..32) {
                val targetKey = cairoToday.plusDays(daysAhead.toLong()).toString()
                val confirmed = HijriSyncDatePolicy.parseUserConfirmation(confirmation, targetKey)
                    ?: continue
                edit.putString(
                    key("notification_hijri_$targetKey"),
                    "${confirmed.day},${confirmed.month},${confirmed.year}",
                )
            }
        }
        edit.apply()

        updateNativeDateAndWidgets()
        if (correctionNeeded || previousDate == null || previousTemporary) {
            showCorrectionNotification(prefs, chosen, todayKey, selection.source)
        }
    }

    private fun fetchDarAlIfta(): HijriDate? {
        val raw = fetchText(DAR_ALIFTA_URL) ?: return null
        return try {
            findDateInJson(JSONObject(raw))
        } catch (_: Exception) {
            try { findDateInJson(JSONArray(raw)) } catch (_: Exception) { parseDate(raw) }
        }
    }

    private fun fetchText(url: String): String? {
        // This is a daily comparison only; a brief failure is not a sync failure.
        val timeouts = intArrayOf(10_000)
        val sourceHost = runCatching { URL(url).host }.getOrDefault("unknown")
        for ((index, timeout) in timeouts.withIndex()) {
            val startedAt = System.currentTimeMillis()
            var attemptReason = "request_not_completed"
            NativeLogger.log(
                applicationContext,
                "HijriSyncWorker: SOURCE_REQUEST_STARTED source=$sourceHost attempt=${index + 1}/${timeouts.size} timeoutMs=$timeout startedAt=${Date(startedAt).toInstant()}",
            )
            var connection: HttpURLConnection? = null
            try {
                connection = URL(url).openConnection() as HttpURLConnection
                connection.requestMethod = "GET"
                connection.connectTimeout = timeout
                connection.readTimeout = timeout
                connection.setRequestProperty("Accept", "application/json,text/html,*/*")
                val statusCode = connection.responseCode
                if (statusCode == HttpURLConnection.HTTP_OK) {
                    val body = connection.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
                    NativeLogger.log(
                        applicationContext,
                        "HijriSyncWorker: SOURCE_REQUEST_FINISHED source=$sourceHost attempt=${index + 1} outcome=success httpStatus=$statusCode responseBytes=${body.toByteArray(Charsets.UTF_8).size} durationMs=${System.currentTimeMillis() - startedAt}",
                    )
                    return body
                }
                attemptReason = "http_status_$statusCode"
                if (statusCode in 400..499) {
                    NativeLogger.log(
                        applicationContext,
                        "HijriSyncWorker: SOURCE_REQUEST_FAILED source=$sourceHost attempt=${index + 1} reason=$attemptReason durationMs=${System.currentTimeMillis() - startedAt}",
                    )
                    return null
                }
            } catch (error: Exception) {
                // WorkManager retries this job with exponential backoff.
                attemptReason = "exception_${error.javaClass.simpleName}"
            } finally {
                connection?.disconnect()
            }
            NativeLogger.log(
                applicationContext,
                "HijriSyncWorker: SOURCE_REQUEST_FAILED source=$sourceHost attempt=${index + 1} reason=$attemptReason durationMs=${System.currentTimeMillis() - startedAt}",
            )
            if (index + 1 < timeouts.size) {
                NativeLogger.log(
                    applicationContext,
                    "HijriSyncWorker: SOURCE_RETRY_SCHEDULED source=$sourceHost nextAttempt=${index + 2} delayMs=1500 reason=$attemptReason",
                )
                try { Thread.sleep(1_500) } catch (_: InterruptedException) { Thread.currentThread().interrupt() }
            }
        }
        return null
    }

    private fun findDateInJson(value: Any?): HijriDate? {
        when (value) {
            is String -> return parseDate(value)
            is JSONObject -> {
                val keys = value.keys()
                while (keys.hasNext()) {
                    val found = findDateInJson(value.opt(keys.next()))
                    if (found != null) return found
                }
            }
            is JSONArray -> {
                for (index in 0 until value.length()) {
                    val found = findDateInJson(value.opt(index))
                    if (found != null) return found
                }
            }
        }
        return null
    }

    private fun parseDate(raw: String): HijriDate? {
        val normalized = normalize(raw)
        val match = Regex("(\\d{1,2})\\s+(.+?)\\s+(\\d{4})").find(normalized) ?: return null
        val day = match.groupValues[1].toIntOrNull() ?: return null
        val monthText = match.groupValues[2]
        val year = match.groupValues[3].toIntOrNull() ?: return null
        val month = monthFromName(monthText) ?: return null
        if (day !in 1..30 || month !in 1..12 || year !in 1300..1700) return null
        return HijriDate(day, month, year)
    }

    private fun normalize(raw: String): String {
        val out = StringBuilder(raw.length)
        raw.forEach { char ->
            when (char) {
                '٠', '۰' -> out.append('0')
                '١', '۱' -> out.append('1')
                '٢', '۲' -> out.append('2')
                '٣', '۳' -> out.append('3')
                '٤', '۴' -> out.append('4')
                '٥', '۵' -> out.append('5')
                '٦', '۶' -> out.append('6')
                '٧', '۷' -> out.append('7')
                '٨', '۸' -> out.append('8')
                '٩', '۹' -> out.append('9')
                'ـ' -> Unit
                else -> if (Character.getType(char) != Character.NON_SPACING_MARK.toInt()) out.append(char)
            }
        }
        return out.toString()
            .replace('أ', 'ا').replace('إ', 'ا').replace('آ', 'ا').replace('ى', 'ي')
            .replace("’", "'").lowercase(Locale.ROOT).replace(Regex("\\s+"), " ").trim()
    }

    private fun monthFromName(value: String): Int? = when {
        value.contains("muharram") || value.contains("محرم") -> 1
        value.contains("safar") || value.contains("صفر") -> 2
        value.contains("rabi") || value.contains("ربيع") -> when {
            value.contains("awwal") || value.contains("awal") || value.contains("اول") -> 3
            value.contains("thani") || value.contains("akhir") || value.contains("ثان") || value.contains("اخر") -> 4
            else -> null
        }
        value.contains("jumada") || value.contains("جماد") -> when {
            value.contains("thani") || value.contains("akhir") || value.contains("ثان") || value.contains("اخر") -> 6
            value.contains("awwal") || value.contains("awal") || value.contains("اول") -> 5
            else -> null
        }
        value.contains("rajab") || value.contains("رجب") -> 7
        value.contains("shaban") || value.contains("شعبان") -> 8
        value.contains("ramadan") || value.contains("رمضان") -> 9
        value.contains("shawwal") || value.contains("شوال") -> 10
        value.contains("qidah") || value.contains("qadah") || value.contains("قعد") -> 11
        value.contains("hijjah") || value.contains("hijja") || value.contains("حج") -> 12
        else -> null
    }

    private fun resolveOffset(authority: HijriDate, civilDate: Date): Int? {
        for (offset in -3..3) {
            if (hijriAt(civilDate, offset).sameAs(authority)) return offset
        }
        return null
    }

    private fun hijriAt(civilDate: Date, offset: Int): HijriDate {
        val calendar = Calendar.getInstance().apply {
            time = civilDate
            set(Calendar.HOUR_OF_DAY, 12)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
            add(Calendar.DAY_OF_YEAR, offset)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            val islamic = android.icu.util.IslamicCalendar(
                android.icu.util.TimeZone.getDefault(),
                Locale("ar", "EG"),
            )
            islamic.setCalculationType(android.icu.util.IslamicCalendar.CalculationType.ISLAMIC_UMALQURA)
            islamic.setTimeInMillis(calendar.timeInMillis)
            return HijriDate(
                islamic.get(android.icu.util.Calendar.DAY_OF_MONTH),
                islamic.get(android.icu.util.Calendar.MONTH) + 1,
                islamic.get(android.icu.util.Calendar.YEAR),
            )
        }
        return tabularHijri(calendar.get(Calendar.YEAR), calendar.get(Calendar.MONTH) + 1, calendar.get(Calendar.DAY_OF_MONTH))
    }

    private fun tabularHijri(year: Int, month: Int, day: Int): HijriDate {
        var civilYear = year
        var civilMonth = month
        if (civilMonth < 3) { civilYear -= 1; civilMonth += 12 }
        val a = floor(civilYear / 100.0)
        val b = 2 - a + floor(a / 4.0)
        val jd = floor(365.25 * (civilYear + 4716)) + floor(30.6001 * (civilMonth + 1)) + day + b - 1524.5
        val z = jd + 0.5
        val cycle = floor((z - 1948439.5) / 10631.0)
        val remainder = z - 1948439.5 - cycle * 10631.0
        val j = floor((remainder - 0.12) / 354.3666)
        val rest = remainder - floor(j * 354.3666 + 0.5)
        val hijriYear = (cycle * 30 + j + 1).toInt()
        var hijriMonth = floor((rest + 28.5001) / 29.5).toInt()
        if (hijriMonth == 13) hijriMonth = 12
        var hijriDay = (rest - floor(hijriMonth * 29.5 - 28.999)).toInt()
        if (hijriDay <= 0) hijriDay = 1
        if (hijriDay > 30) hijriDay = 30
        return HijriDate(hijriDay, hijriMonth, hijriYear)
    }

    /** End of the Hijri month (day 29/30 today, or yesterday was day 29
     * and today is unresolved) with no verified Dar value: warn the user
     * once per civil day that the month boundary is unconfirmed. */
    private fun maybeNotifyMonthEndFailure(
        prefs: android.content.SharedPreferences,
        todayKey: String,
        todayHijriDay: Int?,
        yesterdayHijriDay: Int?,
    ) {
        val monthEndRisk = (todayHijriDay ?: 0) >= 29 || (yesterdayHijriDay ?: 0) >= 29
        if (!monthEndRisk) return
        if (prefs.getString(key(KEY_MONTH_END_NOTICE_DAY), null) == todayKey) {
            NativeLogger.logEvent(
                applicationContext,
                "hijri_month_end_notice_suppressed",
                mapOf("civilDate" to todayKey, "reason" to "already_notified_today"),
            )
            return
        }
        NativeLogger.logEvent(
            applicationContext,
            "hijri_month_end_notice_due",
            mapOf(
                "civilDate" to todayKey,
                "todayHijriDay" to (todayHijriDay ?: -1),
                "yesterdayHijriDay" to (yesterdayHijriDay ?: -1),
                "reason" to "month_end_dar_not_verified",
            ),
        )
        val posted = showSystemNotification(
            title = "تعذّر تأكيد نهاية الشهر الهجري",
            body = "لسه مقدرناش نتحقق من تاريخ دار الإفتاء لليوم، فنهاية الشهر الهجري غير مؤكدة. هنحاول تاني تلقائيًا كل ساعة، والتاريخ المعروض حاليًا من جدول الهيئة.",
            payload = "home",
            notificationId = MONTH_END_NOTIFICATION_ID,
        )
        if (posted) {
            prefs.edit().putString(key(KEY_MONTH_END_NOTICE_DAY), todayKey).apply()
        } else {
            NativeLogger.logEvent(
                applicationContext, "hijri_month_end_notice_not_marked",
                mapOf("civilDate" to todayKey, "reason" to "post_failed_or_skipped"),
            )
        }
    }

    private fun showCorrectionNotification(
        prefs: android.content.SharedPreferences,
        date: HijriDate,
        todayKey: String,
        source: String,
    ) {
        val correctionKey = "$todayKey:${date.day}-${date.month}-${date.year}"
        val preferenceKey = key(KEY_LAST_NOTIFIED_CORRECTION)
        if (prefs.getString(preferenceKey, null) == correctionKey) {
            NativeLogger.logEvent(
                applicationContext,
                "notification_skipped",
                mapOf(
                    "notificationId" to CORRECTION_NOTIFICATION_ID,
                    "type" to "hijri_correction",
                    "reason" to "already_notified_same_correction",
                    "source" to source,
                ),
            )
            return
        }
        val body = when (source) {
            "user_confirmation" -> "تم تحديث التاريخ الهجري إلى ${date.day}/${date.month}/${date.year} هـ وفق التأكيد اليدوي المحفوظ."
            "dar_alifta" -> "تم تحديث التاريخ الهجري إلى ${date.day}/${date.month}/${date.year} هـ وفق دار الإفتاء المصرية."
            else -> "تم تحديث التاريخ الهجري إلى ${date.day}/${date.month}/${date.year} هـ وفق جدول هيئة المساحة السنوي."
        }
        val posted = showSystemNotification(
            title = "تم تحديث التاريخ الهجري",
            body = body,
            payload = "home",
            notificationId = CORRECTION_NOTIFICATION_ID,
        )
        if (posted) {
            prefs.edit().putString(preferenceKey, correctionKey).apply()
        } else {
            NativeLogger.logEvent(
                applicationContext, "hijri_correction_notification_not_marked",
                mapOf("reason" to "post_failed_or_skipped", "source" to source),
            )
        }
    }

    private fun showSystemNotification(title: String, body: String, payload: String, notificationId: Int): Boolean {
        val manager = applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
        if (manager == null) {
            NativeLogger.logEvent(applicationContext, "notification_skipped", mapOf("alarmId" to notificationId, "type" to NotificationLogPolicy.typeFor(notificationId, payload, title), "reason" to "notification_manager_unavailable"))
            return false
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(applicationContext, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            NativeLogger.logEvent(applicationContext, "notification_skipped", mapOf("alarmId" to notificationId, "type" to NotificationLogPolicy.typeFor(notificationId, payload, title), "reason" to "post_notifications_permission_denied"))
            return false
        }
        val channelId = "egyptian_hijri_sync_v2"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(channelId, "تحديث التاريخ الهجري", NotificationManager.IMPORTANCE_DEFAULT).apply {
                    description = "تنبيهات تصحيح أو تعذر تحديث التاريخ الهجري المصري"
                    enableVibration(true)
                    vibrationPattern =
                        AudioVibrationManager.GENTLE_VIBRATION_PATTERN
                },
            )
        }
        val openIntent = Intent(applicationContext, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("from_notification", true)
            putExtra("target_page", payload)
            putExtra("payload", payload)
        }
        val contentIntent = PendingIntent.getActivity(
            applicationContext,
            CONTENT_INTENT_REQUEST,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val notification: Notification = NotificationCompat.Builder(applicationContext, channelId)
            .setSmallIcon(R.drawable.ic_stat_hijri)
            // Metallic-gold accent (#C9A84C), same as every other app
            // notification: tints the shade header icon/app name. No
            // setColorized(true) — this is an ordinary (non-foreground-
            // service, non-media) notification, so Android would ignore
            // the coloring or tint the whole shade card background; the
            // status-bar glyph stays system monochrome. See
            // PrayerNotificationService.NOTIFICATION_GOLD.
            .setColor(PrayerNotificationService.NOTIFICATION_GOLD)
            .setLargeIcon(
                BitmapDecode.decodeResourceFullQuality(
                    applicationContext.resources,
                    R.drawable.ic_hijri,
                ),
            )
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setContentIntent(contentIntent)
            .setAutoCancel(true)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .build()
        return try {
            val notificationsEnabled = manager.areNotificationsEnabled()
            if (!notificationsEnabled) {
                NativeLogger.logEvent(applicationContext, "notification_suppressed", mapOf("alarmId" to notificationId, "type" to NotificationLogPolicy.typeFor(notificationId, payload, title), "reason" to "notifications_disabled"))
                return false
            }
            val replaced = Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                manager.activeNotifications.any { it.id == notificationId }
            manager.notify(notificationId, notification)
            NativeLogger.logEvent(
                applicationContext,
                if (replaced) "notification_replaced" else "notification_posted",
                mapOf(
                    "notificationId" to notificationId,
                    "type" to NotificationLogPolicy.typeFor(notificationId, payload, title),
                    "channel" to channelId,
                    "reason" to "hijri_sync",
                    "notificationsEnabled" to true,
                ),
            )
            true
        } catch (e: Exception) {
            NativeLogger.logFailure(applicationContext, "notification_post_failed", e, mapOf("alarmId" to notificationId, "type" to NotificationLogPolicy.typeFor(notificationId, payload, title)))
            false
        }
    }

    private fun updateNativeDateAndWidgets() {
        val prefs = applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val date = readStoredDate(prefs)
        if (date == null) {
            NativeLogger.logEvent(applicationContext, "hijri_widget_update_skipped", mapOf("reason" to "stored_date_missing"))
            return
        }
        prefs.edit().putLong(key("current_hijri_day"), date.day.toLong()).apply()
        try { NativeHijriHelper.updateNativeHijriDate(applicationContext) } catch (e: Exception) {
            NativeLogger.logFailure(applicationContext, "hijri_native_date_update_failed", e)
        }
        val widgetManager = android.appwidget.AppWidgetManager.getInstance(applicationContext)
        listOf(
            PrayerWidgetProvider::class.java,
            PrayerWidgetLargeProvider::class.java,
            PrayerWidgetWideProvider::class.java,
            TasbihWidgetProvider::class.java,
            DhikrWidgetProvider::class.java,
        ).forEach { provider ->
            val ids = widgetManager.getAppWidgetIds(android.content.ComponentName(applicationContext, provider))
            if (ids.isEmpty()) {
                NativeLogger.logEvent(applicationContext, "widget_update_skipped", mapOf("provider" to provider.simpleName, "reason" to "no_widget_ids", "trigger" to "hijri_sync"))
            } else try {
                applicationContext.sendBroadcast(Intent(applicationContext, provider).apply {
                    action = android.appwidget.AppWidgetManager.ACTION_APPWIDGET_UPDATE
                    putExtra(android.appwidget.AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
                })
                NativeLogger.logEvent(applicationContext, "widget_update_requested", mapOf("provider" to provider.simpleName, "count" to ids.size, "trigger" to "hijri_sync"))
            } catch (e: Exception) {
                NativeLogger.logFailure(applicationContext, "widget_update_request_failed", e, mapOf("provider" to provider.simpleName, "count" to ids.size, "trigger" to "hijri_sync"))
            }
        }
    }

    private fun readStoredDate(prefs: android.content.SharedPreferences): HijriDate? {
        val day = readInt(prefs, key(KEY_OFFICIAL_DAY)) ?: return null
        val month = readInt(prefs, key(KEY_OFFICIAL_MONTH)) ?: return null
        val year = readInt(prefs, key(KEY_OFFICIAL_YEAR)) ?: return null
        if (day !in 1..30 || month !in 1..12 || year !in 1300..1700) return null
        return HijriDate(day, month, year)
    }

    private fun readInt(prefs: android.content.SharedPreferences, preference: String): Int? = when (val value = prefs.all[preference]) {
        is Int -> value
        is Long -> value.toInt()
        is String -> value.toIntOrNull()
        else -> null
    }

    companion object {
        const val INPUT_REASON = "hijri_sync_reason"
        private const val PREFS_NAME = "FlutterSharedPreferences"
        private const val KEY_SYSTEM = "flutter.hijri_system"
        private const val KEY_LOCAL_OFFSET = "local_hijri_offset"
        private const val KEY_LAST_FETCH = "local_hijri_last_fetch"
        private const val KEY_LAST_ATTEMPT = "local_hijri_last_attempt_at"
        private const val KEY_LAST_ATTEMPT_ONLINE = "local_hijri_last_attempt_online"
        private const val KEY_LOCKED_MONTH = "local_hijri_locked_month"
        private const val KEY_LOCKED_YEAR = "local_hijri_locked_year"
        private const val KEY_TEMPORARY = "local_hijri_dar_alifta_temporary"
        private const val KEY_LAST_NOTIFIED_CORRECTION = "local_hijri_last_notified_correction"
        private const val KEY_OFFICIAL_DAY = "local_hijri_official_day"
        private const val KEY_OFFICIAL_MONTH = "local_hijri_official_month"
        private const val KEY_OFFICIAL_YEAR = "local_hijri_official_year"
        private const val KEY_ANCHOR_DATE = "local_hijri_anchor_civil_date"
        private const val KEY_DATE_SOURCE = "local_hijri_date_source"
        private const val KEY_NATIVE_RESCHEDULE = "local_hijri_native_reschedule_required"
        // Hourly Dar re-checks (Yousef, Dec 30 2026): the throttle only
        // spaces attempts to just under an hour, never a whole day.
        private const val RETRY_THROTTLE_MS = 55L * 60L * 1000L
        private const val KEY_DAR_VERIFIED_DAY = "local_hijri_dar_verified_day"
        private const val KEY_MONTH_END_NOTICE_DAY = "local_hijri_month_end_notice_day"
        private const val MONTH_END_NOTIFICATION_ID = 29133
        private const val CORRECTION_NOTIFICATION_ID = 29131
        private const val CONTENT_INTENT_REQUEST = 29132
        private const val DAR_ALIFTA_URL = "https://di107.dar-alifta.org/api/HijriDate?langID=2"
        private const val KEY_USER_CONFIRMATION = "egyptian_hijri_user_confirmation_v1"
        private const val KEY_EGYPTIAN_SYNC_STATE = "egyptian_hijri_sync_state_v2"

        private fun key(name: String): String = "flutter.$name"
    }
}
