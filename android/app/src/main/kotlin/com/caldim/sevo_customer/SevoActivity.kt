package com.caldim.sevo_customer

import android.os.Build
import android.os.Bundle
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.GeneratedPluginRegistrant

/**
 * The app's only screen host. The home-screen icons are the `<activity-alias>` entries in the manifest (the normal one is
 * still called MainActivity), so the icon can change for a festival - see [AppIconSwitcher].
 */
class SevoActivity : FlutterActivity() {
    companion object {
        private const val KEY_SAVED_AT = "sevoniq_saved_at"
        /** A comeback within this time is the same visit, not a new launch. */
        private const val RESTORE_WINDOW_MS = 3L * 60 * 60 * 1000
    }

    /**
     * True when Android closed the app in the background (to free memory, e.g. while the customer was in WhatsApp)
     * and is now bringing it back. Android hands back the state saved when the app went to the background ONLY in
     * that case - never after the customer swiped the app away or on a normal launch. The app uses this to avoid
     * asking for the delivery location again on what, for the customer, is the same visit.
     */
    private var restoredFromBackground = false

    override fun onCreate(savedInstanceState: Bundle?) {
        // Before super.onCreate: configureFlutterEngine (which answers the app's question) runs inside it.
        val savedAt = savedInstanceState?.getLong(KEY_SAVED_AT, 0L) ?: 0L
        val age = System.currentTimeMillis() - savedAt
        restoredFromBackground = savedAt > 0L && age in 0..RESTORE_WINDOW_MS
        AppIconSwitcher.watch(application)
        super.onCreate(savedInstanceState)
        requestHighestRefreshRate()
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putLong(KEY_SAVED_AT, System.currentTimeMillis())
    }

    override fun onDestroy() {
        super.onDestroy()
        if (isFinishing) AppIconSwitcher.onAppClosed(applicationContext)
    }

    override fun onResume() {
        super.onResume()
        // The system can drop back to 60 Hz after the app is backgrounded; ask again.
        requestHighestRefreshRate()
    }

    /**
     * Many phones (90/120/144 Hz panels) keep apps at 60 Hz unless the app asks for a faster display mode.
     * Pick the highest refresh rate the panel offers AT THE CURRENT RESOLUTION (so there is no mode-switch
     * flicker) and ask for it. The system still lowers it in battery-saver mode or when the user has forced
     * 60 Hz in settings, so this never overrides the user's own choice.
     */
    private fun requestHighestRefreshRate() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        try {
            @Suppress("DEPRECATION")
            val display = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) this.display else windowManager.defaultDisplay
            if (display == null) return
            val current = display.mode
            val best = display.supportedModes
                .filter { it.physicalWidth == current.physicalWidth && it.physicalHeight == current.physicalHeight }
                .maxByOrNull { it.refreshRate } ?: return
            if (best.refreshRate > current.refreshRate + 0.5f || window.attributes.preferredDisplayModeId != best.modeId) {
                val params = window.attributes
                params.preferredDisplayModeId = best.modeId
                window.attributes = params
            }
        } catch (t: Throwable) {
            Log.w("SevoActivity", "Could not request a higher refresh rate: ${t.message}")
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        try {
            GeneratedPluginRegistrant.registerWith(flutterEngine)
        } catch (t: Throwable) {
            Log.e("SevoActivity", "Failed to register plugins safely: ${t.message}", t)
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sevoniq/launch").setMethodCallHandler { call, result ->
            if (call.method == "wasRestored") result.success(restoredFromBackground) else result.notImplemented()
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sevoniq/app_icon").setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> result.success(
                    mapOf("current" to AppIconSwitcher.current(applicationContext), "supported" to AppIconSwitcher.supported(applicationContext))
                )
                "setSchedules" -> {
                    AppIconSwitcher.saveSchedules(applicationContext, call.arguments as? String ?: "[]")
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
