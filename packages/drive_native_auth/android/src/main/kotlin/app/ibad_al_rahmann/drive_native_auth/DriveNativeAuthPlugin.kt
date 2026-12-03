package app.ibad_al_rahmann.drive_native_auth

import android.accounts.Account
import android.accounts.AccountManager
import android.accounts.AuthenticatorException
import android.accounts.OperationCanceledException
import android.content.Context
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException

/**
 * Silent Google Drive access tokens for background sync.
 *
 * Problem (proven on-device, Dec 2026): `google_sign_in` 7.x restores the
 * session through Credential Manager, which needs a visible Activity. The
 * hourly auto-sync runs in an `AndroidAlarmManager` background isolate with
 * no Activity, so the plugin's silent restore returns null in ~20ms on
 * every hourly attempt — even right after a successful foreground sign-in.
 *
 * Fix: ask Android's [AccountManager] for an access token for the
 * `drive.appdata` scope. The scope grant from the one foreground sign-in
 * is recorded server-side against the app's Android OAuth client (package
 * name + SHA-1), and the on-device Google account can mint a fresh token
 * for that grant with no UI. This plugin is a real Flutter plugin (not an
 * app-local class) precisely so `FlutterEngine` auto-registers it — via
 * `GeneratedPluginRegistrant` — in background engines too. App-local
 * plugins are not in the registrant and their channels throw
 * `MissingPluginException` in background isolates.
 *
 * Security:
 * - `notifyAuthFailure` is false: this can never pop UI from the
 *   background. If interaction is required, it fails closed and Dart falls
 *   back to the pending-foreground-sync path.
 * - No token is ever logged. Only the token string crosses the channel,
 *   held in Dart memory for one sync run and never persisted.
 * - No refresh token is stored by the app and no client secret is involved.
 */
class DriveNativeAuthPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "app.ibad_al_rahmann/drive_native_auth"

        /** Token type for AccountManager: OAuth2 token for the Drive appdata scope. */
        const val DRIVE_APPDATA_TOKEN_TYPE =
            "oauth2:https://www.googleapis.com/auth/drive.appdata"
        const val ACCOUNT_TYPE_GOOGLE = "com.google"

        private const val GET_TOKEN_TIMEOUT_SECONDS = 25L
    }

    private lateinit var context: Context
    private var channel: MethodChannel? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, CHANNEL)
        channel?.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getDriveAccessToken" -> {
                val email = call.argument<String>("email")
                if (email.isNullOrBlank()) {
                    result.error("NO_EMAIL", "No account email supplied", null)
                    return
                }
                // AccountManager.getAuthToken blocks — never on the platform thread.
                Thread {
                    val outcome = fetchAccessToken(email)
                    Handler(Looper.getMainLooper()).post {
                        when (outcome) {
                            is TokenOutcome.Available ->
                                result.success(outcome.token)
                            is TokenOutcome.Unavailable ->
                                result.error("UNAVAILABLE", outcome.reason, null)
                        }
                    }
                }.start()
            }
            "invalidateDriveAccessToken" -> {
                val token = call.argument<String>("token")
                if (token.isNullOrBlank()) {
                    result.success(null)
                    return
                }
                Thread {
                    try {
                        val am = context
                            .getSystemService(Context.ACCOUNT_SERVICE) as AccountManager
                        am.invalidateAuthToken(ACCOUNT_TYPE_GOOGLE, token)
                    } catch (_: Exception) {
                        // Best effort: a stale token simply expires.
                    }
                    Handler(Looper.getMainLooper()).post { result.success(null) }
                }.start()
            }
            else -> result.notImplemented()
        }
    }

    private sealed interface TokenOutcome {
        data class Available(val token: String) : TokenOutcome
        data class Unavailable(val reason: String) : TokenOutcome
    }

    private fun fetchAccessToken(email: String): TokenOutcome {
        return try {
            val am = context.getSystemService(Context.ACCOUNT_SERVICE) as AccountManager
            // The account object is built from the saved email: no account
            // enumeration, so no GET_ACCOUNTS permission is needed.
            val account = Account(email, ACCOUNT_TYPE_GOOGLE)
            // notifyAuthFailure=false: never show UI. getResult blocks until
            // the authenticator answers (cached token or a silent refresh
            // via the device's stored Google credentials).
            val bundle: Bundle? = am.getAuthToken(
                account,
                DRIVE_APPDATA_TOKEN_TYPE,
                false,
                null,
                null,
            ).getResult(GET_TOKEN_TIMEOUT_SECONDS, TimeUnit.SECONDS)
            val token = bundle?.getString(AccountManager.KEY_AUTHTOKEN)
            if (!token.isNullOrBlank()) {
                TokenOutcome.Available(token)
            } else if (bundle?.containsKey(AccountManager.KEY_INTENT) == true) {
                // The grant needs user interaction — fail closed; the Dart
                // side falls back to the pending-foreground-sync path.
                TokenOutcome.Unavailable("interaction_required")
            } else {
                TokenOutcome.Unavailable("no_token_returned")
            }
        } catch (e: OperationCanceledException) {
            TokenOutcome.Unavailable("operation_cancelled")
        } catch (e: AuthenticatorException) {
            TokenOutcome.Unavailable("authenticator_error")
        } catch (e: IOException) {
            TokenOutcome.Unavailable("network_error")
        } catch (e: TimeoutException) {
            TokenOutcome.Unavailable("timeout")
        } catch (e: Exception) {
            // Never include the token or account details in the reason.
            TokenOutcome.Unavailable("error_${e.javaClass.simpleName}")
        }
    }
}
