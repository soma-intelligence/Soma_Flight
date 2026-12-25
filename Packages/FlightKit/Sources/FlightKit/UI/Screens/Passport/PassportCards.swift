import SwiftUI

/// The deep blue card with the totals for the chosen period. The whole card opens the full Passport.
struct PassportCard: View {
    var stats: PassportStats
    /// The year of the figures; nil for all of them.
    var year: Int? = nil
    var units: Units
    /// The lines between the headline and the foot row (`PassportCardFacts`), on the Passport tab only.
    var facts: [CardFact] = []
    var onOpen: () -> Void = {}

    static let ink = Color.white
    static let soft = Color(red: 0.76, green: 0.74, blue: 1.0)
    /// Every card on the Passport tab.
    static let radius: CGFloat = 20

    var body: some View {
        Button(action: onOpen) { face() }
            .buttonStyle(CardPressStyle(cornerRadius: Self.radius))
            .accessibilityLabel("Soma Flight Passport, all flight stats")
            .accessibilityValue(Text(verbatim: PassportCardFacts.spoken(
                headline: Format.words("\(stats.flights) flights, \(TravelFacts.distance(stats.distanceKm, units.distance))"),
                facts)))
            .cardShare("Passport", ink: Self.ink) { face(row: false) }
    }

    /// The gap between two figures side by side.
    static let columnGap: CGFloat = 14

    /// The card without its button, also what the full Passport page shows and shares. `framed: false`
    /// leaves out the card's own fill and rim, for the Passport page's header panel that draws its own.
    /// Without the `row` the captions go too: that page's sections say them.
    func face(row: Bool = true, framed: Bool = true) -> some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: YearInReviewFacts.heading(year))
                .scaledFont(22, weight: .medium)
                .fontWidth(.condensed)
                .foregroundStyle(Self.ink)
                .lineLimitUnlessLargeText(1)
                .minimumScaleFactor(0.6)
                .scaledPadding(.trailing, 44)
            HStack(spacing: 6) {
                ChipMark(color: Self.soft.opacity(0.85), width: 15)
                Text(verbatim: YearInReviewFacts.languages).scaledFont(13, weight: .medium).fontWidth(.condensed)
            }
            .foregroundStyle(Self.soft)
            .lineLimitUnlessLargeText(1)
            .scaledPadding(.top, 3)
            .scaledPadding(.bottom, 18)
            // A real gap between the columns (their minimum widths are less by as much, so the default
            // layout is unchanged): with none, labels that outgrow their minimum at large text sizes ran
            // into each other ("AIRPORTSAIRLINES") instead of dropping to the stacked layout.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: Self.columnGap) {
                    flightsStat(caption: row).frame(minWidth: 112 - Self.columnGap, alignment: .leading)
                    distanceStat(caption: row)
                }
                VStack(alignment: .leading, spacing: 12) { flightsStat(caption: row); distanceStat(caption: row) }
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: Self.columnGap) {
                    stat("Flight time", TravelFacts.flightTime(stats.flightTime))
                        .frame(minWidth: 112 - Self.columnGap, alignment: .leading)
                    stat("Airports", "\(stats.airports)")
                        .frame(minWidth: 84 - Self.columnGap, alignment: .leading)
                    stat("Airlines", "\(stats.airlines)")
                    Spacer(minLength: 0)
                }
                VStack(alignment: .leading, spacing: 12) {
                    stat("Flight time", TravelFacts.flightTime(stats.flightTime))
                    stat("Airports", "\(stats.airports)")
                    stat("Airlines", "\(stats.airlines)")
                }
            }
            .scaledPadding(.top, 12)
            if row {
                CardFactList(facts: facts, ink: Self.ink, soft: Self.soft)
                CardRow(title: "All Flight Stats", fill: .white.opacity(0.12), ink: Self.ink)
                    .scaledPadding(.top, 18)
            }
        }
        .monospacedDigit()
        .rollingDigits()
        .scaledPadding(.horizontal, 18)
        .scaledPadding(.top, 20)
        .scaledPadding(.bottom, row ? 16 : 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { if framed { Self.background } }
        .clipShape(shape)
        .overlay { if framed { shape.strokeBorder(.white.opacity(0.12), lineWidth: 1) } }
    }

    private func flightsStat(caption: Bool) -> some View {
        stat("Flights", "\(stats.flights)", big: true, caption: caption ? YearInReviewFacts.longHauls(stats.longHaul) : nil,
             value: Double(stats.flights))
    }

    private func distanceStat(caption: Bool) -> some View {
        stat("Distance", TravelFacts.distance(stats.distanceKm, units.distance), big: true,
             caption: caption && stats.distanceKm > 0 ? TravelFacts.aroundTheWorld(stats.distanceKm) : nil,
             value: Double(stats.distanceKm))
    }

    static var background: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.13, green: 0.03, blue: 0.36), Color(red: 0.07, green: 0.05, blue: 0.34)],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Color(red: 0.03, green: 0.22, blue: 0.62), .clear],
                           center: UnitPoint(x: 0.02, y: 0.8), startRadius: 0, endRadius: 260)
            RadialGradient(colors: [Color(red: 0.22, green: 0.34, blue: 0.58).opacity(0.85), .clear],
                           center: UnitPoint(x: 0.95, y: 1.08), startRadius: 0, endRadius: 240)
        }
    }

    /// `number` sets which way the figure rolls when the period changes.
    private func stat(_ label: String, _ value: String, big: Bool = false, caption: String? = nil,
                      value number: Double? = nil) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: UIText.localized(label).uppercased())
                .scaledFont(15)
                .fontWidth(.condensed)
                .foregroundStyle(Self.soft)
                .fixedSize(horizontal: true, vertical: false)
            Text(ui: value)
                .scaledFont(big ? 34 : 24, weight: .bold)
                .foregroundStyle(Self.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .rollingDigits(number)
            if let caption {
                Text(ui: caption)
                    .scaledFont(15)
                    .foregroundStyle(Self.soft)
                    .lineLimit(1)
            }
        }
    }
}

