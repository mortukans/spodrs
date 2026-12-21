import XCTest
@testable import Spodrs

/// The 19 checks of handoff code/tests/run-fixtures.ts, run against the Swift port.
final class WashIndexTests: XCTestCase {
    struct Case: Decodable {
        let name: String
        let date: String
        let hours: [WashIndex.Hour]
        let expected: Expected
        struct Expected: Decodable { let index: Int?; let tier: String?; let reasonKeys: [String]?; let bestWindow: [String]? }
    }

    lazy var cases: [Case] = {
        let url = Bundle(for: Self.self).url(forResource: "index-fixtures", withExtension: "json")!
        return try! JSONDecoder().decode([Case].self, from: Data(contentsOf: url))
    }()

    func testFixtures() throws {
        XCTAssertEqual(cases.count, 10)
        for c in cases {
            let d = try XCTUnwrap(WashIndex.scoreDay(c.hours, date: c.date), c.name)
            if let i = c.expected.index { XCTAssertEqual(d.index, i, "\(c.name) index") }
            if let t = c.expected.tier { XCTAssertEqual(d.tier.rawValue, t, "\(c.name) tier") }
            if let r = c.expected.reasonKeys { XCTAssertEqual(d.reasonKeys, r, "\(c.name) reason") }
            if let w = c.expected.bestWindow { XCTAssertEqual([d.bestWindow.start, d.bestWindow.end], w, "\(c.name) window") }
        }
    }

    func testScreen05Reason() {
        let k = WashIndex.reasonKeys([.init(id: "dayRain", value: 15, detail: ""), .init(id: "salt", value: 15, detail: ""), .init(id: "rain24", value: 18, detail: "")], tier: .mid, rainingNow: true)
        XCTAssertEqual(k, ["reason.rainingNow", "reason.salt"])
    }

    func testScreen25Advice() throws {
        let c = try XCTUnwrap(cases.first { $0.name == "screen25" })
        let d = try XCTUnwrap(WashIndex.scoreDay(c.hours, date: c.date))
        let a = Advice(day: d, rainingNow: false)
        XCTAssertFalse(a.allows(Offer(type: .selfService, indoor: false)))
        XCTAssertTrue(a.allows(Offer(type: .tunnel, indoor: true)))
    }

    private func day(_ tier: Tier, _ temp: Double, salty: Bool = false) -> DayIndex {
        DayIndex(date: "2026-04-18", index: 50, tier: tier, bestWindow: .init(start: "12:00", end: "16:00"), penalties: [],
                 reasonKeys: [], saltyRoads: salty, tempAtBest: temp)
    }

    func testRecommendationRules() {
        XCTAssertTrue(Advice(day: day(.excellent, 14), rainingNow: false).allows(.init(type: .selfService, indoor: false)))
        XCTAssertFalse(Advice(day: day(.good, 1), rainingNow: false).allows(.init(type: .selfService, indoor: false)))
        XCTAssertFalse(Advice(day: day(.mid, 10), rainingNow: false).allows(.init(type: .touchless, indoor: false)))
        XCTAssertTrue(Advice(day: day(.mid, 10), rainingNow: false).allows(.init(type: .tunnel, indoor: true)))
        XCTAssertFalse(Advice(day: day(.excellent, 14), rainingNow: true).allows(.init(type: .selfService, indoor: false)))
        XCTAssertFalse(Advice(day: day(.poor, -6), rainingNow: false).recommendWash)
        XCTAssertTrue(Advice(day: day(.poor, -6, salty: true), rainingNow: false).addUnderbody)
    }

    func testCell() {
        XCTAssertEqual(ForecastService.cell(lat: 56.95, lon: 24.11).id, "569_160")
    }

