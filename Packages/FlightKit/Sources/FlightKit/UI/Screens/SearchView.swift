import FlightImportKit
import SwiftUI

/// The flights the user already follows, as search results meet them. A flight lookup answers
/// `flights` rows (same `id`), but an airport search answers board rows whose `id` is derived from the
/// provider id, so a row also counts as followed when its `providerId` matches.
public struct FollowedFlights: Sendable, Equatable {
    public var ids: Set<Flight.ID>
    public var providerIDs: Set<String>

    public init(_ flights: [Flight] = []) {
        ids = Set(flights.map(\.id))
        providerIDs = Set(flights.map(\.providerId))
    }

    public func contains(_ f: Flight) -> Bool {
        ids.contains(f.id) || providerIDs.contains(f.providerId)
    }
}

/// Find a flight to follow: one field at the very top, focused on open, for a flight number, a route or
/// an airport in any words ("Paris New York 12 dec", "AF 84 demain", "air france 84"). Under it, chips
/// show what the text reads as, each removable. Empty, it offers the recent searches, examples, the
/// frequently used airlines and airports, and Import; while typing, after a short pause on something searchable,
/// its results come first, right under the field (live flights to follow now, planned ones weeks ahead
/// to add for later, each with an Add button and opening its flight on a tap), then the ranked
/// suggestions on the device (`SearchSuggester`). Return picks the top suggestion. Errors show in a
/// banner and the typed text stays.
public struct SearchView: View {
    @Bindable var store: SearchStore
    var onFollowed: (Flight) -> Void
    var lookup: (String) -> Airport?
    var alreadyFollowed: FollowedFlights
    var frequent: [FrequentItem]
    var scrolls: Bool
    var onImport: (() -> Void)?
    var onAirport: ((String) -> Void)?
    var known: [KnownFlight]
    var onPlan: (UpcomingFlight) -> Void
    var planned: Set<UpcomingFlight.ID>
    var onOpen: ((Flight) -> Void)?
    var onOpenKnown: ((KnownFlight) -> Void)?
    var onClose: (() -> Void)?

    @State private var followed: Set<Flight.ID> = []
    /// Planned flights added from this screen, before `planned` hears of them.
    @State private var plannedHere: Set<UpcomingFlight.ID> = []
    @State private var pending: Set<Flight.ID> = []
    /// The flight whose follow failed last: the banner's Retry follows it again (E6).
    @State private var failedFollow: Flight?
    @State private var choosingDay = false
    @FocusState private var focused: Bool
    @Environment(\.airportStaticControls) private var staticControls
    @Environment(\.units) private var units
    @Environment(\.requestSignIn) private var requestSignIn

    /// - Parameters:
    ///   - lookup: airport by ICAO or IATA, for city names and local times in the results.
    ///   - alreadyFollowed: flights already followed, which show "Added" instead of a second Add.
    ///   - frequent: the airlines and airports offered before anything is typed (`HomeModel.frequent`).
    ///   - onImport: opens the Import screen from the "More" rows; nil leaves the row out.
    ///   - onAirport: opens an airport's board (ICAO) from "Flights from ... today"; nil leaves those rows inert.
    ///   - known: the followed and past flights the field also searches.
    ///   - onPlan: keeps a planned flight to follow once it is within reach (`FollowLaterQueue.add`).
    ///   - planned: the flights already kept that way, which show "Added".
    ///   - onOpen: opens a live result's flight when its row is tapped; nil leaves rows to their Add button.
    ///   - onOpenKnown: opens one of `known` found by its city, airline, aircraft or year; nil leaves them out.
    ///   - onClose: draws a close button beside the field; nil leaves it to the container.
    public init(store: SearchStore, onFollowed: @escaping (Flight) -> Void,
                lookup: @escaping (String) -> Airport? = { _ in nil }, alreadyFollowed: FollowedFlights = .init(),
                frequent: [FrequentItem] = [], onImport: (() -> Void)? = nil,
                onAirport: ((String) -> Void)? = nil, known: [KnownFlight] = [],
                onPlan: @escaping (UpcomingFlight) -> Void = { _ in }, planned: Set<UpcomingFlight.ID> = [],
                onOpen: ((Flight) -> Void)? = nil, onOpenKnown: ((KnownFlight) -> Void)? = nil,
                onClose: (() -> Void)? = nil) {
        self.init(store: store, onFollowed: onFollowed, lookup: lookup, alreadyFollowed: alreadyFollowed,
                  frequent: frequent, scrolls: true, onImport: onImport, onAirport: onAirport, known: known,
                  onPlan: onPlan, planned: planned, onOpen: onOpen, onOpenKnown: onOpenKnown, onClose: onClose)
    }

