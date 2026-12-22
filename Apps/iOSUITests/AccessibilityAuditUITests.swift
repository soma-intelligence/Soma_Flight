import XCTest

/// Apple's accessibility audit (contrast, touch targets, clipped text, missing descriptions, Dynamic Type)
/// on every main screen, in the appearances and sizes travellers use. Every issue is listed in the test's
/// attachment with the element and its frame, so one run shows the whole picture.
@MainActor
final class AccessibilityAuditUITests: XCTestCase {
    private static let screens: [(name: String, arguments: [String])] = [
        ("My Flights", []),
        ("Flight", ["-open", "flight"]),
        ("Airport", ["-open", "airport:KSFO"]),
        ("Friends", ["-tab", "friends"]),
        ("Friend", ["-open", "friend"]),
        ("Passport", ["-tab", "passport"]),
        ("Delays", ["-fullPage", "delays"]),
        ("Search", ["-sheet", "search", "-searchText", "af 84"]),
        ("Settings", ["-sheet", "settings"]),
    ]

    override func tearDown() async throws { XCUIDevice.shared.appearance = .light }

    func testLight() throws { try audit(.all.subtracting(.dynamicType)) }

    func testDark() throws {
        XCUIDevice.shared.appearance = .dark
        try audit([.contrast])
    }

    func testLargestText() throws {
        try audit([.textClipped], "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
    }

    func testFrench() throws {
        try audit([.textClipped], language: "fr")
    }

    private func audit(_ types: XCUIAccessibilityAuditType, language: String = "en", _ extra: String...) throws {
        continueAfterFailure = true
        var report: [String] = []
        for screen in Self.screens {
            let app = XCUIApplication()
            app.launchArguments = ["-useFakes", "YES", "-detent", "expanded",
                                   "-AppleLanguages", "(\(language))"] + screen.arguments + extra
            app.launch()
            // The splash and the first screen's entrance: an audit of a moving screen reads half-faded text.
            sleep(5)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = screen.name
            shot.lifetime = .keepAlways
            add(shot)
            try app.performAccessibilityAudit(for: types) { issue in
                let element = issue.element.map { e in
                    let f = e.frame
                    return "\"\(e.label)\" [\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))]"
                } ?? "no element"
                report.append("\(screen.name) | \(issue.compactDescription) | \(element)")
                return true
            }
            app.terminate()
        }
        let list = XCTAttachment(string: report.joined(separator: "\n"))
        list.name = "Issues"
        list.lifetime = .keepAlways
        add(list)
        print("AUDIT BEGIN\n\(report.joined(separator: "\n"))\nAUDIT END")
        XCTAssertTrue(report.isEmpty, "\(report.count) accessibility issues:\n\(report.joined(separator: "\n"))")
    }
}
