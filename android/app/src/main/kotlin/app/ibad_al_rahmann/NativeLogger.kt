package app.ibad_al_rahmann

import android.content.Context
import android.util.Log
import java.io.File
import java.io.FileWriter
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * NativeLogger — يكتب في سجل التطبيق الرئيسي نفسه + LogCat.
 *
 * One log only (Yousef, Dec 19 2026): native lines go into the same
 * ibad_app_log.txt AppLogger writes (getDir("flutter") = app_flutter/), so the
 * issue report is a single chronological file. There is no separate
 * notification log; a legacy native_prayer_log.txt is merged in once
 * and deleted.
 */
object NativeLogger {

    private const val TAG  = "IbadAlRahman"
    private const val FILE = "ibad_app_log.txt"
    private const val LEGACY_FILE = "native_prayer_log.txt"
    // 2027-01-02 (Yousef: the log must keep everything important):
    // 706 distinct event names exist, so a critical-marker whitelist
    // can never cover them. Preservation is inverted: every non-flood
    // line from the discarded head is kept verbatim, flood lines
    // survive as per-event counts. Mirrors AppLogger exactly.
    private const val MAX_SIZE = 4 * 1024 * 1024L
    private const val KEEP_SIZE = 2 * 1024 * 1024L
    private const val PRESERVED_BUDGET_BYTES = 1024 * 1024
    private const val MAX_ARCHIVES = 4
    private const val MAX_LINE_CHARS = 2000
    // Repeat collapsing: an identical line re-logged inside the window
    // (Hijri sync decisions reached 1064 copies and rotated the native
    // lines out of the shared file) is counted, not written; the count
    // is flushed as one summary line before the next different line.
    // Per-key state: interleaved cancel/queue types defeated the
    // old single-last-line collapsing.
    private val dedupeFirstAtMs = LinkedHashMap<String, Long>()
    private val dedupeSuppressed = LinkedHashMap<String, Int>()
    private const val REPEAT_WINDOW_MS = 10 * 60 * 1000L
    // Flood = high-volume rebuild/schedule chatter, collapsed at
    // write time and summarised by count at truncation. Everything
    // NOT listed here is preserved verbatim. Keep identical to
    // AppLogger._floodEvents (guard-tested).
    private val floodEvents = setOf(
        "queued", "alarm_cancelled", "alarms_cancelled",
        "alarm_cancel_skipped", "cancel_all_completed",
        "alarm_scheduled", "alarm_replaced",
        "silence_boundary_cancelled",
        "silence_reconcile_worker_enqueue_skipped",
        "silence_reconcile_worker_started",
        "silence_reconcile_worker_finished",
        "silence_reconcile_skipped",
        "widget_update_started", "widget_update_finished",
        "widget_update_skipped", "wird_alarm_queued",
        "foreground_notification_replaced",
        "persistent_bar_tick_fired", "notification_hijri_fallback",
        "sync_decision", "catalog_refresh_skipped",
        "notification_rebuild_queued", "notification_rebuild_coalesced",
        "notification_rebuild_started", "notification_rebuild_finished",
        "epoch_patch_source", "unlock_service_ensured",
    )

    // Routine lines without an event= field, summarised by prefix.
    private val routinePrefixes = listOf(
        "syncFromSharedPrefs:", "PrayerTexts:", "scheduleWird:",
        "Native calculation SUCCESS", "--- Starting scheduleToday ---",
        "Adhan self-check:",
    )

    private fun isFloodLine(line: String): Boolean {
        val event = Regex("event=([A-Za-z0-9_]+)")
            .find(line)?.groupValues?.get(1)
        if (event != null) return event in floodEvents
        return routinePrefixes.any { line.contains(it) }
    }

    /** Never repeat-suppressed: recurring failure / prayer firing. */
    private fun isNeverSuppress(message: String): Boolean {
        val m = message.lowercase()
        return m.contains("outcome=failure") || m.contains("_failed") ||
            m.contains("_error") || m.contains("exception") ||
            m.contains("crash") || m.contains("_fired") ||
            m.contains("duplicate_dropped") ||
            m.contains("sound_started") || m.contains("salati_") ||
            m.contains("rescue") || m.contains("watchdog") ||
            m.contains("month_end_notice") ||
            m.contains("notification_suppressed") ||
            m.contains("notification_post_failed")
    }

