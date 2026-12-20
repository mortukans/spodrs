import SwiftUI

/// iOS 17+. Parent supplies localized presentation data from IndexResponse and Advice.
/// Place inside the Today tab. Keep loading and offline states in the parent.
struct SpodrsToday<Nearby: View>: View {
    struct Forecast: Identifiable {
        let id: String // ISO day
        let label: String
        let degrees: String
        let weatherSymbol: String
        let weatherLabel: String
        let score: Int

        var tint: Color {
            Tier(index: score).fill
        }
    }

    let city: String
    let forecast: [Forecast]
    private var verdict: String {
        guard let n = forecast.first?.score else { return "" }
        return NSLocalizedString(Tier(index: n).key, comment: "")
    }
    let reason: String
    enum Scene: String { case clear = "car", wet = "rain", winter = "winter" }
    let scene: Scene
    let advice: Advice
    private var mapTitle: LocalizedStringKey {
        if offline { return "offline.cta" }
        if !advice.recommendWash { return "today.cta.underbody" }
        return advice.indoorOnly ? "today.cta.indoor" : "today.cta.findWash"
    }
    /// Note under the action (screens 05 and 25). Cold applies on any wash day, salt adds underbody.
    private var hintKey: LocalizedStringKey? {
        guard advice.recommendWash else { return nil }
        switch (advice.tooColdForOutdoorBays, advice.addUnderbody) {
        case (true, true): return "today.cold"          // Āra boksiem par aukstu · Iesakām apakšas mazgāšanu
        case (true, false): return "today.cold.only"    // Āra boksiem par aukstu
        case (false, true): return "today.salt.hint"    // Iesakām arī apakšas mazgāšanu
        default: return nil
        }
    }
    let offline: Bool
    let chooseCity: () -> Void
    let openSettings: () -> Void
    let showDay: (Forecast) -> Void
    let showMap: () -> Void
    let explainScore: () -> Void
    @ViewBuilder let nearby: () -> Nearby

    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var type
    private var dark: Bool { scheme == .dark }
    private var paper: Color { dark ? Theme.paperDark : .white }
    private var ink: Color { dark ? .white : Theme.inkLight }

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.height < 630
            ScrollView {
                VStack(spacing: 0) {
                    if let first = forecast.first {
                        VStack(alignment: .center, spacing: 5) {
                            HStack {
                                Button(action: chooseCity) {
                                    HStack(spacing: 6) {
                                        Image(systemName: "location.fill")
                                        Text(city).font(.headline)
                                        Image(systemName: "chevron.down").font(.caption)
                                    }.frame(minHeight: 44)
                                }
                                Spacer()
                                Image(systemName: first.weatherSymbol)
                                    .accessibilityHidden(true)
                                Text(first.degrees).font(.headline).accessibilityHidden(true)
                                Button(action: openSettings) {
                                    Image(systemName: "slider.horizontal.3")
                                        .frame(width: 44, height: 44)
                                        .background(.thinMaterial, in: Circle())
                                }.accessibilityLabel("settings.title")
                            }
                            Button { showDay(first) } label: {
                                VStack(spacing: 0) {
                                    Text("today.index")
                                        .textCase(.uppercase).tracking(1.45)
                                        .font(.caption2.weight(.semibold))
                                    Text(String(first.score))
                                        .font(.system(size: compact ? 62 : 101, weight: .medium))
                                        .tracking(-6)
                                        .contentTransition(.numericText())
                                }
                                .padding(.top, compact ? 0 : 10)
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(Text(verbatim: String.localizedStringWithFormat(
                                NSLocalizedString("today.accessibility", comment: ""),
                                Int64(first.score), verdict, reason, first.weatherLabel, first.degrees)))
                            Text(verdict).font(compact ? .title3.bold() : .title2.bold()).accessibilityHidden(true)
                            Text(reason).font(.subheadline).multilineTextAlignment(.center).accessibilityHidden(true)
                            Color.clear.frame(height: geo.size.width * 0.49)
                        }
                        .padding(.horizontal, 24)
                        .padding(.top, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(alignment: .bottom) {
                            ZStack(alignment: .bottom) {
                                (scene != .clear ? Color(red: 0.84, green: 0.87, blue: 0.90)
                                       : Color(red: 0.65, green: 0.79, blue: 0.89))
                                Image(scene.rawValue)   // "car", "rain" or "winter" in Assets.xcassets
                                    .resizable().scaledToFit()
                                    .mask(LinearGradient(stops: [
                                        .init(color: .clear, location: 0),
                                        .init(color: .black, location: 0.42)
                                    ], startPoint: .top, endPoint: .bottom))
                                if dark {
                                    LinearGradient(colors: [.black.opacity(0.8), .black.opacity(0.38)],
                                                   startPoint: .top, endPoint: .bottom)
                                }
                            }.ignoresSafeArea(edges: .top)
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            HStack {
                                Text("today.forecast").font(.title3.bold())
                                Spacer()
                                Button(action: explainScore) {
                                    HStack(spacing: 4) {
                                        Text("common.range")
                                        Image(systemName: "info.circle")
                                    }.font(.footnote).foregroundStyle(.secondary)
                                }.accessibilityLabel("settings.guide")
                            }.padding(.bottom, 6)
                            ForEach(forecast) { day in
                                if day.id != first.id { Divider() }
                                Button { showDay(day) } label: {
                                    HStack(spacing: 8) {
                                        Text(day.label).fontWeight(.medium)
                                            .frame(minWidth: 68, alignment: .leading)
                                        Image(systemName: day.weatherSymbol)
                                            .symbolRenderingMode(.multicolor)
                                            .frame(width: 26).accessibilityLabel(day.weatherLabel)
                                        Text(day.degrees).monospacedDigit()
                                        Spacer(minLength: 0)
                                        if !type.isAccessibilitySize {
                                            ProgressView(value: Double(day.score), total: 100)
                                                .tint(day.tint).frame(maxWidth: 96)
                                                .accessibilityHidden(true)
                                        }
                                        Text(String(day.score)).bold().monospacedDigit()
                                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                                    }.frame(minHeight: compact ? 46 : 56).contentShape(Rectangle())
                                }.accessibilityElement(children: .combine)
                            }
                            Button(action: showMap) {
                                Label(mapTitle, systemImage: "map").font(.headline)
                                    .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 54)
                                    .foregroundStyle(paper).background(ink, in: Capsule())
                            }.disabled(offline).opacity(offline ? 0.4 : 1).padding(.vertical, 16)
                            if !offline {
                                if let hint = hintKey {
                                    Text(hint).font(.footnote).foregroundStyle(.secondary)
                                        .frame(maxWidth: .infinity)
                                }
                                nearby()
                            }
                        }
                        .padding(.horizontal, 24).padding(.top, 21)
                        .background(paper, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                        .padding(.top, -17)
                    }
                }
            }.buttonStyle(.plain).foregroundStyle(ink).background(paper)
        }
    }
}
