# Play / platform deadlines 2027 — status

Checked 2027-01-01 against the current head.

## 2027-02-01 — 16 KB page size (blocking)

FFmpeg native libraries verified 16 KB-aligned at the pinned
version (see `android-16kb-page-size.md`). `useLegacyPackaging`
is false. Remaining proof is the built-AAB check
(`zipalign -c -P 16` + `readelf` LOAD Align >= 0x4000) and the
Play Console bundle report before upload; other native deps are
mainstream but only the bundle proves them.

## 2027-02-15 — memory vitals + DEX

- Notification large images decode at full source resolution by
  Yousef's explicit decision (never downscale again). Largest is
  `ic_isha.png` 1024x1024 = 4 MB decoded; gold large images are
  384-512 px = 0.6-1 MB. Far under background bitmap limits.
- `widget_wide_preview.webp` was 4316x1280 (21 MB decoded by the
  launcher widget picker, 1.4 MB file); resized to 1080x320
  (preview only, widget artwork untouched).
- Release build: R8 minify + shrinkResources already on.
- Still to read from Play Console (Yousef's account): Android
  vitals memory P90 before the deadline. Not guessable from code.

## 2027-04 — zero-tap sign-in

Drive sign-in already restores without a tap:
`attemptLightweightAuthentication()` runs before any interactive
`authenticate()`, and authorization headers are requested with
`promptIfNecessary: false` first (backup_service.dart). The
interactive prompt only appears when the user explicitly connects
Drive or a grant is genuinely missing. Whether Google counts an
optional third-party-service (Drive) sign-in under the zero-tap
rule is not settled in the published text; if it does, the
remaining work is Credential Manager Restore Credentials, which
needs Yousef's decision because it changes the sign-in flow.

## 2027-08 — target API 37

Already target/compileSdk 37. Nothing to do; API 37 behaviour
changes are live in the current build and are device-tested with
the normal checklist, not in August.

## iOS deadlines

No iOS release exists. iOS 27 SDK / iPhone Duo only matter if
Yousef decides to publish on the App Store.
