package com.heatpaper.app

import android.app.WallpaperManager
import android.content.ComponentName
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import java.io.File
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
                "canInstall" -> result.success(packageManager.canRequestPackageInstalls())
                // Android's per-app "Install unknown apps" switch, asked for once
                "openInstallPermission" -> {
                    startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
                    result.success(true)
                }
                "install" -> {
                    try {
                        val file = File(call.argument<String>("path")!!)
                        val uri = FileProvider.getUriForFile(this, "$packageName.updates", file)
                        val intent = Intent(Intent.ACTION_VIEW)
                            .setDataAndType(uri, "application/vnd.android.package-archive")
                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("install_failed", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
