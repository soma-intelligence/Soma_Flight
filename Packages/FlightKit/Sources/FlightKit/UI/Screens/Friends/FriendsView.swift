import SwiftUI

/// The Friends tab: the root header (R5), the large title with the shell's profile button on its right, the
/// user's friend code as one flat card (Copy, QR, Share, and the tab's other actions, Add a Friend first, in
/// its menu), requests
/// waiting for an answer as a compact banner, then friends in three groups (in the air, a flight coming up,
/// nothing coming up), each row with their next flight in its status colour. With no friend yet, a short
/// invitation opens the share sheet. A friend's row opens their page; a long press holds the sharing switches and Remove. Their
/// flights draw on the globe in the friends colour while this tab is open (the shell's `HomeModel.globe`).
///
/// The shell owns loading (`HomeModel.load()`); the view reloads on pull to refresh and the banner's retry.
public struct FriendsView: View {
    var store: FriendsStore
    var onOpenFriend: (UUID) -> Void
    var lookup: (String) -> Airport?
    var fixedNow: Date?
    var scrolls: Bool
    @State private var adding = false
    @State private var showingQR = false
    @State private var removing: Friend?
    @Environment(\.sheetDetent) private var detent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.metricsScale) private var scale
    @Environment(\.requestSignIn) private var requestSignIn

    /// - Parameters:
    ///   - onOpenFriend: opens a friend's page.
    ///   - now: a fixed clock for previews; nil follows the real time.
    public init(store: FriendsStore, onOpenFriend: @escaping (UUID) -> Void,
                lookup: @escaping (String) -> Airport? = { _ in nil }, now: Date? = nil) {
        self.init(store: store, onOpenFriend: onOpenFriend, lookup: lookup, now: now, scrolls: true)
    }

    init(store: FriendsStore, onOpenFriend: @escaping (UUID) -> Void, lookup: @escaping (String) -> Airport?,
         now: Date?, scrolls: Bool) {
        self.store = store; self.onOpenFriend = onOpenFriend; self.lookup = lookup
        self.fixedNow = now; self.scrolls = scrolls
    }

    public var body: some View {
        ClockView(fixed: fixedNow) { now in
            VStack(alignment: .leading, spacing: 0) {
                // The root header (R5), as on Passport, with Add a Friend as a glass "+" beside the shell's
                // avatar (owner call 2026-11-18): the screen's main action stays one tap away. The code card's
                // menu keeps it too. The button sits in an overlay so the combined heading does not swallow it.
                SheetHeader.root("Friends") {
                    HStack(spacing: 8) {
                        Color.clear.frame(width: Theme.metric(44, scale), height: Theme.metric(44, scale))
                        ShellAvatarSlot()
                    }
                }
                    .rootHeaderAccessibility()
                    .overlay(alignment: .trailing) {
                        RoundButton(systemImage: "plus", label: UIText.localized("Add a Friend")) { adding = true }
                            .scaledPadding(.trailing, Theme.gutter + 44 + 8)
                    }
                    .scaledPadding(.top, SheetHeader.rootTop)
                    .scaledPadding(.bottom, SheetHeader.rootBottom)
                ScreenScroll(scrolls: scrolls, refresh: { await store.load() }) { content(now: now) }
            }
        }
        .background(Theme.background)
        .sheet(isPresented: $adding) {
            AddFriendSheet(store: store) { adding = false }
                #if os(macOS)
                .frame(width: 420, height: 600)
                #endif
        }
        .sheet(isPresented: $showingQR) {
            FriendQRSheet(store: store) { showingQR = false }
                #if os(macOS)
                .frame(width: 400, height: 560)
                #endif
        }
        .confirmationDialog("Remove \(removing?.name ?? "this friend")?",
                            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { friend in
            Button("Remove Friend", role: .destructive) { Task { await store.remove(friend.id) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("You stop seeing each other's flights. To be friends again, one of you sends a new invitation.")
        }
    }

    // MARK: Content

    /// The code card shows once the user's code is known, except in a collapsed home sheet and with no friend
    /// yet, where the empty state holds it as its invite card.
    private var showsCode: Bool { store.me != nil && detent != .collapsed && !showsEmptyInvite }

    /// No friend yet, loaded without an error: the empty state (R8) shows.
    private var showsEmptyInvite: Bool { store.friends.isEmpty && store.hasLoaded && store.error == nil }

    /// The code row's arrival and exit: a soft spring, a plain cross-fade with Reduce Motion.
    private var revealAnimation: Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.4, bounce: 0.15)
    }

    @ViewBuilder private func content(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // The code first, where it is quickest to share; everything else follows under it. A collapsed
            // sheet leaves it out so its few points show the friends (or the two jets) instead; raised, it
            // slides down from under the title and pushes the rest down (owner's call, 2026-10-31).
            if showsCode {
                FriendCodeRow(store: store, onShowQR: { showingQR = true }, onAdd: { adding = true })
                    .scaledPadding(.bottom, 14)
                    .transition(reduceMotion ? .opacity : .codeReveal)
            }
            // Offline with a saved list is calm, as on My Flights: a pill with the list's age (E2, E12).
            if store.isOffline, !store.friends.isEmpty {
                OfflineBanner.Pill(retry: { Task { await store.load() } }, fetchedAt: store.fetchedAt, now: fixedNow)
                    .scaledPadding(.bottom, 14)
            } else if let error = store.error {
                ErrorBanner(error: error, hasContent: !store.friends.isEmpty, retry: { Task { await store.load() } },
                            signIn: requestSignIn)
                    .scaledPadding(.bottom, 12)
                if !store.friends.isEmpty, let fetchedAt = store.fetchedAt {
                    StaleBadge(fetchedAt: fetchedAt, ttl: MyFlightsView.ttl, now: fixedNow)
                        .scaledPadding(.bottom, 12)
                }
            }
            // A failed action (accept, remove, a switch) with its own Retry, apart from the load (E6).
            FriendActionErrorBanner(store: store)
                .scaledPadding(.bottom, 12)
            if store.me?.sharingPaused == true {
                HStack(spacing: 8) {
                    Label("Sharing is paused for every friend", systemImage: "pause.circle.fill")
                        .scaledFont(14, weight: .medium)
                        .foregroundStyle(Theme.late)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                    Button("Resume") { Task { await store.setPaused(false) } }
                        .scaledFont(14, weight: .semibold)
                        .foregroundStyle(Theme.primary)
                        .buttonStyle(.plain)
                }
                .scaledPadding(.horizontal, 4)
                .scaledPadding(.bottom, 12)
            }
            FriendRequestsBanner(store: store)
            if store.friends.isEmpty {
                if !store.hasLoaded && !store.isShowingCache {
                    LoadingBoard(label: "Loading your friends")
                } else if store.error == nil {
                    FriendsEmptyState(store: store, compact: detent == .collapsed, onShowQR: { showingQR = true },
                                      onAdd: { adding = true })
                }
            } else {
                ForEach(store.sections(), id: \.section) { group in
                    CapsHeader(group.section.title)
                        .scaledPadding(.top, 6)
                        .scaledPadding(.bottom, 4)
                    ForEach(group.friends) { friend in
                        Button { onOpenFriend(friend.id) } label: {
                            FriendRow(friend: friend, next: store.upcomingFlight(of: friend.id), lookup: lookup, now: now)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { menu(friend) }
                    }
                    Spacer().frame(height: 0).scaledPadding(.bottom, 18)
                }
                if store.friends.contains(where: { store.upcomingFlight(of: $0.id).map(FlightSource.creditsAvinor) ?? false }) {
                    AvinorCredit()
                }
            }
        }
        .scaledPadding(.horizontal, Theme.gutter)
        // Clears the floating tab pill (the shell's bottom inset) with room to spare, as on the other tabs.
        .scaledPadding(.bottom, 40)
        // The rows under the code row glide down to make room for it, and back up as it leaves.
        .animation(revealAnimation, value: showsCode)
    }

    /// A row's long press: what the user shares with this friend, alerts for their flights, Remove.
    @ViewBuilder private func menu(_ friend: Friend) -> some View {
        Toggle("Share My Flights", systemImage: "airplane", isOn: binding(friend, \.shareFlights))
        Toggle("Share My Passport Totals", systemImage: "globe.europe.africa.fill", isOn: binding(friend, \.sharePassport))
        Toggle("Alerts for \(friend.name)'s Flights", systemImage: "bell.badge", isOn: binding(friend, \.alerts))
        Divider()
        Button("Remove Friend", systemImage: "person.badge.minus", role: .destructive) { removing = friend }
            .disabled(store.isPending(friend.id))
    }

    private func binding(_ friend: Friend, _ key: WritableKeyPath<FriendSettings, Bool>) -> Binding<Bool> {
        Binding(get: { store.friend(friend.id)?.settings[keyPath: key] ?? false },
                set: { v in Task { await store.update(friend.id) { $0[keyPath: key] = v } } })
    }
}

