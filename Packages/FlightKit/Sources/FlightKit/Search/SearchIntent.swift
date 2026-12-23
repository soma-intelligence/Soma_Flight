import Foundation
import FlightImportKit

/// What a free-text Add a flight search means, in any word order: "Paris New York 12 dec", "AF 84 demain",
/// "Air France CDG vendredi", "mon vol pour la Réunion samedi 26 après 18h", or a whole line pasted from a
/// booking. Read in this order, each piece's words taken before the next: names of several words are set
/// aside ("Easter Island" is no date), then a time of day, a flight number, a date, then airlines and
/// places. Small words are read silently; words nobody reads are kept, never blocking.
public struct SearchIntent: Sendable, Equatable {
    /// One piece the field shows as a chip.
    public enum Chip: Sendable, Hashable { case ident(String), airline(Airline), place([Airport]), day(LocalDay), time(Int) }

    /// "AF84".
    public var ident: String?
    public var airline: Airline?
    /// ICAO codes.
    public var origins: [String] = []
    public var destinations: [String] = []
    public var day: LocalDay?
    /// Minutes after midnight.
    public var timeOfDay: Int?
    /// Closest to `timeOfDay` first, or only what leaves after or before it.
    var timeRule: DateWords.TimeRule = .around
    /// In text order.
    public var chips: [Chip] = []
    /// Folded words nobody read, in text order.
    public var leftover: [String] = []
    /// True when the words left after the time and the flight number hold a calendar date over
    /// `DateWords.maxDaysAhead` away ("15 oct" on 1 November): no `day`, and the search looks nowhere.
    public var isBeyondReach = false
    /// How each place was named, by its airports' ICAO codes: "Bali", "Kyoto", a country.
    private(set) var placeTitles: [[String]: PlaceTitle] = [:]
    /// For each chip, the indices of the folded words it read, the small words leading to it included.
    private var chipWords: [[Int]] = []

    /// True when there is something to look up: a flight number, an airline or a place.
    public var isSearchable: Bool { ident != nil || airline != nil || !origins.isEmpty || !destinations.isEmpty }

    /// True when both ends are named.
    var isRoute: Bool { !origins.isEmpty && !destinations.isEmpty }

    /// True when every word was read and they make a whole query: a flight number, or a searchable
    /// piece with something else (a route, a place and a day). Return searches it as typed, and the
    /// screen sums it up in one row.
    public var isComplete: Bool {
        guard isSearchable, leftover.isEmpty, !isBeyondReach else { return false }
        return ident != nil || chips.count >= 2
    }

    /// How a place chip is named: as travellers call it ("Milan" for Malpensa, which stands in Ferno), or a country.
    func title(_ airports: [Airport]) -> PlaceTitle? { placeTitles[airports.map(\.id)] }

    /// The text without the words `chip` read, other words as typed. The text unchanged when the chip is
    /// not one of these.
    public func removing(_ chip: Chip, from text: String) -> String {
        guard let k = chips.firstIndex(of: chip) else { return text }
        return Self.text(text, without: Set(chipWords[k]))
    }

    /// The text without its day and its time, and those words on their own: what a picked suggestion
    /// replaces, and what it keeps.
    func splittingWhen(_ text: String) -> (rest: String, when: String) {
        var when: Set<Int> = []
        for (k, chip) in chips.enumerated() {
            switch chip {
            case .day, .time: when.formUnion(chipWords[k])
            default: break
            }
        }
        guard !when.isEmpty else { return (text, "") }
        let all = Set(Words(text).words.indices)
        return (Self.text(text, without: when), Self.text(text, without: all.subtracting(when)))
    }

    private static func text(_ text: String, without read: Set<Int>) -> String {
        let t = Words(text)
        var out: [Substring] = []
        for (k, token) in t.tokens.enumerated() {
            let mine = t.owner.indices.filter { t.owner[$0] == k }
            let left = mine.filter { !read.contains($0) }
            // A token read in part ("SFO-CDG") keeps its other words.
            if left.count == mine.count { out.append(token) } else { out += left.map { t.raw[$0] } }
        }
        return out.joined(separator: " ")
    }

    // MARK: Words

    /// The folded words of a text, each with the token it came from and the text it was, so a chip's words
    /// map back to the field.
    struct Words {
        /// Cut at spaces.
        private(set) var tokens: [Substring] = []
        private(set) var words: [Substring] = []
        /// As typed.
        private(set) var raw: [Substring] = []
        /// Index into `tokens`.
        private(set) var owner: [Int] = []

