import XCTest

/// The interface requirements, one test each, on every tab rather than on My Flights alone: a load always
/// says what it is doing, what was on screen stays through a failure, saved data says how old it is, a
/// refused save keeps what was typed, and nothing ends under a floating bar. Debug fakes and the lab only.
@MainActor
final class QualityRequirementsUITests: XCTestCase {
    private let app = XCUIApplication()

    private func launch(_ scenario: String, _ extra: String...) {
        app.launchArguments = ["-useFakes", "YES", "-qualityLab", scenario,
                               "-detent", "expanded", "-AppleLanguages", "(en)"] + extra
        app.launch()
    }

    private func button(_ prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    /// The selected tab's elements only: the other tabs stay mounted beside the screen, and XCUITest finds them.
    private func onScreen(_ element: XCUIElement) -> Bool {
        guard element.exists else { return false }
        let frame = element.frame
        return !frame.isEmpty && app.windows.firstMatch.frame.contains(CGPoint(x: frame.midX, y: frame.midY))
    }

    private func shown(_ part: String) -> Bool {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", part))
            .allElementsBoundByIndex.contains(where: onScreen)
    }

    private func waitUntil(_ timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let end = Date.now.addingTimeInterval(timeout)
        repeat {
            if condition() { return true }
            RunLoop.current.run(until: .now.addingTimeInterval(0.2))
        } while Date.now < end
        return condition()
    }

    private func waitForText(_ part: String, _ timeout: TimeInterval) -> Bool { waitUntil(timeout) { shown(part) } }

    private func select(_ tab: String) {
        let button = app.buttons[tab].firstMatch
        tap(button)
        XCTAssertTrue(button.wait(for: \.isSelected, toEqual: true, timeout: 10), "\(tab) is not selected")
    }

    private func tap(_ control: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(control.waitForExistence(timeout: 30), "\(control) never came", file: file, line: line)
        // A sheet still sliding in: its controls exist before they can be tapped.
        var last = CGRect.null
        XCTAssertTrue(waitUntil(20) {
            guard control.exists else { return false }
            defer { last = control.frame }
            return control.frame == last && control.isHittable
        }, "\(control) is covered", file: file, line: line)
        control.tap()
    }

    /// Types once the field really has the keyboard.
    private func type(_ text: String, in field: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        tap(field, file: file, line: line)
        let focused = { field.value(forKey: "hasKeyboardFocus") as? Bool ?? false }
        if !waitUntil(10, focused) { field.tap() }
        XCTAssertTrue(waitUntil(10, focused), "\(field) does not take the keyboard", file: file, line: line)
        field.typeText(text)
    }

    private func scenario(_ title: String) {
        select("My Flights")
        tap(app.buttons["qualityLab.menu"].firstMatch)
        tap(app.buttons[title].firstMatch)
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private var noteField: XCUIElement {
        app.descendants(matching: .any).matching(
            NSPredicate(format: "elementType == %d OR elementType == %d",
                        XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue)
        ).firstMatch
    }

    // MARK: A load is never a blank screen

    // The launch arguments open a tab only once the first load is over: these tap it, like a traveller would.

    func testPassportExplainsItsFirstLoad() {
        launch("coldSlow")
        select("Passport")
        XCTAssertTrue(waitForText("Loading your passport", 10))
        capture("Passport, first load")
        XCTAssertTrue(app.buttons["Soma Flight Passport, all flight stats"].waitForExistence(timeout: 60))
        XCTAssertFalse(shown("Loading your passport"))
        XCTAssertFalse(shown("temporarily unavailable"), "A slow first load reads as an outage")
    }

    func testFriendsExplainsItsFirstLoad() {
        launch("coldSlow")
        select("Friends")
        XCTAssertTrue(waitForText("Loading your friends", 10))
        XCTAssertFalse(shown("No friends yet"))
        capture("Friends, first load")
        XCTAssertTrue(button("Maya,").waitForExistence(timeout: 60))
        XCTAssertFalse(shown("Loading your friends"))
        XCTAssertFalse(shown("temporarily unavailable"), "A slow first load reads as an outage")
    }

    func testAirportExplainsItsFirstLoad() {
        launch("slow", "-open", "airport:KSFO")
        let loading = app.descendants(matching: .any)["Loading airport"].firstMatch
        // The launch arguments open the airport once the home has loaded, itself slow here.
        XCTAssertTrue(loading.waitForExistence(timeout: 45))
        capture("Airport, first load")
        XCTAssertTrue(app.buttons["Departures"].firstMatch.waitForExistence(timeout: 60))
        XCTAssertFalse(loading.exists)
    }

    // MARK: What was on screen stays through a failure, in words that fit the screen

    func testEveryTabKeepsItsContentThroughAServerFailure() {
        continueAfterFailure = true
        launch("normal")
        XCTAssertTrue(button("AF 84,").waitForExistence(timeout: 30))
        for mode in ["Server unavailable", "Rate limit"] {
            scenario(mode)
            for (tab, content) in [("Passport", app.buttons["Soma Flight Passport, all flight stats"]),
                                   ("Friends", button("Maya,"))] {
                select(tab)
                XCTAssertTrue(waitUntil(15) { onScreen(content) }, "\(tab) lost its content to \(mode)")
                XCTAssertTrue(waitUntil(15) { app.buttons.matching(identifier: "Retry").allElementsBoundByIndex.contains(where: onScreen) },
                              "\(tab) is silent about \(mode)")
                XCTAssertFalse(shown("searches"), "\(tab) blames a search for \(mode)")
                capture("\(tab), \(mode)")
            }
        }
    }

    // MARK: Saved data says it is saved, and how old it is

    func testFriendsSayHowOldTheSavedCopyIs() {
        launch("offline", "-tab", "friends")
        XCTAssertTrue(waitUntil(60) { onScreen(button("Maya,")) })
        XCTAssertTrue(waitUntil(15) { shown("last updated") || shown("Last update ") || shown("Updated ") })
        capture("Friends, offline")
    }

    func testPassportSaysHowOldTheSavedCopyIs() {
        launch("offline", "-tab", "passport")
        XCTAssertTrue(waitUntil(60) { onScreen(app.buttons["Soma Flight Passport, all flight stats"]) })
        XCTAssertTrue(waitUntil(15) { shown("last updated") || shown("Last update ") || shown("Updated ") })
        capture("Passport, offline")
    }

    /// Seat, booking code and notes are what a traveller looks up at the desk, where the network is worst.
    func testBookingDetailsStayReadableOffline() {
        launch("offline")
        tap(button("AF 84,"))
        XCTAssertTrue(app.descendants(matching: .any)["flight.offline"].firstMatch.waitForExistence(timeout: 15))
        capture("Flight, offline")
        for part in ["12A", "QX7M2P", "Lounge on the upper level"] {
            var tries = 0
            while !shown(part), tries < 6 { app.swipeUp(); tries += 1 }
            XCTAssertTrue(shown(part), "\(part) is missing offline")
        }
        capture("Booking details, offline")
    }

    // MARK: A refused save keeps what was typed

    func testRefusedNoteKeepsTheText() {
        launch("saveFails")
        tap(button("AF 84,"))
        tap(app.buttons["Changes"].firstMatch)
        tap(button("Notes"))
        let note = "Meet at arrivals"
        type(note, in: noteField)
        tap(app.buttons["Done"].firstMatch)
        // The refusal is the field's hint, which XCUITest cannot read: the capture shows it, `QualityLabTests`
        // checks its words. Here the editor must stay open, still holding the text, ready to try again.
        sleep(3)
        capture("Note refused")
        XCTAssertEqual(noteField.value as? String, note)
        XCTAssertTrue(app.buttons["Done"].firstMatch.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        XCTAssertFalse(shown("Showing the last update"), "A save has no last update to show")
    }

    func testRefusedPastFlightKeepsTheForm() {
        launch("saveFails", "-tab", "passport")
        XCTAssertTrue(app.buttons["Soma Flight Passport, all flight stats"].waitForExistence(timeout: 30))
        let add = app.buttons["Add past flights"].firstMatch
        var tries = 0
        while !add.isHittable, tries < 8 { app.swipeUp(); tries += 1 }
        tap(add)
        tap(app.buttons["Add Past Flight"].firstMatch)
        for (field, code) in [("From: not set", "SFO"), ("To: not set", "JFK")] {
            tap(app.buttons[field].firstMatch)
            let search = app.textFields["Code, city or airport"].firstMatch
            type(code, in: search)
            tap(button("\(code)  "))
        }
        tap(app.buttons["Save"].firstMatch)
        let refusal = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Error: '")).firstMatch
        XCTAssertTrue(refusal.waitForExistence(timeout: 10), "The refusal is not explained")
        XCTAssertFalse(refusal.label.contains("Showing the last update"), "A save has no last update to show")
        XCTAssertFalse(app.buttons["From: not set"].exists)
        XCTAssertFalse(app.buttons["To: not set"].exists)
        XCTAssertTrue(app.buttons["Save"].firstMatch.isHittable)
        capture("Past flight refused")
    }

    func testFailedSearchKeepsTheQuery() {
        launch("server")
        tap(app.buttons["Search"].firstMatch)
        let field = app.textFields.firstMatch
        type("BA 287\n", in: field)
        XCTAssertTrue(app.buttons["Retry"].firstMatch.waitForExistence(timeout: 15), "The failure is not explained")
        XCTAssertEqual(field.value as? String, "BA 287")
        capture("Search refused")
    }

    // MARK: Nothing ends under a floating bar

    func testLastRowOfEveryTabClearsTheTabBar() {
        continueAfterFailure = true
        launch("normal")
        XCTAssertTrue(button("AF 84,").waitForExistence(timeout: 60))
        for (tab, row) in [("My Flights", "AF 84,"), ("Friends", "Maya,"), ("Passport", "Soma Flight Passport")] {
            select(tab)
            let bar = app.buttons["Passport"].firstMatch.frame
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            for _ in 0..<12 { from.press(forDuration: 0.02, thenDragTo: to, withVelocity: .fast, thenHoldForDuration: 0) }
            sleep(2)
            capture("Bottom of \(tab)")
            // The other tabs stay mounted beside this one: only the page holding this tab's own row counts.
            let page = app.scrollViews.containing(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch
            let last = page.buttons.allElementsBoundByIndex
                .filter { onScreen($0) && $0.frame.height < 200 && $0.frame.minY < bar.minY }
                .max { $0.frame.maxY < $1.frame.maxY }
            guard let last else { XCTFail("Nothing to read at the bottom of \(tab)"); continue }
            XCTAssertLessThanOrEqual(last.frame.maxY, bar.minY + 1, "\(last.label) ends under the tab bar on \(tab)")
        }
    }

    // MARK: A row that slides still lets the page scroll

    /// A quick flick that began on a flight did nothing: the row's sideways drag took the touch.
    func testFlickOnAFlightScrollsAndASlideShowsDelete() {
        launch("normal")
        let flight = button("AF 84,")
        XCTAssertTrue(waitUntil(60) { onScreen(flight) })
        // The sheet may still be sliding up: the place to come back to is where the row rests.
        var last = CGRect.null
        XCTAssertTrue(waitUntil(10) { defer { last = flight.frame }; return flight.frame == last })
        let before = flight.frame.minY
        flight.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)),
                   withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(waitUntil(5) { !flight.exists || flight.frame.minY < before - 80 }, "The flick did not scroll")
        app.buttons["My Flights"].firstMatch.tap()
        XCTAssertTrue(waitUntil(10) { abs(flight.frame.minY - before) < 2 }, "The page did not go back to its top")
        let start = flight.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        start.press(forDuration: 0.02, thenDragTo: start.withOffset(CGVector(dx: -100, dy: 0)),
                    withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertTrue(waitUntil(5) { onScreen(app.buttons["Stop Following AF 84"].firstMatch) }, "The slide shows no delete")
        capture("Flight row, slid open")
        XCTAssertTrue(app.buttons["Passport"].firstMatch.isHittable, "The slide opened the flight")
    }

    // MARK: Repeats belong to the flight page

    /// During the trip a fact may show twice: the next gate is on the hero and again at its end of the route.
    func testFlightPageShowsTheNextGateAtItsAirportToo() {
        launch("normal")
        tap(button("AF 84,"))
        let gate = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'ARRIVAL GATE'")).firstMatch
        XCTAssertTrue(gate.waitForExistence(timeout: 15))
        let words = gate.label.components(separatedBy: CharacterSet(charactersIn: ", \n")).filter { !$0.isEmpty }
        let code = words.dropFirst(2).first ?? "?"
        capture("Flight, both gates")
        XCTAssertTrue(routeEnd(holding: code).waitForExistence(timeout: 10), "Gate \(code) is missing beside the arrival time")
    }

    private func routeEnd(holding gate: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label MATCHES %@", "[0-9]{1,2}:[0-9]{2}.*, Gate \(gate),.*")).firstMatch
    }

    /// After the trip a total is said once: on the passport card, not again on the sections under it.
    func testPassportReportSaysATotalOnce() throws {
        launch("normal", "-tab", "passport")
        let card = app.buttons["Soma Flight Passport, all flight stats"]
        XCTAssertTrue(waitUntil(60) { onScreen(card) })
        let flights = try XCTUnwrap((card.value as? String)?.components(separatedBy: " flights, ").first)
        tap(card)
        let report = app.scrollViews.containing(.staticText, identifier: "FLIGHT TIME").firstMatch
        XCTAssertTrue(report.staticTexts[flights].waitForExistence(timeout: 15))
        for _ in 0..<4 where !onScreen(report.staticTexts["FLIGHTS PER"]) { report.swipeUp(velocity: .slow) }
        XCTAssertTrue(onScreen(report.staticTexts["FLIGHTS PER"]))
        capture("Passport report, flights")
        XCTAssertEqual(report.staticTexts.matching(identifier: flights).count, 1, "\(flights) flights shows twice")
    }

    func testDelayReportSaysTheLateShareOnce() {
        launch("normal", "-fullPage", "delays")
        let title = app.staticTexts["Airline Performance"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 60))
        for _ in 0..<6 where !onScreen(title) { app.swipeUp(velocity: .slow) }
        capture("Delay report, airlines")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label MATCHES '[0-9]+%, late arrivals'"))
            .firstMatch.exists, "The late share shows twice")
    }

    // MARK: No hole in a page

    /// The year chips took the page's bottom margin too: 44 pt of nothing between them and the card they filter.
    func testYearChipsSitOnThePassportCard() {
        launch("normal", "-tab", "passport")
        let card = app.buttons["Soma Flight Passport, all flight stats"]
        XCTAssertTrue(waitUntil(60) { onScreen(card) })
        let chip = app.buttons["All-Time"].firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 10))
        capture("Passport, year chips")
        XCTAssertLessThanOrEqual(card.frame.minY - chip.frame.maxY, 40)
        XCTAssertGreaterThanOrEqual(card.frame.minY - chip.frame.maxY, 0)
    }

    // MARK: Nothing lost, and the Passport remembers

    /// The class and seat charts went, their shares and their Share did not: both are on the cabin drawing.
    func testCabinDrawingKeepsTheSharesAndTheShareButton() {
        launch("normal", "-fullPage", "aircraftStats")
        let eco = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label MATCHES 'Eco, [0-9]+, [0-9]+%'")).firstMatch
        XCTAssertTrue(eco.waitForExistence(timeout: 60))
        for _ in 0..<6 where !onScreen(eco) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(app.descendants(matching: .any)
            .matching(NSPredicate(format: "label MATCHES 'Window [0-9]+, [0-9]+%; .*'")).firstMatch.exists)
        XCTAssertTrue(app.buttons["Share Class and seat"].firstMatch.exists)
        XCTAssertTrue(app.buttons["Share Frequented tail"].firstMatch.exists)
        capture("Aircraft, cabin with shares")
    }

    /// A flight of this week in an earlier year comes back on the Passport, and opens.
    func testPassportBringsBackAFlightOfThisWeek() {
        launch("memories", "-tab", "passport")
        let memory = app.buttons["passport.memory"].firstMatch
        XCTAssertTrue(waitUntil(60) { onScreen(memory) })
        XCTAssertTrue(memory.label.contains("1 year ago this week"), memory.label)
        capture("Passport, a year ago")
        tap(memory)
        XCTAssertTrue(app.staticTexts["Travel Journal"].firstMatch.waitForExistence(timeout: 20))
    }

    /// The journal's photos are on the Passport, not only inside each flight; one opens its flight.
    func testPassportShowsTheJournalPhotos() {
        launch("memories", "-tab", "passport")
        let photo = app.buttons.matching(NSPredicate(format: "value == '1 photo'")).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 60))
        for _ in 0..<5 where !photo.isHittable { app.swipeUp(velocity: .slow) }
        capture("Passport, trip photos")
        tap(photo)
        XCTAssertTrue(app.staticTexts["Travel Journal"].firstMatch.waitForExistence(timeout: 20))
    }

    /// With no flight of this week and no photo, the Passport shows neither, and no hole for them.
    func testPassportWithoutMemoriesStaysAsItWas() {
        launch("normal", "-tab", "passport")
        XCTAssertTrue(waitUntil(60) { onScreen(app.buttons["Soma Flight Passport, all flight stats"]) })
        XCTAssertFalse(app.scrollViews["passport.photos"].exists)
    }

    // MARK: The year's booklet

    private func page(_ n: Int) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "yearBook.page.\(n)").firstMatch
    }

    /// A cover on the Passport opens, its pages turn with a swipe or a tap, both ways, and it closes back.
    func testAYearOpensAndItsPagesTurn() {
        launch("normal", "-tab", "passport")
        let cover = app.buttons["passport.year.2025"].firstMatch
        XCTAssertTrue(waitUntil(60) { onScreen(cover) })
        tap(cover)
        XCTAssertTrue(page(0).waitForExistence(timeout: 15))
        page(0).swipeLeft()
        XCTAssertTrue(page(1).waitForExistence(timeout: 5), "The cover did not open")
        XCTAssertTrue(waitUntil(5) { page(1).label.contains("flights") }, page(1).label)
        capture("Year book, first page")
        page(1).tap()
        XCTAssertTrue(page(2).waitForExistence(timeout: 5), "A tap did not turn the page")
        page(2).swipeRight()
        XCTAssertTrue(page(1).waitForExistence(timeout: 5), "The page did not turn back")
        for n in 1..<6 { page(n).swipeLeft() }
        XCTAssertTrue(page(6).waitForExistence(timeout: 5), "The last page never came")
        page(6).swipeLeft()
        XCTAssertTrue(waitUntil(3) { page(6).exists }, "The book went past its end")
        capture("Year book, last page")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(waitUntil(10) { onScreen(cover) })
    }

    /// Under a chosen year the shelf is that year's one booklet.
    func testAChosenYearShowsItsBookletAlone() {
        launch("normal", "-tab", "passport", "-year", "2024")
        let row = app.buttons["passport.year.2024"].firstMatch
        XCTAssertTrue(waitUntil(60) { onScreen(row) })
        XCTAssertFalse(app.buttons["passport.year.2025"].exists)
        tap(row)
        XCTAssertTrue(page(0).waitForExistence(timeout: 15))
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(waitUntil(10) { onScreen(row) })
    }
}
