import Foundation
import FlightImportKit

/// The user's followed and past flights, indexed once so each keystroke finds them by anything they
/// carry: flight number, city, country, airline, aircraft, tail number, seat, booking code, month, year.
/// Nothing leaves the device.
struct KnownFlights: Sendable {
    /// The followed first, then the newest.
    let flights: [KnownFlight]
    /// ICAO codes flown from or to.
    let airports: Set<String>
    private let words: PrefixIndex
    /// Flight numbers in either of the airline's codes, lower case.
    private let numbers: PrefixIndex

    static let empty = KnownFlights([], suggester: nil)

    init(_ known: [KnownFlight], suggester: SearchSuggester?) {
        flights = known.sorted {
            ($0.followed ? 0 : 1, -($0.date?.timeIntervalSince1970 ?? 0)) < ($1.followed ? 0 : 1, -($1.date?.timeIntervalSince1970 ?? 0))
        }
        airports = Set(known.flatMap { [$0.origin, $0.destination] })
        guard let suggester, !known.isEmpty else { words = PrefixIndex([]); numbers = PrefixIndex([]); return }
        numbers = PrefixIndex(flights.enumerated().flatMap { i, f in suggester.identForms(f.ident).map { ($0, i) } })
        var pairs: [(key: String, id: Int)] = []
        var places: [String: [String]] = [:]
        let locales = PlaceBook.countryLocales()
        for (i, f) in flights.enumerated() where f.id != nil {
            var w: Set<String> = []
            for code in [f.origin, f.destination] {
                if places[code] == nil { places[code] = Self.words(ofAirport: code, suggester, locales) }
                w.formUnion(places[code] ?? [])
            }
            w.formUnion(Self.words(ofFlight: f, suggester))
            pairs += w.map { ($0, i) }
        }
        words = PrefixIndex(pairs)
    }

    private static func words(ofAirport code: String, _ suggester: SearchSuggester, _ locales: [Locale]) -> [String] {
        guard let a = suggester.airport(code: code) else { return [code.lowercased()] }
        let names = [a.city, suggester.cityName(a), a.name].map(SearchText.fold) + PlaceBook.countryNames(a.country, locales: locales)
        return names.flatMap { SearchText.words($0).map(String.init) }.filter { $0.count > 2 } + suggester.otherNames(of: a)
            + [a.id.lowercased(), a.iata?.lowercased()].compactMap { $0 }
    }

    private static func words(ofFlight f: KnownFlight, _ suggester: SearchSuggester) -> [String] {
        var out: [String] = []
        let ident = SearchText.fold(f.ident).filter { $0 != " " }
        if !ident.isEmpty { out += [ident, String(ident.drop { !$0.isNumber })] }
        let code = FlightNumber(ident)?.code
        if let line = f.airline.flatMap({ suggester.airline(code: $0) ?? suggester.airline(named: $0)?.airline })
            ?? code.flatMap({ suggester.airline(code: $0) }) {
            out += SearchText.words(SearchText.fold(line.name)).map(String.init) + [line.id.lowercased(), line.iata?.lowercased()].compactMap { $0 }
        }
        for s in [f.registration, f.seat, f.bookingCode] {
            if let s { out.append(SearchText.fold(s).filter { $0 != " " }) }
        }
        if let type = f.aircraft {
            out.append(type.lowercased())
            if let t = ReferenceData.bundled().type(type) {
                out += SearchText.words(SearchText.fold("\(t.manufacturer) \(t.family) \(t.name)")).map(String.init)
            }
        }
        if let d = f.date {
            let day = LocalDay(d, in: suggester.airport(code: f.origin).flatMap { TimeZone(identifier: $0.tz) } ?? .gmt)
            out += [String(day.year)] + DateWords.names(ofMonth: day.month)
        }
        return out.filter { !$0.isEmpty }
    }

    /// The flights every word of `q` finds, at most `limit`: upcoming ones first, then the newest.
    func matching(_ q: String, limit: Int) -> [KnownFlight] {
        guard q.count >= 2 else { return [] }
        // "F-GSQA", "24 A": written in two pieces, kept as one word.
        if q.contains(" ") {
            let glued = q.filter { $0 != " " }
            var whole: Set<Int> = []
            words.forEach(startingWith: glued) { i, key in if key.count == glued.count { whole.insert(i) } }
            if !whole.isEmpty { return whole.sorted().prefix(limit).map { flights[$0] } }
        }
        var kept: Set<Int>?
        for w in SearchText.words(q) where !Self.connectors.contains(w) {
            var found: Set<Int> = []
            // One or two letters are a code or a seat, never the start of a name.
            words.forEach(startingWith: String(w)) { i, key in if w.count > 2 || key.count == w.count { found.insert(i) } }
            kept = kept.map { $0.intersection(found) } ?? found
            if kept?.isEmpty == true { return [] }
        }
        return (kept ?? []).sorted().prefix(limit).map { flights[$0] }
    }

    /// Flights whose number starts with `typed` (folded, no spaces) in either of the airline's codes, in the
    /// order of `flights`, with the form that matched.
    func numbered(_ typed: String) -> [(flight: KnownFlight, form: String)] {
        var found: [Int: String] = [:]
        numbers.forEach(startingWith: typed) { i, form in if found[i].map({ form.count < $0.count }) ?? true { found[i] = form } }
        return found.sorted { $0.key < $1.key }.map { (flights[$0.key], $0.value) }
    }

    private static let connectors: Set<Substring> = ["to", "from", "vol", "vols", "flight", "flights", "de", "a", "vers", "mon", "mes", "my", "the", "le", "la", "en", "in"]
}
