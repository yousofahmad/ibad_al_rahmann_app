package app.ibad_al_rahmann

import android.content.Context
import android.content.SharedPreferences
import com.batoulapps.adhan.*
import com.batoulapps.adhan.data.DateComponents
import java.util.*

object NativePrayerManager {
    // Flutter saves doubles as Long bits sometimes, or as a
    // base64-prefixed String; decode every stored shape safely.
    private fun getSafeDouble(
        prefs: SharedPreferences,
        key: String,
        def: Double,
    ): Double {
        val v = prefs.all[key]
        return when (v) {
            is Double -> v
            is Float -> v.toDouble()
            is Long -> Double.fromBits(v)
            is Int -> v.toDouble()
            is String -> {
                val doublePrefix = "VGhpcyBpcyB0aGUgcHJlZml4IGZvciBEb3VibGUu"
                if (v.startsWith(doublePrefix)) {
                    v.removePrefix(doublePrefix).toDoubleOrNull() ?: def
                } else {
                    v.toDoubleOrNull() ?: def
                }
            }
            else -> def
        }
    }

    fun calculatePrayerTimes(context: Context, date: Date = Date()): PrayerTimes? {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        
        fun getSafeDouble(key: String, def: Double): Double =
            getSafeDouble(prefs, key, def)

        var lat = getSafeDouble("flutter.latitude", 0.0)
        if (lat == 0.0) lat = getSafeDouble("flutter.last_lat", 0.0)
        
        var lng = getSafeDouble("flutter.longitude", 0.0)
        if (lng == 0.0) lng = getSafeDouble("flutter.last_lng", 0.0)

        
        // Strictly use saved coordinates, never attempt to 'search' for location here.
        if (lat == 0.0 && lng == 0.0) {
            NativeLogger.logEvent(context, "prayer_calc_unavailable", mapOf("reason" to "no_coordinates"))
            return null
        }

        val methodStr = (prefs.getString("flutter.calculation_method", "egypt") ?: "egypt")
            .trim().uppercase(Locale.ROOT)
        val methodName = when (methodStr) {
            "MAKKAH", "UMMAL_QURA", "UMMALQURA", "UMM_AL_QURA" -> "UMM_AL_QURA"
            "MWL", "MUSLIM_WORLD_LEAGUE" -> "MUSLIM_WORLD_LEAGUE"
            "ISNA", "NORTH_AMERICA" -> "NORTH_AMERICA"
            "MOONSIGHTING", "MOON_SIGHTING_COMMITTEE" -> "MOON_SIGHTING_COMMITTEE"
            "KARACHI", "KUWAIT", "QATAR", "SINGAPORE", "DUBAI", "TURKEY", "TEHRAN" -> methodStr
            else -> "EGYPTIAN"
        }
        val params = try {
            CalculationMethod.valueOf(methodName).parameters
        } catch (e: IllegalArgumentException) {
            // Let NativePrayerScheduler use Flutter's effective 30-day cache;
            // silently substituting Egyptian timings would be incorrect.
            NativeLogger.logFailure(context, "prayer_calc_unavailable", e, mapOf("reason" to "unknown_method", "method" to methodName))
            return null
        }

        val madhabStr = prefs.getString("flutter.madhab", "SHAFI") ?: "SHAFI"
        params.madhab = if (madhabStr.trim().equals("HANAFI", ignoreCase = true)) Madhab.HANAFI else Madhab.SHAFI

        fun getSafeInt(key: String, default: Int): Int {
            return when (val v = prefs.all[key]) {
                is Long   -> v.toInt()
                is Int    -> v
                is Float  -> v.toInt()
                is String -> v.toIntOrNull() ?: default
                else      -> default
            }
        }

        params.adjustments.fajr = getSafeInt("flutter.offset_Fajr", 0)
        params.adjustments.sunrise = getSafeInt("flutter.offset_Sunrise", 0)
        // Jumuah adjustment: the prayer-alarms UI offers a separate
        // تعديل الوقت for الجمعة (adjust_Jumuah, mirrored to
        // flutter.offset_Jumuah by Dart), but nothing applied it —
        // Friday Dhuhr always used the Dhuhr adjustment. On a
        // Friday date the Dhuhr adjustment IS the Jumuah one,
        // exactly as Dart's getPrayerTimes* compute it, so the
        // displayed and armed epochs agree. Non-Friday identical.
        val isFriday = Calendar.getInstance().apply { time = date }
            .get(Calendar.DAY_OF_WEEK) == Calendar.FRIDAY
        params.adjustments.dhuhr = if (isFriday) {
            getSafeInt("flutter.offset_Jumuah", 0)
        } else {
            getSafeInt("flutter.offset_Dhuhr", 0)
        }
        params.adjustments.asr = getSafeInt("flutter.offset_Asr", 0)
        params.adjustments.maghrib = getSafeInt("flutter.offset_Maghrib", 0)
        params.adjustments.isha = getSafeInt("flutter.offset_Isha", 0)

        val coordinates = Coordinates(lat, lng)
        val components = DateComponents.from(date)
        val baseTimes = PrayerTimes(coordinates, components, params)

        // The UI option is a Ramadan-only Isha time: Maghrib + N minutes.
        // Convert that absolute target into Adhan's relative Isha adjustment.
        val ramadanDelay = getSafeInt("flutter.ramadan_isha_delay", 0)
        if (ramadanDelay > 0 && isRamadan(context, date)) {
            val desiredIsha = baseTimes.maghrib.time + ramadanDelay * 60_000L
            params.adjustments.isha +=
                ((desiredIsha - baseTimes.isha.time) / 60_000L).toInt()
            return PrayerTimes(coordinates, components, params)
        }
        return baseTimes
    }

