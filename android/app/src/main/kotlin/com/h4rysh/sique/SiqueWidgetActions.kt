package com.h4rysh.sique

import android.app.PendingIntent
import android.content.Context
import android.content.Intent

/**
 * Shared allowlist and [PendingIntent] factory for Sique home-screen widgets.
 */
object SiqueWidgetActions {
    const val EXTRA_WIDGET_ACTION = "sique_widget_action"

    const val ACTION_OPEN_DASHBOARD = "open_dashboard"
    const val ACTION_SEARCH_FOOD = "search_food"
    const val ACTION_SCAN_BARCODE = "scan_barcode"
    const val ACTION_QUICK_ADD = "quick_add"
    const val ACTION_LOG_WEIGHT = "log_weight"

    private val allowedActions = setOf(
        ACTION_OPEN_DASHBOARD,
        ACTION_SEARCH_FOOD,
        ACTION_SCAN_BARCODE,
        ACTION_QUICK_ADD,
        ACTION_LOG_WEIGHT,
    )

    fun sanitize(raw: String?): String? =
        if (raw != null && allowedActions.contains(raw)) raw else null

    fun createPendingIntent(
        context: Context,
        action: String,
        requestCode: Int,
    ): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(EXTRA_WIDGET_ACTION, action)
        }
        return PendingIntent.getActivity(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }
}
