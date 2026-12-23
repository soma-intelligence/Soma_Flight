import SwiftUI
import FlightCore

/// Wording and picks for the Aircraft Stats page over the core's `AircraftStats`. Nothing here counts:
/// it chooses the core's rows, labels them and formats them.
enum AircraftStatsCopy {
    /// "7 months" under a year, else "29 years"; singular for one.
    static func ageCopy(months: UInt32) -> String {
        if months < 12 { return months == 1 ? "1 month" : "\(months) months" }
        let years = months / 12
        return years == 1 ? "1 year" : "\(years) years"
    }

    /// "7 months old".
    static func ageOld(months: UInt32) -> String { ageCopy(months: months) + " old" }

    /// "1990s" for each of the core's decades, in its order.
    static func decadeLabels(_ decades: [DecadeCount]) -> [String] { decades.map { "\($0.decade)s" } }

    /// Ages need delivery dates: the core gives no median without facts, and every age section hides.
    static func showsAges(_ s: AircraftStats) -> Bool { s.medianAgeMonths != nil && s.newest != nil }

    /// `part` of `whole` in whole percent, half up; 0 when `whole` is 0.
    static func percent(_ part: UInt32, of whole: UInt32) -> Int {
        guard whole > 0 else { return 0 }
        return Int((200 * UInt64(part) + UInt64(whole)) / (2 * UInt64(whole)))
    }

    /// "8 flights · 90 hours" (hours rounded half up).
    static func flightsAndHours(_ t: TypeTally) -> String {
        let hours = (t.minutes + 30) / 60
        return "\(PassportFacts.count(t.flights)) \(t.flights == 1 ? "flight" : "flights") · "
            + "\(PassportFacts.count(hours)) \(hours == 1 ? "hour" : "hours")"
    }

    /// "2 flights".
    static func flights(_ n: UInt32) -> String { "\(PassportFacts.count(n)) \(n == 1 ? "flight" : "flights")" }

    /// "56% Boeing" from the core's top manufacturer share.
    static func makerChip(_ s: AircraftStats) -> String? {
        s.manufacturers.first.map { "\($0.percent)% \($0.key)" }
    }

    /// The type's name from the reference list, else its ICAO designator.
    static func typeName(_ icao: String?, reference: ReferenceData) -> String? {
        guard let icao else { return nil }
        return reference.type(icao)?.name ?? icao
    }

    /// Delivery day as "6/9/2022" (UTC, the day the fact stores).
    static func deliveryDay(_ seconds: Int64) -> String {
        Date(timeIntervalSince1970: TimeInterval(seconds))
            .formatted(Date.FormatStyle(date: .numeric, time: .omitted, timeZone: .gmt).locale(Locale(identifier: "en_US")))
    }

