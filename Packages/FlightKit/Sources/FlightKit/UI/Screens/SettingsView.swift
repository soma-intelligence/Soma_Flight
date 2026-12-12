import SwiftUI

/// Account, units, alerts, privacy, data export, account deletion and about, as a grouped list
/// of icon rows. A row whose action the shell has not supplied is not drawn, so nothing taps to
/// no effect.
public struct SettingsView: View {
    var session: SessionStore
    @Binding var units: Units
    var onSignIn: (() -> Void)?
    var history: (any HistoryService)?
    /// Deletes the account; its argument is the Apple authorization code for an Apple account, else nil.
    var onDeleteAccount: ((String?) async -> Bool)?
    /// The Notifications screen's store; nil keeps the row opening the system settings.
    var notifications: NotificationSettingsStore?
    /// The Calendar screen's sync; nil hides its row.
    var calendar: CalendarSync?
    /// The name and emoji friends see (Account); nil hides the rows.
    var friends: FriendsStore?
    /// The name and photo (Profile); it replaces the plain name field when set.
    var profile: ProfileStore?
    /// The history behind the Travel Tools rows; nil hides the section.
    var travelTools: TravelToolsSource?
    /// The followed flights, whose freshness the Profil's sync row shows; nil leaves the row out.
    var flights: MyFlightsStore?
    var scrolls: Bool
    /// The closing data note of the Mac settings page.
    var dataNote: Bool
    var onClose: (() -> Void)?
    /// The App Icon picker's model; the phone builds its own on the system setting, snapshots pass a fake.
    var iconModel: AppIconModel?

    #if os(macOS)
    static let defaultDataNote = true
    #else
    static let defaultDataNote = false
    #endif

    @Environment(\.openURL) private var openURL
    @State private var confirming: Confirmation?
    @Environment(ProStore.self) private var pro: ProStore?
    @State private var deleting = false
    @State private var showingAcknowledgements = false
    @State private var showingNotifications = false
    @State private var showingCalendar = false
    @State private var showingDocuments = false
    @State private var showingUnits = false
    @State private var showingAppIcon = false
    /// The first card shows its first rows only until "Show all" (as Karla Health's Settings do).
    @State private var showsAllPreferences = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The Profil, opened from the account row.
    @State private var showingProfile = false
    /// Travel Documents pushed over the Profil sheet (the Mac).
    @State private var profileDocuments = false
    #if os(iOS)
    /// The app icon in use on the phone.
    @State private var systemIcon = AppIconModel(setter: SystemAppIconSetting())
    #endif
    /// The travel documents vault; nil hides its row.
    @Environment(\.travelDocuments) private var documents
    /// Which security lane the leave time counts (`LeaveTimeSettings`).
    @AppStorage(LeaveTimeSettings.precheckKey) private var precheck = false
    /// The deletion failed and the account is still signed in.
    @State private var deleteFailure: APIError?
    /// The export sheet offered from the deletion dialog (D5).
    @State private var exportingFirst = false
    /// The Suggest a Feature sheet.
    @State private var suggesting = false

    private enum Confirmation: Identifiable {
        case signOut, deleteAccount
        var id: Self { self }
    }

    /// The deletion dialog's copy.
    static let deleteTitle = "Delete your account?"
    static let deleteMessage = "This removes the flights you follow, your flight history, your friends, the travel documents synced to your account, your profile photo and your Live Activities. Your app settings stay on this device until you delete the app. This can't be undone."
    /// Added to the deletion dialog while a Pro subscription renews: deleting the account does not stop
    /// Apple's billing (5.1.1(v), P-05).
    static let deleteSubscriptionNote = "Your Soma Flight Pro subscription keeps renewing until you cancel it in your Apple Account."
    static let manageSubscriptionTitle = "Manage Subscription"
    static let subscriptionsURL = URL(string: "https://apps.apple.com/account/subscriptions")!

    /// A Pro subscription that renews: the deletion dialog warns about billing and offers to manage it.
    static func renews(_ access: ProAccess?) -> Bool {
        guard case .subscription(_, _, let willRenew, _)? = access else { return false }
        return willRenew != false
    }

    /// The deletion dialog's message in the user's language, the subscription note first when one renews.
    static func deleteMessage(_ access: ProAccess?) -> String {
        let base = UIText.localized(deleteMessage)
        return renews(access) ? UIText.localized(deleteSubscriptionNote) + "\n\n" + base : base
    }

    /// Offered next to Delete Account when there is a history to export first (D5).
    static let exportFirstTitle = "Export My History First"

