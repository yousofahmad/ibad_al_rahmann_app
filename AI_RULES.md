# Ibad Al-Rahmann - AI Constraints & Rules

## Core Guidelines & Safety
1. **Never Git Push**: NEVER execute `git push` under any circumstances unless explicitly commanded by the user.
2. **Consult Before Assuming**: If any requirement, bug cause, or design choice is uncertain or ambiguous, ALWAYS ask the user before writing speculative code.
3. **Surgical Changes & No Regressions**: Touch only what is strictly necessary. Never break, delete, or downgrade existing working features (Adhan downloads, Share Cards, Reciters, etc.).
4. **Zero UI Freezing (Non-Blocking Scheduling)**: All prayer scheduling, notification updates, and alarm refreshes MUST run asynchronously in a background non-blocking task (`scheduleToday`), never blocking the UI thread or freezing screens when popping.

---

## 1. Native Overlay (Kotlin Split-Window Hack)
- Visuals View: Full-screen `MATCH_PARENT` x `MATCH_PARENT` backdrop with `FLAG_NOT_TOUCHABLE | FLAG_NOT_FOCUSABLE`. All touches pass right through to background apps. The overlay FOLLOWS THE APP THEME like Nekhtem (Yousef, 2026-12-14: «يكون زي ثيم البرنامج»): it reads the same Dart-written `nekhtem_overlay_theme_*` prefs (both palettes + mode; theme table never copied into Kotlin), resolves "system" at show time via `UI_MODE_NIGHT`, backdrop = `surfaceContainerHigh` at alpha 195 (achievement 210), card = same at EE, text `onSurface`, muted `onSurfaceVariant`, accent/button `colorScheme.primary` (never the near-black raw seed), button text `onPrimary`; the Flutter modal (`prayer_alert_modal.dart`) uses the same scheme colours. Missing/incomplete prefs → the previous fixed dark-gold look (`Color.argb(195, 12, 10, 8)` backdrop, gold `0xFFE2BA84`/`0xFF9E6E2E`, card `0xEE1E1C1A`) whole, never half-themed. Status colours never change (green `0xFF2E7D32` في وقتها, orange `0xFFD84315` متأخراً, amber streak flame). Shows log `themePalette=light|dark|fallback`.
- Controls View: Bottom aligned `MATCH_PARENT` x `WRAP_CONTENT` with `background = null` (100% transparent root, NO dark card around buttons!). `FLAG_NOT_TOUCH_MODAL | FLAG_NOT_FOCUSABLE`. Buttons span the full width at the bottom of the screen.
- Countdown Timer: Live real second-by-second countdown to the NEXT prayer with animated progress percentage.
- Preview Parity: Preview mode (`showFocusOverlayPreview`) MUST trigger the exact same native Kotlin overlay as the live alarm overlay.
- 10-Second Confirmation Delay: The "صليتُ والله ✓" button MUST enforce a 10-second countdown timer `(10)...(1)` before becoming enabled/clickable to prevent accidental taps.

## 2. Persistent Notification & Shade Ranking
- Persistent Notification (`PrayerNotificationService`) MUST stay at the VERY TOP of the notification shade above all other app notifications (`IMPORTANCE_MAX`, `PRIORITY_MAX`, `.setOngoing(true)`, `.setSortKey("0000_top")`).
- Other app notifications use `IMPORTANCE_HIGH` / `PRIORITY_HIGH` so they rank below the persistent notification.
- When persistent notification is disabled, cancel notification ID 777 immediately and call `stopSelf()`.
- **Bar layout, three fixed zones** (Yousef, 2026-12-17: «التاريخ دايما لازق في اخر الشمال والكلام التاني لازق في اليمين والعداد متوسطن ما بينهم»): in BOTH `notification_collapsed.xml` and the `custom_notification.xml` header row, the Hijri date is pinned to the far LEFT edge, the prayer text to the far RIGHT edge, and the countdown is dead-centre (`layout_centerInParent`, no margins) at the bar's absolute centre regardless of side-text lengths. The row forces `layoutDirection="ltr"` and uses PHYSICAL rules (`alignParentLeft/Right`, `toLeftOf/toRightOf`) with explicit side gravity — never start/end, which let the date text hug the countdown instead of the edge and let RTL flip the zones. Side texts are width-capped (date 140dp, name 150dp) and ellipsize; the countdown spans the full row width with `gravity="center"`, no margins/padding, so its digits sit at the bar's absolute centre in BOTH collapsed and expanded states, never clips, and keeps its minus/plus sign. **Bar colours** (Yousef, 2026-12-17): pure-black background (`bg_notification_rounded`, warm inner glow `#2A1D0B`→`#000000`, 1dp gold frame `#C9A84C`) in both states — expanded root is NOT transparent; countdown bright metallic gold `#F7E2A4`, prayer text/table cream `#FFF6E3`, date and ص/م muted gold `#C9A84C`, active prayer in the table bright gold. No grey, orange, or dark-brown anywhere in the bar (the old `#D0A871` on `#CC1E1E1E` and `widget_text_*` colours are gone; Kotlin `setTextColor` overrides must match these values).
- **Countdown sign parity (widgets = bar)** (Yousef, 2026-12-17): every prayer home widget shows the same signed countdown as the bar — minus `-%s` while time remains before the prayer («متبقي على»), plus `+%s` once it has elapsed («مضى على»). `PrayerWidgetProvider` and `PrayerWidgetLargeProvider` carry the sign in the Chronometer format string; `PrayerWidgetWideProvider` carries it in its separate `tv_widget_wide_status_sign` view (`"-"`/`"+"`) beside an unsigned Chronometer — never both, or the sign doubles. Every widget Chronometer (and the wide sign view) sets `android:textDirection="ltr"` so RTL can never flip the sign to the far side of the digits.

## 3. Hijri Dates & Civil Day Transition (Midnight 00:00)
- Primary source: ICU Umm al-Qura calculation combined with Egyptian system (Dar Al-Ifta & Survey Authority) and manual offsets.
- Hijri calendar dates transition at 00:00 (midnight) across the app to maintain 100% parity with civil dates, Egyptian authority calendars, and daily/prayer-based Wird routines. Eve of 29 crescent confirmation checks occur after Maghrib on day 29.

