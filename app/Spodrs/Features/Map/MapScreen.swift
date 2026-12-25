import SwiftUI
import MapKit

/// 08 map / 10 list with the same filters and the same set; 09 selection card; 08b all types.
struct MapScreen: View {
    enum Mode: Hashable { case map, list }

    @EnvironmentObject private var model: AppModel
    @State private var mode: Mode = .map
    @State private var selected: WashLocation?
    @State private var showFilters = false
    @State private var showSearch = false
    @State private var path = NavigationPath()
    @State private var camera: MapCameraPosition = .automatic
    @State private var centred: UserPoint?
    @State private var shownKm = 0.0

    var body: some View {
        NavigationStack(path: $path) {
            let results = model.results()
            ZStack(alignment: .top) {
                if model.online || mode == .list {
                    switch mode {
                    case .map:
                        mapView(results: results)
                    case .list:
                        listView(results: results)
                    }
                } else {
                    EmptyState(icon: "wifi.slash", title: "offline.cta", message: "offline.body")
                        .frame(maxHeight: .infinity)
                }
                VStack(spacing: 10) {
                    header
                    chips
                }
                .padding(.top, 4)
                .background(alignment: .top) {
                    if mode == .list { Theme.paper.ignoresSafeArea(edges: .top) }
                }
            }
            .overlay(alignment: .bottom) {
                if mode == .map {
                    if let s = selected {
                        SelectionCard(place: s, day: model.mapDay, close: { selected = nil },
                                      profile: { path.append(s) })
                            .padding(.horizontal, 14).padding(.bottom, 10)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else if let day = model.day(model.mapDay) {
                        DaySummaryCard(offset: model.mapDay, day: day, recenter: recenter)
                            .padding(.horizontal, 14).padding(.bottom, 10)
                    }
                }
            }
            .animation(.easeOut(duration: Theme.mapPreview), value: selected?.id)
            .navigationDestination(for: WashLocation.self) { PlaceScreen(place: $0, day: model.mapDay) }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showFilters) { FiltersScreen() }
            .sheet(isPresented: $showSearch) {
                SearchScreen(open: { l in showSearch = false; path.append(l) })
            }
            .onAppear { recenterIfMoved() }
            .onChange(of: model.point) { _, _ in recenterIfMoved() }
            .onChange(of: model.mapDay) { _, _ in selected = nil; showNearestIfOutside() }
            .onChange(of: model.filters) { _, _ in
                if let s = selected, !model.results().contains(where: { $0.id == s.id }) { selected = nil }
                showNearestIfOutside()
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            PillSegments(items: [(Mode.map, L("map.mode.map")), (Mode.list, L("map.mode.list"))], selection: $mode)
                .frame(maxWidth: .infinity)
                .background(mode == .map ? AnyShapeStyle(Theme.paper) : AnyShapeStyle(Color.clear), in: Capsule())
            RoundIconButton(systemImage: "magnifyingglass", label: "search.title", material: mode == .map) { showSearch = true }
            RoundIconButton(systemImage: "slider.horizontal.3", label: "filter.title", material: mode == .map) { showFilters = true }
                .overlay(alignment: .topTrailing) {
                    if model.filters.activeCount > 0 {
                        Text(String(model.filters.activeCount)).font(.caption2.bold()).foregroundStyle(.white)
                            .frame(width: 18, height: 18).background(Theme.blue, in: Circle())
                    }
                }
        }
        .padding(.horizontal, 16)
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                let suitableKey = model.mapDay == 0 ? "filter.recommended" : model.mapDay == 1 ? "filter.tomorrow" : "filter.after"
                Chip(title: L(suitableKey), on: model.filters.suitableOnly, onMap: mode == .map) { model.filters.suitableOnly.toggle() }
                if model.mapDay == 0 && !model.mapFromAlert {
                    Chip(title: L("filter.openNow"), on: model.filters.openNow, onMap: mode == .map) { model.filters.openNow.toggle() }
                }
                Chip(title: L("filter.247"), on: model.filters.alwaysOpen, onMap: mode == .map) { model.filters.alwaysOpen.toggle() }
                if model.advice(model.mapDay)?.addUnderbody == true {
                    Chip(title: L("filter.underbody"), on: model.filters.underbody, onMap: mode == .map) { model.filters.underbody.toggle() }
                }
                ForEach(WashType.onboardingOrder) { t in
                    Chip(title: L(t.titleKey), on: model.filters.types.contains(t), onMap: mode == .map) {
                        if model.filters.types.contains(t) { model.filters.types.remove(t) } else { model.filters.types.insert(t) }
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func mapView(results: [WashLocation]) -> some View {
        // With "Der šodien" off the unsuitable sites stay on the map, grey and dashed (08b).
        let unsuitable = model.filters.suitableOnly ? [] : Set(results.filter { !model.suitable($0, offset: model.mapDay, types: model.filters.types) }.map(\.id))
        return Map(position: $camera, selection: Binding(get: { selected?.id }, set: { id in
            selected = id.flatMap { i in results.first { $0.id == i } }
        })) {
            UserAnnotation()
            if let p = model.point, !p.isGPS {
                Annotation("", coordinate: p.coordinate) {
                    Circle().fill(Theme.rgb(0x1a73e8)).frame(width: 14, height: 14).overlay(Circle().stroke(.white, lineWidth: 2.5))
                }
            }
            ForEach(results) { l in
                let ok = !unsuitable.contains(l.id)
                Annotation(l.name, coordinate: l.coordinate, anchor: .center) {
                    WashPin(type: primaryType(l), selected: selected?.id == l.id, suitable: ok)
                        .accessibilityLabel(Text(verbatim: L("map.pin", l.name, Format.typesLine(l), L(ok ? "place.recommended" : "place.notToday"))))
                }
                .tag(l.id)
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .overlay(alignment: .center) {
            if results.isEmpty { NoMatchesCard().padding(.horizontal, 24) }
        }
    }

    /// Pin glyph: the first offer that passes the weather rules (spec §5.5).
    private func primaryType(_ l: WashLocation) -> WashType {
        if let a = model.advice(model.mapDay), let o = l.offers.first(where: { (model.filters.types.isEmpty || model.filters.types.contains($0.type)) && a.allows($0) }) {
            return o.type
        }
        return l.offers.first?.type ?? .portal
    }

    private func listView(results: [WashLocation]) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: 120)
                Text(verbatim: L("map.count", Int64(results.count))).font(.title2.bold()).padding(.bottom, 6)
                if results.isEmpty {
                    NoMatchesCard().padding(.top, 30)
                }
                ForEach(results) { l in
                    PlaceRow(place: l) { path.append(l) }
                    RowDivider()
                }
            }
            .padding(.horizontal, Theme.inset).padding(.bottom, 24)
        }
        .background(Theme.paper)
    }

    /// Coming back from a profile or another tab keeps the map where the person left it.
    private func recenterIfMoved() {
        guard let p = model.point else { return }
        if let c = centred, CLLocation(latitude: c.lat, longitude: c.lon).distance(from: CLLocation(latitude: p.lat, longitude: p.lon)) < 1000 { showNearestIfOutside(); return }
        recenter()
    }

    private var nearestKm: Double { (model.results().compactMap(\.distanceM).min() ?? 0) / 1000 }

    /// Few places offer underbody washing: in most towns the nearest one is far outside the usual view,
    /// and the map would look empty although the list has places.
    private func showNearestIfOutside() { if nearestKm > shownKm { recenter() } }

    private func recenter() {
        guard let p = model.point else { return }
        centred = p
        let km = max(Double(model.prefs.radiusKm ?? 10), nearestKm * 1.1)
        shownKm = km
        let span = min(km / 111 * 2.2, 6)
        camera = .region(MKCoordinateRegion(center: p.coordinate, span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span * 1.7)))
    }
}

/// 23: nothing matches the filters.
struct NoMatchesCard: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        VStack(spacing: 10) {
            Text("map.empty.title").font(.headline)
            Text("map.empty.body").font(.subheadline).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
            Button("map.empty.cta") {
                model.clearFilters()
            }
            .font(.headline).foregroundStyle(Theme.link).frame(minHeight: 44)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(Theme.paper, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
    }
}

/// Bottom card on the map: "Šodien · 52 / Līst. Izvēlies mazgātavu iekštelpās." + recenter.
struct DaySummaryCard: View {
    let offset: Int
    let day: DayIndex
    let recenter: () -> Void
    @EnvironmentObject private var model: AppModel
    var body: some View {
        let a = model.advice(offset)
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: L("common.dayScore", Format.dayLabel(offset), Int64(day.index))).font(.headline)
                Text(message(a)).font(.subheadline).foregroundStyle(Theme.muted)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            RoundIconButton(systemImage: "location.viewfinder", label: "settings.myLocation", action: recenter)
        }
        .padding(16)
        .background(Theme.paper, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.1), radius: 14, y: 4)
    }

    private func message(_ a: Advice?) -> String {
        guard let a else { return "" }
        if !a.recommendWash || a.addUnderbody { return L("today.recommended.salt") }
        if offset == 0 && model.rainingNow { return L(model.snowingNow ? "today.recommended.indoorOnly" : "today.recommended.indoor") }
        if a.indoorOnly { return L("today.recommended.indoorOnly") }
        return L("today.recommended.all")
    }
}

