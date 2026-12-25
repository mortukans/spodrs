import WidgetKit
import SwiftUI

// Screen 24: small and medium widgets in light, dark and tinted (iOS 18+). Tapping opens Today.

@main
struct SpodrsWidgets: WidgetBundle {
    var body: some Widget { SpodrsIndexWidget() }
}

struct SpodrsIndexWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetShare.kind, provider: IndexProvider()) { entry in
            IndexWidgetView(entry: entry)
        }
        .configurationDisplayName(Text(verbatim: "Spodrs"))
        .description(Text(verbatim: L("widget.desc")))
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Timeline

struct IndexEntry: TimelineEntry {
    let date: Date
    let share: WidgetShare?
}

struct IndexProvider: TimelineProvider {
    func placeholder(in context: Context) -> IndexEntry { IndexEntry(date: Date(), share: .sample) }

    func getSnapshot(in context: Context, completion: @escaping (IndexEntry) -> Void) {
        let share = WidgetShare.load()
        completion(IndexEntry(date: Date(), share: share ?? (context.isPreview ? .sample : nil)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<IndexEntry>) -> Void) {
        Task {
            let now = Date()
            var share = WidgetShare.load()
            // The app writes a share whenever it gets a forecast; between app launches the widget
            // fetches the same Open-Meteo forecast itself and scores it with the same engine.
            if let s = share, !s.isFresh(now: now),
               let b = try? await ForecastService().fetch(lat: s.lat, lon: s.lon, now: now) {
                // The app may have saved a new place or forecast while this one was loading: then that one wins.
                let latest = WidgetShare.load()
                if latest == s {
                    let fresh = WidgetShare(bundle: b, lat: s.lat, lon: s.lon, label: s.label)
                    WidgetShare.save(fresh, reload: false)
                    share = fresh
                } else { share = latest }
            }
            // iOS may refresh late, so the midnight change to the next day is already in the timeline.
            let entries = (share?.timelineDates(now: now) ?? [now]).map { IndexEntry(date: $0, share: share) }
            completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(3600))))
        }
    }
}

extension WidgetShare {
    static let sample = WidgetShare(
        lat: 56.9496, lon: 24.1052, label: "Rīga",
        days: [.init(date: ForecastService.dayString(Date()), index: 86),
               .init(date: ForecastService.dayString(Date(), offset: 1), index: 78),
               .init(date: ForecastService.dayString(Date(), offset: 2), index: 41)],
        bestStart: "12:00", bestEnd: "16:00", symbol: "sun.max", savedAt: Date())
}

struct IndexWidgetView: View {
    let entry: IndexEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        IndexContent(share: entry.share, now: entry.date, medium: family == .systemMedium)
            .containerBackground(for: .widget) { Theme.soft }
            .widgetURL(URL(string: "spodrs://today"))
    }
}
