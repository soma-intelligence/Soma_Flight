import Foundation

/// A flight the user already knows: one they follow or one in their Passport. Search suggests these
/// as they type a flight number ("AF 8" offers AF 83, AF 84 and AF 85 from the history), and finds them
/// by anything they carry: a city, a country, an airline, an aircraft, a seat, a booking code, a year.
public struct KnownFlight: Sendable, Hashable {
    /// The followed flight's or the past flight's own id, to open it; nil when it cannot be opened.
    public var id: UUID?
    /// As stored: "AF84".
    public var ident: String
    /// ICAO codes.
    public var origin: String
    public var destination: String
    /// When it flew or flies; the newest of the same flight is kept.
    public var date: Date?
    public var followed: Bool
    /// The operator as stored (a code or a name).
    public var airline: String?
    /// "B789".
    public var aircraft: String?
    /// The tail number, "F-HRBA".
    public var registration: String?
    public var seat: String?
    public var bookingCode: String?

    public init(id: UUID? = nil, ident: String, origin: String, destination: String, date: Date?, followed: Bool,
                airline: String? = nil, aircraft: String? = nil, registration: String? = nil, seat: String? = nil,
                bookingCode: String? = nil) {
        self.id = id; self.ident = ident; self.origin = origin; self.destination = destination; self.date = date
        self.followed = followed; self.airline = airline; self.aircraft = aircraft; self.registration = registration
        self.seat = seat; self.bookingCode = bookingCode
    }

    public init(_ f: Flight) {
        self.init(id: f.id, ident: f.ident, origin: f.originIcao, destination: f.destinationIcao,
                  date: f.scheduledOut, followed: true, airline: f.operator, aircraft: f.aircraftType,
                  registration: f.registration)
    }

    public init(_ f: PastFlight) {
        self.init(id: f.id, ident: f.ident, origin: f.originIcao, destination: f.destinationIcao, date: f.date, followed: false,
                  airline: f.airline, aircraft: f.aircraftType, registration: f.registration, seat: f.seat,
                  bookingCode: f.bookingCode)
    }

    /// The followed flights, then the Passport's.
    public static func list(followed: [Flight], past: [PastFlight]) -> [KnownFlight] {
        followed.map(KnownFlight.init) + past.filter { !$0.ident.isEmpty }.map(KnownFlight.init)
    }
}

/// One row the search field offers while the user types.
public enum SearchSuggestion: Sendable, Hashable, Identifiable {
    /// Look this flight number up; `known` is the followed or past flight it came from, nil for what
    /// the user typed.
    case flight(ident: String, known: KnownFlight?)
    /// Fills the airline's code, ready for the number.
    case airline(Airline)
    /// Fills the airport's code, ready for "Flights from" or a destination.
    case airport(Airport)
    /// Opens the airport's board.
    case board(Airport)
    /// The origin's departures to the destination today.
    case route(Airport, Airport)
    /// One of the user's own flights: opens it.
    case mine(KnownFlight)
    /// A past search, run again.
    case recent(String)

    public var id: String {
        switch self {
        case .flight(let ident, let k): "flight:\(ident):\(k.map { "\($0.origin)-\($0.destination)" } ?? "typed")"
        case .airline(let a): "airline:\(a.id)"
        case .airport(let a): "airport:\(a.id)"
        case .board(let a): "board:\(a.id)"
        case .route(let o, let d): "route:\(o.id)-\(d.id)"
        case .mine(let k): "mine:\(k.id?.uuidString ?? "\(k.ident) \(k.origin)-\(k.destination) \(k.date?.timeIntervalSince1970 ?? 0)")"
        case .recent(let q): "recent:\(q)"
        }
    }

    /// What the field reads once this row is picked: an airline's or airport's code and a space (the
    /// keyboard stays up for the rest), a flight number, a route as two codes. nil for the board and the
    /// user's own flights, which open a screen instead.
    public var fill: String? {
        switch self {
        case .flight(let ident, _): ident
        case .airline(let a): "\(a.iata ?? a.id) "
        case .airport(let a): "\(a.iata ?? a.id) "
        case .board, .mine: nil
        case .route(let o, let d): "\(o.iata ?? o.id) \(d.iata ?? d.id)"
        case .recent(let q): q
        }
    }

    /// True when picking it runs a search (the field holds a whole query, not the start of one).
    public var searches: Bool {
        switch self {
        case .flight, .route, .recent: true
        case .airline, .airport, .board, .mine: false
        }
    }
}

/// The suggestions for one text, in groups like the reference's Add Flight list.
public struct SearchSuggestions: Sendable, Equatable {
    public enum Kind: String, Sendable, CaseIterable {
        case flights, airlines, airports, routes, mine, recent

        public var title: String {
            switch self {
            case .flights: "Flights"
            case .airlines: "Airlines"
            case .airports: "Airports and cities"
            case .routes: "Routes"
            case .mine: "My flights"
            case .recent: "Recent searches"
            }
        }

        /// At most this many rows per group.
        var limit: Int {
            switch self {
            case .flights: 5
            case .airlines: 4
            case .airports: 6
            case .routes: 4
            case .mine, .recent: 3
            }
        }

        /// Beside the count: the user's own flights sit under what the search offers, and recent searches
        /// show only with the field empty.
        var isExtra: Bool { self == .mine || self == .recent }
    }

    public struct Group: Sendable, Equatable, Identifiable {
        public var kind: Kind
        public var items: [SearchSuggestion]
        public var id: Kind { kind }
    }

    public var groups: [Group]
    /// The words before the one these rows complete, as typed: "Air France " when "Air France par" offers
    /// Paris. A picked row takes the place of what follows them only.
    public var head = ""
    /// Where the routes leave from when a city of several airports was typed: "Paris" keeps CDG and Orly.
    public var origins: [Airport] = []

    public static let empty = SearchSuggestions(groups: [])

    public init(groups: [Group], head: String = "", origins: [Airport] = []) {
        self.groups = groups; self.head = head; self.origins = origins
    }

    /// At most this many rows in all, whatever the groups: a short list the eye takes in at once.
    public static let maxRows = 5

    /// What the return key picks: never one of the user's own flights, which would leave the search.
    public var top: SearchSuggestion? { groups.first { !$0.kind.isExtra || $0.kind == .recent }?.items.first }
    public var all: [SearchSuggestion] { groups.flatMap(\.items) }
    public var count: Int { groups.reduce(0) { $0 + ($1.kind == .mine ? 0 : $1.items.count) } }
    public var isEmpty: Bool { groups.isEmpty }

    public func items(_ kind: Kind) -> [SearchSuggestion] { groups.first { $0.kind == kind }?.items ?? [] }

