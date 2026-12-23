import Foundation
import FlightImportKit

/// Reads a date or a time of day out of folded search words: "friday", "12 dec", "3 4", "le 24", "samedi 26",
/// "dans deux semaines", "noel", "fin janvier", "18h30", "6 30 pm", "ce soir", "apres 18h". English and
/// French in full, the common words of Spanish, German, Italian, Portuguese and Dutch.
enum DateWords {
    /// How far ahead a typed date may be: past it the search treats the words as something else.
    static let maxDaysAhead = 330
    /// How far back: the days `flight-lookup` still answers.
    static let maxDaysBack = 10

    typealias Span = (day: LocalDay, used: Range<Int>)

    // MARK: Days

    /// The first date span in `words`, and the indices it covers. A bare day and month ("3 4") reads
    /// day first unless `monthFirst`; a date with no year is the next one on or after today, at most
    /// `limit` days ahead, else the one just past, at most `maxDaysBack` days ago.
    static func day(_ words: [Substring], now: Date, tz: TimeZone, monthFirst: Bool, limit: Int = maxDaysAhead) -> Span? {
        day(words, today: LocalDay(now, in: tz), monthFirst: monthFirst, limit: limit)
    }

    static func day(_ words: [Substring], today: LocalDay, monthFirst: Bool, limit: Int = maxDaysAhead) -> Span? {
        let read = Reader(words, today: today, monthFirst: monthFirst, limit: limit)
        // Explicit dates before weekdays ("fri 12 dec" is 12 dec), and named ones before bare numbers, so
        // "af 8 12 dec" reads 12 dec and not "8 12"; the vaguest ("le 24", "janvier") last.
        for step in [Reader.explicit, Reader.numeric, Reader.weekdayDay, Reader.vague] {
            for i in words.indices {
                if let r = step(read)(i) { return read.withLead(r) }
            }
        }
        return nil
    }

    /// True when `words` hold a calendar date `day` refuses for being over `maxDaysAhead` away ("15 oct"
    /// read on 1 November), so the search can say why it looks nowhere.
    static func isBeyondReach(_ words: [Substring], now: Date, tz: TimeZone, monthFirst: Bool) -> Bool {
        isBeyondReach(words, today: LocalDay(now, in: tz), monthFirst: monthFirst)
    }

    static func isBeyondReach(_ words: [Substring], today: LocalDay, monthFirst: Bool) -> Bool {
        guard day(words, today: today, monthFirst: monthFirst) == nil,
              let far = day(words, today: today, monthFirst: monthFirst, limit: .max) else { return false }
        return days(from: today, to: far.day) > maxDaysAhead
    }

    /// The date forms, each read at one word.
    private struct Reader {
        let w: [Substring]
        let today: LocalDay
        let monthFirst: Bool
        let limit: Int

        init(_ words: [Substring], today: LocalDay, monthFirst: Bool, limit: Int) {
            w = words; self.today = today; self.monthFirst = monthFirst; self.limit = limit
        }

        func at(_ k: Int) -> Substring? { w.indices.contains(k) ? w[k] : nil }

        func offset(_ days: Int, _ i: Int, _ n: Int) -> Span? {
            days > limit ? nil : (add(days, to: today), i..<(i + n))
        }

        /// A weekday written just before a date belongs to it, and so does an article ("le", "on the").
        func withLead(_ r: Span) -> Span {
            var lo = r.used.lowerBound
            if lo > 0, weekdays[w[lo - 1]] != nil { lo -= 1 }
            // "la" and "l" only where French puts them: in "ny la demain" they are Los Angeles.
            while lo > 0, leads.contains(w[lo - 1]) || (["la", "l"].contains(w[lo - 1]) && feminine.contains(w[lo])) { lo -= 1 }
            return (r.day, lo..<r.used.upperBound)
        }

