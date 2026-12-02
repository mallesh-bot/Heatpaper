package app.heatmap.heatmap_app

import android.app.WallpaperManager
import android.content.ComponentName
import android.content.Intent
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
    }
}