    /// - Parameters:
    ///   - onSignIn: shows the sign-in screen from the signed-out account row; nil hides the button.
    ///   - history: where the JSON and CSV exports are read from, built on the device and handed to the
    ///     share sheet; nil hides the export rows.
    ///   - onDeleteAccount: runs after the user confirms deleting the account (`SessionStore.deleteAccount()`);
    ///     nil hides the row. When it returns false, the session's error is shown.
    ///   - notifications: the alert categories (`HomeModel.notificationSettings`); the Notifications row
    ///     opens its screen. Nil keeps the row opening the system settings.
    ///   - calendar: the calendar sync (`HomeModel.calendar`); the Calendar row opens its screen. Nil hides the row.
    ///   - friends: the Friends store (`HomeModel.friends`); Account then holds the name and emoji friends see.
    ///   - profile: the user's name and photo (`HomeModel.profile`); Profile then shows them and opens the editor.
    ///   - travelTools: the Passport history; Travel Tools then lists the year in review, the route poster, the
    ///     Schengen count, status goals and expense reports. Nil hides the section.
    ///   - flights: the followed flights (`HomeModel.myFlights`); the Profil's sync row says how fresh they are.
    ///   - onClose: closes Settings from the round X at the top right (the phone's sheet); nil leaves it out.
    public init(session: SessionStore, units: Binding<Units>, onSignIn: (() -> Void)? = nil,
                history: (any HistoryService)? = nil, onDeleteAccount: ((String?) async -> Bool)? = nil,
                notifications: NotificationSettingsStore? = nil, calendar: CalendarSync? = nil,
                friends: FriendsStore? = nil, profile: ProfileStore? = nil, travelTools: TravelToolsSource? = nil,
                flights: MyFlightsStore? = nil, onClose: (() -> Void)? = nil) {
        self.init(session: session, units: units, onSignIn: onSignIn, history: history,
                  onDeleteAccount: onDeleteAccount, notifications: notifications, calendar: calendar, friends: friends,
                  profile: profile, scrolls: true, onClose: onClose)
        self.travelTools = travelTools
        self.flights = flights
    }

    init(session: SessionStore, units: Binding<Units>, onSignIn: (() -> Void)? = nil,
         history: (any HistoryService)? = nil, onDeleteAccount: ((String?) async -> Bool)? = nil,
         notifications: NotificationSettingsStore? = nil, calendar: CalendarSync? = nil, friends: FriendsStore? = nil,
         profile: ProfileStore? = nil,
         scrolls: Bool, dataNote: Bool = SettingsView.defaultDataNote, onClose: (() -> Void)? = nil,
         iconModel: AppIconModel? = nil) {
        self.session = session; self._units = units; self.onSignIn = onSignIn; self.history = history
        self.friends = friends; self.profile = profile
        self.onDeleteAccount = onDeleteAccount; self.notifications = notifications; self.calendar = calendar
        self.scrolls = scrolls; self.dataNote = dataNote; self.onClose = onClose; self.iconModel = iconModel
    }

    /// The App Icon picker's model: the one passed in, else the phone's own; nil (the Mac) hides the picker.
    private var appIcon: AppIconModel? {
        #if os(iOS)
        iconModel ?? systemIcon
        #else
        iconModel
        #endif
    }

    static let privacyURL = URL(string: "https://somalabs.me/legal/soma-flight-privacy")!
    static let supportURL = URL(string: "https://somalabs.me/support")!

