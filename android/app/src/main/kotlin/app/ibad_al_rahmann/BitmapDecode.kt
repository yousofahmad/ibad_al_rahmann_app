package app.ibad_al_rahmann

import android.content.res.Resources
import android.graphics.Bitmap
import android.graphics.BitmapFactory

/**
 * Full-quality resource decoding for notification large icons.
 *
 * The Play Console BitmapFactory warning referred to the store build;
 * Yousef explicitly does not want the notification artwork shrunk again.
 * Keep the source resolution intact, while validating the resource and
 * returning null instead of letting a decode failure break a notification.
 */
object BitmapDecode {
    fun decodeResourceFullQuality(resources: Resources, resId: Int): Bitmap? {
        if (resId == 0) return null
        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeResource(resources, resId, bounds)
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) {
                null
            } else {
                BitmapFactory.decodeResource(resources, resId)
            }
        } catch (_: Exception) {
            null
        } catch (_: OutOfMemoryError) {
            null
        }
    }
}
