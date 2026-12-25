import SwiftUI

/// The travel record: year chips, the passport card with lifetime or yearly totals, the flight of this week
/// in an earlier year, time lost to delays, the aircraft flown most, the journal's photos, and every past
/// flight, sortable. Each card opens its full page. The route arcs live on the
/// shell's globe, not here. Pull to refresh reloads; the shell calls `store.load()` when the tab opens.
/// Before the first load finishes it shows a spinner, and after a failed load with nothing saved only
/// the error banner with its retry. Offline it shows the age of the saved copy, online a badge once the
/// history is older than the TTL.
public struct PassportView: View {
    @Bindable var store: PassportStore
    var lookup: (String) -> Airport?
    var fixedNow: Date?
    var scrolls: Bool
    var onOpen: (FullPage) -> Void
    var onOpenFlight: ((PastFlight) -> Void)?
    var onImport: (() -> Void)?
    var travellerName: String?
    /// Reports a failure as a short toast over the tab pill (the iOS home); nil shows an alert instead.
    var onError: ((String) -> Void)?
    /// Deletes a past flight with an Undo (`HomeModel.deletePastFlightWithUndo`); nil deletes after a
    /// confirmation, with no Undo.
    var onDelete: ((PastFlight) -> Void)?

    @State private var sort: TravelFacts.Sort = .date
    @State private var editing: EditorTarget?
    @State private var choosingFile = false
    @State private var importState: PastFlightImportState?
    /// A delete the server refused: the alert says so, the flight stays.
    @State private var deleteFailure: APIError?
    /// The flight whose delete failed, for the alert's Try Again (I6).
    @State private var deleteFailed: PastFlight?
    /// The period's journal photos, and the one of the memory card's flight.
    @State private var covers: [CoverImage] = []
    @State private var memoryCover: CoverImage?
    /// Goes up when a flight's journal gains or loses photos.
    @State private var journalChanges = 0
    @Environment(\.units) private var units
    @Environment(\.reference) private var reference
    @Environment(\.requestSignIn) private var requestSignIn

    /// The flight the editor sheet opens on: a new one, or one the traveller added.
    enum EditorTarget: Identifiable {
        case add
        case edit(PastFlight)
        var id: String {
            switch self {
            case .add: "add"
            case .edit(let f): f.id.uuidString
            }
        }
    }

    private var actions: PastFlightActions {
        PastFlightActions(add: { editing = .add }, importFile: { choosingFile = true }, importScreen: onImport,
                          edit: { editing = .edit($0) }, delete: delete, undoable: onDelete != nil)
    }

    private func delete(_ f: PastFlight) {
        if let onDelete { return onDelete(f) }
        Task {
            guard !(await store.delete(f.id)) else { return }
            if let onError { onError(Self.deleteFailedToast) } else {
                deleteFailed = f
                deleteFailure = store.writeError ?? .providerUnavailable
            }
        }
    }

    /// - Parameters:
    ///   - lookup: airport by ICAO for city names and local dates in the list.
    ///   - now: a fixed clock for previews; nil follows the real time.
    ///   - onOpen: a card was tapped; the shell presents that page over the home (`HomeModel.fullPage`).
    ///   - onOpenFlight: a past flight's row was tapped: the shell opens it in the flight sheet; nil leaves rows inert.
    ///   - onImport: opens the Import screen from the add menu and the empty state; nil offers the CSV import alone.
    ///   - travellerName: the name the expense reports print; nil or empty leaves it out.
    ///   - onDelete: deletes with an Undo toast instead of asking first; nil keeps the confirmation.
    public init(store: PassportStore, lookup: @escaping (String) -> Airport? = { _ in nil }, now: Date? = nil,
                onOpen: @escaping (FullPage) -> Void = { _ in }, onOpenFlight: ((PastFlight) -> Void)? = nil,
                onImport: (() -> Void)? = nil, travellerName: String? = nil, onError: ((String) -> Void)? = nil,
                onDelete: ((PastFlight) -> Void)? = nil) {
        self.init(store: store, lookup: lookup, now: now, scrolls: true, onOpen: onOpen, onOpenFlight: onOpenFlight,
                  onImport: onImport)
        self.travellerName = travellerName
        self.onError = onError
        self.onDelete = onDelete
    }