    public var body: some View {
        #if os(iOS)
        // On the phone Notifications, Calendar and Acknowledgements slide up over the list as cards inside
        // the Settings sheet, as the home's screens do, rather than stacking a second sheet over it. Their
        // X sits where the sheet's own does and drops the card back down.
        // The list and the Profil and Travel Documents pages draw their own modal header (R5), close on the
        // left; the other pages keep the round X at the top right until their own lot moves them.
        CardStack(path: openPages, onPop: closePage) {
            list
        } card: { page in
            PushedPage(onClose: closePage, drawsClose: !Self.pagesWithHeader.contains(page)) { pageView(page) }
        }
        #if DEBUG
        // Screenshot runs: `-settingsPage documents` opens Travel Documents over the list, `profile` the Profil.
        .onAppear {
            switch UserDefaults.standard.string(forKey: "settingsPage") {
            case "documents" where documents != nil: showingDocuments = true
            case "profile" where session.session != nil: showingProfile = true
            case "suggest": suggesting = true
            default: break
            }
        }
        #endif
        #else
        list
        #endif
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let onClose {
                // The modal header (R5): the title centred, the glass X on the left, no Done (nothing to save).
                SheetHeader(.modal(title: "Settings", leading: .close(onClose)))
                    .scaledPadding(.top, 8)
                    .scaledPadding(.bottom, 8)
            } else {
                ScreenTitle("Settings")
                    .scaledPadding(.horizontal, Theme.gutter)
                    .scaledPadding(.top, 22)
                    .scaledPadding(.bottom, 16)
            }
            ScreenScroll(scrolls: scrolls) { content }
        }
        .background(Theme.background)
        // Soma Flight Pro opens over Settings, which is itself a sheet on the phone.
        .paywallHost()
    }

    #if os(iOS)
    /// A page of Settings opened over the list.
    enum Page: Hashable { case profile, units, appIcon, notifications, calendar, documents, acknowledgements }

    /// The pages that draw their own modal header, so their card adds no X of its own.
    static let pagesWithHeader: Set<Page> = [.profile, .documents]

    /// The pages on show, as a card stack's path: one, or Travel Documents over the Profil.
    var openPages: [Page] {
        if showingProfile { showingDocuments ? [.profile, .documents] : [.profile] }
        else if showingUnits { [.units] }
        else if showingAppIcon { [.appIcon] }
        else if showingNotifications { [.notifications] }
        else if showingCalendar { [.calendar] }
        else if showingDocuments { [.documents] }
        else if showingAcknowledgements { [.acknowledgements] }
        else { [] }
    }

    /// Drops the top page: Travel Documents opened from the Profil goes back to the Profil.
    private func closePage() {
        if showingProfile, showingDocuments { showingDocuments = false; return }
        showingProfile = false
        showingUnits = false; showingAppIcon = false; showingNotifications = false; showingCalendar = false; showingDocuments = false
        showingAcknowledgements = false
    }

    @ViewBuilder private func pageView(_ page: Page) -> some View {
        switch page {
        case .profile: profilePage(onDocuments: documents == nil ? nil : { showingDocuments = true }, onClose: closePage)
        case .units: UnitsSettingsView(units: $units)
        case .appIcon: if let appIcon { AppIconSettingsView(model: appIcon, scrolls: scrolls) }
        case .notifications: if let notifications { NotificationSettingsView(store: notifications) }
        case .calendar: if let calendar { CalendarSettingsView(sync: calendar) }
        case .documents: if let documents { TravelDocumentsView(store: documents, onClose: closePage) }
        case .acknowledgements: AcknowledgementsView()
        }
    }
    #endif

    /// The Profil of the account signed in; nothing once it signs out.
    /// - Parameter onClose: the X of the Profil's modal header.
    @ViewBuilder private func profilePage(onDocuments: (() -> Void)?, onDone: (() -> Void)? = nil,
                                          onClose: (() -> Void)? = nil) -> some View {
        if let user = session.session {
            AccountProfileView(session: user, profile: profile, flights: flights, onClose: onClose, onDocuments: onDocuments,
                               onSignOut: { confirm(.signOut, closing: onDone) },
                               onDeleteAccount: onDeleteAccount == nil ? nil : { confirm(.deleteAccount, closing: onDone) },
                               deleting: deleting)
        }
    }

    /// Asks before signing out or deleting. On the Mac the Profil sheet closes first, so the dialog shows on
    /// Settings; on the phone the Profil stays under it.
    private func confirm(_ action: Confirmation, closing: (() -> Void)?) {
        closing?()
        confirming = action
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let error = session.error {
                ErrorBanner(error: error)
                    .scaledPadding(.horizontal, 16)
                    .scaledPadding(.bottom, 12)
            }
            // The Soma apps' Settings (Karla Health first): the account centred, round shortcuts to what is
            // the traveller's own, then short cards with no titles and a way to show the rest.
            SettingsHero(session: session.session, profile: profile, onSignIn: onSignIn, onProfile: { showingProfile = true })
            SettingsShortcuts(items: shortcuts, history: history)
                .scaledPadding(.top, 20)

            ProSettingsSection()
            if profile?.owner == nil, let friends {
                SettingsSection("Profile") { ProfileRows(store: friends) }
            }
            preferencesCard
            // Keyed by the history: a new account's store starts the section over, with that account's goals.
            if let travelTools { TravelToolsSection(source: travelTools).id(ObjectIdentifier(travelTools.store)) }
            SettingsSection {
                SettingsRow(icon: "lightbulb.fill", title: SuggestFeatureSheet.title, tone: .neutral, tint: SettingsStyle.orange,
                            action: { suggesting = true }) { RowChevron() }
                    .accessibilityHint("Opens a form to send us your idea")
                SettingsRow(icon: "hand.raised.fill", title: "Privacy Policy", tone: .neutral, tint: SettingsStyle.blue,
                            action: { openURL(Self.privacyURL) }) { RowLink() }
                SettingsRow(icon: "doc.text.fill", title: "Acknowledgements", tone: .neutral, last: true,
                            action: { showingAcknowledgements = true }) { RowChevron() }
            }
            if session.session != nil {
                SettingsSection {
                    SettingsRow(icon: "rectangle.portrait.and.arrow.right", title: "Sign Out", tone: .neutral,
                                last: onDeleteAccount == nil, action: { confirming = .signOut }) { EmptyView() }
                    if onDeleteAccount != nil {
                        SettingsRow(icon: "trash.fill", title: "Delete Account", tone: .destructive, last: true,
                                    action: deleting ? nil : { confirming = .deleteAccount }) {
                            if deleting {
                                ProgressView().controlSize(.small)
                                    .accessibilityLabel("Deleting account")
                                    .accessibilityAddTraits(.updatesFrequently)
                            }
                        }
                    }
                }
            }
            VStack(spacing: 2) {
                Text("Soma Flight is open source (AGPL-3.0)")
                Text("Version \(Self.version)")
            }
            .scaledFont(13)
            .foregroundStyle(Theme.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .scaledPadding(.top, 16)
            if dataNote {
                MinimalDataNote()
                    .scaledPadding(.horizontal, 16)
                    .scaledPadding(.top, 28)
            }
        }
        .scaledPadding(.bottom, 32)
        .confirmationDialog(confirming == .deleteAccount ? Self.deleteTitle : "Sign out?",
                            isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
                            titleVisibility: .visible, presenting: confirming) { action in
            switch action {
            case .signOut:
                Button("Sign Out", role: .destructive) { Task { await session.signOut() } }
            case .deleteAccount:
                Button("Delete Account", role: .destructive) { deleteAccount() }
                if Self.renews(pro?.access) {
                    Button { openURL(Self.subscriptionsURL) } label: { Text(ui: Self.manageSubscriptionTitle) }
                }
                if history != nil {
                    Button { exportingFirst = true } label: { Text(ui: Self.exportFirstTitle) }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { action in
            switch action {
            case .signOut: Text("Flights you follow stay on your account. The saved copy on this device is cleared.")
            case .deleteAccount: Text(verbatim: Self.deleteMessage(pro?.access))
            }
        }
        #if !os(iOS)
        // The phone opens them as cards over the list instead (`body`).
        .sheet(isPresented: $showingProfile) {
            NavigationStack {
                // The Profil's own modal header closes it (R5), in place of a toolbar Done.
                profilePage(onDocuments: documents == nil ? nil : { profileDocuments = true },
                            onDone: { showingProfile = false }, onClose: { showingProfile = false })
                    .navigationDestination(isPresented: $profileDocuments) {
                        if let documents { TravelDocumentsView(store: documents) }
                    }
            }
            .frame(minWidth: 420, minHeight: 600)
        }
        .sheet(isPresented: $showingUnits) {
            NavigationStack {
                UnitsSettingsView(units: $units)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showingUnits = false } } }
            }
            .frame(minWidth: 420, minHeight: 420)
        }
        .sheet(isPresented: $showingAppIcon) {
            if let appIcon {
                NavigationStack {
                    AppIconSettingsView(model: appIcon, scrolls: scrolls)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showingAppIcon = false } } }
                }
                .frame(minWidth: 420, minHeight: 520)
            }
        }
        .sheet(isPresented: $showingAcknowledgements) {
            AcknowledgementsView(onDone: { showingAcknowledgements = false })
                .frame(minWidth: 420, minHeight: 520)
        }
        .sheet(isPresented: $showingNotifications) {
            if let notifications {
                NotificationSettingsView(store: notifications, onDone: { showingNotifications = false })
                    .frame(minWidth: 420, minHeight: 560)
            }
        }
        .sheet(isPresented: $showingCalendar) {
            if let calendar {
                CalendarSettingsView(sync: calendar, onDone: { showingCalendar = false })
                    .frame(minWidth: 420, minHeight: 560)
            }
        }
        .sheet(isPresented: $showingDocuments) {
            if let documents {
                TravelDocumentsView(store: documents, onDone: { showingDocuments = false })
                    .frame(minWidth: 420, minHeight: 560)
            }
        }
        #endif
        // Try Again runs the deletion again (I6); the account is still signed in until it works.
        .failureAlert(Binding(get: { deleteFailure.map(Self.deleteFailureText) },
                              set: { if $0 == nil { deleteFailure = nil } }),
                      title: "Couldn't Delete Your Account", retry: deleteAccount)
        .sheet(isPresented: $exportingFirst) {
            if let history {
                ExportBeforeDeleteSheet(history: history, onDone: { exportingFirst = false })
            }
        }
        .sheet(isPresented: $suggesting) { SuggestFeatureSheet() }
    }

    /// The failed deletion's message: why, then that the account is still there.
    static func deleteFailureText(_ error: APIError) -> String {
        UIText.localized(error.message(hasContent: false)) + " " + UIText.localized("You're still signed in.")
    }

    /// Runs the deletion; on success the session ends and the shells show Sign In, on failure the account
    /// stays signed in and the error shows in an alert (and in the banner on top). An Apple account first
    /// signs in with Apple again, so the server can revoke its Apple tokens; cancelling that stops here.
    private func deleteAccount() {
        guard let onDeleteAccount, !deleting else { return }
        deleting = true
        Task {
            var appleCode: String?
            if session.session?.usesApple == true {
                switch await AppleReauthorization.request() {
                case .code(let code): appleCode = code
                case .cancelled:
                    deleting = false
                    return
                case .failed:
                    deleting = false
                    deleteFailure = .rejected("Sign in with Apple didn't finish. Try again.")
                    return
                }
            }
            let deleted = await onDeleteAccount(appleCode)
            deleting = false
            if !deleted { deleteFailure = session.error ?? .providerUnavailable }
        }
    }

    /// How the app behaves: the first four rows, the rest behind "Show all", in place.
    private var preferencesCard: some View {
        var rows: [PreferenceRow] = []
        if appIcon != nil { rows.append(.appIcon) }
        rows += [.distance, .clock, .notifications]
        if calendar != nil { rows.append(.calendar) }
        rows.append(.precheck)
        // One row behind "Show all" would take as much room as the row itself: then all of them show.
        let folds = !showsAllPreferences && rows.count > Self.preferencesShown + 1
        let shown = folds ? Array(rows.prefix(Self.preferencesShown)) : rows
        let hidden = rows.count - shown.count
        return SettingsSection {
            ForEach(shown, id: \.self) { row in
                preferenceRow(row, last: hidden == 0 && row == shown.last)
            }
            if hidden > 0 {
                Button {
                    withAnimation(reduceMotion ? nil : .smooth) { showsAllPreferences = true }
                } label: {
                    Text(UIText.localized("Show all") + " \(rows.count)")
                        .scaledFont(17)
                        .foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .scaledPadding(.horizontal, 16)
                        .frame(minHeight: Theme.metric(48, scale))
                        .contentShape(Rectangle())
                }
                .buttonStyle(SettingsRowStyle())
            }
        }
    }

    @Environment(\.metricsScale) private var scale
    /// Rows the first card shows before "Show all".
    static let preferencesShown = 4

    enum PreferenceRow: Hashable { case appIcon, distance, clock, notifications, calendar, precheck }

    @ViewBuilder private func preferenceRow(_ row: PreferenceRow, last: Bool) -> some View {
        switch row {
        case .appIcon:
            if let appIcon { AppIconRow(model: appIcon, last: last) { showingAppIcon = true } }
        case .distance:
            SettingsMenuRow(icon: "ruler.fill", title: "Distance", tint: SettingsStyle.teal, last: last,
                            value: units.distance == .km ? "Kilometers" : "Miles") {
                Picker("Distance", selection: $units.distance) {
                    Text("Kilometers").tag(DistanceUnit.km)
                    Text("Miles").tag(DistanceUnit.mi)
                }
            }
        case .clock:
            SettingsMenuRow(icon: "clock.fill", title: "Time", tint: SettingsStyle.blue, last: last,
                            value: units.clock == .h24 ? "24-Hour" : "12-Hour") {
                Picker("Time", selection: $units.clock) {
                    Text("24-Hour").tag(TimeStyle.h24)
                    Text("12-Hour").tag(TimeStyle.h12)
                }
            }
        case .notifications:
            SettingsRow(icon: "bell.badge.fill", title: "Notifications", tint: SettingsStyle.red, last: last,
                        action: notifications == nil ? openNotificationSettings : { showingNotifications = true }) {
                RowChevron()
            }
        case .calendar:
            SettingsRow(icon: "calendar", title: "Calendar", tint: SettingsStyle.orange, last: last,
                        action: { showingCalendar = true }) { RowChevron() }
        case .precheck:
            SettingsRow(icon: "checkmark.shield.fill", title: "TSA PreCheck", tint: SettingsStyle.green, last: last) {
                Toggle("TSA PreCheck", isOn: $precheck).labelsHidden().tint(Theme.accent)
            }
            .accessibilityElement(children: .combine)
        }
    }

    /// The round shortcuts under the account: the traveller's own things, none repeated as a row.
    private var shortcuts: [SettingsShortcuts.Item] {
        var items: [SettingsShortcuts.Item] = []
        if documents != nil {
            items.append(.init(title: "Documents", symbol: "person.text.rectangle.fill") { showingDocuments = true })
        }
        if history != nil { items.append(.export) }
        items.append(.init(title: "Help", symbol: "questionmark.circle.fill") { openURL(Self.supportURL) })
        return items
    }

    /// "Kilometers · 24-Hour".
    private var unitsSummary: String {
        let d = units.distance == .km ? "Kilometers" : "Miles"
        let c = units.clock == .h24 ? "24-Hour" : "12-Hour"
        return UIText.localized(d) + " \u{00B7} " + UIText.localized(c)
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = info?["CFBundleVersion"] as? String
        return b.map { "\(v) (\($0))" } ?? v
    }

    private func openNotificationSettings() {
        #if os(iOS)
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
        #else
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") { openURL(url) }
        #endif
    }
}

