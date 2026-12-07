import Foundation
import SwiftUI

/// Where the app leaves the heatmap for the widget (see ios/Runner/AppDelegate.swift).
enum HeatpaperShared {
  static let appGroup = "group.com.heatpaper.app"
  static let snapshotKey = "snapshot"
}

/// Plain calendar days in the phone's time zone, matching the app's "yyyy-MM-dd" keys.
enum Days {
  static let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone.autoupdatingCurrent
    return c
  }()

  static func start(_ d: Date) -> Date { calendar.startOfDay(for: d) }
  static func add(_ d: Date, _ n: Int) -> Date { calendar.date(byAdding: .day, value: n, to: d) ?? d }
  static func between(_ a: Date, _ b: Date) -> Int {
    calendar.dateComponents([.day], from: start(a), to: start(b)).day ?? 0
  }

  static func key(_ d: Date) -> String {
    let c = calendar.dateComponents([.year, .month, .day], from: d)
    return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
  }

  static func parse(_ s: String) -> Date? {
    let p = s.split(separator: "-").compactMap { Int($0) }
    guard p.count == 3 else { return nil }
    return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
  }

  static func firstOfMonth(_ d: Date) -> Date {
    calendar.date(from: calendar.dateComponents([.year, .month], from: d)) ?? d
  }

  static func daysInMonth(_ d: Date) -> Int { calendar.range(of: .day, in: .month, for: d)?.count ?? 30 }
  static func dayOfMonth(_ d: Date) -> Int { calendar.component(.day, from: d) }
  static func month(_ d: Date) -> Int { calendar.component(.month, from: d) }
  /// 0 = Monday ... 6 = Sunday
  static func mondayIndex(_ d: Date) -> Int { (calendar.component(.weekday, from: d) + 5) % 7 }
  /// 0 = Sunday ... 6 = Saturday
  static func sundayIndex(_ d: Date) -> Int { calendar.component(.weekday, from: d) - 1 }
}

extension Color {
  /// 0xAARRGGBB, as Flutter's Color.toARGB32().
  init(argb: Int) {
    self.init(
      .sRGB,
      red: Double((argb >> 16) & 0xFF) / 255,
      green: Double((argb >> 8) & 0xFF) / 255,
      blue: Double(argb & 0xFF) / 255,
      opacity: Double((argb >> 24) & 0xFF) / 255
    )
  }
}

struct HeatmapColors {
  var background: Color
  var future: Color   // day still ahead
  var missed: Color   // day over, nothing done
  var filler: Color   // outside the goal range
  var label: Color
  var ring: Color     // today
  var shades: [Color] // 1-25%, 26-50%, 51-80%, 81-100% of the day's tasks done

  /// Arctic Blue, the app's default palette (lib/src/heatmap/palette.dart).
  static let arctic = HeatmapColors(
    background: Color(argb: 0xFF33_4155), future: Color(argb: 0xFF64_748B), missed: Color(argb: 0xFF00_0000),
    filler: Color(argb: 0xFF3A_4960), label: Color(argb: 0xFFCB_D5E1), ring: Color(argb: 0xFFFF_FFFF),
    shades: [Color(argb: 0xFF17_2554), Color(argb: 0xFF1D_4ED8), Color(argb: 0xFF3B_82F6), Color(argb: 0xFF93_C5FD)]
  )

  /// Lock Screen widgets are tinted by iOS, so they use brightness steps instead of colours.
  static let lockScreen = HeatmapColors(
    background: .clear, future: Color.white.opacity(0.22), missed: Color.white.opacity(0.08),
    filler: .clear, label: .white, ring: .white,
    shades: [0.45, 0.62, 0.8, 1.0].map { Color.white.opacity($0) }
  )
}

/// What the app last saved: goal range, layout, colours, a level (1-4) per productive day,
/// and today's task count. Mirrors WallpaperBridge.snapshot() in the Flutter app.
struct HeatmapSnapshot {
  var start: Date
  var end: Date
  var grid: Bool
  var colors: HeatmapColors
  var levels: [String: Int]
  var todayKey: String?
  var todayDone: Int
  var todayTotal: Int
  /// true until the app has been opened once
  var isEmpty = false

