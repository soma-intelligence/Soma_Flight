import FlightKit
import MapKit
import SwiftUI

/// The iOS home: the satellite globe full screen, a resizable sheet over it holding My Flights or
/// Passport, a floating tab pill with a round search button, and a gear for Settings. Flights and
/// airports open as cards sliding up inside the sheet while the globe moves onto them; an open flight
/// is drawn alone on the globe. The state is FlightKit's `HomeModel`, shared with the Mac sidebar.
/// A regular width iPad window (and the iPad app on Apple Vision Pro) gets `RegularHomeView` instead: the
/// same globe with floating panels, the modal sheets shared with the iPhone layout. An unfolded Duo gets
/// panels with the tab pill held sideways and `DuoSplitHomeView` held upright (`HomeLayout`).
struct RootTabView: View {
    @State private var home: HomeModel
    @State private var selection: GlobeSelection?
    @State private var labels = true
    /// The globe's rain layer, turned on from the map's controls.
    @State private var precipitation: PrecipitationStore
    @State private var showSearch = false
    /// The query Search runs when it opens from Siri, Shortcuts or a search link.
    @State private var searchQuery: String?
    /// The live Search while it is open. It outlives the sheet: a fold swaps the layout and with it the
    /// branch's `.sheet`, and the same store is presented again with its text.
    @State private var search = OpenSearch()
    /// Where a Passport card zooms into its full page.
    @Namespace private var pageZoom
    /// Ties the compass under the map buttons to the globe: the map's own safe area moves with the sheet,
    /// so MapKit's compass would move with it.
    @Namespace private var mapScope
    @State private var showSettings = false
    /// The Nearby Flights radar, opened from the map's Live control.
    @State private var showRadar = false
    /// The screen and its safe areas, which place the sheet's three detents.
    @State private var geometry = SheetGeometry.standard
    @StoredUnits private var units: Units
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// The window's size, measured behind the home. It is zero until the first frame, which resolves to the
    /// sheet on an iPhone.
    @State private var windowSize: CGSize = .zero
    /// The window's trailing safe area in the sheet layout: the folded iPhone Duo keeps a column free beside
    /// the sheet (its status column), where the tabs stand as a rail.
    @State private var trailingInset: CGFloat = 0
    @State private var bottomInset: CGFloat = 0
    /// Where the sheet's right edge sits in the window; the folded Duo's sheet stops short of the edge.
    @State private var sheetMaxX: CGFloat = 0
    /// A free column this wide, upright, takes the tabs as a side rail (owner's call, 2026-12-11): the folded
    /// iPhone Duo. A full-width iPhone sheet leaves none; a phone on its side is never upright.
    static let sideRailWidths: ClosedRange<CGFloat> = 56...140
    /// The free column beside the sheet: the trailing safe area, or the gap the system sheet leaves.
    private var sideColumn: CGFloat {
        max(trailingInset, sheetMaxX > 0 ? windowSize.width - sheetMaxX : 0)
    }
    private var sideRail: Bool {
        windowSize.height > windowSize.width && Self.sideRailWidths.contains(sideColumn)
    }
    /// Search is being presented again (`presentSearch` while it is open): the close in between is not a close.
    @State private var reopeningSearch = false
    /// Per tab, bumped when the selected tab is tapped again with no card open: that list scrolls to its top (I10).
    @State private var scrollSignals: [HomeTab: Int] = [:]

    init(home: HomeModel) {
        _home = State(initialValue: home)
        _precipitation = State(initialValue: PrecipitationStore(service: home.env.precipitation))
    }

    private var env: AppEnvironment { home.env }
    private var shell: ShellModel { home.shell }

    /// The layout the window's shape asks for (see `HomeLayout`).
    private var layout: HomeLayout {
        HomeLayout.resolve(isPad: UIDevice.current.userInterfaceIdiom == .pad, regularWidth: sizeClass == .regular,
                           size: windowSize)
    }

