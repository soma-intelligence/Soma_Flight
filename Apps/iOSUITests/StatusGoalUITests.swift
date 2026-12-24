import XCTest

/// A status goal in Settings > Travel Tools, on the Debug fakes: Delete Status Goal asks in a dialog
/// before the goal goes (B2), Cancel keeps it and the dialog's own Delete removes it.
/// `STATUS_GOAL_HOLD_SECONDS` keeps the dialog up for a capture from outside the test.
@MainActor
final class StatusGoalUITests: XCTestCase {
    private static let launchTimeout: TimeInterval = 60
    private static let uiTimeout: TimeInterval = 20
    private static let goalName = "Gold"

    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-useFakes", "YES", "-sheet", "settings"]
        app.launch()
    }

    /// Scrolls until `target` can be tapped.
    private func reveal(_ target: XCUIElement) -> XCUIElement {
        var tries = 0
        while !(target.exists && target.isHittable), tries < 8 {
            app.swipeUp()
            tries += 1
        }
        return target
    }

    private func button(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
    }

    /// Adds a goal named `goalName` with a segment goal, then opens it again in the editor.
    private func openSavedGoal() {
        let add = button("Track a Status Goal")
        XCTAssertTrue(add.waitForExistence(timeout: Self.launchTimeout), "Settings without Track a Status Goal")
        reveal(add).tap()
        let name = app.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: Self.uiTimeout), "Status goal editor not opened")
        name.tap()
        name.typeText(Self.goalName)
        let segments = app.textFields.matching(NSPredicate(format: "label CONTAINS 'Segments' OR placeholderValue CONTAINS 'Segments'")).firstMatch
        if segments.exists {
            reveal(segments).tap()
            segments.typeText("30")
        }
        app.navigationBars.buttons["Save"].tap()
        let row = button(Self.goalName)
        XCTAssertTrue(row.waitForExistence(timeout: Self.uiTimeout), "Saved goal not listed")
        reveal(row).tap()
        XCTAssertTrue(app.navigationBars["Status Goal"].waitForExistence(timeout: Self.uiTimeout), "Goal not reopened")
    }

    func testDeleteAsksFirstAndCancelKeepsTheGoal() throws {
        openSavedGoal()
        reveal(app.buttons["Delete Status Goal"].firstMatch).tap()
        let title = app.staticTexts["Delete this status goal?"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: Self.uiTimeout), "No confirmation before the goal goes")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "status-goal-delete-dialog"
        shot.lifetime = .keepAlways
        add(shot)
        if let hold = ProcessInfo.processInfo.environment["STATUS_GOAL_HOLD_SECONDS"], let seconds = Double(hold) {
            Thread.sleep(forTimeInterval: seconds)
        }
        app.buttons["Cancel"].firstMatch.tap()
        // Cancel closes the dialog only (on a popover, the tap outside does): the editor and the goal stay.
        XCTAssertTrue(app.navigationBars["Status Goal"].waitForExistence(timeout: Self.uiTimeout))
        app.navigationBars.buttons["Cancel"].tap()
        XCTAssertTrue(button(Self.goalName).waitForExistence(timeout: Self.uiTimeout), "Cancel removed the goal")
    }

    func testConfirmedDeleteRemovesTheGoal() throws {
        openSavedGoal()
        reveal(app.buttons["Delete Status Goal"].firstMatch).tap()
        XCTAssertTrue(app.staticTexts["Delete this status goal?"].firstMatch.waitForExistence(timeout: Self.uiTimeout))
        // The dialog's own button, not the row's: the last match is the one in the dialog.
        let buttons = app.buttons.matching(identifier: "Delete Status Goal")
        buttons.element(boundBy: buttons.count - 1).tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: button(Self.goalName))
        waitForExpectations(timeout: Self.uiTimeout)
    }
}
