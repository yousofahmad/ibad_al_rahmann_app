package app.ibad_al_rahmann

import android.content.res.Resources
import android.graphics.Bitmap
import android.graphics.BitmapFactory

/**
 * Downsampled resource decoding (Play performance alert: BitmapFactory
 * without inSampleSize decodes the full-size image into memory).
 * Notification large icons render at ~64dp, so 256px is ample even
 * on xxxhdpi; decoding a 512px+ source at full size only wastes RAM
 * and can OOM in a background service.
 */
object BitmapDecode {
    const val LARGE_ICON_MAX_PX = 256

    fun decodeResourceDownsampled(
        resources: Resources,
        resId: Int,
        maxDimensionPx: Int = LARGE_ICON_MAX_PX,
    ): Bitmap? {
        if (resId == 0) return null
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeResource(resources, resId, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        var sample = 1
        while (bounds.outWidth / (sample * 2) >= maxDimensionPx &&
            bounds.outHeight / (sample * 2) >= maxDimensionPx
        ) {
            sample *= 2
        }
        val options = BitmapFactory.Options().apply {
            inSampleSize = sample
            // Bounds already account for density; do not scale again.
            inScaled = false
        }
        return BitmapFactory.decodeResource(resources, resId, options)
    }
}