    /// The same list with only the rows `keep` wants.
    func filter(_ keep: (SearchSuggestion) -> Bool) -> SearchSuggestions {
        var s = self
        s.groups = groups.compactMap { g in
            let items = g.items.filter(keep)
            return items.isEmpty ? nil : Group(kind: g.kind, items: items)
        }
        return s
    }

    /// The field's text once `s` is picked: the head as typed, then what the row stands for. A route from a
    /// city of several airports keeps the city, so Paris to Nice still asks Orly.
    public func text(picking s: SearchSuggestion) -> String? {
        guard let fill = s.fill else { return nil }
        if case .route(_, let d) = s, origins.count > 1, !head.isEmpty { return "\(head) \(d.iata ?? d.id)" }
        if case .route = s { return fill }
        if case .recent = s { return fill }
        return head.isEmpty ? fill : "\(head) \(fill)"
    }
}

/// Ranks what the field should offer for a text, on the device and without the network: flight numbers
/// (the one typed, then the user's followed and past flights), airlines (by code, name or callsign),
/// airports and cities (by code, city, name, or any name of the place book), routes ("CDG SFO", "Paris to
/// San Francisco", "paris nic"), the user's own flights and recent searches. Names forgive accents ("Zurich"
/// finds Zürich) and, from four letters, a typo or two.
///
/// Built once over the bundled lists (folding 4,000 names is the slow part): names are looked up by hash,
/// their beginnings by halving a sorted list, so a keystroke reads only what matches. `suggest` is pure.
public struct SearchSuggester: Sendable {
    struct AirportEntry: Sendable {
        var airport: Airport
        var words: [String]
        /// Large airports first, the busiest of them ahead, those with no IATA code (strips and heliports) last.
        var boost: Int
        var size: AirportSize
    }

    struct AirlineEntry: Sendable {
        var airline: Airline
        var words: [String]
        /// Orders airlines that match equally well: the ones most people fly, then those with an IATA code.
        var rank: Int
    }

    /// A name the place book reads.
    struct Place: Sendable {
        var kind: PlaceBook.Kind
        var title: PlaceTitle
        var airports: [Airport]
        /// ISO 3166, for a country.
        var country: String?
        /// An island, a region or a country: "la" before it is an article, never Los Angeles.
        var isBroad: Bool { kind == .area || kind == .country }
    }

    let airports: [AirportEntry]
    let airlines: [AirlineEntry]
    private let airportByCode: [String: Airport]
    /// Indices into `airlines`, by IATA and ICAO code.
    private let airlineByCode: [String: Int]
    private let airportIndex: [String: Int]

    // Exact names.
    /// Indices into `airports` by folded city, and by each word of the city, the name, the IATA code and
    /// the city's other names.
    private let airportsByCity: [String: [Int]]
    private let airportsByWord: [String: [Int]]
    private let places: [Place]
    private let placeByName: [String: Int]
    /// The city an airport stands for when the list names its suburb ("Ferno" is Milan).
    private let cityNames: [String: String]
    /// The words of a city's other names, by its airports ("milano" for Malpensa).
    private let otherWords: [String: [String]]
    private let airlineByName: [String: Int]
    /// Names without a generic tail ("delta" for Delta Air Lines) and nicknames ("swiss").
    private let airlineByShort: [String: Int]
    /// Both, with the spaces taken out ("airfrance").
    private let airlineGlued: [String: Int]

    // Beginnings of names.
    private let cityPrefixes: PrefixIndex
    private let namePrefixes: PrefixIndex
    private let wordPrefixes: PrefixIndex
    private let codePrefixes: PrefixIndex
    private let placePrefixes: PrefixIndex
    private let airlinePrefixes: PrefixIndex
    private let airlineWordPrefixes: PrefixIndex
    private let callsignPrefixes: PrefixIndex

    // Misspelt names.
    /// Ids are indices into `typoTargets`.
    private let typoNames: TypoIndex
    private let typoTargets: [TypoTarget]
    /// The words of airports worth a typo, ids into `airports`.
    private let airportTypos: TypoIndex
    private let airlineTypos: TypoIndex

    /// What a misspelt whole name stands for.
    private struct TypoTarget: Sendable {
        enum Kind: Sendable { case city(String), place(Int), airline(Int) }
        var kind: Kind
        /// 3 for a large airport's city or a country, down to 0: the likelier wins, and short or far
        /// misspellings only reach the likely ones.
        var weight: Int
    }