// MARK: - Rows

/// Soma Flight Pro in Settings: what the user has (or what Pro gives) and the paywall, which also restores
/// purchases and manages the subscription. Hidden without a `ProStore` (previews, snapshots).
struct ProSettingsSection: View {
    @Environment(ProStore.self) private var pro: ProStore?
    @Environment(\.showPaywall) private var showPaywall

    var body: some View {
        if let pro, let showPaywall {
            SettingsSection(PaywallView.title, footer: Self.footer(pro)) {
                SettingsRow(icon: pro.isPro ? "checkmark.seal.fill" : "sparkles",
                            title: pro.isPro ? "Soma Flight Pro" : "Upgrade to Pro",
                            subtitle: PaywallCopy.status(pro.access, serverPlan: pro.serverPlan),
                            tint: pro.isPro ? SettingsStyle.green : SettingsStyle.blue, last: true,
                            action: { showPaywall() }) { RowChevron() }
                    .accessibilityIdentifier("settings.pro")
            }
        }
    }

    /// A purchase tied to another account, or Pro on this device that the account has not got yet (S4).
    static func footer(_ pro: ProStore) -> String? {
        if let issue = pro.syncIssue { return issue.message(hasContent: false) }
        if pro.syncFailed && pro.proNotOnAccount { return notSyncedFooter }
        return nil
    }

