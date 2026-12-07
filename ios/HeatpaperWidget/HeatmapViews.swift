import SwiftUI

/// The sizes Heatpaper draws. Kept free of WidgetKit so tools/ios_widget_preview.swift can
/// render the same views to images on any Mac.
enum HeatmapFamily: String, CaseIterable {
  case small, medium, large, lockRectangular, lockCircular, lockInline

  var isLockScreen: Bool { self == .lockRectangular || self == .lockCircular || self == .lockInline }
}

/// Draws heatmap squares like the app and the Android wallpaper (lib/src/heatmap/painter.dart,
/// HeatmapWallpaperService.kt), sized to whatever rectangle it is given.
struct HeatmapPainter {
  let snap: HeatmapSnapshot
  let colors: HeatmapColors
  let today: Date

  private static let monthNames = [
    "JANUARY", "FEBRUARY", "MARCH", "APRIL", "MAY", "JUNE",
    "JULY", "AUGUST", "SEPTEMBER", "OCTOBER", "NOVEMBER", "DECEMBER",
  ]

  static func monthName(_ d: Date) -> String { monthNames[Days.month(d) - 1] }

  func color(_ d: Date) -> Color {
    if !snap.inRange(d) { return colors.filler }
    let l = snap.level(d)
    if l > 0 { return colors.shades[min(l, 4) - 1] }
    return d < today ? colors.missed : colors.future
  }

