import Foundation
import CoreLocation

/// Opening status in Europe/Riga time.
enum OpenState: Equatable {
    case alwaysOpen
    case openUntil(String)   // "22:00"
    case closed
    case unknown

    var isOpen: Bool { switch self { case .alwaysOpen, .openUntil: true; default: false } }
}

extension WashLocation {
    func openState(at date: Date = Date()) -> OpenState {
        if hours.alwaysOpen { return .alwaysOpen }
        if hoursUnknown == true || hours.days.values.allSatisfy(\.isEmpty) { return .unknown }
        let c = Self.rigaCalendar.dateComponents([.weekday, .hour, .minute], from: date)
        let iso = ((c.weekday ?? 1) + 5) % 7 + 1          // Sunday=1 → 7, Monday=2 → 1
        let minutes = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        for i in hours.intervals(isoWeekday: iso) {
            let o = Self.minutes(i.open), e = Self.minutes(i.close)
            let close = e <= o ? e + 24 * 60 : e        // past midnight
            if minutes >= o && minutes < close { return .openUntil(i.close) }
        }
        // Still open from yesterday's late interval?
        let prev = iso == 1 ? 7 : iso - 1
        for i in hours.intervals(isoWeekday: prev) {
            let o = Self.minutes(i.open), e = Self.minutes(i.close)
            if e <= o && minutes < e { return .openUntil(i.close) }
        }
        return .closed
    }

    private static let rigaCalendar: Calendar = {
        var c = Calendar(identifier: .gregorian); c.timeZone = ForecastService.riga; return c
    }()

    static func minutes(_ hhmm: String) -> Int {
        let p = hhmm.split(separator: ":").compactMap { Int($0) }
        return (p.first ?? 0) * 60 + (p.count > 1 ? p[1] : 0)
    }

    var hasUnderbody: Bool { services.contains(.underbody) }
    var isIndoorAny: Bool { offers.contains(where: \.indoor) }
    var types: [WashType] {
        var seen = Set<WashType>(); return offers.map(\.type).filter { seen.insert($0).inserted }
    }
    var photoAsset: String { "photo_" + (offers.first?.type.photoName ?? "bays") }
}

extension WashType {
    var photoName: String {
        switch self {
        case .selfService: "self_service"
        default: rawValue
        }
    }
    var photoAsset: String { "photo_" + photoName }
}

/// All bundled car washes (OSM import, tools/osm). Distances are filled from the user's point.
@MainActor
final class PlaceStore: ObservableObject {
    @Published private(set) var all: [WashLocation] = []

    init(bundle: Bundle = .main) {
        guard let url = bundle.url(forResource: "locations", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return }
        let d = JSONDecoder()
        d.dateDecodingStrategy = JSONDecoder.spodrs.dateDecodingStrategy
        all = (try? d.decode([WashLocation].self, from: data)) ?? []
    }

    private var nearCache: (lat: Double, lon: Double, list: [WashLocation])?

    /// Locations with distanceM from `point`, nearest first. Every screen asks for this on each redraw,
    /// so the sorted list is kept until the point changes.
    func near(_ point: CLLocationCoordinate2D?) -> [WashLocation] {
        guard let point else { return all }
        if let c = nearCache, c.lat == point.latitude, c.lon == point.longitude { return c.list }
        let here = CLLocation(latitude: point.latitude, longitude: point.longitude)
        let list = all.map { l in
            var x = l
            x.distanceM = here.distance(from: CLLocation(latitude: l.latitude, longitude: l.longitude))
            return x
        }.sorted { ($0.distanceM ?? 0) < ($1.distanceM ?? 0) }
        nearCache = (point.latitude, point.longitude, list)
        return list
    }

    func location(_ id: UUID) -> WashLocation? { all.first { $0.id == id } }

    /// Same brand (screen 14).
    func network(of l: WashLocation) -> [WashLocation] {
        guard let b = l.brandName, !b.isEmpty else { return [] }
        return all.filter { $0.brandName == b }
    }
}

/// Ranking (spec §5.5): with salty roads, underbody first, then distance.
enum Ranking {
    static func sort(_ xs: [WashLocation], advice: Advice) -> [WashLocation] {
        guard advice.addUnderbody else { return xs.sorted { ($0.distanceM ?? 0) < ($1.distanceM ?? 0) } }
        return xs.sorted {
            if $0.hasUnderbody != $1.hasUnderbody { return $0.hasUnderbody }
            return ($0.distanceM ?? 0) < ($1.distanceM ?? 0)
        }
    }
}

enum Format {
    static var locale: Locale { Locale.current }

    static func km(_ metres: Double?) -> String? {
        guard let metres else { return nil }
        let km = metres / 1000
        let f = NumberFormatter(); f.locale = locale
        f.minimumFractionDigits = km < 10 ? 1 : 0; f.maximumFractionDigits = km < 10 ? 1 : 0
        return L("common.distance", f.string(from: NSNumber(value: km)) ?? "")
    }

    static func degrees(_ t: Double) -> String {
        let n = Int(t.rounded())
        return L("common.temperature", n > 0 ? "+\(n)" : "\(n)")
    }

    /// "12" from "12:00" (push body uses whole hours; spec §9).
    static func hour(_ hhmm: String) -> String {
        let h = Int(hhmm.prefix(2)) ?? 0
        return String(h)
    }

    /// "7:00" from "07:00" (place hours).
    static func clock(_ hhmm: String) -> String {
        let p = hhmm.split(separator: ":")
        guard p.count == 2, let h = Int(p[0]) else { return hhmm }
        return "\(h):\(p[1])"
    }

    static func time(_ date: Date) -> String {
        let f = DateFormatter(); f.locale = locale; f.timeZone = ForecastService.riga
        f.setLocalizedDateFormatFromTemplate("HH:mm")
        return f.string(from: date)
    }

    static func shortDate(_ date: Date) -> String {
        let f = DateFormatter(); f.locale = locale; f.timeZone = ForecastService.riga
        f.dateFormat = "dd.MM.yyyy"
        return f.string(from: date)
    }

    static func dayLabel(_ offset: Int) -> String {
        L(offset == 0 ? "day.today" : offset == 1 ? "day.tomorrow" : "day.after")
    }

    static func typesLine(_ l: WashLocation) -> String {
        l.types.map { L($0.titleKey) }.joined(separator: " · ")
    }

    static func open(_ s: OpenState) -> String {
        switch s {
        case .alwaysOpen: L("place.open.247")
        case .openUntil(let t): L("place.open.until", clock(t))
        case .closed: L("place.closed")
        case .unknown: ""
        }
    }
}
