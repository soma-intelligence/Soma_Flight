import Foundation

/// The text helpers search ranks with: one folded form for what people type and what the lists hold,
/// its words, and a small edit distance for typos.
enum SearchText {
    /// Lower case, accents folded ("Zürich" reads "zurich"), letters no accent rule covers written the
    /// way people type them ("Łódź" reads "lodz"), punctuation as spaces, runs of spaces as one.
    static func fold(_ s: String) -> String {
        if let fast = foldASCII(s) { return fast }
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
            .lowercased()
        var out = ""
        out.reserveCapacity(folded.count)
        var space = true
        for ch in folded {
            if let plain = letters[ch] {
                out += plain; space = false
            } else if ch.isLetter || ch.isNumber {
                out.append(ch); space = false
            } else if isApostrophe(ch) {
                // "O'Hare" reads "ohare".
                continue
            } else if !space {
                out.append(" "); space = true
            }
        }
        if out.hasSuffix(" ") { out.removeLast() }
        return out
    }

    /// Letters that are not an accented form of another.
    private static let letters: [Character: String] = [
        "ł": "l", "ø": "o", "đ": "d", "ð": "d", "þ": "th", "ß": "ss", "æ": "ae", "œ": "oe", "ı": "i",
    ]

    static func isApostrophe(_ ch: Character) -> Bool { ch == "'" || ch == "\u{2019}" || ch == "\u{02BC}" }

    /// `fold` for plain ASCII, most of what is typed: one pass over the bytes. nil when `s` holds
    /// anything else.
    private static func foldASCII(_ s: String) -> String? {
        var out: [UInt8] = []
        out.reserveCapacity(s.utf8.count)
        var space = true
        for b in s.utf8 {
            switch b {
            case 0x61...0x7A, 0x30...0x39: out.append(b); space = false
            case 0x41...0x5A: out.append(b | 0x20); space = false
            case 0x27: continue
            case 0x80...: return nil
            default: if !space { out.append(0x20); space = true }
            }
        }
        if out.last == 0x20 { out.removeLast() }
        return String(decoding: out, as: UTF8.self)
    }

    /// The words of folded text.
    static func words(_ folded: String) -> [Substring] {
        folded.split(separator: " ")
    }

    /// A flight number as the lists compare it: upper case, no spaces or dashes ("af 84" reads "AF84").
    static func ident(_ s: String) -> String {
        String(s.uppercased().filter { $0.isLetter || $0.isNumber })
    }

    /// The typos a query of this length may carry: none under 4 characters (codes and short words would
    /// match half the list), one up to 6, two from 7.
    static func allowedTypos(_ count: Int) -> Int {
        count < 4 ? 0 : count < 7 ? 1 : 2
    }

    /// The fewest edits (insert, delete, substitute, swap two neighbours) that turn `query` into some
    /// prefix of `word`, or nil when it takes more than `limit`. "zurih" is 1 from "zurich", "frnace" 1
    /// from "france".
    static func prefixDistance(_ query: some StringProtocol, _ word: some StringProtocol, limit: Int) -> Int? {
        distance(Array(query.utf8), Array(word.utf8), limit: limit, whole: false)
    }

    /// The fewest edits that turn `a` into `b`, or nil when it takes more than `limit`.
    static func wholeDistance(_ a: some StringProtocol, _ b: some StringProtocol, limit: Int) -> Int? {
        distance(Array(a.utf8), Array(b.utf8), limit: limit, whole: true)
    }

    private static func distance(_ a: [UInt8], _ b: [UInt8], limit: Int, whole: Bool) -> Int? {
        a.withUnsafeBufferPointer { x in b.withUnsafeBufferPointer { distance(x, $0, limit: limit, whole: whole) } }
    }

