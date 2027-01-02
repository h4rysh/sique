package com.h4rysh.sique

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.util.Log
import java.text.NumberFormat
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors

/**
 * Snapshot of daily nutrition values read by all Sique home-screen widgets.
 */
data class SiqueWidgetSnapshot(
    val isCleared: Boolean,
    val isStaleDay: Boolean,
    val kcalRemaining: Int,
    val kcalConsumed: Int,
    val kcalTarget: Int,
    val proteinRemaining: Int,
    val proteinConsumed: Int,
    val proteinTarget: Int,
    val carbsRemaining: Int,
    val carbsConsumed: Int,
    val carbsTarget: Int,
    val fatRemaining: Int,
    val fatConsumed: Int,
    val fatTarget: Int,
) {
    fun formatCaloriesHeadline(): String = when {
        isCleared -> "Sique"
        isStaleDay -> "New Day"
        kcalRemaining < 0 -> "+${formatInt(-kcalRemaining)} over"
        else -> "${formatInt(kcalRemaining)} left"
    }

    fun formatCompactNumber(): String = when {
        isCleared -> "—"
        isStaleDay -> "—"
        kcalRemaining < 0 -> "+${formatInt(-kcalRemaining)}"
        else -> formatInt(kcalRemaining)
    }

    fun formatCompactSublabel(): String = when {
        isCleared -> "Sign in"
        isStaleDay -> "New Day"
        kcalRemaining < 0 -> "over"
        else -> "left"
    }

    fun progressPercent(consumed: Int, target: Int): Int {
        if (isCleared || isStaleDay || target <= 0) return 0
        return ((consumed.toFloat() / target.toFloat()) * 100f).toInt().coerceIn(0, 100)
    }

    companion object {
        internal fun formatInt(value: Int): String =
            NumberFormat.getIntegerInstance(Locale.getDefault()).format(value)
    }
}

/**
 * Shared `SharedPreferences` store and unified refresh entry point for all
 * three Sique home-screen widgets.
 */
object SiqueWidgetStateStore {
    private const val PREFS_NAME = "sique_macro_widget_prefs"
    private const val TAG = "SiqueWidgetStateStore"
    private val refreshExecutor = Executors.newSingleThreadExecutor()

    private fun todayKey(): String =
        SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())

    fun saveAndRefresh(
        context: Context,
        caloriesRemaining: Int,
        proteinRemaining: Int,
        carbsRemaining: Int,
        fatRemaining: Int,
        caloriesConsumed: Int = 0,
        caloriesTarget: Int = 0,
        proteinConsumed: Int = 0,
        proteinTarget: Int = 0,
        carbsConsumed: Int = 0,
        carbsTarget: Int = 0,
        fatConsumed: Int = 0,
        fatTarget: Int = 0,
    ) {
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit()
            .putInt("kcal", caloriesRemaining)
            .putInt("p", proteinRemaining)
            .putInt("c", carbsRemaining)
            .putInt("f", fatRemaining)
            .putInt("kcal_consumed", caloriesConsumed)
            .putInt("kcal_target", caloriesTarget)
            .putInt("p_consumed", proteinConsumed)
            .putInt("p_target", proteinTarget)
            .putInt("c_consumed", carbsConsumed)
            .putInt("c_target", carbsTarget)
            .putInt("f_consumed", fatConsumed)
            .putInt("f_target", fatTarget)
            .putString("updated_date", todayKey())
            .apply()
        val appContext = context.applicationContext
        refreshExecutor.execute {
            try {
                refreshAllWidgets(appContext)
            } catch (e: Exception) {
                Log.w(TAG, "Background widget refresh failed", e)
            }
        }
    }

    fun clearAndRefresh(context: Context) {
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .clear()
            .apply()
        val appContext = context.applicationContext
        refreshExecutor.execute {
            try {
                refreshAllWidgets(appContext)
            } catch (e: Exception) {
                Log.w(TAG, "Background widget clear refresh failed", e)
            }
        }
    }

    fun readSnapshot(context: Context): SiqueWidgetSnapshot {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val savedDate = prefs.getString("updated_date", null)
        val isCleared = savedDate == null
        val isStaleDay = savedDate != null && savedDate != todayKey()
        return SiqueWidgetSnapshot(
            isCleared = isCleared,
            isStaleDay = isStaleDay,
            kcalRemaining = prefs.getInt("kcal", 0),
            kcalConsumed = prefs.getInt("kcal_consumed", 0),
            kcalTarget = prefs.getInt("kcal_target", 0),
            proteinRemaining = prefs.getInt("p", 0),
            proteinConsumed = prefs.getInt("p_consumed", 0),
            proteinTarget = prefs.getInt("p_target", 0),
            carbsRemaining = prefs.getInt("c", 0),
            carbsConsumed = prefs.getInt("c_consumed", 0),
            carbsTarget = prefs.getInt("c_target", 0),
            fatRemaining = prefs.getInt("f", 0),
            fatConsumed = prefs.getInt("f_consumed", 0),
            fatTarget = prefs.getInt("f_target", 0),
        )
    }

    fun refreshAllWidgets(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        val macroIds = manager.getAppWidgetIds(
            ComponentName(context, SiqueMacroWidgetProvider::class.java)
        )
        if (macroIds.isNotEmpty()) {
            SiqueMacroWidgetProvider.updateWidgets(context, manager, macroIds)
        }
        val compactIds = manager.getAppWidgetIds(
            ComponentName(context, SiqueCompactRingWidgetProvider::class.java)
        )
        if (compactIds.isNotEmpty()) {
            SiqueCompactRingWidgetProvider.updateWidgets(context, manager, compactIds)
        }
        val quickIds = manager.getAppWidgetIds(
            ComponentName(context, SiqueQuickActionsWidgetProvider::class.java)
        )
        if (quickIds.isNotEmpty()) {
            SiqueQuickActionsWidgetProvider.updateWidgets(context, manager, quickIds)
        }
    }
}