    static let notSyncedFooter = "Pro is on this device but hasn't reached your account yet, so the 3-flight limit still applies. It syncs again when the app opens with a connection."
}

/// Who is signed in, as the head of Settings, the way OnePass opens its own: a card with the photo, the name
/// and the account's email, and a chevron when the row opens something (the Profil, where the name and photo
/// are edited, or Sign In when signed out).
struct SettingsHero: View {
    var session: UserSession?
    var profile: ProfileStore?
    var onSignIn: (() -> Void)?
    /// Opens the Profil (`AccountProfileView`); nil leaves a signed-in row with nothing to open.
    var onProfile: (() -> Void)?
    @Environment(\.metricsScale) private var scale

    var body: some View {
        let editable = session != nil && profile?.owner != nil
        let name = editable ? (profile?.displayName ?? "") : ""
        Group {
            if session == nil {
                // Signed out (R6 board): the empty avatar and the line, then the one strong button.
                VStack(spacing: 0) {
                    card(name: name, opens: false)
                    if let onSignIn {
                        Button(action: onSignIn) {
                            Text("Sign in")
                                .scaledFont(17, weight: .semibold)
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: Theme.metric(50, scale))
                                .background(Capsule().fill(Theme.accent))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(UIText.localized("Sign in"))
                        .scaledPadding(.horizontal, 16)
                        .scaledPadding(.top, 16)
                    }
                }
            } else if let onProfile {
                Button(action: onProfile) { card(name: name, opens: true) }
                    .buttonStyle(.plain)
                    .accessibilityHint(UIText.localized("Shows your account and security"))
            } else {
                card(name: name, opens: false)
            }
        }
        .scaledPadding(.horizontal, Theme.gutter)
        .scaledPadding(.top, 8)
        .accessibilityIdentifier("account.current")
    }