    /// The edits from `a` to all of `b`, or to its closest prefix when not `whole`, over folded UTF-8.
    static func distance(_ a: UnsafeBufferPointer<UInt8>, _ b: UnsafeBufferPointer<UInt8>, limit: Int, whole: Bool) -> Int? {
        guard limit >= 0 else { return nil }
        if a.isEmpty { return whole ? (b.count <= limit ? b.count : nil) : 0 }
        if whole, abs(a.count - b.count) > limit { return nil }
        // The prefixes of `b` worth trying are those within `limit` of the query's length.
        let maxLen = min(b.count, a.count + limit)
        guard maxLen + limit >= a.count else { return nil }
        let width = maxLen + 1
        return withUnsafeTemporaryAllocation(of: Int.self, capacity: width * 3) { cells -> Int? in
            // d[i][j]: edits from a[..<i] to b[..<j]; three rows for the swap.
            var prev2 = 0, prev = width, cur = width * 2
            for j in 0..<width { cells[prev2 + j] = 0; cells[prev + j] = j; cells[cur + j] = 0 }
            for i in 1...a.count {
                cells[cur] = i
                var rowMin = i
                if maxLen >= 1 {
                    for j in 1...maxLen {
                        let cost = a[i - 1] == b[j - 1] ? 0 : 1
                        var v = min(cells[prev + j] + 1, cells[cur + j - 1] + 1, cells[prev + j - 1] + cost)
                        if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { v = min(v, cells[prev2 + j - 2] + 1) }
                        cells[cur + j] = v
                        rowMin = min(rowMin, v)
                    }
                }
                if rowMin > limit { return nil }
                (prev2, prev, cur) = (prev, cur, prev2)
            }
            // After the swap above, `prev` holds the last row.
            var best = Int.max
            if whole { best = cells[prev + b.count] } else { for j in 0..<width { best = min(best, cells[prev + j]) } }
            return best <= limit ? best : nil
        }
    }

    /// One bit per letter `s` holds, digits and other characters sharing one each. A letter of a query
    /// that a name lacks costs an edit, so two of these tell most names apart without measuring.
    static func letterMask(_ s: some Sequence<UInt8>) -> UInt32 {
        var m: UInt32 = 0
        for b in s {
            switch b {
            case 0x61...0x7A: m |= 1 << UInt32(b - 0x61)
            case 0x30...0x39: m |= 1 << 26
            case 0x20: m |= 1 << 27
            default: m |= 1 << 28
            }
        }
        return m
    }
}

/// Folded names kept end to end in one buffer, for the typo pass: every name is met on each keystroke
/// that matches nothing, so telling one apart must cost a few machine instructions.
struct TypoIndex: Sendable {
    private var bytes: [UInt8] = []
    private var starts: [Int32] = []
    private var masks: [UInt32] = []
    private var ids: [Int32] = []
    /// Entry indices by first byte.
    private var byFirst: [UInt8: [Int32]] = [:]

    /// `id` is the caller's; one id may have several names.
    mutating func add(_ name: some StringProtocol, id: Int) {
        guard let first = name.utf8.first else { return }
        byFirst[first, default: []].append(Int32(ids.count))
        starts.append(Int32(bytes.count))
        bytes += name.utf8
        masks.append(SearchText.letterMask(name.utf8))
        ids.append(Int32(id))
    }

    /// Calls `found` with each id a name of which is within `limit` typos of `q`, whole or up to its
    /// closest prefix. Only names that start with the query's first letter count: people rarely miss it.
    func matches(_ q: String, limit: Int, whole: Bool, _ found: (_ id: Int, _ typos: Int) -> Void) {
        let query = Array(q.utf8)
        guard limit > 0, let first = query.first, let bucket = byFirst[first] else { return }
        let mask = SearchText.letterMask(query)
        query.withUnsafeBufferPointer { a in
            bytes.withUnsafeBufferPointer { all in
                for k in bucket {
                    let k = Int(k)
                    guard (mask & ~masks[k]).nonzeroBitCount <= limit else { continue }
                    let start = Int(starts[k]), end = k + 1 < starts.count ? Int(starts[k + 1]) : all.count
                    let b = UnsafeBufferPointer(rebasing: all[start..<end])
                    if let d = SearchText.distance(a, b, limit: limit, whole: whole) { found(Int(ids[k]), d) }
                }
            }
        }
    }
}

/// Folded names in order, each with the caller's id, so the ones starting with what is typed are found
/// by halving instead of reading them all.
struct PrefixIndex: Sendable {
    private var keys: [String] = []
    private var ids: [Int32] = []

    init(_ pairs: [(key: String, id: Int)]) {
        let sorted = pairs.filter { !$0.key.isEmpty }.sorted { ($0.key, $0.id) < ($1.key, $1.id) }
        keys = sorted.map(\.key)
        ids = sorted.map { Int32($0.id) }
    }

    /// Calls `found` with the id and the name of each entry starting with `q`.
    func forEach(startingWith q: some StringProtocol, _ found: (_ id: Int, _ key: String) -> Void) {
        var k = lowerBound(q)
        while k < keys.count, keys[k].hasPrefix(q) {
            found(Int(ids[k]), keys[k])
            k += 1
        }
    }

    /// True when a name starts with `q`.
    func has(prefix q: some StringProtocol) -> Bool {
        let k = lowerBound(q)
        return k < keys.count && keys[k].hasPrefix(q)
    }

    private func lowerBound(_ q: some StringProtocol) -> Int {
        var lo = 0, hi = keys.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if keys[mid] < q { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }
}
