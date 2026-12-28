package app.ibad_al_rahmann

import android.content.Context
import android.content.Intent
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build

class FlipToMuteManager(private val context: Context) : SensorEventListener {
    private var sensorManager: SensorManager? = null
    private var accelerometer: Sensor? = null
    private var isListening = false

    // Require an explicit transition from Face-Up to Face-Down.
    // If the phone was already face-down when adhan started, it MUST keep ringing
    // until the user flips it face-up and then flat face-down again.
    private var wasFaceUp = false

    // Prevent repeated triggers on a single flip (debounce)
    private var lastMuteTime = 0L
    private val MUTE_COOLDOWN_MS = 3000L

    fun startListening() {
        if (isListening) {
            NativeLogger.logEvent(context, "flip_to_mute_listening", mapOf("outcome" to "already_listening"))
            return
        }

        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val enabled = prefs.getBoolean("flutter.flip_to_mute", false)
        if (!enabled) {
            NativeLogger.logEvent(context, "flip_to_mute_listening", mapOf("outcome" to "skipped", "reason" to "feature_disabled"))
            return
        }

        sensorManager = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
        accelerometer = sensorManager?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)

        // Phone might already be face-down on a table when the adhan
        // starts: that must NOT mute it. Only an explicit flip from
        // face-up to flat face-down during playback mutes.
        wasFaceUp = false
        lastMuteTime = 0L

        val sensor = accelerometer
        if (sensor == null) {
            NativeLogger.logEvent(context, "flip_to_mute_listening", mapOf("outcome" to "skipped", "reason" to "accelerometer_unavailable"))
            return
        }
        val registered = sensorManager?.registerListener(this, sensor, SensorManager.SENSOR_DELAY_NORMAL) == true
        isListening = registered
        NativeLogger.logEvent(
            context, "flip_to_mute_listening",
            mapOf("outcome" to if (registered) "started" else "register_failed"),
        )
    }

    fun stopListening() {
        if (!isListening) {
            NativeLogger.logEvent(context, "flip_to_mute_stopped", mapOf("outcome" to "not_listening"))
            return
        }
        try {
            sensorManager?.unregisterListener(this)
        } catch (e: Exception) {
            NativeLogger.logFailure(context, "flip_sensor_unregister_failed", e)
        }
        isListening = false
        sensorManager = null
        accelerometer = null
        NativeLogger.logEvent(context, "flip_to_mute_stopped", mapOf("outcome" to "stopped"))
    }

    override fun onSensorChanged(event: SensorEvent?) {
        if (event?.sensor?.type != Sensor.TYPE_ACCELEROMETER) return
        val x = event.values[0]
        val y = event.values[1]
        val z = event.values[2]

        // Phone is face-up (or upright in hand) — arm the trigger for the next flat face-down flip
        if (z > 3.0f || (z > -2.0f && Math.abs(z) > Math.abs(x) && Math.abs(z) > Math.abs(y))) {
            wasFaceUp = true
        }

        // Phone must be TRULY flat face-down (not in a pocket or tilted vertically/horizontally):
        // 1. z must be strongly negative (pointing straight down into surface): z < -8.0f
        // 2. x and y tilt must be small: Math.abs(x) < 3.5f && Math.abs(y) < 3.5f (prevents pocket/vertical/slanted false triggers)
        // 3. wasFaceUp IS required: already-face-down at start keeps ringing.
        // 4. Cooldown passed
        val isFlatFaceDown = z < -8.0f && Math.abs(x) < 3.5f && Math.abs(y) < 3.5f
        val now = System.currentTimeMillis()

        if (isFlatFaceDown && wasFaceUp && (now - lastMuteTime) > MUTE_COOLDOWN_MS) {
            NativeLogger.log(context, "FlipToMute: explicit flip muted playback")
            lastMuteTime = now
            wasFaceUp = false // Disarm so it doesn't re-trigger
            try {
                // Stop audio in PrayerNotificationService
                val stopAdhanIntent = Intent(context, AdhanSoundService::class.java).apply {
                    action = "STOP_SOUND"
                }
                // Explicit flip-to-mute stop: startService only, never
                // startForegroundService for a STOP (rule 43).
                try { context.startService(stopAdhanIntent) } catch (e: Exception) { NativeLogger.logFailure(context, "flip_stop_service_failed", e) }

                // Case 25: flip mutes unlock salawat too.
                try {
                    ScreenUnlockReceiver.stopSalawat(context, "flip_to_mute")
                } catch (e: Exception) { NativeLogger.logFailure(context, "flip_stop_salawat_failed", e) }

                // Also broadcast to NotificationDismissReceiver for any legacy stop handlers
                val stopGeneralIntent = Intent(context, NotificationDismissReceiver::class.java).apply {
                    action = "app.ibad_al_rahmann.ACTION_STOP_SOUND"
                }
                context.sendBroadcast(stopGeneralIntent)
            } catch (e: Exception) {
                NativeLogger.logFailure(context, "flip_to_mute_failed", e)
            }
            stopListening()
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
}