    init(airports: [Airport], airlines: [Airline], sizes: AirportSizes = .bundled, book: PlaceBook = .bundled(),
         locales: [Locale] = PlaceBook.countryLocales()) {
        let busy = Dictionary(book.busy.enumerated().map { ($1, $0) }) { a, _ in a }
        let carriers = Dictionary(book.carriers.enumerated().map { ($1, $0) }) { a, _ in a }

        var codes: [String: Airport] = [:]
        for a in airports { codes[a.id.uppercased()] = a }
        for a in airports { if let i = a.iata?.uppercased(), codes[i] == nil { codes[i] = a } }
        airportByCode = codes

        // The place book: names to places, then each city's other names as words of its airports.
        var places: [Place] = [], named: [String: Int] = [:], cities: [String: String] = [:], main: Set<String> = []
        var otherWords: [String: [String]] = [:]
        func add(_ kind: PlaceBook.Kind, _ title: PlaceTitle, _ found: [Airport], names: [String], country: String? = nil) {
            guard !found.isEmpty else { return }
            places.append(Place(kind: kind, title: title, airports: found, country: country))
            for n in names where !n.isEmpty && named[n] == nil { named[n] = places.count - 1 }
        }
        let listed = Dictionary(grouping: airports) { $0.country }
        var countries: Set<String> = []
        func addCountry(_ code: String, _ found: [Airport], aliases: [String]) {
            countries.insert(code)
            add(.country, .country(code), found, names: aliases + PlaceBook.countryNames(code, locales: locales), country: code)
        }
        for p in book.places where p.kind != .country {
            let found = p.codes.compactMap { codes[$0] }
            let names = [SearchText.fold(p.name)] + p.aliases.map(SearchText.fold)
            add(p.kind, .name(p.name), found, names: names)
            if p.kind == .city {
                for a in found {
                    // The city it is the main airport of, the first one written: "Milan", not "Milan Malpensa".
                    let first = found.first?.id == a.id && main.insert(a.id).inserted
                    if cities[a.id] == nil || first { cities[a.id] = p.name }
                    otherWords[a.id, default: []] += names.flatMap { SearchText.words($0).map(String.init) }
                }
            }
        }
        // Areas of one airport name it when no city does ("Kuta" is Bali).
        for p in book.places where p.kind == .area && p.codes.count == 1 {
            if let a = codes[p.codes[0]], cities[a.id] == nil { cities[a.id] = p.name }
        }
        for p in book.places where p.kind == .country {
            addCountry(p.name, p.codes.compactMap { codes[$0] }, aliases: p.aliases.map(SearchText.fold))
        }
        // The countries the book leaves out: their large airports, else the medium ones.
        for (code, all) in listed.sorted(by: { $0.key < $1.key }) where !countries.contains(code) && code.count == 2 {
            let served = all.filter { $0.iata != nil }
            let large = served.filter { sizes.size($0.id) == .large }
            let kept = large.isEmpty ? served.filter { sizes.size($0.id) == .medium } : large
            addCountry(code, Array((kept.isEmpty ? served : kept).prefix(4)), aliases: [])
        }
        self.places = places; placeByName = named; cityNames = cities; self.otherWords = otherWords

        // Airports.
        var entries: [AirportEntry] = [], cityKeys: [String] = [], nameKeys: [String] = []
        entries.reserveCapacity(airports.count)
        var byCity: [String: [Int]] = [:], byWord: [String: [Int]] = [:], index: [String: Int] = [:]
        for (i, a) in airports.enumerated() {
            let city = SearchText.fold(a.city), name = SearchText.fold(a.name)
            let size = sizes.size(a.id)
            let rank = a.iata.flatMap { busy[$0] }
            let boost = (size == .large ? 60 : size == .medium ? 20 : 0) - (a.iata == nil ? 40 : 0)
                + (rank.map { 19 - $0 * 18 / max(1, book.busy.count) } ?? 0)
            var words: [String] = []
            for w in SearchText.words(city) + SearchText.words(name) where !words.contains(where: { $0 == w }) { words.append(String(w)) }
            for w in otherWords[a.id] ?? [] where !words.contains(w) { words.append(w) }
            index[a.id] = i
            cityKeys.append(city); nameKeys.append(name)
            if !city.isEmpty { byCity[city, default: []].append(i) }
            for w in words { byWord[w, default: []].append(i) }
            if let code = a.iata?.lowercased(), !words.contains(code) { byWord[code, default: []].append(i) }
            entries.append(AirportEntry(airport: a, words: words, boost: boost, size: size))
        }
        self.airports = entries; airportsByCity = byCity; airportsByWord = byWord; airportIndex = index
        cityPrefixes = PrefixIndex(cityKeys.enumerated().map { ($1, $0) })
        namePrefixes = PrefixIndex(nameKeys.enumerated().map { ($1, $0) })
        wordPrefixes = PrefixIndex(entries.enumerated().flatMap { i, e in e.words.map { ($0, i) } })
        codePrefixes = PrefixIndex(entries.enumerated().compactMap { i, e in e.airport.iata.map { ($0.lowercased(), i) } })
        placePrefixes = PrefixIndex(named.map { ($0.key, $0.value) })

        // Airlines.
        var lines: [String: Int] = [:]
        for (i, a) in airlines.enumerated() { lines[a.id.uppercased()] = i }
        let byICAO = lines
        for (i, a) in airlines.enumerated() { if let c = a.iata?.uppercased(), lines[c] == nil { lines[c] = i } }
        airlineByCode = lines
        var flown: [AirlineEntry] = [], full: [String: Int] = [:], short: [String: Int] = [:], glued: [String: Int] = [:]
        var lineKeys: [(String, Int)] = [], lineWords: [(String, Int)] = [], calls: [(String, Int)] = []
        for (i, a) in airlines.enumerated() {
            let name = SearchText.fold(a.name), words = SearchText.words(name).map(String.init)
            let rank = a.iata.flatMap { carriers[$0] } ?? (a.alliance != nil ? 500 : a.iata != nil ? 600 : 900)
            flown.append(AirlineEntry(airline: a, words: words, rank: rank))
            // Of two airlines with one name, the one people fly.
            if full[name].map({ flown[$0].rank > rank }) ?? true { full[name] = i }
            if let tail = Self.airlineTails.first(where: { name.hasSuffix($0) && name.count > $0.count }) {
                let s = String(name.dropLast(tail.count))
                if short[s].map({ flown[$0].rank > rank }) ?? true { short[s] = i }
            }
            lineKeys.append((name, i))
            lineWords += words.map { ($0, i) }
            if let c = a.callsign { calls.append((SearchText.fold(c), i)) }
        }
        for (icao, aliases) in book.airlines {
            guard let i = byICAO[icao] else { continue }
            for alias in aliases { short[SearchText.fold(alias)] = i; lineKeys.append((SearchText.fold(alias), i)) }
        }
        for (name, i) in Array(short) + Array(full) where name.contains(" ") { glued[name.filter { $0 != " " }] = i }
        self.airlines = flown; airlineByName = full; airlineByShort = short; airlineGlued = glued
        airlinePrefixes = PrefixIndex(lineKeys.map { ($0.0, $0.1) })
        airlineWordPrefixes = PrefixIndex(lineWords.map { ($0.0, $0.1) })
        callsignPrefixes = PrefixIndex(calls.map { ($0.0, $0.1) })

        // Typos.
        var typos = TypoIndex(), targets: [TypoTarget] = [], words = TypoIndex(), lineTypos = TypoIndex()
        for (city, ids) in byCity {
            let best = ids.map { entries[$0] }.filter { $0.airport.iata != nil && $0.size != .small }.max { $0.boost < $1.boost }
            guard let best else { continue }
            typos.add(city, id: targets.count)
            targets.append(TypoTarget(kind: .city(city), weight: best.size == .large ? (best.boost > 60 ? 3 : 2) : 1))
        }
        for (name, p) in named where name.count >= 4 {
            typos.add(name, id: targets.count)
            targets.append(TypoTarget(kind: .place(p), weight: places[p].kind == .area ? 2 : 3))
        }
        for (name, i) in Array(short) + Array(full) where name.count >= 5 && flown[i].airline.iata != nil {
            typos.add(name, id: targets.count)
            targets.append(TypoTarget(kind: .airline(i), weight: flown[i].rank < 500 ? 3 : 0))
        }
        for (i, e) in entries.enumerated() where e.airport.iata != nil && e.size != .small {
            for w in e.words where w.count >= 4 { words.add(w, id: i) }
            for whole in Set([cityKeys[i], nameKeys[i]]) where whole.contains(" ") { words.add(whole, id: i) }
        }
        for (i, e) in flown.enumerated() where e.airline.iata != nil {
            for w in e.words where w.count >= 4 { lineTypos.add(w, id: i) }
            lineTypos.add(SearchText.fold(e.airline.name), id: i)
        }
        typoNames = typos; typoTargets = targets; airportTypos = words; airlineTypos = lineTypos
    }