    init(store: SearchStore, onFollowed: @escaping (Flight) -> Void, lookup: @escaping (String) -> Airport?,
         alreadyFollowed: FollowedFlights = .init(), frequent: [FrequentItem] = [], scrolls: Bool,
         onImport: (() -> Void)? = nil, onAirport: ((String) -> Void)? = nil, known: [KnownFlight] = [],
         onPlan: @escaping (UpcomingFlight) -> Void = { _ in }, planned: Set<UpcomingFlight.ID> = [],
         onOpen: ((Flight) -> Void)? = nil, onOpenKnown: ((KnownFlight) -> Void)? = nil, onClose: (() -> Void)? = nil) {
        self.store = store; self.onFollowed = onFollowed; self.lookup = lookup
        self.alreadyFollowed = alreadyFollowed; self.frequent = frequent; self.scrolls = scrolls
        self.onImport = onImport; self.onAirport = onAirport; self.known = known
        self.onPlan = onPlan; self.planned = planned; self.onOpen = onOpen; self.onOpenKnown = onOpenKnown
        self.onClose = onClose
    }

    public var body: some View {
        // The follow limit's Upgrade opens Soma Flight Pro over Search, itself a sheet on the phone.
        page.paywallHost()
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The field is the top of the screen: no title over it, the close button beside it.
            HStack(spacing: 10) {
                field
                // Cancel, as a modal header's leading word (R5): Search saves nothing.
                if let onClose {
                    Button(action: onClose) {
                        Text(ui: "Cancel")
                            .scaledFont(17)
                            .foregroundStyle(Theme.accentText)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                }
            }
            .scaledPadding(.horizontal, 16)
            .scaledPadding(.top, 14)
            .scaledPadding(.bottom, 8)
            understood
            ScreenScroll(scrolls: scrolls) { content }
                // Reading the results needs the whole screen.
                .scrollDismissesKeyboard(.immediately)
        }
        .background(Theme.background)
        .onAppear {
            store.known = known
            // The keyboard is up on open: typing is the only thing this screen asks.
            if !staticControls { focused = true }
        }
        .onChange(of: known) { _, k in store.known = k }
        .onChange(of: store.text) { store.textChanged() }
        .onChange(of: store.suggestions) { _, s in
            guard !isBlank else { return }
            AccessibilityNotification.Announcement(SearchSuggestionRow.announcement(count: s.count)).post()
        }
    }

    private var isBlank: Bool { store.text.trimmingCharacters(in: .whitespaces).isEmpty }

    /// What the text reads as, under the field: the day first (a tap opens the calendar), then the other
    /// pieces, each removable, then the store's note.
    private var understood: some View {
        SearchChipsRow(store.intent, note: isBlank ? nil : store.note,
                       day: SearchDayButton(day: store.intent.day) { choosingDay = true }) { Self.remove($0, from: store) }
            .scaledPadding(.horizontal, 16)
            .scaledPadding(.bottom, 8)
            .sheet(isPresented: $choosingDay) {
                SearchDaySheet(selected: store.intent.day, today: LocalDay(.now, in: .current)) { day in
                    choosingDay = false
                    Self.setDay(day, in: store)
                    if !staticControls { focused = true }
                }
            }
    }

    /// Writes the calendar's day into the field as if typed, the other words kept.
    static func setDay(_ day: LocalDay?, in store: SearchStore) {
        store.text = SearchDayText.setting(day, in: store.text, intent: store.intent)
        store.textChanged()
    }

    /// Takes the chip's words out of the field and reads the rest again.
    static func remove(_ chip: SearchIntent.Chip, from store: SearchStore) {
        store.text = store.intent.removing(chip, from: store.text)
        store.textChanged()
    }

    // MARK: Field