    /**
     * Preserved section for a discarded head: every non-flood line
     * verbatim (identical repeats counted, first kept), flood lines
     * as per-event counts. Over budget the newest preserved lines
     * win and dropped older ones are summarised by event.
     */
    private fun preservedSection(headLines: List<String>): String {
        val kept = mutableListOf<String>()
        val keptIndex = HashMap<String, Int>()
        val repeatCount = HashMap<String, Int>()
        val floodCounts = LinkedHashMap<String, Int>()
        val floodFirst = HashMap<String, String>()
        val floodLast = HashMap<String, String>()
        var discarded = 0
        fun stampOf(line: String): String =
            Regex("^\\[([^\\]]+)\\]").find(line)?.groupValues?.get(1) ?: ""
        for (raw in headLines) {
            var line = raw.trimEnd()
            if (line.isBlank()) continue
            while (line.startsWith("[preserved_critical] ")) {
                line = line.removePrefix("[preserved_critical] ")
            }
            if (line.startsWith("... [truncated]")) continue
            discarded++
            if (isFloodLine(line)) {
                val key = Regex("event=([A-Za-z0-9_]+)")
                    .find(line)?.groupValues?.get(1)
                    ?: routinePrefixes.firstOrNull { line.contains(it) }
                    ?: "routine"
                floodCounts[key] = (floodCounts[key] ?: 0) + 1
                if (key !in floodFirst) floodFirst[key] = stampOf(line)
                floodLast[key] = stampOf(line)
                continue
            }
            val normalized = line.replaceFirst(Regex("^\\[[^\\]]+\\] ?"), "")
            if (normalized in keptIndex) {
                repeatCount[normalized] = (repeatCount[normalized] ?: 1) + 1
                continue
            }
            keptIndex[normalized] = kept.size
            kept.add(line)
        }
        val out = mutableListOf(
            "[preserved_critical] log_truncation_summary " +
                "discardedHeadLines=$discarded preservedLines=${kept.size} " +
                "floodEventsSummarised=${floodCounts.size}",
        )
        for (key in floodCounts.keys.sorted()) {
            out.add(
                "[preserved_critical] flood_summary event=$key " +
                    "count=${floodCounts[key]} first=${floodFirst[key]} " +
                    "last=${floodLast[key]}",
            )
        }
        val body = kept.map { line ->
            val normalized = line.replaceFirst(Regex("^\\[[^\\]]+\\] ?"), "")
            val repeats = repeatCount[normalized] ?: 1
            "[preserved_critical] $line" +
                if (repeats > 1) {
                    " [repeated x$repeats in discarded head]"
                } else {
                    ""
                }
        }
        var bytes = out.sumOf { it.length + 1 }
        val chosen = mutableListOf<String>()
        var droppedOlder = 0
        val droppedByEvent = LinkedHashMap<String, Int>()
        for (line in body.asReversed()) {
            if (bytes + line.length + 1 > PRESERVED_BUDGET_BYTES &&
                chosen.isNotEmpty()
            ) {
                droppedOlder++
                val key = Regex("event=([A-Za-z0-9_]+)")
                    .find(line)?.groupValues?.get(1) ?: "no_event"
                droppedByEvent[key] = (droppedByEvent[key] ?: 0) + 1
                continue
            }
            bytes += line.length + 1
            chosen.add(line)
        }
        if (droppedOlder > 0) {
            val byEvent = droppedByEvent.keys.sorted()
                .joinToString(",") { "$it:${droppedByEvent[it]}" }
            out.add(
                "[preserved_critical] preserved_over_budget " +
                    "droppedOlderLines=$droppedOlder byEvent=$byEvent",
            )
        }
        out.addAll(chosen.asReversed())
        return out.joinToString("\n") + "\n"
    }