/// The friend code row coming down from under the tab's title: it starts a little higher, smaller and
/// blurred, and settles into place as it fades in (the reverse as it leaves). The scroll view clips it at
/// the title's bottom edge, so it seems to slide out from beneath it.
private struct CodeReveal: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .offset(y: phase.isIdentity ? 0 : -36)
            .scaleEffect(phase.isIdentity ? 1 : 0.94, anchor: .top)
            .blur(radius: phase.isIdentity ? 0 : 6)
            .opacity(phase.isIdentity ? 1 : 0)
    }
}

extension AnyTransition {
    /// The friend code row's arrival from under the title (`CodeReveal`).
    static var codeReveal: AnyTransition { AnyTransition(CodeReveal()) }
}

/// Requests waiting on the tab, as one compact card: each incoming one with Accept and a quiet decline, each
/// one the user sent with Cancel. Nothing shows without a request. A request on its way shows progress on the
/// tapped button and disables the others for that request (E4, I14); every button is at least 44 pt (I8). At
/// accessibility sizes the buttons move under the name, so "Accept" never breaks (A12).
struct FriendRequestsBanner: View {
    var store: FriendsStore
    /// The answer last tapped for each request, so only that button spins.
    @State private var answers: [UUID: Bool] = [:]
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.metricsScale) private var scale

    var body: some View {
        let incoming = store.incoming, outgoing = store.outgoing
        if !incoming.isEmpty || !outgoing.isEmpty {
            VStack(spacing: 0) {
                ForEach(Array(incoming.enumerated()), id: \.element.id) { i, r in
                    if i > 0 { Hairline().scaledPadding(.leading, 46) }
                    incomingRow(r)
                        .scaledPadding(.vertical, 10)
                }
                ForEach(Array(outgoing.enumerated()), id: \.element.id) { i, r in
                    if i > 0 || !incoming.isEmpty { Hairline().scaledPadding(.leading, 46) }
                    HStack(spacing: 10) {
                        Image(systemName: "paperplane.fill").scaledFont(14).foregroundStyle(Theme.secondary)
                            .frame(width: 34)
                            .accessibilityHidden(true)
                        Text("Request sent, no answer yet").scaledFont(14).foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 6)
                        Button("Cancel") { Task { await store.cancel(r) } }
                            .loadingButton(isLoading: store.isPending(r.id), variant: .plain)
                            .minTapTarget()
                            .fixedSize()
                    }
                    .scaledPadding(.vertical, 4)
                }
            }
            .scaledPadding(.horizontal, 12)
            // A flat card (R6): the card colour, the 14 pt corner, no stroke.
            .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.card))
            .scaledPadding(.bottom, 18)
        }
    }

    @ViewBuilder private func incomingRow(_ r: FriendRequest) -> some View {
        let who = HStack(spacing: 10) {
            FriendAvatar(name: r.displayName, emoji: r.emoji, size: 34, id: r.id)
            VStack(alignment: .leading, spacing: 1) {
                Text(r.displayName ?? "Someone")
                    .scaledFont(15, weight: .semibold).foregroundStyle(Theme.primary)
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                Text("Wants to be friends").scaledFont(13).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: Theme.metric(Theme.Space.xs, scale)) {
                who
                HStack(spacing: Theme.metric(Theme.Space.xs, scale)) { buttons(r) }
            }
        } else {
            HStack(spacing: 10) {
                who
                Spacer(minLength: 6)
                buttons(r)
            }
        }
    }

    @ViewBuilder private func buttons(_ r: FriendRequest) -> some View {
        let busy = store.isPending(r.id)
        Button { answer(r, false) } label: {
            Image(systemName: "xmark").scaledFont(13, weight: .bold).foregroundStyle(Theme.secondary)
                .opacity(busy && answers[r.id] == false ? 0 : 1)
                .overlay { if busy && answers[r.id] == false { ProgressView().controlSize(.small) } }
                .frame(width: Theme.metric(32, scale), height: Theme.metric(32, scale))
                .background(Circle().fill(Theme.pill))
        }
        .buttonStyle(.plain)
        .minTapTarget(shape: Circle())
        .disabled(busy)
        .accessibilityLabel("Decline")
        .accessibilityValue(busy && answers[r.id] == false ? Text("In progress") : Text(verbatim: ""))
        Button("Accept") { answer(r, true) }
            .buttonStyle(LoadingButtonStyle(isLoading: busy && answers[r.id] == true, variant: .filled))
            .disabled(busy)
            // Keeps the word whole: the name beside it gives way, the button grows in height (A12).
            .fixedSize()
    }

    private func answer(_ r: FriendRequest, _ accept: Bool) {
        guard !store.isPending(r.id) else { return }
        answers[r.id] = accept
        Task {
            await store.respond(to: r, accept: accept)
            answers[r.id] = nil
        }
    }
}

