import Foundation
import CoreLocation
import UserNotifications
import BackgroundTasks

// MARK: - Cities (screen 20)

struct City: Identifiable, Hashable {
    let name: String
    let lat: Double
    let lon: Double
    var id: String { name }

    /// Search without caring about Latvian diacritics ("cesis" finds "Cēsis").
    func matches(_ q: String) -> Bool {
        let n = q.trimmingCharacters(in: .whitespaces)
        if n.isEmpty { return true }
        return name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .contains(n.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil))
    }

    static let all: [City] = [
        .init(name: "Rīga", lat: 56.9496, lon: 24.1052), .init(name: "Daugavpils", lat: 55.8747, lon: 26.5362),
        .init(name: "Liepāja", lat: 56.5047, lon: 21.0108), .init(name: "Jelgava", lat: 56.6511, lon: 23.7214),
        .init(name: "Jūrmala", lat: 56.9680, lon: 23.7704), .init(name: "Ventspils", lat: 57.3894, lon: 21.5606),
        .init(name: "Rēzekne", lat: 56.5099, lon: 27.3331), .init(name: "Valmiera", lat: 57.5385, lon: 25.4264),
        .init(name: "Cēsis", lat: 57.3119, lon: 25.2706), .init(name: "Jēkabpils", lat: 56.4990, lon: 25.8570),
        .init(name: "Ogre", lat: 56.8162, lon: 24.6140), .init(name: "Tukums", lat: 56.9671, lon: 23.1554),
        .init(name: "Salaspils", lat: 56.8614, lon: 24.3497), .init(name: "Sigulda", lat: 57.1537, lon: 24.8598),
        .init(name: "Bauska", lat: 56.4079, lon: 24.1944), .init(name: "Kuldīga", lat: 56.9677, lon: 21.9681),
        .init(name: "Olaine", lat: 56.7852, lon: 23.9381), .init(name: "Saldus", lat: 56.6637, lon: 22.4881),
        .init(name: "Talsi", lat: 57.2445, lon: 22.5889), .init(name: "Dobele", lat: 56.6260, lon: 23.2789),
        .init(name: "Ķekava", lat: 56.8282, lon: 24.2300), .init(name: "Mārupe", lat: 56.9071, lon: 24.0545),
        .init(name: "Ādaži", lat: 57.0750, lon: 24.3240), .init(name: "Krāslava", lat: 55.8951, lon: 27.1681),
        .init(name: "Ludza", lat: 56.5462, lon: 27.7190), .init(name: "Madona", lat: 56.8540, lon: 26.2170),
        .init(name: "Gulbene", lat: 57.1749, lon: 26.7527), .init(name: "Alūksne", lat: 57.4242, lon: 27.0466),
        .init(name: "Smiltene", lat: 57.4242, lon: 25.9016), .init(name: "Limbaži", lat: 57.5133, lon: 24.7136),
        .init(name: "Aizkraukle", lat: 56.6047, lon: 25.2552), .init(name: "Preiļi", lat: 56.2942, lon: 26.7247),
        .init(name: "Balvi", lat: 57.1314, lon: 27.2658), .init(name: "Valka", lat: 57.7752, lon: 26.0177),
        .init(name: "Saulkrasti", lat: 57.2617, lon: 24.4157), .init(name: "Lielvārde", lat: 56.7206, lon: 24.8106),
        .init(name: "Iecava", lat: 56.5980, lon: 24.2070), .init(name: "Grobiņa", lat: 56.5350, lon: 21.1660),
    ]
}

/// Where the forecast and the map are centred.
struct UserPoint: Codable, Equatable {
    var lat: Double
    var lon: Double
    var label: String
    var isGPS: Bool
    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
}

// MARK: - Location (screen 02 / 33)

@MainActor
final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var status: CLAuthorizationStatus
    @Published private(set) var last: CLLocation?
    private let manager = CLLocationManager()
    private var waiters: [CheckedContinuation<CLLocation?, Never>] = []

    override init() {
        status = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    var denied: Bool { status == .denied || status == .restricted }
    var allowed: Bool { status == .authorizedWhenInUse || status == .authorizedAlways }

    /// Asks for permission only when the user chose "Izmantot manu atrašanās vietu" (spec §3).
    func requestAndLocate() async -> CLLocation? {
        if status == .notDetermined { manager.requestWhenInUseAuthorization() }
        else if !allowed { return nil }
        return await withCheckedContinuation { c in
            waiters.append(c)
            if allowed { manager.requestLocation() }
            // Fails soft after 12 s.
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 12_000_000_000)
                self?.finish(nil)
            }
        }
    }

    private func finish(_ l: CLLocation?) {
        if let l { last = l }
        let w = waiters; waiters = []
        w.forEach { $0.resume(returning: l ?? last) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        let s = m.authorizationStatus
        Task { @MainActor in
            self.status = s
            if self.allowed, !self.waiters.isEmpty { self.manager.requestLocation() }
            if self.denied { self.finish(nil) }
        }
    }
    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let l = locations.last
        Task { @MainActor in self.finish(l) }
    }
    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.finish(nil) }
    }

    /// "Rīga, Teika" from the system geocoder, else the nearest listed city.
    static func label(for l: CLLocation) async -> String {
        if let p = try? await CLGeocoder().reverseGeocodeLocation(l, preferredLocale: Locale(identifier: "lv_LV")).first {
            let city = p.locality ?? p.subAdministrativeArea
            if let city, let sub = p.subLocality, sub != city { return L("common.pair", city, sub).replacingOccurrences(of: " · ", with: ", ") }
            if let city { return city }
        }
        return nearestCity(l.coordinate).name
    }

    static func nearestCity(_ c: CLLocationCoordinate2D) -> City {
        let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
        return City.all.min { here.distance(from: CLLocation(latitude: $0.lat, longitude: $0.lon)) < here.distance(from: CLLocation(latitude: $1.lat, longitude: $1.lon)) }!
    }
}