    /// Delivery year, "2022".
    static func deliveryYear(_ seconds: Int64) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .gmt
        return String(cal.component(.year, from: Date(timeIntervalSince1970: TimeInterval(seconds))))
    }

    // MARK: Types

    enum TypeMetric: String, CaseIterable, Identifiable, RankMetric {
        case flights = "Flights", time = "Time", distance = "Distance"
        var id: String { rawValue }
    }

    /// The core's type list for the metric, as ranked bars labelled with the ICAO designator.
    static func typeBars(_ s: AircraftStats, metric: TypeMetric, units: DistanceUnit) -> [RankedBar] {
        switch metric {
        case .flights:
            s.typesByFlights.map { RankedBar(id: $0.icaoType, label: .code($0.icaoType), value: Int($0.flights),
                                             caption: PassportFacts.count($0.flights)) }
        case .time:
            s.typesByMinutes.map { t in
                RankedBar(id: t.icaoType, label: .code(t.icaoType), value: Int(t.minutes),
                          caption: PassportFacts.hoursMinutes(t.minutes).map { "\($0.number)\($0.unit)" }.joined(separator: " "))
            }
        case .distance:
            s.typesByDistance.map { RankedBar(id: $0.icaoType, label: .code($0.icaoType), value: Int($0.distanceKm),
                                              caption: TravelFacts.distance(Int($0.distanceKm), units)) }
        }
    }

    /// "12 total aircraft", "1 aircraft".
    static func typesTotal(_ n: UInt32) -> (number: String, unit: String) {
        (PassportFacts.count(n), n == 1 ? " aircraft" : " total aircraft")
    }

    /// The page's blues: the type bars, and the age chart from light to deep.
    static let business = Color(red: 0x3F / 255, green: 0x8C / 255, blue: 0xF0 / 255)
    static let first = Color(red: 0x2A / 255, green: 0x5B / 255, blue: 0xD8 / 255)
    static let blue = first

    // MARK: Trip reasons

    struct Slice: Equatable {
        var label: String
        var count: UInt32
        var percent: Int
    }

    /// Personal, Business, and Crew once flown; empty when no flight carries a reason.
    static func reasons(_ s: AircraftStats) -> [Slice] {
        let r = s.reasons, total = r.personal + r.business + r.crew
        guard total > 0 else { return [] }
        return [("Personal", r.personal), ("Business", r.business), ("Crew", r.crew)]
            .filter { $0.0 != "Crew" || $0.1 > 0 }
            .map { Slice(label: $0.0, count: $0.1, percent: percent($0.1, of: total)) }
    }

    /// "Favorite seat", "20D (2 times)".
    static func favoriteSeat(_ s: AircraftStats) -> (title: String, value: String)? {
        s.favouriteSeat.map { ("Favorite seat", "\($0.seat) (\($0.flights) \($0.flights == 1 ? "time" : "times"))") }
    }

    // MARK: Tails

    /// "AF · B77W · Rambouillet": the airline's IATA code, the type and the airframe's name when known.
    static func tailLine(_ t: TailTally, reference: ReferenceData) -> String {
        let airline = t.airline.map { reference.airline($0)?.iata ?? $0 }
        return [airline, t.icaoType, t.name].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// The registering country from the registration's nationality mark (ICAO Annex 7), else the airline's
    /// country.
    static func tailCountry(_ t: TailTally, reference: ReferenceData) -> String? {
        registrationCountry(t.registration) ?? t.airline.flatMap { reference.airline($0)?.country }
    }

    /// ISO 3166 code for a registration's nationality mark: "F-GSQI" FR, "N370DN" US, "B-HNR" HK.
    static func registrationCountry(_ registration: String) -> String? {
        let r = registration.trimmingCharacters(in: .whitespaces).uppercased()
        guard !r.isEmpty else { return nil }
        if let dash = r.firstIndex(of: "-") {
            let mark = String(r[..<dash])
            let rest = r[r.index(after: dash)...]
            if mark == "B", let next = rest.first {
                if "HKL".contains(next) { return "HK" }
                if next == "M" { return "MO" }
                // Taiwan: five digits (B-18901) or a leading 0 (B-0001); China: four characters (B-1234, B-30AB).
                if next == "0" || (rest.count == 5 && rest.allSatisfy(\.isNumber)) { return "TW" }
                return "CN"
            }
            // Two marks share VP / VQ: the letter after the dash picks the territory.
            if let next = rest.first, let territory = territories[mark + "-" + String(next)] { return territory }
            return marks[mark]
        }
        // Marks written without a dash.
        for mark in ["JA", "HL", "N"] where r.hasPrefix(mark) { return marks[mark] }
        return nil
    }

    private static let marks: [String: String] = [
        "N": "US", "C": "CA", "F": "FR", "G": "GB", "D": "DE", "I": "IT", "EC": "ES", "EI": "IE", "PH": "NL",
        "OO": "BE", "HB": "CH", "OE": "AT", "SE": "SE", "LN": "NO", "OY": "DK", "OH": "FI", "SP": "PL", "OK": "CZ",
        "HA": "HU", "YR": "RO", "LZ": "BG", "SX": "GR", "TC": "TR", "CS": "PT", "LX": "LU", "TF": "IS", "9H": "MT",
        "5B": "CY", "4X": "IL", "A6": "AE", "A7": "QA", "A9C": "BH", "HZ": "SA", "9K": "KW", "A4O": "OM", "SU": "EG",
        "CN": "MA", "ZS": "ZA", "5Y": "KE", "ET": "ET", "5N": "NG", "VT": "IN", "AP": "PK", "9V": "SG", "9M": "MY",
        "HS": "TH", "PK": "ID", "RP": "PH", "VN": "VN", "JA": "JP", "HL": "KR", "VH": "AU", "ZK": "NZ", "XA": "MX",
        "XB": "MX", "XC": "MX", "PP": "BR", "PR": "BR", "PS": "BR", "PT": "BR", "PU": "BR", "LV": "AR", "CC": "CL",
        "HK": "CO", "OB": "PE", "YV": "VE", "HP": "PA", "TI": "CR", "YU": "RS", "9A": "HR", "S5": "SI", "UR": "UA",
        "RA": "RU", "UP": "KZ", "4K": "AZ", "4L": "GE", "EK": "AM", "4R": "LK", "S2": "BD", "EP": "IR", "JY": "JO",
        "OD": "LB", "7T": "DZ", "TS": "TN", "9G": "GH", "6V": "SN", "TU": "CI", "5H": "TZ", "3B": "MU", "8Q": "MV",
        "6Y": "JM", "C6": "BS", "8P": "BB", "9Y": "TT", "HI": "DO", "HC": "EC", "CX": "UY", "ZP": "PY", "CP": "BO",
        "9N": "NP", "M": "IM", "ES": "EE", "YL": "LV", "LY": "LT", "OM": "SK", "ER": "MD", "EW": "BY", "Z3": "MK",
        "E7": "BA", "ZA": "AL", "4O": "ME", "5R": "MG", "UK": "UZ", "XU": "KH", "ST": "SD",
    ]

    /// Overseas territories under the UK's VP / VQ / VR marks.
    private static let territories: [String: String] = [
        "VP-B": "BM", "VQ-B": "BM", "VP-C": "KY", "VR-C": "KY", "VP-L": "VG", "VP-A": "AI", "VP-M": "MS",
        "VQ-T": "TC", "VP-F": "FK",
    ]
}

