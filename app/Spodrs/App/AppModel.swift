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
    var anyDistance = false          // set when clearing filters found nothing within the saved radius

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
    private let service: ForecastService
    private let clock: () -> Date
    private var inFlight: (cell: String, task: Task<Void, Never>)?
    private var locatedAt = Date.distantPast

    init(setup: WashSetup? = nil, service: ForecastService = ForecastService(), online: Bool? = nil, clock: @escaping () -> Date = Date.init) {
        self.service = service
        self.clock = clock
        self.setup = setup ?? WashSetup()
        places = PlaceStore()
        location = LocationService()
        favourites = Favourites()
        if let d = UserDefaults.standard.data(forKey: "spodrs.point"), let p = try? JSONDecoder().decode(UserPoint.self, from: d) {
            point = p
        }
        if let point, let cached = usable(at: point) { forecast = .loaded(cached) }
        resetFilters()
        if let online { self.online = online; return }   // fixed in tests
        monitor.pathUpdateHandler = { [weak self] path in
            let ok = path.status == .satisfied
            Task { @MainActor in self?.setOnline(ok) }
        }
        monitor.start(queue: DispatchQueue(label: "spodrs.net"))
    }

    private func setOnline(_ ok: Bool) {
        let cameBack = ok && !online
        online = ok
        guard cameBack else { return }
        switch forecast {
        case .offline, .failed: Task { await refresh(force: true) }
        default: break
        }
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

    var snowingNow: Bool { bundle?.snowing(at: clock()) ?? false }

    func day(_ offset: Int) -> DayIndex? { days[safe: offset] }

    func advice(_ offset: Int) -> Advice? {
        guard let d = day(offset) else { return nil }
        return Advice(day: d, rainingNow: offset == 0 && rainingNow)
    }

    // MARK: forecast

    private static func cellId(_ p: UserPoint) -> String { ForecastService.cell(lat: p.lat, lon: p.lon).id }

    /// The newest saved forecast for this place (memory or disk: the background refresh writes the disk copy),
    /// scored for the current day. nil for another place or when it is too old to score today.
    private func usable(at p: UserPoint) -> ForecastBundle? {
        let id = Self.cellId(p)
        return [bundle, ForecastCache.load()].compactMap { $0 }
            .filter { $0.response.cellId == id }
            .max { $0.savedAt < $1.savedAt }?
            .current(now: clock())
    }

    private func show(_ s: ForecastState) { if forecast != s { forecast = s } }

    func refresh(force: Bool = false) async {
        guard let p = point else { return }
        let cell = Self.cellId(p)
        let saved = usable(at: p)
        if let saved {
            if case .offline = forecast { show(.offline(saved)) } else { show(.loaded(saved)) }
            // Just after midnight a saved forecast covers two days only: fetch the third.
            if !force, saved.response.days.count == 3, (0..<30 * 60).contains(clock().timeIntervalSince(saved.savedAt)) {
                show(.loaded(saved))
                await publish(saved, for: p)
                return
            }
        } else {
            show(.loading)
        }
        // One request per place at a time. It runs in its own task, so leaving a screen cannot cancel it half-way.
        if let running = inFlight, running.cell == cell { await running.task.value; return }
        let task = Task { await load(p, cell: cell) }
        inFlight = (cell, task)
        await task.value
    }

    private func load(_ p: UserPoint, cell: String) async {
        let fresh = try? await service.fetch(lat: p.lat, lon: p.lon, now: clock())
        if inFlight?.cell == cell { inFlight = nil }
        // Another place was chosen while this was loading: its own request decides what is shown.
        guard let here = point, Self.cellId(here) == cell else { return }
        if let fresh {
            ForecastCache.save(fresh)
            show(.loaded(fresh))
        } else if let saved = usable(at: here) {
            show(.offline(saved))
        } else {
            show(.failed)
        }
        await publish(bundle, for: here)
    }

    /// The widget and the alert always get exactly the forecast that Today shows.
    private func publish(_ b: ForecastBundle?, for p: UserPoint) async {
        let share = b.map { WidgetShare(bundle: $0, lat: p.lat, lon: p.lon, label: p.label) }
            // Nothing for this place yet: the widget must not keep the previous place's score. It fetches by itself.
            ?? WidgetShare(lat: p.lat, lon: p.lon, label: p.label, days: [], bestStart: nil, bestEnd: nil, symbol: nil, savedAt: .distantPast)
        if WidgetShare.load() != share { WidgetShare.save(share) }
        await AlertScheduler.reschedule(prefs: prefs, bundle: b, city: p.label, now: clock())
        AlertScheduler.scheduleRefresh(prefs: prefs)
    }

    /// App opened or back in front: refresh, and follow the phone when "Mana vieta" is the chosen place.
    func activate() async {
        await refresh()
        guard let p = point, p.isGPS, location.allowed, clock().timeIntervalSince(locatedAt) > 10 * 60 else { return }
        locatedAt = clock()
        guard let l = await location.requestAndLocate(),
              l.distance(from: CLLocation(latitude: p.lat, longitude: p.lon)) > 500 else { return }
        let label = await LocationService.label(for: l)
        guard point == p else { return }   // a city was chosen meanwhile
        point = UserPoint(lat: l.coordinate.latitude, lon: l.coordinate.longitude, label: label, isGPS: true)
        await refresh()
    }

    // MARK: location

    func useGPS() async -> Bool {
        guard let l = await location.requestAndLocate() else { return false }
        let label = await LocationService.label(for: l)
        locatedAt = clock()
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

    /// "Notīrīt filtrus" must always lead somewhere: when even the weather rules or the saved radius
    /// leave nothing (few places offer underbody washing), those are lifted too.
    func clearFilters() {
        filters = MapFilterState()
        if results().isEmpty { filters.suitableOnly = false }
        if results().isEmpty { filters.anyDistance = true }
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
        let radius = f.anyDistance ? nil : setup.current.radiusKm
        let q = f.query.trimmingCharacters(in: .whitespaces).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        let now = clock()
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

    /// The alert is about one calendar day: tapped the next morning that day is already "today".
    func handleNotification(route: String?, date: String? = nil) {
        guard route == "tomorrow" else { return }
        let offset = date.map { d in (0..<3).first { ForecastService.dayString(clock(), offset: $0) == d } } ?? 1
        guard let offset else { returnToToday(); return }   // an old alert: that day is over
        openMap(day: offset, fromAlert: offset > 0)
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