    private var field: some View {
        HStack(spacing: 8) {
            if staticControls {
                // ImageRenderer cannot draw a text field; snapshots get its text.
                Text(store.text.isEmpty ? Self.prompt : store.text)
                    .scaledFont(17)
                    .foregroundStyle(store.text.isEmpty ? Theme.secondary.opacity(0.75) : Theme.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                input
            }
            if store.isSearching {
                ProgressView().controlSize(.small)
            } else if !store.text.isEmpty {
                Button { store.text = "" } label: {
                    // A 44 pt target around the small cross; the field keeps its size.
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondary)
                        .padding(14).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(-14)
                .accessibilityLabel("Clear")
            }
        }
        .scaledPadding(.horizontal, 14)
        .frame(minHeight: 44)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.pill))
    }

    /// Fits the field beside the close button on an iPhone SE (375 pt) at the default text size.
    static let prompt = "AF 84 tomorrow, or Paris Rome"

    private var input: some View {
        TextField("", text: $store.text, prompt: Text(ui: Self.prompt).foregroundStyle(Theme.secondary.opacity(0.75)))
            .scaledFont(17)
            .foregroundStyle(Theme.primary)
            .textFieldStyle(.plain)
            .autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.never)
            .submitLabel(.search)
            #endif
            .focused($focused)
            .onSubmit { handle(store.submit()) }
    }

    private func run() {
        Task { await store.search() }
    }

    /// A picked row or return: an airport's board opens; otherwise the field keeps the keyboard.
    private func handle(_ pick: SearchPick) {
        switch pick {
        case .openAirport(let code): onAirport?(code)
        case .openFlight(let k): onOpenKnown?(k)
        case .filled: focused = true
        case .searching: break
        }
    }

    // MARK: Content

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            // A follow that failed, with a Retry that follows the same flight again (E6).
            if let failure = store.followError {
                ErrorBanner(error: failure.error, hasContent: !store.items.isEmpty,
                            retry: failedFollow.map { flight in { retryFollow(flight) } },
                            signIn: signIn)
                    .scaledPadding(.horizontal, 16)
                    .scaledPadding(.vertical, 8)
            }
            if let error = store.error {
                if error == .notFound {
                    // Nothing found is not an error (D6): a neutral note worded for what was searched.
                    SearchEmptyState(intent: store.intent)
                } else {
                    // Nothing shows under a failed search (E8): the copy promises no "last update".
                    ErrorBanner(error: error, hasContent: !store.items.isEmpty, retry: retryAction(error),
                                signIn: signIn)
                        .scaledPadding(.horizontal, 16)
                        .scaledPadding(.vertical, 8)
                }
            }
            if isBlank {
                if store.items.isEmpty { suggestions } else { results }
            } else {
                typing
            }
        }
        .scaledPadding(.bottom, 24)
    }

    /// While typing: the live (or returned) results first, right under the field, then the suggestions
    /// they do not already show.
    @ViewBuilder private var typing: some View {
        let kept = store.keepable
        let query = store.whole
        let shown = Self.typingSuggestions(store.suggestions, results: store.items, intent: query ?? store.intent, kept: kept?.ident,
                                           opensKnown: onOpenKnown != nil)
        if let kept { keepRow(kept) }
        if !store.items.isEmpty {
            choices
            results
        }
        // A whole query, summed up in one row on top: return or a tap searches it as typed. It goes once the
        // search failed: what failed says so, with its own way on. The flight to keep says it all too.
        let summed = query.flatMap { store.items.isEmpty && kept == nil && store.error == nil && !Self.sums(shown, $0) ? $0 : nil }
        if let summed { SearchSummaryRow(title: SearchSummary.text(summed, clock: units.clock)) { handle(store.submit()) } }
        SearchSuggestionList(suggestions: shown, lookup: lookup) { handle(store.pick($0)) }
        if summed == nil, store.items.isEmpty, shown.isEmpty, !store.isSearching, store.error == nil, store.note == nil,
                  store.intent.isSearchable || store.intent.chips.isEmpty {
            Text("Press return to search \u{201C}\(store.text.trimmingCharacters(in: .whitespaces))\u{201D}")
                .scaledFont(15)
                .foregroundStyle(Theme.secondary)
                .scaledPadding(.horizontal, 16)
                .scaledPadding(.top, 18)
        }
    }

    /// The suggestions the results and the summary row do not already say: recent searches only show with the
    /// field empty, a flight number found is not offered again, nor one the summary names, nor a route the
    /// whole query already is. Under the flights of a whole route or number, only the user's own and other
    /// flight numbers stay: "SFO AUS" is not on its way to Austrian Airlines. `kept` is the number offered
    /// to keep while the service is down.
    static func typingSuggestions(_ s: SearchSuggestions, results: [SearchResult], intent: SearchIntent = SearchIntent(),
                                  kept: String? = nil, opensKnown: Bool = true) -> SearchSuggestions {
        let found = Set(results.map { SearchText.ident($0.ident) })
        let onePair = intent.origins.count == 1 && intent.destinations.count == 1
        let answered = !results.isEmpty && (intent.isRoute || intent.ident != nil)
        return s.filter { item in
            switch item {
            case .recent: false
            case .mine(let k): opensKnown && !results.contains { $0.isSame(as: k) }
            case .flight(let ident, let known):
                kept != ident && !found.contains(SearchText.ident(ident)) && (known != nil || !intent.isComplete || intent.ident != SearchText.ident(ident))
            case .route(let o, let d):
                !answered && !(intent.origins.contains(o.id) && intent.destinations.contains(d.id) && (onePair || intent.isComplete))
            case .airline, .airport, .board: !answered
            }
        }
    }

    /// True when a row of `s` already says all that `intent` holds: "AF 84" typed, and AF 84 known from the
    /// Passport with its route.
    static func sums(_ s: SearchSuggestions, _ intent: SearchIntent) -> Bool {
        guard let ident = intent.ident, intent.chips.count == 1 else { return false }
        return s.items(.flights).contains { if case .flight(ident, .some) = $0 { true } else { false } }
    }

    /// The service is down: the flight number typed can still go to My Flights, followed once it answers.
    private func keepRow(_ u: UpcomingFlight) -> some View {
        let added = plannedHere.contains(u.id) || planned.contains(u.id)
        return HStack(spacing: 12) {
            AirlineMark(code: TravelFacts.airlineCode(ident: u.ident), key: TravelFacts.airlineCode(ident: u.ident),
                        size: ResultRow.markSize, decorative: true)
            Text(verbatim: "\(Format.ident(u.ident)) \u{00B7} \(SearchChipText.day(u.day))")
                .scaledFont(16, weight: .semibold)
                .foregroundStyle(Theme.primary)
                .lineLimitUnlessLargeText(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            ResultRow.AddButton(ident: u.ident, state: added ? .following : .idle) { keep(u) }
        }
        .scaledPadding(.horizontal, 16)
        .scaledPadding(.vertical, 8)
    }

    private func keep(_ u: UpcomingFlight) {
        guard !plannedHere.contains(u.id), !planned.contains(u.id) else { return }
        plannedHere.insert(u.id)
        onPlan(u)
    }

    /// A long list narrows to one airline: a tap writes its name in the field.
    @ViewBuilder private var choices: some View {
        if !store.airlineChoices.isEmpty {
            ChipFlow(spacing: 8) {
                ForEach(store.airlineChoices, id: \.id) { a in
                    SearchChip(title: a.name) { store.narrow(to: a) }
                }
            }
            .scaledPadding(.horizontal, 16)
            .scaledPadding(.vertical, 8)
        }
    }

    /// Lazy in the scrolling page: a hub's day is several hundred rows.
    @ViewBuilder private var results: some View {
        // Over the rows, as on an airport's board: the end of a long list is far from the first flight.
        if store.items.contains(where: Self.creditsAvinor) { AvinorCredit().scaledPadding(.horizontal, 16) }
        if scrolls { LazyVStack(alignment: .leading, spacing: 0) { resultRows } } else { VStack(alignment: .leading, spacing: 0) { resultRows } }
    }

    /// True for a live result that Avinor feeds; a planned one comes from the airlines' schedules.
    static func creditsAvinor(_ r: SearchResult) -> Bool {
        if case .live(let f) = r { FlightSource.creditsAvinor(f) } else { false }
    }

    private var resultRows: some View {
        ForEach(store.items) { item in
            switch item {
            case .live(let flight):
                ResultRow(flight: flight, origin: lookup(flight.originIcao), destination: lookup(flight.destinationIcao),
                          state: followState(flight), onOpen: onOpen.map { open in { open(flight) } }) { follow(flight) }
            case .planned(let p):
                let origin = lookup(p.origin)
                ResultRow(planned: p, origin: origin, destination: lookup(p.destination),
                          state: plannedHere.contains(UpcomingFlight(p, tz: origin?.timeZone ?? .gmt).id)
                              ? .following : Self.planState(p, origin: origin, planned: planned)) {
                    keep(UpcomingFlight(p, tz: origin?.timeZone ?? .gmt))
                }
            }
            Hairline(leading: ResultRow.textInset)
        }
    }

    /// Only a provider outage is worth retrying as is; limits and typos are not.
    private func retryAction(_ e: APIError) -> (() -> Void)? {
        e == .providerUnavailable || e == .offline ? { run() } : nil
    }

    private func followState(_ f: Flight) -> ResultRow.FollowState {
        followed.contains(f.id) || alreadyFollowed.contains(f) ? .following : pending.contains(f.id) ? .pending : .idle
    }

    /// Added when its origin-local day's flight is already kept to follow later.
    static func planState(_ p: ScheduledFlight, origin: Airport?, planned: Set<UpcomingFlight.ID>) -> ResultRow.FollowState {
        planned.contains(UpcomingFlight(p, tz: origin?.timeZone ?? .gmt).id) ? .following : .idle
    }

    /// The field empty (R8, A10): recent searches first (the likeliest next search), then examples that
    /// fill the field, then the frequently used airlines and airports, then Import, each group a flat card
    /// under its small caps label. No day shortcuts: a day is one word in the field.
    private var suggestions: some View {
        let start = SearchStart(frequent: frequent)
        let recent = Array(store.recent.prefix(Self.startRecent))
        let frequent = Array(start.frequent.prefix(Self.startFrequent))
        return VStack(alignment: .leading, spacing: 20) {
            if !recent.isEmpty {
                SearchStartCard(title: "Recent searches") {
                    ForEach(Array(recent.enumerated()), id: \.element) { index, q in
                        let intent = store.intent(for: q)
                        SearchStartRow(symbol: Self.recentIcon(intent), title: q,
                                       subtitle: Self.recentSubtitle(intent, clock: units.clock),
                                       divider: index < recent.count - 1) {
                            handle(store.pick(.recent(q)))
                        }
                    }
                }
            }
            SearchExampleChips { fillExample($0) }
            if !frequent.isEmpty {
                SearchStartCard(title: "Frequently used") {
                    ForEach(Array(frequent.enumerated()), id: \.element.id) { index, item in
                        frequentRow(item, divider: index < frequent.count - 1)
                    }
                }
            }
            if let onImport {
                SearchStartCard(title: "More") {
                    SearchStartRow(symbol: "square.and.arrow.down", prominent: true, title: "Import flights",
                                   subtitle: "From another app, your calendar, an email or a CSV file",
                                   divider: false, action: onImport)
                }
            }
        }
        .scaledPadding(.top, 8)
    }

    /// An example fills the field as if typed, in the words shown, and keeps the keyboard up.
    private func fillExample(_ example: String) {
        store.text = UIText.localized(example)
        store.textChanged()
        if !staticControls { focused = true }
    }

    /// An airline fills the field with its code and a space, ready for the number; an airport too, and
    /// then offers its board and its routes.
    @ViewBuilder private func frequentRow(_ item: FrequentItem, divider: Bool) -> some View {
        switch item {
        case .airline(let a, _):
            SearchStartRow(title: a.name, subtitle: Self.subtitle(item), divider: divider) {
                AirlineLogo(airline: a, code: a.iata ?? a.id, size: Self.frequentIcon, decorative: true)
            } action: {
                handle(store.pick(.airline(a)))
            }
        case .airport(let a, _):
            SearchStartRow(title: DetailFacts.shortName(a.name), subtitle: Self.subtitle(item), divider: divider) {
                CountryFlag(code: a.country, size: Self.frequentIcon, decorative: true)
            } action: {
                handle(store.pick(.airport(a)))
            }
        }
    }

    static let frequentIcon: CGFloat = 24
    /// The field empty: this many recent searches, then this many frequently used airlines and airports.
    static let startRecent = 3
    static let startFrequent = 4

    /// "F8 · FLE" for an airline, "SFO · KSFO · San Francisco" for an airport.
    static func subtitle(_ item: FrequentItem) -> String {
        switch item {
        case .airline(let a, _): [a.iata, a.id].compactMap { $0 }.joined(separator: " · ")
        case .airport(let a, _): [a.iata, a.id, a.city].compactMap { $0 }.joined(separator: " · ")
        }
    }

    static let routeIcon = "point.topleft.down.to.point.bottomright.curvepath"

    private func follow(_ flight: Flight) {
        guard !followed.contains(flight.id), !alreadyFollowed.contains(flight), !pending.contains(flight.id) else { return }
        pending.insert(flight.id)
        // Not cancelled when the sheet closes: the follow still lands on the server, and My Flights must hear of it.
        Task {
            let ok = await store.follow(flight)
            pending.remove(flight.id)
            if ok {
                followed.insert(flight.id)
                if failedFollow?.id == flight.id { failedFollow = nil }
                onFollowed(flight)
            } else {
                failedFollow = flight
            }
        }
    }

    /// The follow banner's Retry: the same flight, through the same path, so My Flights hears of it (E6).
    private func retryFollow(_ flight: Flight) {
        store.clearFollowError()
        follow(flight)
    }

    /// The banners' Sign In, when the shell gives one (E3).
    private var signIn: (() -> Void)? { requestSignIn.map { open in { open() } } }

    /// A recent search's icon, by the first piece it reads as: a plane for a flight or an airline, the
    /// route curve for two places, a building for one, a calendar for a day or a time alone.
    static func recentIcon(_ intent: SearchIntent) -> String {
        switch intent.chips.first {
        case .ident, .airline: "airplane"
        case .place: !intent.origins.isEmpty && !intent.destinations.isEmpty ? routeIcon : "building.columns"
        case .day, .time: "calendar"
        case nil: "clock.arrow.circlepath"
        }
    }

    /// "Paris (CDG, ORY) · Rome (FCO, CIA) · Sat Dec 12": the pieces a recent search reads as, as its
    /// chips name them; nil when it reads as none.
    static func recentSubtitle(_ intent: SearchIntent, clock: TimeStyle) -> String? {
        let labels = intent.chips.map { UIText.localized(SearchChipText.label($0, in: intent, clock: clock)) }
        return labels.isEmpty ? nil : labels.joined(separator: " · ")
    }
}