        init(_ text: String) {
            tokens = text.split(whereSeparator: \.isWhitespace)
            for (k, t) in tokens.enumerated() {
                if let whole = Self.numbers(t) {
                    for w in whole { add(w, raw: t, k) }
                    continue
                }
                for piece in t.split(whereSeparator: { !$0.isLetter && !$0.isNumber && !SearchText.isApostrophe($0) }) {
                    add(piece, k)
                }
            }
        }

        private mutating func add(_ w: Substring, raw: Substring, _ k: Int) {
            words.append(w); self.raw.append(raw); owner.append(k)
        }

        private mutating func add(_ piece: Substring, _ k: Int) {
            var piece = piece
            // "l'ile Maurice", "d'Orly": the article is no part of the name ("L'Aquila" finds its own way back).
            if let first = piece.first, "lLdD".contains(first), let second = piece.dropFirst().first, SearchText.isApostrophe(second),
               piece.count > 4 { piece = piece.dropFirst(2) }
            let folded = SearchText.fold(String(piece))
            for w in SearchText.words(folded) {
                // "24dec", "dec24".
                if let cut = Self.gluedDate(w) {
                    add(w[..<cut], raw: piece, k); add(w[cut...], raw: piece, k)
                } else {
                    add(w, raw: piece, k)
                }
            }
        }

        private static func gluedDate(_ w: Substring) -> Substring.Index? {
            guard (4...11).contains(w.utf8.count), let f = w.utf8.first, let l = w.utf8.last else { return nil }
            func digit(_ b: UInt8) -> Bool { (0x30...0x39).contains(b) }
            guard digit(f) != digit(l) else { return nil }
            let cut = digit(f) ? w.firstIndex { !$0.isNumber } : w.firstIndex(where: \.isNumber)
            guard let cut else { return nil }
            let (n, month) = digit(f) ? (w[..<cut], w[cut...]) : (w[cut...], w[..<cut])
            return n.count <= 2 && Int(n) != nil && DateWords.isMonth(month) ? cut : nil
        }

        /// The clock times and dates that lose their meaning once cut at their marks: "14:30" reads "14h30",
        /// "3/1/27" 3 1 2027, "24122026" 24 12 2026 (a year first too). nil for any other token.
        private static func numbers(_ t: Substring) -> [Substring]? {
            let b = Array(t.utf8)
            guard let f = b.first, (0x30...0x39).contains(f), b.count <= 12 else { return nil }
            func digits(_ s: Substring, _ r: ClosedRange<Int>) -> Bool { r.contains(s.count) && s.utf8.allSatisfy { (0x30...0x39).contains($0) } }
            let trimmed = t.last.map { ",.;)".contains($0) } == true ? t.dropLast() : t
            let clock = trimmed.split(separator: ":", omittingEmptySubsequences: false)
            if clock.count >= 2, clock.count <= 3, digits(clock[0], 1...2), digits(clock[1], 2...2) { return ["\(clock[0])h\(clock[1])"] }
            for mark in ["/", ".", "-"] as [Character] {
                let d = trimmed.split(separator: mark, omittingEmptySubsequences: false)
                if d.count == 3, digits(d[0], 1...2), digits(d[1], 1...2), digits(d[2], 2...2) { return [d[0], d[1], "20\(d[2])"] }
            }
            guard digits(trimmed, 8...8) else { return nil }
            func at(_ i: Int, _ n: Int) -> Substring { trimmed.dropFirst(i).prefix(n) }
            func valid(_ y: Substring, _ m: Substring, _ d: Substring) -> Bool {
                y.hasPrefix("20") && (1...12).contains(Int(m) ?? 0) && (1...31).contains(Int(d) ?? 0)
            }
            if valid(at(0, 4), at(4, 2), at(6, 2)) { return [at(0, 4), at(4, 2), at(6, 2)] }
            if valid(at(4, 4), at(2, 2), at(0, 2)) || valid(at(4, 4), at(0, 2), at(2, 2)) { return [at(0, 2), at(2, 2), at(4, 4)] }
            return nil
        }
    }

    // MARK: Parse

    /// Stands for a word already spoken for, where a reader needs its place kept.
    private static let taken: Substring = "\u{0}"

