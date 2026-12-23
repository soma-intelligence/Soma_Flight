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

    /// The year chips took the page's bottom margin too: 44 pt of nothing between them and what they filter.
    func testYearChipsSitOnTheFirstCard() {
        launch("normal", "-tab", "passport")
        let first = app.buttons["passport.year.2026"].firstMatch
        XCTAssertTrue(waitUntil(60) { onScreen(first) })
        let chip = app.buttons["All-Time"].firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 10))
        capture("Passport, year chips")
        XCTAssertLessThanOrEqual(first.frame.minY - chip.frame.maxY, 40)
        XCTAssertGreaterThanOrEqual(first.frame.minY - chip.frame.maxY, 0)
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
        XCTAssertTrue(memory.waitForExistence(timeout: 60))
        for _ in 0..<6 where !memory.isHittable { app.swipeUp(velocity: .slow) }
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

    // MARK: The year's passport

    private func leaf(_ n: Int) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "yearPassport.page.\(n)").firstMatch
    }

    private var passportTitle: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "yearPassport.title").firstMatch
    }

    /// Turns one page and lets it land: the next one lies under it, in the tree already.
    private func turnPage() {
        swipe(-260)
        RunLoop.current.run(until: .now.addingTimeInterval(1.2))
    }

    /// A line of the title's menu; the Passport tab under the booklet has buttons with the same words.
    private func pickYear(_ label: String) {
        tap(passportTitle)
        let lines = app.buttons.matching(NSPredicate(format: "label == %@", label))
        XCTAssertTrue(waitUntil(8) { lines.allElementsBoundByIndex.contains(where: \.isHittable) }, "The title does not offer \(label)")
        capture("Year passport, years for \(label)")
        lines.allElementsBoundByIndex.last(where: \.isHittable)?.tap()
    }

    private func swipe(_ dx: CGFloat) {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: dx < 0 ? 0.85 : 0.15, dy: 0.5))
        from.press(forDuration: 0.03, thenDragTo: from.withOffset(CGVector(dx: dx, dy: 0)), withVelocity: .fast, thenHoldForDuration: 0)
    }

    /// The banner opens the passport; a swipe or a tap turns it, both ways; its end opens Share, where the
    /// image is copied; both close back to the Passport.
    func testTheYearsPassportTurnsAndIsShared() {
        launch("normal", "-tab", "passport")
        let banner = app.buttons["passport.year.2026"].firstMatch
        XCTAssertTrue(waitUntil(60) { onScreen(banner) })
        capture("Passport tab")
        tap(banner)
        XCTAssertTrue(passportTitle.waitForExistence(timeout: 15))
        XCTAssertEqual(passportTitle.label, "Your 2026 Passport")
        XCTAssertTrue(leaf(0).waitForExistence(timeout: 10))
        capture("Year passport, cover")
        swipe(-260)
        XCTAssertTrue(waitUntil(6) { leaf(1).label.contains("FLIGHT DISTANCE") }, "The cover did not open on the figures")
        capture("Year passport, spread")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)).tap()
        XCTAssertTrue(waitUntil(6) { leaf(2).exists && leaf(2).label.contains("AROUND THE WORLD") }, "A tap did not turn the page")
        swipe(260)
        XCTAssertTrue(waitUntil(6) { !leaf(3).exists || leaf(1).label.contains("FLIGHT DISTANCE") }, "It did not turn back")
        let share = app.buttons["yearPassport.share"].firstMatch
        for _ in 0..<16 where !share.exists { swipe(-260); RunLoop.current.run(until: .now.addingTimeInterval(1)) }
        XCTAssertTrue(share.waitForExistence(timeout: 5), "The closing spread never came")
        capture("Year passport, end")
        tap(share)
        XCTAssertTrue(app.staticTexts["Share Your Passport"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["Light"].firstMatch.tap()
        app.buttons["Card"].firstMatch.tap()
        app.buttons["Copy"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Copied"].firstMatch.waitForExistence(timeout: 10), "Nothing was copied")
        capture("Share the passport")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(share.waitForExistence(timeout: 10))
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(waitUntil(10) { onScreen(banner) })
    }

    /// The title holds every year and the whole history; choosing one closes the booklet on its new cover.
    func testTheTitleChangesTheYearOfThePassport() {
        launch("normal", "-tab", "passport", "-fullPage", "yearPassport-2026")
        // The pages come once the year is worked out.
        XCTAssertTrue(leaf(1).waitForExistence(timeout: 60))
        turnPage()
        pickYear("All-Time")
        XCTAssertTrue(waitUntil(10) { passportTitle.label == "Your Passport" }, "The whole history did not open")
        RunLoop.current.run(until: .now.addingTimeInterval(2))
        capture("Year passport, all time")
        turnPage()
        capture("Year passport, all time open")
        pickYear("2024")
        XCTAssertTrue(waitUntil(10) { passportTitle.label == "Your 2024 Passport" })
    }

    /// Share in the bar opens on the page on show, and the film has one shape: the formats rest.
    func testAPageAndTheFilmAreShared() {
        launch("normal", "-tab", "passport", "-fullPage", "yearPassport-2026")
        XCTAssertTrue(leaf(1).waitForExistence(timeout: 60))
        turnPage()
        turnPage()
        app.buttons["Share"].firstMatch.tap()
        let world = app.descendants(matching: .any).matching(identifier: "yearPassport.share.world").firstMatch
        XCTAssertTrue(waitUntil(10) { onScreen(world) }, "Share did not open on the page on show")
        XCTAssertEqual(world.label, "Around the world")
        capture("Share one page")
        XCTAssertTrue(app.buttons["PDF"].firstMatch.exists)
        let sticker = app.buttons["Sticker"].firstMatch
        XCTAssertTrue(sticker.isEnabled)
        // The film is just before the first page.
        swipe(200)
        XCTAssertTrue(waitUntil(6) { !sticker.isEnabled }, "The film never came")
        RunLoop.current.run(until: .now.addingTimeInterval(4))
        capture("Share the film")
        app.buttons["Copy"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Copied"].firstMatch.waitForExistence(timeout: 120), "The film was not made")
    }

    /// A chosen year offers its own passport, and the torch lights and goes out.
    func testAChosenYearOffersItsOwnPassport() {
        launch("normal", "-tab", "passport", "-year", "2024")
        let banner = app.buttons["passport.year.2024"].firstMatch
        XCTAssertTrue(waitUntil(60) { onScreen(banner) })
        XCTAssertFalse(app.buttons["passport.year.2026"].exists)
        tap(banner)
        let torch = app.buttons["Ultraviolet Light"].firstMatch
        XCTAssertTrue(torch.waitForExistence(timeout: 15))
        torch.tap()
        XCTAssertTrue(waitUntil(5) { torch.isSelected })
        capture("Year passport, ultraviolet")
        torch.tap()
        XCTAssertTrue(waitUntil(5) { !torch.isSelected })
    }

    func testPastFlightsAreSearched() {
        launch("normal", "-tab", "passport")
        let glass = app.buttons["passport.search"].firstMatch
        XCTAssertTrue(glass.waitForExistence(timeout: 60))
        for _ in 0..<8 where !glass.isHittable { app.swipeUp(velocity: .slow) }
        tap(glass)
        let field = app.textFields["passport.search.field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("tokyo")
        XCTAssertTrue(waitUntil(5) { shown("Tokyo") })
        capture("Past flights, search")
        field.typeText(" zzz")
        XCTAssertTrue(waitForText("No flight matches", 5))
    }

    /// In December My Flights offers the year's passport too; its cross puts it away for good.
    func testTheBannerInMyFlightsIsPutAway() throws {
        try XCTSkipUnless([12, 1].contains(Calendar.current.component(.month, from: .now)), "Only in the season")
        launch("normal", "-yearPassport.hiddenYear", "0")
        let year = Calendar.current.component(.month, from: .now) == 12 ? 0 : 1
        let banner = app.buttons["myFlights.passport.\(Calendar.current.component(.year, from: .now) - year)"].firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 60))
        for _ in 0..<6 where !banner.isHittable { app.swipeUp(velocity: .slow) }
        capture("My Flights, passport banner")
        app.buttons["passport.banner.hide"].firstMatch.tap()
        XCTAssertTrue(banner.waitForNonExistence(timeout: 5))
    }
}
