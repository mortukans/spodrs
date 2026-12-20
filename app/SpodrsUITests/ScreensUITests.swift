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
}