    init(store: PassportStore, lookup: @escaping (String) -> Airport?, now: Date?, scrolls: Bool,
         onOpen: @escaping (FullPage) -> Void = { _ in }, onOpenFlight: ((PastFlight) -> Void)? = nil,
         onImport: (() -> Void)? = nil) {
        self.store = store; self.lookup = lookup; self.fixedNow = now; self.scrolls = scrolls; self.onOpen = onOpen
        self.onOpenFlight = onOpenFlight; self.onImport = onImport
    }

    /// The toast when the server refuses a delete.
    static let deleteFailedToast = "Couldn't delete this flight. Try again later."

    /// The offline copy turns amber after a day.
    static let ttl: Duration = .seconds(86_400)

    public var body: some View {
        ClockView(fixed: fixedNow) { now in
            VStack(alignment: .leading, spacing: 0) {
                // The root header (R5): the large title, the shell's avatar on the right.
                SheetHeader.root("Passport") {
                    HStack(spacing: 10) {
                        if !store.flights.isEmpty {
                            SectionShareButton(title: "Passport", glyphInk: Theme.primary) {
                                PassportCard(stats: store.stats, year: store.year, units: units).face(row: false)
                            }
                            .roundGlass()
                        }
                        ShellAvatarSlot()
                    }
                }
                    .rootHeaderAccessibility()
                    .scaledPadding(.top, SheetHeader.rootTop)
                    .scaledPadding(.bottom, SheetHeader.rootBottom)
                if !store.years.isEmpty {
                    YearChips(years: store.years, selection: $store.year)
                        .scaledPadding(.bottom, 10)
                }
                ScreenScroll(scrolls: scrolls, refresh: { await store.load() }) { content(now: now) }
            }
        }
        .background(Theme.background)
        .onReceive(NotificationCenter.default.publisher(for: .travelJournalChanged)) { _ in journalChanges += 1 }
        .task(id: [store.revision, journalChanges]) {
            let found = await store.covers()
            var memory: JournalCover?
            if let flight = store.thisWeek(on: fixedNow ?? .now) { memory = await store.cover(of: flight) }
            guard !Task.isCancelled else { return }
            covers = found.compactMap(CoverImage.init)
            memoryCover = CoverImage(memory)
        }
        .sheet(item: $editing) { target in
            switch target {
            case .add: PastFlightEditorSheet(store: store)
            case .edit(let f): PastFlightEditorSheet(store: store, flight: f)
            }
        }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: PastFlightImportState.contentTypes) { result in
            guard case .success(let url) = result else { return }
            Task { importState = await PastFlightImportState.read(url, store: store) }
        }
        .sheet(item: Binding(get: { importState.flatMap { if case .preview(let p) = $0 { p } else { nil } }.map(PreviewItem.init) },
                             set: { if $0 == nil { importState = nil } })) { item in
            PastFlightImportSheet(preview: item.preview, store: store, lookup: lookup)
        }
        // Both alerts offer Try Again (I6): the same delete, or the file picker again.
        .failureAlert($deleteFailure, title: "Couldn't Delete This Flight") {
            if let f = deleteFailed { delete(f) }
        }
        .failureAlert(Binding(get: { if case .failed(let message) = importState { message } else { nil } },
                              set: { if $0 == nil { importState = nil } }),
                      title: "Can't Import This File") {
            choosingFile = true
        }
    }

    /// The import preview as a sheet item.
    private struct PreviewItem: Identifiable {
        var preview: PastFlightImport.Preview
        var id: Int { preview.hashValue }
    }

    private func content(now: Date) -> some View {
        let stats = store.stats
        let flights = store.flights
        return VStack(alignment: .leading, spacing: 12) {
            if store.isOffline {
                // The home's calm offline pill, not an amber error (E12), and the saved copy's age under it.
                OfflineBanner(OfflineBanner.text(hasContent: !flights.isEmpty), retry: reload)
                if !flights.isEmpty, let saved = store.lastUpdated ?? store.fetchedAt {
                    StaleBadge(fetchedAt: saved, ttl: Self.ttl, now: now)
                }
            } else {
                if let error = store.error {
                    ErrorBanner(error: error, hasContent: !flights.isEmpty, retry: reload, signIn: requestSignIn)
                }
                if !flights.isEmpty {
                    SectionFreshness(fetchedAt: store.fetchedAt, ttl: Self.ttl, now: now) { await store.load() }
                    // "Last update ..." once the copy on show is older than the TTL (E12).
                    if let fetched = store.fetchedAt {
                        StaleBadge(fetchedAt: fetched, ttl: Self.ttl, now: now, hidesWhileFresh: true)
                    }
                }
            }
            if flights.isEmpty {
                if !store.hasLoaded && !store.hasCache {
                    LoadingBoard(label: "Loading your passport")
                } else if store.error == nil {
                    emptyState
                }
            } else {
                // The chosen year's passport, or the latest year's.
                if let year = store.year ?? store.years.first {
                    YearPassportBanner(year: year, isNew: year == Self.year(of: now)) { onOpen(.yearPassport(year)) }
                }
                PassportCard(stats: stats, year: store.year, units: units, facts: PassportCardFacts.passport(
                    store.detail, privateFlights: store.privateFlights, units: units.distance, airport: lookup,
                    airline: { reference.airline($0) })) { onOpen(.passport) }
                    .fullPageSource(.passport)
                // No known arrival time: nothing to say about delays, not "0 minutes lost".
                if store.delayReport.withTimes > 0 {
                    DelaysCard(report: store.delayReport, facts: PassportCardFacts.delays(
                        store.delayReport, airline: { reference.airline($0) })) { onOpen(.delays) }
                        .fullPageSource(.delays)
                }
                if let most = store.aircraft.mostFlown {
                    AircraftCard(typeCode: most.icaoType, type: store.mostFlownType, airline: store.mostFlownAirline,
                                 count: Int(most.flights),
                                 facts: PassportCardFacts.aircraft(store.aircraft, units: units.distance)) {
                        onOpen(.aircraftStats)
                    }
                        .fullPageSource(.aircraftStats)
                }
                // Over the whole history only: a chosen year is a question of its own.
                if store.year == nil, let onOpenFlight, let flight = store.thisWeek(on: now) {
                    MemoryCard(flight: flight, from: city(flight.originIcao), to: city(flight.destinationIcao),
                               image: memoryCover?.id == flight.id ? memoryCover?.image : nil, now: now) { onOpenFlight(flight) }
                }
                if let onOpenFlight, !covers.isEmpty {
                    PhotoStrip(covers: covers, city: city, onOpen: onOpenFlight)
                        .contentMargins(.horizontal, 16, for: .scrollContent)
                        .scaledPadding(.horizontal, -16)
                        .scaledPadding(.top, 6)
                }
                PastFlightsSection(flights: flights, lookup: lookup, sort: $sort, actions: actions, onOpen: onOpenFlight)
                    .scaledPadding(.horizontal, -16)
                    .scaledPadding(.top, 14)
            }
        }
        .scaledPadding(.horizontal, 16)
        .scaledPadding(.top, 4)
        .scaledPadding(.bottom, 32)
    }

    private func city(_ icao: String) -> String { lookup(icao)?.city ?? icao }

    private static func year(of date: Date) -> Int { Calendar(identifier: .gregorian).component(.year, from: date) }

    private var emptyState: some View {
        VStack(spacing: 6) {
            EmptyStateIllustration()
                .scaledPadding(.bottom, 14)
            Text("Your passport starts here")
                .scaledFont(20, weight: .semibold)
                .foregroundStyle(Theme.primary)
                .accessibilityAddTraits(.isHeader)
            Text("Past flights you add or import collect stamps here.")
                .scaledFont(15)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Chip(title: "Add Past Flight", symbol: "plus", selected: false) { editing = .add }
                if let onImport {
                    Chip(title: "Import", symbol: "square.and.arrow.down", selected: false) { onImport() }
                } else {
                    Chip(title: "Import CSV", symbol: "square.and.arrow.down", selected: false) { choosingFile = true }
                }
            }
            .scaledPadding(.top, 18)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .scaledPadding(.top, 20)
        .scaledPadding(.bottom, 40)
    }

    private func reload() { Task { await store.load() } }
}