// MARK: - Blueprint

/// The page's colours around the blueprint (the panel, grid and ink are `Theme.blueprint*`).
enum Blueprint {
    static let ink = Theme.blueprintInk
    static let navy = Color(red: 0x17 / 255, green: 0x2F / 255, blue: 0x5E / 255)
    /// The bar above the page, light blue.
    static let sky = Color(red: 0xCF / 255, green: 0xE0 / 255, blue: 0xF8 / 255)
    /// The most flown type's "9 flights · 42 hours" line: it sits where the page fade reaches its mid blue,
    /// so it needs a deeper ink than `navy` for 4.5:1 there.
    static let deepRGB: (r: Double, g: Double, b: Double) = (0x0B / 255, 0x17 / 255, 0x33 / 255)
    static let deep = Color(red: deepRGB.r, green: deepRGB.g, blue: deepRGB.b)
}

// MARK: - Header panel

/// Totals (aircraft, newest, oldest with their chips) and the most flown type over a light blue fade.
struct AircraftTotalsPanel: View {
    var stats: AircraftStats
    var mostFlownType: AircraftType?
    var mostFlownAirline: Airline?
    /// The next types by flights, each in the livery it was flown most in (`PassportStore.runnersUp`).
    var ranking: [AircraftRank] = []
    @Environment(\.reference) private var reference
    @ScaledMetric(relativeTo: .title) private var valueHeight: CGFloat = 36

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            totals
            if let most = stats.mostFlown { mostFlown(most) }
            if !ranking.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(ranking.enumerated()), id: \.element.tally.icaoType) { i, rank in
                        AircraftRankRow(place: i + 2, rank: rank)
                    }
                }
                .scaledPadding(.bottom, 12)
            }
        }
        .foregroundStyle(Blueprint.navy)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Counts only: the newest and oldest airframes have their own cards in the age section, with their
    /// picture and delivery day, so the header no longer repeats them (owner call 2026-11-18).
    private var totals: some View {
        let tails = UInt32(stats.tails.count)
        let makers = UInt32(stats.manufacturers.count)
        return HStack(alignment: .top, spacing: 8) {
            column("Aircraft types", value: PassportFacts.count(stats.totalTypes), number: Double(stats.totalTypes),
                   sub: nil, chip: nil, big: true)
            if tails > 0 {
                column("Airframes", value: PassportFacts.count(tails), number: Double(tails), sub: nil, chip: nil, big: true)
            }
            if makers > 0 {
                column("Makers", value: PassportFacts.count(makers), number: Double(makers),
                       sub: AircraftStatsCopy.makerChip(stats), chip: nil, big: true)
            }
        }
        .scaledPadding(.horizontal, 20)
        .scaledPadding(.top, 14)
    }

    private func column(_ title: String, value: String, number: Double, sub: String?, chip: String?, big: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(ui: title).scaledFont(15, weight: .semibold).lineLimit(1).minimumScaleFactor(0.8)
            // One value height in every column, so the chips line up.
            Text(ui: value).scaledFont(big ? 30 : 21, weight: .regular).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                .rollingDigits(number)
                .frame(minHeight: valueHeight, alignment: .bottomLeading)
            Text(sub ?? " ").scaledFont(13).monospacedDigit().opacity(sub == nil ? 0 : 0.75)
                .rollingDigits(sub.flatMap(Double.init))
            if let chip {
                Text(ui: chip)
                    .scaledFont(12, weight: .medium, design: .monospaced)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .opacity(0.7)
                    .scaledPadding(.horizontal, 8)
                    .scaledPadding(.vertical, 4)
                    .background(Capsule().fill(.white.opacity(0.45)))
                    .scaledPadding(.top, 12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func mostFlown(_ most: TypeTally) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Most flown aircraft").scaledFont(16, weight: .semibold)
            Text(mostFlownType?.name ?? most.icaoType)
                .scaledFont(40, weight: .regular)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(AircraftStatsCopy.flightsAndHours(most))
                .scaledFont(16, weight: .medium)
                .monospacedDigit()
                .rollingDigits(Double(most.flights))
                .foregroundStyle(Blueprint.deep)
            // As wide as the panel, like the reference's hero plane: up to 96 pt tall, no wider than 353 pt
            // (sized on the picture itself, so it never runs past a narrow panel's edges).
            AircraftImage(type: mostFlownType, airline: mostFlownAirline, fit: .width(353, maxHeight: 96))
                .frame(maxWidth: .infinity)
                .scaledPadding(.top, 12)
        }
        .scaledPadding(.horizontal, 20)
        .scaledPadding(.top, 30)
        .scaledPadding(.bottom, 16)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Ranking

/// One of the next most flown types: its place, name and "3 flights · 7 hours" at the left, its side view
/// in the livery it was flown most in at the right, cut by the panel's right edge (nose in view). Every row
/// draws its aircraft at the same scale (`pointsPerMetre`), so a widebody is larger than a regional jet as
/// it is on the ramp, and on the same line: the fuselages share one centreline down the list.
struct AircraftRankRow: View {
    var place: Int
    var rank: AircraftRank
    /// Dynamic Type's factor for the aircraft, held to 1.2 so the text keeps its column at large sizes.
    @ScaledMetric(relativeTo: .title) private var typeScale: CGFloat = 1

    /// Points per metre at the default text size: a narrowbody shows about four fifths of its length.
    static let pointsPerMetre: CGFloat = 6
    /// The window the aircraft shows through, at the default text size.
    static let planeWidth: CGFloat = 190
    static let planeHeight: CGFloat = 72
    /// Where the fuselage's centreline sits down the row: under the middle, since a fin rises further above
    /// it than an engine hangs below.
    static let centreline: CGFloat = 0.61

    var body: some View {
        let f = min(typeScale, 1.2)
        HStack(alignment: .center, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(place)")
                    .scaledFont(13, weight: .semibold, design: .monospaced)
                VStack(alignment: .leading, spacing: 1) {
                    Text(rank.type?.name ?? rank.tally.icaoType)
                        .scaledFont(19, weight: .regular)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(AircraftStatsCopy.flightsAndHours(rank.tally))
                        .scaledFont(13, weight: .medium)
                        .monospacedDigit()
                        .rollingDigits(Double(rank.tally.flights))
                }
            }
            .foregroundStyle(Blueprint.deep)
            .frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: Self.planeWidth * f, height: Self.planeHeight * f)
        }
        .scaledPadding(.leading, 20)
        .scaledPadding(.vertical, 8)
        // The aircraft starts near the panel's middle and runs past its right edge. It has the row's whole
        // height, padding included, and is cut at the row's edges only.
        .overlay(alignment: .trailing) {
            GeometryReader { geo in
                Color.clear
                    .overlay(alignment: .leading) {
                        AircraftImage(type: rank.type, airline: rank.airline, fit: .scale(pointsPerMetre: Self.pointsPerMetre * f))
                            .fixedSize()
                            .offset(y: geo.size.height * (Self.centreline - 0.5))
                    }
            }
            .frame(width: Self.planeWidth * f)
            .clipped()
        }
        .overlay(alignment: .top) {
            Rectangle().fill(Blueprint.navy.opacity(0.12)).frame(height: 1).scaledPadding(.leading, 20)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Number \(place), \(rank.type?.name ?? rank.tally.icaoType), "
                            + AircraftStatsCopy.flightsAndHours(rank.tally).replacingOccurrences(of: " · ", with: ", "))
    }
}