  static func load() -> HeatmapSnapshot {
    let json = UserDefaults(suiteName: HeatpaperShared.appGroup)?.string(forKey: HeatpaperShared.snapshotKey)
    return json.flatMap { parse($0) } ?? empty()
  }

  static func parse(_ json: String) -> HeatmapSnapshot? {
    guard let data = json.data(using: .utf8),
          let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let start = (j["start"] as? String).flatMap({ Days.parse($0) }),
          let end = (j["end"] as? String).flatMap({ Days.parse($0) }),
          let c = j["colors"] as? [String: Any]
    else { return nil }
    func color(_ k: String) -> Color? { (c[k] as? NSNumber).map { Color(argb: $0.intValue) } }
    guard let bg = color("bg"), let future = color("future"), let missed = color("missed"),
          let filler = color("filler"), let label = color("label"), let ring = color("ring"),
          let shades = c["shades"] as? [NSNumber], shades.count == 4
    else { return nil }
    var levels: [String: Int] = [:]
    for (k, v) in (j["levels"] as? [String: Any]) ?? [:] {
      if let n = v as? NSNumber { levels[k] = n.intValue }
    }
    let today = j["today"] as? [String: Any]
    return HeatmapSnapshot(
      start: start, end: end, grid: (j["layout"] as? String) == "grid",
      colors: HeatmapColors(
        background: bg, future: future, missed: missed, filler: filler, label: label, ring: ring,
        shades: shades.map { Color(argb: $0.intValue) }
      ),
      levels: levels,
      todayKey: today?["date"] as? String,
      todayDone: (today?["done"] as? NSNumber)?.intValue ?? 0,
      todayTotal: (today?["total"] as? NSNumber)?.intValue ?? 0
    )
  }

  /// Before the app has saved anything: Arctic Blue, the next 180 days, nothing done.
  static func empty(today: Date = Date()) -> HeatmapSnapshot {
    let t = Days.start(today)
    return HeatmapSnapshot(
      start: t, end: Days.add(t, 179), grid: false, colors: .arctic, levels: [:],
      todayKey: nil, todayDone: 0, todayTotal: 0, isEmpty: true
    )
  }

  /// A few weeks of made-up progress, for the widget gallery.
  static func sample(today: Date = Date()) -> HeatmapSnapshot {
    let t = Days.start(today)
    let start = Days.add(Days.firstOfMonth(t), -45)
    var levels: [String: Int] = [:]
    let pattern = [3, 4, 0, 2, 4, 1, 3, 4, 4, 0, 2, 3, 4]
    for i in 0..<Days.between(start, t) where pattern[i % pattern.count] > 0 {
      levels[Days.key(Days.add(start, i))] = pattern[i % pattern.count]
    }
    return HeatmapSnapshot(
      start: start, end: Days.add(start, 179), grid: false, colors: .arctic, levels: levels,
      todayKey: Days.key(t), todayDone: 2, todayTotal: 3
    )
  }

  func inRange(_ d: Date) -> Bool { d >= start && d <= end }
  func level(_ d: Date) -> Int { levels[Days.key(d)] ?? 0 }

  /// Today's ticked and total tasks, or nil when the app hasn't saved anything for today yet.
  func counts(today: Date) -> (done: Int, total: Int)? {
    guard todayKey == Days.key(today) else { return nil }
    return (done: todayDone, total: todayTotal)
  }

  /// Productive days in a row, back from today (or yesterday while today is still open).
  func streak(today: Date) -> Int {
    var d = level(today) > 0 ? today : Days.add(today, -1)
    var n = 0
    while inRange(d) && level(d) > 0 {
      n += 1
      d = Days.add(d, -1)
    }
    return n
  }

  var totalDays: Int { Days.between(start, end) + 1 }
  func dayNumber(today: Date) -> Int { min(max(Days.between(start, today) + 1, 0), totalDays) }
}