    /// The account centred, as the Soma apps show it: the photo or initials, the name, one line under it.
    /// A signed-in header opens the Profil; its chevron sits after the line.
    private func card(name: String, opens: Bool) -> some View {
        VStack(spacing: 0) {
            UserAvatar(photo: session != nil && profile?.owner != nil ? profile?.photo : nil,
                       name: name.isEmpty ? nil : name, id: profile?.owner ?? session?.userId,
                       size: Theme.metric(76, scale))
            Text(ui: title(name))
                .scaledFont(22, weight: .bold)
                .foregroundStyle(Theme.primary)
                // Wraps at large sizes instead of cutting the name (A12).
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
                .scaledPadding(.top, 12)
            HStack(spacing: 4) {
                Text(ui: detail)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if opens {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .accessibilityHidden(true)
                }
            }
            .themeFont(.label)
            .foregroundStyle(Theme.secondary)
            .scaledPadding(.top, 3)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func title(_ name: String) -> String {
        guard let session else { return "Not Signed In" }
        if !name.isEmpty { return name }
        return session.email ?? "Signed In"
    }

    private var detail: String {
        guard let session else { return "Sign in to keep your flights on every device." }
        if profile?.owner != nil, !(profile?.displayName ?? "").isEmpty { return Self.detail(session) }
        if profile?.owner != nil { return "Add your name and photo" }
        return session.email == nil ? "Signed in with Apple" : "Signed in"
    }

    /// The line under the name: the account's email, or how it signed in when Apple hid the email.
    static func detail(_ session: UserSession) -> String { session.email ?? "Signed in with Apple" }
}

/// A row's tile, as OnePass sets its Settings: a white symbol on a rounded square of the row's hue, lit from
/// above by the hue's own gradient, with a hairline of white around it.
struct SettingsTile: View {
    var symbol: String
    var color: Color
    @Environment(\.metricsScale) private var scale

    var body: some View {
        let side = Theme.metric(SettingsStyle.iconSide, scale)
        let shape = RoundedRectangle(cornerRadius: Theme.metric(SettingsStyle.iconRadius, scale), style: .continuous)
        shape
            .fill(color.gradient)
            .overlay { shape.strokeBorder(.white.opacity(0.18), lineWidth: 0.5) }
            .frame(width: side, height: side)
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: side * 0.52, weight: .semibold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.12), radius: 0.5, y: 0.5)
            }
            .accessibilityHidden(true)
    }
}

/// A group of rows on one flat card (R6): the small caps label outside the card, the card at the gutter with
/// the 14 pt corner and no stroke, and an optional grey note under it.
struct SettingsSection<Content: View>: View {
    var title: String?
    var footer: String?
    @ViewBuilder var content: Content
    @Environment(\.metricsScale) private var scale

    init(_ title: String? = nil, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title; self.footer = footer; self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.metric(SettingsStyle.radius, scale), style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                SectionLabel(title)
                    .scaledPadding(.bottom, 6)
            }
            VStack(spacing: 0) { content }
                .background(shape.fill(Theme.card))
                .clipShape(shape)
                .scaledPadding(.horizontal, Theme.gutter)
            if let footer {
                Text(ui: footer)
                    .themeFont(.sectionSubtitle)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .scaledPadding(.horizontal, Theme.gutter + 16)
                    .scaledPadding(.top, 8)
            }
        }
        .scaledPadding(.top, 24)
    }
}

