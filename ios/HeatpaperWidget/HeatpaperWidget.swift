import SwiftUI
import WidgetKit

/// Home Screen and Lock Screen widget. The app saves a snapshot whenever tasks change
/// (AppDelegate.swift); the widget redraws from it, and again just after midnight so
/// "today" moves on even if the app isn't opened.

struct HeatmapEntry: TimelineEntry {
  let date: Date
  let snapshot: HeatmapSnapshot
}

struct HeatmapProvider: TimelineProvider {
  func placeholder(in context: Context) -> HeatmapEntry {
    HeatmapEntry(date: Date(), snapshot: .sample())
  }

  func getSnapshot(in context: Context, completion: @escaping (HeatmapEntry) -> Void) {
    let saved = HeatmapSnapshot.load()
    // The widget gallery shows made-up progress until the app has real data.
    completion(HeatmapEntry(date: Date(), snapshot: context.isPreview && saved.isEmpty ? .sample() : saved))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<HeatmapEntry>) -> Void) {
    let now = Date()
    let snapshot = HeatmapSnapshot.load()
    let nextDay = Days.add(Days.start(now), 1).addingTimeInterval(5)
    let entries = [
      HeatmapEntry(date: now, snapshot: snapshot),
      HeatmapEntry(date: nextDay, snapshot: snapshot),
    ]
    completion(Timeline(entries: entries, policy: .after(nextDay)))
  }
}

struct HeatpaperWidgetView: View {
  @Environment(\.widgetFamily) private var widgetFamily
  let entry: HeatmapEntry

  private var family: HeatmapFamily {
    switch widgetFamily {
    case .systemSmall: return .small
    case .systemMedium: return .medium
    case .accessoryRectangular: return .lockRectangular
    case .accessoryCircular: return .lockCircular
    case .accessoryInline: return .lockInline
    default: return .large
    }
  }

  var body: some View {
    HeatmapWidgetContent(family: family, snapshot: entry.snapshot, today: Days.start(entry.date))
      .widgetBackground(family.isLockScreen ? .clear : entry.snapshot.colors.background, padded: !family.isLockScreen)
  }
}

extension View {
  /// iOS 17+ wants the background declared for the widget; older versions just get padding.
  @ViewBuilder
  func widgetBackground(_ color: Color, padded: Bool) -> some View {
    if #available(iOS 17.0, *) {
      containerBackground(for: .widget) { color }
    } else if padded {
      padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(color)
    } else {
      self
    }
  }
}

struct HeatpaperWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "HeatpaperWidget", provider: HeatmapProvider()) { entry in
      HeatpaperWidgetView(entry: entry)
    }
    .configurationDisplayName("Heatpaper")
    .description("Your heatmap and today's tasks. It updates as you tick them off.")
    .supportedFamilies([
      .systemSmall, .systemMedium, .systemLarge,
      .accessoryRectangular, .accessoryCircular, .accessoryInline,
    ])
  }
}

@main
struct HeatpaperWidgetBundle: WidgetBundle {
  var body: some Widget {
    HeatpaperWidget()
  }
}
