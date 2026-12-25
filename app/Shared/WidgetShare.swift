import Foundation
import Security
import WidgetKit

/// What the home-screen widget needs: where to forecast and the latest scores the app computed.
/// Shared between the app and the widget extension through a keychain access group
/// (`<team prefix>lv.spodrs.shared`), which every provisioning profile already allows,
/// so no App Group has to be registered on the developer portal.
struct WidgetShare: Codable, Equatable {
    struct Day: Codable, Equatable { let date: String; let index: Int }

    var lat: Double
    var lon: Double
    var label: String
    var days: [Day]                 // today, tomorrow, day after
    var bestStart: String?          // today's best window, "12:00"
    var bestEnd: String?            // end exclusive, "16:00"
    var symbol: String?             // SF Symbol for today's weather
    var savedAt: Date

    static let kind = "SpodrsIndex"
    private static let service = "lv.spodrs.widget"
    private static let account = "share"

    /// `$(AppIdentifierPrefix)` from Info.plist; empty in unsigned simulator builds.
    private static var group: String? {
        guard let p = Bundle.main.object(forInfoDictionaryKey: "SpodrsAppIdPrefix") as? String,
              !p.isEmpty, !p.contains("$") else { return nil }
        return p + "lv.spodrs.shared"
    }

    private static func query() -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if let g = group { q[kSecAttrAccessGroup as String] = g }
        return q
    }

    /// Tests keep the share in memory (unsigned test builds have no keychain group).
    static var stub: (load: () -> WidgetShare?, save: (WidgetShare) -> Void)?

    static func load() -> WidgetShare? {
        if let stub { return stub.load() }
        var q = query()
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(WidgetShare.self, from: data)
    }

    /// Stores the share; `reload` asks WidgetKit to redraw (the app does, the widget itself does not).
    static func save(_ s: WidgetShare, reload: Bool = true) {
        if let stub { stub.save(s); return }
        guard let data = try? JSONEncoder().encode(s) else { return }
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        let status = SecItemUpdate(query() as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            let add = query().merging(attrs) { $1 }
            SecItemAdd(add as CFDictionary, nil)
        }
        if reload { WidgetCenter.shared.reloadTimelines(ofKind: kind) }
    }
}

extension WidgetShare {
    init(bundle b: ForecastBundle, lat: Double, lon: Double, label: String) {
        let days = b.response.days
        self.init(
            lat: lat, lon: lon, label: label,
            days: days.prefix(3).map { Day(date: $0.date, index: $0.index) },
            bestStart: days.first?.bestWindow.start,
            bestEnd: days.first?.bestWindow.end,
            symbol: days.first.map { b.weather(for: $0.date).symbol },
            savedAt: b.savedAt)
    }

    /// Days from today on (after midnight an old share still shows tomorrow's score as today's).
    func current(now: Date = Date()) -> [Day] {
        let today = ForecastService.dayString(now)
        return days.filter { $0.date >= today }
    }

    /// When the widget has to redraw without new data: now and every Riga midnight the saved days cross.
    func timelineDates(now: Date = Date()) -> [Date] {
        let ahead = current(now: now).count
        return [now] + (ahead > 0 ? (1...ahead).map { ForecastService.midnight(now, offset: $0) } : [])
    }

    /// Recent enough to show without fetching again.
    func isFresh(now: Date = Date()) -> Bool {
        now.timeIntervalSince(savedAt) < 60 * 60 && days.first?.date == ForecastService.dayString(now)
    }
}
