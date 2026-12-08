import Foundation
import OSLog
import StoreKit

/// Soma Flight Pro on this device: the products and their App Store prices, what the user owns
/// (`ProAccess`), buying, restoring, and telling the server (`PlanSyncService`) so the account's follow limit
/// lifts. The shells make one at launch, call `start()` once, `refresh()` when the app comes to the
/// foreground and `accountChanged()` when someone signs in or out, and put it in the environment for the
/// paywall and Settings.
///
/// Pro unlocks on the device from StoreKit alone; signed out, it syncs at the next sign-in.
@MainActor @Observable
public final class ProStore {
    public enum Catalog: Equatable, Sendable { case idle, loading, loaded, failed }

    public enum PurchaseState: Equatable, Sendable {
        case idle
        case purchasing(ProProduct)
        /// Ask to Buy or a payment that needs a step outside the app: neither a success nor a failure.
        case pending
        case succeeded
        case failed(String)
    }

    public enum RestoreState: Equatable, Sendable {
        case idle, restoring, restored, nothingFound
        case failed(String)
    }

    /// The App Store's products, by plan; empty until they load.
    public private(set) var products: [ProProduct: Product] = [:]
    public private(set) var catalog: Catalog = .idle
    /// What the App Store says this device owns.
    public private(set) var access: ProAccess = .free
    /// What the server said of the signed-in account at the last sync; nil before one, or signed out.
    public private(set) var serverPlan: ServerPlan?
    /// The annual plan's introductory offer can be taken by this Apple Account.
    public private(set) var trialEligible = false
    public private(set) var purchaseState: PurchaseState = .idle
    public private(set) var restoreState: RestoreState = .idle
    /// The last sync failed in a way the user should know (a purchase tied to another account).
    public private(set) var syncIssue: APIError?
    /// The last sync to the server failed for another reason (offline, the server down): while this device
    /// has Pro, the account may still carry the free plan's follow limit until a sync goes through (S4).
    public private(set) var syncFailed = false

    /// Pro on this device, or on the account (Pro bought on another device or granted by hand).
    public var isPro: Bool { access.isPro || serverPlan?.isPro == true }

    /// Pro is on this device but the server has not said the account has it: a follow limit hit now is the
    /// server's stale plan, so the answer is a sync, never the paywall again (S4).
    public var proNotOnAccount: Bool { access.isPro && serverPlan?.isPro != true }

    /// What the free plan's follow limit calls for, from what this device and the account have (S4, S15,
    /// S16). Every follow path reads it, so none sends a Pro user to the paywall or loops on a Retry.
    public enum PlanLimitFix: Equatable, Sendable {
        /// Free on the device and the account: Soma Flight Pro lifts the limit (the paywall).
        case upgrade
        /// Pro on this device that the account has not got yet: a sync, then the follow again.
        case sync
        /// Pro on this device that the server tied to another Soma Flight account: nothing to retry here.
        case ownedElsewhere(String)
        /// The account has Pro now (a sync went through since the refusal): the follow again.
        case retry
    }

    public var planLimitFix: PlanLimitFix {
        if serverPlan?.isPro == true { return .retry }
        guard access.isPro else { return .upgrade }
        if case .rejected(let message)? = syncIssue { return .ownedElsewhere(message) }
        return .sync
    }

    /// The follow limit's words when they are not the free plan's own; nil for `.upgrade`.
    public var planLimitMessage: String? {
        switch planLimitFix {
        case .upgrade: nil
        case .sync: planLimitSyncFailed ? PlanLimitCopy.stillNotSynced : PlanLimitCopy.notSynced
        case .ownedElsewhere(let message): message
        case .retry: PlanLimitCopy.nowPro
        }
    }

    /// A sync asked for from the follow limit is running: its pill shows progress and takes no tap (S14).
    public private(set) var syncingForPlanLimit = false
    /// The last sync asked for from the follow limit failed: the copy says so, and the pill buzzes (S14).
    public private(set) var planLimitSyncFailed = false

    /// The follow limit's sync: one at a time, true when the account has Pro afterwards.
    @discardableResult
    public func syncForPlanLimit() async -> Bool {
        guard !syncingForPlanLimit else { return false }
        syncingForPlanLimit = true
        defer { syncingForPlanLimit = false }
        await syncToServer(force: true)
        let synced = serverPlan?.isPro == true
        planLimitSyncFailed = !synced
        return synced
    }