    /// Over the bundled airports and airlines, built once per process.
    public static func bundled() -> SearchSuggester { shared }
    private static let shared = SearchSuggester(airports: AirportDirectory.bundled().all,
                                                airlines: ReferenceData.bundled().airlines)

    // MARK: Suggest

    /// A row with its score: higher ranks first, and a group ranks by its best row.
    struct Scored {
        var kind: SearchSuggestions.Kind
        var item: SearchSuggestion
        var score: Int
        /// Breaks ties: smaller first.
        var tie: String
    }

    /// The groups for `text`. Empty for blank text (the screen shows Frequently Used then).
    /// - Parameters:
    ///   - known: followed and past flights, for flight numbers, an airport's usual destinations and the
    ///     user's own flights.
    ///   - recent: past searches, newest first.
    public func suggest(_ text: String, known: [KnownFlight] = [], recent: [String] = []) -> SearchSuggestions {
        suggest(text, index: KnownFlights(known, suggester: self), recent: recent)
    }

    /// The same over flights already indexed: the store indexes them once, not on every keystroke.
    func suggest(_ text: String, index known: KnownFlights, recent: [String] = []) -> SearchSuggestions {
        let q = SearchText.fold(text)
        guard !q.isEmpty else { return .empty }
        var rows = flights(text, known: known)
        var head = "", origins: [Airport] = []
        if q.utf8.contains(where: { (0x30...0x39).contains($0) }) {
            // A digit is a flight number, or an airport or airline whose name carries one: no routes, no typos.
            rows += airlineRows(q) + airportRows(q, known: known)
        } else {
            let split = split(text)
            head = split.head
            origins = split.origins
            if let origin = origins.first {
                if split.rest.isEmpty {
                    rows += departures(from: origins, known: known)
                } else if let here = narrowed(origins, by: split.rest) {
                    // "new york jfk", "cdg paris": one place said twice.
                    origins = here
                    rows += departures(from: here, known: known)
                } else {
                    rows += routeRows(from: origin, certain: split.certain, to: split.rest)
                    // "paris air f": the airline from Paris, under any route that fits better. "new york j": the
                    // whole text may also be one airport.
                    rows += airlineRows(split.rest, typos: false).map { var r = $0; r.score -= 20; return r }
                    rows += airportRows(q, known: known).filter { $0.score >= 650 }.map { var r = $0; r.score = min(r.score, 790); return r }
                }
            } else if !split.rest.isEmpty {
                rows += airlineRows(split.rest) + airportRows(split.rest, known: known)
            }
        }
        rows += mineRows(q, known: known)
        rows += recentRows(q, recent: recent)
        var s = Self.group(rows)
        s.head = head
        s.origins = origins
        return s
    }

    /// A query the screen may look up live, after a pause: a complete flight number, or a route whose
    /// two ends are certain (codes, or cities named in full). nil for anything else, which waits for
    /// the user to pick a row or press return.
    public func liveQuery(_ text: String, date: Date) -> FlightQuery? {
        switch FlightQuery.parse(text, date: date) {
        case .ident(let i, let d):
            return .ident(i, date: d)
        case .route(let o, let d, let day):
            guard let from = airportByCode[o], let to = airportByCode[d], from.id != to.id else { return nil }
            return .route(origin: from.id, destination: to.id, date: day)
        case .airport, nil:
            let split = split(text)
            guard split.certain, let o = split.origins.first, !split.rest.isEmpty,
                  let d = airportMatches(split.rest, limit: 1).first, d.score >= 900, d.entry.airport.id != o.id else { return nil }
            return .route(origin: o.id, destination: d.entry.airport.id, date: date)
        }
    }

    /// True when the last word may still grow into another place: "paris nan" is Nadi's code and the start
    /// of Nantes, so a pause there asks nothing yet.
    func mayGrow(_ text: String) -> Bool {
        guard let last = text.last, last.isLetter, last.isLowercase else { return false }
        let word = String(text.reversed().prefix { $0.isLetter }.reversed())
        // "22 nov" is a day, not the start of Novosibirsk.
        guard (2...3).contains(word.count), word.count < text.count, !DateWords.isDateWord(Substring(SearchText.fold(word))) else { return false }
        return isStart(ofOtherCity: SearchText.fold(word))
    }

    /// True when a code is also how the name of a large airport's city starts, its own city aside.
    private func isStart(ofOtherCity code: String) -> Bool {
        guard placeByName[code] == nil else { return false }
        let own = airportByCode[code.uppercased()].map { SearchText.fold(cityName($0)) }
        var starts = false
        cityPrefixes.forEach(startingWith: code) { i, city in
            if city != own, city.count > code.count, airports[i].size == .large, airports[i].airport.iata != nil { starts = true }
        }
        return starts && !(own?.hasPrefix(code) ?? false)
    }

    // MARK: Flights

    private func flights(_ text: String, known: KnownFlights) -> [Scored] {
        let q = SearchText.fold(text), words = SearchText.words(q)
        var typed = q.filter { $0 != " " }
        // Two numbers ("AF 84/85") are no longer one.
        if words.count(where: { $0.allSatisfy(\.isNumber) }) > 1 { return [] }
        if words.count > 1, FlightNumber(typed) == nil, let digits = words.last, digits.allSatisfy(\.isNumber) {
            // "air france 8" is AF 8.
            let name = words.dropLast()
            if let a = airline(folded: name.joined(separator: " "))?.airline { typed = (a.iata ?? a.id).lowercased() + digits }
            else if name.count > 1 { return [] }
        }
        guard typed.count >= 2, typed.count <= 8, typed.first?.isLetter == true || typed.dropFirst().first?.isLetter == true else { return [] }
        let parsed = FlightNumber(typed).map(\.ident)
        let hasDigit = typed.contains(where: \.isNumber)
        var rows: [Scored] = []
        var seen: Set<String> = []
        var exactKnown = false
        // The followed first, then the newest: the first of each ident and route stays.
        for (k, form) in known.numbered(typed) {
            let ident = SearchText.ident(k.ident)
            guard seen.insert("\(ident)|\(k.origin)|\(k.destination)").inserted else { continue }
            let exact = form == typed || ident == parsed
            exactKnown = exactKnown || exact
            // A number typed: its flights rank high. Only the airline's code: under the airline itself.
            let score = exact ? 1100 : hasDigit ? 950 : 870
            rows.append(Scored(kind: .flights, item: .flight(ident: ident, known: k), score: score + (k.followed ? 5 : 0),
                               tie: Self.identTie(k.ident)))
        }
        if let parsed, !exactKnown {
            // "AF 8" is more likely the start of a known AF 84 than a flight AF 8: the known come first.
            let score = rows.contains { $0.score >= 950 } ? 940 : 1100
            rows.append(Scored(kind: .flights, item: .flight(ident: parsed, known: nil), score: score, tie: ""))
        }
        return rows
    }

