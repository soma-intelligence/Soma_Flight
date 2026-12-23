import SwiftUI

/// What the field offers under itself while the user types, one line each. The icon says what a row is (an
/// airline's mark, a country's flag, a route's curve), so only the user's own flights carry a heading.
struct SearchSuggestionList: View {
    var suggestions: SearchSuggestions
    var lookup: (String) -> Airport?
    var onPick: (SearchSuggestion) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(suggestions.groups) { group in
                if group.kind == .mine {
                    CapsHeader(group.kind.title)
                        .scaledPadding(.horizontal, 16)
                        .scaledPadding(.top, 14)
                        .scaledPadding(.bottom, 2)
                        .accessibilityAddTraits(.isHeader)
                }
                ForEach(group.items) { item in
                    SearchSuggestionRow(item: item, fromCity: suggestions.origins.count > 1, lookup: lookup) { onPick(item) }
                }
            }
        }
    }
}

/// The whole query on one line, in the shape of the suggestions under it: a tap searches it.
struct SearchSummaryRow: View {
    var title: String
    var action: () -> Void
    @ScaledMetric(relativeTo: .body) private var glyph = SearchView.frequentIcon

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: "magnifyingglass").scaledFont(17, weight: .medium).foregroundStyle(Theme.primary)
                    .frame(width: glyph, height: glyph)
                    .accessibilityHidden(true)
                Text(verbatim: title).scaledFont(16).foregroundStyle(Theme.primary).lineLimitUnlessLargeText(1)
                Spacer(minLength: 0)
            }
            .searchLine()
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("Searches for flights"))
    }
}

private extension View {
    /// The room of one line under the field.
    func searchLine() -> some View {
        scaledPadding(.horizontal, 16).scaledPadding(.vertical, 8).frame(minHeight: 48).contentShape(Rectangle())
    }
}

/// One suggestion on one line: an icon, what it is, a grey precision, and its code on the right.
struct SearchSuggestionRow: View {
    var item: SearchSuggestion
    /// A route from a city of several airports: only its destination's code shows.
    var fromCity = false
    var lookup: (String) -> Airport?
    var action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var glyph = SearchView.frequentIcon

