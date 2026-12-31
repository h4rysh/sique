package com.h4rysh.sique

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.widget.RemoteViews

/**
 * Compact 2×2 glanceable Calorie Ring widget with a 1-tap `+` quick-log button.
 */
class SiqueCompactRingWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        val ownedIds = appWidgetManager.getAppWidgetIds(
            ComponentName(context, SiqueCompactRingWidgetProvider::class.java)
        ).toSet()
        val validIds = appWidgetIds.filter { ownedIds.contains(it) }.toIntArray()
        if (validIds.isNotEmpty()) {
            updateWidgets(context, appWidgetManager, validIds)
        }
    }

    companion object {
        fun updateWidgets(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetIds: IntArray
        ) {
            val snap = SiqueWidgetStateStore.readSnapshot(context)
            val ringBitmap = SiqueWidgetRingRenderer.renderCompactRing(
                context,
                consumed = if (snap.isCleared || snap.isStaleDay) 0 else snap.kcalConsumed,
                target = if (snap.isCleared || snap.isStaleDay) 0 else snap.kcalTarget,
            )

            val openDashboard = SiqueWidgetActions.createPendingIntent(
                context,
                SiqueWidgetActions.ACTION_OPEN_DASHBOARD,
                requestCode = 2001,
            )
            val searchFood = SiqueWidgetActions.createPendingIntent(
                context,
                SiqueWidgetActions.ACTION_SEARCH_FOOD,
                requestCode = 2002,
            )

            for (appWidgetId in appWidgetIds) {
                val views = RemoteViews(context.packageName, R.layout.sique_compact_ring_widget)
                views.setImageViewBitmap(R.id.widget_compact_ring_image, ringBitmap)
                views.setTextViewText(R.id.widget_compact_value, snap.formatCompactNumber())
                views.setTextViewText(R.id.widget_compact_label, snap.formatCompactSublabel())
                views.setOnClickPendingIntent(R.id.widget_compact_root, openDashboard)
                views.setContentDescription(
                    R.id.widget_compact_root,
                    "Sique calorie ring, ${snap.formatCaloriesHeadline()}"
                )
                views.setOnClickPendingIntent(R.id.widget_compact_btn_add, searchFood)
                appWidgetManager.updateAppWidget(appWidgetId, views)
            }
        }
    }
}