// MARK: - Rows

/// Round icon, title and grey line, like a settings row without the chevron.
struct OptionRow: View {
    var icon: String
    var title: String
    var subtitle: String?
    var action: () -> Void
    @ScaledMetric(relativeTo: .body) private var glyph = 26

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .scaledFont(17, weight: .medium)
                    .foregroundStyle(Theme.primary)
                    .frame(width: glyph, height: glyph)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(ui: title).scaledFont(16).foregroundStyle(Theme.primary).lineLimitUnlessLargeText(1)
                    if let subtitle {
                        Text(ui: subtitle).scaledFont(14).foregroundStyle(Theme.secondary).lineLimitUnlessLargeText(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .scaledPadding(.horizontal, 16)
            .scaledPadding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A found flight on two short lines: the airline's mark, the flight number and route codes, then the
/// day and local times with a status dot, and an Add button. A planned flight (from an airline's
/// schedule) has no status yet and says "Planned" after its times. A tap elsewhere on a live row opens
/// its flight.
struct ResultRow: View {
    enum FollowState { case idle, pending, following }

    var result: SearchResult
    var origin: Airport?
    var destination: Airport?
    var state: FollowState
    var onOpen: (() -> Void)?
    var onFollow: () -> Void
    @Environment(\.units) private var units
    @Environment(\.dynamicTypeSize) private var typeSize
    static let markSize: CGFloat = 32
    @ScaledMetric(relativeTo: .body) private var mark: CGFloat = ResultRow.markSize

    /// Where the text starts, for the hairline under the row: padding, mark and gap.
    static let textInset: CGFloat = 16 + markSize + 12

    init(flight: Flight, origin: Airport?, destination: Airport?, state: FollowState, onOpen: (() -> Void)? = nil,
         onFollow: @escaping () -> Void) {
        self.init(result: .live(flight), origin: origin, destination: destination, state: state, onOpen: onOpen,
                  onFollow: onFollow)
    }

    init(planned: ScheduledFlight, origin: Airport?, destination: Airport?, state: FollowState, onFollow: @escaping () -> Void) {
        self.init(result: .planned(planned), origin: origin, destination: destination, state: state, onFollow: onFollow)
    }

    init(result: SearchResult, origin: Airport?, destination: Airport?, state: FollowState, onOpen: (() -> Void)? = nil,
         onFollow: @escaping () -> Void) {
        self.result = result; self.origin = origin; self.destination = destination; self.state = state
        self.onOpen = onOpen; self.onFollow = onFollow
    }

    /// The button's words.
    static func title(_ state: FollowState) -> String { state == .following ? "Added" : "Add" }

    /// "Add AF 84 to My Flights", "Added AF 84".
    static func accessibility(_ state: FollowState, ident: String) -> String {
        state == .following ? String(localized: "Added \(Format.ident(ident))", bundle: .main)
            : String(localized: "Add \(Format.ident(ident)) to My Flights", bundle: .main)
    }

    /// The carrier code a badge draws and the key it is looked up by.
    private var airline: (code: String, key: String) {
        switch result {
        case .live(let f):
            let code = f.operator.map(AirportFacts.airlineCode) ?? TravelFacts.airlineCode(ident: f.ident)
            return (code, f.operator ?? code)
        case .planned(let p):
            let code = TravelFacts.airlineCode(ident: p.ident)
            return (code, p.airline ?? code)
        }
    }

    private var originCode: String {
        if case .live(let f) = result { return f.originCode }
        return origin?.iata ?? result.origin
    }

    private var destinationCode: String {
        if case .live(let f) = result { return f.destinationCode }
        return destination?.iata ?? result.destination
    }

    /// At the accessibility text sizes the button goes under the flight, and the route under its number.
    private var stacks: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        let layout = stacks ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            if let onOpen {
                Button(action: onOpen) { resultLabel }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("Open flight"))
            } else {
                resultLabel
            }
            AddButton(ident: result.ident, state: state, action: onFollow)
        }
        .scaledPadding(.horizontal, 16)
        .scaledPadding(.vertical, 8)
    }