    var body: some View {
        Group {
            if windowSize == .zero && UIDevice.current.userInterfaceIdiom == .phone {
                // Not measured yet: black, so an unfolded cold launch does not build the sheet home first.
                Color.black.ignoresSafeArea()
            } else {
                switch layout {
                case .sheet: compactHome
                case .panels: regularHome(branch: .panels)
                case .duoSideways: regularHome(branch: .duoSideways)
                case .duoUpright: duoUprightHome
                }
            }
        }
        // The full window, safe areas included: the shape that decides the layout.
        .background {
            Color.clear
                .onGeometryChange(for: CGSize.self) { $0.size } action: { windowSize = $0 }
                .ignoresSafeArea()
        }
        .onChange(of: layout) { _, new in
            home.shell.didChangeLayout(to: new)
        }
        .onChange(of: selection) { _, picked in
            guard let picked else { return }
            selection = nil
            home.select(picked)
        }
        // Account changes and the Live Activity rules run above this view (HomeModel's session watch
        // and SignInGate), so they still run once Sign In has replaced it.
        .task {
            await home.start()
            #if DEBUG
            // Taken off screen by the launch gate meanwhile: the home that came back applies them.
            guard !Task.isCancelled else { return }
            home.applyLaunchArguments()
            // Screenshot runs: `-sheet settings` or `-sheet search` opens that sheet over the home.
            switch UserDefaults.standard.string(forKey: "sheet") {
            case "settings": showSettings = true
            case "search": presentSearch()
            default: break
            }
            await home.applyPushLaunchArguments()
            await home.applyLiveActivityLaunchArguments()
            #endif
        }
        // The rain layer stays current while it is on and the app is on screen.
        .task(id: precipitation.isOn && scenePhase == .active) {
            guard scenePhase == .active else { return }
            await precipitation.run { home.showToast("The rain map didn't load. Try again.", isError: true) }
        }
        .onChange(of: home.pushSerial) { Task { await home.processInbox() } }
        .onChange(of: home.searchRequest, initial: true) { _, query in openSearch(query) }
        .onChange(of: [home.passportRequested, home.passport.hasLoaded, home.passport.years.isEmpty], initial: true) { _, now in
            guard now[0] else { return }
            showSearch = false; showSettings = false
            home.openRequestedPassport()
        }
        // A notification opens a flight under Search or Settings: they close so it shows.
        .onChange(of: shell.path) { _, path in
            if !path.isEmpty { showSearch = false; showSettings = false }
        }
        // The search sheet covers the tab pill: a follow's toast waits for it to close.
        .onChange(of: showSearch) { _, open in
            if !open && reopeningSearch {
                // presentSearch's toggle: bring the sheet back on the next turn, without the close path.
                reopeningSearch = false
                Task { @MainActor in showSearch = true }
                return
            }
            home.searchOpen = open
            if !open { search.finish(); searchQuery = nil }
        }
        // A confirmation email shared to the app from Mail (the share extension's inbox).
        .onChange(of: scenePhase) { _, phase in if phase == .active { home.takeSharedEmails() } }
        // Another account's search is not brought back (I11).
        .onChange(of: home.owner) { search.forget() }
        .environment(\.units, units)
        .environment(\.connectivity, home.connectivity)
}

    /// The panels home: the globe across the window, the tab and the open card in one floating panel. The
    /// iPad and the Duo held sideways both show the iPhone's tab pill at the panel's foot (owner's call,
    /// 2026-11-08: no system sidebar on the iPad). The modal sheets hang from it directly, as no home sheet
    /// is up.
    private func regularHome(branch: HomeLayout) -> some View {
        modals(branch: branch, RegularHomeView(home: home, selection: $selection, labels: labels, precipitation: precipitation.shown, mapScope: mapScope,
                               onSearch: { presentSearch() }, onSettings: { showSettings = true },
                               onReselect: reselectTab, scrollSignals: scrollSignals) { tab in
            tabScreen(tab)
        } mapControls: {
            panelMapControls
        }
        .environment(\.fullPageZoom, pageZoom))
    }

