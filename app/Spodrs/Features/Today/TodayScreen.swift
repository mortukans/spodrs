import SwiftUI

/// Today tab: 04 (clear), 05 (rain), 06 (winter), 25 (cold), plus 21 offline, 22 loading, 34 error.
struct TodayScreen: View {
    @EnvironmentObject private var model: AppModel
    @State private var citySheet = false
    @State private var settingsSheet = false
    @State private var guideSheet = false
    @State private var dayDetail: Int?
    @State private var place: WashLocation?

    var body: some View {
        Group {
            switch model.forecast {
            case .idle, .loading:
                LoadingView()
            case .failed:
                ForecastErrorView(retry: { Task { await model.refresh(force: true) } },
                                  favourites: { model.tab = .favourites })
            case .loaded(let b), .offline(let b):
                if b.response.days.isEmpty {
                    LoadingView()
                } else {
                    TodayContent(bundle: b, offline: isOffline,
                                 chooseCity: { citySheet = true }, openSettings: { settingsSheet = true },
                                 showDay: { dayDetail = $0 }, explain: { guideSheet = true },
                                 openPlace: { place = $0 })
                }
            }
        }
        .refreshable { await model.refresh(force: true) }
        .sheet(isPresented: $citySheet) {
            CityScreen { city in
                model.choose(city); citySheet = false
                Task { await model.refresh(force: true) }
            }
        }
        .sheet(isPresented: $settingsSheet) { SettingsScreen() }
        .sheet(isPresented: $guideSheet) { GuideScreen() }
        .sheet(item: Binding(get: { dayDetail.map { DayRef(offset: $0) } }, set: { dayDetail = $0?.offset })) { ref in
            DayDetailScreen(offset: ref.offset)
        }
        .sheet(item: $place) { p in NavigationStack { PlaceScreen(place: p, day: 0) } }
    }

    private var isOffline: Bool { if case .offline = model.forecast { true } else { false } }
}

struct DayRef: Identifiable { let offset: Int; var id: Int { offset } }

enum HeroKind: String { case clear = "car", wet = "rain", winter = "winter" }

/// Presentation rules from spec §5.3 / §6.
enum TodayCopy {
    static func scene(_ day: DayIndex, bundle: ForecastBundle, rainingNow: Bool) -> HeroKind {
        let w = bundle.weather(for: day.date)
        if w.labelKey == "weather.snow" || day.penalties.contains(where: { $0.id == "snow" }) { return .winter }
        if rainingNow || w.labelKey == "weather.rain" { return .wet }
        return .clear
    }

    /// Reason line: 1–2 parts, " · ". Second part starts lower-case in Latvian ("Šobrīd līst · uz ceļiem sāls").
    static func reason(_ day: DayIndex) -> String {
        let keys = day.reasonKeys
        if keys == ["reason.salt"] && (day.tier == .good || day.tier == .excellent) {
            return L("reason.saltTemp", Format.signed(day.tempAtBest))
        }
        guard keys.count == 2 else { return keys.first.map { L($0) } ?? "" }
        var second = L(keys[1])
        if Locale.current.language.languageCode?.identifier == "lv", let f = second.first {
            second = f.lowercased() + second.dropFirst()
        }
        return L("reason.join", L(keys[0]), second)
    }

    static func actionKey(_ a: Advice, offline: Bool) -> LocalizedStringKey {
        if offline { return "offline.cta" }
        if !a.recommendWash { return "today.cta.underbody" }
        return a.indoorOnly ? "today.cta.indoor" : "today.cta.findWash"
    }

    /// Note under the action (05, 25). Cold applies on any wash day, salt adds underbody.
    static func hintKey(_ a: Advice) -> LocalizedStringKey? {
        guard a.recommendWash else { return "today.fallback.body" }
        switch (a.tooColdForOutdoorBays, a.addUnderbody) {
        case (true, true): return "today.cold"
        case (true, false): return "today.cold.only"
        case (false, true): return "today.salt.hint"
        default: return nil
        }
    }
}

extension Format {
    static func signed(_ t: Double) -> String {
        let n = Int(t.rounded()); return n > 0 ? "+\(n)" : "\(n)"
    }
}

struct TodayContent: View {
    let bundle: ForecastBundle
    let offline: Bool
    let chooseCity: () -> Void
    let openSettings: () -> Void
    let showDay: (Int) -> Void
    let explain: () -> Void
    let openPlace: (WashLocation) -> Void

    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var appeared = false