    private fun dedupeKey(message: String): String {
        val event = Regex("event=([A-Za-z0-9_]+)")
            .find(message)?.groupValues?.get(1)
        if (event == null || event !in floodEvents) return message
        fun field(name: String): String =
            Regex("(?:^| )$name=([^ ]+)")
                .find(message)?.groupValues?.get(1) ?: ""
        return listOf(
            event, field("alarmId"), field("nextEpoch"),
            field("type"), field("reason"), field("sound"),
            field("cache_key"), field("source"), field("force"),
            field("outcome"), field("trigger"),
        ).joinToString("\u0000")
    }

    private val dateFormat = ThreadLocal.withInitial {
        SimpleDateFormat("yyyy-MM-dd HH:mm:ss.SSS", Locale.US)
    }
    private val emailPattern = Regex(
        """\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b""",
        RegexOption.IGNORE_CASE,
    )
    private val bearerPattern = Regex(
        """\bBearer\s+[A-Za-z0-9._~+/-]+=*""",
        RegexOption.IGNORE_CASE,
    )
    private val secretAssignmentPattern = Regex(
        """(["']?(?:password|passwd|passcode|token|access[_-]?token|refresh[_-]?token|id[_-]?token|authorization|api[_-]?key|client[_-]?secret|secret|cookie|set[_-]?cookie|auth[_-]?code|code[_-]?verifier)["']?\s*[:=]\s*)(?:"[^"]*"|'[^']*'|[^"'&,\s}\]]+)""",
        RegexOption.IGNORE_CASE,
    )
    private val urlCredentialsPattern = Regex(
        """\bhttps?://[^/@\s:]+:[^/@\s]+@""",
        RegexOption.IGNORE_CASE,
    )

    private val locationPattern = Regex(
        """\b(?:lat|latitude|lng|lon|longitude)\s*[:=]\s*-?\d+(?:\.\d+)?""",
        RegexOption.IGNORE_CASE,
    )
    private val phonePattern = Regex("""(?:\+\d{1,3}[\s-]?)?\b01[0125]\d{8}\b|\+\d{10,15}\b""")
    private val pathPattern = Regex("""/(?:data|storage|sdcard|home)/[^\s,;]+""")

    private const val HEALTH_PREFS = "NativeLoggerHealth"
    private const val KEY_WRITE_FAILURES = "write_failures"
    private const val KEY_LAST_WRITE_FAILURE = "last_write_failure"

    private fun recordHealthFailure(context: Context, stage: String, error: Throwable) {
        try {
            val prefs = context.getSharedPreferences(HEALTH_PREFS, Context.MODE_PRIVATE)
            prefs.edit()
                .putInt(KEY_WRITE_FAILURES, prefs.getInt(KEY_WRITE_FAILURES, 0) + 1)
                .putString(KEY_LAST_WRITE_FAILURE, "$stage:${error.javaClass.simpleName}")
                .apply()
        } catch (_: Exception) {
            // Health recording itself must never crash logging.
        }
    }

    private fun redactSensitiveData(message: String): String = message
        .replace(emailPattern, "[email redacted]")
        .replace(bearerPattern, "Bearer [redacted]")
        .replace(secretAssignmentPattern) { match -> "${match.groupValues[1]}[redacted]" }
        .replace(urlCredentialsPattern, "https://[redacted]@")
        .replace(locationPattern, "location=[redacted]")
        .replace(phonePattern, "[phone redacted]")
        .replace(pathPattern, "[path redacted]")