    var body: some View {
        let line = Self.line(item, fromCity: fromCity, lookup: lookup)
        Button(action: action) {
            HStack(spacing: 14) {
                icon.frame(width: glyph, height: glyph).accessibilityHidden(true)
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 2) { words(line); trailing(line) }
                    Spacer(minLength: 0)
                } else {
                    words(line)
                    Spacer(minLength: 0)
                    trailing(line)
                }
            }
            .searchLine()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: Self.accessibilityLabel(item, lookup: lookup)))
        .accessibilityHint(Text(ui: Self.hint(item)))
    }

    private func words(_ line: Line) -> some View {
        Text("\(Text(verbatim: line.title).foregroundStyle(Theme.primary))\(Text(verbatim: line.detail.map { "  " + $0 } ?? "").foregroundStyle(Theme.secondary))")
            .scaledFont(16)
            .lineLimitUnlessLargeText(1)
    }

    @ViewBuilder private func trailing(_ line: Line) -> some View {
        if let code = line.code {
            Text(verbatim: code)
                .scaledFont(14)
                .monospacedDigit()
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
                .fixedSize()
        }
    }

    @ViewBuilder private var icon: some View {
        switch item {
        case .flight(let ident, _): mark(ident)
        case .mine(let k): mark(k.ident)
        case .airline(let a): AirlineLogo(airline: a, code: a.iata ?? a.id, size: SearchView.frequentIcon, decorative: true)
        case .airport(let a): CountryFlag(code: a.country, size: SearchView.frequentIcon, decorative: true)
        case .board: symbol("building.columns")
        case .route: symbol(SearchView.routeIcon)
        case .recent: symbol("clock.arrow.circlepath")
        }
    }

    private func mark(_ ident: String) -> some View {
        let code = TravelFacts.airlineCode(ident: ident)
        return AirlineMark(code: code, key: code, size: SearchView.frequentIcon, decorative: true)
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).scaledFont(17, weight: .medium).foregroundStyle(Theme.primary)
    }

    struct Line: Equatable {
        var title: String
        var detail: String?
        var code: String?
    }

    /// "AF 84  Paris to San Francisco", "Air France   AF", "Paris  Charles de Gaulle Intl.   CDG",
    /// "Paris to Nice   CDG NCE", "AF 84  CDG \u{2192} SFO   Mar 12, 2025".
    static func line(_ item: SearchSuggestion, fromCity: Bool = false, lookup: (String) -> Airport?) -> Line {
        func code(_ a: Airport) -> String { a.iata ?? a.id }
        func iata(_ icao: String) -> String { lookup(icao).map(code) ?? icao }
        func town(_ icao: String) -> String { lookup(icao).map(city) ?? icao }
        switch item {
        case .flight(let ident, let known):
            return Line(title: Format.ident(ident), detail: known.map { ScreenFormat.route(town($0.origin), town($0.destination)) })
        case .mine(let k):
            let day = k.date.map { Self.day($0, lookup(k.origin)?.timeZone ?? .gmt) }
            return Line(title: Format.ident(k.ident), detail: "\(iata(k.origin)) \u{2192} \(iata(k.destination))", code: day)
        case .airline(let a): return Line(title: a.name, code: a.iata ?? a.id)
        case .airport(let a): return Line(title: city(a), detail: airportName(a), code: code(a))
        case .board(let a): return Line(title: String(localized: "Flights from \(code(a)) today", bundle: .main))
        case .route(let o, let d):
            return Line(title: ScreenFormat.route(city(o), city(d)), code: fromCity ? code(d) : "\(code(o)) \(code(d))")
        case .recent(let q): return Line(title: q)
        }
    }

    /// The city travellers name: "Milan" for Malpensa.
    static func city(_ a: Airport) -> String { SearchSuggester.bundled().cityName(a) }

    /// What tells an airport from its city's others: "Charles de Gaulle Intl." without its "Paris". nil when
    /// the name says no more than the city.
    static func airportName(_ a: Airport) -> String? {
        let name = DetailFacts.shortName(a.name), town = city(a)
        for c in [town, a.city] where SearchText.fold(name).hasPrefix(SearchText.fold(c)) {
            let rest = String(name.dropFirst(c.count)).trimmingCharacters(in: CharacterSet(charactersIn: " -/\u{2013}"))
            return rest.isEmpty || rest == "Intl." ? nil : rest
        }
        return name
    }

    /// "Mar 12, 2025".
    private static func day(_ d: Date, _ tz: TimeZone) -> String {
        d.formatted(Date.FormatStyle(locale: FlightActivityDisplay.uiLocale, timeZone: tz).day().month(.abbreviated).year())
    }

    /// Spoken: "AF 84, Paris to San Francisco", "Airline Air France, AF",
    /// "Airport Charles de Gaulle Intl., Paris".
    static func accessibilityLabel(_ item: SearchSuggestion, lookup: (String) -> Airport?) -> String {
        func name(_ icao: String) -> String { lookup(icao).map(city) ?? icao }
        let line = line(item, lookup: lookup)
        switch item {
        case .flight, .recent, .board: return [line.title, line.detail].compactMap { $0 }.joined(separator: ", ")
        case .mine(let k):
            return [line.title, ScreenFormat.route(name(k.origin), name(k.destination)), line.code].compactMap { $0 }.joined(separator: ", ")
        case .airline(let a): return String(localized: "Airline \(a.name), \(a.iata ?? a.id)", bundle: .main)
        case .airport(let a): return String(localized: "Airport \(DetailFacts.shortName(a.name)), \(city(a))", bundle: .main)
        case .route: return line.title
        }
    }

    static func hint(_ item: SearchSuggestion) -> String {
        switch item {
        case .board: "Opens the airport"
        case .mine: "Open flight"
        default: item.searches ? "Searches for flights" : "Fills the search field"
        }
    }

    /// What VoiceOver says when the list changes.
    static func announcement(count: Int) -> String {
        count == 0 ? String(localized: "No suggestions", bundle: .main) : count == 1 ? String(localized: "1 suggestion", bundle: .main)
            : String(localized: "\(String(count)) suggestions", bundle: .main)
    }
}