    private var resultLabel: some View {
        HStack(spacing: 12) {
            AirlineMark(code: airline.code, key: airline.key, size: mark, decorative: true)
            VStack(alignment: .leading, spacing: 2) {
                (stacks ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 8))) {
                    Text(Format.ident(result.ident)).scaledFont(16, weight: .semibold).foregroundStyle(Theme.primary)
                    Text("\(originCode) \u{2192} \(destinationCode)").scaledFont(16).foregroundStyle(Theme.primary)
                }
                .lineLimitUnlessLargeText(1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: Self.spoken(result, from: origin?.city ?? originCode,
                                                                to: destination?.city ?? destinationCode)))
                HStack(spacing: 5) {
                    if case .live(let f) = result {
                        Circle().fill(f.delayColor).frame(width: 7, height: 7)
                    }
                    Text(verbatim: times(spoken: false)).scaledFont(13).foregroundStyle(Theme.secondary).monospacedDigit()
                        .accessibilityLabel(Text(verbatim: times(spoken: true)))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if case .live(let flight) = result {
                    let status = FlightStatusSummary.make(for: flight, now: .now, origin: origin,
                                                          destination: destination, clock: units.clock)
                    Text(verbatim: status.text).scaledFont(13).foregroundStyle(status.textTone)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// "AF 84, Paris to New York": the cities the codes stand for.
    static func spoken(_ result: SearchResult, from: String, to: String) -> String {
        "\(Format.ident(result.ident)), \(ScreenFormat.route(from, to))"
    }

    /// Each end's time in its own airport's zone.
    private func times(spoken: Bool) -> String {
        let o = origin?.timeZone ?? .gmt, d = destination?.timeZone ?? .gmt
        let (outDate, inDate): (Date?, Date?) = switch result {
        case .live(let f): (DetailFacts.bestOut(f), DetailFacts.bestIn(f))
        case .planned(let p): (p.scheduledOut, p.scheduledIn)
        }
        let out = outDate.map { Format.airportClock($0, origin, units.clock) } ?? "--:--"
        // Some sources know one end only: no arrow to a time nobody has.
        let inn = inDate.map { " \u{2192} " + Format.airportClock($0, destination, units.clock) } ?? ""
        let day = outDate.map { ScreenFormat.chipDay($0, o) } ?? ""
        let marker = outDate.flatMap { start in inDate.flatMap {
            DetailFacts.dayMarker(departure: start, depTz: o, arrival: $0, arrTz: d)
        } }
        let planned = if case .planned = result { " · " + UIText.localized("Planned") } else { "" }
        let suffix: String = switch (spoken, marker) {
        case (true, "+1"): ", " + UIText.localized("Next day")
        case (true, "-1"): ", " + UIText.localized("Previous day")
        default: marker ?? ""
        }
        return "\(day)  \(out)\(inn)\(suffix)\(planned)"
    }

    /// Add morphs into a spinner, then into "Added" with a checkmark that pops in (a cross-fade under
    /// Reduce Motion). The press ticks lightly; the success haptic is the "Added" toast's, once.
    struct AddButton: View {
        var ident: String
        var state: FollowState
        var action: () -> Void
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            Button(action: action) {
                Group {
                    switch state {
                    case .idle: Text(ui: ResultRow.title(state))
                    case .pending: ProgressView().controlSize(.small)
                    case .following:
                        Label {
                            Text(ui: ResultRow.title(state))
                        } icon: {
                            Image(systemName: "checkmark")
                                .symbolEffect(.bounce, options: .nonRepeating, value: reduceMotion ? false : state == .following)
                        }
                        .labelStyle(.titleAndIcon)
                    }
                }
                .transition(reduceMotion ? .opacity : .scale(scale: 0.8).combined(with: .opacity))
                .scaledFont(14, weight: .semibold)
                .foregroundStyle(state == .following ? Theme.primary : .white)
                .scaledPadding(.horizontal, 12)
                .scaledPadding(.vertical, 4)
                .frame(minHeight: 30)
                .background(Capsule().fill(state == .following ? Theme.pill : Color(red: 0, green: 0.38, blue: 0.79)))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
                .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.35, bounce: 0.25), value: state)
            }
            .buttonStyle(.plain)
            .disabled(state != .idle)
            .sensoryFeedback(Haptics.tap, trigger: state) { _, new in new == .pending }
            .accessibilityLabel(ResultRow.accessibility(state, ident: ident))
        }
    }
}