    /// The unfolded Duo held upright: the globe over a fixed pane, the modal sheets hanging from it.
    private var duoUprightHome: some View {
        modals(branch: .duoUpright, DuoSplitHomeView(home: home, selection: $selection, labels: labels, precipitation: precipitation.shown, mapScope: mapScope,
                                onSearch: { presentSearch() }, onSettings: { showSettings = true },
                                onReselect: reselectTab, scrollSignals: scrollSignals) { tab in
            tabScreen(tab)
        } mapControls: {
            panelMapControls
        }
        .environment(\.fullPageZoom, pageZoom))
    }

    /// The map control capsule, shared by both panel layouts (`RegularHomeView`, `DuoSplitHomeView`).
    private var panelMapControls: some View {
        mapButtons(hidden: false)
    }

    /// The iPhone home (and the iPad in a compact width): the globe under the resizable sheet.
    private var compactHome: some View {
        HomeGlobe(home: home, selection: $selection, labels: labels, precipitation: precipitation.shown, geometry: geometry,
                  controlsScope: mapScope)
            .background { Color.black.ignoresSafeArea() }
            // The whole screen, with the safe areas it ignores still reported: the detents' frame.
            .background {
                Color.clear
                    .onGeometryChange(for: SheetGeometry.self) { proxy in
                        SheetGeometry(screenHeight: proxy.size.height, safeTop: proxy.safeAreaInsets.top,
                                      safeBottom: proxy.safeAreaInsets.bottom)
                    } action: { geometry = $0 }
                    .ignoresSafeArea()
            }
            .background {
                Color.clear
                    .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: {
                        trailingInset = $0.trailing; bottomInset = $0.bottom
                    }
                    .ignoresSafeArea()
            }
            .overlay(alignment: .topTrailing) { mapButtons(hidden: home.shell.detent == .expanded) }
            // The folded Duo: the tabs and Search stand in the free column beside the sheet, at its foot.
            .overlay(alignment: .bottomTrailing) {
                if sideRail {
                    @Bindable var home = home
                    HomeTabPill(tab: $home.tab, axis: .vertical, onSearch: { presentSearch() }, onReselect: reselectTab)
                        .frame(width: sideColumn)
                        .padding(.bottom, max(bottomInset, 12) + 8)
                        .ignoresSafeArea()
                }
            }
            .mapScope(mapScope)
            .sheet(isPresented: .constant(true)) { sheet }
    }

    /// Opens Search for a query Siri, Shortcuts or a link asked for, over any open card.
    private func openSearch(_ query: String?) {
        guard let query else { return }
        home.searchRequest = nil
        showSettings = false
        presentSearch(query: query.isEmpty ? nil : query)
    }

    /// Opens Search. The store is picked here, in the action, never in the sheet's closure: the closure re-runs
    /// while the sheet slides away and after a fold, and must only read the current store. A Search closed a
    /// few minutes ago comes back with its query and results (I11, `SearchKeeper`); otherwise a fresh store.
    /// When Search is already open its store stays and the sheet is presented again: after a fold SwiftUI can
    /// drop the presentation while `showSearch` stays true, and the button must always bring it back.
    private func presentSearch(query: String? = nil) {
        if showSearch {
            // A Siri, Shortcuts or link query while Search is up: the open sheet runs it, no toggle.
            if let query { searchQuery = query; return }
            reopeningSearch = true
            showSearch = false
            return
        }
        search.begin { env.makeSearchStore() }
        searchQuery = query
        showSearch = true
    }

    // MARK: Sheet

