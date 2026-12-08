package com.caldim.sevo_customer

import android.os.Build
import android.os.Bundle
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugins.GeneratedPluginRegistrant

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        requestHighestRefreshRate()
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
            Log.w("MainActivity", "Could not request a higher refresh rate: ${t.message}")
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        try {
            GeneratedPluginRegistrant.registerWith(flutterEngine)
        } catch (t: Throwable) {
            Log.e("MainActivity", "Failed to register plugins safely: ${t.message}", t)
        }
    }
}