## 4. Quran Page Header & Layout Standard
- **Header Layout**:
  - **Right Side (in RTL)**: Juz number (`juz001` font) with proportional size (`isTablet ? 24 : 18`), and boundary-only Hizb/Quarter badge (via `QuranHizbData.labelForPage(pageNumber)`) placed beside it.
  - **Left Side (in RTL)**: Surah name(s) scaled with `FittedBox`.
  - **Container**: Contained in a dedicated row with symmetric horizontal padding (`isTablet ? 32 : 22` right, `isTablet ? 24 : 16` left), preventing Juz and Hizb from overlapping or touching outer screen edges.
- **Export & Page Rendering**: All 15 lines and header/footer must maintain standard page layout and spacing. NEVER use `MainAxisSize.min`, custom font shrinking, or aspect-ratio hacks during export.

## 5. Verse Player, Highlighting & Background Playback
- **Highlighting**: Active playing verse highlight MUST cover all word glyphs AND the end-of-ayah marker in clear vibrant gold (`Color(0xFFE5A93C).withValues(alpha: 0.45)` for light paper, `0.55` for dark paper). When word segments are available, the active word must highlight synchronously with audio in real-time.
- **Reciter Dropdown**: Contained inside `Flexible` with ellipsis so long names never clip to the right edge or push UI elements off-screen. Switching reciter in the dropdown must immediately reload audio and segment timing.
- **Continuous Auto-Play & Background**: When continuous mode is active, transitioning to the next verse MUST be asynchronous and seamless, advance the verse, and automatically turn the Quran page when crossing page boundaries. Audio MUST continue playing when the screen is locked and support headset / lockscreen media controls via `JustAudioBackground`.
- **Repo Audio & Timing Integration**: Support `ayah-recitation-*.json.zip` with direct ayah URLs and segment timestamps, `surah.json` + `segments.json`/`letter_segments.json`, and EveryAyah fallback for reciters without segment metadata.

## 6. Dynamic Tafsir Engine & Pointer References
- Download Tafsirs dynamically from direct links (Google Drive / GitHub / CDN) using `app_config.json`.
- Support both `.zip` and `.json` seamlessly with automatic extension fallback.
- **Shared Ayah Pointer Resolution**: When an Ayah entry in the JSON is a pointer reference string (e.g. `"2:9": "2:8"`), follow the pointer to the group object (`"2:8"`) to extract the full tafsir text.
- Clean HTML tags and parse footnotes `[[...]]` into `(...)`. Cache per surah with `.complete` marker file.
- Built-in "التفسير الميسر" must remain available 100% offline.

## 7. Screen Unlock Salawat (Audio Focus & Volume Ducking)
- MUST use Android **`SoundPool`** (preloaded audio in memory) to guarantee **0 ms delay** on screen unlock.
- MUST request transient audio focus (`AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK`) on `AudioManager` so it clearly plays over any active music/video by ducking the media.
- If phone speaker volume is very low or muted, dynamically raise volume for the Salawat and restore previous volume after playback.
- MUST trigger strictly on `Intent.ACTION_USER_PRESENT` with a 10-second debounce (`now - lastPlayTime < 10000L`).
- MUST strictly respect user-configured **Quiet Hours** and device **Silent/Vibrate Mode** (never play sound during sleep/quiet hours).

