import Flutter
import UIKit
import WidgetKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "HeatpaperWidgetBridge") {
      WidgetBridge.register(messenger: registrar.messenger())
    }
  }
}

/// Hands the heatmap snapshot (lib/src/platform/wallpaper_bridge.dart) to the Home and
/// Lock Screen widget through the shared App Group, then asks iOS to redraw the widget.
enum WidgetBridge {
  static let appGroup = "group.com.heatpaper.app"
  static let snapshotKey = "snapshot"
  private static var channel: FlutterMethodChannel?

  static func register(messenger: FlutterBinaryMessenger) {
    let ch = FlutterMethodChannel(name: "heatmap/wallpaper", binaryMessenger: messenger)
    ch.setMethodCallHandler { call, result in
      switch call.method {
      case "setSnapshot":
        guard let args = call.arguments as? [String: Any], let json = args["json"] as? String else {
          result(FlutterError(code: "bad_args", message: "missing json", details: nil))
          return
        }
        UserDefaults(suiteName: appGroup)?.set(json, forKey: snapshotKey)
        WidgetCenter.shared.reloadAllTimelines()
        result(true)
      case "isActive":
        // true once the person has added a Heatpaper widget somewhere
        WidgetCenter.shared.getCurrentConfigurations { info in
          let added = ((try? info.get()) ?? []).contains { $0.kind == "HeatpaperWidget" }
          DispatchQueue.main.async { result(added) }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    channel = ch
  }
}