  func cell(_ ctx: inout GraphicsContext, x: CGFloat, y: CGFloat, pitch: CGFloat, day: Date) {
    let size = pitch * 0.8
    let r = pitch * 0.18
    ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: size, height: size), cornerRadius: r), with: .color(color(day)))
    if day == today && snap.inRange(day) {
      let pad = size * 0.17
      let ring = CGRect(x: x - pad, y: y - pad, width: size + 2 * pad, height: size + 2 * pad)
      ctx.stroke(Path(roundedRect: ring, cornerRadius: r + pad), with: .color(colors.ring), lineWidth: max(1, size * 0.08))
    }
  }

  /// Weeks as columns (or rows), Sunday first, from the week holding `from` to the one holding `to`.
  /// Picks whichever direction gives bigger squares unless told.
  func drawWeeks(_ ctx: inout GraphicsContext, in r: CGRect, from: Date, to: Date, landscape: Bool? = nil) {
    let first = Days.add(from, -Days.sundayIndex(from))
    let weeks = max(1, Days.between(first, to) / 7 + 1)
    let wide = min(r.width / CGFloat(weeks), r.height / 7)
    let tall = min(r.width / 7, r.height / CGFloat(weeks))
    let across = landscape ?? (wide >= tall)
    let pitch = across ? wide : tall
    let cols = across ? weeks : 7
    let rows = across ? 7 : weeks
    let off = pitch * 0.1
    let gx = r.minX + (r.width - CGFloat(cols) * pitch) / 2 + off
    let gy = r.minY + (r.height - CGFloat(rows) * pitch) / 2 + off
    for wk in 0..<weeks {
      for wd in 0..<7 {
        let d = Days.add(first, wk * 7 + wd)
        let cx = across ? wk : wd
        let cy = across ? wd : wk
        cell(&ctx, x: gx + CGFloat(cx) * pitch, y: gy + CGFloat(cy) * pitch, pitch: pitch, day: d)
      }
    }
  }

  /// As many weeks as fit across `r` at full height, keeping today in view.
  func drawRecentWeeks(_ ctx: inout GraphicsContext, in r: CGRect) {
    let pitch = r.height / 7
    let cols = max(1, Int(r.width / pitch))
    let first = Days.add(snap.start, -Days.sundayIndex(snap.start))
    let total = Days.between(first, snap.end) / 7 + 1
    if total <= cols {
      drawWeeks(&ctx, in: r, from: snap.start, to: snap.end, landscape: true)
      return
    }
    // today's week about two thirds of the way across, without running past the goal
    let todayWeek = Int((Double(Days.between(first, today)) / 7).rounded(.down))
    let startWeek = max(0, min(todayWeek - (cols * 2) / 3, total - cols))
    let from = Days.add(first, startWeek * 7)
    drawWeeks(&ctx, in: r, from: from, to: Days.add(from, cols * 7 - 1), landscape: true)
  }

  private struct Month {
    let first: Date
    let days: [Date]
    let rowMin: Int
    let rows: Int
  }

  private func months() -> [Month] {
    var out: [Month] = []
    var m = Days.firstOfMonth(snap.start)
    while m <= snap.end {
      let lead = Days.mondayIndex(m)
      let days = (0..<Days.daysInMonth(m)).map { Days.add(m, $0) }.filter { snap.inRange($0) }
      let idx = days.map { (Days.dayOfMonth($0) - 1 + lead) / 7 }
      if let lo = idx.min(), let hi = idx.max() {
        out.append(Month(first: m, days: days, rowMin: lo, rows: hi - lo + 1))
      }
      m = Days.calendar.date(byAdding: .month, value: 1, to: m) ?? Days.add(m, 31)
    }
    return out
  }

  private func label(_ ctx: inout GraphicsContext, _ s: String, at p: CGPoint, size: CGFloat) {
    let text = Text(s).font(.system(size: size, weight: .bold)).kerning(size * 0.05).foregroundColor(colors.label)
    ctx.draw(text, at: p, anchor: .bottomLeading)
  }

  /// One small calendar per month of the goal, Monday first, arranged for the biggest squares.
  func drawMonths(_ ctx: inout GraphicsContext, in r: CGRect) {
    let ms = months()
    guard !ms.isEmpty else { return }
    let labelU: CGFloat = 1.5, gapU: CGFloat = 0.8, colGapU: CGFloat = 1.5

    func groups(_ perRow: Int) -> [[Month]] {
      stride(from: 0, to: ms.count, by: perRow).map { Array(ms[$0..<min($0 + perRow, ms.count)]) }
    }
    func unitsH(_ g: [[Month]]) -> CGFloat {
      let rows = g.reduce(0) { $0 + ($1.map(\.rows).max() ?? 0) }
      return CGFloat(rows) + CGFloat(g.count) * labelU + CGFloat(g.count - 1) * gapU
    }
    var perRow = 1
    var pitch: CGFloat = 0
    for n in 1...min(6, ms.count) {
      let unitsW = CGFloat(n * 7) + CGFloat(n - 1) * colGapU
      let p = min(r.width / unitsW, r.height / unitsH(groups(n)))
      if p > pitch {
        pitch = p
        perRow = n
      }
    }
    let rowsOfMonths = groups(perRow)
    let fontSize = max(pitch * 0.62, 6)
    let monthW = 7 * pitch
    var top = r.minY + (r.height - unitsH(rowsOfMonths) * pitch) / 2
    for g in rowsOfMonths {
      let rh = g.map(\.rows).max() ?? 0
      let rowW = (CGFloat(g.count * 7) + CGFloat(g.count - 1) * colGapU) * pitch
      let left = r.minX + (r.width - rowW) / 2 + pitch * 0.1
      for (i, mo) in g.enumerated() {
        let x0 = left + CGFloat(i) * (7 + colGapU) * pitch
        let full = HeatmapPainter.monthName(mo.first)
        let name = CGFloat(full.count) * fontSize * 0.72 <= monthW ? full : String(full.prefix(3))
        label(&ctx, name, at: CGPoint(x: x0, y: top + labelU * pitch - pitch * 0.3), size: fontSize)
        let lead = Days.mondayIndex(mo.first)
        for d in mo.days {
          let row = (Days.dayOfMonth(d) - 1 + lead) / 7 - mo.rowMin
          cell(&ctx, x: x0 + CGFloat(Days.mondayIndex(d)) * pitch, y: top + labelU * pitch + CGFloat(row) * pitch, pitch: pitch, day: d)
        }
      }
      top += (labelU + CGFloat(rh) + gapU) * pitch
    }
  }

  /// The whole month holding `day`, Monday first (days outside the goal show as filler).
  func drawMonth(_ ctx: inout GraphicsContext, in r: CGRect, containing day: Date) {
    let m = Days.firstOfMonth(day)
    let lead = Days.mondayIndex(m)
    let count = Days.daysInMonth(m)
    let rows = (count - 1 + lead) / 7 + 1
    let pitch = min(r.width / 7, r.height / CGFloat(rows))
    let x0 = r.minX + (r.width - 7 * pitch) / 2 + pitch * 0.1
    let y0 = r.minY + (r.height - CGFloat(rows) * pitch) / 2 + pitch * 0.1
    for i in 0..<count {
      let d = Days.add(m, i)
      cell(&ctx, x: x0 + CGFloat(Days.mondayIndex(d)) * pitch, y: y0 + CGFloat((i + lead) / 7) * pitch, pitch: pitch, day: d)
    }
  }
}

/// What each widget size shows.
struct HeatmapWidgetContent: View {
  let family: HeatmapFamily
  let snapshot: HeatmapSnapshot
  let today: Date

  private var painter: HeatmapPainter {
    HeatmapPainter(snap: snapshot, colors: family.isLockScreen ? .lockScreen : snapshot.colors, today: today)
  }

  private var counts: (done: Int, total: Int)? { snapshot.counts(today: today) }
  private var streak: Int { snapshot.streak(today: today) }

