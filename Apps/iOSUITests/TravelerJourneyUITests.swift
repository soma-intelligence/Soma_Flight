import XCTest

/// Start from My Flights rather than opening a screen through a launch shortcut.
@MainActor
final class TravelerJourneyUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
        app.launchArguments = ["-useFakes", "YES", "-detent", "expanded", "-AppleLanguages", "(en)"]
        app.launch()
        XCTAssertTrue(button(starting: "AF 84,").waitForExistence(timeout: 60))
    }

    private func button(starting prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 15), file: file, line: line)
        XCTAssertTrue(element.wait(for: \.isHittable, toEqual: true, timeout: 15), file: file, line: line)
        element.tap()
    }

    func testSearchRouteFollowAndOpenFlight() throws {
        tap(app.buttons["Search"].firstMatch)
        let field = app.textFields.firstMatch
        tap(field)
        // UA 1527 leaves San Francisco in under four hours: late in the evening that is tomorrow's flight.
        var pacific = Calendar(identifier: .gregorian)
        pacific.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let leavesToday = pacific.isDate(.now, inSameDayAs: .now.addingTimeInterval(3.7 * 3600))
        field.typeText(leavesToday ? "SFO AUS" : "SFO AUS tomorrow")
        XCTAssertTrue(app.buttons["Added UA 1527"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["Added UA 1527"].isEnabled)
        let add = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add ' AND label ENDSWITH ' to My Flights'")).firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 15))
        let number = String(add.label.dropFirst("Add ".count).dropLast(" to My Flights".count))
        XCTAssertFalse(number.isEmpty)
        tap(add)
        let prompt = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if prompt.waitForExistence(timeout: 3), prompt.label.contains("Notifications") {
            prompt.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Don'")).firstMatch.tap()
        }
        let added = app.buttons["Added \(number)"].firstMatch
        XCTAssertTrue(added.waitForExistence(timeout: 15))
        XCTAssertFalse(added.isEnabled)
        tap(app.buttons["Cancel"].firstMatch)
        XCTAssertTrue(field.waitForNonExistence(timeout: 10))
        tap(button(starting: "\(number), San Francisco to Austin,"))
        XCTAssertTrue(app.buttons["flight.route.arrival"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.buttons["flight.route.departure"].value as? String, "SFO")
        XCTAssertEqual(app.buttons["flight.route.arrival"].value as? String, "AUS")
    }

    func testFriendToSharedFlight() {
        tap(app.buttons["Friends"].firstMatch)
        tap(button(starting: "Maya, DL 262"))
        XCTAssertTrue(app.staticTexts["THEIR FLIGHTS"].waitForExistence(timeout: 15))
        tap(button(starting: "DL 262, Paris to San Francisco"))
        XCTAssertTrue(app.buttons["flight.route.arrival"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.buttons["flight.route.arrival"].value as? String, "SFO")
        XCTAssertFalse(app.buttons["Turn Off Alerts"].exists)
    }

    func testPassportYearAndTotalsCarryIntoFullReport() throws {
        tap(app.buttons["Passport"].firstMatch)
        let card = app.buttons["Soma Flight Passport, all flight stats"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 15))
        let lifetime = try XCTUnwrap(card.value as? String)
        let year = app.buttons.matching(NSPredicate(format: "label MATCHES '[0-9]{4}'")).firstMatch
        let selected = year.label
        tap(year)
        XCTAssertTrue(year.wait(for: \.isSelected, toEqual: true, timeout: 10))
        let totals = try XCTUnwrap(card.value as? String)
        XCTAssertNotEqual(totals, lifetime)
        let parts = totals.components(separatedBy: " flights, ")
        XCTAssertEqual(parts.count, 2)
        tap(card)
        // The underlying tab remains mounted. Scope the checks to the presented report.
        XCTAssertTrue(app.staticTexts["Soma Flight Passport"].waitForExistence(timeout: 15))
        let report = app.scrollViews.containing(.staticText, identifier: "FLIGHT TIME").firstMatch
        XCTAssertTrue(report.staticTexts[parts[0]].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons[selected].firstMatch.isSelected)
        XCTAssertTrue(report.staticTexts[parts[1]].exists)
    }

    func testSaveNoteAndReopenFlight() {
        func openUpdates() {
            tap(button(starting: "AF 84, Paris to San Francisco"))
            tap(app.buttons["Changes"].firstMatch)
            XCTAssertTrue(app.staticTexts["Updates"].waitForExistence(timeout: 15))
        }
        openUpdates()
        tap(button(starting: "Notes"))
        let field = app.descendants(matching: .any).matching(
            NSPredicate(format: "elementType == %d OR elementType == %d",
                        XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue)
        ).firstMatch
        tap(field)
        let note = "Meet at arrivals"
        field.typeText(note)
        tap(app.buttons["Done"].firstMatch)
        XCTAssertTrue(button(starting: "Notes, \(note)").waitForExistence(timeout: 15))
        tap(app.buttons["Close"].firstMatch)
        XCTAssertTrue(app.buttons["Changes"].firstMatch.waitForNonExistence(timeout: 10))
        openUpdates()
        XCTAssertTrue(button(starting: "Notes, \(note)").waitForExistence(timeout: 15))
    }
}
