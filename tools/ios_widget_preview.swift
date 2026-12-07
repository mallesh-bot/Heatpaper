// Renders every iPhone widget size to PNGs, so the widget can be checked without an iPhone.
// Runs on a Mac (see .github/workflows/ios.yml):
//   swiftc -parse-as-library ios/HeatpaperWidget/HeatmapSnapshot.swift \
//     ios/HeatpaperWidget/HeatmapViews.swift tools/ios_widget_preview.swift -o widget-preview
//   ./widget-preview out-folder
import AppKit
import SwiftUI

@main
struct WidgetPreview {
  // A snapshot in the exact format the Flutter app writes (WallpaperBridge.snapshot),
  // Classic Green palette, grid layout, to check the parser as well as the drawing.
  static func appSnapshot(today: Date) -> String {
    let start = Days.add(today, -60)
    var levels: [String] = []
    for i in 0..<60 where i % 4 != 2 {
      levels.append("\"\(Days.key(Days.add(start, i)))\": \(i % 4 + 1)")
    }
    levels.append("\"\(Days.key(today))\": 2")
    return """
    {"start": "\(Days.key(start))", "end": "\(Days.key(Days.add(start, 364)))", "layout": "grid",
     "colors": {"bg": 4279046423, "future": 4281349693, "missed": 4293981948, "filler": 4279638818,
                "label": 4287337630, "ring": 4294944343,
                "shades": [4279125033, 4278218034, 4280723009, 4281979731]},
     "levels": {\(levels.joined(separator: ", "))},
     "today": {"date": "\(Days.key(today))", "done": 2, "total": 4}}
    """
  }

  @MainActor
  static func main() throws {
    let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "widget-previews"
    try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
    let today = Days.start(Date())
    guard let fromApp = HeatmapSnapshot.parse(appSnapshot(today: today)) else {
      fatalError("could not parse the app's snapshot format")
    }
    let counts = fromApp.counts(today: today)
    precondition(fromApp.grid && counts?.done == 2 && counts?.total == 4)
    precondition(fromApp.streak(today: today) >= 1)

    var monthsYear = HeatmapSnapshot.sample(today: today)
    monthsYear.end = Days.add(monthsYear.start, 364)
    let samples: [(String, HeatmapSnapshot)] = [
      ("sample", .sample(today: today)),
      ("year-months", monthsYear),
      ("app-grid", fromApp),
      ("first-run", .empty(today: today)),
    ]
    // iPhone 15/16 widget sizes in points
    let sizes: [(HeatmapFamily, CGSize)] = [
      (.small, CGSize(width: 170, height: 170)),
      (.medium, CGSize(width: 364, height: 170)),
      (.large, CGSize(width: 364, height: 382)),
      (.lockRectangular, CGSize(width: 172, height: 76)),
      (.lockCircular, CGSize(width: 76, height: 76)),
      (.lockInline, CGSize(width: 260, height: 26)),
    ]
    for (name, snap) in samples {
      for (family, size) in sizes {
        let lock = family.isLockScreen
        let view = HeatmapWidgetContent(family: family, snapshot: snap, today: today)
          .padding(lock ? 0 : 16)
          .frame(width: size.width, height: size.height)
          .background(lock ? Color(white: 0.15) : snap.colors.background)
          .clipShape(RoundedRectangle(cornerRadius: lock ? 10 : 22, style: .continuous))
          .padding(8)
          .background(Color(white: 0.1))
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        guard let image = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { fatalError("render failed: \(name) \(family)") }
        try png.write(to: URL(fileURLWithPath: "\(out)/\(name)-\(family.rawValue).png"))
      }
    }
    print("wrote \(samples.count * sizes.count) previews to \(out)")
  }
}
