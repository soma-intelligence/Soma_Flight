import XCTest

@MainActor
final class QualityLabUITests: XCTestCase {
    private let app = XCUIApplication()

    private func launch(_ scenario: String, extra: [String] = []) {
        continueAfterFailure = false
        app.launchArguments = ["-useFakes", "YES", "-qualityLab", scenario,
                               "-detent", "expanded", "-AppleLanguages", "(en)"] + extra
        app.launch()
    }

    private func button(_ prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    private func tap(_ control: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(control.waitForExistence(timeout: 15), file: file, line: line)
        XCTAssertTrue(control.wait(for: \.isHittable, toEqual: true, timeout: 10), file: file, line: line)
        control.tap()
    }

    private func scenario(_ title: String) {
        tap(app.buttons["qualityLab.menu"].firstMatch)
        tap(app.buttons[title].firstMatch)
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testOfflineWithoutCacheAndAutomaticRecovery() {
        launch("coldOffline")
        XCTAssertTrue(button("No connection").waitForExistence(timeout: 30))
        XCTAssertFalse(app.staticTexts["No flights yet"].exists)
        XCTAssertFalse(button("AF 84,").exists)
        capture("No cache")
        tap(app.buttons["Try again"].firstMatch)
        XCTAssertTrue(app.staticTexts["Still offline"].waitForExistence(timeout: 5))
        scenario("Online")
        XCTAssertTrue(button("AF 84,").waitForExistence(timeout: 15))
        XCTAssertFalse(button("No connection").exists)
    }

    func testCacheAndRecoveryAcrossTabs() {
        launch("offline")
        XCTAssertTrue(button("Offline").waitForExistence(timeout: 30))
        let flight = button("AF 84,")
        XCTAssertTrue(flight.label.contains("est."))
        capture("Offline list")
        tap(flight)
        XCTAssertTrue(app.descendants(matching: .any)["flight.offline"].firstMatch.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["flight.route.arrival"].exists)
        capture("Offline detail")
        tap(app.buttons["Close"].firstMatch)
        tap(app.buttons["Passport"].firstMatch)
        XCTAssertTrue(app.buttons["Soma Flight Passport, all flight stats"].waitForExistence(timeout: 15))
        tap(app.buttons["My Flights"].firstMatch)
        XCTAssertTrue(button("Offline").wait(for: \.isHittable, toEqual: true, timeout: 10))
        scenario("Online")
        XCTAssertTrue(button("Offline").waitForNonExistence(timeout: 15))
        XCTAssertTrue(flight.exists)
        XCTAssertFalse(flight.label.contains("est."))
        tap(app.buttons["Passport"].firstMatch)
        XCTAssertFalse(button("No connection").exists)
    }

    func testServerErrorAndRateLimitPreserveFlightList() {
        launch("normal")
        let flight = button("AF 84,")
        XCTAssertTrue(flight.waitForExistence(timeout: 30))
        for mode in ["Server unavailable", "Rate limit"] {
            scenario(mode)
            XCTAssertTrue(app.buttons["Retry"].firstMatch.waitForExistence(timeout: 10))
            XCTAssertTrue(flight.exists)
            XCTAssertFalse(button("Offline").exists)
            capture(mode)
            scenario("Online")
            XCTAssertTrue(app.buttons["Retry"].firstMatch.waitForNonExistence(timeout: 10))
        }
    }

    func testGateChangeAndCancellationReachHome() {
        launch("normal")
        XCTAssertTrue(button("UA 1527,").waitForExistence(timeout: 30))
        scenario("Change gate to G42")
        let changed = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'UA 1527,' AND label CONTAINS 'G42'"))
        XCTAssertTrue(changed.firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(changed.firstMatch.label.contains("F11"))
        XCTAssertLessThan(changed.firstMatch.frame.minY, button("AF 84,").frame.minY)
        capture("Gate change")
        scenario("Cancel flight")
        let canceled = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'UA 1527,' AND label CONTAINS[c] 'canceled'"))
        XCTAssertTrue(canceled.firstMatch.waitForExistence(timeout: 10))
        XCTAssertLessThan(canceled.firstMatch.frame.minY, button("AF 84,").frame.minY)
        XCTAssertFalse(canceled.firstMatch.label.contains("G42"))
        capture("Canceled flight")
        tap(canceled.firstMatch)
        XCTAssertTrue(app.buttons["Rebook Online"].firstMatch.waitForExistence(timeout: 15))
    }

    func testSlowRefreshKeepsNavigationResponsive() {
        launch("normal")
        let flight = button("AF 84,")
        XCTAssertTrue(flight.waitForExistence(timeout: 30))
        scenario("Slow response · 15s")
        let refreshing = app.descendants(matching: .any)["Refreshing flights"].firstMatch
        XCTAssertTrue(refreshing.waitForExistence(timeout: 5))
        XCTAssertTrue(flight.isHittable)
        capture("Slow refresh")
        tap(app.buttons["Passport"].firstMatch)
        XCTAssertTrue(app.buttons["Soma Flight Passport, all flight stats"].waitForExistence(timeout: 8))
        tap(app.buttons["My Flights"].firstMatch)
        XCTAssertTrue(refreshing.waitForNonExistence(timeout: 20))
        XCTAssertTrue(flight.isHittable)
    }

    func testStaleDetailShowsAgeAndEstimate() {
        launch("stale")
        tap(button("AF 84,"))
        let age = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'Last update 4'")).firstMatch
        XCTAssertTrue(age.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Estimated, no live update"].firstMatch.waitForExistence(timeout: 10))
        capture("Stale data")
    }

    func testConnectionDropsAndReturnsDuringSession() {
        launch("normal")
        let flight = button("AF 84,")
        XCTAssertTrue(flight.waitForExistence(timeout: 30))
        scenario("Offline")
        XCTAssertTrue(button("Offline").waitForExistence(timeout: 10))
        XCTAssertTrue(flight.label.contains("est."))
        tap(button("Offline"))
        XCTAssertTrue(app.staticTexts["Still offline"].waitForExistence(timeout: 5))
        XCTAssertTrue(flight.exists)
        scenario("Online")
        XCTAssertTrue(button("Offline").waitForNonExistence(timeout: 15))
        XCTAssertFalse(flight.label.contains("est."))
    }

    func testColdSlowStartShowsLoadingThenFlights() {
        launch("coldSlow")
        let loading = app.staticTexts["Loading your flights"].firstMatch
        XCTAssertTrue(loading.waitForExistence(timeout: 12))
        XCTAssertFalse(app.staticTexts["No flights yet"].exists)
        let waiting = app.staticTexts["Still waiting for flight data…"].firstMatch
        XCTAssertTrue(waiting.waitForExistence(timeout: 8))
        capture("Cold start waiting for data")
        XCTAssertTrue(button("AF 84,").waitForExistence(timeout: 25))
        XCTAssertFalse(loading.exists)
        XCTAssertFalse(waiting.exists)
    }

    func testRapidTabChangesAndInterruptedBackGesture() {
        launch("normal")
        let flight = button("AF 84,")
        XCTAssertTrue(flight.waitForExistence(timeout: 30))
        let tabs = ["Friends", "Passport", "My Flights"].map { app.buttons[$0].firstMatch }
        for _ in 0..<3 {
            for tab in tabs { tab.tap() }
        }
        XCTAssertTrue(tabs[2].isSelected)
        tap(flight)
        let arrival = app.buttons["flight.route.arrival"].firstMatch
        XCTAssertTrue(arrival.wait(for: \.isHittable, toEqual: true, timeout: 15))
        // A short pull on the leading edge must settle back onto the same flight.
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.52))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 24, dy: 0)),
                    withVelocity: .slow, thenHoldForDuration: 0.25)
        XCTAssertTrue(arrival.isHittable)
        tap(app.buttons["Close"].firstMatch)
        XCTAssertTrue(arrival.waitForNonExistence(timeout: 10))
        XCTAssertTrue(flight.wait(for: \.isHittable, toEqual: true, timeout: 10))
        capture("After interrupted navigation")
    }

    /// A cold launch, splash included, until the first frame and until the app answers a touch. Budget: 400 ms to
    /// the first frame. Real iPhone only: the simulator's own library loader takes over two seconds and hides the app.
    func testColdLaunchTime() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("Needs a real iPhone")
        #endif
        app.launchArguments = ["-useFakes", "YES", "-AppleLanguages", "(en)"]
        let options = XCTMeasureOptions()
        options.iterationCount = 10
        measure(metrics: [XCTApplicationLaunchMetric(), XCTApplicationLaunchMetric(waitUntilResponsive: true)], options: options) {
            app.launch()
        }
        XCTAssertTrue(button("AF 84,").waitForExistence(timeout: 15))
    }

    func testFlightScrollPerformance() {
        launch("normal")
        tap(button("AF 84,"))
        let updates = app.buttons["Changes"].firstMatch
        XCTAssertTrue(updates.wait(for: \.isHittable, toEqual: true, timeout: 15))
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric], options: options) {
            app.swipeUp(velocity: .slow)
            app.swipeDown(velocity: .slow)
        }
        XCTAssertTrue(app.buttons["Close"].firstMatch.isHittable)
    }
}