/// 09: selected wash with per-offer suitability.
struct SelectionCard: View {
    let place: WashLocation
    let day: Int
    let close: () -> Void
    let profile: () -> Void
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                Image(place.photoAsset).resizable().scaledToFill().frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(place.name).font(.title3.bold()).lineLimit(2)
                    Text(PlaceText.addressLine(place)).font(.subheadline).foregroundStyle(Theme.muted).lineLimit(1)
                    OpenLabel(state: place.openState())
                }
                Spacer(minLength: 0)
                RoundIconButton(systemImage: "xmark", label: "common.close", action: close)
            }
            Text(verbatim: offersLine).font(.subheadline).foregroundStyle(Theme.muted)
            HStack(spacing: 12) {
                DirectionsButton(coordinate: place.coordinate, address: PlaceText.addressLine(place, distance: false))
                SecondaryButton(title: "place.profile", systemImage: "arrow.up.right", action: profile)
            }
        }
        .padding(18)
        .background(Theme.paper, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 16, y: 4)
        .foregroundStyle(Theme.ink)
    }

    private var offersLine: String {
        let a = model.advice(day)
        return place.offers.map { o in
            ((a?.allows(o) ?? true) ? "✓ " : "× ") + L(o.type.titleKey)
        }.joined(separator: " · ")
    }
}

enum PlaceText {
    static func addressLine(_ l: WashLocation, distance: Bool = true) -> String {
        let addr = l.address == l.city ? l.city : l.address
        if distance, let km = Format.km(l.distanceM) { return L("common.pair", addr, km) }
        return addr
    }
}

/// List row (10, 15, Today's nearby).
struct PlaceRow: View {
    let place: WashLocation
    var compact = false
    var status: AnyView? = nil
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(place.photoAsset).resizable().scaledToFill().frame(width: compact ? 52 : 64, height: compact ? 52 : 64)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(place.name).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                    Text(Format.typesLine(place)).font(.subheadline).foregroundStyle(Theme.muted).lineLimit(2)
                    if let status { status } else { OpenLabel(state: place.openState()) }
                }
                Spacer(minLength: 8)
                if let km = Format.km(place.distanceM) {
                    Text(km).font(.subheadline).foregroundStyle(Theme.muted).monospacedDigit()
                }
            }
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}
