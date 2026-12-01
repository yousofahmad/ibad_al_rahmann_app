package app.ibad_al_rahmann

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class HijriSyncDatePolicyTest {
    @Test
    fun annualEsaRowIsSelectedWhenDarAlIftaIsUnavailable() {
        val annualState = """{"schemaVersion":2,"survey":{"2026-10-29":{"day":18,"month":5,"year":1448}}}"""
        val esa = HijriSyncDatePolicy.parseAnnualEsaDate(
            annualState,
            "2026-10-29",
            notificationSnapshot = null,
            notificationSnapshotSource = null,
        )

        assertEquals(HijriDate(18, 5, 1448), esa)
        assertEquals("survey_authority_annual_calendar", HijriSyncDatePolicy.select(null, esa)?.source)
    }

    @Test
    fun manualConfirmationWinsAndExpiresAfterItsConfirmedDayTwentyNine() {
        val confirmation = """{"anchorDate":"2026-10-28","day":28,"month":5,"year":1448,"confirmedAt":"2026-10-28T12:00:00Z","expiresOn":"2026-10-29"}"""

        val dayTwentyNine = HijriSyncDatePolicy.parseUserConfirmation(confirmation, "2026-10-29")
        val selection = HijriSyncDatePolicy.select(dayTwentyNine, HijriDate(1, 6, 1448))

        assertEquals(HijriDate(29, 5, 1448), selection?.date)
        assertEquals("user_confirmation", selection?.source)
        assertNull(HijriSyncDatePolicy.parseUserConfirmation(confirmation, "2026-10-30"))
    }

    @Test
    fun dailySnapshotFallbackRequiresAnExplicitEsaSourceMarker() {
        assertNull(
            HijriSyncDatePolicy.parseAnnualEsaDate(
                stateJson = null,
                civilDate = "2026-10-29",
                notificationSnapshot = "18,5,1448",
                notificationSnapshotSource = null,
            ),
        )
        assertEquals(
            HijriDate(18, 5, 1448),
            HijriSyncDatePolicy.parseAnnualEsaDate(
                stateJson = null,
                civilDate = "2026-10-29",
                notificationSnapshot = "18,5,1448",
                notificationSnapshotSource = "survey_authority_annual_calendar",
            ),
        )
        assertNull(
            HijriSyncDatePolicy.parseAnnualEsaDate(
                stateJson = null,
                civilDate = "2026-10-29",
                notificationSnapshot = "18,5,1448",
                notificationSnapshotSource = "manual",
            ),
        )
        assertNull(HijriSyncDatePolicy.parseNotificationSnapshot("31,13,1448"))
        assertNull(HijriSyncDatePolicy.select(null, null))
    }

    @Test
    fun darAlIftaWinsOverSurveyAndCorrectionIsUsedWhenDarIsSilent() {
        val esa = HijriDate(8, 7, 1448)
        val dar = HijriDate(7, 7, 1448)
        val fresh = HijriSyncDatePolicy.select(null, dar, esa)
        assertEquals(HijriDate(7, 7, 1448), fresh?.date)
        assertEquals("dar_alifta", fresh?.source)

        // No fresh Dar value: the recorded correction advances by civil days.
        val correctionJson = """{"schemaVersion":2,"darCorrection":{"anchorCivil":"2026-10-19","day":7,"month":7,"year":1448,"appliedAt":"2026-10-19T12:00:00Z","delta":-1,"source":"dar_alifta"}}"""
        val advanced = HijriSyncDatePolicy.parseDarCorrection(
            correctionJson,
            "2026-10-20",
        )
        assertEquals(HijriDate(8, 7, 1448), advanced)
        val corrected = HijriSyncDatePolicy.select(null, advanced, esa)
        assertEquals(HijriDate(8, 7, 1448), corrected?.date)
        // The worker rewrites the source to dar_alifta_correction when the
        // value came from the correction; the policy returns dar_alifta for
        // any Dar-derived value, so only the date is asserted here.
        assertEquals("dar_alifta", corrected?.source)
    }

    @Test
    fun parseDarCorrectionAdvancesCapsAtTwentyNineAndRejectsBadInput() {
        val state = """{"schemaVersion":2,"darCorrection":{"anchorCivil":"2026-10-19","day":28,"month":7,"year":1448,"appliedAt":"2026-10-19T12:00:00Z","delta":-1,"source":"dar_alifta"}}"""
        assertEquals(
            HijriDate(29, 7, 1448),
            HijriSyncDatePolicy.parseDarCorrection(state, "2026-10-20"),
        )
        // Advancing past day 29 would guess 30 vs 1: refused.
        assertNull(HijriSyncDatePolicy.parseDarCorrection(state, "2026-10-21"))
        // Before the anchor: nothing to advance.
        assertNull(HijriSyncDatePolicy.parseDarCorrection(state, "2026-10-18"))
        assertNull(HijriSyncDatePolicy.parseDarCorrection(null, "2026-10-20"))
        assertNull(
            HijriSyncDatePolicy.parseDarCorrection(
                """{"schemaVersion":2}""",
                "2026-10-20",
            ),
        )
        assertNull(
            HijriSyncDatePolicy.parseDarCorrection(
                """{"darCorrection":{"anchorCivil":"19-10-2026","day":28,"month":7,"year":1448,"appliedAt":"2026-10-19T12:00:00Z","delta":-1}}""",
                "2026-10-20",
            ),
        )
    }

    @Test
    fun parseDarTodayRequiresTodayAndADarAlIftaHost() {
        val state = """{"schemaVersion":2,"darSuccessDay":"2026-10-19","lastDarValue":{"day":7,"month":7,"year":1448},"lastDarSourceUrl":"https://di107.dar-alifta.org/api/HijriDate?langID=1","lastDarVerifiedAt":"2026-10-19T12:00:00Z"}"""
        assertEquals(
            HijriDate(7, 7, 1448),
            HijriSyncDatePolicy.parseDarToday(state, "2026-10-19"),
        )
        // Yesterday's value is not today's.
        assertNull(HijriSyncDatePolicy.parseDarToday(state, "2026-10-20"))
        // Wrong host: not a Dar Al-Ifta reading.
        val wrongHost = state.replace(
            "di107.dar-alifta.org",
            "example.com",
        )
        assertNull(HijriSyncDatePolicy.parseDarToday(wrongHost, "2026-10-19"))
        // Missing verification timestamp.
        val noStamp = """{"schemaVersion":2,"darSuccessDay":"2026-10-19","lastDarValue":{"day":7,"month":7,"year":1448},"lastDarSourceUrl":"https://di107.dar-alifta.org/api/HijriDate?langID=1"}"""
        assertNull(HijriSyncDatePolicy.parseDarToday(noStamp, "2026-10-19"))
        assertNull(HijriSyncDatePolicy.parseDarToday(null, "2026-10-19"))
    }

    @Test
    fun parseDay29CheckedMonthReadsTheRecordedMonth() {
        assertEquals(
            "1448-7",
            HijriSyncDatePolicy.parseDay29CheckedMonth(
                """{"schemaVersion":2,"day29CheckedMonth":"1448-7"}""",
            ),
        )
        assertNull(
            HijriSyncDatePolicy.parseDay29CheckedMonth("""{"schemaVersion":2}"""),
        )
        assertNull(HijriSyncDatePolicy.parseDay29CheckedMonth(null))
    }

    @Test
    fun nativeNotificationParserRejectsMalformedEgyptianDates() {
        assertEquals(
            Triple(18, 5, 1448),
            HijriCalendarHelper.parseEgyptianHijriSnapshot("18,5,1448"),
        )
        assertNull(HijriCalendarHelper.parseEgyptianHijriSnapshot("31,13,1448"))
        assertNull(HijriCalendarHelper.parseEgyptianHijriSnapshot(null))
    }
}