    /// Reads `text`. A bare day and month reads day first unless `monthFirst`.
    public static func parse(_ text: String, now: Date, tz: TimeZone, monthFirst: Bool, suggester: SearchSuggester) -> SearchIntent {
        let typed = Words(text)
        var words = typed.words
        var intent = SearchIntent()
        guard !words.isEmpty else { return intent }
        // Indices of the words not read yet; each step sees them as one list.
        var free = Array(words.indices)
        var pieces: [(chip: Chip, at: [Int])] = []
        var unread: [Int] = []

        let lone = words.count == 1
        let named = namedPhrases(words, suggester)
        dropDetails(words, named, &free)
        correctDates(&words, named, suggester)
        /// The free words, those of a longer name hidden: "easter" of Easter Island is no date.
        func view() -> [Substring] { free.map { named.contains($0) ? taken : words[$0] } }
        func take(_ r: Range<Int>) -> [Int] {
            let ids = Array(free[r])
            free.removeSubrange(r)
            return ids
        }

        let today = LocalDay(now, in: tz)
        var spokenToday: [Int]?
        if let t = DateWords.timeOfDay(view()) {
            intent.timeOfDay = t.minutes
            intent.timeRule = t.rule
            let at = take(t.used)
            pieces.append((.time(t.minutes), at))
            if t.isToday { spokenToday = at }
            // An arrival time after a departure's: read, and nothing to ask of it.
            while let more = DateWords.timeOfDay(view()) { _ = take(more.used) }
        }

        var date = DateWords.day(view(), today: today, monthFirst: monthFirst)
        if let (ident, used) = ident(view(), date: date?.used, suggester: suggester) {
            intent.ident = ident
            pieces.append((.ident(ident), take(used)))
            // The number took words before the date, or some of its own ("AF 12 12").
            date = DateWords.day(view(), today: today, monthFirst: monthFirst)
        }

        if let d = date {
            intent.day = d.day
            pieces.append((.day(d.day), take(d.used)))
        } else if let at = spokenToday {
            intent.day = today
            pieces.append((.day(today), at))
        } else {
            intent.isBeyondReach = DateWords.isBeyondReach(view(), today: today, monthFirst: monthFirst)
        }

        // Airlines and places, left to right, the longest phrase first.
        var places: [Spot] = []
        let v = free.map { words[$0] }, ids = free
        var i = 0
        var cue: (role: Role, at: Int)?
        while i < v.count {
            let w = v[i]
            let small = isSmall(w)
            // "la rochelle", "le caire", "for lauderdale": a name may start with a small word.
            // Alone, a small word is only what it can be: "me" is Middle East Airlines.
            var hit = small && (!lone || cues[w] != nil) ? longName(v, at: i, suggester: suggester) : name(v, at: i, suggester: suggester)
            if hit == nil, w == "la", isLosAngeles(v, i, raw: typed.raw[ids[i]], text: text, suggester: suggester) {
                hit = suggester.place(folded: "la").map { (.place($0), 1) }
            }
            if hit == nil, places.isEmpty, let (a, b) = suggester.gluedCodes(String(w)) {
                for (airport, role) in [(a, Role.origin), (b, .destination)] {
                    places.append(Spot(place: .init(airports: [airport], match: .exact), at: [ids[i]], role: role, lead: nil, end: i + 1))
                }
                i += 1
                continue
            }
            // "paris tokyo via doha": the stop is not an end.
            if w == "via", i + 1 < v.count {
                i += 1 + (name(v, at: i + 1, suggester: suggester)?.1 ?? 0)
                continue
            }
            // "paris lo", "paris nan": the start of London, of Nantes, before it is a code.
            if hit != nil, i == v.count - 1, !lone, ids[i] == words.count - 1, suggester.mayGrow(text) {
                unread.append(ids[i])
                i += 1
                continue
            }
            guard let (found, n) = hit else {
                if let role = cues[w] { cue = (role, ids[i]) } else if !small { unread.append(ids[i]); cue = nil }
                i += 1
                continue
            }
            let at = Array(ids[i..<(i + n)])
            switch found {
            case .airline(let a) where intent.airline == nil:
                intent.airline = a
                pieces.append((.airline(a), at))
            case .place(let p):
                // "paris cdg", "new york jfk", "tokyo japan": one place said twice, the narrower meant.
                if cue == nil, let last = places.last, let one = narrower(last, p), last.end == i {
                    places[places.count - 1].place = one
                    places[places.count - 1].at += at
                    places[places.count - 1].end = i + n
                } else if places.count < 2 {
                    places.append(Spot(place: p, at: at, role: cue?.role, lead: cue?.at, end: i + n))
                } else {
                    unread += at
                }
            default:
                unread += at
            }
            i += n
            cue = nil
        }
        // "sfo arrivals": the word that says which end came after the place.
        if let cue, let last = places.indices.last, places[last].role == nil, trailing.contains(words[cue.at]) {
            places[last].role = cue.role
            places[last].lead = cue.at
        }

        // A place after "to" is the destination, after "from" the origin; the rest fill in order.
        var origin = places.firstIndex { $0.role == .origin }
        var destination = places.firstIndex { $0.role == .destination }
        for k in places.indices where k != origin && k != destination {
            if origin == nil { origin = k } else if destination == nil { destination = k }
        }
        if let origin { intent.origins = places[origin].place.airports.map(\.id) }
        if let destination { intent.destinations = places[destination].place.airports.map(\.id) }
        for p in places {
            pieces.append((.place(p.place.airports), p.at + [p.lead].compactMap { $0 }))
            if let first = p.place.airports.first {
                intent.placeTitles[p.place.airports.map(\.id)] = p.place.title ?? .name(suggester.cityName(first))
            }
        }

        // By their own words, not the small ones leading to them.
        pieces.sort { ($0.at.first ?? 0) < ($1.at.first ?? 0) }
        intent.chips = pieces.map(\.chip)
        intent.chipWords = pieces.map(\.at)
        intent.leftover = unread.sorted().map { String(words[$0]) }
        return intent
    }