    /// The signed-in account, read at each sync; nil signed out.
    @ObservationIgnored public var currentUser: @MainActor () -> UUID? = { nil }

    @ObservationIgnored private let planSync: any PlanSyncService
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private var updates: Task<Void, Never>?
    /// The signed transactions behind `access`, sent to the server.
    @ObservationIgnored private var signed: [String] = []
    @ObservationIgnored private var lastSync: (user: UUID, signed: [String], at: Date)?

    /// How long a sync of the same entitlements stands before a foreground sends it again.
    static let resyncInterval: TimeInterval = 6 * 3600

    private static let log = Logger(subsystem: "me.somalabs.flight", category: "pro")

    public init(planSync: any PlanSyncService = UnavailablePlanSyncService(), now: @escaping @Sendable () -> Date = { Date() }) {
        self.planSync = planSync; self.now = now
    }

    /// A store frozen in a state, for previews and snapshots: no StoreKit, no listener.
    public static func preview(access: ProAccess = .free,
                               planSync: any PlanSyncService = UnavailablePlanSyncService()) -> ProStore {
        let store = ProStore(planSync: planSync)
        store.access = access
        return store
    }

    // MARK: Launch and foreground

    /// Listens for transactions made outside the paywall (renewals, Ask to Buy approvals, refunds, a
    /// purchase on another device, an offer code), finishes what an earlier run left unfinished, reads the
    /// entitlements and loads the products. Safe to call more than once.
    public func start() {
        guard updates == nil else { return }
        updates = Task.detached { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result { await transaction.finish() }
                await self?.refresh(forceSync: true)
            }
        }
        Task {
            for await result in Transaction.unfinished {
                if case .verified(let transaction) = result { await transaction.finish() }
            }
            await refresh()
            await loadProducts()
        }
    }

    /// Reads the entitlements again (launch, foreground) and syncs them when they changed or the last sync
    /// is old.
    public func refresh(forceSync: Bool = false) async {
        await readEntitlements()
        await syncToServer(force: forceSync)
    }

    /// Someone signed in, out, or another account did: the server hears this device's entitlements for it.
    public func accountChanged() async {
        serverPlan = nil
        syncIssue = nil
        syncFailed = false
        planLimitSyncFailed = false
        lastSync = nil
        await syncToServer(force: true)
    }

    // MARK: Products

    /// Loads the three products; a failure (offline, the App Store unreachable, products not set up yet)
    /// leaves `catalog` failed for the paywall's Try Again.
    public func loadProducts() async {
        guard catalog != .loading else { return }
        catalog = .loading
        do {
            let loaded = try await Product.products(for: ProProduct.allCases.map(\.id))
            var byPlan: [ProProduct: Product] = [:]
            for product in loaded { if let plan = ProProduct(productID: product.id) { byPlan[plan] = product } }
            products = byPlan
            trialEligible = await byPlan[.annual]?.subscription?.isEligibleForIntroOffer ?? false
            catalog = byPlan.isEmpty ? .failed : .loaded
        } catch {
            Self.log.error("products failed: \(String(describing: error), privacy: .public)")
            catalog = .failed
        }
    }

    // MARK: Purchase and restore

    /// Buys `plan` through `perform` (the SwiftUI `\.purchase` action, which knows the window to show the
    /// sheet in). A cancel is silent, Ask to Buy waits as `pending`, a verified purchase is finished, read
    /// back and sent to the server.
    public func purchase(_ plan: ProProduct,
                         using perform: (Product, Set<Product.PurchaseOption>) async throws -> Product.PurchaseResult) async {
        guard let product = products[plan] else { return }
        if case .purchasing = purchaseState { return }
        purchaseState = .purchasing(plan)
        var options: Set<Product.PurchaseOption> = []
        if let user = currentUser() { options.insert(.appAccountToken(user)) }
        do {
            let result = try await perform(product, options)
            switch result {
            case .success(.verified(let transaction)):
                await transaction.finish()
                await readEntitlements()
                purchaseState = .succeeded
                await syncToServer(force: true)
            case .success(.unverified):
                purchaseState = .failed(PurchaseCopy.unverified)
            case .pending:
                purchaseState = .pending
            case .userCancelled:
                purchaseState = .idle
            @unknown default:
                purchaseState = .idle
            }
        } catch {
            purchaseState = PurchaseCopy.isCancel(error) ? .idle : .failed(PurchaseCopy.message(for: error))
        }
    }

    /// Clears a failure or a pending note once the user moves on (another plan picked, the paywall closed).
    public func resetPurchaseState() {
        if case .purchasing = purchaseState { return }
        purchaseState = .idle
        if restoreState != .restoring { restoreState = .idle }
    }

    /// Restore Purchases: asks the App Store for this Apple Account's purchases (it may ask to sign in),
    /// then says what it found.
    public func restore() async {
        guard restoreState != .restoring else { return }
        restoreState = .restoring
        do {
            try await AppStore.sync()
        } catch {
            restoreState = PurchaseCopy.isCancel(error) ? .idle : .failed(PurchaseCopy.message(for: error))
            return
        }
        await readEntitlements()
        restoreState = access.isPro ? .restored : .nothingFound
        await syncToServer(force: true)
    }

    // MARK: Entitlements

    private func readEntitlements() async {
        var facts: [EntitlementFact] = []
        var jws: [String] = []
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t) = result, ProProduct(productID: t.productID) != nil else { continue }
            var fact = EntitlementFact(productID: t.productID, purchaseDate: t.purchaseDate,
                                       expirationDate: t.expirationDate, revocationDate: t.revocationDate,
                                       isUpgraded: t.isUpgraded)
            if t.productType == .autoRenewable, let status = await t.subscriptionStatus,
               case .verified(let renewal) = status.renewalInfo {
                fact.willAutoRenew = renewal.willAutoRenew
                if status.state == .inGracePeriod { fact.gracePeriodEnd = renewal.gracePeriodExpirationDate }
            }
            facts.append(fact)
            jws.append(result.jwsRepresentation)
        }
        access = ProEntitlement.resolve(facts, now: now())
        signed = jws.sorted()
    }

    /// Sends the signed entitlements to the server for the signed-in account. Skipped signed out (Pro
    /// stays on the device and syncs at sign-in), and when the same list was sent for the same account in
    /// the last `resyncInterval` unless `force`. A failure keeps the device's Pro and tries again later.
    func syncToServer(force: Bool) async {
        guard let user = currentUser() else { serverPlan = nil; syncFailed = false; return }
        let list = signed
        if !force, let last = lastSync, last.user == user, last.signed == list,
           now().timeIntervalSince(last.at) < Self.resyncInterval { return }
        do {
            let plan = try await planSync.sync(signedTransactions: list)
            guard currentUser() == user else { return }
            serverPlan = plan
            syncIssue = nil
            syncFailed = false
            lastSync = (user, list, now())
        } catch {
            Self.log.error("sync failed: \(String(describing: error), privacy: .public)")
            if case .rejected = error { syncIssue = error } else { syncFailed = true }
        }
    }
}