/// The red card: time lost to delays and how late the delayed flights were. The whole card opens the
/// delay stats page.
struct DelaysCard: View {
    /// The Delay Report's figures, so the card and the report page agree (any minute after schedule is late).
    var report: DelayReport
    /// The lines between the headline and the foot row (`PassportCardFacts`), on the Passport tab only.
    var facts: [CardFact] = []
    var onOpen: () -> Void = {}

    static let soft = Color(red: 1.0, green: 0.72, blue: 0.70)

    var body: some View {
        let lost = TravelFacts.delayLost(.seconds(Int64(report.lostMinutes) * 60))
        Button(action: onOpen) { face() }
            .buttonStyle(CardPressStyle(cornerRadius: PassportCard.radius))
            .accessibilityLabel("Delays, all delay stats")
            .accessibilityValue(Text(verbatim: PassportCardFacts.spoken(headline: "\(lost.value) \(lost.caption)", facts)))
            .cardShare("Delays", ink: .white) { face(row: false) }
    }

    /// The card without its button, also the delay page's header and what it shares.
    func face(row: Bool = true) -> some View {
        let lost = TravelFacts.delayLost(.seconds(Int64(report.lostMinutes) * 60))
        return VStack(alignment: .leading, spacing: 0) {
            Text(ui: lost.value)
                .scaledFont(64, weight: .bold)
                .monospacedDigit()
                .rollingDigits(Double(report.lostMinutes))
                .foregroundStyle(.white)
                .scaledPadding(.bottom, -4)
            Text(ui: lost.caption)
                .scaledFont(20, weight: .semibold)
                .rollingDigits()
                .foregroundStyle(.white)
            Text(TravelFacts.delayedAverageLine(report.averageLateMinutes, delayed: report.lateArrivals.late))
                .scaledFont(17)
                .monospacedDigit()
                .rollingDigits()
                .foregroundStyle(Self.soft)
                .scaledPadding(.top, 4)
            if row {
                CardFactList(facts: facts, ink: .white, soft: Self.soft)
                CardRow(title: "All Delay Stats", fill: .white.opacity(0.13), ink: .white)
                    .scaledPadding(.top, 18)
            }
        }
        .scaledPadding(.horizontal, 18)
        .scaledPadding(.top, 14)
        .scaledPadding(.bottom, row ? 16 : 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Self.background)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.10), lineWidth: 1))
    }

    static var background: some View {
        ZStack {
            Color(red: 0.29, green: 0.02, blue: 0.03)
            RadialGradient(colors: [Color(red: 0.70, green: 0.07, blue: 0.08), .clear],
                           center: UnitPoint(x: 0, y: 0.1), startRadius: 0, endRadius: 270)
            RadialGradient(colors: [Color(red: 0.45, green: 0.15, blue: 0.12), .clear],
                           center: UnitPoint(x: 1.0, y: 1.1), startRadius: 0, endRadius: 240)
        }
    }
}