    private enum Role { case origin, destination }

    /// A place read, the words it took and which end the text says it is.
    private struct Spot {
        var place: SearchSuggester.PlaceMatch
        var at: [Int]
        var role: Role?
        /// The word that gave the role.
        var lead: Int?
        /// The word after it.
        var end: Int
    }

    /// The words inside a name of two words or more, typed in full: they are read as that name only, so
    /// "santo domingo" holds no Sunday and "mar del plata" no March.
    private static func namedPhrases(_ w: [Substring], _ suggester: SearchSuggester) -> Set<Int> {
        guard w.count > 1 else { return [] }
        var out: Set<Int> = []
        for i in w.indices {
            for n in stride(from: min(4, w.count - i), through: 2, by: -1) {
                guard w[i..<(i + n)].contains(where: { DateWords.isDateWord($0) }) else { continue }
                let p = w[i..<(i + n)].joined(separator: " ")
                if suggester.isWholeName(p) { out.formUnion(i..<(i + n)); break }
            }
        }
        return out
    }

    /// Takes out what a booking says that a search cannot use: "terminal 2E", "gate B12", "booking
    /// reference ABC123".
    private static func dropDetails(_ w: [Substring], _ named: Set<Int>, _ free: inout [Int]) {
        guard w.count > 1 else { return }
        for i in w.indices.dropLast() where !named.contains(i) {
            let next = w[i + 1]
            // "mon vol": no Monday.
            if w[i] == "mon", owned.contains(next) { free.removeAll { $0 == i } }
            if spots.contains(w[i]), next.count <= 4, next.count == 1 || next.contains(where: \.isNumber) {
                free.removeAll { $0 == i || $0 == i + 1 }
            } else if references.contains(w[i]), (5...7).contains(next.count), next.contains(where: \.isNumber) {
                free.removeAll { $0 == i || $0 == i + 1 }
            }
        }
    }

    /// Puts right the date words that name nothing and misspell one ("tommorow", "vendreid").
    private static func correctDates(_ w: inout [Substring], _ named: Set<Int>, _ suggester: SearchSuggester) {
        for i in w.indices where w[i].utf8.count >= 6 && !named.contains(i) {
            if let right = DateWords.corrected(w[i]), !suggester.isName(String(w[i])) { w[i] = right }
        }
    }

    /// "la" on its own is Los Angeles beside a place ("ny la", "la tokyo", "LA to SFO"), an article before
    /// an island, a region or a country ("la corse") and anywhere else.
    private static func isLosAngeles(_ v: [Substring], _ i: Int, raw: Substring, text: String, suggester: SearchSuggester) -> Bool {
        if raw == "LA", text.contains(where: \.isLowercase) { return true }
        guard i + 1 < v.count else { return true }
        if cues[v[i + 1]] == .destination { return true }
        guard let (next, _) = name(v, at: i + 1, suggester: suggester), case .place(let p) = next else { return false }
        return !p.isBroad
    }