/// One line at the usual text sizes; as many as the words need at the accessibility sizes, where one line
/// would cut a flight number or a city off (A12).
struct LineLimitUnlessLargeText: ViewModifier {
    var lines: Int
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        if typeSize.isAccessibilitySize {
            content.lineLimit(nil).fixedSize(horizontal: false, vertical: true)
        } else {
            content.lineLimit(lines)
        }
    }
}

extension View {
    /// `lineLimit(lines)` except at the accessibility text sizes, where the text wraps (A12).
    func lineLimitUnlessLargeText(_ lines: Int) -> some View { modifier(LineLimitUnlessLargeText(lines: lines)) }
}

/// "Paris to San Francisco" with the cities bold.
struct RouteText: View {
    var from: String
    var to: String

    var body: some View {
        Text("\(Text(ui: from).fontWeight(.semibold)) to \(Text(ui: to).fontWeight(.semibold))")
            .scaledFont(17)
            .foregroundStyle(Theme.primary)
    }
}

#if DEBUG
// MARK: - Previews

/// A search store from the seed, optionally searched or failing.
struct SearchPreview: View {
    enum Mode { case start, results, sparse, notFound, planLimit, rateLimited, typing, typingRoute, typingCity }
    var mode: Mode = .start
    @State private var store: SearchStore?