#if DEBUG
// MARK: - Previews

/// A history with nothing in it, for the empty state.
struct EmptyHistory: HistoryService {
    func pastFlights() async throws(APIError) -> [PastFlight] { [] }
    func export(_ format: ExportFormat) async throws(APIError) -> Data { Data() }
    func add(_ flight: PastFlight) async throws(APIError) -> PastFlight { flight }
    func addAll(_ flights: [PastFlight]) async throws(APIError) -> [PastFlight] { flights }
    func update(_ flight: PastFlight) async throws(APIError) -> PastFlight { flight }
    func delete(_ id: PastFlight.ID) async throws(APIError) {}
}

/// A Passport store from the seed history, optionally failing or offline.
struct PassportPreview: View {
    enum Mode { case full, year, sparse, empty, failed, error, offline, stale, loading }
    var mode: Mode = .full
    @State private var store: PassportStore?

    var body: some View {
        Group {
            if let store {
                PassportView(store: store, lookup: PreviewData.airport, now: PreviewData.now)
            } else {
                ProgressView()
            }
        }
        .task { store = await Self.makeStore(mode) }
    }

    static func makeStore(_ mode: Mode) async -> PassportStore {
        let svc = FakeHistoryService()
        switch mode {
        case .full, .year, .sparse:
            let s = PassportStore(history: svc)
            await s.load()
            if mode == .year { s.year = 2025 }
            if mode == .sparse { s.year = s.years.last }
            return s
        case .empty:
            let s = PassportStore(history: EmptyHistory())
            await s.load()
            return s
        case .failed:
            let s = PassportStore(history: svc, cache: EmptyPreviewCache())
            await svc.setNextError(.offline)
            await s.load()
            return s
        case .stale:
            let s = PassportStore(history: svc)
            await s.load()
            s.fetchedAt = PreviewData.now.addingTimeInterval(-2 * 86_400)
            return s
        case .loading:
            return PassportStore(history: svc)
        case .error:
            let s = PassportStore(history: svc)
            await s.load()
            await svc.setNextError(.providerUnavailable)
            await s.load()
            return s
        case .offline:
            let s = PassportStore(history: svc, cache: PreviewCache(age: 2 * 86_400))
            await svc.setNextError(.offline)
            await s.load()
            return s
        }
    }
}

#Preview("All time, dark") { PassportPreview().preferredColorScheme(.dark) }
#Preview("All time, light") { PassportPreview().preferredColorScheme(.light) }
#Preview("One year, miles") { PassportPreview(mode: .year).environment(\.units, Units(distance: .mi)).preferredColorScheme(.dark) }
#Preview("Sparse year") { PassportPreview(mode: .sparse).preferredColorScheme(.dark) }
#Preview("Empty") { PassportPreview(mode: .empty).preferredColorScheme(.dark) }
#Preview("Failed, nothing saved") { PassportPreview(mode: .failed).preferredColorScheme(.dark) }
#Preview("Online, history stale") { PassportPreview(mode: .stale).preferredColorScheme(.dark) }
#Preview("Loading") { PassportPreview(mode: .loading).preferredColorScheme(.dark) }
#Preview("Error, data kept") { PassportPreview(mode: .error).preferredColorScheme(.dark) }
#Preview("Offline, stale") { PassportPreview(mode: .offline).preferredColorScheme(.light) }
#endif