    /// The narrower of two places said side by side when one holds the other, else nil.
    private static func narrower(_ a: Spot, _ b: SearchSuggester.PlaceMatch) -> SearchSuggester.PlaceMatch? {
        let x = a.place, one = Set(x.airports.map(\.id)), two = Set(b.airports.map(\.id))
        if let c = b.country, x.airports.allSatisfy({ $0.country == c }) { return x }
        if let c = x.country, b.airports.allSatisfy({ $0.country == c }) { return b }
        if one == two { return x.title != nil ? x : b }
        return two.isSubset(of: one) ? b : one.isSubset(of: two) ? x : nil
    }

    // MARK: Flight numbers

    /// The first flight number in `w` ("af 84", "af84", "u2 1234"), by the rule of `FlightQuery.parse`,
    /// when its code is an airline's. A three-letter code that is also an airport's, and a code that is
    /// also a small word ("de", "la"), yield to a date that reads its number ("cdg 12 dec" is CDG on
    /// 12 December, "vol de 12 dec" the 12th; "dal 220" is Delta 220, "la 800" LATAM 800), and a weekday to
    /// any day of the month ("sat 26"). Then the forgiving forms: the number first ("84 af"), and the
    /// airline by name on either side of it ("air france 84", "airfrance 84", "luftansa 400"); a number a
    /// date reads stays the date's ("delta 12 dec").
    private static func ident(_ w: [Substring], date: Range<Int>?, suggester: SearchSuggester) -> (String, Range<Int>)? {
        func isDigits(_ s: Substring) -> Bool { (1...4).contains(s.utf8.count) && s.utf8.allSatisfy { (0x30...0x39).contains($0) } }
        guard w.contains(where: { $0.utf8.contains { (0x30...0x39).contains($0) } }) else { return nil }
        func airlineCode(_ c: Substring) -> Bool {
            if noise.contains(c), c.count > 2 { return false }
            return suggester.airline(code: String(c)) != nil || (c.count == 2 && !isSmall(c))
        }
        func yieldsToDate(_ code: Substring, number: Int) -> Bool {
            if DateWords.isCalendarWord(code), (Int(w[number]) ?? 99) <= 31 { return true }
            guard isSmall(code) || (code.count == 3 && suggester.airport(code: String(code)) != nil) else { return false }
            return date?.contains(number) == true
        }
        for i in w.indices {
            // "a320", "b777": an aircraft.
            if isAircraft(w[i]) { continue }
            if let f = FlightNumber(w[i]), airlineCode(Substring(f.code.lowercased())) { return (f.ident, i..<(i + 1)) }
            if i + 1 < w.count, (2...3).contains(w[i].utf8.count), isDigits(w[i + 1]), let f = FlightNumber(code: w[i], number: w[i + 1]),
               f.code.count == w[i].count, airlineCode(w[i]), !yieldsToDate(w[i], number: i + 1) {
                return (f.ident, i..<(i + 2))
            }
        }
        return looseIdent(w, date: date, suggester: suggester, isDigits: isDigits)
    }

    private static func isAircraft(_ w: Substring) -> Bool {
        let b = Array(w.utf8)
        guard b.count == 4 else { return false }
        if b[0] == 0x62 { return b[1] == 0x37 && b[3] == 0x37 }  // b7?7
        return b[0] == 0x61 && (b[1] == 0x33 && (0x31...0x38).contains(b[2]) && (b[3] == 0x30 || (b[2] == 0x32 && b[3] == 0x31)) || w == "a220")
    }

