# drive_native_auth

Silent Google Drive access tokens for Ibad Al-Rahmann background sync.

## Why

`google_sign_in` 7.x restores the session through Credential Manager, which
needs a visible Activity. The hourly auto-sync runs in an
`AndroidAlarmManager` background isolate with no Activity, so the plugin's
silent restore returns null in ~20ms on every hourly attempt — proven
on-device (Dec 2026), even right after a successful foreground sign-in.

The scope grant from the one foreground sign-in is recorded server-side
against the app's Android OAuth client (package name + SHA-1). Android's
`AccountManager` can mint a fresh access token for that same grant with no
UI — that is what this plugin does.

## Design

- Local Flutter plugin package (not an app-local class) so `FlutterEngine`
  auto-registers it via `GeneratedPluginRegistrant` in background engines
  too. App-local plugins are not in the registrant and their channels throw
  `MissingPluginException` in background isolates.
- `getDriveAccessToken(email)`: `AccountManager.getAuthToken` with token
  type `oauth2:https://www.googleapis.com/auth/drive.appdata`,
  `notifyAuthFailure=false`, on a worker thread with a 25s timeout.
  Returns the token, or an `UNAVAILABLE` error (interaction required, no
  grant, network/authenticator error, timeout). Never shows UI.
- `invalidateDriveAccessToken(token)`: drops a cached token after a 401 so
  the next fetch mints a fresh one.
- No token is ever logged or persisted; no refresh token is stored by the
  app; no client secret is involved (the server-auth-code exchange would
  need the web client secret on a backend — Google's "Enabling Server-Side
  Access" doc — and this app has no backend, so that path was rejected).

## Verification status

- Dart wrapper: unit-tested (`test/drive_native_auth_test.dart`).
- Kotlin: **cannot be compiled in this VM (no Android SDK)** — must be
  proven by building on Yousef's machine.
- On-device proof still needed: background sync succeeds after one
  foreground sign-in, with no account picker.