    @Synchronized
    fun log(context: Context, message: String) {
        try {
            // Always on for every user by default (Yousef, Dec 19 2026):
            // diagnostics must already exist when a failure happens, so
            // there is no opt-in / disable gate on this path.
            val capped = if (message.length > MAX_LINE_CHARS) {
                message.substring(0, MAX_LINE_CHARS) + "…[truncated]"
            } else message
            val safeMessage = redactSensitiveData(capped)
            Log.d(TAG, safeMessage)

            val nowMs = System.currentTimeMillis()
            val key = dedupeKey(safeMessage)
            val firstAtMs = dedupeFirstAtMs[key]
            if (!isNeverSuppress(safeMessage) && firstAtMs != null &&
                nowMs - firstAtMs < REPEAT_WINDOW_MS
            ) {
                dedupeSuppressed[key] = (dedupeSuppressed[key] ?: 0) + 1
                return
            }
            val lines = StringBuilder()
            val suppressed = dedupeSuppressed.remove(key) ?: 0
            if (suppressed > 0) {
                lines.append(
                    "[${dateFormat.get()!!.format(Date())}] " +
                        "LogDedupe: ${key.replace("\u0000", " ")} " +
                        "repeated ${suppressed + 1}x in total; " +
                        "repeats suppressed\n",
                )
            }
            dedupeFirstAtMs[key] = nowMs
            if (dedupeFirstAtMs.size > 256) {
                // Eviction must not silently drop a suppressed count.
                val oldest = dedupeFirstAtMs.keys.first()
                dedupeFirstAtMs.remove(oldest)
                val evicted = dedupeSuppressed.remove(oldest) ?: 0
                if (evicted > 0) {
                    lines.append(
                        "[${dateFormat.get()!!.format(Date())}] " +
                            "LogDedupe: ${oldest.replace("\u0000", " ")} " +
                            "repeated ${evicted + 1}x in total; " +
                            "repeats suppressed\n",
                    )
                }
            }
            lines.append("[${dateFormat.get()!!.format(Date())}] $safeMessage\n")

            // The ONE shared log file (same path AppLogger writes).
            // Append + size-truncation run under an exclusive file lock
            // that AppLogger (Dart) also takes: without it, a Dart
            // truncation (read tail -> rewrite) racing a native append
            // silently wiped the native lines appended in between —
            // one path to the "zero native lines" reports.
            val file = getLogFile(context)
            java.io.RandomAccessFile(file, "rw").use { raf ->
                raf.channel.lock().use {
                    mergeLegacyLogOnce(context, file)
                    if (raf.length() > MAX_SIZE) {
                        // Preserve EVERY non-flood line from the
                        // discarded head; flood lines survive as
                        // counts. Whole head scanned in chunks —
                        // no cap that skips its middle.
                        val headLen = raf.length() - KEEP_SIZE
                        val headText = StringBuilder()
                        var remaining = headLen
                        raf.seek(0)
                        while (remaining > 0) {
                            val chunk = minOf(remaining, 262144L).toInt()
                            val buf = ByteArray(chunk)
                            raf.readFully(buf)
                            headText.append(String(buf, Charsets.UTF_8))
                            remaining -= chunk
                        }
                        val preserved = preservedSection(
                            headText.toString().split("\n"),
                        )
                        raf.seek(raf.length() - KEEP_SIZE)
                        val bytes = ByteArray(KEEP_SIZE.toInt())
                        raf.readFully(bytes)
                        var tail = String(bytes, Charsets.UTF_8)
                        val nl = tail.indexOf('\n')
                        if (nl >= 0) tail = tail.substring(nl + 1)
                        raf.setLength(0)
                        raf.write(
                            ("... [truncated] ...\n" + preserved + tail)
                                .toByteArray(Charsets.UTF_8),
                        )
                    }
                    raf.seek(raf.length())
                    raf.write(lines.toString().toByteArray(Charsets.UTF_8))
                }
            }
        } catch (e: Exception) {
            recordHealthFailure(context, "write", e)
            Log.e(TAG, "NativeLogger error: ${e.message}")
        }
    }

    /** Structured event line: Diagnostics: event=<name> k=v ... */
    fun logEvent(context: Context, event: String, fields: Map<String, Any?> = emptyMap()) {
        val details = fields.entries
            .filter { it.value != null }
            .joinToString(" ") { "${it.key}=${it.value}" }
        log(context, "Diagnostics: event=$event" + if (details.isEmpty()) "" else " $details")
    }

