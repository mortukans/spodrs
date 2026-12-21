import SwiftUI
import CoreLocation
import Network

enum AppTab: Hashable { case today, map, favourites }

/// Map / list filter state (screens 08, 10, 11). Starts from the saved preferences.
struct MapFilterState: Equatable {
    var suitableOnly = true          // "Der šodien" (weather eligibility)
    var openNow = false
    var alwaysOpen = false
    var underbody = false
    var types: Set<WashType> = []    // empty = Visi veidi
    var query = ""

    var activeCount: Int {
        [!suitableOnly, openNow, alwaysOpen, underbody, !types.isEmpty].filter { $0 }.count
    }
}

enum ForecastState: Equatable {
    case idle, loading
    case loaded(ForecastBundle)
    case offline(ForecastBundle)     // screen 21: cached data, no network
    case failed                      // screen 34
}

@MainActor
final class AppModel: ObservableObject {
    let setup: WashSetup
    let places: PlaceStore
    let location: LocationService
    let favourites: Favourites

    @Published var tab: AppTab = .today
    @Published var point: UserPoint? { didSet { savePoint() } }
    @Published private(set) var forecast: ForecastState = .idle
    @Published var mapDay = 0                 // 0 today, 1 tomorrow, 2 day after
    @Published var mapFromAlert = false       // alert / future day: open-now never applies (spec §5.5)
    @Published var filters = MapFilterState()
    @Published private(set) var online = true
    @Published var showOnboardingAgain = false

    private let monitor = NWPathMonitor()
    private let service = ForecastService()

    init(setup: WashSetup? = nil) {
        self.setup = setup ?? WashSetup()
        places = PlaceStore()
        location = LocationService()
        favourites = Favourites()
        if let d = UserDefaults.standard.data(forKey: "spodrs.point"), let p = try? JSONDecoder().decode(UserPoint.self, from: d) {
            point = p
        }
        if let cached = ForecastCache.load() { forecast = .loaded(cached) }
        resetFilters()
        monitor.pathUpdateHandler = { [weak self] path in
            let ok = path.status == .satisfied
            Task { @MainActor in self?.online = ok }
        }
        monitor.start(queue: DispatchQueue(label: "spodrs.net"))
    }

    private func savePoint() {
        if let point, let d = try? JSONEncoder().encode(point) { UserDefaults.standard.set(d, forKey: "spodrs.point") }
        else { UserDefaults.standard.removeObject(forKey: "spodrs.point") }
    }

    var prefs: WashPreferences { setup.current }
    var cityLabel: String { point?.label ?? setup.current.manualCity ?? City.all[0].name }
    var coordinate: CLLocationCoordinate2D? { point?.coordinate }

    var bundle: ForecastBundle? {
        switch forecast { case .loaded(let b), .offline(let b): b; default: nil }
    }
    var days: [DayIndex] { bundle?.response.days ?? [] }
    var rainingNow: Bool { bundle?.response.rainingNow ?? false }

    func day(_ offset: Int) -> DayIndex? { days[safe: offset] }

    func advice(_ offset: Int) -> Advice? {
        guard let d = day(offset) else { return nil }
        return Advice(day: d, rainingNow: offset == 0 && rainingNow)
    }

    // MARK: forecast

    func refresh(force: Bool = false) async {
        guard let p = point else { return }
        if !force, let b = bundle, Date().timeIntervalSince(b.savedAt) < 30 * 60,
           ForecastService.cell(lat: p.lat, lon: p.lon).id == b.response.cellId,
           b.response.days.first?.date == ForecastService.dayString(Date()) {
            WidgetShare.save(WidgetShare(bundle: b, lat: p.lat, lon: p.lon, label: cityLabel))
            return
        }
        if bundle == nil { forecast = .loading }
        do {
            let b = try await service.fetch(lat: p.lat, lon: p.lon)
            ForecastCache.save(b)
            forecast = .loaded(b)
        } catch {
            if let cached = ForecastCache.load(), !online || error as? ForecastError == .network { forecast = .offline(cached) }
            else { forecast = .failed }
        }
        if let b = bundle { WidgetShare.save(WidgetShare(bundle: b, lat: p.lat, lon: p.lon, label: cityLabel)) }
        await AlertScheduler.reschedule(prefs: prefs, bundle: bundle, city: cityLabel)
        AlertScheduler.scheduleRefresh(prefs: prefs)
    }

