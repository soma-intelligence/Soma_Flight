import SwiftUI

/// What the pill of an inline error does: try the same request again, or open sign-in (E3).
public enum ErrorBannerAction {
    /// "Retry" with an arrow: the request that failed, again.
    case retry(() -> Void)
    /// "Sign In": a session that expired cannot be retried, the user signs in again.
    case signIn(() -> Void)
    /// "Upgrade": the free plan's follow limit, lifted by Soma Flight Pro (opens the paywall).
    case upgrade(() -> Void)

    /// The action an error calls for: Sign In for `.unauthorized` when `signIn` is given, else Retry when
    /// `retry` is given, else none.
    public static func pick(for error: APIError, retry: (() -> Void)?, signIn: (() -> Void)?) -> ErrorBannerAction? {
        if error == .unauthorized, let signIn { return .signIn(signIn) }
        return retry.map(ErrorBannerAction.retry)
    }
}

/// Inline problem card (R6, R8): a flat white card with an amber warning symbol, the short copy and, when the
/// problem can be acted on, a 44 pt pill: "Retry", or "Sign In" for an expired session (E3). Pink stays for
/// the canceled state only (R7).
///
/// - `hasContent`: whether the screen still shows data under the banner. False drops the "Showing the last
///   update" promise from the copy (E8). Pass false on a search, an airport with no cache, an empty list.
public struct ErrorBanner: View {
    var error: APIError
    var hasContent: Bool
    var action: ErrorBannerAction?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.showPaywall) private var showPaywall
    @Environment(ProStore.self) private var pro: ProStore?

    /// - Parameters:
    ///   - hasContent: the screen still shows the last data (true by default, the copy says so).
    ///   - retry: runs the failed request again.
    ///   - signIn: opens sign-in; shown instead of Retry when `error` is `.unauthorized`.
    /// Copy written for this screen in place of `error.message` (the sign-in screen's own words).
    var message: String?

    public init(error: APIError, hasContent: Bool = true, message: String? = nil, retry: (() -> Void)? = nil,
                signIn: (() -> Void)? = nil) {
        self.error = error; self.hasContent = hasContent; self.message = message
        action = ErrorBannerAction.pick(for: error, retry: retry, signIn: signIn)
    }

    public var body: some View {
        // At the accessibility text sizes the words take the whole width, the action under them.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        RefinedCard(padding: 14) {
            layout {
                Image(systemName: "exclamationmark.triangle.fill")
                    .scaledFont(17, weight: .semibold)
                    .foregroundStyle(Theme.late)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ui: message ?? proMessage ?? error.message(hasContent: hasContent))
                        .scaledFont(15)
                        .foregroundStyle(Theme.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    // A problem on our side, not the user's to fix: a way to tell us (rule 7).
                    if error.offersSupport {
                        ContactSupportLink(subject: SupportContact.subject(for: error.message(hasContent: false)))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let shown = shownAction { ErrorActionPill(shown, busy: syncing) }
            }
        }
        .accessibilityElement(children: error.offersSupport || error == .planLimit ? .contain : .combine)
        // A sync from the pill that failed again: the copy changes and the phone buzzes (S14).
        .sensoryFeedback(trigger: syncing) { was, now in
            was && !now && pro?.planLimitSyncFailed == true ? Haptics.error : nil
        }
    }
}

extension ErrorBanner {
    /// What the free plan's limit calls for here; nil for any other error. Without a `ProStore` (previews,
    /// snapshots) the limit reads as the free plan's.
    var planLimitFix: ProStore.PlanLimitFix? {
        guard error == .planLimit else { return nil }
        return pro?.planLimitFix ?? .upgrade
    }

    /// The limit's words for a user with Pro on this device or the account (S4, S15).
    var proMessage: String? { error == .planLimit ? pro?.planLimitMessage : nil }

    /// The free plan's limit: Upgrade when a paywall is at hand, else no pill. A Retry would only hit the
    /// limit again; the words say what to do.
    static func limitAction(showPaywall: (() -> Void)?) -> ErrorBannerAction? {
        showPaywall.map(ErrorBannerAction.upgrade)
    }

    var syncing: Bool { planLimitFix == .sync && pro?.syncingForPlanLimit == true }

    var shownAction: ErrorBannerAction? {
        let retry: (() -> Void)? = if case .retry(let f) = action { f } else { nil }
        switch planLimitFix {
        case nil:
            return action
        case .upgrade?:
            return Self.limitAction(showPaywall: showPaywall)
        case .sync?:
            // Upgrade would open "You have Pro" with nothing to buy (S3): the pill syncs, then follows (S4).
            guard let pro else { return action }
            return .retry { Task { @MainActor in
                if await pro.syncForPlanLimit() { retry?() }
            } }
        case .ownedElsewhere?:
            // The server refused the purchase for this account: a Retry could only loop (S15).
            return nil
        case .retry?:
            // The account has Pro now: the follow that failed goes through.
            return retry.map(ErrorBannerAction.retry)
        }
    }
}