    /// A flight number in the forms it may be typed: as stored, and with the airline's other code
    /// ("AFR84" also reads "AF84").
    func identForms(_ ident: String) -> [String] {
        let id = SearchText.ident(ident)
        let code = String(id.prefix { $0.isLetter })
        let number = id.dropFirst(code.count)
        var forms = [id.lowercased()]
        if let a = airline(code: code) {
            for c in [a.iata, a.id].compactMap({ $0 }) where c != code { forms.append((c + number).lowercased()) }
        }
        return forms
    }

    /// The user's own flights the whole text finds. A flight number is left to the rows above, which
    /// search it.
    private func mineRows(_ q: String, known: KnownFlights) -> [Scored] {
        guard q.count > 2, FlightNumber(q.filter { $0 != " " }) == nil else { return [] }
        return known.matching(q, limit: SearchSuggestions.Kind.mine.limit).enumerated().map { rank, k in
            Scored(kind: .mine, item: .mine(k), score: 640 - rank, tie: "")
        }
    }

    /// "AF83" before "AF84" before "AF840".
    private static func identTie(_ ident: String) -> String {
        let id = SearchText.ident(ident)
        let code = id.prefix { !$0.isNumber }
        let digits = id.dropFirst(code.count)
        return "\(code)\(String(repeating: "0", count: max(0, 5 - digits.count)))\(digits)"
    }

    // MARK: Airlines

    private func airlineRows(_ q: String, typos: Bool = true) -> [Scored] {
        let single = !q.contains(" ")
        var best: [Int: Int] = [:]
        func offer(_ i: Int, _ score: Int) { if best[i].map({ $0 < score }) ?? true { best[i] = score } }
        if single, q.count <= 3, let i = airlineByCode[q.uppercased()] {
            offer(i, airlines[i].airline.iata?.lowercased() == q ? 1000 : 980)
        }
        if let i = airlineByName[q] ?? airlineByShort[q] ?? airlineGlued[q] { offer(i, 900) }
        airlinePrefixes.forEach(startingWith: q) { i, _ in offer(i, 850) }
        airlineWordPrefixes.forEach(startingWith: q) { i, _ in offer(i, 750) }
        callsignPrefixes.forEach(startingWith: q) { i, _ in offer(i, 700) }
        if !single {
            let words = SearchText.words(q).map(String.init)
            if let longest = words.max(by: { $0.count < $1.count }) {
                airlineWordPrefixes.forEach(startingWith: longest) { i, _ in
                    if best[i] == nil, words.allSatisfy({ w in airlines[i].words.contains { $0.hasPrefix(w) } }) { offer(i, 650) }
                }
            }
        }
        if typos, best.isEmpty {
            airlineTypos.matches(q, limit: Self.typoLimit(q), whole: false) { i, d in offer(i, 400 - 50 * d) }
        }
        return Self.top(best, SearchSuggestions.Kind.airlines.limit) { airlines[$0].rank }.map { i, score in
            Scored(kind: .airlines, item: .airline(airlines[i].airline), score: score,
                   tie: "\(1000 + airlines[i].rank)\(airlines[i].airline.name)")
        }
    }

    /// The `limit` best of `scores`, equal ones by `rank`, smaller first, then by index.
    private static func top(_ scores: [Int: Int], _ limit: Int, rank: (Int) -> Int) -> [(id: Int, score: Int)] {
        var kept: [(id: Int, score: Int, rank: Int)] = []
        for (id, score) in scores {
            let r = rank(id)
            func before(_ x: (id: Int, score: Int, rank: Int)) -> Bool { (-score, r, id) < (-x.score, x.rank, x.id) }
            if kept.count == limit, let last = kept.last, !before(last) { continue }
            kept.insert((id, score, r), at: kept.firstIndex(where: before) ?? kept.count)
            if kept.count > limit { kept.removeLast() }
        }
        return kept.map { ($0.id, $0.score) }
    }

    // MARK: Airports

    /// The `limit` best airports matching `q`, scored: the code, then the city or any name of it, then the
    /// airport's name, then typos, the user's own airports a step ahead.
    private func airportMatches(_ q: String, limit: Int, mine: Set<String> = []) -> [(entry: AirportEntry, score: Int)] {
        let single = !q.contains(" ")
        var best: [Int: Int] = [:]
        func offer(_ i: Int, _ score: Int) { if best[i].map({ $0 < score }) ?? true { best[i] = score } }
        // A name of the place book ranks its airports first, in its own order.
        if let p = placeByName[q] {
            for (rank, a) in places[p].airports.enumerated() { if let i = airportIndex[a.id] { offer(i, 1060 - rank - airports[i].boost) } }
        }
        if single, (3...4).contains(q.count), let a = airportByCode[q.uppercased()], let i = airportIndex[a.id] {
            // "bar" is Qionghai's code, and more likely Barcelona on its way.
            offer(i, airports[i].size != .large && isStart(ofOtherCity: q) ? 830 : a.iata?.lowercased() == q ? 1000 : 980)
        }
        for i in airportsByCity[q] ?? [] { offer(i, 900) }
        cityPrefixes.forEach(startingWith: q) { i, _ in offer(i, 800) }
        namePrefixes.forEach(startingWith: q) { i, _ in offer(i, 760) }
        if q.count > 1 {
            placePrefixes.forEach(startingWith: q) { p, _ in
                let place = places[p]
                for (rank, a) in place.airports.enumerated() {
                    if let i = airportIndex[a.id] { offer(i, (place.isBroad ? 745 : 800) - rank * 2 - (place.isBroad ? airports[i].boost : 0)) }
                }
            }
        }
        wordPrefixes.forEach(startingWith: q) { i, _ in offer(i, 700) }
        if !single {
            let words = SearchText.words(q).map(String.init)
            if let longest = words.max(by: { $0.count < $1.count }) {
                wordPrefixes.forEach(startingWith: longest) { i, _ in
                    if best[i] == nil, words.allSatisfy({ w in airports[i].airport.iata?.lowercased() == w || airports[i].words.contains { $0.hasPrefix(w) } }) {
                        offer(i, 650)
                    }
                }
            }
        } else if (2...3).contains(q.count) {
            codePrefixes.forEach(startingWith: q) { i, _ in offer(i, 500) }
        }
        if best.isEmpty {
            airportTypos.matches(q, limit: Self.typoLimit(q), whole: false) { i, d in offer(i, 400 - 50 * d) }
            typoNames.matches(q, limit: Self.typoLimit(q), whole: true) { t, d in
                guard case .place(let p) = typoTargets[t].kind else { return }
                for (rank, a) in places[p].airports.enumerated() { if let i = airportIndex[a.id] { offer(i, 420 - 50 * d - rank) } }
            }
        }
        for (i, score) in best { best[i] = score + airports[i].boost + (mine.contains(airports[i].airport.id) ? Self.knownAirportBoost : 0) }
        let ranked = Self.top(best, limit) { $0 }.map { (entry: airports[$0.id], score: $0.score) }
        guard let first = ranked.first, first.score >= 1000 else { return ranked }
        // "bali" typed in full is Bali, not Balikpapan; "porto" is Porto, and still Porto Alegre.
        if q.count > 3, placeByName[q] != nil {
            return ranked.filter {
                $0.score >= 900 || $0.score >= 800 && $0.entry.size != .small && SearchText.fold(cityName($0.entry.airport)).hasPrefix(q + " ")
            }
        }
        return ranked.filter { $0.score >= 900 || $0.score >= 800 && $0.entry.size != .small }
    }

