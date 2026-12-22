import XCTest

@MainActor
final class FlightDetailUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
        app.launchArguments = ["-useFakes", "YES", "-open", "flight", "-detent", "medium",
                               "-AppleLanguages", "(en)"]
        app.launch()
        // The pushed screen is in the accessibility tree while it is still sliding into place.
        let share = app.buttons["Share Flight"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 30))
        XCTAssertTrue(share.wait(for: \.isHittable, toEqual: true, timeout: 15))
    }

    func testAirportLinksOpenFromMediumSheetWithoutScrolling() {
        let departure = app.buttons["flight.route.departure"]
        let arrival = app.buttons["flight.route.arrival"]
        XCTAssertTrue(departure.waitForExistence(timeout: 30))
        XCTAssertTrue(departure.wait(for: \.isHittable, toEqual: true, timeout: 10))
        XCTAssertTrue(arrival.wait(for: \.isHittable, toEqual: true, timeout: 10))
        arrival.tap()
        XCTAssertTrue(app.buttons["Departures"].firstMatch.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Arrivals"].firstMatch.exists)
    }

    func testUpdatesAndNotesStayAboveActions() {
        let updates = app.buttons["Changes"].firstMatch
        XCTAssertTrue(updates.waitForExistence(timeout: 30))
        XCTAssertTrue(updates.wait(for: \.isHittable, toEqual: true, timeout: 10))
        updates.tap()
        let notes = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Notes'")).firstMatch
        XCTAssertTrue(notes.waitForExistence(timeout: 10))
        let share = app.buttons["Share Flight"].firstMatch
        XCTAssertTrue(share.exists)
        XCTAssertLessThanOrEqual(notes.frame.maxY, share.frame.minY)
        notes.tap()
        XCTAssertTrue(app.buttons["Done"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Cancel"].firstMatch.exists)
        XCTAssertFalse(app.buttons["Done"].firstMatch.isEnabled)
    }
}