public extension APIError {
    /// The error is on our side (the server or its data), so the banner offers Contact Support beside
    /// Retry. Offline, a typo, a limit or an expired session have a fix the user makes alone.
    var offersSupport: Bool {
        switch self {
        case .providerUnavailable, .decoding, .localData: true
        default: false
        }
    }
}

/// The flight sheet's refresh failure while the last known flight stays on screen (R8): "Couldn't refresh",
/// how old the data is, and a Retry pill (Sign In for an expired session).
/// Penpot: Card/Inline error
struct RefreshErrorCard: View {
    var error: APIError
    /// When the flight on screen was last updated.
    var updatedAt: Date
    var now: Date
    var retry: () -> Void
    var signIn: (() -> Void)? = nil

    /// "Last updated 4 min. ago", "Offline · last updated just now", in the user's language.
    static func subtitle(_ error: APIError, updatedAt: Date, now: Date) -> String {
        let age = Format.ago(updatedAt, now: now)
        return error == .offline ? String(localized: "Offline \u{00B7} last updated \(age)", bundle: .main)
            : String(localized: "Last updated \(age)", bundle: .main)
    }

    var body: some View {
        RefinedCard(padding: 12) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "exclamationmark.arrow.circlepath")
                    .scaledFont(18, weight: .semibold)
                    .foregroundStyle(Theme.late)
                    .scaledPadding(.leading, 4)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ui: "Couldn't refresh")
                        .themeFont(.sectionTitle)
                        .foregroundStyle(Theme.primary)
                    Text(ui: Self.subtitle(error, updatedAt: updatedAt, now: now))
                        .themeFont(.sectionSubtitle)
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityHint(Text(ui: error.message))
                if let action = ErrorBannerAction.pick(for: error, retry: retry, signIn: signIn) {
                    ErrorActionPill(action)
                }
            }
        }
    }
}

/// The 44 pt secondary pill of an inline error: "Retry" with an arrow, or "Sign In" with a person, in the
/// accent text colour. Both titles are catalog keys (A2).
public struct ErrorActionPill: View {
    var action: ErrorBannerAction
    /// The action runs: a spinner in place of the symbol, and no second tap (S14).
    var busy: Bool
    @Environment(\.metricsScale) private var scale

    public init(_ action: ErrorBannerAction, busy: Bool = false) { self.action = action; self.busy = busy }

    private var title: LocalizedStringKey {
        switch action {
        case .signIn: "Sign In"
        case .upgrade: "Upgrade"
        case .retry: "Retry"
        }
    }

    private var systemImage: String {
        switch action {
        case .signIn: "person.crop.circle"
        case .upgrade: "sparkles"
        case .retry: "arrow.clockwise"
        }
    }

    private func run() {
        switch action {
        case .retry(let f), .signIn(let f), .upgrade(let f): f()
        }
    }

    public var body: some View {
        Button(action: run) {
            Label {
                Text(title)
            } icon: {
                if busy { ProgressView().controlSize(.small) } else { Image(systemName: systemImage) }
            }
                .scaledFont(15, weight: .semibold)
                .foregroundStyle(Theme.accentText)
                .scaledPadding(.horizontal, 14)
                .frame(minHeight: Theme.metric(44, scale))
                .background(Capsule().fill(Theme.pill))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .disabled(busy)
        .accessibilityValue(busy ? Text("In progress") : Text(verbatim: ""))
        .accessibilityHint(hint)
    }

    private var hint: Text {
        if case .upgrade = action { return Text("Soma Flight Pro follows as many flights as you like.") }
        return Text(verbatim: "")
    }
}

#Preview {
    ScrollView {
        VStack(spacing: 10) {
            ErrorBanner(error: .providerUnavailable, retry: {})
            ErrorBanner(error: .notFound)
            ErrorBanner(error: .rateLimited)
            ErrorBanner(error: .planLimit)
            ErrorBanner(error: .unauthorized, retry: {}, signIn: {})
            ErrorBanner(error: .providerUnavailable, hasContent: false, retry: {})
            ErrorBanner(error: .offline, retry: {})
        }
        .padding()
    }
    .background(Theme.background)
    .preferredColorScheme(.dark)
}

#Preview("Refresh error") {
    RefreshErrorCard(error: .providerUnavailable, updatedAt: .now.addingTimeInterval(-240), now: .now, retry: {})
        .padding()
        .background(Theme.background)
}