    private fun isRamadan(context: Context, date: Date): Boolean {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val isEgyptian = prefs.getString("flutter.hijri_system", "umm_alqura") == "egyptian"
        // Isha belongs to the Islamic night of the following fasting date.
        val nightDate = Calendar.getInstance().apply {
            time = date
            add(Calendar.DAY_OF_YEAR, 1)
        }.time
        val key = "flutter.notification_hijri_" +
            java.text.SimpleDateFormat("yyyy-MM-dd", Locale.US).format(nightDate)
        // The snapshot already includes the selected source and manual offsets.
        val month = prefs.getString(key, null)?.split(',')?.getOrNull(1)?.toIntOrNull()
        if (month != null && month in 1..12) return month == 9
        // Egyptian mode is strict: missing official data is not Umm al-Qura.
        if (isEgyptian) {
            val todayKey = "flutter.notification_hijri_" +
                java.text.SimpleDateFormat("yyyy-MM-dd", Locale.US).format(date)
            val today = prefs.getString(todayKey, null)?.split(',')
            val day = today?.getOrNull(0)?.toIntOrNull()
            return today?.getOrNull(1)?.toIntOrNull() == 9 && day != null && day in 1..28
        }
        if (android.os.Build.VERSION.SDK_INT < android.os.Build.VERSION_CODES.N) return false
        return try {
            val calendar = android.icu.util.IslamicCalendar()
            calendar.calculationType =
                android.icu.util.IslamicCalendar.CalculationType.ISLAMIC_UMALQURA
            fun integer(key: String): Int = when (val value = prefs.all[key]) {
                is Number -> value.toInt()
                is String -> value.toIntOrNull() ?: 0
                else -> 0
            }
            val libraryOffset = if (prefs.contains("flutter.hijri_offset_manual") || prefs.contains("flutter.hijri_local_delta")) {
                integer("flutter.hijri_offset_manual") + integer("flutter.hijri_local_delta") + integer("flutter.global_hijri_offset")
            } else integer("flutter.hijri_offset")
            val adjusted = Calendar.getInstance().apply {
                time = nightDate
                add(Calendar.DAY_OF_YEAR, libraryOffset + integer("flutter.manual_day_adjustment"))
            }
            calendar.time = adjusted.time
            calendar.get(android.icu.util.IslamicCalendar.MONTH) + 1 == 9
        } catch (_: Exception) {
            false
        }
    }

    fun getHijriDate(context: Context, date: Date = Date()): String {
        return HijriCalendarHelper.getArabicDate(context, date)
    }

    fun generateThirtyDayCache(context: Context) {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        // Flutter encodes doubles as prefixed strings; the raw
        // toString parse always failed and the cache never
        // regenerated (stale-location epochs). Use the decoder.
        val lat = getSafeDouble(prefs, "flutter.latitude", 0.0)
        val lng = getSafeDouble(prefs, "flutter.longitude", 0.0)
        
        if (lat == 0.0 && lng == 0.0) {
            NativeLogger.logEvent(context, "thirty_day_cache_skipped", mapOf("reason" to "no_coordinates"))
            return
        }

        val jsonResult = org.json.JSONObject()
        val sdf = java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US)
        val timeFmt = java.text.SimpleDateFormat("hh:mm a", java.util.Locale("ar"))
        
        val calendar = java.util.Calendar.getInstance()
        