    var body: some View {
        let days = bundle.response.days
        let today = days[0]
        let advice = Advice(day: today, rainingNow: bundle.response.rainingNow)
        let scene = TodayCopy.scene(today, bundle: bundle, rainingNow: bundle.response.rainingNow)
        let weather = bundle.weather(for: today.date)
        let verdict = L(today.tier.key)
        let reason = TodayCopy.reason(today)
        let degrees = Format.degrees(bundle.response.currentTemp)

        GeometryReader { geo in
            let compact = geo.size.height < 630
            ScrollView {
                VStack(spacing: 0) {
                    // Hero: score and verdict on clear sky above the vehicle (spec §6)
                    VStack(spacing: 5) {
                        HStack(spacing: 8) {
                            Button(action: chooseCity) {
                                HStack(spacing: 6) {
                                    Image(systemName: model.point?.isGPS == true ? "location" : "mappin")
                                    Text(model.cityLabel).font(.headline).lineLimit(1)
                                    Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                                }
                                .frame(minHeight: 44)
                            }
                            .accessibilityHint(Text("city.title"))
                            Spacer()
                            Image(systemName: weather.symbol).accessibilityHidden(true)
                            Text(degrees).font(.headline).accessibilityHidden(true)
                            RoundIconButton(systemImage: "slider.horizontal.3", label: "settings.title", material: true, action: openSettings)
                        }
                        if offline {
                            Text(verbatim: L("offline.title", Format.time(bundle.savedAt)))
                                .font(.footnote.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 6)
                                .background(.regularMaterial, in: Capsule())
                        }
                        Button { showDay(0) } label: {
                            VStack(spacing: 0) {
                                Text("today.index").textCase(.uppercase).tracking(1.45).font(.caption.weight(.semibold))
                                Text(String(appeared || reduce ? today.index : 0))
                                    .font(.system(size: compact ? 62 : 101, weight: .medium))
                                    .tracking(compact ? -3 : -6)
                                    .monospacedDigit()
                                    .contentTransition(.numericText())
                                Text(verdict).font(compact ? .title3.bold() : .title2.bold()).multilineTextAlignment(.center)
                                Text(reason).font(.subheadline).multilineTextAlignment(.center).padding(.top, 4)
                            }
                            .padding(.top, compact ? 0 : 10)
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(verbatim: L("today.accessibility", Int64(today.index), verdict, reason, L(weather.labelKey), degrees)))
                        .accessibilityAddTraits(.isButton)
                        Color.clear.frame(height: geo.size.width * 0.49)
                    }
                    .padding(.horizontal, Theme.inset)
                    .padding(.top, 6)
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(scheme == .dark ? Color.white : Theme.inkLight)
                    .background(alignment: .bottom) { HeroScene(scene: scene, dark: scheme == .dark) }

                    // Forecast panel overlapping the scene by 17 pt (negative padding, R-19)
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Text("today.forecast").font(.title3.bold())
                            Spacer()
                            Button(action: explain) {
                                HStack(spacing: 4) { Text("common.range"); Image(systemName: "info.circle") }
                                    .font(.footnote).foregroundStyle(Theme.muted).frame(minHeight: 44)
                            }
                            .accessibilityLabel(Text("settings.guide"))
                        }
                        ForEach(Array(days.enumerated()), id: \.element.date) { i, day in
                            if i > 0 { RowDivider() }
                            ForecastRow(label: Format.dayLabel(i), day: day, weather: bundle.weather(for: day.date),
                                        degrees: Format.degrees(day.tempAtBest), compact: compact, animate: appeared,
                                        delay: Double(i) * 0.08) { showDay(i) }
                        }
                        PrimaryButton(title: TodayCopy.actionKey(advice, offline: offline), systemImage: "map") {
                            model.openMap(day: 0)
                        }
                        .disabled(offline).opacity(offline ? 0.4 : 1)
                        .padding(.top, 16).padding(.bottom, 10)
                        if offline {
                            Text("offline.body").font(.footnote).foregroundStyle(Theme.muted).frame(maxWidth: .infinity)
                        } else {
                            if let hint = TodayCopy.hintKey(advice) {
                                Text(hint).font(.footnote).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                                    .frame(maxWidth: .infinity)
                            }
                            NearbyList(open: openPlace)
                        }
                    }
                    .padding(.horizontal, Theme.inset).padding(.top, 21).padding(.bottom, 24)
                    .background(Theme.paper, in: UnevenRoundedRectangle(topLeadingRadius: Theme.panelRadius, topTrailingRadius: Theme.panelRadius, style: .continuous))
                    .padding(.top, -17)
                }
            }
            .scrollIndicators(.hidden)
            .foregroundStyle(Theme.ink)
            .background(Theme.paper)
        }
        .onAppear {
            withAnimation(reduce ? nil : .easeOut(duration: Theme.score)) { appeared = true }
        }
    }
}