        /// Relative words ("tomorrow", "in 2 weeks"), holidays, and a day with a month name ("12 dec 2026").
        func explicit(_ i: Int) -> Span? {
            let word = w[i]
            if let n = relativeDays[word] { return offset(n, i, 1) }
            if let r = relative(i) { return r }
            if let h = holiday(i) { return h }
            // "12 dec [2026]", "le 12 de diciembre", "dec 12 [2026]".
            if let d = dayNumber(word) {
                let skip = at(i + 1).map { $0 == "de" || $0 == "of" } == true ? 1 : 0
                if let m = at(i + 1 + skip).flatMap({ months[$0] }) {
                    return dated(day: d, month: m, year: at(i + 2 + skip).flatMap(year), at: i, span: 2 + skip)
                }
            }
            if let m = months[word], let d = at(i + 1).flatMap(dayNumber) {
                if weekdays[word] != nil, let r = weekdayNumber(i, exact: true) { return r }
                return dated(day: d, month: m, year: at(i + 2).flatMap(year), at: i, span: 2)
            }
            return weekdayNumber(i, exact: false)
        }

        /// "samedi 26", "sat 26": the next 26th that is a Saturday, else the next 26th. `exact` asks for a
        /// matching weekday within two months ("mar 29": Tuesday the 29th, else 29 March).
        private func weekdayNumber(_ i: Int, exact: Bool) -> Span? {
            guard let target = weekdays[w[i]], let n = at(i + 1).flatMap(dayNumber) else { return nil }
            // "friday 8 30" is a date in numbers, "sat 26 dec" one with its month.
            if let next = at(i + 2), months[next] != nil || (next.count <= 2 && Int(next) != nil) { return nil }
            var nearest: LocalDay?
            for k in 0...(exact ? 62 : min(limit, maxDaysAhead)) {
                let d = add(k, to: today)
                guard d.day == n else { continue }
                if weekday(of: d) == target { return (d, i..<(i + 2)) }
                nearest = nearest ?? d
            }
            return exact ? nil : nearest.map { ($0, i..<(i + 2)) }
        }

        /// The relative forms of several words.
        private func relative(_ i: Int) -> Span? {
            let a = at(i + 1), b = at(i + 2)
            switch w[i] {
            case "aujourd" where a == "hui": return offset(0, i, 2)
            case "day" where a == "after" && b == "tomorrow": return offset(2, i, 3)
            case "apres" where a == "demain", "after" where a == "tomorrow": return offset(2, i, 2)
            case "avant" where a == "hier": return offset(-2, i, 2)
            case "this" where a == "week", "cette" where a == "semaine": return offset(0, i, 2)
            // "next week", "semaine prochaine": its Monday. "next month": its first day.
            case "next" where a == "week": return offset(daysTo(2), i, 2)
            case "semaine" where a == "prochaine": return offset(daysTo(2), i, 2)
            case "next" where a == "month", "mois" where a == "prochain": return (nextMonth, i..<(i + 2))
            // "weekend", "this weekend", "ce week end": today on a weekend, else the coming Saturday.
            case "weekend", "week" where a == "end":
                let n = w[i] == "week" ? 2 : 1
                if at(i + n) == "prochain" { return offset(weekendOffset + 7, i, n + 1) }
                return offset(weekendOffset, i, n)
            case "next" where a == "weekend": return offset(weekendOffset + 7, i, 2)
            case "next" where a == "week" && b == "end": return offset(weekendOffset + 7, i, 3)
            // "in 2 days", "dans deux semaines", "in a month".
            case "in", "dans", "within", "en":
                return amount(i + 1).flatMap { n, days in days <= limit ? offset(days, i, 1 + n) : nil }
            // "il y a 3 jours".
            case "il" where a == "y" && b == "a":
                return amount(i + 3).flatMap { n, days in days <= maxDaysBack ? offset(-days, i, 3 + n) : nil }
            // "last friday".
            case "last":
                guard let target = a.flatMap({ weekdays[$0] }) else { return nil }
                return offset(daysTo(target) - 7, i, 2)
            default: break
            }
            // "vendredi dernier".
            if let target = weekdays[w[i]], let a, ["dernier", "passe"].contains(a) { return offset(daysTo(target) - 7, i, 2) }
            // "3 days ago".
            if let (n, days) = amount(i), at(i + n) == "ago", days <= maxDaysBack { return offset(-days, i, n + 1) }
            return nil
        }

