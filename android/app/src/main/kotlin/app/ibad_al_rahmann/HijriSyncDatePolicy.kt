package app.ibad_al_rahmann

import org.json.JSONObject
import java.time.LocalDate
import java.time.temporal.ChronoUnit

internal data class HijriDate(val day: Int, val month: Int, val year: Int) {
    fun sameAs(other: HijriDate): Boolean =
        day == other.day && month == other.month && year == other.year
}

internal object HijriSyncDatePolicy {
    internal data class Selection(val date: HijriDate, val source: String)

    /** Dar Al-Ifta is PRIMARY (Yousef, 2026-11-29): user confirmation >
     * fresh Dar value for today > active Dar correction (advanced by civil
     * days, capped at day 29) > Survey Authority row. */
    fun select(
        userConfirmed: HijriDate?,
        dar: HijriDate?,
        surveyAuthority: HijriDate?,
    ): Selection? = when {
        userConfirmed != null -> Selection(userConfirmed, "user_confirmation")
        dar != null -> Selection(dar, "dar_alifta")
        surveyAuthority != null -> Selection(
            surveyAuthority,
            "survey_authority_annual_calendar",
        )
        else -> null
    }

    /** Backwards-compatible selection when no Dar value is available. */
    fun select(userConfirmed: HijriDate?, surveyAuthority: HijriDate?): Selection? =
        select(userConfirmed, null, surveyAuthority)

    /** Today's fresh Dar value as recorded in the v2 state JSON
     * (`darSuccessDay` / `lastDarValue`), or null when it is not for
     * [civilDate] or its provenance is not a Dar Al-Ifta host. */
    fun parseDarToday(stateJson: String?, civilDate: String): HijriDate? = runCatching {
        val state = JSONObject(stateJson ?: return@runCatching null)
        if (state.optString("darSuccessDay") != civilDate) {
            return@runCatching null
        }
        val url = state.optString("lastDarSourceUrl")
        val host = runCatching { java.net.URI(url).host }.getOrNull()
        if (host != "dar-alifta.org" && (host == null || !host.endsWith(".dar-alifta.org"))) {
            return@runCatching null
        }
        if (state.optString("lastDarVerifiedAt").isEmpty()) {
            return@runCatching null
        }
        val row = state.optJSONObject("lastDarValue") ?: return@runCatching null
        parseDate(row.optInt("day", -1), row.optInt("month", -1), row.optInt("year", -1))
    }.getOrNull()

    /** Parse the Dar correction Dart writes into the v2 state JSON
     * (`darCorrection`: anchorCivil + day/month/year + appliedAt + delta)
     * and advance it to [civilDate] by civil days. Never guesses past
     * day 29: without the API we cannot know whether the month has 30
     * days or the next month already started. */
    fun parseDarCorrection(stateJson: String?, civilDate: String): HijriDate? = runCatching {
        val state = JSONObject(stateJson ?: return@runCatching null)
        val correction = state.optJSONObject("darCorrection")
            ?: return@runCatching null
        val anchor = LocalDate.parse(correction.getString("anchorCivil"))
        val civil = LocalDate.parse(civilDate)
        val offset = ChronoUnit.DAYS.between(anchor, civil).toInt()
        if (offset < 0) return@runCatching null
        val day = correction.getInt("day") + offset
        if (day > 29) return@runCatching null
        parseDate(day, correction.getInt("month"), correction.getInt("year"))
    }.getOrNull()

    /** The Hijri month key ("year-month") of the last completed day-29
     * night check, or null when no check has been recorded. */
    fun parseDay29CheckedMonth(stateJson: String?): String? = runCatching {
        val state = JSONObject(stateJson ?: return@runCatching null)
        state.optString("day29CheckedMonth").ifEmpty { null }
    }.getOrNull()

    fun parseAnnualEsaDate(
        stateJson: String?,
        civilDate: String,
        notificationSnapshot: String?,
        notificationSnapshotSource: String?,
    ): HijriDate? {
        val fromAnnualState = runCatching {
            val state = JSONObject(stateJson ?: return@runCatching null)
            if (state.optInt("schemaVersion", -1) != 2) return@runCatching null
            val row = state.optJSONObject("survey")?.optJSONObject(civilDate)
                ?: return@runCatching null
            parseDate(row.optInt("day", -1), row.optInt("month", -1), row.optInt("year", -1))
        }.getOrNull()
        if (fromAnnualState != null) return fromAnnualState
        if (notificationSnapshotSource != "survey_authority_annual_calendar" &&
            notificationSnapshotSource != "both_authorities" &&
            notificationSnapshotSource != "dar_alifta" &&
            notificationSnapshotSource != "dar_alifta_correction"
        ) return null
        return parseNotificationSnapshot(notificationSnapshot)
    }

    fun parseNotificationSnapshot(raw: String?): HijriDate? {
        val values = raw?.split(',') ?: return null
        if (values.size != 3) return null
        return parseDate(
            values[0].trim().toIntOrNull() ?: return null,
            values[1].trim().toIntOrNull() ?: return null,
            values[2].trim().toIntOrNull() ?: return null,
        )
    }

    fun parseUserConfirmation(raw: String?, civilDate: String): HijriDate? = runCatching {
        val confirmation = JSONObject(raw ?: return@runCatching null)
        val anchor = LocalDate.parse(confirmation.getString("anchorDate"))
        val expires = LocalDate.parse(confirmation.getString("expiresOn"))
        val civil = LocalDate.parse(civilDate)
        if (civil.isBefore(anchor) || civil.isAfter(expires)) return@runCatching null

        val anchorDay = confirmation.getInt("day")
        val offset = ChronoUnit.DAYS.between(anchor, civil).toInt()
        val day = anchorDay + offset
        if (offset > 0 && day > 29) return@runCatching null
        parseDate(day, confirmation.getInt("month"), confirmation.getInt("year"))
    }.getOrNull()

    private fun parseDate(day: Int, month: Int, year: Int): HijriDate? =
        if (day in 1..30 && month in 1..12 && year in 1..9999) {
            HijriDate(day, month, year)
        } else {
            null
        }
}