// MARK: - Sharing a drawing

/// The Share of a blueprint drawing: the glyph alone, in the drawing's ink, with a 44 pt target. The image is
/// the drawing on its paper. Hidden inside a shared image.
struct BlueprintShareButton<Content: View>: View {
    var title: String
    @ViewBuilder var content: () -> Content
    @Environment(\.isSharedSection) private var shared

    var body: some View {
        if !shared {
            SectionShareButton(title: title, glyphInk: Blueprint.ink) { BlueprintPanel(content: content) }
        }
    }
}

extension View {
    /// Puts a drawing's Share at the end of its title line.
    func blueprintShare<Content: View>(_ title: String, @ViewBuilder content: @escaping () -> Content) -> some View {
        modifier(BlueprintShareLine(title: title, drawing: content))
    }
}

private struct BlueprintShareLine<Drawing: View>: ViewModifier {
    var title: String
    var drawing: () -> Drawing
    @Environment(\.isSharedSection) private var shared

    func body(content: Content) -> some View {
        HStack(spacing: 0) {
            content
            BlueprintShareButton(title: title, content: drawing)
        }
        .scaledPadding(.trailing, shared ? 20 : 6)
    }
}

// MARK: - Frequented tail

/// The aircraft's tail, from its photoreal side view, at the left, the most flown registration at the right with its flag, airline, name,
/// type and age.
struct FrequentedTailPanel: View {
    var tail: TailTally
    var ageMonths: UInt32?
    /// Every tail flown, for the repeat facts under the drawing.
    var tails: [TailTally] = []
    @Environment(\.reference) private var reference

