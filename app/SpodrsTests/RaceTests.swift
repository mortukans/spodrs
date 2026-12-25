import XCTest
import CoreLocation
import UserNotifications
@testable import Spodrs

/// Late answers against changed state: another city, alerts switched off, midnight, a widget that is ahead.
@MainActor
final class RaceTests: XCTestCase {
    /// Notification centre in memory; each look at the pending alerts takes `delays.first` milliseconds.
    private final class FakeCenter: AlertCenter, @unchecked Sendable {
        private let lock = NSLock()
        private var requests: [String: UNNotificationRequest] = [:]
        private var delays: [UInt64]
        init(delays: [UInt64] = []) { self.delays = delays }
        var alerts: [UNNotificationRequest] { lock.withLock { Array(requests.values) } }
        func pendingIds() async -> [String] {
            let (ids, ms) = lock.withLock { (Array(requests.keys), delays.isEmpty ? 0 : delays.removeFirst()) }
            if ms > 0 { try? await Task.sleep(nanoseconds: ms * 1_000_000) }
            return ids
        }
        func remove(_ ids: [String]) { lock.withLock { ids.forEach { requests[$0] = nil } } }
        func schedule(_ r: UNNotificationRequest) async throws { lock.withLock { requests[r.identifier] = r } }
    }

    private var center = FakeCenter()
    private var share: WidgetShare?
    private let store = UserDefaults(suiteName: "spodrs.races")!
    private let rigaCity = City.all[0]
    private let liepaja = City.all.first { $0.name == "Liepāja" }!
    private var on: WashPreferences { var p = WashPreferences(); p.alerts = true; p.minimumScore = 50; return p }

    override func setUp() async throws { reset() }
    override func tearDown() async throws {
        reset()
        WidgetShare.stub = nil
        AlertScheduler.center = UNUserNotificationCenter.current()
    }
    private func reset() {
        ForecastCache.clear()
        store.removePersistentDomain(forName: "spodrs.races")
        UserDefaults.standard.removeObject(forKey: "spodrs.point")
        UserDefaults.standard.removeObject(forKey: "spodrs.alert.fireAt")
        share = nil
        WidgetShare.stub = (load: { self.share }, save: { self.share = $0 })
        center = FakeCenter(); AlertScheduler.center = center
    }

    private func at(_ d: Int, _ h: Int, _ min: Int = 0, _ s: Int = 0) -> Date {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = ForecastService.riga
        return cal.date(from: DateComponents(year: 2026, month: 1, day: d, hour: h, minute: min, second: s))!
    }
    private func cell(_ c: City) -> String { ForecastService.cell(lat: c.lat, lon: c.lon).id }
    private func bundle(_ c: City, _ name: String, _ now: Date) throws -> ForecastBundle {
        try ForecastService.bundle(hours: XCTUnwrap(Scenario.hours(name, now: now)), cellId: cell(c), lat: c.lat, lon: c.lon, now: now)
    }
    private func service(_ stub: @escaping (String, Date) async throws -> [WashIndex.Hour]) -> ForecastService {
        var s = ForecastService(); s.stub = stub; return s
    }
    private func model(_ prefs: WashPreferences? = nil, clock: @escaping () -> Date, locate: (() async -> (CLLocation, String)?)? = nil,
                       _ stub: @escaping (String, Date) async throws -> [WashIndex.Hour]) -> AppModel {
        let setup = WashSetup(store: store)
        setup.draft = prefs ?? on; try? setup.finish()
        let m = AppModel(setup: setup, service: service(stub), online: true, clock: clock, locate: locate)
        m.choose(rigaCity)
        return m
    }
    private func pause(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }

    // MARK: alert

    func testAnEarlierPlanCannotLandAfterALaterCancel() async throws {
        center = FakeCenter(delays: [200, 0]); AlertScheduler.center = center
        let now = at(14, 12), b = try bundle(rigaCity, "clear", now)
        let first = Task { await AlertScheduler.reschedule(prefs: self.on, bundle: b, city: "Rīga", now: now) }
        await pause(50)
        await AlertScheduler.reschedule(prefs: WashPreferences(), bundle: b, city: "Rīga", now: now)   // alerts off
        await first.value
        XCTAssertTrue(center.alerts.isEmpty)
    }

    func testNewCityDropsTheOldScoreAndAlertBeforeTheAnswer() async throws {
        let now = at(14, 12), slow = cell(liepaja)
        let m = model(clock: { now }) { c, t in
            if c == slow { try await Task.sleep(nanoseconds: 600_000_000) }
            return Scenario.hours("clear", now: t)!
        }
        await m.refresh()
        XCTAssertEqual(center.alerts.count, 1)
        XCTAssertEqual(share?.label, "Rīga")
        m.choose(liepaja)
        let r = Task { await m.refresh(force: true) }
        await pause(200)
        XCTAssertEqual(m.forecast, .loading)
        XCTAssertTrue(center.alerts.isEmpty)
        XCTAssertEqual(share?.label, "Liepāja")
        XCTAssertEqual(share?.days, [])
        await r.value
        XCTAssertEqual(center.alerts.count, 1)
        XCTAssertEqual(share?.days.count, 3)
    }

    // MARK: background refresh