        /// "2 days", "deux semaines", "a month", "3j" at `i`: the words it takes and the days it is.
        private func amount(_ i: Int) -> (words: Int, days: Int)? {
            guard let first = at(i) else { return nil }
            let digits = first.prefix { $0.isASCII && $0.isNumber }
            if !digits.isEmpty, digits.count < 4, let n = Int(digits), digits.count < first.count {
                guard let u = units[first.dropFirst(digits.count)] else { return nil }
                return (1, n * u)
            }
            guard let n = digits.isEmpty ? numbers[first] : digits.count < 4 ? Int(digits) : nil,
                  let u = at(i + 1).flatMap({ units[$0] }) else { return nil }
            return (2, n * u)
        }

        /// "next friday", "friday", "vendredi prochain".
        func weekdayDay(_ i: Int) -> Span? {
            var skip = 0, extra = 0
            var name = w[i]
            if w[i] == "next", let n = at(i + 1) { name = n; skip = 1; extra = 7 }
            guard let target = weekdays[name] else { return nil }
            var n = skip + 1
            if skip == 0, at(i + 1) == "prochain" { n = 2; extra = 7 }
            // Today's weekday means next week.
            return offset(daysTo(target) + extra, i, n)
        }

        func numeric(_ i: Int) -> Span? {
            func num(_ k: Int) -> Int? { at(k).flatMap { $0.count <= 4 && $0.utf8.allSatisfy(isDigit) ? Int($0) : nil } }
            guard let a = num(i), let b = num(i + 1) else { return nil }
            // "2026 12 12".
            if w[i].count == 4, let y = year(w[i]), let c = num(i + 2), w[i + 2].count <= 2 {
                return dated(day: c, month: b, year: y, at: i, span: 3, yearFirst: true)
            }
            guard w[i].count <= 2, w[i + 1].count <= 2 else { return nil }
            // "12 12 2026", then "12 12".
            let y = at(i + 2).flatMap(year)
            var (d, m) = monthFirst ? (b, a) : (a, b)
            if m > 12, d <= 12 { swap(&d, &m) }
            return dated(day: d, month: m, year: y, at: i, span: 2)
        }

        /// "le 24", "the 3rd", "24th"; "early january", "mi janvier", "fin du mois"; "janvier 2027", "january".
        func vague(_ i: Int) -> Span? {
            if let n = dayNumber(w[i]), i > 0 && articles.contains(w[i - 1]) || w[i].hasOrdinalTail {
                for k in 0...62 {
                    let d = add(k, to: today)
                    if d.day == n { return k <= limit ? (d, i..<(i + 1)) : nil }
                }
            }
            if let day = partsOfMonth[w[i]] {
                var k = i + 1
                while let x = at(k), ["of", "de", "du", "the"].contains(x) { k += 1 }
                if let m = at(k).flatMap({ months[$0] }), let r = dated(day: day, month: m, year: at(k + 1).flatMap(year), at: i, span: k + 1 - i) {
                    return r
                }
                if let x = at(k), x == "mois" || x == "month", k > i + 1 {
                    let d = LocalDay(year: today.year, month: today.month, day: day)
                    return d >= today ? (d, i..<(k + 1)) : (add(monthLength(today.year, today.month) - today.day, to: today), i..<(k + 1))
                }
            }
            guard fullMonths.contains(w[i]), let m = months[w[i]] else { return nil }
            if m == today.month, at(i + 1).flatMap(year).map({ $0 == today.year }) ?? true {
                return (today, i..<(i + (at(i + 1).flatMap(year) == nil ? 1 : 2)))
            }
            return dated(day: 1, month: m, year: at(i + 1).flatMap(year), at: i, span: 1)
        }

        /// The day, or nil when it does not exist, is over `limit` days away or long past.
        func dated(day: Int, month: Int, year: Int?, at i: Int, span: Int, yearFirst: Bool = false) -> Span? {
            func near(_ d: LocalDay) -> Bool { (-maxDaysBack...limit).contains(days(from: today, to: d)) }
            var found: LocalDay?
            if let year {
                found = LocalDay(year: year, month: month, day: day)
            } else {
                let years = [today.year, today.year + 1].map { LocalDay(year: $0, month: month, day: day) }.filter(exists)
                found = years.first { $0 >= today }
                // Just past: "31 oct" on 1 November is yesterday, not a year away.
                if found.map({ !near($0) }) ?? true, let back = ([LocalDay(year: today.year - 1, month: month, day: day)] + years)
                    .first(where: { exists($0) && $0 < today && near($0) }) { found = back }
            }
            guard let found, exists(found), near(found) else { return nil }
            // A year written after the date is part of it.
            return (found, i..<(i + span + (year != nil && !yearFirst ? 1 : 0)))
        }