/// Settings' shared measures and its tile palette, after OnePass's Settings: each row wears a tile of its
/// own hue, graphite for the account and the plain links, red for deleting.
enum SettingsStyle {
    /// The card's corner: the one card radius of the app (R6).
    static let radius: CGFloat = Theme.cardRadius
    static let iconSide: CGFloat = 29
    /// The tile's corner: 27 percent of its side.
    static let iconRadius: CGFloat = iconSide * 0.27
    /// Where a row's text starts, so the separators between rows start there too.
    static let textInset: CGFloat = 16 + iconSide + 14
    static let graphite = Color(light: 0x8A8C94, dark: 0x8A8C94)
    static let blue = Color(light: 0x3378F5, dark: 0x3378F5)
    static let teal = Color(light: 0x008CB3, dark: 0x008CB3)
    static let indigo = Color(light: 0x5957D6, dark: 0x5957D6)
    static let purple = Color(light: 0x7D3BED, dark: 0x7D3BED)
    static let green = Color(light: 0x21A16B, dark: 0x21A16B)
    static let orange = Color(light: 0xE09400, dark: 0xE09400)
    static let red = Color(light: 0xE5372C, dark: 0xE5372C)
    static let slate = Color(light: 0x475569, dark: 0x475569)
}

/// The two history exports, offered before deleting the account (D5): pick one, share it, then Done goes
/// back to Settings, where Delete Account waits.
struct ExportBeforeDeleteSheet: View {
    var history: any HistoryService
    var onDone: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Keep a copy of every flight in your history before the account goes. The file is built on this device.")
                        .scaledFont(15)
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .scaledPadding(.horizontal, 16)
                        .scaledPadding(.bottom, 8)
                    SettingsSection {
                        ExportRow(icon: "curlybraces", title: "Export History as JSON", tint: SettingsStyle.slate,
                                  format: .json, history: history)
                        ExportRow(icon: "tablecells.fill", title: "Export History as CSV", tint: SettingsStyle.green,
                                  format: .csv, history: history, last: true)
                    }
                }
                .scaledPadding(.vertical, 16)
            }
            .background(Theme.background)
            .navigationTitle(Text("Export Your History"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", action: onDone) } }
        }
        .presentationDetents([.medium, .large])
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 320)
        #endif
    }
}

/// A history export row: opens the share sheet with `soma-flight-history-YYYY-MM-DD.<ext>`, built on
/// the device when the sheet asks for it.
struct ExportRow: View {
    var icon: String
    var title: String
    var tint: Color?
    var format: ExportFormat
    var history: any HistoryService
    var last = false

    var body: some View {
        ShareLink(item: HistoryExport(format: format, history: history),
                  preview: SharePreview(HistoryExport.fileName(for: format, on: .now))) {
            SettingsRow(icon: icon, title: title, tint: tint, last: last) { RowChevron() }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint("Opens the share sheet")
    }
}

/// A row whose value opens a menu in place (Soma News' Settings): the title, the value in grey and the
/// up-and-down chevrons, no page to open.
struct SettingsMenuRow<Choices: View>: View {
    var icon: String
    var title: String
    var tint: Color
    var last = false
    var value: String
    @ViewBuilder var choices: Choices

