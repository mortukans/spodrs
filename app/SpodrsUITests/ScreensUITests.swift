import XCTest

/// Walks the main flows and keeps a screenshot of each screen (named by the design's screen id).
/// Needs network for the live Open-Meteo forecast; screens are checked for existence, not pixels.
final class ScreensUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name; a.lifetime = .keepAlways
        add(a)
    }

    func testOnboarding() {
        let app = XCUIApplication()
        app.launchArguments = ["-spUITest", "-AppleLanguages", "(lv)", "-AppleLocale", "lv_LV"]
        app.launch()
        shot(app, "01-Welcome")
        app.buttons["Sākt"].tap()
        sleep(1); shot(app, "26-Wash types")
        app.buttons["Bezkontakta"].tap()
        app.buttons["Turpināt"].tap()
        sleep(1); shot(app, "27-Distance")
        app.buttons["Turpināt"].tap()
        sleep(1); shot(app, "02-Location")
        app.buttons["Izvēlēties pilsētu"].tap()
        sleep(1); shot(app, "20-City")
        app.buttons["Rīga"].firstMatch.tap()
        sleep(1); shot(app, "03-Alerts")
        app.buttons["Ne tagad"].tap()
        sleep(3); shot(app, "28-Review")
        app.buttons["Skatīt šodienas prognozi"].tap()
        XCTAssertTrue(app.staticTexts["Trīs dienu prognoze"].waitForExistence(timeout: 20))
        shot(app, "04-Today")
    }

    func testMainTabs() {
        let app = XCUIApplication()
        app.launchArguments = ["-spUITest", "-spOnboarded", "-AppleLanguages", "(lv)", "-AppleLocale", "lv_LV"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Trīs dienu prognoze"].waitForExistence(timeout: 25))
        shot(app, "04-Today")
        app.swipeUp(); sleep(1); shot(app, "04-Today-scrolled")
        app.swipeDown()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Mazgāšanas indekss'")).firstMatch.tap()
        sleep(1); shot(app, "07-Day detail")
        app.buttons["Atpakaļ"].firstMatch.tap()
        sleep(1)
        app.tabBars.buttons["Karte"].tap()
        sleep(4); shot(app, "08-Map")
        app.buttons["Saraksts"].tap()
        sleep(1); shot(app, "10-List")
        app.buttons["Filtri"].tap()
        sleep(1); shot(app, "11-Filters")
        app.buttons["Atpakaļ"].firstMatch.tap()
        sleep(1)
        let firstRow = app.scrollViews.buttons.element(boundBy: 0)
        if firstRow.waitForExistence(timeout: 5) { firstRow.tap(); sleep(2); shot(app, "12-Place") }
        app.tabBars.buttons["Izlase"].tap()
        sleep(1); shot(app, "16-Empty saved")
        app.tabBars.buttons["Šodien"].tap()
        sleep(1)
        app.buttons["Iestatījumi"].firstMatch.tap()
        sleep(1); shot(app, "17-Settings")
    }

    // MARK: fixed weather (no network needed)

    private func start(_ scenario: String, _ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-spUITest", "-spOnboarded", "-spScenario", scenario, "-AppleLanguages", "(lv)", "-AppleLocale", "lv_LV"] + extra
        app.launch()
        return app
    }

    private func score(_ app: XCUIApplication, _ n: Int, _ words: String) {
        let hero = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Mazgāšanas indekss \(n) no 100")).firstMatch
        XCTAssertTrue(hero.waitForExistence(timeout: 20), "\(n)")
        XCTAssertTrue(hero.label.contains(words), hero.label)
        sleep(1)
    }

    func testWeatherScenes() {
        for (name, n, words, id) in [("clear", 86, "Divas dienas bez lietus", "04"), ("rain", 52, "Šobrīd līst · uz ceļiem sāls", "05"),
                                     ("winter", 24, "Rīt slapjdraņķis · uz ceļiem sāls", "06"), ("cold", 68, "Uz ceļiem sāls · +1", "25")] {
            let app = start(name); score(app, n, words); shot(app, "\(id)-\(name)")
            // The main action is above the tab bar without scrolling.
            let cta = app.buttons.matching(NSPredicate(format: "label IN %@", ["Atrast mazgātavu", "Mazgātavas iekštelpās", "Atrast apakšas mazgāšanu"])).firstMatch
            print("CTA \(name) bottom \(cta.frame.maxY) tab bar top \(app.tabBars.firstMatch.frame.minY)")
        }
        let app = start("snowing")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Šobrīd snieg'")).firstMatch.waitForExistence(timeout: 20))
        sleep(1); shot(app, "06-snowing")
    }

    func testOfflineAndError() {
        var app = start("cold", ["-spOffline"]); score(app, 68, "sāls")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Bezsaistē · saglabāts'")).firstMatch.exists)
        shot(app, "21-Offline")
        XCTAssertFalse(app.buttons["Karte nav pieejama"].isEnabled)
        app.tabBars.buttons["Karte"].tap(); sleep(1); shot(app, "21-Offline-map")
        app = start("fail")
        XCTAssertTrue(app.buttons["Mēģināt vēlreiz"].waitForExistence(timeout: 20)); shot(app, "34-Forecast error")
        app.buttons["Mēģināt vēlreiz"].tap()
        XCTAssertTrue(app.buttons["Mēģināt vēlreiz"].waitForExistence(timeout: 20))
    }

    func testProfileFitsAndMapStates() {
        let app = start("cold"); score(app, 68, "sāls")
        app.tabBars.buttons["Karte"].tap(); sleep(3); shot(app, "08-Map-cold")
        app.buttons["Der šodien"].firstMatch.tap(); sleep(2); shot(app, "08b-All types")
        let grey = app.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH ' · Neder'"))
        XCTAssertGreaterThan(grey.count, 0, "unsuitable places are marked on the map")
        app.buttons["Saraksts"].tap(); sleep(1)
        app.scrollViews.buttons.matching(NSPredicate(format: "label CONTAINS 'km'")).firstMatch.tap(); sleep(2); shot(app, "12-Place")
        let screen = app.windows.firstMatch.frame
        for id in ["Maršruts", "Kopīgot", "Atpakaļ", "Izlase"] {
            let f = app.buttons[id].firstMatch.frame
            XCTAssertTrue(f.minX >= 0 && f.maxX <= screen.width, "\(id) \(f) in \(screen)")
        }
        app.swipeUp(); sleep(1); shot(app, "12b-Full")
        app.swipeDown()
        app.buttons["Izlase"].firstMatch.tap(); sleep(1)
        app.buttons["Atpakaļ"].firstMatch.tap(); sleep(1)
        app.tabBars.buttons["Izlase"].tap(); sleep(1); shot(app, "15-Saved")
    }

    func testNoMatchesCanBeCleared() {
        let app = start("winter", ["-spCity", "Daugavpils"]); score(app, 24, "sāls")
        app.tabBars.buttons["Karte"].tap(); sleep(1)
        app.buttons["Diennakts"].firstMatch.tap(); sleep(2); shot(app, "23-No matches")
        if app.buttons["Notīrīt filtrus"].exists { app.buttons["Notīrīt filtrus"].tap(); sleep(1) }
        XCTAssertFalse(app.buttons["Notīrīt filtrus"].exists)
        shot(app, "23-after clearing")
    }

    func testOtherScreens() {
        let app = start("clear"); score(app, 86, "lietus")
        app.buttons["Kā darbojas indekss?"].firstMatch.tap(); sleep(1); shot(app, "31-Index guide")
        app.buttons["Sapratu"].tap(); sleep(1)
        app.buttons["Iestatījumi"].firstMatch.tap(); sleep(1); shot(app, "17-Settings")
        for (row, id) in [("Manas izvēles", "29-Preferences"), ("Paziņojumi", "03-Alerts settings"), ("Privātums", "35-Privacy"), ("Atiestatīt izvēles", "30-Reset")] {
            let b = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch
            if !b.isHittable { app.swipeUp() }
            b.tap(); sleep(1); shot(app, id)
            app.buttons["Atpakaļ"].firstMatch.tap(); sleep(1)
        }
    }
}
