# Google Play declarations — Ibad Al-Rahmann

Case 46 (2026-12-27). Only NEW declarations are written out here.
Everything already declared and justified in Play Console for
previous releases (exact alarm, full-screen intent, notification
policy access, overlay, battery-optimization exemption, special-use
foreground services for the persistent prayer bar and the
unlock-ayah/salawat host, media-playback FGS for Quran audio)
stays as previously justified — do not re-declare or change its
wording unless Play asks.

## New: video-export foreground service

If/when the Quran-video export runs under a foreground service
(case 50: export continues after leaving the creator screen, with
a progress notification), declare it as follows.

- **Permission:** `FOREGROUND_SERVICE` (already in the manifest)
  plus the type-specific permission matching the chosen type.
- **Recommended type:** `dataSync` is NOT appropriate for local
  encoding. Use `specialUse` (already declared:
  `FOREGROUND_SERVICE_SPECIAL_USE`) with subtype:
  > "User-initiated Quran video export: encodes a short MP4
  > (recitation audio + verse captions over a user-chosen
  > background) on-device with FFmpeg. The export is started
  > explicitly by the user, shows a progress notification, and
  > must not be killed when the user leaves the export screen
  > or locks the phone, otherwise the encode is lost."
- **Why it cannot be deferred:** the encode is a single
  user-requested job producing a file the user is waiting for;
  WorkManager deferral would delay it unpredictably and cannot
  show live encode progress. It runs only while an export is
  active and stops immediately on completion/cancel.
- **User visibility:** ongoing low-importance progress
  notification (`quran_video_export_v1` channel) with percent,
  replaced by a completion notification; explicit cancel button
  in the app.
- **Demo video for Play review:** open منشئ فيديو القرآن → pick
  background/verses → إنشاء الفيديو → leave the screen → show the
  progress notification → completion notification → save/share.

### Current state (honest note)

As of this writing the export runs in the app process on the
app-level singleton (`QuranVideoExportService.instance`) with a
progress/completion notification via flutter_local_notifications;
no dedicated FGS has been added yet (that needs native work).
The declaration above is ready to paste the moment the FGS lands —
do not submit it before the service actually ships, Play rejects
declarations for unused types.
