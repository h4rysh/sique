package com.h4rysh.sique

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.widget.RemoteViews

/**
 * Compact 4×1 Quick-Action Strip (`Search`, `Scan`, `Quick`, `Weight`).
 */
class SiqueQuickActionsWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        val ownedIds = appWidgetManager.getAppWidgetIds(
            ComponentName(context, SiqueQuickActionsWidgetProvider::class.java)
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
            val searchFood = SiqueWidgetActions.createPendingIntent(
                context,
                SiqueWidgetActions.ACTION_SEARCH_FOOD,
                requestCode = 3001,
            )
            val scanBarcode = SiqueWidgetActions.createPendingIntent(
                context,
                SiqueWidgetActions.ACTION_SCAN_BARCODE,
                requestCode = 3002,
            )
            val quickAdd = SiqueWidgetActions.createPendingIntent(
                context,
                SiqueWidgetActions.ACTION_QUICK_ADD,
                requestCode = 3003,
            )
            val logWeight = SiqueWidgetActions.createPendingIntent(
                context,
                SiqueWidgetActions.ACTION_LOG_WEIGHT,
                requestCode = 3004,
            )

            for (appWidgetId in appWidgetIds) {
                val views = RemoteViews(context.packageName, R.layout.sique_quick_actions_widget)
                views.setOnClickPendingIntent(R.id.widget_qa_search, searchFood)
                views.setOnClickPendingIntent(R.id.widget_qa_barcode, scanBarcode)
                views.setOnClickPendingIntent(R.id.widget_qa_quick_add, quickAdd)
                views.setOnClickPendingIntent(R.id.widget_qa_weigh_in, logWeight)
                appWidgetManager.updateAppWidget(appWidgetId, views)
            }
        }
    }
}
