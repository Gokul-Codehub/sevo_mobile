package com.caldim.sevo_customer

import android.app.Activity
import android.app.AlarmManager
import android.app.Application
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.util.Log
import org.json.JSONArray

/**
 * Festival app icons. Android cannot load an icon from the internet: every icon is an `<activity-alias>` in the
 * manifest (`icon.<key>`), exactly one alias is switched on, and the admin's schedule decides which.
 *
 * Switching off the alias that opened the app makes Android close the app. So the switch happens only when the customer
 * is done: when they close the app, or once it has been in the background for [QUIET_MS] (paying in a UPI app, reading an
 * OTP or choosing a photo must never be interrupted). An alarm does the same at the start and end of a festival, so a
 * phone that is not opened that day still changes.
 */
object AppIconSwitcher {
    const val DEFAULT = "default"
    private const val TAG = "AppIcon"
    private const val PREFS = "sevoniq_app_icon"
    private const val KEY_SCHEDULES = "schedules"
    private const val KEY_LEFT_AT = "left_at"
    private const val QUIET_MS = 30L * 60 * 1000

    // The launcher entry has always been called MainActivity. That name is kept (as an alias) so the icon customers
    // already placed on their home screen keeps working after the update.
    private const val DEFAULT_ALIAS = "com.caldim.sevo_customer.MainActivity"
    private const val ICON_PREFIX = "com.caldim.sevo_customer.icon."

    private var visibleActivities = 0
    private var watching = false

    /** Icon keys inside this app version (without the normal one). */
    fun supported(context: Context): List<String> = try {
        @Suppress("DEPRECATION")
        val info = context.packageManager.getPackageInfo(
            context.packageName, PackageManager.GET_ACTIVITIES or PackageManager.MATCH_DISABLED_COMPONENTS
        )
        info.activities.orEmpty().map { it.name }.filter { it.startsWith(ICON_PREFIX) }.map { it.removePrefix(ICON_PREFIX) }.sorted()
    } catch (t: Throwable) {
        Log.w(TAG, "Could not read the icons: ${t.message}")
        emptyList()
    }

    fun current(context: Context): String = supported(context).firstOrNull { isOn(context, it) } ?: DEFAULT

    /** The admin's schedules as JSON: `[{"icon": "pongal", "start": epochMs, "end": epochMs}]`, best match last. */
    fun saveSchedules(context: Context, json: String) {
        prefs(context).edit().putString(KEY_SCHEDULES, json).apply()
    }