    func testOpenMeteoParsing() throws {
        let w = #"{"hourly":{"time":["2026-04-18T09:00","2026-04-18T10:00"],"temperature_2m":[10.5,null],"precipitation_probability":[20,30],"precipitation":[0,0.2],"snowfall":[0,0],"weather_code":[1,61],"wind_gusts_10m":[5,12],"cloud_cover":[40,90]}}"#
        let p = #"{"hourly":{"time":["2026-04-18T09:00"],"alder_pollen":[1],"birch_pollen":[120],"grass_pollen":[null]}}"#
        let hours = try ForecastService.parse(weather: Data(w.utf8), pollen: Data(p.utf8))
        XCTAssertEqual(hours.count, 1)  // the hour with a null temperature is dropped
        XCTAssertEqual(hours[0].pollen, 120)
        XCTAssertEqual(hours[0].precipProb, 20)
    }

    func testBundledLocationsDecode() {
        let store = MainActor.assumeIsolated { PlaceStore(bundle: Bundle(for: AppDelegate.self)) }
        let n = MainActor.assumeIsolated { store.all.count }
        XCTAssertGreaterThan(n, 100)
    }

    func testOpeningHours() throws {
        let l = WashLocation(id: UUID(), name: "T", brandId: nil, brandName: nil, offers: [.init(type: .portal, indoor: true)],
                             address: "", city: "Rīga", latitude: 56.9, longitude: 24.1,
                             hours: .init(days: ["1": [.init(open: "07:00", close: "22:00")], "2": [], "3": [], "4": [], "5": [], "6": [], "7": []], alwaysOpen: false),
                             payments: [], services: [], maxHeightM: nil, photoPath: nil, phone: nil, website: nil,
                             source: .osm, verified: false, verifiedAt: nil, distanceM: nil)
        var cal = Calendar(identifier: .gregorian); cal.timeZone = ForecastService.riga
        let monNoon = cal.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 12))!   // Monday
        XCTAssertEqual(l.openState(at: monNoon), .openUntil("22:00"))
        let monLate = cal.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 23))!
        XCTAssertEqual(l.openState(at: monLate), .closed)
    }

    func testCitySearchIgnoresDiacritics() {
        XCTAssertTrue(City.all.contains { $0.matches("cesis") && $0.name == "Cēsis" })
        XCTAssertTrue(City.all.contains { $0.matches("LIEPAJA") })
    }

    func testCatalogHasEveryRuntimeKey() {
        let keys = ["reason.dry48", "reason.rain24", "reason.rain48", "reason.snow", "reason.salt", "reason.dayRain", "reason.frost",
                    "reason.wind", "reason.pollen", "reason.heat", "reason.rainingNow", "reason.join", "reason.saltTemp",
                    "factor.rain24", "factor.rain48", "factor.snow", "factor.salt", "factor.dayRain", "factor.frost", "factor.wind",
                    "factor.pollen", "factor.heat", "tier.excellent", "tier.good", "tier.mid", "tier.poor", "push.title", "push.body",
                    "place.sourceOsm", "settings.attribution", "privacy.body"] + WashType.allCases.map(\.titleKey)
        let bundle = Bundle(for: AppDelegate.self)
        for k in keys {
            XCTAssertNotEqual(bundle.localizedString(forKey: k, value: "§missing§", table: nil), "§missing§", k)
        }
    }

    func testWidgetShareRollsOverAtMidnight() {
        let today = ForecastService.dayString(Date())
        let s = WidgetShare(lat: 56.95, lon: 24.1, label: "Rīga",
                            days: [.init(date: ForecastService.dayString(Date(), offset: -1), index: 50),
                                   .init(date: today, index: 78)],
                            bestStart: "12:00", bestEnd: "16:00", symbol: "sun.max", savedAt: Date())
        XCTAssertEqual(s.current().first?.index, 78)
        XCTAssertFalse(s.isFresh())   // first day is yesterday, so the widget fetches again
        let data = try? JSONEncoder().encode(s)
        XCTAssertEqual(data.flatMap { try? JSONDecoder().decode(WidgetShare.self, from: $0) }, s)
    }

    func testWidgetCatalogKeys() {
        for k in ["widget.desc", "widget.empty", "widget.best", "day.today", "day.tomorrow", "day.after"] {
            XCTAssertNotEqual(L(k), k, k)
        }
    }
}