    func testBackgroundAnswerForThePreviousCityIsDropped() async throws {
        let now = at(14, 16)
        let m = model(clock: { now }) { _, t in Scenario.hours("winter", now: t)! }
        let work = Task { await AppModel.backgroundRefresh(service: self.service { _, t in
            try await Task.sleep(nanoseconds: 300_000_000); return Scenario.hours("clear", now: t)!
        }, store: self.store, clock: { now }) }
        await pause(50)
        m.choose(liepaja)
        await m.refresh(force: true)
        await work.value
        XCTAssertEqual(share?.label, "Liepāja")
        XCTAssertEqual(share?.days.first?.index, 24)
        XCTAssertEqual(ForecastCache.load()?.response.cellId, cell(liepaja))
        // One alert, Liepāja's own (tomorrow 52), not the late one for Rīga (over 80).
        XCTAssertEqual(center.alerts.count, 1)
        let text = try XCTUnwrap(center.alerts.first?.content)
        XCTAssertTrue(text.body.contains("Liepāja"), text.body)
        XCTAssertTrue(text.title.contains("52"), text.title)
    }

    func testAlertsSwitchedOffDuringTheBackgroundRefreshStayOff() async throws {
        let now = at(14, 16)
        let m = model(clock: { now }) { _, t in Scenario.hours("clear", now: t)! }
        func run() -> Task<Void, Never> { Task { await AppModel.backgroundRefresh(service: self.service { _, t in
            try await Task.sleep(nanoseconds: 200_000_000); return Scenario.hours("clear", now: t)!
        }, store: self.store, clock: { now }) } }
        await run().value
        XCTAssertEqual(center.alerts.count, 1)      // the normal case
        XCTAssertEqual(share?.days.first?.index, 86)
        let work = run()
        await pause(50)
        m.setup.draft.alerts = false; try m.setup.finish()
        await work.value
        XCTAssertTrue(center.alerts.isEmpty)
    }

    // MARK: Today

    func testCityChangedAwayAndBackIgnoresTheFirstRequest() async throws {
        let now = at(14, 12), rigaCell = cell(rigaCity); var calls = 0
        let m = model(clock: { now }) { c, t in
            if c == rigaCell {
                calls += 1
                if calls == 1 { try await Task.sleep(nanoseconds: 400_000_000); throw ForecastError.network }
            }
            return Scenario.hours("clear", now: t)!
        }
        let first = Task { await m.refresh() }
        await pause(50)
        m.choose(liepaja); await m.refresh(force: true)
        m.choose(rigaCity); await m.refresh(force: true)
        await first.value
        guard case .loaded = m.forecast else { return XCTFail("\(m.forecast)") }
    }

    func testAnswerThatArrivesAfterMidnightIsScoredForTheNewDay() async throws {
        var now = at(14, 23, 59, 58)
        let m = model(clock: { now }) { _, t in
            let h = Scenario.hours("clear", now: t)!
            now = self.at(15, 0, 0, 5)
            return h
        }
        await m.refresh()
        XCTAssertEqual(m.days.first?.date, "2026-01-15")
        XCTAssertEqual(share?.days.first?.date, "2026-01-15")
    }

    // MARK: widget ahead of the app

    func testOfflineAppDoesNotReplaceANewerWidgetForecast() async throws {
        let now = at(14, 12, 10)
        let newer = WidgetShare(bundle: try bundle(rigaCity, "winter", at(14, 12)), lat: rigaCity.lat, lon: rigaCity.lon, label: "Rīga")
        // Nothing usable in the app, then yesterday's forecast in the app.
        for old in [nil, try bundle(rigaCity, "clear", at(13, 10))] {
            ForecastCache.clear(); if let old { ForecastCache.save(old) }
            share = newer
            let m = model(clock: { now }) { _, _ in throw ForecastError.network }
            await m.refresh()
            XCTAssertEqual(m.bundle == nil, old == nil)
            XCTAssertEqual(share, newer)
        }
    }

    func testTodayCatchesUpWithANewerWidgetForecast() async throws {
        let now = at(14, 15, 5)
        ForecastCache.save(try bundle(rigaCity, "clear", at(14, 14, 40)))
        share = WidgetShare(bundle: try bundle(rigaCity, "winter", at(14, 14, 50)), lat: rigaCity.lat, lon: rigaCity.lon, label: "Rīga")
        let m = model(clock: { now }) { _, t in Scenario.hours("winter", now: t)! }
        await m.refresh()
        XCTAssertEqual(m.days.first?.index, 24)
        XCTAssertEqual(share?.days.map(\.index), m.days.map(\.index))
    }

    // MARK: place and saving

    func testCityChosenWhileThePhoneIsLocatingStays() async throws {
        let now = at(14, 12)
        let m = model(clock: { now }, locate: {
            try? await Task.sleep(nanoseconds: 200_000_000)
            return (CLLocation(latitude: 56.95, longitude: 24.1), "Rīga, Centrs")
        }) { _, t in Scenario.hours("clear", now: t)! }
        let gps = Task { await m.useGPS() }
        await pause(50)
        m.choose(liepaja)
        let late = await gps.value
        XCTAssertNil(late)
        XCTAssertEqual(m.point?.label, "Liepāja")
        let ok = await m.useGPS()
        XCTAssertEqual(ok, true)
        XCTAssertEqual(m.point?.label, "Rīga, Centrs")
    }

    func testChangingTheCityDoesNotSaveUnsavedSwitches() {
        let m = model(WashPreferences(), clock: { self.at(14, 12) }) { _, t in Scenario.hours("clear", now: t)! }
        m.setup.draft.alerts = true; m.setup.draft.methods = [.tunnel]     // left without "Save"
        m.saveCity(liepaja)
        XCTAssertFalse(m.setup.current.alerts)
        XCTAssertTrue(m.setup.current.methods.isEmpty)
        XCTAssertEqual(m.setup.current.manualCity, "Liepāja")
        XCTAssertEqual(m.point?.label, "Liepāja")
    }
}