struct HeroScene: View {
    let scene: HeroKind
    let dark: Bool
    var body: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: scene == .clear ? [Theme.rgb(0xa6c9e3), Theme.rgb(0xcfe1ee)] : [Theme.rgb(0xc9d1da), Theme.rgb(0xdfe4ea)],
                           startPoint: .top, endPoint: .bottom)
            Image(scene.rawValue).resizable().scaledToFit()
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.42)],
                                     startPoint: .top, endPoint: .bottom))
            if dark {
                LinearGradient(colors: [.black.opacity(0.8), .black.opacity(0.38)], startPoint: .top, endPoint: .bottom)
            }
        }
        .ignoresSafeArea(edges: .top)
        .accessibilityHidden(true)
    }
}

struct ForecastRow: View {
    let label: String
    let day: DayIndex
    let weather: (symbol: String, labelKey: String)
    let degrees: String
    let compact: Bool
    let animate: Bool
    let delay: Double
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(label).fontWeight(.medium).frame(minWidth: 68, alignment: .leading)
                Image(systemName: weather.symbol).symbolRenderingMode(.multicolor).frame(width: 26)
                    .accessibilityLabel(Text(LocalizedStringKey(weather.labelKey)))
                Text(degrees).monospacedDigit().foregroundStyle(Theme.muted)
                Spacer(minLength: 8)
                if !typeSize.isAccessibilitySize {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.soft)
                            Capsule().fill(day.tier.fill)
                                .frame(width: g.size.width * CGFloat(animate || reduce ? day.index : 0) / 100)
                                .animation(reduce ? nil : .easeOut(duration: Theme.forecastFill).delay(delay), value: animate)
                        }
                    }
                    .frame(width: 96, height: 6)
                    .accessibilityHidden(true)
                }
                Text(String(day.index)).font(.headline).monospacedDigit().frame(minWidth: 30, alignment: .trailing)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
            }
            .frame(minHeight: compact ? 46 : Theme.forecastRow)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(LocalizedStringKey(day.tier.key)))
    }
}

/// "Tuvumā" under the action: today's preferences, salt ranking.
struct NearbyList: View {
    let open: (WashLocation) -> Void
    @EnvironmentObject private var model: AppModel
    var body: some View {
        let items = model.recommendedToday()
        let underbody = model.advice(0)?.addUnderbody ?? false
        VStack(alignment: .leading, spacing: 0) {
            Text(underbody ? "today.nearby.underbody" : "today.nearby").font(.title3.bold()).padding(.top, 22).padding(.bottom, 4)
            if items.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("today.empty").foregroundStyle(Theme.muted)
                    Button("today.edit") { model.tab = .map }.foregroundStyle(Theme.link).frame(minHeight: 44)
                }
            } else {
                ForEach(items) { l in
                    PlaceRow(place: l, compact: true) { open(l) }
                    if l.id != items.last?.id { RowDivider() }
                }
            }
        }
    }
}

// MARK: 22 Loading

struct LoadingView: View {
    @State private var phase = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        VStack(spacing: 16) {
            RoundedRectangle(cornerRadius: 8).fill(Theme.soft).frame(width: 160, height: 14)
            RoundedRectangle(cornerRadius: 16).fill(Theme.soft).frame(width: 140, height: 90)
            RoundedRectangle(cornerRadius: 8).fill(Theme.soft).frame(width: 220, height: 22)
            Spacer().frame(height: 40)
            ForEach(0..<3, id: \.self) { _ in RoundedRectangle(cornerRadius: 10).fill(Theme.soft).frame(height: 44) }
            Text("loading").font(.subheadline).foregroundStyle(Theme.muted).padding(.top, 12)
        }
        .padding(Theme.inset)
        .opacity(reduce ? 1 : (phase ? 0.55 : 1))
        .animation(reduce ? nil : .easeInOut(duration: 0.9).repeatForever(), value: phase)
        .onAppear { phase = true }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.paper)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("loading"))
    }
}

// MARK: 34 Forecast error

struct ForecastErrorView: View {
    let retry: () -> Void
    let favourites: () -> Void
    var body: some View {
        VStack(spacing: 12) {
            Spacer()
            EmptyState(icon: "cloud.bolt", title: "forecast.error", message: "forecast.body")
            Spacer()
            PrimaryButton(title: "forecast.retry", systemImage: "arrow.clockwise", action: retry)
            Button("forecast.saved", action: favourites).foregroundStyle(Theme.link).frame(minHeight: 44)
        }
        .padding(Theme.inset)
        .background(Theme.paper)
    }
}