    // MARK: location

    func useGPS() async -> Bool {
        guard let l = await location.requestAndLocate() else { return false }
        let label = await LocationService.label(for: l)
        point = UserPoint(lat: l.coordinate.latitude, lon: l.coordinate.longitude, label: label, isGPS: true)
        return true
    }

    func choose(_ city: City) {
        point = UserPoint(lat: city.lat, lon: city.lon, label: city.name, isGPS: false)
        setup.draft.manualCity = city.name
    }

    // MARK: places

    var nearby: [WashLocation] { places.near(coordinate) }

    func resetFilters() {
        let p = setup.current
        filters = MapFilterState(suitableOnly: true, openNow: p.openNow, alwaysOpen: false, underbody: p.underbody, types: p.methods, query: "")
    }

    /// Does `l` pass the weather rules for `offset` with the chosen types (spec §5.5: same offer)?
    func suitable(_ l: WashLocation, offset: Int, types: Set<WashType>) -> Bool {
        guard let a = advice(offset) else { return true }
        return l.offers.contains { (types.isEmpty || types.contains($0.type)) && a.allows($0) }
    }

    /// The set shown on the map and the list (same set, same count).
    func results(offset: Int? = nil, filters f: MapFilterState? = nil) -> [WashLocation] {
        let day = offset ?? mapDay
        let f = f ?? filters
        let advice = advice(day)
        let applyOpenNow = f.openNow && day == 0 && !mapFromAlert
        let radius = setup.current.radiusKm
        let q = f.query.trimmingCharacters(in: .whitespaces).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        let now = Date()
        let xs = nearby.filter { l in
            if let radius, let d = l.distanceM, d > Double(radius) * 1000 { return false }
            if !f.types.isEmpty && !l.offers.contains(where: { f.types.contains($0.type) }) { return false }
            if f.suitableOnly && !suitable(l, offset: day, types: f.types) { return false }
            if (f.underbody || (f.suitableOnly && advice?.recommendWash == false)) && !l.hasUnderbody { return false }
            if f.alwaysOpen && !l.hours.alwaysOpen { return false }
            if applyOpenNow && !l.openState(at: now).isOpen { return false }
            if !q.isEmpty {
                let hay = ([l.name, l.address, l.city, l.brandName ?? ""] + l.types.map { L($0.titleKey) })
                    .joined(separator: " ").folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                if !hay.contains(q) { return false }
            }
            return true
        }
        return advice.map { Ranking.sort(xs, advice: $0) } ?? xs
    }

    /// Today's "Tuvumā" list under the action (spec: preferences, today only).
    func recommendedToday(limit: Int = 3) -> [WashLocation] {
        guard let a = advice(0) else { return [] }
        let p = setup.current
        let now = Date()
        let xs = nearby.filter { p.matches($0, advice: a, isOpen: $0.openState(at: now).isOpen, isToday: true) }
        return Array(Ranking.sort(xs, advice: a).prefix(limit))
    }

    func matchCount(_ prefs: WashPreferences) -> Int {
        guard let a = advice(0) else { return 0 }
        let now = Date()
        return nearby.filter { prefs.matches($0, advice: a, isOpen: $0.openState(at: now).isOpen, isToday: true) }.count
    }

    /// Opening the map for a day (Today action, day detail, alert).
    func openMap(day: Int, fromAlert: Bool = false) {
        mapDay = day
        mapFromAlert = fromAlert || day != 0
        resetFilters()
        tab = .map
    }

    func returnToToday() {
        mapDay = 0; mapFromAlert = false
        filters.openNow = setup.current.openNow   // today's preference comes back (24b)
        tab = .today
    }

    func handleNotification(route: String?) {
        if route == "tomorrow" { openMap(day: 1, fromAlert: true) }
    }

    // MARK: settings

    func saveSetup() {
        try? setup.finish()
        resetFilters()
        Task {
            await refresh(force: false)
            await AlertScheduler.reschedule(prefs: prefs, bundle: bundle, city: cityLabel)
            AlertScheduler.scheduleRefresh(prefs: prefs)
        }
    }

    func resetPreferences() {
        try? setup.resetFiltersAndAlerts()
        resetFilters()
        Task { await AlertScheduler.reschedule(prefs: prefs, bundle: bundle, city: cityLabel) }
    }
}