    private var sheet: some View {
        @Bindable var shell = home.shell
        // Each screen slides up over the one below as a card, and its X drops it back down.
        // A Passport past flight zooms out of its row and back into it; the other cards crossfade.
        return modals(branch: .sheet, CardStack(path: shell.path, onPop: shell.close, zoomID: \.zoomID) {
            tabRoot
        } card: { route in
            HomeDestination(home: home, route: route)
        }
        .environment(\.fullPageZoom, pageZoom)
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxX } action: { sheetMaxX = $0 }
        .presentationDetents(geometry.presentationDetents, selection: Binding(
            get: { geometry.presentationDetent(for: shell.detent) },
            set: { shell.detent = geometry.detent(for: $0) }))
        // The grab handle shows the sheet can be dragged between its three heights (owner's call, 2026-11-01).
        .presentationDragIndicator(.visible)
        // Below the top height a swipe raises the sheet instead of scrolling its page; the page scrolls only
        // once the sheet is fully up (owner's call, 2026-11-01).
        .presentationContentInteraction(.resizes)
        .presentationBackgroundInteraction(.enabled)
        .presentationBackground(Theme.background)
        .presentationCornerRadius(Theme.sheetRadius)
        .interactiveDismissDisabled())
    }

    /// Search, Settings, the Passport pages, an invitation and the imports, over whichever home is up.
    /// `branch` is the layout this home belongs to. When a fold or a turn tears that home down, its Search
    /// sheet goes with it and writes false: that write is dropped, so `showSearch` stays true and the new
    /// home presents Search again on the same store. A close from the current home goes through.
    private func modals(branch: HomeLayout, _ content: some View) -> some View {
        @Bindable var home = home
        let searchShown = Binding(get: { showSearch }, set: { open in
            if !open && branch != layout { return }
            showSearch = open
        })
        // The follow limit's Upgrade (a flight card, My Flights) opens Soma Flight Pro over this home.
        return content
        .paywallHost()
        .sheet(isPresented: searchShown) {
            // The store is made when Search opens (`presentSearch`); here it is only read.
            if let store = search.current {
                SearchSheet(store: store, lookup: env.lookup,
                            alreadyFollowed: FollowedFlights(home.followed), frequent: home.frequent,
                            known: KnownFlight.list(followed: home.followed, past: home.passport.flights),
                            onFollowed: { flight in Task { await home.didFollow(flight) } },
                            onImport: { showSearch = false; home.showImport = true },
                            onAirport: { code in showSearch = false; home.open(airport: code) },
                            onOpen: { flight in showSearch = false; home.open(flight: flight) },
                            onOpenKnown: { flight in showSearch = false; home.open(known: flight) },
                            onPlan: { home.followLater.add([$0]) }, planned: Set(home.followLater.items.map(\.id)),
                            query: search.pending(searchQuery), onQueryRun: { search.ran($0) })
                    .environment(\.units, units)
            }
        }
        // A Passport card's page covers the whole screen over the home sheet. In the panels homes (iPad, Duo
        // sideways) it opens in the left panel instead (`RegularHomeView`), never full screen.
        .fullScreenCover(item: branch == .panels || branch == .duoSideways ? .constant(nil) : $home.fullPage) { page in
            FullPageView(page: page, store: home.passport, lookup: env.lookup) { home.fullPage = nil }
                .environment(\.units, units)
                .environment(\.traveller, Traveller(name: home.profile.displayName, photo: home.profile.photo, id: home.owner))
                .fullPageZoom(page, in: pageZoom)
        }
        .sheet(isPresented: $showSettings) {
            SettingsSheet(session: home.session, units: $units, history: home.env.history,
                          onDeleteAccount: { await home.session.deleteAccount(appleAuthorizationCode: $0) },
                          notifications: home.notificationSettings, calendar: home.calendar, friends: home.friends,
                          profile: home.profile,
                          travelTools: TravelToolsSource(store: home.passport, lookup: env.lookup,
                                                         travellerName: home.profile.displayName),
                          flights: home.myFlights)
                .environment(\.units, units)
        }
        // An invitation link the app was opened with: accept or decline.
        .sheet(item: $home.pendingInvite) { invite in
            FriendInviteSheet(invite: invite, onAnswer: { await home.answerInvite(accept: $0) },
                              onClose: { home.pendingInvite = nil })
                .presentationDetents([.medium])
        }
        // A boarding pass opened from Mail, Files or an airline app.
        .passImportSheet(home)
        // The Import screen, from the Passport's add menu, Add Flight or a shared email.
        .importSheet(home, suspended: showSearch)
        .environment(\.units, units)
    }

    /// VoiceOver's "Expand" and "Collapse" on the tab's title, one detent at a time.
    private var detentActions: SheetDetentActions {
        let shell = home.shell
        return SheetDetentActions(
            expand: shell.detent.raised.map { up in { withAnimation(.smooth) { shell.detent = up } } },
            collapse: shell.detent.lowered.map { down in { withAnimation(.smooth) { shell.detent = down } } })
    }

    private var tabRoot: some View {
        @Bindable var home = home
        return HomeSheetBody(tab: $home.tab, onSearch: { presentSearch() }, onReselect: reselectTab,
                             scrollSignals: scrollSignals, showsPill: !sideRail) { tab in
            tabScreen(tab)
                // Only on the tab roots: the modal sheets (Settings, Search) have titles of their own.
                .environment(\.sheetDetentActions, detentActions)
                .environment(\.sheetDetent, shell.detent)
                .environment(\.sheetContentRoom, geometry.contentRoom(in: shell.detent))
                .environment(\.refreshAirports, home.refreshAirports)
                .overlay(alignment: .topTrailing) {
                    ProfileButton(profile: home.profile) { showSettings = true }
                        .padding(.top, 19)
                        .padding(.trailing, 16)
                }
        } toast: {
            ToastSlot(home: home)
        }
        #if DEBUG
        .overlay(alignment: .topTrailing) {
            if env.flights is FakeFlightService, ProcessInfo.processInfo.arguments.contains("-qualityLab") {
                FlightQualityMenu(home: home)
                    .padding(.top, 19)
                    .padding(.trailing, home.tab == .flights ? 68 : 122)
            }
        }
        #endif
    }

    /// The selected tab tapped again (I10): the open cards close first; with none open, the list scrolls to
    /// its top.
    private func reselectTab() {
        switch TabReselect.action(cardsOpen: !shell.path.isEmpty) {
        case .popCards: shell.path.removeAll()
        case .scrollToTop: scrollSignals[home.tab, default: 0] += 1
        }
    }

    @ViewBuilder private func tabScreen(_ tab: HomeTab) -> some View {
        switch tab {
        case .flights:
            MyFlightsView(store: home.myFlights, onSelect: home.open(flight:), onSearch: { presentSearch() },
                          lookup: env.lookup, planned: home.followLater.items,
                          onRemovePlanned: { home.followLater.remove($0) },
                          onImport: { home.showImport = true },
                          onUnfollow: { home.unfollowWithUndo($0) },
                          passportYears: home.passport.years, onOpenPassport: { home.fullPage = .yearPassport($0) })
        case .friends:
            FriendsView(store: home.friends, onOpenFriend: home.open(friend:), lookup: env.lookup)
        case .passport:
            PassportView(store: home.passport, lookup: env.lookup, onOpen: { home.fullPage = $0 },
                             onOpenFlight: home.open(past:), onImport: { home.showImport = true },
                             travellerName: home.profile.displayName,
                             onError: { home.showToast($0, isError: true) },
                             onDelete: { home.deletePastFlightWithUndo($0) })
        }
    }

    // MARK: Map controls

    /// The map's controls, top right (R2): a vertical glass capsule with the rain layer and the place-name switch
    /// (the map style), and the control tower in a bubble of its own under it (owner's call, 2026-12-22). The tower
    /// opens a menu with Nearby Flights (the radar, when this build has it) and Airports (the airports list with
    /// their live delays); without the radar it opens Airports at once. While the rain shows, a line under them
    /// says which hour it is for. MapKit's compass shows last, only while the globe is turned. Shown over the map in
    /// the medium and collapsed detents; expanded, the sheet covers the map and they fade out (`hidden`).
    private func mapButtons(hidden: Bool) -> some View {
        VStack(alignment: .trailing, spacing: 10) {
            MapControlCapsule([
                MapControlItem(precipitation.isOn ? "Hide Rain" : "Show Rain",
                               systemImage: precipitation.isOn ? "cloud.rain.fill" : "cloud.rain",
                               isSelected: precipitation.isOn, isBusy: precipitation.isLoading) { precipitation.toggle() },
                MapControlItem(labels ? "Hide Place Names" : "Show Place Names",
                               systemImage: labels ? "map.fill" : "map") { labels.toggle() },
            ])
            MapControlCapsule([liveControl])
            if let rain = precipitation.shown {
                Text("Rain forecast, \(rain.validAt.formatted(.dateTime.hour()))")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .glassEffect(.regular, in: .capsule)
                    .transition(.opacity)
            }
            // MapKit's compass, only while the globe is turned.
            MapCompass(scope: mapScope)
                .mapControlVisibility(.automatic)
        }
        .padding(.trailing, 12)
        .padding(.top, 8)
        .opacity(hidden ? 0 : 1)
        .allowsHitTesting(!hidden)
        .accessibilityHidden(hidden)
        .animation(.smooth(duration: 0.25), value: home.shell.detent)
        .animation(.smooth(duration: 0.2), value: precipitation.shown)
        #if os(iOS)
        .fullScreenCover(isPresented: $showRadar) {
            RadarView(store: env.makeRadarStore(), onClose: { showRadar = false })
        }
        #endif
    }

    /// The single Live control: Nearby Flights and Airports in a menu, or Airports alone without the radar.
    private var liveControl: MapControlItem {
        guard env.nearby.isAvailable else {
            return MapControlItem("Airports", icon: .controlTower) { home.openAirports() }
        }
        return .menu("Live", icon: .controlTower) {
            Button("Nearby Flights", systemImage: "dot.radiowaves.left.and.right") { showRadar = true }
            Button { home.openAirports() } label: { Label { Text("Airports") } icon: { Image.controlTower } }
        }
    }
}