        private func holiday(_ i: Int) -> Span? {
            guard let forms = holidays[w[i]] else { return nil }
            for (rest, day) in forms where i + rest.count < w.count && zip(rest, w[(i + 1)...]).allSatisfy({ $0 == $1 }) {
                let around = [today.year - 1, today.year, today.year + 1].map { days(from: today, to: day($0)) }
                guard let n = around.first(where: { (0...limit).contains($0) }) ?? around.first(where: { (-maxDaysBack..<0).contains($0) })
                else { return nil }
                return (add(n, to: today), i..<(i + 1 + rest.count))
            }
            return nil
        }

        /// Days to the next `target` weekday after today (a week ahead when today is that weekday).
        private func daysTo(_ target: Int) -> Int {
            let delta = (target - weekday(of: today) + 7) % 7
            return delta == 0 ? 7 : delta
        }

        /// 0 on a Saturday or Sunday, else the days to Saturday.
        private var weekendOffset: Int {
            let w = weekday(of: today)
            return w == 1 || w == 7 ? 0 : 7 - w
        }

        private var nextMonth: LocalDay {
            today.month == 12 ? LocalDay(year: today.year + 1, month: 1, day: 1) : LocalDay(year: today.year, month: today.month + 1, day: 1)
        }
    }

    // MARK: Calendar

