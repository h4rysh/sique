package com.h4rysh.sique

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.widget.RemoteViews

/**
 * Main 4×2 (resizable down to 3×2) Calorie Arc + P/C/F progress bars + quick
 * Log Food / Weigh-In deep-link buttons.
 */
class SiqueMacroWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        val ownedIds = appWidgetManager.getAppWidgetIds(
            ComponentName(context, SiqueMacroWidgetProvider::class.java)
        ).toSet()
        val validIds = appWidgetIds.filter { ownedIds.contains(it) }.toIntArray()
        if (validIds.isNotEmpty()) {
            updateWidgets(context, appWidgetManager, validIds)
        }
    }

    companion object {
        private fun formatMacroRemaining(value: Int, isCleared: Boolean, isStaleDay: Boolean): String = when {
            isCleared || isStaleDay -> "—"
            value < 0 -> "+${SiqueWidgetSnapshot.formatInt(-value)}g"
            else -> "${SiqueWidgetSnapshot.formatInt(value)}g left"
        }

        fun updateWidgets(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetIds: IntArray
        ) {
            val snap = SiqueWidgetStateStore.readSnapshot(context)
            val arcBitmap = SiqueWidgetRingRenderer.renderDashboardArc(
                context,
                consumed = if (snap.isCleared || snap.isStaleDay) 0 else snap.kcalConsumed,
                target = if (snap.isCleared || snap.isStaleDay) 0 else snap.kcalTarget,
            )

            val openDashboard = SiqueWidgetActions.createPendingIntent(
                context,
                SiqueWidgetActions.ACTION_OPEN_DASHBOARD,
                requestCode = 1001,
            )
            val searchFood = SiqueWidgetActions.createPendingIntent(
                context,
                SiqueWidgetActions.ACTION_SEARCH_FOOD,
                requestCode = 1002,
            )
            val logWeight = SiqueWidgetActions.createPendingIntent(
                context,
                SiqueWidgetActions.ACTION_LOG_WEIGHT,
                requestCode = 1003,
            )

            for (appWidgetId in appWidgetIds) {
                val views = RemoteViews(context.packageName, R.layout.sique_macro_widget)
                views.setImageViewBitmap(R.id.widget_arc_image, arcBitmap)
                views.setTextViewText(R.id.widget_calories, snap.formatCaloriesHeadline())
                views.setTextViewText(
                    R.id.widget_subtitle,
                    when {
                        snap.isCleared -> "Open to sign in"
                        snap.isStaleDay -> "Open to refresh"
                        snap.kcalTarget > 0 ->
                            "${SiqueWidgetSnapshot.formatInt(snap.kcalConsumed)} / ${SiqueWidgetSnapshot.formatInt(snap.kcalTarget)}"
                        else -> "Today"
                    }
                )

                views.setTextViewText(
                    R.id.widget_protein_text,
                    formatMacroRemaining(snap.proteinRemaining, snap.isCleared, snap.isStaleDay)
                )
                views.setProgressBar(
                    R.id.widget_protein_bar,
                    100,
                    snap.progressPercent(snap.proteinConsumed, snap.proteinTarget),
                    false
                )

                views.setTextViewText(
                    R.id.widget_carbs_text,
                    formatMacroRemaining(snap.carbsRemaining, snap.isCleared, snap.isStaleDay)
                )
                views.setProgressBar(
                    R.id.widget_carbs_bar,
                    100,
                    snap.progressPercent(snap.carbsConsumed, snap.carbsTarget),
                    false
                )

                views.setTextViewText(
                    R.id.widget_fat_text,
                    formatMacroRemaining(snap.fatRemaining, snap.isCleared, snap.isStaleDay)
                )
                views.setProgressBar(
                    R.id.widget_fat_bar,
                    100,
                    snap.progressPercent(snap.fatConsumed, snap.fatTarget),
                    false
                )

                views.setOnClickPendingIntent(R.id.widget_root, openDashboard)
                views.setContentDescription(
                    R.id.widget_root,
                    "Sique daily summary, ${snap.formatCaloriesHeadline()}, " +
                        "Protein ${formatMacroRemaining(snap.proteinRemaining, snap.isCleared, snap.isStaleDay)}, " +
                        "Carbs ${formatMacroRemaining(snap.carbsRemaining, snap.isCleared, snap.isStaleDay)}, " +
                        "Fat ${formatMacroRemaining(snap.fatRemaining, snap.isCleared, snap.isStaleDay)}"
                )
                views.setOnClickPendingIntent(R.id.widget_btn_log_food, searchFood)
                views.setOnClickPendingIntent(R.id.widget_btn_weigh_in, logWeight)
                appWidgetManager.updateAppWidget(appWidgetId, views)
            }
        }
    }
}
