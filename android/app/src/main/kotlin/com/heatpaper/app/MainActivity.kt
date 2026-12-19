package com.heatpaper.app

import android.app.WallpaperManager
import android.content.ComponentName
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.CalendarContract
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    /** Which screen a widget tap asked for ("today", "notes", "new_note"); Flutter takes it once. */
    private var launchTab: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        launchTab = intent?.getStringExtra(HeatpaperWidgets.EXTRA_TAB)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        intent.getStringExtra(HeatpaperWidgets.EXTRA_TAB)?.let { launchTab = it }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "heatpaper/widgets").setMethodCallHandler { call, result ->
            when (call.method) {
                "refresh" -> { HeatpaperWidgets.refreshAll(this); result.success(true) }
                "takeLaunchTab" -> { result.success(launchTab); launchTab = null }
                else -> result.notImplemented()
            }
        }

        // Note reminders: the calendar app's own "new event" screen, filled in; it does the reminding.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "heatpaper/calendar").setMethodCallHandler { call, result ->
            when (call.method) {
                "add" -> {
                    val begin = call.argument<Number>("begin")!!.toLong()
                    val intent = Intent(Intent.ACTION_INSERT)
                        .setData(CalendarContract.Events.CONTENT_URI)
                        .putExtra(CalendarContract.Events.TITLE, call.argument<String>("title"))
                        .putExtra(CalendarContract.Events.DESCRIPTION, call.argument<String>("details"))
                        .putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, begin)
                        .putExtra(CalendarContract.EXTRA_EVENT_END_TIME, begin + 30 * 60 * 1000)
                        .putExtra(CalendarContract.Events.HAS_ALARM, 1)
                    try {
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false) // no calendar app
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "heatmap/wallpaper").setMethodCallHandler { call, result ->
            when (call.method) {
                // true if our live wallpaper is the current wallpaper
                "isActive" -> {
                    val info = WallpaperManager.getInstance(this).wallpaperInfo
                    result.success(info?.packageName == packageName)
                }
                // opens the system preview with our wallpaper preselected; the user taps "Set wallpaper"
                "open" -> {
                    val component = ComponentName(this, HeatmapWallpaperService::class.java)
                    val intent = Intent(WallpaperManager.ACTION_CHANGE_LIVE_WALLPAPER)
                        .putExtra(WallpaperManager.EXTRA_LIVE_WALLPAPER_COMPONENT, component)
                    try {
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        // some launchers lack the direct preview; fall back to the live wallpaper list
                        try {
                            startActivity(Intent(WallpaperManager.ACTION_LIVE_WALLPAPER_CHOOSER))
                            result.success(true)
                        } catch (e2: Exception) {
                            result.success(false)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }

        // In-app updates (see lib/src/platform/updater.dart)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "heatpaper/update").setMethodCallHandler { call, result ->
            when (call.method) {
                "info" -> {
                    val pi = packageManager.getPackageInfo(packageName, 0)
                    val code = if (Build.VERSION.SDK_INT >= 28) pi.longVersionCode else @Suppress("DEPRECATION") pi.versionCode.toLong()
                    result.success(mapOf(
                        "versionName" to (pi.versionName ?: ""),
                        "versionCode" to code,
                        "abis" to Build.SUPPORTED_ABIS.toList(),
                        "cacheDir" to cacheDir.absolutePath,
                    ))
                }
                // Updates: the browser downloads the APK and the user installs it from there.
                "openUrl" -> {
                    try {
                        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(call.argument<String>("url")!!)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("no_browser", "Couldn't open the download. Get it from heatpaper.pages.dev.", null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