        var writtenDays = 0
        var missingDays = 0
        // Calculate for 30 days starting from today
        for (i in 0..30) {
            val date = calendar.time
            val prayerTimes = calculatePrayerTimes(context, date)
            
            if (prayerTimes != null) {
                val dayObj = org.json.JSONObject()
                dayObj.put("f", prayerTimes.fajr.time)
                dayObj.put("s", prayerTimes.sunrise.time)
                dayObj.put("d", prayerTimes.dhuhr.time)
                dayObj.put("a", prayerTimes.asr.time)
                dayObj.put("m", prayerTimes.maghrib.time)
                dayObj.put("i", prayerTimes.isha.time)
                
                dayObj.put("f_str", timeFmt.format(prayerTimes.fajr))
                dayObj.put("s_str", timeFmt.format(prayerTimes.sunrise))
                dayObj.put("d_str", timeFmt.format(prayerTimes.dhuhr))
                dayObj.put("a_str", timeFmt.format(prayerTimes.asr))
                dayObj.put("m_str", timeFmt.format(prayerTimes.maghrib))
                dayObj.put("i_str", timeFmt.format(prayerTimes.isha))
                
                jsonResult.put(sdf.format(date), dayObj)
                writtenDays++
            } else {
                missingDays++
            }
            calendar.add(java.util.Calendar.DAY_OF_YEAR, 1)
        }
        
        val groupPrefs = context.getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)
        groupPrefs.edit().putString("prayer_times_30d", jsonResult.toString()).apply()
        NativeLogger.logEvent(
            context, "thirty_day_cache_written",
            mapOf("days" to writtenDays, "missingDays" to missingDays),
        )
        
        // Immediately patch today's data so widgets update right away
        PrayerDataPatcher.patchTodayEpochsFrom30d(context)
    }
}

object HijriCalendarHelper {
    fun getHijriDateComponents(context: Context, date: Date): Triple<Int, Int, Int>? {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)

        if (prefs.getString("flutter.hijri_system", "umm_alqura") == "egyptian") {
            val civilDate = java.text.SimpleDateFormat("yyyy-MM-dd", Locale.US).apply {
                timeZone = TimeZone.getTimeZone("Africa/Cairo")
            }.format(date)
            val source = prefs.getString("flutter.local_hijri_confirmed_source_$civilDate", null)
            if (source != "survey_authority_annual_calendar" &&
                source != "both_authorities" &&
                source != "manual" &&
                source != "user_confirmation"
            ) return null
            return parseEgyptianHijriSnapshot(
                prefs.getString("flutter.notification_hijri_$civilDate", null),
            )
        }
        
        fun parseOffset(key: String): Int {
            val raw = prefs.all[key]
            return when (raw) {
                is Long -> raw.toInt()
                is Int -> raw
                is Double -> raw.toInt()
                is String -> raw.toIntOrNull() ?: 0
                else -> 0
            }
        }

        var manualOffset = parseOffset("flutter.hijri_offset_manual")
        val storedMonth = parseOffset("flutter.hijri_offset_month")
        val localDelta = parseOffset("flutter.hijri_local_delta")
        val generalOffset = parseOffset("flutter.hijri_offset")
        
        // --- NEW LOGIC FOR PHASE 9.4 ---
        // HijriSourceService saves local_hijri_offset via CacheHelper (which prefixes it with flutter.)
        // It also has manual_day_adjustment (from Phase 1d if implemented)
        val sourceOffset = parseOffset("flutter.local_hijri_offset")
        val manualDayAdjustment = parseOffset("flutter.manual_day_adjustment")
        
        // Auto-reset manual offset if the month has rolled over
        if (storedMonth > 0 && android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.N) {
            try {
                val tempIcu = android.icu.util.IslamicCalendar()
                tempIcu.calculationType = android.icu.util.IslamicCalendar.CalculationType.ISLAMIC_UMALQURA
                tempIcu.time = date
                val curHMonth = tempIcu.get(android.icu.util.IslamicCalendar.MONTH) + 1
                if (curHMonth != storedMonth) {
                    manualOffset = 0
                }
            } catch (_: Exception) {}
        }

        val libraryOffset = if (
            prefs.contains("flutter.hijri_offset_manual") ||
            prefs.contains("flutter.hijri_local_delta")
        ) {
            manualOffset + localDelta + parseOffset("flutter.global_hijri_offset")
        } else {
            generalOffset
        }
        val totalOffset = libraryOffset + manualDayAdjustment
        
        val adjustedCal = Calendar.getInstance()
        adjustedCal.time = date
        adjustedCal.add(Calendar.DAY_OF_YEAR, totalOffset)

        // في الشريعة الإسلامية يبدأ اليوم الجديد مع أذان المغرب (الغروب)
        try {
            val prayerTimes = NativePrayerManager.calculatePrayerTimes(context, date)
            if (prayerTimes != null && date.after(prayerTimes.maghrib)) {
                adjustedCal.add(Calendar.DAY_OF_YEAR, 1)
            }
        } catch (_: Exception) {}