    /// Airframes boarded more than once, and boardings of an airframe already flown.
    static func repeats(_ tails: [TailTally]) -> (again: Int, returns: Int) {
        let again = tails.filter { $0.flights > 1 }
        return (again.count, again.reduce(0) { $0 + Int($1.flights) - 1 })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Detail B · Tail").scaledFont(11, weight: .semibold, design: .monospaced)
                    .textCase(.uppercase).tracking(0.8)
                    .foregroundStyle(Blueprint.ink)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
            }
            .blueprintShare("Frequented tail") { self }
            .scaledPadding(.leading, 20)
            HStack(alignment: .center, spacing: 0) {
                GeometryReader { geo in
                    let rise = geo.size.height * 0.55
                    AircraftTail(type: tail.icaoType.flatMap(reference.type), airline: tail.airline.flatMap { reference.airline($0) }, rise: rise)
                        .padding(.top, rise)
                }
                    .aspectRatio(1.8, contentMode: .fit)
                    .accessibilityHidden(true)
                    // The barrel fades in from the panel edge instead of stopping on a hard cut.
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.35)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tail.flights > 1 ? "Frequented tail" : "No airframe twice yet").scaledFont(15, weight: .semibold)
                    Text(AircraftStatsCopy.flights(tail.flights)).scaledFont(30).monospacedDigit()
                        .rollingDigits(Double(tail.flights))
                    HStack(spacing: 10) {
                        CountryFlag(code: AircraftStatsCopy.tailCountry(tail, reference: reference), size: 22)
                        if let airline = tail.airline { AirlineTailMark(airline: airline, size: 30) }
                    }
                    .scaledPadding(.top, 8)
                    Text(ui: tail.registration).scaledFont(19, weight: .bold).scaledPadding(.top, 6)
                    if let name = tail.name { Text(ui: name).scaledFont(15).opacity(0.85) }
                    Text(ui: detailLine).scaledFont(13).opacity(0.85).fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(Blueprint.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .scaledPadding(.trailing, 16)
                .accessibilityElement(children: .combine)
            }
            .scaledPadding(.top, 10)
            if tails.count > 1 { repeatTable }
        }
        .scaledPadding(.vertical, 22)
    }

    private var repeatTable: some View {
        let r = Self.repeats(tails)
        let cells: [(String, Int)] = [("Flown again", r.again), ("Return trips", r.returns)]
        return HStack(spacing: 0) {
            ForEach(Array(cells.enumerated()), id: \.offset) { i, cell in
                VStack(alignment: .leading, spacing: 4) {
                    Text(ui: cell.0).scaledFont(11, weight: .semibold, design: .monospaced)
                        .textCase(.uppercase).tracking(0.6).lineLimit(1).minimumScaleFactor(0.7).opacity(0.8)
                    Text(PassportFacts.count(cell.1)).scaledFont(24).monospacedDigit().lineLimit(1)
                        .rollingDigits(Double(cell.1))
                        .opacity(cell.1 == 0 ? 0.45 : 1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .scaledPadding(.horizontal, 8)
                .scaledPadding(.vertical, 8)
                .overlay(alignment: .leading) {
                    if i > 0 { Rectangle().fill(Theme.blueprintInk.opacity(0.45)).frame(width: 0.75) }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(cell.0), \(cell.1)")
            }
        }
        .foregroundStyle(Blueprint.ink)
        .overlay(Rectangle().stroke(Theme.blueprintInk.opacity(0.7), lineWidth: 0.75))
        .scaledPadding(.horizontal, 20)
        .scaledPadding(.top, 16)
    }

    private var detailLine: String {
        [AircraftStatsCopy.typeName(tail.icaoType, reference: reference), ageMonths.map(AircraftStatsCopy.ageOld)]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

// MARK: - Cabin

/// The cabin over the store's seat classes, positions and favourite seat, as a technical drawing: the plan
/// of the most flown type's family with its class zones, the class table under it, then the half section
/// A-A with the seat counts lettered over the seats. At accessibility sizes the drawing gives way to the
/// text plan (`CabinPlan`), which reflows.
struct CabinPanel: View {
    var stats: AircraftStats
    /// The most flown type, whose family the plan draws.
    var type: AircraftType? = nil
    @Environment(\.dynamicTypeSize) private var typeSize
    static let shareTitle = "Class and seat"

    static func hasClasses(_ s: AircraftStats) -> Bool { CabinPlan.hasClasses(s.seatClasses) }

    static func hasSeats(_ s: AircraftStats) -> Bool {
        CabinPlan.hasSeats(s.seatPositions, hasFavourite: s.favouriteSeat != nil)
    }

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .trailing, spacing: 0) {
                BlueprintShareButton(title: Self.shareTitle) { self }.scaledPadding(.trailing, 8)
                CabinPlan(classes: stats.seatClasses, positions: stats.seatPositions,
                          favourite: AircraftStatsCopy.favoriteSeat(stats))
            }
            .scaledPadding(.vertical, 22)
        } else {
            CabinBlueprint(stats: stats, family: PlanFamily(type?.family), typeName: type?.name)
                .scaledPadding(.vertical, 18)
        }
    }
}

/// The drawing sheet itself: title block, plan, class table, half section.
struct CabinBlueprint: View {
    var stats: AircraftStats
    var family: PlanFamily
    var typeName: String?

    /// Class table rows in the bar's order, with the letter the plan's zones carry and the share of every
    /// flight whose class is known. Private joins once flown.
    static func classRows(_ c: SeatClassCounts) -> [(code: String, name: String, count: UInt32, percent: Int)] {
        let rows = [("Y", "Eco", c.economy), ("W", "Eco+", c.premiumEconomy), ("J", "Business", c.business), ("F", "First", c.first)]
            + (c.private > 0 ? [("P", "Private", c.private)] : [])
        let total = rows.reduce(0) { $0 + $1.2 }
        return rows.map { ($0.0, $0.1, $0.2, AircraftStatsCopy.percent($0.2, of: total)) }
    }

    /// The seats of the drawn group, window first, with their share of every seat flown. One seat a side (a
    /// business jet's club seats) is window and aisle at once: it takes every count.
    static func seats(_ p: PositionCounts, abreast: Int) -> [(name: String, count: UInt32, percent: Int)] {
        let rows: [(String, UInt32)] = switch abreast {
        case 1: [("Window", p.window + p.middle + p.aisle)]
        case 2: [("Window", p.window), ("Aisle", p.aisle)]
        default: [("Window", p.window), ("Middle", p.middle), ("Aisle", p.aisle)]
        }
        let total = CabinPlan.seatTotal(p)
        return rows.map { ($0.0, $0.1, AircraftStatsCopy.percent($0.1, of: total)) }
    }

    /// Zones front to back for the plan.
    static func zones(_ c: SeatClassCounts) -> [(code: String, share: Double)] {
        [("F", Double(c.first)), ("J", Double(c.business)), ("W", Double(c.premiumEconomy)), ("Y", Double(c.economy))]
    }

    /// The positions a narrower group does not draw on their own, written beside it once flown: the middle
    /// seat of a pair, every position of a single seat.
    static func undrawn(_ p: PositionCounts, abreast: Int) -> [(name: String, count: UInt32, percent: Int)] {
        let all = seats(p, abreast: 3).filter { $0.count > 0 }
        return abreast >= 3 ? [] : abreast == 2 ? all.filter { $0.name == "Middle" } : all
    }

    var body: some View {
        let classes = stats.seatClasses
        let p = stats.seatPositions
        VStack(alignment: .leading, spacing: 0) {
            titleBlock
            if CabinPanel.hasClasses(stats) || CabinPanel.hasSeats(stats) {
                CabinCutaway(family: family) { favouriteSeat }
                    .scaledPadding(.top, 6)
            }
            if CabinPanel.hasClasses(stats) { classTable(classes) }
            if CabinPanel.hasSeats(stats) {
                let seats = Self.seats(p, abreast: family.plan.layout[0])
                HStack(alignment: .top, spacing: 14) {
                    HalfSection(family: family, counts: seats.map { PassportFacts.count($0.count) },
                                shares: seats.map { "\($0.percent)%" }, names: seats.map(\.name))
                        .frame(maxWidth: 220)
                        .clipped()
                    VStack(alignment: .leading, spacing: 14) {
                        caption("Section A-A", "Looking forward")
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Self.undrawn(p, abreast: family.plan.layout[0]), id: \.name) { seat in
                                Text("\(UIText.localized(seat.name)) \(CabinPlan.countAndShare(seat.count, of: CabinPlan.seatTotal(p)))")
                                    .scaledFont(13).monospacedDigit()
                                    .rollingDigits(Double(seat.count))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scaledPadding(.horizontal, 20)
                .scaledPadding(.top, 22)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(Text(verbatim: Self.seats(p, abreast: 3)
                    .map { "\(UIText.localized($0.name)) \($0.count), \($0.percent)%" }.joined(separator: "; ")))
            }
            if let cockpit = CabinPlan.cockpitLine(p) {
                HStack(spacing: 8) {
                    Text("Cockpit").scaledFont(13, weight: .semibold)
                    Text(ui: cockpit).scaledFont(13).monospacedDigit()
                }
                .scaledPadding(.horizontal, 20)
                .scaledPadding(.top, 12)
                .accessibilityElement(children: .combine)
            }
        }
        .foregroundStyle(Theme.blueprintInk)
    }

    /// The favourite seat, written inside the cutaway's cabin.
    @ViewBuilder private var favouriteSeat: some View {
        if let fav = AircraftStatsCopy.favoriteSeat(stats) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(ui: fav.title).scaledFont(12, weight: .semibold)
                    Text(fav.value.drop { $0 != "(" }.trimmingCharacters(in: CharacterSet(charactersIn: "()")))
                        .scaledFont(12).monospacedDigit().opacity(0.8)
                        .rollingDigits(stats.favouriteSeat.map { Double($0.flights) })
                }
                Text(stats.favouriteSeat?.seat ?? "")
                    .scaledFont(28, weight: .regular, design: .monospaced)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityElement(children: .combine)
        }
    }

    private func caption(_ title: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(ui: title).scaledFont(11, weight: .semibold, design: .monospaced).textCase(.uppercase).tracking(0.8)
            Text(ui: sub).scaledFont(11, design: .monospaced).opacity(0.7)
        }
        .accessibilityHidden(true)
    }

    /// "PLAN · NARROWBODY TWIN" at the left, the type at the right, over a hairline.
    private var titleBlock: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Plan · \(family.title)").scaledFont(11, weight: .semibold, design: .monospaced).textCase(.uppercase).tracking(0.8)
            Spacer(minLength: 8)
            if let typeName {
                Text(ui: typeName).scaledFont(11, design: .monospaced).lineLimit(1).minimumScaleFactor(0.7).opacity(0.75)
            }
        }
        .accessibilityHidden(true)
        .blueprintShare(CabinPanel.shareTitle) { self }
        .scaledPadding(.leading, 20)
        .scaledPadding(.bottom, 4)
    }

    /// One ruled cell per class, like a drawing's parts list: the zone letter in a circle, the name, the count.
    private func classTable(_ c: SeatClassCounts) -> some View {
        let rows = Self.classRows(c)
        return HStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(ui: row.code)
                            .scaledFont(10, weight: .bold, design: .monospaced)
                            .frame(width: 17, height: 17)
                            .overlay(Circle().stroke(Theme.blueprintInk.opacity(0.8), lineWidth: 0.75))
                        Text(ui: row.name).scaledFont(13).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    Text(PassportFacts.count(row.count))
                        .scaledFont(24, weight: .regular)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .rollingDigits(Double(row.count))
                        .opacity(row.count == 0 ? 0.45 : 1)
                    Text("\(row.percent)%")
                        .scaledFont(13)
                        .monospacedDigit()
                        .rollingDigits(Double(row.percent))
                        .opacity(row.count == 0 ? 0 : 0.85)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .scaledPadding(.horizontal, 8)
                .scaledPadding(.vertical, 8)
                .overlay(alignment: .leading) {
                    if i > 0 { Rectangle().fill(Theme.blueprintInk.opacity(0.45)).frame(width: 0.75) }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "\(UIText.localized(row.name)), \(row.count), \(row.percent)%"))
            }
        }
        .overlay(Rectangle().stroke(Theme.blueprintInk.opacity(0.7), lineWidth: 0.75))
        .scaledPadding(.horizontal, 20)
        .scaledPadding(.top, 6)
    }
}
