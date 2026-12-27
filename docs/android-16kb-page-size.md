# Android 16 KB page size — status and pin

Case 53 (2026-12-27).

## What Play requires

From 2025-11-01, new apps and updates targeting Android 15+
(API 35+) must support 16 KB memory page sizes on 64-bit devices.
We target API 37, so this applies. Two things must hold:

1. Native `.so` libraries must be ELF-aligned to 16 KB
   (`LOAD` segments aligned 0x4000), and
2. `.so` files inside the APK/AAB must be zip-aligned to 16 KB
   when stored uncompressed — AGP does this when
   `packaging.jniLibs.useLegacyPackaging = false`.

## What we pinned

- `android/app/build.gradle.kts`:
  ```kotlin
  packaging {
      jniLibs {
          useLegacyPackaging = false
      }
  }
  ```
  This is the AGP-recommended setting; it also keeps native libs
  uncompressed + aligned in the bundle. It does not change app
  behaviour. (If a future AGP removes the DSL, delete the block —
  `false` is the modern default.)

## The risk: FFmpeg

- Pinned: `ffmpeg_kit_flutter_new_video: ^2.5.7`
  (pubspec.yaml / pubspec.lock 2.5.7,
  `ffmpeg_kit_flutter_platform_interface 0.2.1`).
- Upstream status (checked 2026-12-28): latest is 4.0.2, whose
  changelog states every arm64/x86_64 FFmpeg library is fully
  16 KB aligned (RELRO segment included) and that the LOAD
  segments already were aligned in earlier releases — so 2.5.7
  is expected to pass Play's LOAD-alignment check, but only the
  built-AAB check below proves it. 4.0.2 requires Flutter 3.41+
  and is a major-version jump (FFmpeg 9.1), so it was NOT bumped
  blind: bump only with a full video-export device retest.
- Other native deps (just_audio, sqflite, hive, firebase, etc.)
  are mainstream and current versions are 16 KB-aligned, but the
  same built-artifact check below is the only proof.

## Verification (must run on the release AAB before upload)

```bash
# 1) Zip alignment of stored .so files (needs build-tools zipalign)
zipalign -c -P 16 -v 4 app-release.aab   # or the universal APK

# 2) ELF LOAD alignment of every arm64 .so inside the bundle
unzip -o app-release.aab -d /tmp/aab-check
for so in $(find /tmp/aab-check -path '*arm64-v8a*' -name '*.so'); do
  echo "$so"
  readelf -lW "$so" | grep LOAD
done
# Every LOAD Align must be >= 0x4000.
```

Play Console also reports 16 KB compliance on the uploaded
bundle (Release → App bundle explorer / pre-launch report)
before rollout — check there first; it is authoritative.

## If FFmpeg fails the check

Options, in order:
1. Bump `ffmpeg_kit_flutter_new_video` to a release whose
   changelog explicitly states 16 KB-aligned native libraries,
   re-run the check above (offline pub: bump only when the new
   version is in the local pub cache / network is available).
2. If no aligned release exists, replace the encoder path
   (e.g. MediaCodec via a platform channel) — large change,
   needs Yousef's decision.
3. Do NOT ship `useLegacyPackaging = true` as a workaround:
   it does not fix ELF alignment and Play still rejects.