// MARK: - Favourites (screen 15, stored on the device)

@MainActor
final class Favourites: ObservableObject {
    @Published private(set) var ids: [UUID]
    private let key = "spodrs.favourites"
    init() {
        ids = (UserDefaults.standard.array(forKey: key) as? [String] ?? []).compactMap(UUID.init(uuidString:))
    }
    func contains(_ id: UUID) -> Bool { ids.contains(id) }
    func toggle(_ id: UUID) {
        if let i = ids.firstIndex(of: id) { ids.remove(at: i) } else { ids.insert(id, at: 0) }
        UserDefaults.standard.set(ids.map(\.uuidString), forKey: key)
    }
}

// MARK: - Tomorrow alert (spec §9), on-phone version

/// With no server yet, the phone checks tomorrow's score itself: whenever a forecast is refreshed
/// (app open or background refresh) it schedules one local notification for today's chosen time if
/// tomorrow meets the minimum. Same text as the push (push.title / push.body), at most one per day.
enum AlertScheduler {
    static let taskId = "lv.spodrs.app.refresh"
    static let prefix = "spodrs.tomorrow."

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func reschedule(prefs: WashPreferences, bundle: ForecastBundle?, city: String, now: Date = Date()) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        guard prefs.alerts, let bundle, bundle.response.days.count > 1 else {
            center.removePendingNotificationRequests(withIdentifiers: pending); return
        }
        let today = ForecastService.dayString(now)
        let tomorrow = bundle.response.days.first { $0.date == ForecastService.dayString(now, offset: 1) }
        let id = prefix + today
        center.removePendingNotificationRequests(withIdentifiers: pending.filter { $0 != id })
        guard let tomorrow, tomorrow.index >= prefs.minimumScore else {
            center.removePendingNotificationRequests(withIdentifiers: [id]); return
        }
        var cal = Calendar(identifier: .gregorian); cal.timeZone = ForecastService.riga
        var c = cal.dateComponents([.year, .month, .day], from: now)
        c.hour = prefs.reminderHour; c.minute = prefs.reminderMinute
        guard let fire = cal.date(from: c), fire > now else { return }
        if UserDefaults.standard.string(forKey: "spodrs.alert.lastSentOn") == today && !pending.contains(id) { return }

        let text = WashCopy.tomorrow(score: tomorrow.index, city: city,
                                     start: Format.hour(tomorrow.bestWindow.start), end: Format.hour(tomorrow.bestWindow.end))
        let content = UNMutableNotificationContent()
        content.title = text.title; content.body = text.body; content.sound = .default
        content.userInfo = ["route": "tomorrow"]
        let trigger = UNCalendarNotificationTrigger(dateMatching: cal.dateComponents(in: ForecastService.riga, from: fire).filtered, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        UserDefaults.standard.set(today, forKey: "spodrs.alert.lastSentOn")
    }

    /// Ask iOS to wake the app before the alert time to refresh the forecast.
    static func scheduleRefresh(prefs: WashPreferences) {
        guard prefs.alerts else { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskId); return }
        let r = BGAppRefreshTaskRequest(identifier: taskId)
        var cal = Calendar(identifier: .gregorian); cal.timeZone = ForecastService.riga
        var c = cal.dateComponents([.year, .month, .day], from: Date())
        c.hour = max(0, prefs.reminderHour - 3); c.minute = 0
        var when = cal.date(from: c) ?? Date()
        if when < Date() { when = cal.date(byAdding: .day, value: 1, to: when) ?? Date() }
        r.earliestBeginDate = when
        try? BGTaskScheduler.shared.submit(r)
    }
}

private extension DateComponents {
    var filtered: DateComponents {
        DateComponents(timeZone: timeZone, year: year, month: month, day: day, hour: hour, minute: minute)
    }
}

// MARK: - Reports (screen 18): kept on the phone until the server exists

struct StoredReport: Codable, Identifiable {
    var id = UUID()
    var createdAt = Date()
    var locationId: UUID?
    var kind: ReportKind
    var fields: [ReportField]
    var comment: String
    var hasPhoto: Bool
}

enum ReportOutbox {
    static var url: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("reports.json")
    }
    static func all() -> [StoredReport] {
        (try? JSONDecoder().decode([StoredReport].self, from: Data(contentsOf: url))) ?? []
    }
    static func add(_ r: StoredReport, photo: Data?) {
        var xs = all(); xs.append(r)
        if let d = try? JSONEncoder().encode(xs) { try? d.write(to: url, options: .atomic) }
        if let photo { try? photo.write(to: url.deletingLastPathComponent().appendingPathComponent("report-\(r.id).jpg")) }
    }
}