/// The follow limit's words for a user who has Pro on this device (S4, S14).
public enum PlanLimitCopy {
    public static let notSynced = "Your Soma Flight Pro purchase hasn't reached your account yet. Retry to sync it, then follow the flight again."
    public static let stillNotSynced = "Still couldn't sync your Soma Flight Pro purchase. Check your connection, then retry."
    public static let nowPro = "Soma Flight Pro is on your account now. Follow the flight again."
}

/// The paywall's words for what the App Store answered.
public enum PurchaseCopy {
    public static let unverified = "The App Store couldn't confirm this purchase. Try again, or restore your purchases."
    public static let network = "Couldn't reach the App Store. Check your connection and try again."
    public static let notAvailable = "Soma Flight Pro isn't available in your country's App Store."
    public static let notAllowed = "Purchases are turned off on this device. You can allow them in Screen Time."
    public static let other = "The purchase didn't go through. Try again in a moment."
    public static let pending = "Waiting for approval. Pro turns on as soon as the purchase is approved."
    public static let restored = "Your purchase is restored. Soma Flight Pro is on."
    public static let nothingFound = "No Soma Flight Pro purchase was found for this Apple Account."

    /// A cancel by the user: no message at all.
    public static func isCancel(_ error: any Error) -> Bool {
        if let e = error as? StoreKitError, case .userCancelled = e { return true }
        return false
    }

    /// The message for a failed purchase or restore.
    public static func message(for error: any Error) -> String {
        if let e = error as? StoreKitError {
            switch e {
            case .networkError: return network
            case .notAvailableInStorefront: return notAvailable
            default: return other
            }
        }
        if let e = error as? Product.PurchaseError {
            switch e {
            case .purchaseNotAllowed: return notAllowed
            case .productUnavailable: return notAvailable
            default: return other
            }
        }
        if error is URLError { return network }
        return other
    }
}