/// A failed Friends action (E6): its message, and Retry that runs the same action again (Sign In when the
/// session is gone). The load's own banner keeps Retry on `load()`.
struct FriendActionErrorBanner: View {
    var store: FriendsStore
    @Environment(\.requestSignIn) private var requestSignIn

    var body: some View {
        if let failure = store.actionError {
            ErrorBanner(error: failure.error, hasContent: false,
                        retry: { Task { await failure.retry() } },
                        signIn: requestSignIn.map { action in { store.clearActionError(); action() } })
        }
    }
}

/// A friend in the list: their avatar and name, their next flight ("AF 84 · Paris → San Francisco"), then
/// where it stands ("Departs in 3h") in its status colour after a dot of that colour.
struct FriendRow: View {
    var friend: Friend
    var next: Flight?
    var lookup: (String) -> Airport? = { _ in nil }
    var now: Date
    @Environment(\.units) private var units

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                FriendAvatar(name: friend.displayName, emoji: friend.emoji, size: 46, id: friend.id)
                VStack(alignment: .leading, spacing: 3) {
                    Text(ui: friend.name).scaledFont(17, weight: .semibold).foregroundStyle(Theme.primary).lineLimit(1)
                    if let next {
                        let when = FriendFacts.when(next, now: now, destination: lookup(next.destinationIcao), clock: units.clock)
                        Text(FriendFacts.route(next, lookup: lookup))
                            .scaledFont(15).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 6) {
                            Circle().fill(when.color).frame(width: 7, height: 7)
                            Text(ui: when.text).scaledFont(15, weight: .medium).foregroundStyle(when.color)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } else if !friend.sharesFlights {
                        Text("Not sharing flights with you")
                            .scaledFont(15).foregroundStyle(Theme.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                RowChevron()
            }
            .scaledPadding(.vertical, 12)
            .contentShape(Rectangle())
            Hairline().scaledPadding(.leading, 60)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Add a friend

/// Invite with a single-use link (the share sheet), show the user's code, or type a friend's code.
struct AddFriendSheet: View {
    var store: FriendsStore
    var onClose: () -> Void
    @State private var code = ""
    @State private var result: String?
    @State private var resultIsError = false
    @State private var sending = false
    @State private var making = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack {
                    Text("Add a Friend").scaledFont(28, weight: .bold).foregroundStyle(Theme.primary)
                    Spacer()
                    RoundButton(systemImage: "xmark", label: "Close", action: onClose)
                }
                Text("Friends see each other's upcoming flights. Soma Flight never reads your contacts or looks anyone up by phone or email.")
                    .scaledFont(15).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)

                DetailCard {
                    CardTitle("Invite with a link", subtitle: "Each link works once, for 7 days")
                        .scaledPadding(.bottom, 14)
                    if let invite = store.invite {
                        ShareLink(item: invite.url, subject: Text("Soma Flight"),
                                  message: Text("Be my friend on Soma Flight so we can see each other's flights.")) {
                            Label("Share Invite Link", systemImage: "square.and.arrow.up")
                                .scaledFont(16, weight: .semibold).foregroundStyle(.white)
                                .frame(maxWidth: .infinity).scaledPadding(.vertical, 12)
                                .background(Capsule().fill(Theme.accent))
                        }
                        .buttonStyle(.plain)
                        Button("Make Another Link") { make() }
                            .scaledFont(14, weight: .medium).foregroundStyle(Theme.secondary)
                            .buttonStyle(.plain).scaledPadding(.top, 10)
                    } else {
                        Button { make() } label: {
                            Group {
                                if making { ProgressView() } else {
                                    Label("Create Invite Link", systemImage: "link")
                                }
                            }
                            .scaledFont(16, weight: .semibold).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).scaledPadding(.vertical, 12)
                            .background(Capsule().fill(Theme.accent))
                        }
                        .buttonStyle(.plain)
                        .disabled(making)
                    }
                }

                DetailCard {
                    CardTitle("Your friend code", subtitle: "Read it out or send it; you accept each request")
                        .scaledPadding(.bottom, 12)
                    HStack {
                        Text(store.me?.spacedCode ?? "········")
                            .font(.system(size: 30, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.primary)
                            .textSelection(.enabled)
                        Spacer()
                        if let me = store.me {
                            Button { Pasteboard.copy(me.friendCode, sensitive: true) } label: {
                                Image(systemName: "doc.on.doc").scaledFont(17, weight: .medium)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Copy Friend Code")
                        }
                    }
                }

                DetailCard {
                    CardTitle("Add by code", subtitle: "Your friend sees your request and answers it")
                        .scaledPadding(.bottom, 12)
                    HStack(spacing: 10) {
                        TextField("8 letters and digits", text: $code)
                            .font(.system(size: 20, weight: .medium, design: .monospaced))
                            .autocorrectionDisabled()
                            #if os(iOS)
                            .textInputAutocapitalization(.characters)
                            .keyboardType(.asciiCapable)
                            #endif
                            .submitLabel(.send)
                            .onSubmit(send)
                        Button("Send", action: send)
                            .scaledFont(16, weight: .semibold)
                            .disabled(FriendLink.code(code) == nil || sending)
                    }
                    if let result {
                        Text(ui: result).scaledFont(14)
                            .foregroundStyle(resultIsError ? Theme.veryLate : Theme.onTime)
                            .scaledPadding(.top, 8)
                    }
                }
                FriendActionErrorBanner(store: store)
            }
            .scaledPadding(.horizontal, 20)
            .scaledPadding(.vertical, 20)
        }
        .background(Theme.background)
        .presentationDetents([.large])
        .presentationBackground(Theme.background)
        .presentationCornerRadius(Theme.sheetRadius)
        .task { if store.me == nil { await store.load() } }
    }