    /// "84 af", "air france 84", "84 air france": a number of one to four digits beside a known airline's
    /// two-character code (number first) or its name, whole, short, glued or misspelt.
    private static func looseIdent(_ w: [Substring], date: Range<Int>?, suggester: SearchSuggester,
                                   isDigits: (Substring) -> Bool) -> (String, Range<Int>)? {
        func ident(_ code: String, _ number: Substring) -> String? {
            let n = number.drop { $0 == "0" }
            return n.isEmpty ? nil : code.uppercased() + n
        }
        /// The airline named by the `n` words at `k`, with the code its flight numbers use.
        func airline(at k: Int, words n: Int, typos: Bool) -> String? {
            guard k >= 0, k + n <= w.count, w[k..<(k + n)].allSatisfy({ $0 != taken && !isDigits($0) }) else { return nil }
            let p = w[k..<(k + n)].joined(separator: " ")
            if let hit = suggester.airline(folded: p) { return hit.airline.iata ?? hit.airline.id }
            guard typos, p.count > 5, !suggester.isName(p), case .airline(let i, _)? = suggester.misspelt(p) else { return nil }
            let a = suggester.airline(at: i)
            return a.iata ?? a.id
        }
        for i in w.indices where isDigits(w[i]) && date?.contains(i) != true {
            // The number first, then a two-character code ("84 af").
            if i + 1 < w.count, w[i + 1].count == 2, w[i + 1].contains(where: \.isLetter), !isSmall(w[i + 1]),
               let a = suggester.airline(code: String(w[i + 1])), let f = ident(a.iata ?? String(w[i + 1]), w[i]) {
                return (f, i..<(i + 2))
            }
            for typos in [false, true] {
                // The airline's name just before the number, the longest first, then just after.
                for n in stride(from: min(4, i), through: 1, by: -1) {
                    if let code = airline(at: i - n, words: n, typos: typos), let f = ident(code, w[i]) { return (f, (i - n)..<(i + 1)) }
                }
                for n in stride(from: min(4, w.count - i - 1), through: 1, by: -1) {
                    if let code = airline(at: i + 1, words: n, typos: typos), let f = ident(code, w[i]) { return (f, i..<(i + 1 + n)) }
                }
            }
        }
        return nil
    }

    // MARK: Names

    private enum Name { case airline(Airline), place(SearchSuggester.PlaceMatch) }

    /// What the phrase starting at `i` names, and how many words it takes (at most four, the longest
    /// first). Whole names first, an airline's before a city's ("Delta Atlanta"), then short names (a
    /// large airport's before an airline's), a misspelt name of several words ("san fransisco"), a lone
    /// code (two letters an airline, three or four an airport), then a misspelt word.
    private static func name(_ w: [Substring], at i: Int, suggester: SearchSuggester) -> (Name, Int)? {
        if let long = longName(w, at: i, suggester: suggester) { return long }
        let word = String(w[i])
        guard !DateWords.isCalendarWord(w[i]), w[i] != taken else { return nil }
        let line = suggester.airline(folded: word), place = suggester.place(folded: word)
        if let line, line.match == .exact, place?.match != .exact || place?.isLarge != true { return (.airline(line.airline), 1) }
        if let place, place.match == .exact { return (.place(place), 1) }
        // A large airport named by the phrase beats an airline's short name: "brussels" and "kuwait" are
        // the places, "delta" (Delta County Airport is medium) the airline.
        if let line { return place?.isLarge == true ? (.place(place!), 1) : (.airline(line.airline), 1) }
        if let place { return (.place(place), 1) }
        let b = w[i].utf8
        if b.allSatisfy({ (0x61...0x7A).contains($0) }) {
            if b.count == 2 { return w.count == 1 || !isSmall(w[i]) ? suggester.airline(code: word).map { (.airline($0), 1) } : nil }
            if (3...4).contains(b.count), let a = suggester.airport(code: word) { return (.place(.init(airports: [a], match: .exact)), 1) }
            // "klm", "dlh": three letters no airport has.
            if b.count == 3, let a = suggester.airline(code: word), a.iata != nil { return (.airline(a), 1) }
        } else if b.contains(where: { (0x30...0x39).contains($0) }) {
            return b.count == 2 ? suggester.airline(code: word).map { (.airline($0), 1) } : nil
        }
        switch suggester.misspelt(word) {
        case .airline(let k, _): return (.airline(suggester.airline(at: k)), 1)
        case .place(let p, _): return (.place(p), 1)
        case nil: return nil
        }
    }

