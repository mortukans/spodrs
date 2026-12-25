import XCTest
import SwiftUI
@testable import Spodrs

/// Winter weather, the change of day, no network, and "Today, widget and alert show one score".
@MainActor
final class FreshnessTests: XCTestCase {
    private struct Winter: Decodable {
        let start: String
        let hours: [[Double]]
        let expected: [Day]
        struct Day: Decodable { let date: String, index: Int, tier: String, reasonKeys: [String], start: String, end: String, temp: Double, salty: Bool }
    }

    private lazy var winter: (hours: [WashIndex.Hour], expected: [Winter.Day]) = {
        let url = Bundle(for: Self.self).url(forResource: "winter-2026", withExtension: "json")!
        let w = try! JSONDecoder().decode(Winter.self, from: Data(contentsOf: url))
        let first = riga(2026, 1, 1, 12)
        return (w.hours.enumerated().map { i, r in
            .init(time: "\(ForecastService.dayString(first, offset: i / 24))T\(String(format: "%02d", i % 24)):00", temp: r[0], precipProb: r[1],
                  precipMm: r[2], snowfallCm: r[3], weatherCode: Int(r[4]), gust: r[5], cloud: r[6], pollen: 0)
        }, w.expected)
    }()

    private func riga(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = ForecastService.riga
        return cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    /// What Open-Meteo would have answered on that day: three past days and five days from today.
    private func answer(_ now: Date) -> [WashIndex.Hour] {
        let a = ForecastService.dayString(now, offset: -3), z = ForecastService.dayString(now, offset: 4)
        return winter.hours.filter { $0.time.prefix(10) >= a[...] && $0.time.prefix(10) <= z[...] }
    }

    private func bundle(_ now: Date) throws -> ForecastBundle {
        try ForecastService.bundle(hours: answer(now), cellId: riga.id, lat: 56.95, lon: 24.075, now: now)
    }

    private let riga = ForecastService.cell(lat: City.all[0].lat, lon: City.all[0].lon)
    private var alerts: WashPreferences { var p = WashPreferences(); p.alerts = true; p.minimumScore = 60; return p }

    private func model(_ city: String = "Rīga", online: Bool = true, prefs: WashPreferences = WashPreferences(), clock: @escaping () -> Date,
                       _ stub: @escaping (String, Date) async throws -> [WashIndex.Hour]) -> AppModel {
        let store = UserDefaults(suiteName: "spodrs.freshness")!
        store.removePersistentDomain(forName: "spodrs.freshness")
        let setup = WashSetup(store: store)
        setup.draft = prefs; try? setup.finish()
        let c = City.all.first { $0.name == city }!
        UserDefaults.standard.set(try? JSONEncoder().encode(UserPoint(lat: c.lat, lon: c.lon, label: c.name, isGPS: false)), forKey: "spodrs.point")
        var s = ForecastService(); s.stub = stub
        return AppModel(setup: setup, service: s, online: online, clock: clock)
    }

    override func setUp() async throws { ForecastCache.clear() }
    override func tearDown() async throws {
        ForecastCache.clear()
        UserDefaults.standard.removeObject(forKey: "spodrs.point")
    }

    // MARK: engine

    func testTwoRealWinterMonthsMatchTheReferenceEngine() throws {
        XCTAssertEqual(winter.hours.count, 1416)
        XCTAssertEqual(winter.expected.count, 54)
        for e in winter.expected {
            let d = try XCTUnwrap(WashIndex.scoreDay(winter.hours, date: e.date), e.date)
            XCTAssertEqual(d.index, e.index, e.date)
            XCTAssertEqual(d.tier.rawValue, e.tier, e.date)
            XCTAssertEqual(d.reasonKeys, e.reasonKeys, e.date)
            XCTAssertEqual([d.bestWindow.start, d.bestWindow.end], [e.start, e.end], e.date)
            XCTAssertEqual(d.tempAtBest, e.temp, e.date)
            XCTAssertEqual(d.saltyRoads, e.salty, e.date)
        }
    }

    func testScenariosHaveTheDesignScores() throws {
        for (name, score) in [("clear", 86), ("rain", 52), ("winter", 24), ("cold", 68)] {
            let now = riga(2026, 1, 14, 12)
            let hours = try XCTUnwrap(Scenario.hours(name, now: now))
            let b = try ForecastService.bundle(hours: hours, cellId: "x", lat: 0, lon: 0, now: now)
            XCTAssertEqual(b.response.days.count, 3, name)
            XCTAssertEqual(b.response.days.first?.index, score, name)
        }
    }

    // MARK: one score everywhere

    func testTodayWidgetAndAlertShowTheSameScoreAllWinter() throws {
        var alertsSeen = 0
        for d in 0..<50 {
            let now = Calendar.current.date(byAdding: .day, value: d, to: riga(2026, 1, 4, 16))!
            let b = try bundle(now)
            let share = WidgetShare(bundle: b, lat: 0, lon: 0, label: "Rīga")
            XCTAssertEqual(share.current(now: now).map(\.index), b.response.days.map(\.index))
            let plan = AlertScheduler.plan(prefs: alerts, bundle: b, now: now, lastFire: nil)
            XCTAssertEqual(plan?.score, b.response.days[1].index >= 60 ? b.response.days[1].index : nil)
            if let plan {
                alertsSeen += 1
                XCTAssertEqual(ForecastService.hourString(plan.fire), ForecastService.dayString(now) + "T19:00")
                XCTAssertEqual(plan.washDate, b.response.days[1].date)
            }
            // The next morning, still without a new forecast.
            let next = ForecastService.midnight(now, offset: 1).addingTimeInterval(60)
            let rolled = try XCTUnwrap(b.current(now: next))
            XCTAssertEqual(rolled.response.days.first?.date, ForecastService.dayString(next))
            XCTAssertEqual(rolled.response.days.map(\.index), share.current(now: next).map(\.index), rolled.response.days[0].date)
            if let plan { XCTAssertEqual(rolled.response.days[0].index, plan.score) }
        }
        XCTAssertGreaterThan(alertsSeen, 10)
    }

    // MARK: change of day, old data

    func testOldForecastIsShownOnlyWhileItCanStillBeScored() throws {
        let now = riga(2026, 1, 15, 14), b = try bundle(now)
        func days(_ n: Int) -> [Int]? { b.current(now: ForecastService.midnight(now, offset: n).addingTimeInterval(8 * 3600))?.response.days.map(\.index) }
        let all = winter.expected.filter { $0.date >= "2026-01-15" }.map(\.index)
        XCTAssertEqual(days(0), Array(all[0..<3]))
        XCTAssertEqual(days(1), Array(all[1..<3]))
        XCTAssertEqual(days(2), [all[2]])
        XCTAssertNil(days(3))
        XCTAssertEqual(b.current(now: now.addingTimeInterval(86400))?.savedAt, now)
    }

    func testMidnightWithoutNetwork() async throws {
        var now = riga(2026, 1, 15, 23, 50), offline = false
        let m = model(clock: { now }) { _, t in if offline { throw ForecastError.network }; return self.answer(t) }
        await m.refresh()
        let before = m.days
        XCTAssertEqual(before.count, 3)
        now = riga(2026, 1, 16, 0, 10); offline = true
        await m.refresh()
        guard case .offline(let b) = m.forecast else { return XCTFail("\(m.forecast)") }
        XCTAssertEqual(b.response.days.first?.date, "2026-01-16")
        XCTAssertEqual(m.days.map(\.index), before.dropFirst().map(\.index))
        XCTAssertEqual(b.savedAt, riga(2026, 1, 15, 23, 50))
        // A cold start that night shows the same day, not yesterday's score as today's.
        let again = model(clock: { now }) { _, _ in throw ForecastError.network }
        XCTAssertEqual(again.days.map(\.index), m.days.map(\.index))
    }

    func testWidgetTimelineCrossesMidnightInRiga() throws {
        let now = riga(2026, 1, 15, 14)
        let share = WidgetShare(bundle: try bundle(now), lat: 0, lon: 0, label: "Rīga")
        let dates = share.timelineDates(now: now)
        XCTAssertEqual(dates, [now, riga(2026, 1, 16, 0), riga(2026, 1, 17, 0), riga(2026, 1, 18, 0)])
        XCTAssertEqual(dates.map { share.current(now: $0).first?.index }, share.days.map(\.index) + [nil])
    }

    // MARK: network and place

    func testNewCityWithoutNetworkNeverShowsTheOldCitysForecast() async throws {
        let now = riga(2026, 1, 15, 14)
        ForecastCache.save(try bundle(now))
        let m = model("Liepāja", clock: { now }) { _, _ in throw ForecastError.network }
        XCTAssertNil(m.bundle)
        await m.refresh()
        XCTAssertEqual(m.forecast, .failed)
        m.choose(City.all[0])
        await m.refresh(force: true)
        guard case .offline = m.forecast else { return XCTFail("\(m.forecast)") }   // Rīga's own saved forecast
    }

    func testLateAnswerForThePreviousCityIsDropped() async throws {
        let now = riga(2026, 1, 15, 14), rigaCell = riga.id
        let m = model(clock: { now }) { cell, t in
            if cell == rigaCell { try await Task.sleep(nanoseconds: 500_000_000) }
            return self.answer(t)
        }
        let slow = Task { await m.refresh() }
        try await Task.sleep(nanoseconds: 50_000_000)
        m.choose(City.all.first { $0.name == "Liepāja" }!)
        await m.refresh(force: true)
        await slow.value
        XCTAssertEqual(m.bundle?.response.cellId, ForecastService.cell(lat: 56.5047, lon: 21.0108).id)
    }

    func testLeavingAScreenDoesNotCancelTheForecast() async throws {
        let now = riga(2026, 1, 15, 14)
        let m = model(clock: { now }) { _, t in try await Task.sleep(nanoseconds: 200_000_000); return self.answer(t) }
        let screen = Task { await m.refresh() }
        try await Task.sleep(nanoseconds: 50_000_000)
        screen.cancel()
        await screen.value
        guard case .loaded = m.forecast else { return XCTFail("\(m.forecast)") }
    }

    func testBackgroundRefreshIsPickedUp() async throws {
        var now = riga(2026, 1, 15, 14)
        let m = model(clock: { now }) { _, t in self.answer(t) }
        await m.refresh()
        now = riga(2026, 1, 15, 16)
        ForecastCache.save(try bundle(now))   // what the background task writes
        now = riga(2026, 1, 15, 16, 10)
        await m.refresh()
        XCTAssertEqual(m.bundle?.savedAt, riga(2026, 1, 15, 16))
    }

    // MARK: alert

    func testAlertRules() throws {
        let now = riga(2026, 1, 16, 12), b = try bundle(now)      // tomorrow, the 17th: 90
        func plan(_ p: WashPreferences, at t: Date, last: Date? = nil) -> AlertScheduler.Plan? { AlertScheduler.plan(prefs: p, bundle: b, now: t, lastFire: last) }
        XCTAssertEqual(plan(alerts, at: now)?.score, 90)
        // Scheduled in the morning, dropped at noon, good again in the afternoon: still sent.
        XCTAssertNotNil(plan(alerts, at: now, last: riga(2026, 1, 16, 19)))
        // Shown at 19:00, then the time is moved to 20:00: not a second one the same day.
        var later = alerts; later.reminderHour = 20
        XCTAssertNil(plan(later, at: riga(2026, 1, 16, 19, 30), last: riga(2026, 1, 16, 19)))
        XCTAssertNotNil(plan(alerts, at: now, last: riga(2026, 1, 15, 19)))
        XCTAssertNil(plan(alerts, at: riga(2026, 1, 16, 19, 1)))
        var exact = alerts; exact.minimumScore = 90; XCTAssertNotNil(plan(exact, at: now))
        exact.minimumScore = 91; XCTAssertNil(plan(exact, at: now))
        var off = alerts; off.alerts = false; XCTAssertNil(plan(off, at: now))
    }

    func testAlertTappedTheNextMorningOpensToday() {
        var now = riga(2026, 1, 16, 20)
        let m = model(clock: { now }) { _, t in self.answer(t) }
        m.handleNotification(route: "tomorrow", date: "2026-01-17")
        XCTAssertEqual([m.mapDay, m.tab == .map ? 1 : 0, m.mapFromAlert ? 1 : 0], [1, 1, 1])
        now = riga(2026, 1, 17, 8)
        m.handleNotification(route: "tomorrow", date: "2026-01-17")
        XCTAssertEqual([m.mapDay, m.tab == .map ? 1 : 0, m.mapFromAlert ? 1 : 0], [0, 1, 0])
        now = riga(2026, 1, 18, 8)
        m.handleNotification(route: "tomorrow", date: "2026-01-17")
        XCTAssertTrue(m.tab == .today)
    }

    // MARK: words

    func testReasonNamesTheRightDayAndWeather() throws {
        func keys(_ name: String) throws -> [String] {
            let now = riga(2026, 1, 14, 12)
            let b = try ForecastService.bundle(hours: XCTUnwrap(Scenario.hours(name, now: now)), cellId: "x", lat: 0, lon: 0, now: now)
            let d = b.response.days[0]
            return d.reasonKeys.map { TodayCopy.wording($0, day: d, bundle: b, offset: 0, now: now) }
        }
        XCTAssertEqual(try keys("rain"), ["reason.rainingNow", "reason.salt"])
        XCTAssertEqual(try keys("snowing"), ["reason.snowingNow", "reason.salt"])
        XCTAssertEqual(try keys("winter"), ["reason.snow", "reason.salt"])
        // A whole winter: never "rain" while everything that falls is snow, never "tomorrow" on tomorrow's own page.
        for d in 0..<50 {
            let now = Calendar.current.date(byAdding: .day, value: d, to: riga(2026, 1, 4, 12))!
            let b = try bundle(now)
            for (i, day) in b.response.days.enumerated() {
                for k in day.reasonKeys {
                    let w = TodayCopy.wording(k, day: day, bundle: b, offset: i, now: now)
                    XCTAssertNotEqual(L(w), w)
                    if i > 0 { XCTAssertFalse(["reason.rain24", "reason.snow", "reason.dayRain", "reason.rain48"].contains(w), "\(day.date) \(w)") }
                }
            }
        }
        XCTAssertEqual(Format.saved(riga(2026, 1, 15, 14, 20), now: riga(2026, 1, 16, 9)).prefix(6), "15.01.")
        XCTAssertFalse(Format.saved(riga(2026, 1, 15, 14, 20), now: riga(2026, 1, 15, 15)).contains("15.01"))
    }

    // MARK: places

    func testClearFiltersAlwaysShowsSomething() async throws {
        let now = riga(2026, 1, 14, 12)
        for c in City.all {
            var p = WashPreferences(); p.radiusKm = 5; p.underbody = true
            let m = model(c.name, prefs: p, clock: { now }) { _, t in Scenario.hours("winter", now: t)! }
            await m.refresh()
            m.clearFilters()
            XCTAssertFalse(m.results().isEmpty, c.name)
        }
    }

    func testPlaceDataIsUsable() {
        let xs = PlaceStore().all
        XCTAssertEqual(xs.count, 403)
        XCTAssertEqual(Set(xs.map(\.id)).count, xs.count)
        for l in xs {
            XCTAssertTrue((55.6...58.1).contains(l.latitude) && (20.9...28.3).contains(l.longitude), l.name)
            XCTAssertFalse(l.offers.isEmpty || l.name.isEmpty || l.address.isEmpty, l.name)
            for d in 1...7 { for i in l.hours.intervals(isoWeekday: d) {
                XCTAssertTrue(WashLocation.minutes(i.open) < WashLocation.minutes(i.close), "\(l.name) \(i)")
            } }
        }
    }

    func testFilteringAllPlacesIsQuick() async throws {
        let now = riga(2026, 1, 14, 12)
        let m = model(clock: { now }) { _, t in Scenario.hours("clear", now: t)! }
        await m.refresh()
        let f = MapFilterState(suitableOnly: false, openNow: true, query: "iela")
        let t = Date()
        for _ in 0..<50 { _ = m.results(filters: f) }
        let ms = Date().timeIntervalSince(t) * 1000 / 50
        print("PERF one filter pass over all places: \(ms) ms")
        XCTAssertLessThan(ms, 100)
    }

    // MARK: widgets (24), drawn as pictures

    func testWidgetPictures() throws {
        let now = Date()
        func share(_ xs: [Int], _ label: String) -> WidgetShare {
            .init(lat: 0, lon: 0, label: label, days: xs.enumerated().map { .init(date: ForecastService.dayString(now, offset: $0), index: $1) },
                  bestStart: "12:00", bestEnd: "16:00", symbol: "cloud.snow", savedAt: now)
        }
        let cards: [(String, WidgetShare?)] = [("86", share([86, 78, 41], "Rīga")), ("100", share([100, 24, 1], "Jēkabpils, Krustpils")), ("empty", nil)]
        for (name, s) in cards {
            for dark in [false, true] {
                for (size, w, h) in [("small", 148.0, 148.0), ("medium", 321.0, 148.0)] {
                    let v = IndexContent(share: s, now: now, medium: size == "medium").padding(16).frame(width: w, height: h)
                        .background(Theme.soft).clipShape(RoundedRectangle(cornerRadius: 22)).environment(\.colorScheme, dark ? .dark : .light)
                    let r = ImageRenderer(content: v); r.scale = 3
                    let a = XCTAttachment(image: try XCTUnwrap(r.uiImage)); a.name = "24-widget-\(size)-\(name)\(dark ? "-dark" : "")"; a.lifetime = .keepAlways
                    add(a)
                }
            }
        }
    }
}