    private func make() {
        making = true
        Task { _ = await store.makeInvite(); making = false }
    }

    private func send() {
        guard FriendLink.code(code) != nil, !sending else { return }
        sending = true
        Task {
            do {
                switch try await store.request(code: code) {
                case .sent: result = "Request sent."
                case .accepted: result = "You are now friends."
                case .friends: result = "You are already friends."
                }
                resultIsError = false
                code = ""
            } catch {
                let e = error as? APIError ?? .providerUnavailable
                result = e == .notFound ? "No one has this code." : e.message
                resultIsError = true
            }
            sending = false
        }
    }
}

#if DEBUG
// MARK: - Previews

struct FriendsPreview: View {
    var empty = false
    @State private var store: FriendsStore?

    var body: some View {
        Group {
            if let store { FriendsView(store: store, onOpenFriend: { _ in }, lookup: PreviewData.airport, now: PreviewData.now) }
            else { ProgressView() }
        }
        .task {
            let s = FriendsStore(service: empty ? UnavailableFriendsService() : FakeFriendsService(now: PreviewData.now))
            await s.load()
            store = s
        }
    }
}

#Preview("Friends, dark") { FriendsPreview().preferredColorScheme(.dark) }
#Preview("Friends, light") { FriendsPreview().preferredColorScheme(.light) }
#Preview("No friends") { FriendsPreview(empty: true).preferredColorScheme(.dark) }
#Preview("Invitation") {
    FriendInviteSheet(invite: PendingFriendInvite(token: FakeFriendsService.junToken,
                                                  preview: FriendInvitePreview(state: .open, displayName: "Jun", emoji: "🌊")),
                      onAnswer: { _ in nil }, onClose: {})
        .preferredColorScheme(.dark)
}
#endif
