import Cocoa
import FlutterMacOS
import ServiceManagement

class MainFlutterWindow: NSWindow {
  var desktop: DesktopIntegration?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.title = "Heatpaper"

    RegisterGeneratedPlugins(registry: flutterViewController)
    desktop = DesktopIntegration(window: self, messenger: flutterViewController.engine.binaryMessenger)

    // Started at login: stay in the menu bar instead of opening the window.
    if ProcessInfo.processInfo.arguments.contains("--hidden") || Self.launchedAsLoginItem() {
      DispatchQueue.main.async { self.orderOut(nil) }
    }

    super.awakeFromNib()
  }

  private static func launchedAsLoginItem() -> Bool {
    guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
    return event.eventID == kAEOpenApplication &&
      event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
  }
}


/// Heatpaper's Mac bits, mirroring windows/runner/desktop_integration.cpp:
/// menu-bar icon, closing hides the window, start at login, desktop wallpaper
/// and installing updates. Dart talks to it on "heatpaper/desktop".
class DesktopIntegration: NSObject, NSWindowDelegate {
  private weak var window: NSWindow?
  private var statusItem: NSStatusItem?
  private let channel: FlutterMethodChannel
  var quitting = false

  init(window: NSWindow, messenger: FlutterBinaryMessenger) {
    self.window = window
    channel = FlutterMethodChannel(name: "heatpaper/desktop", binaryMessenger: messenger)
    super.init()
    window.delegate = self
    channel.setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }
    addStatusItem()
  }

  private func handle(_ call: FlutterMethodCall, _ result: FlutterResult) {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "setWallpaper":
      guard let path = args?["path"] as? String, !path.isEmpty else { result(false); return }
      let url = URL(fileURLWithPath: path)
      var ok = true
      for screen in NSScreen.screens {
        do {
          try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [
            .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
            .allowClipping: true,
          ])
        } catch { ok = false }
      }
      result(ok)
    case "getWallpaper":
      result(NSScreen.main.flatMap { NSWorkspace.shared.desktopImageURL(for: $0)?.path } ?? "")
    case "getStartAtLogin":
      if #available(macOS 13.0, *) { result(SMAppService.mainApp.status == .enabled) } else { result(false) }
    case "setStartAtLogin":
      let on = args?["on"] as? Bool ?? false
      if #available(macOS 13.0, *) {
        do {
          if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
          result(true)
        } catch { result(false) }
      } else { result(false) }
    case "screenSize":
      let s = NSScreen.main ?? NSScreen.screens.first
      let scale = s?.backingScaleFactor ?? 2
      let f = s?.frame.size ?? CGSize(width: 1440, height: 900)
      result(["width": Int(f.width * scale), "height": Int(f.height * scale)])
    case "show":
      showWindow()
      result(nil)
    case "quit":
      result(nil)
      quit()
    case "installMacUpdate":
      // Replace this .app with the one in the downloaded zip once we have quit, then reopen it.
      guard let zip = args?["zip"] as? String else { result(false); return }
      result(installUpdate(zip: zip))
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func installUpdate(zip: String) -> Bool {
    let app = Bundle.main.bundlePath
    let pid = ProcessInfo.processInfo.processIdentifier
    let script = """
    while kill -0 \(pid) 2>/dev/null; do sleep 0.3; done
    tmp=$(mktemp -d)
    /usr/bin/ditto -x -k "$1" "$tmp" || exit 1
    new=$(find "$tmp" -maxdepth 1 -name '*.app' | head -1)
    [ -n "$new" ] || exit 1
    rm -rf "$2" && /usr/bin/ditto "$new" "$2" && /usr/bin/xattr -dr com.apple.quarantine "$2" 2>/dev/null
    rm -rf "$tmp" "$1"
    /usr/bin/open "$2"
    """
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = ["-c", script, "heatpaper-update", zip, app]
    do { try p.run() } catch { return false }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.quit() }
    return true
  }

  private func addStatusItem() {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    if let image = NSImage(systemSymbolName: "square.grid.3x3.fill", accessibilityDescription: "Heatpaper") {
      image.isTemplate = true
      item.button?.image = image
    } else {
      item.button?.title = "▦"
    }
    let menu = NSMenu()
    menu.addItem(NSMenuItem(title: "Open Heatpaper", action: #selector(openFromMenu), keyEquivalent: "").withTarget(self))
    menu.addItem(.separator())
    menu.addItem(NSMenuItem(title: "Quit Heatpaper", action: #selector(quitFromMenu), keyEquivalent: "q").withTarget(self))
    item.menu = menu
    statusItem = item
  }

  @objc private func openFromMenu() { showWindow() }
  @objc private func quitFromMenu() { quit() }

  func showWindow() {
    NSApp.activate(ignoringOtherApps: true)
    window?.makeKeyAndOrderFront(nil)
  }

  func quit() {
    quitting = true
    NSApp.terminate(nil)
  }

  // Closing the window keeps Heatpaper running in the menu bar so the wallpaper rolls over at midnight.
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    if quitting { return true }
    sender.orderOut(nil)
    return false
  }
}

private extension NSMenuItem {
  func withTarget(_ target: AnyObject) -> NSMenuItem {
    self.target = target
    return self
  }
}