    /** Failure line with time (line prefix), reason and battery context. */
    fun logFailure(
        context: Context,
        event: String,
        error: Throwable,
        fields: Map<String, Any?> = emptyMap(),
    ) {
        logEvent(
            context,
            event,
            fields + mapOf(
                "outcome" to "failure",
                "errorType" to error.javaClass.simpleName,
                "reason" to (error.message ?: "unknown"),
                "battery" to BatteryInfo.summary(context).removePrefix("Battery: "),
            ),
        )
    }

    /**
     * Main log file: EXACTLY path_provider's documents directory.
     * path_provider_android calls getDir("flutter", MODE_PRIVATE);
     * Android prefixes getDir names with "app_", so the directory on
     * disk is <data>/app_flutter. Calling getDir("app_flutter")
     * instead creates <data>/app_app_flutter — a sibling file the
     * Dart report never reads. That double prefix was the repeated
     * "zero native lines" root cause (2026-12-29 report header:
     * logDirName=app_app_flutter, nativeProbe=written, count=0).
     */
    fun getLogFile(context: Context): File {
        val dir = context.getDir("flutter", Context.MODE_PRIVATE)
        return File(dir, FILE)
    }

    /** Pre-fix wrong-path native logs, merged once then deleted. */
    private fun wrongPathLogFiles(context: Context): List<File> = listOf(
        // getDir("app_flutter") double-prefix sibling (Dec 28-29).
        File(context.getDir("app_flutter", Context.MODE_PRIVATE), FILE),
        // Even older filesDir/app_flutter sibling.
        File(File(context.filesDir, "app_flutter"), FILE),
    )

    @Volatile private var legacyMerged: Boolean = false

    @Synchronized
    private fun flushSuppressedSummaries(context: Context) {
        if (dedupeSuppressed.isEmpty()) return
        val pending = dedupeSuppressed.entries
            .filter { it.value > 0 }
            .map { it.key to it.value }
        dedupeSuppressed.clear()
        for ((key, count) in pending) {
            dedupeFirstAtMs.remove(key)
            log(
                context,
                "LogDedupe: ${key.replace("\u0000", " ")} " +
                    "repeated ${count + 1}x in total; repeats suppressed",
            )
        }
    }

    /** Proof for the report header: where native writes, live state. */
    fun diagnostics(context: Context): Map<String, Any?> {
        // Flush pending suppressed-repeat summaries so a report
        // never loses counts held only in memory.
        flushSuppressedSummaries(context)
        val file = getLogFile(context)
        return mapOf(
            "logDirName" to file.parentFile?.name,
            "logFileName" to file.name,
            "logExists" to file.exists(),
            "logSizeBytes" to if (file.exists()) file.length() else 0L,
            "logLastModifiedMs" to if (file.exists()) file.lastModified() else 0L,
            "wrongPathLogExists" to wrongPathLogFiles(context).any { it.exists() },
            "nativeLoggerWriteFailures" to context
                .getSharedPreferences(HEALTH_PREFS, Context.MODE_PRIVATE)
                .getInt(KEY_WRITE_FAILURES, 0),
            "nativeLoggerLastWriteFailure" to context
                .getSharedPreferences(HEALTH_PREFS, Context.MODE_PRIVATE)
                .getString(KEY_LAST_WRITE_FAILURE, "none"),
            "suppressedRepeatsPending" to dedupeSuppressed.values.sum(),
        )
    }

    /**
     * One-time merge of retired/wrong-path native logs into the one
     * shared file. Caller holds the file lock (see log()).
     */
    private fun mergeLegacyLogOnce(context: Context, main: File) {
        if (legacyMerged) return
        legacyMerged = true
        for (legacy in listOf(File(context.filesDir, LEGACY_FILE)) +
            wrongPathLogFiles(context)) {
            try {
                if (!legacy.exists() || legacy.canonicalPath == main.canonicalPath) continue
                val old = legacy.readText()
                if (old.isNotBlank()) {
                    FileWriter(main, true).use {
                        it.append("... [merged legacy native log ${legacy.name} from ${legacy.parentFile?.name}] ...\n")
                        it.append(old)
                        if (!old.endsWith("\n")) it.append("\n")
                    }
                }
                legacy.delete()
            } catch (e: Exception) {
                recordHealthFailure(context, "legacy_merge", e)
            }
        }
    }