    /** Counts visible screens of the whole app (payment and photo screens included). Call before the first onStart. */
    fun watch(application: Application) {
        if (watching) return
        watching = true
        application.registerActivityLifecycleCallbacks(object : Application.ActivityLifecycleCallbacks {
            override fun onActivityStarted(activity: Activity) {
                visibleActivities++
            }

            override fun onActivityStopped(activity: Activity) {
                visibleActivities--
                if (visibleActivities > 0 || activity.isChangingConfigurations) return
                val now = System.currentTimeMillis()
                prefs(application).edit().putLong(KEY_LEFT_AT, now).apply()
                planNext(application, now)
            }

            override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) = Unit
            override fun onActivityResumed(activity: Activity) = Unit
            override fun onActivityPaused(activity: Activity) = Unit
            override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) = Unit
            override fun onActivityDestroyed(activity: Activity) = Unit
        })
    }

    /** The customer closed the app (back button or swiped away): nothing is left to interrupt. */
    fun onAppClosed(context: Context) {
        if (visibleActivities > 0) return
        applyNow(context, System.currentTimeMillis())
    }

    /** From the alarm, or after an app update. */
    fun onAlarm(context: Context) {
        if (visibleActivities > 0) return // being used: planned again when the customer leaves
        val now = System.currentTimeMillis()
        val idle = now - prefs(context).getLong(KEY_LEFT_AT, 0L)
        if (idle in 0 until QUIET_MS) planNext(context, now) else applyNow(context, now)
    }

    /**
     * After an update the icon in use may no longer be part of the app, and a phone must never be left without an icon.
     */
    fun repair(context: Context) {
        try {
            val pm = context.packageManager
            val launcher = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER).setPackage(context.packageName)
            if (pm.queryIntentActivities(launcher, 0).isEmpty()) {
                pm.setComponentEnabledSetting(
                    ComponentName(context, DEFAULT_ALIAS), PackageManager.COMPONENT_ENABLED_STATE_ENABLED, PackageManager.DONT_KILL_APP
                )
            }
        } catch (t: Throwable) {
            Log.w(TAG, "Could not check the icon: ${t.message}")
        }
    }

    private fun applyNow(context: Context, now: Long) {
        try {
            val wanted = scheduledAt(context, now)
            if (wanted != null && wanted != current(context)) switchTo(context, wanted)
        } catch (t: Throwable) {
            Log.w(TAG, "Could not change the icon: ${t.message}")
        }
        planNext(context, now)
    }

    private class Entry(val icon: String, val start: Long, val end: Long)

    /** null = the server has never sent a schedule list: leave the icon alone. */
    private fun entries(context: Context): List<Entry>? {
        val text = prefs(context).getString(KEY_SCHEDULES, null) ?: return null
        return try {
            val list = JSONArray(text)
            (0 until list.length()).map { list.getJSONObject(it) }.map { Entry(it.getString("icon"), it.getLong("start"), it.getLong("end")) }
        } catch (t: Throwable) {
            null
        }
    }

    /** The icon that should show at [now]; an icon this app version does not have means the normal one. */
    private fun scheduledAt(context: Context, now: Long): String? {
        val list = entries(context) ?: return null
        val icon = list.lastOrNull { now >= it.start && now < it.end }?.icon ?: return DEFAULT
        return if (icon in supported(context)) icon else DEFAULT
    }

    /** One quiet alarm (it never wakes a sleeping phone) for the next moment the icon may have to change. */
    private fun planNext(context: Context, now: Long) {
        try {
            val alarms = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            val intent = PendingIntent.getBroadcast(
                context, 0, Intent(context, AppIconReceiver::class.java), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            val quietUntil = prefs(context).getLong(KEY_LEFT_AT, 0L) + QUIET_MS
            val wanted = scheduledAt(context, now)
            val at = if (wanted != null && wanted != current(context)) {
                maxOf(quietUntil, now + 60_000)
            } else {
                entries(context).orEmpty().flatMap { listOf(it.start, it.end) }.filter { it > now }.minOrNull()
            }
            if (at == null) alarms.cancel(intent) else alarms.set(AlarmManager.RTC, at, intent)
        } catch (t: Throwable) {
            Log.w(TAG, "Could not plan the icon change: ${t.message}")
        }
    }

    private fun alias(context: Context, icon: String) = ComponentName(context, if (icon == DEFAULT) DEFAULT_ALIAS else ICON_PREFIX + icon)

    /** In the manifest the normal icon is on and every festival icon is off; DEFAULT means "as in the manifest". */
    private fun isOn(context: Context, icon: String): Boolean =
        when (context.packageManager.getComponentEnabledSetting(alias(context, icon))) {
            PackageManager.COMPONENT_ENABLED_STATE_DEFAULT -> icon == DEFAULT
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
            else -> false
        }

    private fun switchTo(context: Context, icon: String) {
        val pm = context.packageManager
        val off = (supported(context) + DEFAULT).filter { it != icon && isOn(context, it) }
        val on = PackageManager.COMPONENT_ENABLED_STATE_ENABLED
        val offState = PackageManager.COMPONENT_ENABLED_STATE_DISABLED
        val flags = PackageManager.DONT_KILL_APP
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            // All in one step, so the home screen never sees two icons or none.
            pm.setComponentEnabledSettings(
                listOf(PackageManager.ComponentEnabledSetting(alias(context, icon), on, flags)) +
                    off.map { PackageManager.ComponentEnabledSetting(alias(context, it), offState, flags) }
            )
        } else {
            pm.setComponentEnabledSetting(alias(context, icon), on, flags) // new one first: never without an icon
            off.forEach { pm.setComponentEnabledSetting(alias(context, it), offState, flags) }
        }
    }

    private fun prefs(context: Context): SharedPreferences = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
}

/** Alarm for the next icon change, and the check after an app update. */
class AppIconReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) AppIconSwitcher.repair(context)
        AppIconSwitcher.onAlarm(context.applicationContext)
    }
}