    /// Typos are for names: none for text with a digit (a flight number) or under four letters.
    private static func typoLimit(_ q: String) -> Int {
        q.contains(where: \.isNumber) ? 0 : SearchText.allowedTypos(q.count)
    }

    /// Airports for a picker (Add Past Flight's origin and destination), best first: the code, the
    /// city, the name, then typos, large airports before small ones.
    public func airports(matching text: String, limit: Int) -> [Airport] {
        let q = SearchText.fold(text)
        guard !q.isEmpty else { return [] }
        return airportMatches(q, limit: limit).map(\.entry.airport)
    }

    /// Airports the user flew from or to rank this much higher.
    static let knownAirportBoost = 80

    private func airportRows(_ q: String, known: KnownFlights) -> [Scored] {
        let matches = airportMatches(q, limit: SearchSuggestions.Kind.airports.limit, mine: known.airports)
        var rows = matches.map { Scored(kind: .airports, item: .airport($0.entry.airport), score: $0.score, tie: $0.entry.airport.id) }
        // An airport named by its exact code also offers its board, right under it.
        if let first = matches.first, first.score >= 980 {
            rows.append(Scored(kind: .airports, item: .board(first.entry.airport), score: first.score - 1, tie: first.entry.airport.id))
        }
        return rows
    }

    // MARK: Routes

    /// What the text already names whole, and the words still being typed.
    private struct Split {
        /// As typed.
        var head = ""
        var origins: [Airport] = []
        /// Folded.
        var rest = ""
        /// The origin is a code or a whole name, not a guess at one.
        var certain = false
    }