    /// Days since 1 January 1970, counted without `Calendar`: a keystroke reads many days.
    private static func number(_ d: LocalDay) -> Int {
        let y = d.month <= 2 ? d.year - 1 : d.year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (d.month + (d.month > 2 ? -3 : 9)) + 2) / 5 + d.day - 1
        return era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
    }

    static func add(_ n: Int, to d: LocalDay) -> LocalDay {
        let z = number(d) + n + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let month = mp < 10 ? mp + 3 : mp - 9
        return LocalDay(year: yoe + era * 400 + (month <= 2 ? 1 : 0), month: month, day: doy - (153 * mp + 2) / 5 + 1)
    }

    static func days(from a: LocalDay, to b: LocalDay) -> Int { number(b) - number(a) }

    /// `Calendar`'s weekday of `day`, Sunday 1.
    static func weekday(of day: LocalDay) -> Int { ((number(day) + 4) % 7 + 7) % 7 + 1 }

    private static func monthLength(_ y: Int, _ m: Int) -> Int {
        m == 2 ? (y % 4 == 0 && (y % 100 != 0 || y % 400 == 0) ? 29 : 28) : [4, 6, 9, 11].contains(m) ? 30 : 31
    }

    private static func exists(_ d: LocalDay) -> Bool {
        (1...12).contains(d.month) && d.day >= 1 && d.day <= monthLength(d.year, d.month)
    }

    private static func isDigit(_ b: UInt8) -> Bool { (0x30...0x39).contains(b) }

    /// 1 to 31, with an ordinal tail ("12th", "1er").
    private static func dayNumber(_ s: Substring) -> Int? {
        let digits = s.prefix { $0.isASCII && $0.isNumber }
        guard (1...2).contains(digits.count), let n = Int(digits), (1...31).contains(n) else { return nil }
        return digits.count == s.count || ordinals.contains(s.dropFirst(digits.count)) ? n : nil
    }

    private static func year(_ s: Substring) -> Int? {
        guard s.count == 4, let y = Int(s), (2000...2100).contains(y) else { return nil }
        return y
    }

    // MARK: Times

    /// How a time of day orders what is found: closest first, or only what leaves after or before it.
    enum TimeRule: Sendable { case around, after, before }

    struct TimeRead {
        /// Minutes after midnight.
        var minutes: Int
        var used: Range<Int>
        var rule: TimeRule = .around
        /// The words also say the day is today ("tonight", "ce matin").
        var isToday = false
    }

    /// The first time of day in `words`, and the indices it covers: a part of the day ("morning",
    /// "soir") or a clock time ("18h30", "6pm", "6 30 pm"), with the words leading to it ("after").
    static func timeOfDay(_ words: [Substring]) -> TimeRead? {
        for i in words.indices {
            if let r = part(words, i) ?? clock(words, i) { return withLead(r, words) }
        }
        return nil
    }

    private static func withLead(_ read: TimeRead, _ w: [Substring]) -> TimeRead {
        var r = read, lo = r.used.lowerBound
        while lo > 0 {
            switch w[lo - 1] {
            case "this", "ce", "cet", "cette": r.isToday = true
            case "the", "le", "du", "in", "at", "a", "around", "about", "vers", "environ", "circa", "on": break
            case "after", "apres", "past", "since": r.rule = .after
            case "before", "avant", "until", "by": r.rule = .before
            // "a partir de 18h", "des 18h".
            case "de" where lo > 1 && w[lo - 2] == "partir": r.rule = .after; lo -= 1
            case "des", "from": r.rule = .after
            default: r.used = lo..<r.used.upperBound; return r
            }
            lo -= 1
            // One rule word ends the lead: "to after 6pm" keeps "to" for its place.
            if r.rule != .around { break }
        }
        // "vol a partir de 18h": the "a" goes with it.
        if r.rule == .after, lo > 0, w[lo] == "partir", w[lo - 1] == "a" { lo -= 1 }
        r.used = lo..<r.used.upperBound
        return r
    }

    private static func part(_ w: [Substring], _ i: Int) -> TimeRead? {
        if w[i] == "apres", i + 1 < w.count, w[i + 1] == "midi" { return TimeRead(minutes: 900, used: i..<(i + 2)) }
        if w[i] == "tonight" || w[i] == "tonite" { return TimeRead(minutes: 1140, used: i..<(i + 1), isToday: true) }
        return partsOfDay[w[i]].map { TimeRead(minutes: $0, used: i..<(i + 1)) }
    }

    private static func clock(_ w: [Substring], _ i: Int) -> TimeRead? {
        let s = w[i]
        guard let b = s.utf8.first, isDigit(b) else { return nil }
        let lead = s.prefix { $0.isASCII && $0.isNumber }
        guard (1...2).contains(lead.count), let hour = Int(lead) else { return nil }
        let rest = s.dropFirst(lead.count)
        func at(_ k: Int) -> Substring? { k < w.count ? w[k] : nil }
        func twoDigits(_ k: Int) -> Int? {
            guard let x = at(k), x.count == 2, x.utf8.allSatisfy(isDigit), let m = Int(x), m < 60 else { return nil }
            // "18h 30 dec" is the evening of the 30th.
            return at(k + 1).map { months[$0] != nil } == true ? nil : m
        }
        // "18h", "18h30", "18 h 30", "18 heures 30", "7 oclock".
        var minute: Int?, end = i + 1, isClock = false
        if rest.first == "h" {
            let tail = rest.dropFirst()
            guard tail.isEmpty || (tail.count == 2 && Int(tail) != nil) else { return nil }
            isClock = true
            if tail.isEmpty { if let m = twoDigits(end) { minute = m; end += 1 } } else { minute = Int(tail) }
        } else if rest.isEmpty, let u = at(end), hourWords.contains(u) {
            isClock = true
            end += 1
            if let m = twoDigits(end) { minute = m; end += 1 }
        }
        if isClock {
            guard hour < 24, (minute ?? 0) < 60 else { return nil }
            // "6h du soir", "6:30 pm".
            if hour <= 12, let (h, n) = half(w, end, hour) { return TimeRead(minutes: h * 60 + (minute ?? 0), used: i..<(end + n)) }
            return TimeRead(minutes: hour * 60 + (minute ?? 0), used: i..<end)
        }
        // "6pm", "6 pm", "6 30pm", "6 30 pm" (the colon folded to a space), "8 du matin".
        func meridiem(_ h: Int, _ minute: Int, _ mark: Substring, _ used: Range<Int>) -> TimeRead? {
            guard (1...12).contains(h), minute < 60, mark == "am" || mark == "pm" else { return nil }
            return TimeRead(minutes: (h % 12 + (mark == "pm" ? 12 : 0)) * 60 + minute, used: used)
        }
        if !rest.isEmpty { return meridiem(hour, 0, rest, i..<(i + 1)) }
        guard let next = at(i + 1) else { return nil }
        if let r = meridiem(hour, 0, next, i..<(i + 2)) { return r }
        if (1...12).contains(hour), next == "du" || next == "in", let (h, n) = half(w, i + 1, hour) {
            return TimeRead(minutes: h * 60, used: i..<(i + 1 + n))
        }
        let m = next.prefix { $0.isASCII && $0.isNumber }
        guard m.count == 2, let minute = Int(m) else { return nil }
        let tail = next.dropFirst(2)
        if !tail.isEmpty { return meridiem(hour, minute, tail, i..<(i + 2)) }
        return at(i + 2).flatMap { meridiem(hour, minute, $0, i..<(i + 3)) }
    }

    /// "pm", "du soir", "in the evening" at `k` after `hour`: the hour of the day meant, and the words.
    private static func half(_ w: [Substring], _ k: Int, _ hour: Int) -> (hour: Int, words: Int)? {
        guard k < w.count else { return nil }
        if w[k] == "am" { return (hour % 12, 1) }
        if w[k] == "pm" { return (hour % 12 + 12, 1) }
        let n = w[k] == "du" || w[k] == "in" ? (k + 1 < w.count && w[k + 1] == "the" ? 2 : 1) : 0
        guard n > 0, k + n < w.count, let part = partsOfDay[w[k + n]] else { return nil }
        return (part < 720 ? hour % 12 : hour % 12 + 12, n + 1)
    }

    // MARK: Words

    static func isMonth(_ w: Substring) -> Bool { months[w] != nil }

    /// True for any word a day or a time of day is read from.
    static func isDateWord(_ w: Substring) -> Bool {
        isCalendarWord(w) || relativeDays[w] != nil || holidays[w] != nil || partsOfDay[w] != nil || partsOfMonth[w] != nil || w == "next"
    }

    /// Every name of a month, 1 to 12.
    static func names(ofMonth m: Int) -> [String] { months.filter { $0.value == m }.map { String($0.key) } }

    /// True for a weekday or month name on its own ("sun", "mer", "dec"): never an airport code.
    static func isCalendarWord(_ w: Substring) -> Bool { weekdays[w] != nil || months[w] != nil }

    /// True when `w` could be the start of a date word being typed ("dem", "vendr", "tomo").
    static func isStart(ofDateWord w: String) -> Bool { w.count >= 3 && starts.has(prefix: w) }

    /// The date word `w` misspells ("tommorow", "vendreid"), nil when none is close.
    static func corrected(_ w: Substring) -> Substring? {
        guard w.count >= 6, w.utf8.allSatisfy({ (0x61...0x7A).contains($0) }), !longWords.contains(w), !isDateWord(w) else { return nil }
        var best: (word: Substring, d: Int)?
        for word in longWords {
            guard word.first == w.first, let d = SearchText.wholeDistance(w, word, limit: min(2, w.count / 4)), d < (best?.d ?? .max) else { continue }
            best = (word, d)
        }
        return best?.word
    }

    private static let starts = PrefixIndex((Array(relativeDays.keys) + Array(weekdays.keys) + Array(fullMonths)).map { (String($0), 0) })

    /// The date words long enough to misspell and still be told.
    private static let longWords: Set<Substring> = Set((Array(relativeDays.keys) + Array(weekdays.keys) + Array(fullMonths) + ["prochain", "prochaine", "semaine", "semaines", "weekend"])
        .filter { $0.count >= 6 })

    private static let ordinals: Set<Substring> = ["st", "nd", "rd", "th", "er", "e", "eme", "ere"]
    private static let articles: Set<Substring> = ["le", "the", "du", "on", "el", "il", "den", "der", "am"]
    private static let feminine: Set<Substring> = ["semaine", "veille", "toussaint", "saint", "st", "ascension", "pentecote", "fin"]
    private static let leads: Set<Substring> = [
        "le", "the", "on", "du", "ce", "cet", "cette", "this", "au", "for", "pour", "of", "el", "am", "den",
    ]
    private static let hourWords: Set<Substring> = ["h", "heure", "heures", "oclock", "uhr", "hrs"]
    private static let partsOfMonth: [Substring: Int] = [
        "debut": 5, "early": 5, "beginning": 5, "start": 5, "mi": 15, "mid": 15, "middle": 15, "milieu": 15,
        "fin": 25, "late": 25, "end": 25,
    ]
    private static let partsOfDay: [Substring: Int] = [
        "morning": 480, "matin": 480, "matinee": 480, "midday": 720, "noon": 720, "midi": 720,
        "afternoon": 900, "aprem": 900, "evening": 1140, "soir": 1140, "soiree": 1140, "night": 1320, "nuit": 1320,
        "midnight": 0, "minuit": 0,
    ]
    private static let relativeDays: [Substring: Int] = [
        "today": 0, "aujourdhui": 0, "auj": 0, "hoy": 0, "heute": 0, "oggi": 0, "hoje": 0, "vandaag": 0,
        "tomorrow": 1, "tmrw": 1, "tmr": 1, "demain": 1, "manana": 1, "morgen": 1, "domani": 1, "amanha": 1,
        "surlendemain": 2, "ubermorgen": 2, "overmorgen": 2, "dopodomani": 2,
        "yesterday": -1, "hier": -1, "ayer": -1, "gestern": -1, "ieri": -1, "ontem": -1,
    ]
    /// Days in a unit.
    private static let units: [Substring: Int] = [
        "day": 1, "days": 1, "jour": 1, "jours": 1, "j": 1, "d": 1, "week": 7, "weeks": 7, "semaine": 7, "semaines": 7,
        "w": 7, "month": 30, "months": 30, "mois": 30,
    ]
    private static let numbers: [Substring: Int] = [
        "a": 1, "an": 1, "un": 1, "une": 1, "one": 1, "two": 2, "deux": 2, "three": 3, "trois": 3, "four": 4, "quatre": 4,
        "five": 5, "cinq": 5, "six": 6, "seven": 7, "sept": 7, "eight": 8, "huit": 8, "nine": 9, "neuf": 9, "ten": 10,
        "dix": 10, "quinze": 15, "vingt": 20,
    ]

    /// A holiday's words after its first, and its day in a year; the longest form first.
    private static let holidays: [Substring: [([Substring], @Sendable (Int) -> LocalDay)]] = {
        func fixed(_ m: Int, _ d: Int) -> @Sendable (Int) -> LocalDay { { LocalDay(year: $0, month: m, day: d) } }
        /// The `n`th `weekday` of a month, the last one when `n` is 0.
        func nth(_ n: Int, _ weekday: Int, _ month: Int) -> @Sendable (Int) -> LocalDay {
            { y in
                let first = LocalDay(year: y, month: month, day: 1)
                let one = 1 + (weekday - Self.weekday(of: first) + 7) % 7
                let last = one + 7 * ((monthLength(y, month) - one) / 7)
                return LocalDay(year: y, month: month, day: n == 0 ? last : one + 7 * (n - 1))
            }
        }
        let eve = fixed(12, 24), christmas = fixed(12, 25), last = fixed(12, 31), new = fixed(1, 1), love = fixed(2, 14)
        let sunday: @Sendable (Int) -> LocalDay = easter
        return [
            "christmas": [(["eve"], eve), (["day"], christmas), ([], christmas)], "xmas": [(["eve"], eve), ([], christmas)],
            "veille": [(["de", "noel"], eve), (["du", "nouvel", "an"], last)], "noel": [([], christmas)],
            "navidad": [([], christmas)], "weihnachten": [([], christmas)], "natale": [([], christmas)],
            "boxing": [(["day"], fixed(12, 26))],
            "new": [(["years", "eve"], last), (["year", "eve"], last), (["year", "s", "eve"], last), (["years", "day"], new),
                    (["years"], new), (["year"], new)],
            "nye": [([], last)], "reveillon": [([], last)], "saint": [(["sylvestre"], last), (["valentin"], love)],
            "st": [(["sylvestre"], last), (["valentin"], love)], "nouvel": [(["an"], new)],
            "jour": [(["de", "l", "an"], new), (["de", "lan"], new), (["de", "an"], new)],
            "valentines": [(["day"], love), ([], love)], "valentine": [([], love)],
            "easter": [(["monday"], { add(1, to: easter($0)) }), ([], sunday)], "paques": [([], sunday)], "ostern": [([], sunday)],
            "ascension": [([], { add(39, to: easter($0)) })], "pentecote": [([], { add(49, to: easter($0)) })],
            "thanksgiving": [([], nth(4, 5, 11))], "halloween": [([], fixed(10, 31))], "toussaint": [([], fixed(11, 1))],
            "bastille": [(["day"], fixed(7, 14))], "independence": [(["day"], fixed(7, 4))],
            "labor": [(["day"], nth(1, 2, 9))], "memorial": [(["day"], nth(0, 2, 5))],
        ]
    }()

    /// Easter Sunday of the Gregorian calendar (the anonymous computus).
    private static func easter(_ y: Int) -> LocalDay {
        let a = y % 19, b = y / 100, c = y % 100
        let d = (19 * a + b - b / 4 - (b - (b + 8) / 25 + 1) / 3 + 15) % 30
        let e = (32 + 2 * (b % 4) + 2 * (c / 4) - d - c % 4) % 7
        let f = d + e - 7 * ((a + 11 * d + 22 * e) / 451) + 114
        return LocalDay(year: y, month: f / 31, day: f % 31 + 1)
    }

    /// Folded month names and short forms to 1...12.
    private static let months: [Substring: Int] = {
        let names: [[Substring]] = [
            ["january", "jan", "janvier", "janv", "enero", "januar", "gennaio"],
            ["february", "feb", "fevrier", "fev", "fevr", "febrero", "februar", "febbraio"],
            ["march", "mar", "mars", "marzo", "marz"], ["april", "apr", "avril", "avr", "abril", "aprile"],
            ["may", "mai", "maggio"], ["june", "jun", "juin", "junio", "juni", "giugno"],
            ["july", "jul", "juillet", "juil", "julio", "juli", "luglio"], ["august", "aug", "aout", "agosto"],
            ["september", "sep", "sept", "septembre", "septiembre", "settembre"],
            ["october", "oct", "octobre", "octubre", "oktober", "ottobre"],
            ["november", "nov", "novembre", "noviembre"], ["december", "dec", "decembre", "diciembre", "dezember", "dicembre"],
        ]
        return Dictionary(uniqueKeysWithValues: names.enumerated().flatMap { n, forms in forms.map { ($0, n + 1) } })
    }()

    /// Months that stand for their first day when named alone: written in full, so "mar" stays a Tuesday.
    private static let fullMonths: Set<Substring> = Set(months.keys.filter { $0.count > 4 || ["may", "mai", "mars", "june", "juin", "july", "aout"].contains($0) })

    /// Folded weekday names and short forms to `Calendar`'s weekday, Sunday 1.
    private static let weekdays: [Substring: Int] = {
        let names: [[Substring]] = [
            ["sunday", "sun", "dimanche", "dim", "domingo", "sonntag", "domenica"],
            ["monday", "mon", "lundi", "lun", "lunes", "montag", "lunedi"],
            ["tuesday", "tue", "tues", "mardi", "mar", "martes", "dienstag", "martedi"],
            ["wednesday", "wed", "mercredi", "mer", "miercoles", "mittwoch", "mercoledi"],
            ["thursday", "thu", "thur", "thurs", "jeudi", "jeu", "jueves", "donnerstag", "giovedi"],
            ["friday", "fri", "vendredi", "ven", "viernes", "freitag", "venerdi"],
            ["saturday", "sat", "samedi", "sam", "sabado", "samstag", "sabato"],
        ]
        return Dictionary(uniqueKeysWithValues: names.enumerated().flatMap { n, forms in forms.map { ($0, n + 1) } })
    }()
}

private extension Substring {
    /// "24th", "1er", "3rd": never "2e", which is a terminal as often as a day.
    var hasOrdinalTail: Bool {
        guard let b = utf8.first, (0x30...0x39).contains(b) else { return false }
        return hasSuffix("th") || hasSuffix("st") || hasSuffix("nd") || hasSuffix("rd") || hasSuffix("er") || hasSuffix("eme")
    }
}