    /// The same for names of two words or more.
    private static func longName(_ w: [Substring], at i: Int, suggester: SearchSuggester) -> (Name, Int)? {
        let longest = min(4, w.count - i)
        guard longest >= 2 else { return nil }
        for n in stride(from: longest, through: 2, by: -1) {
            let p = w[i..<(i + n)].joined(separator: " ")
            let line = suggester.airline(folded: p)
            var place = suggester.place(folded: p)
            // "de paris" is from Paris, not the words of "Paris Charles de Gaulle".
            if place?.match == .short, cues[w[i]] != nil, suggester.isWholeName(w[(i + 1)..<(i + n)].joined(separator: " ")) { place = nil }
            if let line, line.match == .exact { return (.airline(line.airline), n) }
            if let place, place.match == .exact { return (.place(place), n) }
            if let line { return place?.isLarge == true ? (.place(place!), n) : (.airline(line.airline), n) }
            if let place { return (.place(place), n) }
            // Each word a name of its own is two places, not one misspelt: "paris roma", "nice lyon".
            guard w[i..<(i + n)].allSatisfy({ $0.count > 1 && !DateWords.isCalendarWord($0) && (!isSmall($0) || joins.contains($0)) }),
                  !isSmall(w[i + n - 1]), !isSmall(w[i]) || articles.contains(w[i]),
                  !w[i..<(i + n)].allSatisfy({ suggester.isName(String($0)) }) else { continue }
            switch suggester.misspelt(p) {
            case .airline(let k, let d) where d * 6 <= p.count: return (.airline(suggester.airline(at: k)), n)
            case .place(let m, let d) where d * 6 <= p.count: return (.place(m), n)
            default: break
            }
        }
        return nil
    }

    // MARK: Small words

    /// True for a word that names nothing on its own.
    private static func isSmall(_ w: Substring) -> Bool { cues[w] != nil || noise.contains(w) }

    /// Words that say which end the place beside them is.
    private static let cues: [Substring: Role] = {
        var out: [Substring: Role] = [:]
        for w in ["to", "vers", "a", "pour", "for", "towards", "into", "nach", "hacia", "arrival", "arrivals", "arriving", "arrives", "arrive",
                  "arrivee", "arrivees", "arrivant", "landing", "destination"] as [Substring] { out[w] = .destination }
        for w in ["from", "de", "depuis", "du", "desde", "von", "da", "departure", "departures", "departing", "departs", "depart", "partir",
                  "pars", "part", "partons", "partant", "leaving", "leaves", "origin"] as [Substring] { out[w] = .origin }
        return out
    }()

    /// Small words a name may hold, and those it may start with: "rio de janeiro", "la rochelle".
    private static let joins: Set<Substring> = ["de", "la", "le", "les", "du", "da", "of", "the", "des", "en", "an", "and", "et"]
    private static let articles: Set<Substring> = ["la", "le", "les", "the"]

    /// The cues that may also follow their place.
    private static let trailing: Set<Substring> = [
        "arrival", "arrivals", "arriving", "arrives", "arrivee", "arrivees", "departure", "departures", "departing", "departs", "depart",
    ]

    /// Words that carry nothing: read silently, never left over.
    private static let noise: Set<Substring> = [
        "flight", "flights", "vol", "vols", "vuelo", "flug", "volo", "the", "le", "la", "les", "l", "d", "on", "at", "in", "et", "and", "en",
        "au", "aux", "des", "un", "une", "an", "of", "by", "via", "is", "it", "be", "or", "so", "as", "we", "me", "he", "if", "no", "go",
        "my", "mon", "ma", "mes", "your", "votre", "vos", "our", "notre", "nos", "i", "im", "je", "j", "number", "numero", "num", "nr",
        "going", "fly", "flying", "time", "date", "today", "suis", "vais", "nous", "allons", "aller", "retour", "simple", "return", "one", "way", "round", "trip", "roundtrip", "direct", "directs", "nonstop",
        "cheap", "cheapest", "pas", "cher", "billet", "billets", "ticket", "tickets", "avion", "plane", "airport", "aeroport", "please", "svp", "stp",
        "find", "search", "show", "track", "follow", "cherche", "chercher", "trouve", "trouver", "suivre", "want", "need", "veux", "voudrais", "voyage",
        "travel", "next", "prochain", "prochaine", "with", "avec", "are", "is", "est", "will", "that", "this", "ce", "cet", "cette",
        "booking", "reservation", "confirmation", "confirmed", "confirme", "reference", "itinerary", "itineraire", "boarding", "embarquement",
        "terminal", "gate", "porte", "seat", "siege", "hello", "bonjour", "merci", "thanks", "what", "when", "where", "quand", "status", "statut",
    ]

    private static let owned: Set<Substring> = ["vol", "avion", "voyage", "billet", "retour", "trajet", "depart", "embarquement", "prochain"]
    private static let spots: Set<Substring> = ["terminal", "term", "gate", "porte", "seat", "siege", "hall", "satellite"]
    private static let references: Set<Substring> = ["reference", "ref", "pnr", "code", "confirmation", "reservation", "booking", "dossier"]
}