/// The pale card with the aircraft flown most, drawn for the airline that flew it most for the user.
/// The whole card opens the aircraft stats page.
struct AircraftCard: View {
    var typeCode: String
    var type: AircraftType?
    var airline: Airline?
    var count: Int
    /// The lines between the headline and the foot row (`PassportCardFacts`), on the Passport tab only.
    var facts: [CardFact] = []
    var onOpen: () -> Void = {}

    static let ink = Color(red: 0.11, green: 0.18, blue: 0.34)

    var body: some View {
        Button(action: onOpen) { face() }
            .buttonStyle(CardPressStyle(cornerRadius: PassportCard.radius))
            .accessibilityLabel("Most flown aircraft, all aircraft stats")
            .accessibilityValue(Text(verbatim: PassportCardFacts.spoken(headline: "\(name), \(flightsText)", facts)))
            .cardShare("Most flown aircraft", ink: Self.ink) { face(row: false) }
    }

    private var name: String { type?.name ?? TravelFacts.aircraftName(typeCode) }
    private var flightsText: String { YearInReviewFacts.times(count) }

    /// The card without its button, also the aircraft page's hero.
    func face(row: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Most flown aircraft")
                .scaledFont(20, weight: .semibold)
                .foregroundStyle(Self.ink)
            Text(ui: name)
                .scaledFont(32)
                .foregroundStyle(Self.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .scaledPadding(.top, 2)
            Text(ui: flightsText)
                .scaledFont(17)
                .monospacedDigit()
                .rollingDigits(Double(count))
                .foregroundStyle(Self.ink.opacity(0.6))
                .scaledPadding(.top, 2)
            AircraftImage(type: type, airline: airline, height: 72)
                .frame(maxWidth: .infinity)
                .scaledPadding(.top, 14)
            if row {
                CardFactList(facts: facts, ink: Self.ink, soft: Self.ink.opacity(0.75))
                CardRow(title: "All Aircraft Stats", fill: Self.ink.opacity(0.07), ink: Self.ink)
                    .scaledPadding(.top, 14)
            }
        }
        .scaledPadding(.horizontal, 18)
        .scaledPadding(.top, 20)
        .scaledPadding(.bottom, row ? 16 : 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Self.background)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    static var background: some View {
        LinearGradient(colors: [Color(red: 0.87, green: 0.85, blue: 0.96), Color(red: 0.76, green: 0.85, blue: 0.95)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

private extension View {
    /// The share glyph in a Passport card's corner: a button of its own over the card's.
    func cardShare<Face: View>(_ title: String, ink: Color, @ViewBuilder face: @escaping () -> Face) -> some View {
        overlay(alignment: .topTrailing) {
            SectionShareButton(title: title, glyphInk: ink, content: face).scaledPadding(.top, 8).scaledPadding(.trailing, 6)
        }
    }
}

/// The row at the foot of a Passport card: "All flight stats" and a chevron on a tinted bar. Part of
/// the card's one button, not a button of its own.
struct CardRow: View {
    var title: String
    var fill: Color
    var ink: Color

    var body: some View {
        HStack {
            Text(ui: title).scaledFont(17, weight: .medium)
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").scaledFont(15, weight: .semibold).opacity(0.8)
        }
        .foregroundStyle(ink)
        .scaledPadding(.horizontal, 14)
        .frame(minHeight: 44)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(fill))
    }
}

/// Past flights: sort chips, then groups (years for the date sort) with their rows. With `actions`, the
/// header offers Add Past Flight and Import, and a flight the traveller added has Edit and Delete on its
/// row; archived flights are read only. A tap on any row calls `onOpen` (the flight replay) when set.
struct PastFlightsSection: View {
    var flights: [PastFlight]
    var lookup: (String) -> Airport?
    @Binding var sort: TravelFacts.Sort
    var actions: PastFlightActions? = nil
    var onOpen: ((PastFlight) -> Void)? = nil
    /// The row whose Delete was picked: its confirmation opens from that row, not from the screen.
    @State private var confirmingDelete: PastFlight.ID?
    @State private var searching = false
    @State private var query = ""
    @FocusState private var typing: Bool
    /// One line a flight instead of two.
    @AppStorage("passport.compactFlights") private var compact = false
    @Environment(\.airportStaticControls) private var staticControls

    /// Delete picked: at once when an Undo follows, else the row's confirmation first.
    private func askDelete(_ f: PastFlight, _ actions: PastFlightActions) {
        if actions.undoable { actions.delete(f) } else { confirmingDelete = f.id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Past Flights")
                    .scaledFont(22, weight: .bold)
                    .foregroundStyle(Theme.primary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                HStack(spacing: 2) {
                    density("Comfortable", "equal", on: !compact) { compact = false }
                    density("Compact", "line.3.horizontal", on: compact) { compact = true }
                }
                if let actions { PastFlightAddMenu(actions: actions) }
            }
            .scaledPadding(.horizontal, 20)
            if searching { searchField.scaledPadding(.horizontal, 16).scaledPadding(.top, 12) }
            HorizontalStrip(scrolls: !staticControls) {
                HStack(spacing: 2) {
                    Button { toggleSearch() } label: {
                        Image(systemName: "magnifyingglass")
                            .scaledFont(15, weight: .semibold)
                            .foregroundStyle(searching ? Theme.background : Theme.primary)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(searching ? Theme.primary : Theme.pill))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .minTapTarget(shape: Circle())
                    .accessibilityLabel(Text("Search past flights"))
                    .accessibilityAddTraits(searching ? .isSelected : [])
                    .accessibilityIdentifier("passport.search")
                    ForEach(TravelFacts.Sort.allCases, id: \.self) { s in
                        Button { sort = s } label: {
                            Text(verbatim: UIText.localized(s.title) + (s == .date && sort == .date ? " \u{2193}" : ""))
                                .scaledFont(15, weight: sort == s ? .semibold : .medium)
                                .foregroundStyle(sort == s ? Theme.primary : Theme.secondary)
                                .scaledPadding(.horizontal, 13)
                                .frame(minHeight: 32)
                                .background(Capsule().fill(sort == s ? Theme.pill : .clear))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(sort == s ? .isSelected : [])
                    }
                }
                .scaledPadding(.horizontal, 14)
            }
            .scaledPadding(.top, 12)
            .scaledPadding(.bottom, 10)

            // Rows come and go with the year: they swap at once, outside the period's animation.
            VStack(alignment: .leading, spacing: 0) {
                let shown = query.isEmpty ? flights : flights.filter { TravelFacts.matches($0, query, airport: lookup) }
                if shown.isEmpty, !query.isEmpty {
                    Text("No flight matches").scaledFont(15).foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity).scaledPadding(.vertical, 28)
                }
                ForEach(TravelFacts.groups(shown, by: sort, city: city)) { group in
                    HStack {
                        Text(ui: group.title).scaledFont(17, weight: .bold).foregroundStyle(Theme.primary)
                        Spacer()
                        Text(verbatim: YearInReviewFacts.times(group.flights.count).uppercased())
                            .scaledFont(13, weight: .semibold)
                            .foregroundStyle(Theme.secondary)
                    }
                    .scaledPadding(.horizontal, 20)
                    .scaledPadding(.top, 18)
                    .scaledPadding(.bottom, 10)
                    .accessibilityElement(children: .combine)
                    ForEach(group.flights) { f in
                        Hairline()
                        row(f)
                    }
                }
            }
            .transaction { $0.animation = nil }
        }
    }

    private func city(_ icao: String) -> String { lookup(icao)?.city ?? icao }

    private func toggleSearch() {
        withAnimation(.smooth(duration: 0.25)) { searching.toggle() }
        if searching { typing = true } else { query = ""; typing = false }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.secondary).accessibilityHidden(true)
            TextField("City, airline, aircraft, year", text: $query)
                .focused($typing)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .accessibilityIdentifier("passport.search.field")
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondary) }
                    .buttonStyle(.plain)
                    .minTapTarget()
                    .accessibilityLabel(Text("Clear"))
            }
        }
        .scaledFont(16)
        .scaledPadding(.horizontal, 12)
        .frame(minHeight: 42)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.pill))
    }

    private func density(_ label: LocalizedStringKey, _ symbol: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .scaledFont(14, weight: .semibold)
                .foregroundStyle(on ? Theme.primary : Theme.secondary)
                .frame(width: 32, height: 32)
                .background(Circle().fill(on ? Theme.pill : .clear))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// A row: a tap calls `onOpen` (when set). Every flight has Delete in its context menu and its trailing
    /// swipe actions (the swipe shows once the rows sit in a `List`); a flight the traveller added also has Edit.
    /// Delete asks first, in a dialog anchored on the row itself.
    @ViewBuilder private func row(_ f: PastFlight) -> some View {
        let plain = PastFlightRow(flight: f, origin: lookup(f.originIcao), destination: lookup(f.destinationIcao), compact: compact)
        let tappable = Group {
            if let onOpen {
                Button { onOpen(f) } label: { plain.contentShape(Rectangle()) }
                    .buttonStyle(.plain)
            } else {
                plain
            }
        }
        if let actions {
            tappable
                .contextMenu {
                    if f.isEditable { Button { actions.edit(f) } label: { Label("Edit", systemImage: "pencil") } }
                    Button(role: .destructive) { askDelete(f, actions) } label: { Label("Delete", systemImage: "trash") }
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) { askDelete(f, actions) } label: { Label("Delete", systemImage: "trash") }
                    if f.isEditable { Button { actions.edit(f) } label: { Label("Edit", systemImage: "pencil") } }
                }
                .confirmationDialog("Delete this flight from your history?", isPresented: Binding(
                    get: { confirmingDelete == f.id }, set: { if !$0, confirmingDelete == f.id { confirmingDelete = nil } }),
                    titleVisibility: .visible) {
                    Button("Delete Flight", role: .destructive) { actions.delete(f) }
                }
        } else {
            tappable
        }
    }
}