    var body: some View {
        Group {
            if let store {
                SearchView(store: store, onFollowed: { _ in }, lookup: SearchPreview.lookup,
                           frequent: FrequentlyUsed.compute(past: [], followed: PreviewData.followed,
                                                            reference: .bundled(), lookup: SearchPreview.lookup),
                           known: KnownFlight.list(followed: PreviewData.followed, past: []))
            } else {
                ProgressView()
            }
        }
        .task { store = await Self.makeStore(mode) }
    }

    /// ICAO or IATA.
    static func lookup(_ code: String) -> Airport? {
        PreviewData.airport(code) ?? PreviewData.airports.first { $0.iata == code }
    }

    static func makeStore(_ mode: Mode) async -> SearchStore {
        let svc = FakeFlightService(now: PreviewData.now)
        let s = SearchStore(flights: svc)
        s.seedRecent(["AUS SFO", "AF84", "SFO"])
        switch mode {
        case .start: break
        case .typing, .typingRoute, .typingCity:
            s.known = KnownFlight.list(followed: PreviewData.followed, past: [])
            s.text = mode == .typing ? "AF 8" : mode == .typingRoute ? "AUS SFO" : "paris"
            s.suggestNow()
            if mode == .typingRoute { await s.search() }
        case .results, .sparse:
            s.text = mode == .sparse ? "AS312" : "UA1527"
            await s.search()
        case .notFound:
            s.text = "ZZ999"
            await s.search()
        case .planLimit, .rateLimited:
            s.text = "AF84"
            await s.search()
            await svc.setNextError(mode == .planLimit ? .planLimit : .rateLimited)
            _ = await s.follow(s.results[0])
        }
        return s
    }
}

#Preview("Start, dark") { SearchPreview().preferredColorScheme(.dark) }
#Preview("Start, light") { SearchPreview().preferredColorScheme(.light) }
#Preview("Results") { SearchPreview(mode: .results).preferredColorScheme(.dark) }
#Preview("Sparse result") { SearchPreview(mode: .sparse).preferredColorScheme(.dark) }
#Preview("Not found") { SearchPreview(mode: .notFound).preferredColorScheme(.dark) }
#Preview("Plan limit") { SearchPreview(mode: .planLimit).preferredColorScheme(.dark) }
#Preview("Rate limited") { SearchPreview(mode: .rateLimited).preferredColorScheme(.light) }
#Preview("Typing a number") { SearchPreview(mode: .typing).preferredColorScheme(.dark) }
#Preview("Typing a route") { SearchPreview(mode: .typingRoute).preferredColorScheme(.dark) }
#Preview("Typing a city") { SearchPreview(mode: .typingCity).preferredColorScheme(.light) }
#endif
