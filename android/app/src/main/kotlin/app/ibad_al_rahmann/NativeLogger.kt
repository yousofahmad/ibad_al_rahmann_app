package app.ibad_al_rahmann

import android.content.Context
import android.util.Log
import java.io.File
import java.io.FileWriter
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * NativeLogger — يكتب في ملف نصي + LogCat في نفس الوقت
 *
 * • الملف: context.filesDir/native_prayer_log.txt  (max 400 KB ثم يُعاد)
 * • LogCat tag: IbadAlRahman
 * • يمكن قراءة الملف من الإعدادات أو نسخه لمشاركته
 */
object NativeLogger {

    private const val TAG  = "IbadAlRahman"
    private const val FILE = "native_prayer_log.txt"
    private const val MAX_SIZE = 400 * 1024L  // 400 KB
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

    private fun redactSensitiveData(message: String): String = message
        .replace(emailPattern, "[email redacted]")
        .replace(bearerPattern, "Bearer [redacted]")
        .replace(secretAssignmentPattern) { match -> "${match.groupValues[1]}[redacted]" }
        .replace(urlCredentialsPattern, "https://[redacted]@")

    fun log(context: Context, message: String) {
        try {
            val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            if (prefs.contains("flutter.enable_native_logging") &&
                !prefs.getBoolean("flutter.enable_native_logging", true)) return

            val safeMessage = redactSensitiveData(message)
            val sdf  = SimpleDateFormat("yyyy-MM-dd HH:mm:ss.SSS", Locale.US)
            val time = sdf.format(Date())
            val line = "[$time] $safeMessage"

            // 1. LogCat — يظهر في adb logcat وفي Android Studio
            Log.d(TAG, safeMessage)

            // 2. ملف على الجهاز — يمكن مشاركته أو قراءته من الإعدادات
            val file = File(context.filesDir, FILE)
            if (file.exists() && file.length() > MAX_SIZE) {
                // احتفظ بنصف الملف الأخير عند الامتلاء (بدل حذفه كلياً)
                val content = file.readText()
                val half = content.substring(content.length / 2)
                file.writeText("... [truncated] ...\n$half")
            }
            FileWriter(file, true).use { fw ->
                fw.append("$line\n")
            }
        } catch (e: Exception) {
            Log.e(TAG, "NativeLogger error: ${e.message}")
        }
    }

    /** يُعيد مسار ملف اللوغ */
    fun getLogFile(context: Context): File = File(context.filesDir, FILE)

    /** يمسح ملف اللوغ */
    fun clear(context: Context) {
        try { File(context.filesDir, FILE).delete() } catch (_: Exception) {}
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
                val file = File(context.filesDir, FILE)
                if (file.exists()) {
                    val date = SimpleDateFormat("yyyy_MM_dd_HHmmss", Locale.US).format(Date())
                    val archived = File(context.filesDir, "native_prayer_log_${stored}_$date.txt")
                    if (file.renameTo(archived)) {
                        // Log into the fresh file so the rotation itself is visible.
                        log(context, "NativeLogger: log rotated for app update $stored -> $current (old log archived as ${archived.name})")
                    }
                }
            }
            prefs.edit().putString(KEY_LAST_VERSION, current).apply()
        } catch (_: Exception) {
            // Rotation must never break startup; keep the current log as-is.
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
            val file = File(context.filesDir, FILE)
            if (!file.exists()) return "Log file is empty."
            file.readLines().takeLast(lines).joinToString("\n", transform = ::redactSensitiveData)
        } catch (e: Exception) { "Error reading log: ${e.message}" }
    }
}