## 8. Google Drive Single-Prompt & Background Isha Auto-Sync
- **Interactive Sync**: Use `_isAuthenticating` lock to prevent multiple concurrent authentication popups on rapid button taps.
- **Background Auto-Sync After Isha**: `driveAutoSyncTask()` running in `AndroidAlarmManager` background isolate MUST resolve auth silently, in this order — (1) the `google_sign_in` plugin's `attemptLightweightAuthentication()` (note: the old `attemptSilentSignIn` API does not exist in google_sign_in 7.x); (2) the **native silent token**: `DriveNativeAuth.getAccessToken(email)` asks Android's `AccountManager` for a fresh `drive.appdata` access token for the account signed in once in the foreground — no Activity, no UI. This is what makes background sync work after a single sign-in. (3) Only in the foreground (`allowUI: true`) fall back to interactive sign-in.
- **Native token rules**: never log, persist, or include a token in diagnostics — tokens live in memory for one sync run only. `AccountManager` is called with `notifyAuthFailure: false` so it can never pop UI from the background; when interaction is required it fails closed and the sync falls back to the pending-foreground-sync flag. On a 401, invalidate the native token via `DriveNativeAuth.invalidateAccessToken` (never the plugin's `clearAuthorizationToken` — the plugin never held that token). No refresh token is ever stored by the app and no client secret is involved: exchanging a server auth code would need the web client secret on a backend, and this app has no backend.
- **Plugin registration**: the native token code MUST be a real Flutter plugin package (`packages/drive_native_auth`, in `GeneratedPluginRegistrant`) — app-local plugin classes are not registered for background isolates and their channels throw `MissingPluginException` there.
- Never trigger false "account logged out" dialogs during app updates or background checks.

## 9. Salati (Prayer Focus) Stats, Colors & 10s Confirmation Timer
- **Stats Accuracy**: NEVER count future days of the week or unarrived prayers today as "missed" ("فائتة"). Only count prayers whose time has actually passed.
- **Theme Standard**: The صلاتي overlay + modal follow the SELECTED app theme family/mode (Yousef, 2026-12-14, superseding the gold-only overlay): accent/button = `colorScheme.primary`, surfaces/text from the scheme, dark-gold only as the no-prefs fallback (see Rule 1). Elsewhere remove arbitrary green/teal colors; use the app theme palette. Gold-only applies to theme elements (buttons, titles, accents); the status colours stay as they are — green `0xFF2E7D32` = on-time (في وقتها), orange/yellow/red = late/missed (user decision 2026-12-02, D5; corrected 2026-12-04: the overlay 'في وقتها ✓' button stays green, it is a status colour, not a theme element).
- **10-Second Countdown Timer**: In both Native Kotlin overlay (`PrayerFocusOverlay.kt`) and Flutter modal (`prayer_alert_modal.dart`), the "صليتُ والله ✓" button MUST enforce a 10-second countdown timer `(10)...(1)` before becoming enabled/clickable to prevent accidental taps.
- **Home Screen Grid Title**: Title texts with ShaderMask (e.g. "صلاتي") must use `BlendMode.srcIn` with extra vertical bounds to ensure letters with descenders (e.g. dots of `ي`) are 100% golden.

## 10. Zero UI Freezing on Alarm/Notification Scheduling
- All prayer scheduling and alarm refreshes MUST run asynchronously in a background non-blocking microtask with an 800ms debounce.
- Provide a subtle non-blocking saving indicator on the prayer alarms screen so the user receives instant feedback without UI stutter.

## 11. Khatma & Friday Notification Integrity
- **Single Notification Guarantee**: Khatma daily wird alarms must have unique, deterministic IDs and cancel prior alarms before scheduling to prevent duplicate notifications firing at the same minute.
- **Friday Notifications**: Surat Al-Kahf and Friday Salawat reminders scheduled on Thursday night (after Isha) and Friday daytime (1 hour after Fajr).
- **Sound Clashes & Queuing**: Multiple simultaneous audible notifications are queued and spaced out sequentially via `NotificationQueueManager` (except for paired morning/evening azkar with ruqyah).
- **Wird Button State**: Before a Wird is opened for the first time the action button reads "اقرأ الورد"; once it has been opened it reads "أكمل القراءة", even if the reader is still on the first page. The state is a persisted per-Wird opened flag (`wird_opened_<khatmaId>_<wirdIndex>`, set when the Wird screen opens), not the saved page — the saved page (`> 0`) is only a fallback for Wirds already in progress.
- **Safe Image Export**: When capturing/exporting Wird pages, ensure route navigation does not pop the underlying view, and if the user is in Min view, switch to Full view for high-quality capture.

## 12. Share Card Layout & Natural Typography
- Card text format must use natural Arabic word spacing (`word.text` with standard single space) and centered/proportional container width (`height: 1.95`), preventing extreme gaps or stretched words.
- All repository card backgrounds and font assets must remain preserved.

## 13. Strict Silence & Disabled State Enforcement
- If any prayer, azkar, wird, or reminder is disabled or set to "none" in settings: it MUST NEVER send a notification or play audio.
- If sound is set to "صامت" / `silent_notif` / `silent`: post purely visual notifications.
- If device is in Silent mode (`RINGER_MODE_SILENT`) or Vibrate mode (`RINGER_MODE_VIBRATE`): never play sound.

## 14. Audio Focus Abandonment & Communication Mic Safety
- Whenever background audio completes (e.g. `ScreenUnlockReceiver` or Adhan/Azkar playback), the app MUST immediately call `audioManager.abandonAudioFocusRequest()` / `abandonAudioFocus()` and restore `audioManager.mode = AudioManager.MODE_NORMAL`.
- Never hold audio focus indefinitely or leave the audio manager in call modes, so that recording apps (WhatsApp voice notes, Discord calls, phone calls) never get blocked with "In call" errors.

## 15. Accountability Screen ("حاسب نفسك") & Salati Sync
- Today's prayers logged via "صلاتي" (`prayer_focus_log_$today`) MUST immediately reflect in the accountability screen ("حاسب نفسك") without getting wiped or resetting daily stats to 0%.
- Checking or unchecking prayers in "حاسب نفسك" must write back to both `temp_prayers` and `prayer_focus_log_$today`.

## 16. Mushaf Smooth Auto-Scroll
- Auto-scrolling MUST be powered by Flutter's `Ticker` (synchronized with 60/120Hz display VSYNC) and `itemExtent: screenHeight` on `ListView.builder` for constant O(1) layout time without frame drops. Never use high-frequency timers with synchronous `jumpTo`.

## 17. Prayer Focus Overlay Snooze Delay
- The "ذكرني بعد X دقائق" snooze button MUST enforce a 5-second countdown timer `(5)...(1)` before becoming clickable, while "صليتُ والله ✓" enforces a 10-second countdown timer.

## 18. Dynamic Tafsir Pointer Resolution
- Any cached or dynamic Tafsir ayah entry matching a pointer pattern (e.g. `"49:1"` or `^\d+:\d+$`) MUST be resolved dynamically to the root ayah text so users never see raw ayah index numbers.

## 19. Quiet Hours — Salawat, Takbeerat & Custom Reminders
- Quiet hours enforcement applies ONLY to: Salawat Al-Nabi notifications (AlarmIDs 8000–8999), Takbeerat notifications (AlarmIDs 9000–9199), and custom reminders (AlarmIDs 10000–10011). All other notifications (prayer adhans, azkar, wird, etc.) are NOT subject to quiet hours.
- Before applying quiet hours to Salawat: MUST check `flutter.quiet_hours_enabled == true`. If disabled, do NOT silence even if the time matches.
- Before applying quiet hours to Takbeerat: MUST check `flutter.takbeerat_quiet_hours_enabled == true`. If disabled, do NOT silence.
- Before applying quiet hours to custom reminders: MUST check `flutter.quiet_hours_enabled == true` (same window and toggle as Salawat; default ON when the pref is absent). If disabled, do NOT silence even if the time matches.

## 20. Repeat Notification Interval Minimum
- If `intervalMinutes × 60 ≤ estimated sound duration in seconds` → cancel the next repeat entirely (do not schedule it).
- If another notification fires at the same moment as a repeat cycle → fire the regular notification first, then schedule the next repeat from after that event (other's fire time + other's sound duration + 60s). A delay that would pass the season end keeps the original time.
- If the repeat interval is shorter than the other notification's sound (`intervalMinutes × 60 ≤ other sound duration in seconds`) → that occurrence is skipped and the chain continues from the next interval (the chain is never dropped outright for a collision).

## 21. Prayer Streak — Reset on Missed Prayer
- For completed past days (dayOffset > 0): if any prayer is not logged, the streak breaks immediately.
- For today (dayOffset == 0): compare each prayer against its actual scheduled time. If a prayer's time has PASSED and it is not logged → streak resets to 0. Prayers whose time has NOT yet arrived do not count for or against the streak.
- Streak restarts from 1 when the user logs the next prayer after a break.

## 22. Accountability Auto-Track
- Completing a Wird (Khatma) in `isolated_wird_screen.dart` MUST call `DailyTrackerService.markWirdDone(wirdTitle)` automatically — the user should not need to manually tick a checkbox.
- Completing Surah Al-Kahf during the Islamic Friday window (Thursday Maghrib → Friday Maghrib) MUST call `DailyTrackerService.markKahfDone()`. The Kahf checkbox in "حاسب نفسك" appears for the whole Islamic Friday window — from Maghrib on Thursday until Maghrib on Friday — not civil-Friday-only (user decision 2026-12-02, proposal #4).
- A Salawat Al-Nabi counter (numeric, not just a checkbox) MUST be present in the Quran section of "حاسب نفسك", saved per-day and persisted across app restarts.
- Wird/Kahf done-flags (`wird_done_<label>_<cycleDay>`, `kahf_done_<week>`) are the single source of truth: completing outside حاسب نفسك MUST reflect there and in the achievement stats, ticking/un-ticking inside حاسب نفسك MUST persist to the same flags, and no stats rewrite (e.g. from صلاتي) may erase them (Yousef 2026-12-17). Manual items persist in `temp_*` and count in the achievement list.
- Navigation (Yousef 2026-12-17): عبادة hub = السبحة، أيام الصيام، وقت لله، المناسبات only (الأذكار on home, تنبيهات الصلاة على النبي in المزيد). دليل مميزات التطبيق is the FIRST item in المزيد and does not live in Settings; the Settings tile is «التاريخ الهجري» only.

## 23. Flip to Silence (قلب الهاتف للصمت)
- When the phone is flipped face-down (z < -8.0f), the audio must mute IMMEDIATELY.
- The phone remains silent AS LONG AS it is face-down. Even if a new Adhan or repeated notification starts while the phone is already face-down, it will immediately be muted (no face-up transition is required).
- It will only ring again when the phone is flipped back to a normal/face-up position.

## 24. Quran Reciters & Audio Theming Standards (ثيم القراء والمصحف الصوتي)
- **Dynamic Theme Color**: Quran Reciters screen (`QuranReadersScreen`), Audio player screen (`QuranAudioScreenBody`), Reciter cards (`ReciterWidget`), Surah cards (`SurahWidget`), Search bar (`RecitersSearchBar`), and Category headers MUST strictly follow the active theme color (`Theme.of(context).primaryColor`) like Tafseer, Fehres, and Bookmarks.
- **Adaptive Backgrounds**:
  - Light mode: Pure white (`Colors.white` / `#FFFFFF`).
  - Dark mode: Dark / Black (`Colors.black` / `const Color(0xFF000000)` / `const Color(0xFF1E1E1E)`).
- Never hardcode fixed static colors (e.g. fixed emerald green texture background) that ignore the user-selected theme.

## 25. Notification Group Summary Auto-Cleanup (تنظيف ملخص مجموعة الإشعارات)
- When prayer or general notifications are swiped away or tapped, `NotificationDismissReceiver.cleanupEmptyGroupSummaries` and `MainActivity` MUST inspect active notifications on Android 6.0+ (API 23+).
- If no active child notifications remain in `PRAYER_GROUP`, cancel group summary ID 666 immediately.
- If no active child notifications remain in `GENERAL_GROUP`, cancel group summary ID 667 immediately.
- Never leave an empty group header or collapsed empty container in the system notification shade.

## 26. Isha Validity Window & Post-Midnight Date Resolution (دورة صلاة العشاء بعد منتصف الليل وحتى الفجر)
- One prayer-cycle date key, shared identically by Dart and Kotlin: the civil date, except Isha between 00:00 and Fajr → yesterday's civil key (user decision 2026-12-02, D1 option b — post-midnight Isha belongs to the previous night).
- All three writers (صلاتي screen, native overlay, حاسب نفسك write-back) and the streak/stats readers use that one key.
- If a user records, toggles, or confirms Isha between 00:00:00 (midnight) and today's Fajr: the prayer MUST be recorded under yesterday's log (`prayer_focus_log_$yesterdayKey`), NEVER under the upcoming unarrived Isha of the new civil day — preserving streak, stats, and today's upcoming Isha.
- The daily accountability reset transitions at Fajr, never at midnight and never at Maghrib.

## 27. **التاريخ المصري في النتيجة وصفحة المواقيت — دار الإفتاء هي الأساس**:
    - لهذا النطاق تحديدًا، دار الإفتاء المصرية هي الأساس: هي التي تصدر رؤية الهلال، فإذا اختلفت قراءتها عن جدول الهيئة المصرية العامة للمساحة فقراءة دار الإفتاء هي الصحيحة وجدول المساحة هو المخطئ (قرار يوسف، 9 ديسمبر 2026). جدول المساحة هو النسخة الاحتياطية المحسوبة مسبقًا، ويُعتمد فقط عند تعذر الوصول لدار الإفتاء.
    - لا يوجد اختيار محافظة ولا جلب مواقيت من المصدر.
    - عند اختلاف المصدرين، يُطبق تاريخ دار الإفتاء فورًا على المعروض دون انتظار تأكيد المستخدم؛ يُسجل الاختلاف في اللوج (sourcesDisagree) ويُعاد التحقق في المزامنة التالية. لا تُطلب شاشة تأكيد بسبب اختلاف المصدرين.
    - تأكيد المستخدم اليدوي فقط يعلو دار الإفتاء: يُحفظ الاختيار مستقلاً ويُتبع حتى يوم 29، وعنده يعاد التحقق؛ التأكيد الجديد مشروط باستمرار الاختلاف لا بمجرد بلوغ 29. لا يُمدد التصحيح عبر حد شهر مفترض ولا تستعمل مكتبة هجري لهذا النطاق.
    - هذه القاعدة تعلو قواعد ICU والإزاحات العامة للشاشتين فقط؛ لا تتغير حسابات الصلاة وودجت أندرويد.
    - هذه القاعدة تخص نطاق عرض النتيجة وصفحة المواقيت وتواريخ الإشعارات الهجرية معًا — انظر القاعدة 31.

## 28. Background Diagnostics, Privacy & Worktree Preservation (تأكيد المستخدم)
- Any important scheduled, background, asynchronous, network, download, sync, image-export, widget, notification, or recovery operation that can be delayed, interrupted, retried, or fail MUST write useful diagnostic events to the app log. At minimum, record the operation/source and trigger, the requested/expected schedule time when one exists, actual start and finish times, elapsed duration, outcome, a safe failure reason, and retry/backoff information when applicable. Distinguish a requested schedule from the platform's actual delivery time; never imply an exact run time where Android only provides best-effort scheduling.
- Hijri synchronization diagnostics MUST make clear which source was queried, the civil date being checked, each network attempt/status/timeout, the selected or rejected result, the schedule/trigger, actual start/end/duration, and why an attempt was skipped, failed, partially succeeded, or retried. Google Drive diagnostics MUST cover scheduled auto-sync and manual upload/restore, authentication availability without identifying the account, planned and actual times, duration, result, failure reason, retry deadline/count, and schedule cancellation. Wird image operations MUST record save/share mode, requested/captured/saved counts, progress or per-image failures, and elapsed time without storing image contents or local file paths.
- Apply the same event discipline to other consequential background work, including initialization, prayer/notification scheduling, downloads, cache/database preparation, and widget/native updates. Keep events in the Flutter and native logs that are combined when the user shares the diagnostic report; preserve actionable error and lifecycle events when cleaning duplicate/routine log lines.
- Never log passwords, access/refresh/ID tokens, authorization headers, cookies, verification codes, full response bodies, private notification text/payloads, personal account identifiers, or user-created content unless the user explicitly asks and it is strictly required. Prefer safe metadata such as source, HTTP status, byte counts, operation IDs, and sanitized exception type/reason. Redact secrets before they reach persistent logs, console output, or shared reports, not only at export time.
- Diagnostic export/report headers and share text MUST obtain the installed app version and build number from platform package metadata; never hardcode an app version or confuse the backup-format/schema version with the installed app version.
- Battery + log rotation (Dec 9 2026, Yousef): the battery percentage and charging state ("Battery: 23% charging=false") MUST be logged at the nightly 00:01 refresh (scheduleToday), at every pre-adhan (3000-3004) and adhan (100-104) firing, at boot (BOOT_COMPLETED) and app startup, and in the diagnostic-report header — so a future report can tell a dead phone apart from an app bug. On app update (installed version/build changes), the diagnostic logs rotate: the old Flutter log is archived as ibad_app_log_<oldVersion>_<date>.txt and the old native log as native_prayer_log_<oldVersion>_<date>.txt, and a fresh log starts — diagnostic reports then contain ONLY the current build's lines.
- For this requested work, preserve commit `b32b0cd` and every pre-existing local modification; do not reset, discard, overwrite, or replace existing work. Stay on `fix/master-plan-phase-1`, do not touch `main`, and do not create commits or push changes unless the user separately authorizes that exact action.

## 29. Application Version Consistency
- Whenever the application version or build number changes, update every authoritative version/build declaration and every intentional display, release-note, diagnostic, or platform registration that duplicates it; keep runtime diagnostic/version displays sourced from installed package metadata rather than literals.
- Search the repository for the previous version/build values and verify no stale application-version references remain. Do not change backup, database, asset, or other schema versions unless that schema itself is intentionally migrated.

## 30. Snooze / Overlay Must Never Wake the Screen
- The Prayer Focus overlay (adhan, pre-adhan, and snooze re-show) must NEVER turn the screen on. `FLAG_TURN_SCREEN_ON` and `FLAG_KEEP_SCREEN_ON` are forbidden anywhere in the overlay path.
- If the screen is off when an overlay fires, the overlay is armed (window added with `FLAG_SHOW_WHEN_LOCKED`, retained by WindowManager) and appears when the user turns the screen on; a pending-overlay record (60-minute expiry) is consumed by `ScreenUnlockReceiver` on screen-on as a safety net.
- The phone may be in a pocket — a self-waking screen is a defect, not a feature.

## 31. Dar Al-Ifta Primary for Egyptian Hijri Dates (Display + Notifications)
- Dar Al-Ifta is primary when online, for display AND notification Hijri dates: a fresh Dar value for the exact civil day overrides the Survey Authority row. The Survey table is the backup.
- Past the end of the loaded table only, continue the month's days from the latest verified Dar observation (`dar_bridge`), never assuming a 30-day month — a day-29 anchor leaves the next day unknown (strict null). Interior gaps stay strict null.
- (Dec 9 2026, Yousef's decision: Dar issues the crescent sighting, so a disagreement means Dar is right and Survey is wrong. This supersedes the old Rule 27 behaviour where Survey stayed displayed and the user was asked to confirm.)

## 32. Fixed Night Update from BOTH Sources, 00:30 + 01:30 Retry
- A fixed night update runs at 00:30 with a 01:30 retry, refreshing from BOTH Dar Al-Ifta (daily date) and the Survey Authority (annual/monthly table) and writing both into the Dart sync state, so the midnight notification-scheduling run sees fresh values.
- The 00:30 fetch decides day 30 vs the new month (day-29 check); the 01:30 retry covers a late Dar update or a failed first fetch.
- On device boot (BOOT_COMPLETED), the native Hijri worker runs in the background without opening the app and applies the same Dar-wins rule, so a phone that was off overnight still shows the correct date in the morning (verified in the Dec 9 log: the worker ran 1 second after boot).

## 33. Ayah-on-Unlock Overlay — Opt-in, Never Wakes the Screen, Manual ✓ Only
- «آية عند فتح الهاتف» is the ayah OVERLAY ONLY (user-facing name fixed by Yousef 2026-12-16; never use the old name in UI text). The «الحفظ والتسميع» screen and its home tile are DELETED. Stats, reciter/bulk download, position pickers, tafsir book and after-ayah behaviour live in `NekhtemSettingsSection`, reached ONLY from the «آية عند فتح الهاتف» card at the top of the الورد اليومي tab opening `NekhtemScreen`; it is NOT in Settings.
- The ayah overlay is OPT-IN and OFF by default (`nekhtem_overlay_enabled`, default false). It must NEVER wake the screen: it arms while the screen is off and appears when the user opens the screen himself, same as the صلاتي overlay.
- It shares the SAME SYSTEM_ALERT_WINDOW permission as the صلاتي overlay. If صلاتي's permission is already granted, do NOT ask again — show it as enabled. If not granted, let the user enable it from the feature screen.
- Touch model: the central card displays the ayah and takes taps ONLY on itself; the surrounding flat light scrim area PASSES taps through (FLAG_NOT_TOUCHABLE visuals + FLAG_NOT_TOUCH_MODAL card).
- Card design (Yousef screenshot spec, 2026-12-17 — «زي كده بالظبط»): ornate bright-gold frame with a geometric lattice band along the top edge, logo medallion (gold circle + «عباد الرحمن» calligraphy) top-centre overlapping the frame with side flourishes, warm inner lighting like the app GoldCard (inner gradient + top glow, bright not gloomy). Top icon row, PHYSICAL positions: green ✓ far left, clock («لاحقًا») next, «؟» and play on the right — plain gold glyphs, 48dp targets, Arabic contentDescriptions, no ✕. Ayah large cream/gold centred, auto-shrinking, scrollable, NEVER truncated. Bottom row: LEFT = next ayah + share, centre «(سورة X - آية N) جـ J», RIGHT = previous ayah (Yousef: «يمين يرجع شمالي الآية اللي بعدها مش العكس» — never reversed). Ornaments are vector Canvas paths, never raster.
- Overlay background FOLLOWS THE APP THEME (Yousef, 2026-12-11: «خلفية النافذة حسب ثيم البرنامج»): Dart (`NekhtemOverlayThemeSync`, called from `ThemeCubit` at startup and on every theme/mode change) writes BOTH the light and dark palettes of the selected theme family plus the mode (`nekhtem_overlay_theme_*` prefs, derived from `app_themes.dart` colour schemes — never copy the theme table into Kotlin); native resolves at show time, deciding "system" from the current `UI_MODE_NIGHT`. It follows the MAIN app theme keys only, never the isolated Mushaf theme. Missing/incomplete prefs → the previous fixed dark-gold card (`0xEE1E1C1A`) as a safe fallback; the overlay must never fail because of a theme.
- ✓ commits IMMEDIATELY (Yousef, 2026-12-16): one tap records the read once, advances once (wrapping 114:6 → 1:1), clears the pending-overlay record and dismisses. There is NO confirm/undo state and NO delay timer. A synchronous re-entry guard makes a queued double tap a no-op.
- An ayah counts as read ONLY when the user presses ✓ (manual, immediate). Display, audio playback, scrolling, browsing, or snoozing ("لاحقًا") never count. Khatma progress is distinct ayahs marked read in the current cycle, out of 6,236; the khatma WRAPS after 114:6 back to 1:1.
- Play safety: the play button shows loading (spinner) / playing (pause icon, tap stops) / error (red ring + Toast «تعذّر تشغيل الصوت») — silence is FORBIDDEN (live silent failure 2026-12-10 12:17). Dart forwards player state via `nekhtemOverlayPlayState`; a 25s loading timeout forces the error state. Play ONCE and stop (original Nekhtem behaviour, verified from its APK); repeat/next only when the user explicitly enabled them in the feature settings (loop choice is persisted, `verse_player_loop`).
- Play fallback (Flutter engine dead) opens the app HOME and plays the ayah there (`nekhtem_play:<pos>` payload, no navigation — the old screen does not exist), with a Toast so it is never silent.
- Time window: always-on by default, OR a user-set window (`nekhtem_overlay_window_enabled` + start/end minutes of day; start > end = overnight). The gate applies to fresh shows on unlock only — an armed pending overlay and in-card browsing are never blocked.
- Tafsir is HIDDEN by default and appears ONLY when «؟» is pressed (Yousef, 2026-12-17: «التفسير يظهر لما ادوس علي علامة الاستفهام بس»), toggling under an ornamental divider with the book heading; card height adapts. Dart always prepares the tafsir text from the selected book — built-in or DOWNLOADED only, never a network fetch from the overlay path; switching between downloaded books happens in the tafsir sheet from the الورد اليومي entry. There is no show-tafsir toggle anymore.
- Bulk whole-reciter download SHOWS its (measured, labelled approximate) size and asks for confirmation before starting; it never starts silently.
- «آية عند فتح الهاتف» stats are SEPARATE from صلاتي and حاسب نفسك stats.
- Enabling the overlay toggle seeds the resume position when none is saved yet (defaults to 1:1, Al-Fatiha): without a saved `nekhtem_current_position` the native overlay silently skips (`no_current_position`), so enabling alone must be enough for the overlay to show. Enabling with an existing position leaves it untouched; disabling never touches the position.

## 34. Personal Mushaf Mistakes — Modes, Red Highlight, Drive Sync
- Mistakes belong to the PERSONAL MUSHAF (separate from Nekhtem/Wird). Mistake types are exactly 6: تشكيل، نطق، تبديل حرف، تبديل كلمة، حذف، زيادة. Mistakes are ALWAYS highlighted RED.
- Mode system: 3 toggles — Teacher (معلم) / Student (طالب) / General (عام). The feature works per enabled modes. If NONE is enabled, the mushaf is a NORMAL mushaf (no marking UI at all). Teacher and Student are MUTUALLY EXCLUSIVE (turning one ON turns the other OFF). General can combine with either or stand alone.
- Teacher mode supports MULTIPLE students (a student list); each student has their OWN mistakes. Teacher creates files for students; teacher↔student sync is via Drive. Private student data must NOT go in the public features repo.
- Marking is by long-press on a word ("علّم خطأ" in the VerseBottomSheet). The ayah-end ornament (﴿n﴾, position == word count + 1) is never markable.
- Whole-mushaf coverage (Yousef, 2026-12-16: «التعليم يكون في المصحف كله»): every reading surface renders through `SelectedMushafPageWidget` → `WbwPageWidget`/`OptionalMushafPageWidget`, so marking/red/jump work in full + min layouts, tablet, landscape, word-by-word highlight, optional formats, wird/Kahf (`WirdQuranWidget`, `isolated_wird_screen`) and auto-scroll. Long-press during an active audio session opens ONLY the mistake editor (never `setVerse` — the session is untouched) so tasmie' marking works while listening. The Personal Mushaf entry (modes/students/sharing) lives ONLY inside the mushaf (PageActionBar «المصحف الشخصي» + min-layout flag button); it has no standalone worship-hub tile (Yousef, 2026-12-17). Wird/Kahf default mistake context is تسميع. Surfaces that genuinely have no word identity stay unmarkable: the basmallah line (decorative, except Al-Fatiha 1:1 which renders as ayah words), ayah-level sheets (verse details/search/bookmarks — they jump to the page, marking happens there), share-card/video previews, wird page-image export capture, and the Nekhtem overlay (Rule 33, separate).
- Teacher↔student mistakes file (v1, 2026-12-16): export a chosen target (a teacher's student / own student / general) as versioned JSON (`format: ibad_mushaf_mistakes`, `formatVersion: 1`, student name + export date + app version) via the system share sheet; import merges into a chosen target — validate the WHOLE file first (corrupt/foreign/newer-version rejected in Arabic, zero partial writes), dedupe by word (existing word is skipped, never replaced/wiped; duplicates inside the file skipped), report added/skipped counts in Arabic. Scope/studentId in the file are never trusted — the import destination chosen by the user decides. Live Drive link (phase 2, Yousef approved 2026-12-17: «ملف درايف بيدي لينك باكسس وكل مرة اللينك ثابت بس الخطأ بيتغير» + other side pastes the link ONCE): one visible Drive JSON file per student (same versioned format), created by the teacher, anyone-with-link editor permission, constant share link; the other side pastes the link once to bind it to a chosen local target. Auto-upload to the same fileId on mistakes change (debounced), download+merge on opening Personal Mushaf + manual sync; merge is the v1 dedupe, never wipes; corrupt/foreign/deleted/revoked handled with clear Arabic errors and local data untouched. Scope: backup stays on narrow `drive.appdata`; the link requests the broader Drive scope only at link time with an Arabic explanation (drive.file cannot reach a file created by another account). Anyone holding the link can edit the file — owner can revoke the link permission on unlink. Implementation: `MistakesDriveLinkService` + `BackupService.driveLinkAuthHeaders`, UI section in `mistakes_share_actions.dart` on the modes screen.
- Per-letter / per-tashkeel marking (Yousef, 2026-12-14: «كل تشكيل لوحده ممكن اختاره في الكلمة ونفس الكلام للحروف… تشكيل حرف واحد مش الكلمة كلها»): the marking sheet lets him tap the exact letter (and, for تشكيل, the exact mark) inside the word; ONLY that part turns red. Stored as optional `letterIndex` (0-based grapheme: base letter + its marks; tatweel attaches to the previous letter) + `markIndex` on the mistake — null = whole word (all pre-2026-12-14 records, تبديل كلمة). تشكيل colours the targeted marks only (whole word / one letter's marks / one mark); نطق/تبديل حرف/حذف/زيادة with a chosen letter colour that letter (base + marks) only. In Unicode font mode (`unicode_single`, «الخط الرقمي — الإصدار الثاني» / `digital_khatt_v2`) the letter/mark itself is coloured. In PUA (page-glyph) mode — builtin renderer and optional page-glyph formats — the word is a single glyph with nothing to colour, so a precisely-scoped overlay marks ONLY the chosen part (Yousef, 2026-12-17: «التشكيل يعلم تشكيل بس والحرف يعلم الحرف ده بس مش كلو»): a letter mistake paints that letter's slice of the word width, a تشكيل mistake paints a thin red bar under that letter's slice (legacy whole-word تشكيل bars every marked letter). Slice positions are measured from the Unicode word's grapheme proportions (AmiriQuran caret offsets), so they track the letter closely but are an overlay estimate, not glyph-internal colouring. Both renderers (`WbwPageWidget` builtin + `OptionalMushafPageWidget`) go through `MushafWordText`, so full/min/tablet/landscape/wbw/optional/wird surfaces all scope identically. The whole-word red background remains ONLY for تبديل كلمة, letter types with no chosen letter, a tashkeel target with no marks, and the six split-exception ayahs where the Unicode word is unknown (letter still recorded).

## 35. Fajr Adhan Safety Nets — Pre-Fajr Check + Post-Fajr Verify (Dec 9 2026)
- On 2026-12-09 the Fajr adhan (alarm 100) was armed and verified at 00:01 yet never fired, while the pre-adhan (3000), the pre-adhan overlay (6000) and the Dhuhr adhan (101) fired normally; no cancel, reboot or re-schedule happened in between — a silent AlarmManager drop with no log trace. Fajr must therefore be verified twice, not just scheduled.
- Pre-Fajr self-check (alarm 874332, ~30 min before Fajr): if alarm 100 is missing, re-run scheduleToday. It MUST track the Fajr that 100 is actually scheduled for (`fajrAdhanEpoch`), never tomorrow's Fajr — arming for tomorrow's Fajr let the 00:01 midnight refresh replace the same-day check with the next day's before it ever fired, so the safety net never ran (Dec 9: armed 3x for Dec 10 04:37, never for Dec 9 04:37).
- Post-Fajr verify (alarm 874333, ~2 min after the Fajr that 100 covers): AlarmReceiver checks the existing `alarm_100_last_fired_ms` marker (AzkarNativePrefs, written by the adhan branch whenever 100 fires); if it is absent or older than that Fajr, the adhan was dropped — show the صلاتي prayer-focus overlay for Fajr SILENTLY via the same `PrayerFocusOverlay.show()` call the adhan branch makes (same overlay, same صلّيت / snooze buttons, same 60-min expiry + watchdog; no adhan audio, no notification). The adhan is NEVER fired late — Yousef's decision 2026-12-09: a late adhan could be mistaken for the next prayer. If the adhan DID fire, the verify does nothing (the normal overlay + watchdog already cover it). Skipped when the Fajr adhan mode is "none" (mode re-checked at verify time). The fallback deliberately does NOT write the fired marker, so a later check can still see the adhan missing. The expected Fajr epoch rides in the verify alarm's payload (`postfajr_verify:<epochMs>`).
- The pre-Fajr probe (`FLAG_NO_CREATE`) only proves the PendingIntent exists, not that AlarmManager will deliver it — it cannot catch a silent drop. Only the post-Fajr fired-marker check can.

## 36. Metallic Gold Buttons — Laz2a Recipe (Dec 17 2026)
- Primary buttons use the shared `MetallicButton` widget (`lib/core/widgets/metallic_button.dart`) with the metallic gold recipe measured from Yousef's Laz2a website live CSS (`.btn-metallic-gold`), approved by him 2026-12-17 («ده حلو ومعقول»): 135° diagonal gradient `#BF953F → #FCF6BA → #B38728 → #FBF5B7 → #AA771C` (the two near-white sheen stops are what make it read as polished metal, never flat yellow), 1px border `#C9A84C`, inset top highlight, soft shadow, dark bold text `#0F1520` (contrast ≥4.5:1 on every stop). Pressed shifts the gradient + gold glow `rgba(201,168,76,.5)`; disabled is muted grey-gold. Secondary buttons use `MetallicOutlinedButton`: black fill (cream in light) inside a metallic gradient frame with gold text.
- Material button themes cannot carry a gradient, so `goldLight`/`goldDark` carry a flat `#C9A84C` fallback (elevated/filled/outlined/text/FAB/selected chip) for any unmigrated/default button. New primary actions MUST use `MetallicButton`, not a flat-gold `ElevatedButton`.
- Exclusions never take the metallic recipe: the Mushaf reader (own theme), the azkar reader (preserved exactly), صلاتي status colours (green/orange/red stay), destructive red actions, and intentional white-on-gold-card buttons. Pure-black dark backgrounds are unchanged.

## 37. Bright Gold Card Frames + Inner Glow (Dec 17 2026)
- Cards/tiles use the shared `GoldCard` widget (`lib/core/design/widgets/gold_card.dart`): bright metallic-gold gradient frame (dark `#F7E2A4 → #E9CE85 → #D9B96A`, 1.5px, complete unclipped corners — content is clipped to the inner radius so title panels never square off the frame), soft gold outer glow, and a warm inner gradient with top-centre glow + top sheen line so the card separates from the page by inner light, not the frame alone. Yousef approved the preview 2026-12-17 and asked the dark inner glow BRIGHTER («خليه افتح سيكا في الدارك علشان ميبقاش كئيب وكاتم»): dark inner `#2A1D0B → #171006 → #0A0703` with a strong top glow. Light: frame a step deeper (`#E2C97E → #C9A84C → #B38728`) but still bright, surface `#FFFFFF → #FFF6E3`, warm soft shadow.
- The old orange/dark theme tones are GONE: dark `outlineVariant` `#4A3A1E` → `#D9B96A`, `secondary/tertiaryContainer` `#624000` → bright gold `#C9A84C` with dark text; card/dialog/menu/snackbar surfaces carry the lifted warm tone `#171006` with bright frames. Page/scaffold backgrounds stay PURE BLACK and grey background fills stay rejected (2026-12-15 rule) — the warm inner tone is a card surface, not a page background.
- Exclusions: Mushaf reader (own theme), azkar reader (preserved exactly), صلاتي status colours. New cards/tiles MUST use `GoldCard` (or the theme card style as fallback), never a dark-brown/orange frame or a flat black card with only a weak border.

## 38. After-Prayer Azkar Notification (أذكار بعد الصلاة, Dec 17 2026)
- Native-owned like morning/evening azkar: `NativeAzkarScheduler.scheduleAfterPrayerAzkar` + pure `AfterPrayerAzkarPolicy` (Dart mirror `lib/features/azkar/after_prayer_azkar_config.dart`; keep constants in sync). Deterministic IDs 2900..2904 (today Fajr..Isha) + 2910..2914 (tomorrow); every reschedule cancels all ten before re-arming — duplicates impossible, disabling cancels everything.
- Fires at prayer time + user delay (`azkar_after_prayer_delay_minutes`, default 15, clamped 0..60, ceiled to the minute so it never fires before the delay ends); past occurrences are dropped, never fired late. Mode `azkar_after_prayer_mode` (sound/silent_notif/none, default sound) + legacy bool `notif_azkar_after_prayer`, set in the same azkar alerts sheet as morning/evening; AlarmReceiver re-checks the toggle at fire time.
- Dated one-shots, never the fixed-clock daily chain: re-armed on midnight refresh, boot, package replace, timezone change, prayer-time/settings change (via `scheduleAzkar`), and topped up after each after-prayer firing. Quiet hours do NOT apply (Rule 19, azkar exempt like morning/evening); silent mode and device silent/vibrate honoured like the siblings. Payload `azkar_after_prayer` opens the الأذكار بعد الصلاة reader (`prayer.json`); small icon `ic_stat_azkar_after_prayer`, large image gold `ic_azkar_after_prayer.webp` — both branches must stay before the generic `payload.contains("prayer")` icon matches.