// MARK: - Globe

/// The globe under the sheet, in a view of its own so only what it reads redraws it: the arcs, the
/// focus, the isolated flight and the detent (for MapKit's logo). The camera frames the area above the
/// medium sheet in every detent (`ShellModel.mapInset(in:)`), so a detent change leaves the globe still
/// and the open flight stays framed above the sheet; the map's safe area ends under the collapsed sheet's
/// top, so the Apple Maps logo and Legal link stay behind the sheet and never move
/// (`ShellModel.globeInsets(in:detent:)`).
private struct HomeGlobe: View {
    var home: HomeModel
    @Binding var selection: GlobeSelection?
    var labels: Bool
    var precipitation: PrecipitationMap?
    var geometry: SheetGeometry
    var controlsScope: Namespace.ID

    var body: some View {
        let content = home.globe
        let insets = ShellModel.globeInsets(in: geometry, detent: home.shell.detent)
        GlobeMap(routes: content.routes, planes: content.planes, airports: content.airports, selection: $selection,
                 focus: home.focus, recenter: home.shell.recenter, labels: labels, precipitation: precipitation,
                 isolation: home.isolation,
                 insets: insets, controlsScope: controlsScope,
                 airportStatus: content.status)
            // The whole screen, its safe area entirely the map's own (`insets`), lifted so that safe area
            // can reach above the screen's top; the lift's strip at the bottom is always under the sheet.
            .ignoresSafeArea()
            .offset(y: -insets.lift)
    }
}

