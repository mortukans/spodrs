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
    @Published var point: UserPoint? { didSet { pointChanges += 1; savePoint() } }
    @Published private(set) var forecast: ForecastState = .idle
    @Published var mapDay = 0                 // 0 today, 1 tomorrow, 2 day after
    @Published var mapFromAlert = false       // alert / future day: open-now never applies (spec §5.5)
    @Published var filters = MapFilterState()
    @Published private(set) var online = true
    @Published var showOnboardingAgain = false

    private let monitor = NWPathMonitor()
    private let service: ForecastService
    private let clock: () -> Date
    private var inFlight: (id: Int, cell: String, task: Task<Void, Never>)?
    private var requests = 0                  // number of the newest forecast request
    private var pointChanges = 0
    private let locate: (() async -> (CLLocation, String)?)?
    private var locatedAt = Date.distantPast

    init(setup: WashSetup? = nil, service: ForecastService = ForecastService(), online: Bool? = nil, clock: @escaping () -> Date = Date.init,
         locate: (() async -> (CLLocation, String)?)? = nil) {
        self.locate = locate
        self.service = service
        self.clock = clock
        self.setup = setup ?? WashSetup()
        places = PlaceStore()
        location = LocationService()
        favourites = Favourites()
        if let p = Self.savedPoint() { point = p }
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

    private static func savedPoint() -> UserPoint? {
        UserDefaults.standard.data(forKey: "spodrs.point").flatMap { try? JSONDecoder().decode(UserPoint.self, from: $0) }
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
            if !force, saved.response.days.count == 3, (0..<30 * 60).contains(clock().timeIntervalSince(saved.savedAt)),
               newerWidgetShare(than: saved, for: p) == nil {
                show(.loaded(saved))
                await publish(saved, for: p)
                return
            }
        } else {
            show(.loading)
        }
        // One request per place at a time. It runs in its own task, so leaving a screen cannot cancel it half-way.
        if let running = inFlight, running.cell == cell { await running.task.value; return }
        requests += 1
        let id = requests
        let task = Task { await load(p, cell: cell, id: id) }
        inFlight = (id, cell, task)
        // A new place: the previous place's score and alert go now, not when the answer comes. The app may be closed before that.
        if saved == nil, WidgetShare.load().map({ ForecastService.cell(lat: $0.lat, lon: $0.lon).id }) != cell {
            await publish(nil, for: p)
        }
        await task.value
    }

    private func load(_ p: UserPoint, cell: String, id: Int) async {
        // Scored again on arrival: the answer may come after midnight.
        let fresh = (try? await service.fetch(lat: p.lat, lon: p.lon, now: clock()))?.current(now: clock())
        if inFlight?.id == id { inFlight = nil }
        // Another place was chosen while this was loading: its own request decides what is shown.
        guard let here = point, Self.cellId(here) == cell else { return }
        let saved = usable(at: here)
        if let fresh {
            // The place was changed away and back, or the background refresh ran: a newer answer is not replaced by this one.
            if let saved, saved.savedAt > fresh.savedAt { show(.loaded(saved)) }
            else { ForecastCache.save(fresh); show(.loaded(fresh)) }
        } else if id != requests {
            return   // a newer request for this place decides
        } else if let saved {
            show(.offline(saved))
        } else {
            show(.failed)
        }
        await publish(bundle, for: here)
    }

    /// The widget fetches by itself while the app is closed, so for this place it can be ahead of the app.
    private func newerWidgetShare(than b: ForecastBundle?, for p: UserPoint) -> WidgetShare? {
        guard var w = WidgetShare.load(), ForecastService.cell(lat: w.lat, lon: w.lon).id == Self.cellId(p),
              w.savedAt <= clock(), w.savedAt > (b?.savedAt ?? .distantPast), !w.current(now: clock()).isEmpty else { return nil }
        w.lat = p.lat; w.lon = p.lon; w.label = p.label
        return w
    }

    /// The widget and the alert get the forecast that Today shows. Only without a connection may the widget
    /// know a newer one: that one stays.
    private func publish(_ b: ForecastBundle?, for p: UserPoint) async {
        let share = newerWidgetShare(than: b, for: p) ?? b.map { WidgetShare(bundle: $0, lat: p.lat, lon: p.lon, label: p.label) }
            // Nothing for this place yet: the widget must not keep the previous place's score. It fetches by itself.
            ?? WidgetShare(lat: p.lat, lon: p.lon, label: p.label, days: [], bestStart: nil, bestEnd: nil, symbol: nil, savedAt: .distantPast)
        if WidgetShare.load() != share { WidgetShare.save(share) }
        await AlertScheduler.reschedule(prefs: prefs, bundle: b, city: p.label, now: clock())
        AlertScheduler.scheduleRefresh(prefs: prefs)
    }

    /// iOS woke the app before the alert time. The person may open the app and change the place or the alert
    /// while the answer is on its way, so both are read again afterwards.
    static func backgroundRefresh(service: ForecastService = ForecastService(), store: UserDefaults = .standard, clock: () -> Date = Date.init) async {
        guard let p = savedPoint(), let b = try? await service.fetch(lat: p.lat, lon: p.lon, now: clock()),
              let here = savedPoint(), cellId(here) == b.response.cellId else { return }
        let saved = ForecastCache.load().flatMap { $0.response.cellId == b.response.cellId && $0.savedAt > b.savedAt ? $0 : nil }
        guard let newest = (saved ?? b).current(now: clock()) else { return }
        if saved == nil { ForecastCache.save(newest) }
        let share = WidgetShare(bundle: newest, lat: here.lat, lon: here.lon, label: here.label)
        if WidgetShare.load() != share { WidgetShare.save(share) }
        await AlertScheduler.reschedule(prefs: WashSetup(store: store).current, bundle: newest, city: here.label, now: clock())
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

    /// false: no position. nil: another place was chosen while the phone was still searching, and that choice stays.
    func useGPS() async -> Bool? {
        let before = pointChanges
        let found = await position()
        guard pointChanges == before else { return nil }
        guard let (l, label) = found else { return false }
        locatedAt = clock()
        point = UserPoint(lat: l.coordinate.latitude, lon: l.coordinate.longitude, label: label, isGPS: true)
        return true
    }

    private func position() async -> (CLLocation, String)? {
        if let locate { return await locate() }
        guard let l = await location.requestAndLocate() else { return nil }
        return (l, await LocationService.label(for: l))
    }

    /// Settings: only the city is saved, not switches left unsaved on another settings screen.
    func saveCity(_ city: City) {
        setup.begin()
        choose(city)
        try? setup.finish()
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
