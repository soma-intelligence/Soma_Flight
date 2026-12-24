import FlightKit
import SwiftUI

@main
struct SomaFlightApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var home: HomeModel?
    @State private var failure: String?
    /// Travel documents live in the Keychain, with a sealed copy on the account once the home is built.
    @State private var documents = TravelDocumentsStore.forLaunch()
    /// A sign-in link opened before the home was built, handed over once it is.
    @State private var pendingURL: URL?
    /// The device's own reminders; the passport one re-plans when the expiry in the travel documents changes.
    @State private var reminders: ReminderScheduler?
    /// The loading screen of a cold launch (`FlightSplash`), once per process.
    @State private var splashing = FlightSplash.enabled
    /// The launch placeholder is up: the home, the session or the profile is still loading.
    @State private var waiting = true
    /// Soma Flight Pro (StoreKit 2), made with the home; the paywall and Settings read it from the environment.
    @State private var pro: ProStore?
    @Environment(\.scenePhase) private var scenePhase

    /// Live Activities run on the backend. Screenshot runs (`-useFakes`, Debug only) leave the lock screen
    /// alone, unless the Debug-only `-startLiveActivity YES` asks for one (the fake flight in the air).
    private static var wantsLiveActivity: Bool {
        guard AppEnvironment.usesFakes() else { return true }
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "startLiveActivity")
        #else
        return false
        #endif
    }

    init() {
        BundledTables.prepareLaunch()
        // The one-time hints (TipKit); hidden on screenshot runs.
        FlightTips.configure()
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let home {
                    SignInGate(home: home) { RootTabView(home: home) }
                        .environment(\.brandAssets, home.env.brand)
                        .environment(\.leaveTimes, home.leaveTimes)
                        .environment(\.travelDocuments, documents)
                        .environment(pro)
                } else {
                    LaunchPlaceholder(failure: failure)
                }
            }
            .onPreferenceChange(LaunchWaiting.self) { [$waiting] in $waiting.wrappedValue = $0 }
            .overlay {
                if splashing {
                    FlightSplash(waiting: waiting && (home?.isLaunching ?? true)) {
                        splashing = false
                    }
                }
            }
            #if DEBUG
            // `-gallery YES`: every shared component in its states, over the app (D10).
            .overlay {
                if ComponentGallery.isRequested { ComponentGallery() }
            }
            #endif
            .onOpenURL { url in
                // A widget's `somaflight://flight/<id>` opens that flight the way a tapped notification does:
                // it waits in the inbox until the home is built and someone is signed in.
                if FlightLink.isAvinor(url) {
                    // The Avinor credit in a widget: a widget can only open its app, so the site opens from here.
                    UIApplication.shared.open(AvinorNotice.url)
                } else if let id = FlightLink.flightID(from: url) {
                    appDelegate.inbox.receiveTap(PushPayload(flightId: id))
                } else if let query = FlightLink.searchQuery(from: url) {
                    // Siri or Shortcuts: "Find UA 1527 in Soma Flight" opens Search with it.
                    if let home { home.searchRequest = query } else { pendingURL = url }
                } else if FlightLink.isPassport(url) {
                    // "Open my passport in Soma Flight".
                    if let home { home.passportRequested = true } else { pendingURL = url }
                } else if FlightLink.isReviewSignIn(url) {
                    if let home { home.reviewSignIn = true } else { pendingURL = url }
                } else if FriendLink.token(from: url) != nil, let home {
                    // A friend's invitation (`somaflight://i/<token>`, or the somalabs.me link).
                    Task { await home.handleInvite(url: url) }
                } else if PassFile.isPassFile(url), let home {
                    // "Open in Soma Flight" on a boarding pass from Mail, Files or an airline app.
                    Task { await home.importPass(from: url) }
                } else if HomeModel.isEmailFile(url), let home {
                    // A confirmation email or itinerary opened with the app: read on the phone.
                    home.openImport(emailFile: url)
                } else if let home {
                    Task { await home.session.handle(url: url) }
                } else {
                    pendingURL = url
                }
            }
            .onChange(of: documents.profile.passportExpires) { reminders?.resync() }
            // Pro follows the account: a sign-in sends this device's purchases to the server for it.
            .onChange(of: home?.session.session?.userId) { Task { await pro?.accountChanged() } }
            // Renewals, refunds and expiries seen while the app was away.
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await pro?.refresh() } }
            }
            .task {
                guard home == nil else { return }
                do {
                    // Built off the main thread: the SwiftData cache opens its store on creation.
                    // `-useFakes` on the command line runs on the seeded fakes with an in-memory cache.
                    let built = HomeModel(env: try await AppEnvironment.forLaunch())
                    built.attachPush(inbox: appDelegate.inbox) { UIApplication.shared.registerForRemoteNotifications() }
                    // The home screen and lock screen widgets read My Flights from the App Group.
                    built.attachWidgets(WidgetSnapshotWriter(lookup: built.env.lookup))
                    let scheduler = ReminderScheduler(lookup: built.env.lookup)
                    // An international flight gets a reminder when the passport expires too soon for it.
                    let docs = documents
                    scheduler.passportExpires = { docs.profile.passportExpires }
                    built.attachReminders(scheduler)
                    reminders = scheduler
                    // A long import finishes in the background and says so.
                    built.attachImportNotifier(SystemImportNotifier())
                    // Travel documents sync with the account, sealed on the device.
                    Task { await documents.attach(cloud: built.env.travelVault) }
                    // The Apple Watch gets the same list, with seats, belts and boarding passes.
                    built.attachWatch(WatchSnapshotSender(transport: PhoneWatchSession(), lookup: built.env.lookup))
                    // The flight sheet's "Leave by" time (the leave reminder uses it) and Settings > Calendar.
                    built.attachLeaveTimes(LeaveTimeEstimator.forLaunch(env: built.env))
                    built.attachCalendar(CalendarSync.forLaunch(env: built.env))
                    if Self.wantsLiveActivity {
                        built.attachLiveActivities(FlightActivityController(
                            host: SystemFlightActivityHost(), push: built.env.push, lookup: built.env.lookup))
                    }
                    // Soma Flight Pro: the transaction listener and the entitlements, from the first second.
                    let store = built.env.makeProStore()
                    store?.currentUser = { [weak built] in built?.session.session?.userId }
                    store?.start()
                    pro = store
                    home = built
                    BundledTables.warm()
                    if let url = pendingURL {
                        pendingURL = nil
                        if let query = FlightLink.searchQuery(from: url) {
                            built.searchRequest = query
                        } else if FlightLink.isPassport(url) {
                            built.passportRequested = true
                        } else if FlightLink.isReviewSignIn(url) {
                            built.reviewSignIn = true
                        } else if FriendLink.token(from: url) != nil {
                            await built.handleInvite(url: url)
                        } else if PassFile.isPassFile(url) {
                            await built.importPass(from: url)
                        } else if HomeModel.isEmailFile(url) {
                            built.openImport(emailFile: url)
                        } else {
                            await built.session.handle(url: url)
                        }
                    }
                } catch {
                    failure = LaunchPlaceholder.failure(for: error)
                }
            }
        }
        // A hardware keyboard (iPad, or an iPhone with one): both open Search, where a flight is found and
        // followed. Shown in the iPad menu bar and the Command key overlay.
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Add Flight") { home?.searchRequest = "" }
                    .keyboardShortcut("n", modifiers: .command)
                    .disabled(home == nil || home?.needsSignIn == true)
            }
            CommandGroup(after: .textEditing) {
                Button("Search") { home?.searchRequest = "" }
                    .keyboardShortcut("f", modifiers: .command)
                    .disabled(home == nil || home?.needsSignIn == true)
            }
        }
    }
}
