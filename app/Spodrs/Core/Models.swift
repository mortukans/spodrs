// Spodrs — Models.swift
// Data models matching handoff code/server/schema.sql and the API in spec §8.
// On-phone phase: locations come from the bundled locations.json, the index from WashIndex + Open-Meteo.

import Foundation
import CoreLocation

enum WashType: String, Codable, CaseIterable, Identifiable {
    case tunnel, portal, touchless, selfService = "self_service", hand, detailing, mobile
    var id: String { rawValue }
    /// Template image in Assets.xcassets, exported from brand/icons/<name>.svg
    var iconAsset: String {
        switch self {
        case .tunnel: "w_tunnel"; case .portal: "w_portal"; case .touchless: "w_touchless"
        case .selfService: "w_self"; case .hand: "w_hand"; case .detailing: "w_detail"; case .mobile: "w_mobile"
        }
    }
    var titleKey: String { "type.\(rawValue)" }   // Tunelis, Portāla automāts, Bezkontakta, Pašapkalpošanās, Roku mazgāšana, Detailing, Mobilā mazgāšana
}

/// One wash type offered at a location, with its own indoor/outdoor flag (a site can have an indoor tunnel AND outdoor bays).
struct Offer: Codable, Hashable {
    let type: WashType
    let indoor: Bool
}

enum PaymentMethod: String, Codable, CaseIterable { case card, cash, coins, mobilly, circleKApp = "circle_k_app", nesteApp = "neste_app" }
enum Service: String, Codable, CaseIterable { case vacuum, underbody, wax, interior, vans }
enum DataSource: String, Codable { case osm, google, brandSite = "brand_site", manual, user }

struct OpeningHours: Codable, Hashable {
    /// ISO weekday 1 = Monday … 7 = Sunday. Times "HH:mm" local Europe/Riga. Empty array = closed that day.
    let days: [String: [Interval]]   // keys "1"…"7" (JSON object keys are strings)
    let alwaysOpen: Bool
    func intervals(isoWeekday: Int) -> [Interval] { days[String(isoWeekday)] ?? [] }
    struct Interval: Codable, Hashable { let open: String; let close: String }
}

struct WashLocation: Codable, Identifiable, Hashable {
    let id: UUID
    let name: String
    let brandId: UUID?
    let brandName: String?
    let offers: [Offer]
    let address: String
    let city: String
    let latitude: Double
    let longitude: Double
    let hours: OpeningHours
    let payments: [PaymentMethod]
    let services: [Service]
    let maxHeightM: Double?
    let photoPath: String?          // Supabase Storage path → build the public URL with SupabaseConfig.storageURL
    let phone: String?
    let website: String?            // may lack https:// in source data; normalise before opening
    let source: DataSource
    let verified: Bool
    let verifiedAt: Date?           // Postgres `date` → "2026-12-12", handled by JSONDecoder.spodrs
    /// Filled by the API for list/map calls (on-phone: computed from the user's point).
    var distanceM: Double?
    var sourceRef: String? = nil
    var hoursUnknown: Bool? = nil
    var guessed: Bool? = nil

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}

struct Brand: Codable, Identifiable, Hashable {
    let id: UUID
    let name: String
    let logoURL: URL?
    let website: URL?
    let appURL: URL?
    let description: String?
    let locationCount: Int
}

enum ReportKind: String, Codable { case closed, wrongData = "wrong_data", newPlace = "new_place" }
enum ReportField: String, Codable, CaseIterable { case hours, types, payments, address, other }

struct ReportDraft: Codable {
    var locationId: UUID?          // nil for new_place
    var kind: ReportKind
    var fields: [ReportField]
    var comment: String
    var photoData: Data?           // upload separately to storage, send path
    var coordinate: [Double]?      // [lat, lon] for new_place
}

// MARK: Decoding — use this decoder for every Supabase response.
// Columns are snake_case (cell_id, max_height_m), engine JSON is camelCase (bestWindow): convertFromSnakeCase handles both.
// Dates arrive as ISO-8601 timestamps (timestamptz) or plain dates ("2026-12-12").
extension JSONDecoder {
    static let spodrs: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoNoFrac = ISO8601DateFormatter()
        let day = DateFormatter(); day.calendar = Calendar(identifier: .iso8601); day.locale = Locale(identifier: "en_US_POSIX")
        day.timeZone = TimeZone(identifier: "Europe/Riga"); day.dateFormat = "yyyy-MM-dd"
        d.dateDecodingStrategy = .custom { decoder in
            let s = try decoder.singleValueContainer().decode(String.self)
            if let x = iso.date(from: s) ?? isoNoFrac.date(from: s) ?? day.date(from: s) { return x }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad date \(s)"))
        }
        return d
    }()
}

// MARK: Index

struct Penalty: Codable, Hashable { let id: String; let value: Int; let detail: String }

struct DayIndex: Codable, Hashable, Identifiable {
    var id: String { date }
    let date: String                 // "2026-04-18"
    let index: Int                   // 1…100
    let tier: Tier
    let bestWindow: Window           // "12:00"–"16:00", end exclusive
    let penalties: [Penalty]
    let reasonKeys: [String]         // 1–2 keys, e.g. ["reason.snow","reason.salt"]; join with "reason.join"
    let saltyRoads: Bool
    let tempAtBest: Double
    /// Index per start hour 09…18 (on-phone engine; drives the day detail chart).
    var hourly: [HourScore] = []
    struct Window: Codable, Hashable { let start: String; let end: String }
    struct HourScore: Codable, Hashable { let time: String; let index: Int }
}

struct IndexResponse: Codable {
    let cellId: String               // "569_160"
    let updatedAt: Date
    let rainingNow: Bool
    let currentTemp: Double
    let days: [DayIndex]             // 3 days (today, tomorrow, day after); Pro later: 7
}

// MARK: Recommendation (mirror of code/server/washIndex.ts `advise`; keep both in sync)

struct Advice {
    let recommendWash: Bool
    let addUnderbody: Bool
    let indoorOnly: Bool
    let tooColdForOutdoorBays: Bool

    init(day: DayIndex, rainingNow: Bool) {
        indoorOnly = day.tier == .mid || day.tier == .poor || rainingNow
        tooColdForOutdoorBays = day.tempAtBest < 2
        recommendWash = day.tier != .poor
        addUnderbody = day.saltyRoads
    }

    func allows(_ o: Offer) -> Bool {
        if o.type == .mobile { return !indoorOnly && !tooColdForOutdoorBays }
        if !o.indoor && indoorOnly { return false }
        if !o.indoor && o.type == .selfService && tooColdForOutdoorBays { return false }
        return true
    }
    /// A location is "recommended today" if at least one of its offers is allowed (and, with salty roads, it has underbody wash — shown as a boost, not a filter).
    func recommends(_ l: WashLocation) -> Bool { l.offers.contains(where: allows) }
}

// MARK: Filters (screen 11)

struct MapFilters: Codable, Equatable {
    var recommendedOnly = true
    var types: Set<WashType> = Set(WashType.allCases)
    var placement: Placement = .any
    var openNow = false
    var alwaysOpen = false
    var payments: Set<PaymentMethod> = []
    var services: Set<Service> = []
    var brandIds: Set<UUID> = []
    enum Placement: String, Codable { case any, indoor, outdoor }
    var activeCount: Int {
        [recommendedOnly, types.count != WashType.allCases.count, placement != .any, openNow, alwaysOpen, !payments.isEmpty, !services.isEmpty, !brandIds.isEmpty].filter { $0 }.count
    }
}