// MARK: - Modal sheets

/// The Search that is open, kept by `RootTabView` so a layout switch does not lose it, and for a few
/// minutes after it closes so reopening finds the query and results (I11, `SearchKeeper`).
@MainActor private final class OpenSearch {
    private let keeper = SearchKeeper()
    /// The store of the Search that is open, or of the last one while it slides away.
    var current: SearchStore? { keeper.current }
    private var ranQuery: String?

    /// A new opening: the kept store when it is recent, else `make()`'s, and no query has run yet.
    func begin(make: () -> SearchStore) { _ = keeper.open(make: make); ranQuery = nil }

    /// The query still to run: not the one that already ran in this open Search.
    func pending(_ query: String?) -> String? { query == ranQuery ? nil : query }
    func ran(_ query: String) { ranQuery = query }

    /// Search closed: the marker goes, and the store is kept for the closing sheet and a reopening soon after.
    func finish() { ranQuery = nil; keeper.close() }

    /// An account change: the next opening starts fresh.
    func forget() { keeper.forget() }
}

/// Search in its own sheet over the home sheet.
private struct SearchSheet: View {
    var store: SearchStore
    var lookup: (String) -> Airport?
    var alreadyFollowed: FollowedFlights
    var frequent: [FrequentItem]
    var known: [KnownFlight]
    var onFollowed: (Flight) -> Void
    var onImport: () -> Void
    var onAirport: (String) -> Void
    var onOpen: (Flight) -> Void
    var onOpenKnown: (KnownFlight) -> Void
    var onPlan: (UpcomingFlight) -> Void
    var planned: Set<UpcomingFlight.ID>
    /// Run once when given (Siri, Shortcuts, a search link).
    var query: String?
    /// Told which query ran, so a fold that presents the sheet again does not run it over the typed text.
    var onQueryRun: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    init(store: SearchStore, lookup: @escaping (String) -> Airport?, alreadyFollowed: FollowedFlights,
         frequent: [FrequentItem], known: [KnownFlight],
         onFollowed: @escaping (Flight) -> Void, onImport: @escaping () -> Void, onAirport: @escaping (String) -> Void,
         onOpen: @escaping (Flight) -> Void, onOpenKnown: @escaping (KnownFlight) -> Void,
         onPlan: @escaping (UpcomingFlight) -> Void, planned: Set<UpcomingFlight.ID>,
         query: String? = nil, onQueryRun: @escaping (String) -> Void = { _ in }) {
        self.store = store; self.onQueryRun = onQueryRun
        self.lookup = lookup; self.alreadyFollowed = alreadyFollowed; self.frequent = frequent; self.known = known
        self.onFollowed = onFollowed; self.onImport = onImport; self.onAirport = onAirport; self.onOpen = onOpen
        self.onOpenKnown = onOpenKnown
        self.onPlan = onPlan; self.planned = planned; self.query = query
    }