/// What the Past Flights list can ask the Passport to do.
struct PastFlightActions {
    var add: () -> Void
    var importFile: () -> Void
    /// Opens the Import screen (the export file, the calendar, an email, a CSV); nil offers the CSV only.
    var importScreen: (() -> Void)? = nil
    var edit: (PastFlight) -> Void
    var delete: (PastFlight) -> Void
    /// The delete offers Undo afterwards, so it runs at once instead of asking first (rule: undo over confirm).
    var undoable = false
}

/// The plus in the Past Flights header: add one flight by hand, or import (the Import screen, or a CSV
/// file where there is none).
struct PastFlightAddMenu: View {
    var actions: PastFlightActions

    var body: some View {
        Menu {
            Button { actions.add() } label: { Label("Add Past Flight", systemImage: "plus") }
            if let importScreen = actions.importScreen {
                Button { importScreen() } label: { Label("Import Flights\u{2026}", systemImage: "square.and.arrow.down") }
            } else {
                Button { actions.importFile() } label: { Label("Import from CSV", systemImage: "square.and.arrow.down") }
            }
        } label: {
            Image(systemName: "plus")
                .scaledFont(17, weight: .semibold)
                .foregroundStyle(Theme.primary)
                .frame(width: 34, height: 34)
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .roundGlass()
        // The glass stays 34 pt; the tap area is 44 pt (I8).
        .minTapTarget(shape: Circle())
        .menuIndicator(.hidden)
        .accessibilityLabel("Add past flights")
    }
}

/// "UA 984  CDG → SFO", "Paris to San Francisco", the date on the right.
struct PastFlightRow: View {
    var flight: PastFlight
    var origin: Airport?
    var destination: Airport?
    /// One line: the mark, the number, the route by its codes and the day.
    var compact = false