        val adjustedDate = adjustedCal.time

        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.N) {
            try {
                val icuCal = android.icu.util.IslamicCalendar()
                icuCal.calculationType = android.icu.util.IslamicCalendar.CalculationType.ISLAMIC_UMALQURA
                icuCal.time = adjustedDate
                val hDay = icuCal.get(android.icu.util.IslamicCalendar.DAY_OF_MONTH)
                val hMonth = icuCal.get(android.icu.util.IslamicCalendar.MONTH) + 1
                val hYear = icuCal.get(android.icu.util.IslamicCalendar.YEAR)
                if (hDay in 1..30 && hMonth in 1..12 && hYear > 1400) {
                    return Triple(hDay, hMonth, hYear)
                }
            } catch (_: Exception) {}
        }

        val cal = Calendar.getInstance()
        cal.time = adjustedDate
        
        val day = cal.get(Calendar.DAY_OF_MONTH)
        var month = cal.get(Calendar.MONTH) + 1
        var year = cal.get(Calendar.YEAR)

        var m = month
        var y = year
        if (m < 3) {
            y -= 1
            m += 12
        }

        val a = Math.floor(y / 100.0).toInt()
        val b = 2 - a + Math.floor(a / 4.0).toInt()
        
        val jd = Math.floor(365.25 * (y + 4716)) + Math.floor(30.6001 * (m + 1)) + day + b - 1524.5

        val z = jd + 0.5
        val cyc = Math.floor((z - 1948439.5) / 10631.0).toInt()
        val rem = z - 1948439.5 - cyc * 10631.0
        
        val j = Math.floor((rem - 0.12) / 354.3666).toInt()
        val res = rem - Math.floor(j * 354.3666 + 0.5)
        
        var hYear = cyc * 30 + j + 1
        var hMonth = Math.floor((res + 28.5001) / 29.5).toInt()
        if (hMonth == 13) hMonth = 12
        
        var hDay = (res - Math.floor(hMonth * 29.5 - 28.999)).toInt()
        if (hDay <= 0) hDay = 1
        if (hDay > 30) hDay = 30

        if (hMonth <= 0) {
            hMonth = 12
            hYear -= 1
            hDay = 30
        }

        return Triple(hDay, hMonth, hYear)
    }

    internal fun parseEgyptianHijriSnapshot(raw: String?): Triple<Int, Int, Int>? {
        val values = raw?.split(',') ?: return null
        if (values.size != 3) return null
        val day = values[0].toIntOrNull() ?: return null
        val month = values[1].toIntOrNull() ?: return null
        val year = values[2].toIntOrNull() ?: return null
        if (day !in 1..30 || month !in 1..12 || year !in 1..9999) return null
        return Triple(day, month, year)
    }

    fun getArabicDate(context: Context, date: Date): String {
        try {
            val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val gDateStr = java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.ENGLISH).apply {
                timeZone = TimeZone.getTimeZone("Africa/Cairo")
            }.format(date)

            val monthsAr = arrayOf(
                "محرم", "صفر", "ربيع الأول", "ربيع الثاني", "جمادى الأولى", "جمادى الآخرة",
                "رجب", "شعبان", "رمضان", "شوال", "ذو القعدة", "ذو الحجة"
            )
            if (prefs.getString("flutter.hijri_system", "umm_alqura") == "egyptian") {
                val components = getHijriDateComponents(context, date)
                    ?: return "التاريخ الرسمي غير متاح"
                val (hDay, hMonth, hYear) = components
                return toArabicDigits("$hDay ${monthsAr[hMonth - 1]} $hYear هـ")
            }

            val flutterHijri = prefs.getString("flutter.shared_hijri_date_$gDateStr", null) ?: prefs.getString("flutter.shared_hijri_date", null)
            
            // Only use shared_hijri_date if we are asking for today's date, or if we have exact match
            val isToday = gDateStr == java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.ENGLISH).format(Date())
            val matchedHijri = prefs.getString("flutter.shared_hijri_date_$gDateStr", null)
            
            if (!matchedHijri.isNullOrEmpty()) {
                return toArabicDigits(matchedHijri)
            } else if (isToday && !flutterHijri.isNullOrEmpty()) {
                return toArabicDigits(flutterHijri)
            }

            val components = getHijriDateComponents(context, date)
                ?: return "التاريخ الهجري غير متاح"
            val (hDay, hMonth, hYear) = components
            
            val monthName = if (hMonth in 1..12) monthsAr[hMonth - 1] else "شهر"
            
            return toArabicDigits("$hDay $monthName $hYear هـ")
        } catch (e: Exception) {
            return "التاريخ الهجري"
        }
    }

    private fun toArabicDigits(input: String): String {
        val english = arrayOf("0", "1", "2", "3", "4", "5", "6", "7", "8", "9")
        val arabic = arrayOf("٠", "١", "٢", "٣", "٤", "٥", "٦", "٧", "٨", "٩")
        var result = input
        for (i in english.indices) result = result.replace(english[i], arabic[i])
        return result
    }
}