    var body: some View {
        // The close button sits beside the field, at the very top with it.
        SearchView(store: store, onFollowed: onFollowed, lookup: lookup, alreadyFollowed: alreadyFollowed,
                   frequent: frequent, onImport: onImport, onAirport: onAirport, known: known,
                   onPlan: onPlan, planned: planned, onOpen: onOpen, onOpenKnown: onOpenKnown, onClose: { dismiss() })
            .task(id: query) {
                guard let query, !query.isEmpty else { return }
                onQueryRun(query)
                store.text = query
                await store.search()
            }
            #if DEBUG
            // Screenshot runs: `-searchText UA1527` runs that search when the sheet opens.
            .task {
                guard let query = UserDefaults.standard.string(forKey: "searchText"), store.text.isEmpty else { return }
                store.text = query
                await store.search()
            }
            #endif
            .presentationDetents([.large])
            .presentationBackground(Theme.background)
            .presentationCornerRadius(Theme.sheetRadius)
    }
}

private struct SettingsSheet: View {
    var session: SessionStore
    @Binding var units: Units
    var history: any HistoryService
    var onDeleteAccount: (String?) async -> Bool
    var notifications: NotificationSettingsStore
    var calendar: CalendarSync?
    var friends: FriendsStore?
    var profile: ProfileStore?
    var travelTools: TravelToolsSource?
    var flights: MyFlightsStore?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // Signed out, the gate shows Sign In instead of the home, so this sheet closes with it.
        // Notifications, Calendar and Acknowledgements slide up as cards inside this sheet, each with
        // its own X over this one.
        SettingsView(session: session, units: $units, history: history, onDeleteAccount: onDeleteAccount,
                     notifications: notifications, calendar: calendar, friends: friends, profile: profile,
                     travelTools: travelTools, flights: flights, onClose: { dismiss() })
        .presentationDetents([.large])
        .presentationBackground(Theme.background)
        .presentationCornerRadius(Theme.sheetRadius)
    }
}