    /** يمسح ملف اللوغ */
    fun clear(context: Context) {
        try { getLogFile(context).delete() } catch (e: Exception) { recordHealthFailure(context, "clear_main", e) }
        try { File(context.filesDir, LEGACY_FILE).delete() } catch (e: Exception) { recordHealthFailure(context, "clear_legacy", e) }
        try { wrongPathLogFiles(context).forEach { it.delete() } } catch (e: Exception) { recordHealthFailure(context, "clear_wrong_path", e) }
        logEvent(context, "native_log_cleared")
    }

    // ── Log rotation on app update (Dec 9 2026, Yousef) ────────────────────
    // Yousef asked that a diagnostic report contain ONLY the current build's
    // lines: old reports mixed in lines from older builds (e.g. Dec 7 lines
    // in the Dec 9 report), which confused which build produced them.
    // On app update (installed version+build changed since the last run),
    // the old log is ARCHIVED (native_prayer_log_<oldVersion>_<date>.txt)
    // — never deleted, so history is not lost — and a fresh log starts.
    // Call this once, before any other NativeLogger call in the process
    // (MainApplication.onCreate does that). Safe to call on every start:
    // when the version is unchanged it only re-stores it.
    private const val ROTATION_PREFS = "NativeLoggerPrefs"
    private const val KEY_LAST_VERSION = "last_version"

    fun rotateOnUpdateIfNeeded(context: Context) {
        try {
            val current = installedVersionLabel(context) ?: return
            val prefs = context.getSharedPreferences(ROTATION_PREFS, Context.MODE_PRIVATE)
            val stored = prefs.getString(KEY_LAST_VERSION, null)
            if (stored != null && stored != current) {
                val file = getLogFile(context)
                if (file.exists()) {
                    val date = SimpleDateFormat("yyyy_MM_dd_HHmmss", Locale.US).format(Date())
                    val archived = File(file.parentFile, "ibad_app_log_${stored}_$date.txt")
                    if (file.renameTo(archived)) {
                        // Log into the fresh file so the rotation itself is visible.
                        log(context, "NativeLogger: log rotated for app update $stored -> $current (old log archived as ${archived.name})")
                    }
                }
            }
            prefs.edit().putString(KEY_LAST_VERSION, current).apply()
            pruneArchives(context)
        } catch (e: Exception) {
            // Rotation must never break startup; keep the current log as-is.
            recordHealthFailure(context, "rotate_on_update", e)
        }
    }

    /** Bounded total storage: current log + at most MAX_ARCHIVES archives. */
    private fun pruneArchives(context: Context) {
        try {
            val dir = getLogFile(context).parentFile ?: return
            val archives = dir.listFiles { f ->
                f.isFile && (f.name.startsWith("ibad_app_log_") ||
                    f.name.startsWith("native_prayer_log_")) &&
                    f.name.endsWith(".txt") && f.name != FILE
            }?.sortedByDescending { it.lastModified() } ?: return
            archives.drop(MAX_ARCHIVES).forEach { it.delete() }
        } catch (e: Exception) {
            recordHealthFailure(context, "prune_archives", e)
        }
    }

    /** "1.2.0+14" from platform package metadata — never hardcoded. */
    fun installedVersionLabel(context: Context): String? {
        return try {
            val pkg = context.packageManager.getPackageInfo(context.packageName, 0)
            val build = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.P) {
                pkg.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                pkg.versionCode.toLong()
            }
            "${pkg.versionName}+$build"
        } catch (_: Exception) {
            null
        }
    }

    /** يُعيد محتوى آخر N سطراً من اللوغ */
    fun tail(context: Context, lines: Int = 200): String {
        return try {
            val file = getLogFile(context)
            if (!file.exists()) return "Log file is empty."
            file.readLines().takeLast(lines).joinToString("\n", transform = ::redactSensitiveData)
        } catch (e: Exception) { "Error reading log: ${e.message}" }
    }
}