    var body: some View {
        Menu { choices } label: {
            SettingsRow(icon: icon, title: title, tint: tint, last: last) {
                HStack(spacing: 4) {
                    Text(ui: value).foregroundStyle(Theme.secondary)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(UIText.localized(title))
        .accessibilityValue(UIText.localized(value))
    }
}

/// The round shortcuts under the account (Karla Health's Settings): a symbol on a disc, its name under it.
struct SettingsShortcuts: View {
    struct Item: Identifiable {
        var title: String
        var symbol: String
        /// nil: the history export, a menu of the two formats.
        var action: (() -> Void)?
        var id: String { title }

        init(title: String, symbol: String, action: (() -> Void)?) {
            self.title = title; self.symbol = symbol; self.action = action
        }

        static var export: Item { Item(title: "Export", symbol: "square.and.arrow.up", action: nil) }
    }

    var items: [Item]
    var history: (any HistoryService)?
    @Environment(\.metricsScale) private var scale

    var body: some View {
        HStack(alignment: .top, spacing: Theme.metric(28, scale)) {
            ForEach(items) { item in
                if item.action == nil, let history {
                    Menu {
                        ForEach([ExportFormat.json, .csv], id: \.self) { format in
                            ShareLink(item: HistoryExport(format: format, history: history),
                                      preview: SharePreview(HistoryExport.fileName(for: format, on: .now))) {
                                Label(format == .json ? "JSON" : "CSV (Excel, Numbers)",
                                      systemImage: format == .json ? "curlybraces" : "tablecells")
                            }
                        }
                    } label: { disc(item) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Choose JSON or CSV, then share the file")
                } else if let action = item.action {
                    Button(action: action) { disc(item) }.buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func disc(_ item: Item) -> some View {
        VStack(spacing: Theme.metric(8, scale)) {
            Image(systemName: item.symbol)
                .font(.system(size: Theme.metric(22, scale), weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(width: Theme.metric(56, scale), height: Theme.metric(56, scale))
                .background(Circle().fill(Theme.card))
            Text(ui: item.title)
                .scaledFont(13, weight: .medium)
                .foregroundStyle(Theme.primary)
        }
        .frame(minWidth: Theme.metric(64, scale))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// The Mac settings page's closing note, a green card like the reference's data note.
struct MinimalDataNote: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "checkmark.shield.fill")
                .scaledFont(20, weight: .medium)
                .foregroundStyle(Theme.onTime)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Soma Flight keeps minimal data")
                    .scaledFont(15, weight: .semibold)
                    .foregroundStyle(Theme.onTime)
                Text("Your email, your name and photo, the flights you follow and your flight history. Your location stays on this device. No contacts, no tracking. Exports are built on this device.")
                    .scaledFont(14)
                    .foregroundStyle(Theme.primary.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .scaledPadding(.all, 14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.onTime.opacity(0.14)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.onTime.opacity(0.25), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

/// One row of a Settings card: a white glyph in a tinted rounded square, the title (and an optional grey
/// line), the trailing accessory; a separator under it from the title on, except on the last row.
struct SettingsRow<Accessory: View>: View {
    /// The square's colour: blue for the app's features, graphite for account and support, red for deleting.
    enum Tone { case feature, neutral, destructive }

    /// The tile's symbol; nil draws the row without a tile, its text at the card's edge.
    var icon: String?
    var title: String
    var subtitle: String?
    var tone: Tone = .feature
    /// The tile's own hue; nil takes the tone's.
    var tint: Color?
    var last = false
    /// The title reads as the row's action ("Add Loyalty Number"), in the accent colour.
    var actionTitle = false
    var action: (() -> Void)?
    @ViewBuilder var accessory: Accessory
    @Environment(\.metricsScale) private var scale

    var body: some View {
        VStack(spacing: 0) {
            if let action {
                Button(action: action) { row.contentShape(Rectangle()) }.buttonStyle(SettingsRowStyle())
            } else {
                row
            }
            if !last {
                Rectangle().fill(Theme.separator).frame(height: 0.5)
                    .padding(.leading, Theme.metric(icon == nil ? 16 : SettingsStyle.textInset, scale))
            }
        }
    }

    /// Red for deleting, the accent for an action row (`actionTitle`), else the primary ink.
    private var titleColor: Color {
        if tone == .destructive { return Theme.veryLate }
        return actionTitle ? Theme.accent : Theme.primary
    }

    private var fill: Color {
        if let tint { return tint }
        return switch tone {
        case .feature: Theme.accent
        case .neutral: SettingsStyle.graphite
        case .destructive: Theme.veryLate
        }
    }

    private var row: some View {
        HStack(spacing: 14) {
            if let icon { SettingsTile(symbol: icon, color: fill) }
            VStack(alignment: .leading, spacing: 2) {
                Text(ui: title).themeFont(.body).foregroundStyle(titleColor)
                if let subtitle {
                    Text(ui: subtitle).scaledFont(13).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            accessory
        }
        .scaledPadding(.horizontal, 16)
        // The text's own breathing room sits inside the 50 or 60 pt row (the board's row heights).
        .padding(.vertical, subtitle == nil ? 0 : 6)
        .frame(minHeight: Theme.metric(subtitle == nil ? 50 : 60, scale))
    }
}

/// A row pressed: the card darkens under the finger, as the system's lists do.
struct SettingsRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Theme.primary.opacity(0.08) : .clear)
    }
}

/// The arrow at the end of a row that leaves the app for a web page.
struct RowLink: View {
    var body: some View {
        Image(systemName: "arrow.up.right")
            .scaledFont(13, weight: .semibold)
            .foregroundStyle(Theme.secondary.opacity(0.7))
            .accessibilityHidden(true)
    }
}

#if DEBUG
// MARK: - Previews

struct SettingsPreview: View {
    var signedIn = true
    var failDelete = false
    var full = false
    @State private var units = Units()
    @State private var session: SessionStore?

    var body: some View {
        Group {
            if let session {
                if full {
                    SettingsView(session: session, units: $units, onSignIn: {}, history: FakeHistoryService(),
                                 onDeleteAccount: { _ in true })
                } else {
                    SettingsView(session: session, units: $units, onSignIn: {})
                }
            } else {
                ProgressView()
            }
        }
        .task { session = Self.makeSession(signedIn: signedIn, failDelete: failDelete) }
    }

    @MainActor static func makeSession(signedIn: Bool, failDelete: Bool) -> SessionStore {
        let s = SessionStore(auth: FakeAuthService())
        let user = signedIn ? UserSession(userId: UUID(uuidString: "5a1e0000-0000-4000-8000-000000000001")!,
                                          email: "quentin@somalabs.me") : nil
        s.seed(session: user, error: failDelete ? .providerUnavailable : nil)
        return s
    }
}

#Preview("Signed in, dark") { SettingsPreview().preferredColorScheme(.dark) }
#Preview("Signed in, light, all rows") { SettingsPreview(full: true).preferredColorScheme(.light) }
#Preview("Signed out") { SettingsPreview(signedIn: false).preferredColorScheme(.dark) }
#Preview("Delete failed") { SettingsPreview(failDelete: true, full: true).preferredColorScheme(.dark) }
#endif

#if os(iOS)
/// A page of Settings as a card over the list (`CardStack`): the sheet's background and the round X at
/// the top right, where the sheet's own sits, which drops the card back to the list.
struct PushedPage<Content: View>: View {
    var onClose: () -> Void
    /// False when the page draws its own modal header with the X (R5).
    var drawsClose = true
    @ViewBuilder var content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .overlay(alignment: .topTrailing) { if drawsClose { CloseButton(action: onClose) } }
            .background(Theme.background)
    }
}
#endif