    @ViewBuilder var body: some View { if compact { line } else { full } }

    private var line: some View {
        HStack(spacing: 10) {
            PastFlightMark(flight: flight, size: 22, decorative: true)
            Text(verbatim: "\(origin?.iata ?? flight.originIcao) \u{2192} \(destination?.iata ?? flight.destinationIcao)")
                .scaledFont(15, weight: .semibold)
                .foregroundStyle(Theme.primary)
                .strikethrough(flight.status == .canceled)
            Text(Format.ident(flight)).scaledFont(14).foregroundStyle(Theme.secondary)
            Spacer(minLength: 6)
            Text(ScreenFormat.day(flight.date, origin?.timeZone ?? TimeZone(identifier: flight.originTz ?? "UTC") ?? .gmt))
                .scaledFont(14).monospacedDigit().foregroundStyle(Theme.secondary)
        }
        .lineLimit(1)
        .scaledPadding(.leading, 18)
        .scaledPadding(.trailing, 16)
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    private var full: some View {
        HStack(alignment: .center, spacing: 14) {
            PastFlightMark(flight: flight, decorative: true)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(Format.ident(flight)).scaledFont(15, weight: .medium).foregroundStyle(Theme.secondary)
                    Text("\(origin?.iata ?? flight.originIcao) \u{2192} \(destination?.iata ?? flight.destinationIcao)")
                        .scaledFont(15)
                        .foregroundStyle(Theme.secondary.opacity(0.75))
                    Spacer(minLength: 6)
                    Text(ScreenFormat.day(flight.date, origin?.timeZone ?? TimeZone(identifier: flight.originTz ?? "UTC") ?? .gmt))
                        .scaledFont(15, weight: .medium)
                        .monospacedDigit()
                        .foregroundStyle(Theme.secondary)
                }
                HStack(spacing: 8) {
                    RouteText(from: origin?.city ?? flight.originIcao, to: destination?.city ?? flight.destinationIcao)
                        .lineLimit(1)
                        .opacity(flight.status == .canceled ? 0.55 : 1)
                    if flight.status != .completed {
                        Text(flight.status == .canceled ? "CANCELED" : "DIVERTED")
                            .scaledFont(11, weight: .bold)
                            .foregroundStyle(flight.status == .canceled ? Theme.canceledText : Theme.diverted)
                            .scaledPadding(.horizontal, 5)
                            .scaledPadding(.vertical, 2)
                            .background(Capsule().strokeBorder(flight.status == .canceled ? Theme.canceledText : Theme.diverted,
                                                               lineWidth: 1))
                    }
                }
            }
        }
        .scaledPadding(.leading, 18)
        .scaledPadding(.trailing, 16)
        .scaledPadding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }
}

/// A row of chips that scrolls sideways, or sits flat and clipped where nothing can scroll
/// (snapshots: ImageRenderer cannot draw a ScrollView's content).
struct HorizontalStrip<Content: View>: View {
    var scrolls: Bool
    @ViewBuilder var content: Content

    var body: some View {
        if scrolls {
            // The page's bottom margin (`PillFadeMask`) reaches every scroll view inside it; a strip that
            // took it stood 44 pt taller than its chips.
            ScrollView(.horizontal) { content }.scrollIndicators(.hidden)
                .contentMargins(.vertical, 0, for: .scrollContent)
        } else {
            // A 1 pt frame keeps the strip from widening its parent; the chips overflow to the right.
            content.fixedSize()
                .frame(width: 1, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .clipped()
        }
    }
}
