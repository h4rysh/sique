package com.h4rysh.sique

import android.content.Intent
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val PENDING_ACTION_TTL_MS = 30_000L
    }

    private var homeWidgetChannel: MethodChannel? = null
    private var hapticsChannel: MethodChannel? = null
    private var soundsChannel: MethodChannel? = null
    private var feedbackChannel: MethodChannel? = null
    private var pendingWidgetAction: String? = null
    private var pendingWidgetActionAtMs: Long = 0L
    private var lastNightModeMask: Int = 0
    private var isRestoredState: Boolean = false
    private var isNonLauncherIntent: Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        // Match Flutter's full-window edge-to-edge bounds before Android 12-14
        // lays out the splash view, preventing a vertical center shift on Frame 1.
        WindowCompat.setDecorFitsSystemWindows(window, false)
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            splashScreen.setOnExitAnimationListener { splashScreenView ->
                splashScreenView.remove()
            }
        }
        isRestoredState = savedInstanceState != null
        isNonLauncherIntent = intent?.action != Intent.ACTION_MAIN ||
            !(intent?.hasCategory(Intent.CATEGORY_LAUNCHER) ?: false)
        lastNightModeMask = resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK
        captureWidgetAction(intent, dispatchWarm = false)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureWidgetAction(intent, dispatchWarm = true)
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        val nightMask = newConfig.uiMode and Configuration.UI_MODE_NIGHT_MASK
        if (nightMask != lastNightModeMask) {
            lastNightModeMask = nightMask
            SiqueWidgetStateStore.refreshAllWidgets(this)
        }
    }

    private fun captureWidgetAction(intent: Intent?, dispatchWarm: Boolean) {
        if (intent == null) return
        val raw = intent.getStringExtra(SiqueWidgetActions.EXTRA_WIDGET_ACTION) ?: return
        intent.removeExtra(SiqueWidgetActions.EXTRA_WIDGET_ACTION)
        setIntent(intent)
        val action = SiqueWidgetActions.sanitize(raw) ?: return
        val channel = homeWidgetChannel
        if (dispatchWarm && channel != null) {
            channel.invokeMethod("onWidgetAction", action)
        } else {
            pendingWidgetAction = action
            pendingWidgetActionAtMs = SystemClock.elapsedRealtime()
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val widgetChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.h4rysh.sique/home_widget"
        )
        homeWidgetChannel = widgetChannel
        widgetChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "updateMacros" -> {
                    val args = call.arguments as? Map<*, *>
                    if (args == null) {
                        result.error("INVALID_ARGUMENTS", "Expected map arguments", null)
                        return@setMethodCallHandler
                    }
                    fun parseBoundedInt(key: String, defaultIfMissing: Int? = null): Int? {
                        val v = args[key] as? Number ?: return defaultIfMissing
                        val d = v.toDouble()
                        if (!d.isFinite()) return defaultIfMissing
                        return d.toInt().coerceIn(-50000, 50000)
                    }
                    val kcal = parseBoundedInt("caloriesRemaining")
                    val p = parseBoundedInt("proteinRemaining")
                    val c = parseBoundedInt("carbsRemaining")
                    val f = parseBoundedInt("fatRemaining")
                    if (kcal == null || p == null || c == null || f == null) {
                        result.error("INVALID_ARGUMENTS", "Missing or non-finite macro values", null)
                        return@setMethodCallHandler
                    }
                    SiqueWidgetStateStore.saveAndRefresh(
                        context = this,
                        caloriesRemaining = kcal,
                        proteinRemaining = p,
                        carbsRemaining = c,
                        fatRemaining = f,
                        caloriesConsumed = parseBoundedInt("caloriesConsumed", 0) ?: 0,
                        caloriesTarget = parseBoundedInt("caloriesTarget", 0) ?: 0,
                        proteinConsumed = parseBoundedInt("proteinConsumed", 0) ?: 0,
                        proteinTarget = parseBoundedInt("proteinTarget", 0) ?: 0,
                        carbsConsumed = parseBoundedInt("carbsConsumed", 0) ?: 0,
                        carbsTarget = parseBoundedInt("carbsTarget", 0) ?: 0,
                        fatConsumed = parseBoundedInt("fatConsumed", 0) ?: 0,
                        fatTarget = parseBoundedInt("fatTarget", 0) ?: 0,
                    )
                    result.success(true)
                }
                "clearMacros" -> {
                    pendingWidgetAction = null
                    pendingWidgetActionAtMs = 0L
                    SiqueWidgetStateStore.clearAndRefresh(this)
                    result.success(true)
                }
                "getLaunchPortalContext" -> {
                    val ageMs = SystemClock.elapsedRealtime() - pendingWidgetActionAtMs
                    val hasPending = pendingWidgetAction != null &&
                        ageMs in 0..PENDING_ACTION_TTL_MS
                    result.success(
                        mapOf(
                            "hasPendingWidgetAction" to hasPending,
                            "isNonLauncherIntent" to isNonLauncherIntent,
                            "isRestoredState" to isRestoredState,
                            "isPreApi31" to (Build.VERSION.SDK_INT < Build.VERSION_CODES.S),
                        )
                    )
                }
                "consumePendingAction" -> {
                    val action = pendingWidgetAction
                    val ageMs = SystemClock.elapsedRealtime() - pendingWidgetActionAtMs
                    pendingWidgetAction = null
                    pendingWidgetActionAtMs = 0L
                    if (action != null && ageMs in 0..PENDING_ACTION_TTL_MS) {
                        result.success(action)
                    } else {
                        result.success(null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        hapticsChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.h4rysh.sique/haptics"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "play") {
                    val args = call.arguments as? Map<*, *>
                    val pattern = args?.get("pattern") as? String
                    if (pattern.isNullOrBlank()) {
                        result.error("INVALID_ARGUMENTS", "Expected non-empty pattern", null)
                        return@setMethodCallHandler
                    }
                    result.success(SiqueHapticEngine.play(this, pattern))
                } else {
                    result.notImplemented()
                }
            }
        }

        SiqueSoundEngine.acquire(this)
        soundsChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.h4rysh.sique/sounds"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "play") {
                    val args = call.arguments as? Map<*, *>
                    val sound = args?.get("sound") as? String
                    if (sound.isNullOrBlank()) {
                        result.error("INVALID_ARGUMENTS", "Expected non-empty sound", null)
                        return@setMethodCallHandler
                    }
                    val rawVol = (args["volume"] as? Number)?.toFloat() ?: 1.0f
                    val rawRate = (args["rate"] as? Number)?.toFloat() ?: 1.0f
                    val safeVol = if (rawVol.isFinite()) rawVol.coerceIn(0f, 1f) else 1.0f
                    val safeRate = if (rawRate.isFinite()) rawRate.coerceIn(0.85f, 1.25f) else 1.0f
                    result.success(SiqueSoundEngine.play(this, sound, safeVol, safeRate))
                } else {
                    result.notImplemented()
                }
            }
        }

        feedbackChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.h4rysh.sique/feedback"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "playPair") {
                    val args = call.arguments as? Map<*, *>
                    val haptic = args?.get("haptic") as? String
                    val sound = args?.get("sound") as? String
                    val rawVol = (args?.get("volume") as? Number)?.toFloat() ?: 1.0f
                    val rawRate = (args?.get("rate") as? Number)?.toFloat() ?: 1.0f
                    val safeVol = if (rawVol.isFinite()) rawVol.coerceIn(0f, 1f) else 1.0f
                    val safeRate = if (rawRate.isFinite()) rawRate.coerceIn(0.85f, 1.25f) else 1.0f
                    val hapticPlayed = if (!haptic.isNullOrBlank()) {
                        SiqueHapticEngine.play(this, haptic)
                    } else {
                        false
                    }
                    val soundPlayed = if (!sound.isNullOrBlank()) {
                        SiqueSoundEngine.play(this, sound, safeVol, safeRate)
                    } else {
                        false
                    }
                    result.success(
                        mapOf(
                            "haptic" to hapticPlayed,
                            "sound" to soundPlayed,
                        )
                    )
                } else {
                    result.notImplemented()
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        homeWidgetChannel?.setMethodCallHandler(null)
        homeWidgetChannel = null
        hapticsChannel?.setMethodCallHandler(null)
        hapticsChannel = null
        soundsChannel?.setMethodCallHandler(null)
        soundsChannel = null
        feedbackChannel?.setMethodCallHandler(null)
        feedbackChannel = null
        SiqueSoundEngine.releaseRef()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onPause() {
        SiqueSoundEngine.pause()
        super.onPause()
    }

    override fun onResume() {
        SiqueSoundEngine.resume()
        SiqueHapticEngine.invalidatePolicyCache()
        super.onResume()
    }
}