  /// "2/5", or nil when there's nothing planned today
  private var todayShort: String? {
    guard let c = counts, c.total > 0 else { return nil }
    return "\(c.done)/\(c.total)"
  }

  private var todayLong: String {
    if snapshot.isEmpty { return "Open Heatpaper to start" }
    guard let c = counts, c.total > 0 else { return "No tasks yet today" }
    return c.done == c.total ? "All \(c.total) done today" : "Today \(c.done) of \(c.total)"
  }

  private var progressText: String {
    if streak > 0 { return "\(streak)-day streak" }
    if today < snapshot.start { return "Starts in \(Days.between(today, snapshot.start)) days" }
    if today > snapshot.end { return "Goal finished" }
    return "Day \(snapshot.dayNumber(today: today)) of \(snapshot.totalDays)"
  }

  var body: some View {
    switch family {
    case .small: small
    case .medium: medium
    case .large: large
    case .lockRectangular: rectangular
    case .lockCircular: circular
    case .lockInline: inline
    }
  }

  private func canvas(_ draw: @escaping (HeatmapPainter, inout GraphicsContext, CGRect) -> Void) -> some View {
    let p = painter
    return Canvas { ctx, size in draw(p, &ctx, CGRect(origin: .zero, size: size)) }
  }

  private var statsLine: some View {
    HStack(spacing: 6) {
      Text(todayLong)
      Spacer(minLength: 4)
      if streak > 0 { Image(systemName: "flame.fill") }
      Text(progressText)
    }
    .font(.system(size: 13, weight: .semibold))
    .foregroundColor(snapshot.colors.label)
    .lineLimit(1)
    .minimumScaleFactor(0.75)
  }

  private var small: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .firstTextBaseline, spacing: 4) {
        Text(HeatmapPainter.monthName(today)).kerning(0.6)
        Spacer(minLength: 2)
        if streak > 0 {
          Image(systemName: "flame.fill")
          Text("\(streak)")
        }
      }
      .font(.system(size: 12, weight: .bold))
      .foregroundColor(snapshot.colors.label)
      .lineLimit(1)
      .minimumScaleFactor(0.7)
      canvas { p, ctx, r in p.drawMonth(&ctx, in: r, containing: today) }
      Text(snapshot.isEmpty ? "Open Heatpaper" : (todayShort.map { "\($0) done today" } ?? "No tasks yet"))
        .font(.system(size: 12, weight: .semibold))
        .foregroundColor(snapshot.colors.label)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
  }

  private var medium: some View {
    VStack(alignment: .leading, spacing: 10) {
      statsLine
      canvas { p, ctx, r in p.drawRecentWeeks(&ctx, in: r) }
    }
  }

  private var large: some View {
    VStack(alignment: .leading, spacing: 10) {
      statsLine
      canvas { p, ctx, r in
        if p.snap.grid {
          p.drawWeeks(&ctx, in: r, from: p.snap.start, to: p.snap.end)
        } else {
          p.drawMonths(&ctx, in: r)
        }
      }
    }
  }

  private var rectangular: some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack(spacing: 4) {
        Text(todayShort.map { "\($0) today" } ?? "Heatpaper")
        Spacer(minLength: 2)
        if streak > 0 {
          Image(systemName: "flame.fill")
          Text("\(streak)")
        }
      }
      .font(.system(size: 13, weight: .semibold))
      .lineLimit(1)
      .minimumScaleFactor(0.7)
      canvas { p, ctx, r in p.drawRecentWeeks(&ctx, in: r) }
    }
    .foregroundColor(.white)
  }

  private var circular: some View {
    let c = counts ?? (done: 0, total: 0)
    let fraction = c.total > 0 ? CGFloat(c.done) / CGFloat(c.total) : 0
    return ZStack {
      Circle().stroke(Color.white.opacity(0.25), lineWidth: 5)
      Circle()
        .trim(from: 0, to: fraction)
        .stroke(Color.white, style: StrokeStyle(lineWidth: 5, lineCap: .round))
        .rotationEffect(.degrees(-90))
      VStack(spacing: 0) {
        Text(todayShort ?? "–").font(.system(size: 15, weight: .bold)).minimumScaleFactor(0.6)
        Text("today").font(.system(size: 9, weight: .medium)).opacity(0.8)
      }
      .padding(.horizontal, 6)
    }
    .padding(3)
    .foregroundColor(.white)
  }

  private var inline: some View {
    Label {
      Text(streak > 0 ? "\(streak)-day streak · \(todayShort ?? "0/0") today" : "\(todayShort ?? "No tasks") today")
    } icon: {
      Image(systemName: "flame.fill")
    }
  }
}
