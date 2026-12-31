package com.h4rysh.sique

import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF

/**
 * Renders bounded anti-aliased `ARGB_8888` calorie arc/ring bitmaps for
 * `RemoteViews`, staying well below Android's 1 MB Binder transaction limit.
 */
object SiqueWidgetRingRenderer {
    private const val ARC_WIDTH = 240
    private const val ARC_HEIGHT = 132
    private const val RING_SIZE = 220

    private fun isNightMode(context: Context): Boolean =
        (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
            Configuration.UI_MODE_NIGHT_YES

    fun renderDashboardArc(
        context: Context,
        consumed: Int,
        target: Int,
    ): Bitmap {
        val bitmap = Bitmap.createBitmap(ARC_WIDTH, ARC_HEIGHT, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val night = isNightMode(context)

        val trackColor = if (night) 0xFF28282D.toInt() else 0xFFE6E9F0.toInt()
        val accentColor = if (night) 0xFFFF375F.toInt() else 0xFFC4163C.toInt()
        val overColor = if (night) 0xFF818CF8.toInt() else 0xFF4F46E5.toInt()

        val strokeWidth = 18f
        val inset = strokeWidth / 2f + 4f
        val radius = minOf(ARC_WIDTH / 2f, ARC_HEIGHT.toFloat()) - inset
        val cx = ARC_WIDTH / 2f
        val cy = ARC_HEIGHT - inset
        val oval = RectF(cx - radius, cy - radius, cx + radius, cy + radius)

        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            this.strokeWidth = strokeWidth
            strokeCap = Paint.Cap.ROUND
            color = trackColor
        }
        canvas.drawArc(oval, 180f, 180f, false, paint)

        val ratio = if (target > 0) (consumed.toFloat() / target.toFloat()).coerceAtLeast(0f) else 0f
        val sweep = (ratio.coerceAtMost(1f)) * 180f
        if (sweep > 0.5f) {
            paint.color = if (ratio > 1f) overColor else accentColor
            canvas.drawArc(oval, 180f, sweep, false, paint)
        }
        return bitmap
    }

    fun renderCompactRing(
        context: Context,
        consumed: Int,
        target: Int,
    ): Bitmap {
        val bitmap = Bitmap.createBitmap(RING_SIZE, RING_SIZE, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val night = isNightMode(context)

        val trackColor = if (night) 0xFF28282D.toInt() else 0xFFE6E9F0.toInt()
        val accentColor = if (night) 0xFFFF375F.toInt() else 0xFFC4163C.toInt()
        val overColor = if (night) 0xFF818CF8.toInt() else 0xFF4F46E5.toInt()

        val strokeWidth = 20f
        val inset = strokeWidth / 2f + 6f
        val oval = RectF(inset, inset, RING_SIZE - inset, RING_SIZE - inset)

        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            this.strokeWidth = strokeWidth
            strokeCap = Paint.Cap.ROUND
            color = trackColor
        }
        canvas.drawArc(oval, -90f, 360f, false, paint)

        val ratio = if (target > 0) (consumed.toFloat() / target.toFloat()).coerceAtLeast(0f) else 0f
        val sweep = (ratio.coerceAtMost(1f)) * 360f
        if (sweep > 0.5f) {
            paint.color = if (ratio > 1f) overColor else accentColor
            canvas.drawArc(oval, -90f, sweep, false, paint)
        }
        return bitmap
    }
}