    /// The text cut where a new name starts: around " to ", a dash or an arrow, after a code ("CDG san f"),
    /// or after a whole name when what follows cannot belong to it ("paris nic", "air france par"; "san
    /// francisco" and "new york" stay one).
    private func split(_ typed: String) -> Split {
        let text = typed.drop(while: \.isWhitespace), whole = SearchText.fold(typed)
        // "sao paulo", "new york city": one place, even when its first word is a city code.
        if hasSeparator(text), placeByName[whole] == nil, airportsByCity[whole] == nil {
            let lower = text.lowercased()
            for sep in [" to ", " vers ", "\u{2192}", ">", "-"] {
                guard let r = lower.range(of: sep) else { continue }
                let a = String(lower[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
                let b = SearchText.fold(String(lower[r.upperBound...]))
                // A dash splits only after a code ("CDG-SFO"): names carry dashes ("Dallas-Fort Worth").
                if a.isEmpty || (sep == "-" && !isAirportCode(a)) { continue }
                return origin(a, typed: String(text.prefix(a.count)), rest: b)
            }
            if lower.hasSuffix(" to") {
                let a = String(lower.dropLast(3)).trimmingCharacters(in: .whitespaces)
                return origin(a, typed: String(text.prefix(a.count)), rest: "")
            }
        }
        // "CDG " (an airport just picked) or "Paris ": where to from there.
        let tokens = text.split(whereSeparator: \.isWhitespace)
        if text.last?.isWhitespace == true, let o = wholePlace(whole) { return Split(head: tokens.joined(separator: " "), origins: o, certain: true) }
        guard tokens.count >= 2, !isStart(ofPlace: whole), misspelt(whole) == nil else { return Split(rest: whole) }
        for n in stride(from: min(4, tokens.count - 1), through: 1, by: -1) {
            let head = tokens[..<n].joined(separator: " "), p = SearchText.fold(head)
            let rest = SearchText.fold(tokens[n...].joined(separator: " "))
            guard !rest.isEmpty else { continue }
            if airlineByName[p] ?? (n > 1 || p.count > 3 ? airlineByShort[p] : nil) != nil, placeByName[p] == nil {
                return Split(head: head, rest: rest)
            }
            guard let o = wholePlace(p) else { continue }
            // "san fransi": a code only when the whole is not a misspelt name.
            if n == 1, placeByName[p] == nil, airportsByCity[p] == nil, misspells(whole) { break }
            return Split(head: head, origins: o, rest: rest, certain: true)
        }
        return Split(rest: whole)
    }

    /// True when the text is the misspelt start of an airport's city or name.
    private func misspells(_ q: String) -> Bool {
        var found = false
        airportTypos.matches(q, limit: Self.typoLimit(q), whole: false) { _, _ in found = true }
        return found
    }

    /// True when the text may hold " to ", a dash or an arrow: a scan of its bytes, before the search for each.
    private func hasSeparator(_ text: Substring) -> Bool {
        var last: UInt8 = 0
        for b in text.utf8 {
            if b == 0x2D || b == 0x3E || b == 0xE2 { return true }
            if last == 0x20, b | 0x20 == 0x74 || b | 0x20 == 0x76 { return true }
            last = b
        }
        return false
    }

    private func origin(_ a: String, typed: String, rest: String) -> Split {
        let q = SearchText.fold(a)
        if let o = wholePlace(q) { return Split(head: typed, origins: o, rest: rest, certain: true) }
        guard let best = airportMatches(q, limit: 1).first, best.score >= 650 else { return Split(rest: SearchText.fold(a + " " + rest)) }
        return Split(origins: [best.entry.airport], rest: rest, certain: best.score >= 900)
    }

    /// The airports of a code or a name typed in full.
    private func wholePlace(_ q: String) -> [Airport]? {
        if let p = placeByName[q] { return places[p].airports }
        if let ids = airportsByCity[q] { return cityAirports(ids) }
        return (3...4).contains(q.count) ? airportByCode[q.uppercased()].map { [$0] } : nil
    }

    /// True when a city, a place or an airline begins with `q`.
    private func isStart(ofPlace q: String) -> Bool {
        cityPrefixes.has(prefix: q) || placePrefixes.has(prefix: q) || airlinePrefixes.has(prefix: q)
    }

    private func isAirportCode(_ s: String) -> Bool {
        (3...4).contains(s.count) && s.allSatisfy(\.isLetter)
            && (airportByCode[s.uppercased()] != nil || placeByName[s.lowercased()] != nil)
    }

    /// An origin alone: its board, then where the user has flown from it.
    private func departures(from origins: [Airport], known: KnownFlights) -> [Scored] {
        let o = origins[0], from = Set(origins.map(\.id))
        var rows = [Scored(kind: .airports, item: .board(o), score: 1100, tie: "")]
        var seen = from
        for k in known.flights where from.contains(k.origin) && seen.insert(k.destination).inserted {
            guard let d = airportByCode[k.destination] else { continue }
            rows.append(Scored(kind: .routes, item: .route(airportByCode[k.origin] ?? o, d), score: 700, tie: d.id))
        }
        return rows
    }

    private func routeRows(from o: Airport, certain: Bool, to q: String) -> [Scored] {
        let home = cityName(o)
        return airportMatches(q, limit: SearchSuggestions.Kind.routes.limit + 2).filter { cityName($0.entry.airport) != home }
            .enumerated().map { rank, m in
                Scored(kind: .routes, item: .route(o, m.entry.airport),
                       score: (certain && m.score >= 900 ? 1050 : m.score >= 760 ? 850 : m.score >= 600 ? 780 : 500) + m.score / 100,
                       tie: String(rank))
            }
    }

    /// The airports `rest` keeps of `origins` when it names one of them, or their own city again; nil when it
    /// goes somewhere else.
    private func narrowed(_ origins: [Airport], by rest: String) -> [Airport]? {
        guard let named = wholePlace(rest) ?? place(folded: rest)?.airports else { return nil }
        let from = Set(origins.map(\.id)), at = Set(named.map(\.id))
        return at.isSubset(of: from) ? named : from.isSubset(of: at) ? origins : nil
    }

    // MARK: Lookups

    /// How a lookup read a name: through a typo, by a short form, or whole.
    enum NameMatch: Int, Comparable, Sendable {
        case typo, short, exact
        static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }

    /// Generic tails an airline is often named without.
    private static let airlineTails = [" air lines", " airlines", " airline", " airways"]

    /// The airline with this code (IATA or ICAO).
    func airline(code: String) -> Airline? { airlineByCode[code.uppercased()].map { airlines[$0].airline } }

    /// The airport with this code (IATA or ICAO).
    func airport(code: String) -> Airport? { airportByCode[code.uppercased()] }

    /// The airline named `phrase` in full ("air france"), by its name without a generic tail or a nickname
    /// ("delta", "swiss"), or within the typos `SearchText.allowedTypos` allows.
    func airline(named phrase: String) -> (airline: Airline, match: NameMatch)? {
        let q = SearchText.fold(phrase)
        guard !q.isEmpty else { return nil }
        if let hit = airline(folded: q) { return hit }
        guard case .airline(let i, _)? = misspelt(q) else { return nil }
        return (airlines[i].airline, .typo)
    }

    /// The same without typos, over text already folded.
    func airline(folded q: String) -> (airline: Airline, match: NameMatch)? {
        if let i = airlineByName[q] { return (airlines[i].airline, .exact) }
        if let i = airlineByShort[q] ?? airlineGlued[q] { return (airlines[i].airline, .short) }
        return nil
    }

    /// The airports a phrase names, and how the chip calls them.
    struct PlaceMatch: Sendable {
        var airports: [Airport]
        var match: NameMatch
        var title: PlaceTitle?
        /// ISO 3166, for a country.
        var country: String?
        var isBroad = false
        /// Every airport named is a large one.
        var isLarge = false
    }

    /// The airports `phrase` names: a city's ("paris" gives CDG and Orly, see `cityAirports`) or any place
    /// of the place book, one airport by the words of its name ("heathrow"), or a name within the typos
    /// allowed ("zurih").
    func airports(named phrase: String) -> (airports: [Airport], match: NameMatch)? {
        let q = SearchText.fold(phrase)
        guard !q.isEmpty else { return nil }
        if let p = place(folded: q) { return (p.airports, p.match) }
        guard case .place(let p, _)? = misspelt(q) else { return nil }
        return (p.airports, .typo)
    }

    /// The same without typos, over text already folded.
    func place(folded q: String) -> PlaceMatch? {
        if let i = placeByName[q] { return placeMatch(i, .exact) }
        if let ids = airportsByCity[q] { return cityMatch(ids, .exact) }
        let words = SearchText.words(q).map(String.init)
        guard q.count >= 4, words.contains(where: { !Self.genericAirportWords.contains($0) }) else { return nil }
        // One word is a word of the airport's name, never its code: a code is read as one.
        if words.count == 1, q.count == 3 { return nil }
        guard var ids = airportsByWord[words[0]] else { return nil }
        for w in words.dropFirst() where !ids.isEmpty {
            guard let more = airportsByWord[w].map(Set.init) else { return nil }
            ids = ids.filter(more.contains)
        }
        guard let first = ids.first else { return nil }
        let best = ids.dropFirst().reduce(first) { airports[$1].boost > airports[$0].boost ? $1 : $0 }
        return PlaceMatch(airports: [airports[best].airport], match: .short, isLarge: airports[best].size == .large)
    }

    private func placeMatch(_ i: Int, _ match: NameMatch) -> PlaceMatch {
        PlaceMatch(airports: places[i].airports, match: match, title: places[i].title, country: places[i].country,
                   isBroad: places[i].isBroad, isLarge: true)
    }

    private func cityMatch(_ ids: [Int], _ match: NameMatch) -> PlaceMatch {
        let found = cityAirports(ids)
        return PlaceMatch(airports: found, match: match,
                          isLarge: found.allSatisfy { airportIndex[$0.id].map { airports[$0].size == .large } ?? false })
    }

    enum Misspelt { case airline(Int, typos: Int), place(PlaceMatch, typos: Int) }

    /// The name `q` misspells, the closest first, then the likeliest. Four letters only reach the cities
    /// and airlines most people fly, and two typos only names worth guessing.
    func misspelt(_ q: String) -> Misspelt? {
        var best: (target: Int, d: Int)?
        let four = q.count == 4
        typoNames.matches(q, limit: Self.typoLimit(q), whole: true) { t, d in
            let weight = typoTargets[t].weight
            guard !four || weight >= 3, d < 2 || weight >= 2 else { return }
            if case .airline = typoTargets[t].kind, q.count < 5 { return }
            if let b = best, (d, -weight, t) >= (b.d, -typoTargets[b.target].weight, b.target) { return }
            best = (t, d)
        }
        guard let best else { return nil }
        switch typoTargets[best.target].kind {
        case .airline(let i): return .airline(i, typos: best.d)
        case .place(let p): return .place(placeMatch(p, .typo), typos: best.d)
        case .city(let c):
            // "newyork" is New York as the place book has it, Newark included.
            return .place(placeByName[c].map { placeMatch($0, .typo) } ?? cityMatch(airportsByCity[c] ?? [], .typo), typos: best.d)
        }
    }

    func airline(at index: Int) -> Airline { airlines[index].airline }

    /// True when `q` is the whole name of a place, a city or an airline.
    func isWholeName(_ q: String) -> Bool {
        placeByName[q] != nil || airportsByCity[q] != nil || airlineByName[q] != nil || airlineByShort[q] != nil
    }

    /// The same, or a word of an airport's name.
    func isName(_ q: String) -> Bool { isWholeName(q) || airportsByWord[q] != nil }

    /// The words of the other names of an airport's city.
    func otherNames(of a: Airport) -> [String] { otherWords[a.id] ?? [] }

    /// Two airport codes typed as one word ("sfocdg"), when no name starts that way.
    func gluedCodes(_ w: String) -> (Airport, Airport)? {
        guard w.utf8.count == 6, w.utf8.allSatisfy({ (0x61...0x7A).contains($0) }),
              let a = airportByCode[w.prefix(3).uppercased()], let b = airportByCode[w.suffix(3).uppercased()], a.id != b.id,
              let i = airportIndex[a.id], let k = airportIndex[b.id], airports[i].size != .small, airports[k].size != .small,
              !isStart(ofPlace: w), !wordPrefixes.has(prefix: w) else { return nil }
        return (a, b)
    }

    /// The city travellers name for an airport: "Milan" for Malpensa, which stands in Ferno.
    func cityName(_ a: Airport) -> String { cityNames[a.id] ?? a.city }

    /// Words that name no airport on their own.
    private static let genericAirportWords: Set<String> = [
        "airport", "international", "intl", "regional", "municipal", "airfield", "field", "aeroport", "aeropuerto",
        "air", "base", "heliport", "county", "city", "san", "saint", "new", "the", "de", "la", "santa", "north", "south",
        "east", "west", "island", "islands", "national", "domestic", "park", "lake", "valley", "port", "fort", "point",
        "bay", "beach", "river", "mount", "general", "metropolitan", "memorial", "executive", "central", "terminal",
    ]

    /// A city's airports: those that are not small, in the country of its largest (London is not also
    /// London, Ontario), large first, the busiest ahead; the largest alone when every one is small.
    private func cityAirports(_ ids: [Int]) -> [Airport] {
        let entries = ids.map { airports[$0] }
        guard let top = entries.max(by: { ($0.boost, $1.airport.id) < ($1.boost, $0.airport.id) }) else { return [] }
        let kept = entries.filter { $0.size != .small && $0.airport.country == top.airport.country }
        guard !kept.isEmpty else { return [top.airport] }
        return kept.sorted { (-$0.boost, $0.airport.id) < (-$1.boost, $1.airport.id) }.map(\.airport)
    }

    // MARK: Recent

    private func recentRows(_ q: String, recent: [String]) -> [Scored] {
        let ident = SearchText.ident(q)
        return recent.enumerated().compactMap { i, r in
            let f = SearchText.fold(r)
            guard f.hasPrefix(q) || (!ident.isEmpty && SearchText.ident(r).hasPrefix(ident)) else { return nil }
            return Scored(kind: .recent, item: .recent(r), score: 720 - i, tie: "")
        }
    }

    // MARK: Grouping

    /// Rows ranked within their group, capped, the same row once (its best score), groups by their best row.
    static func group(_ rows: [Scored]) -> SearchSuggestions {
        var best: [String: Scored] = [:]
        for r in rows {
            let id = r.item.id
            if let old = best[id], old.score >= r.score { continue }
            best[id] = r
        }
        var groups: [(kind: SearchSuggestions.Kind, rows: [Scored])] = []
        for kind in SearchSuggestions.Kind.allCases {
            let mine = best.values.filter { $0.kind == kind }
                .sorted { ($1.score, $0.tie, $0.item.id) < ($0.score, $1.tie, $1.item.id) }
            if !mine.isEmpty { groups.append((kind, Array(mine.prefix(kind.limit)))) }
        }
        // Only the best rows overall stay, `maxRows` at most; the user's own flights and recent searches
        // are not counted.
        let kept = Set(groups.flatMap(\.rows).filter { !$0.kind.isExtra }.sorted { ($1.score, $0.item.id) < ($0.score, $1.item.id) }
            .prefix(SearchSuggestions.maxRows).map(\.item.id))
        groups = groups.compactMap { g in
            let rows = g.rows.filter { g.kind.isExtra || kept.contains($0.item.id) }
            return rows.isEmpty ? nil : (g.kind, rows)
        }
        let order = SearchSuggestions.Kind.allCases
        groups.sort {
            // The user's own flights always sit last: they are not what the field adds.
            if ($0.kind == .mine) != ($1.kind == .mine) { return $1.kind == .mine }
            let a = $0.rows[0].score, b = $1.rows[0].score
            return a != b ? a > b : order.firstIndex(of: $0.kind)! < order.firstIndex(of: $1.kind)!
        }
        return SearchSuggestions(groups: groups.map { .init(kind: $0.kind, items: $0.rows.map(\.item)) })
    }
}

/// A flight number as typed: a two or three character airline code and one to four digits, glued. Leading
/// zeros go ("AF0084" is AF84).
struct FlightNumber {
    var code: String
    var number: String
    var ident: String { code + number }

    /// `w` is folded.
    init?(_ w: some StringProtocol) {
        let b = Array(w.utf8)
        guard (3...7).contains(b.count) else { return nil }
        func letter(_ x: UInt8) -> Bool { (0x61...0x7A).contains(x) }
        func digit(_ x: UInt8) -> Bool { (0x30...0x39).contains(x) }
        let n = b.count > 3 && letter(b[0]) && letter(b[1]) && letter(b[2]) ? 3 : 2
        guard n == 3 || (letter(b[0]) || letter(b[1])) && (letter(b[0]) || digit(b[0])) && (letter(b[1]) || digit(b[1])) else { return nil }
        let digits = b[n...]
        guard (1...4).contains(digits.count), digits.allSatisfy(digit) else { return nil }
        let number = digits.drop { $0 == 0x30 }
        guard !number.isEmpty else { return nil }
        self.code = String(decoding: b[..<n], as: UTF8.self).uppercased()
        self.number = String(decoding: number, as: UTF8.self)
    }

    init?(code: some StringProtocol, number: some StringProtocol) { self.init(String(code) + String(number)) }
}
