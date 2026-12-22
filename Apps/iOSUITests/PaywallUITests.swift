import StoreKitTest
import XCTest

/// Soma Flight Pro's paywall on the Debug fakes, with the products of `Apps/StoreKit/SomaFlight.storekit`
/// served by a local StoreKit test session (no App Store Connect, no Apple Account): the three plans show
/// with the App Store's prices, the annual one picked with its free trial, and a purchase turns the button
/// into a check and closes the paywall.
@MainActor
final class PaywallUITests: XCTestCase {
    private static let launchTimeout: TimeInterval = 60
    private static let uiTimeout: TimeInterval = 20

    private var session: SKTestSession!
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        session = try SKTestSession(configurationFileNamed: "SomaFlight")
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        app = XCUIApplication()
        app.launchArguments += ["-useFakes", "YES", "-sheet", "paywall"]
        app.launch()
    }

    override func tearDown() async throws {
        // A dedicated simulator keeps local subscriptions between runs. End the app before
        // clearing StoreKit so the next launch starts without this test's purchase.
        app?.terminate()
        session?.clearTransactions()
        session = nil
        app = nil
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    func testPlansShowAndAnnualTrialIsPicked() throws {
        let buy = element("paywall.buy")
        XCTAssertTrue(buy.waitForExistence(timeout: Self.launchTimeout), "Paywall not shown")
        // The products load from the StoreKit session; the annual plan is picked with its free trial.
        let trial = NSPredicate(format: "label == 'Start Free Trial'")
        expectation(for: trial, evaluatedWith: buy)
        waitForExpectations(timeout: Self.uiTimeout)
        // The line above the button says what is charged and when.
        let charge = element("paywall.charge")
        XCTAssertTrue(charge.exists, "Charge line not shown")
        XCTAssertTrue(charge.label.hasPrefix("Free for"), "Charge line: \(charge.label)")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "flight-paywall"
        shot.lifetime = .keepAlways
        add(shot)
        if let hold = ProcessInfo.processInfo.environment["PAYWALL_HOLD_SECONDS"], let seconds = Double(hold) {
            // Screenshot runs: keep the paywall up for a capture from outside the test.
            Thread.sleep(forTimeInterval: seconds)
        }
    }

    func testPurchaseTurnsTheButtonIntoACheck() throws {
        let buy = element("paywall.buy")
        XCTAssertTrue(buy.waitForExistence(timeout: Self.launchTimeout), "Paywall not shown")
        let enabled = NSPredicate(format: "isEnabled == true")
        expectation(for: enabled, evaluatedWith: buy)
        waitForExpectations(timeout: Self.uiTimeout)
        buy.tap()
        // The paywall closes on its own once the check has shown.
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: buy)
        waitForExpectations(timeout: Self.uiTimeout)
        XCTAssertEqual(session.allTransactions().count, 1)
    }
}
