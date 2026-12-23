import FlightImportKit
import Foundation
import Testing
@testable import FlightKit

/// What people type, in French and in English, and what the field must read in it (FL-46). The phrases live
/// in `Fixtures/search-phrases.tsv`: a phrase that reads wrong is fixed in the code, then added there.
@Suite struct SearchPhraseTests {
    static let suggester = SearchSuggester.bundled()
    static let paris = TimeZone(identifier: "Europe/Paris")!
    /// Wednesday 23 December 2026, noon in Paris.
    static let now: Date = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = paris
        return cal.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 12))!
    }()

    static func parse(_ text: String) -> SearchIntent {
        SearchIntent.parse(text, now: now, tz: paris, monthFirst: false, suggester: suggester)
    }

    static func reading(_ i: SearchIntent) -> String {
        func codes(_ ids: [String]) -> String { ids.map { suggester.airport(code: $0)?.iata ?? $0 }.joined(separator: ",") }
        var out: [String] = []
        if let x = i.ident { out.append("#" + x) }
        if let x = i.airline { out.append("air:" + x.name) }
        if !i.origins.isEmpty { out.append("from:" + codes(i.origins)) }
        if !i.destinations.isEmpty { out.append("to:" + codes(i.destinations)) }
        if let x = i.day { out.append("day:\(x)") }
        if let x = i.timeOfDay { out.append("t:\(x / 60)h\(x % 60)") }
        if i.isBeyondReach { out.append("BEYOND") }
        if !i.leftover.isEmpty { out.append("LEFT:" + i.leftover.joined(separator: "_")) }
        return out.joined(separator: " ")
    }

    static func phrases() throws -> [(text: String, reading: String)] {
        let url = try #require(Bundle.module.url(forResource: "search-phrases", withExtension: "tsv", subdirectory: "Fixtures"))
        return try String(contentsOf: url, encoding: .utf8).split(separator: "\n").filter { !$0.hasPrefix("# ") }.map {
            let f = $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            return (f[0], f.count > 1 ? f[1] : "")
        }
    }

    @Test func everyPhraseReadsAsPeopleMeanIt() throws {
        let all = try Self.phrases()
        #expect(all.count > 250)
        for p in all { #expect(Self.reading(Self.parse(p.text)) == p.reading, "\(p.text)") }
    }

    /// Cutting the text anywhere never crashes, and what a chip read can always be taken out.
    @Test func everyBeginningOfAPhraseReads() throws {
        for p in try Self.phrases() {
            for n in stride(from: 1, through: p.text.count, by: 3) {
                let typed = String(p.text.prefix(n)), intent = Self.parse(typed)
                _ = Self.suggester.suggest(typed)
                for chip in intent.chips { #expect(intent.removing(chip, from: typed).count < typed.count, "\(typed)") }
                let (rest, when) = intent.splittingWhen(typed)
                #expect(rest.count + when.count <= typed.count + 1, "\(typed)")
            }
        }
    }

    // MARK: The place book

    /// Every code in the place book is an airport's, and no name is written twice.
    @Test func thePlaceBookNamesRealAirports() {
        let book = PlaceBook.bundled()
        #expect(book.places.count > 400)
        for p in book.places {
            #expect(!p.codes.isEmpty, "\(p.name)")
            for c in p.codes { #expect(Self.suggester.airport(code: c)?.iata == c, "\(p.name): \(c)") }
        }
        for (icao, _) in book.airlines { #expect(Self.suggester.airline(code: icao)?.id == icao, "\(icao)") }
        for c in book.busy { #expect(Self.suggester.airport(code: c)?.iata == c, "\(c)") }
        for c in book.carriers { #expect(Self.suggester.airline(code: c)?.iata == c, "\(c)") }
    }

    /// The place's name, an airport's city as travellers call it, a country in the app's language.
    @Test func chipsNameThePlaceTyped() {
        func label(_ text: String) -> [String] {
            let i = Self.parse(text)
            return i.chips.map { SearchChipText.label($0, in: i, clock: .h24) }
        }
        #expect(label("bali") == ["Bali (DPS)"])
        #expect(label("milan demain") == ["Milan (MXP, LIN, BGY)", "Thu Dec 24"])
        #expect(label("paris japon") == ["Paris (CDG, ORY)", "Japan (HND, NRT, KIX, +3)"])
        #expect(label("cdg jfk après 18h") == ["Paris (CDG)", "New York (JFK)", "After 18:00"])
        #expect(label("cdg jfk avant midi").last == "Before 12:00")
        #expect(SearchSummary.text(Self.parse("to rome from paris"), clock: .h24) == "Paris \u{2192} Rome")
    }

    // MARK: Rows

    @Test @MainActor func aRowSaysWhatItIsOnOneLine() throws {
        let lookup: (String) -> Airport? = { Self.suggester.airport(code: $0) }
        func line(_ s: SearchSuggestion) -> SearchSuggestionRow.Line { SearchSuggestionRow.line(s, lookup: lookup) }
        let cdg = try #require(lookup("CDG")), mxp = try #require(lookup("MXP")), nce = try #require(lookup("NCE"))
        #expect(line(.airport(cdg)).title == "Paris")
        #expect(line(.airport(cdg)).code == "CDG")
        #expect(line(.airport(cdg)).detail?.contains("Paris") == false)
        #expect(line(.airport(mxp)).title == "Milan")
        #expect(line(.route(cdg, nce)) == .init(title: "Paris to Nice", code: "CDG NCE"))
        #expect(SearchSuggestionRow.line(.route(cdg, nce), fromCity: true, lookup: lookup).code == "NCE")
        #expect(line(.board(cdg)).title == "Flights from CDG today")
        let k = KnownFlight(id: UUID(), ident: "AF84", origin: "LFPG", destination: "KSFO", date: Self.now, followed: false)
        #expect(line(.flight(ident: "AF84", known: k)).detail == "Paris to San Francisco")
        #expect(line(.mine(k)) == .init(title: "AF 84", detail: "CDG \u{2192} SFO", code: "Dec 23, 2026"))
        #expect(SearchSuggestionRow.accessibilityLabel(.mine(k), lookup: lookup) == "AF 84, Paris to San Francisco, Dec 23, 2026")
    }

    // MARK: The user's own flights

    static let mine: [KnownFlight] = [
        KnownFlight(id: UUID(), ident: "AF84", origin: "LFPG", destination: "KSFO", date: now.addingTimeInterval(-86_400 * 400),
                    followed: false, airline: "AFR", aircraft: "B77W", registration: "F-GSQA", seat: "24A", bookingCode: "X7K2PQ"),
        KnownFlight(id: UUID(), ident: "UA1527", origin: "KSFO", destination: "KAUS", date: now.addingTimeInterval(-86_400 * 30),
                    followed: false, airline: "UAL", aircraft: "B739"),
        KnownFlight(id: UUID(), ident: "JL46", origin: "RJTT", destination: "LFPG", date: now.addingTimeInterval(86_400), followed: true,
                    airline: "JAL", aircraft: "A35K"),
    ]

    @Test(arguments: [("austin", "UA1527"), ("japan", "JL46"), ("japon", "JL46"), ("tokyo", "JL46"), ("f-gsqa", "AF84"), ("24a", "AF84"),
                      ("x7k2pq", "AF84"), ("united", "UA1527"), ("boeing 777", "AF84"), ("san francisco", "UA1527"), ("2025", "AF84")])
    func theFieldFindsTheUsersOwnFlights(_ text: String, _ ident: String) {
        let rows = Self.suggester.suggest(text, known: Self.mine).items(.mine)
        #expect(rows.first.map { if case .mine(let k) = $0 { k.ident } else { "" } } == ident, "\(text)")
    }

    /// They sit last, are not counted and never answer the return key.
    @Test func theUsersOwnFlightsStayUnderTheSearch() {
        let s = Self.suggester.suggest("tokyo", known: Self.mine)
        #expect(s.groups.last?.kind == .mine)
        #expect(s.top == .airport(Self.suggester.airport(code: "HND")!))
        #expect(s.count == s.all.count - s.items(.mine).count)
        // A flight number searches; its own flight is offered above with its route.
        #expect(Self.suggester.suggest("af 84", known: Self.mine).items(.mine).isEmpty)
    }
}
