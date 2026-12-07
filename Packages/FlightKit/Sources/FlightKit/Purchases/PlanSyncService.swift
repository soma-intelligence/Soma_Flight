import Foundation

/// The plan the server holds for the signed-in account, as `appstore-sync` answers it.
public struct ServerPlan: Sendable, Equatable {
    public var isPro: Bool
    /// When Pro ends on the server; nil for lifetime, Pro granted by hand, or free.
    public var expiresAt: Date?

    public init(isPro: Bool, expiresAt: Date? = nil) { self.isPro = isPro; self.expiresAt = expiresAt }
}

/// Tells the server what the App Store says this device owns, so the free plan's follow limit lifts on the
/// account (`appstore-sync`): the signed transactions (JWS) of the current Pro entitlements, verified on the
/// server against Apple's certificates. An empty list asks the server for the account's plan only.
public protocol PlanSyncService: Sendable {
    func sync(signedTransactions: [String]) async throws(APIError) -> ServerPlan
}

/// No server (fakes, previews, a build without a backend): Pro stays on this device only.
public struct UnavailablePlanSyncService: PlanSyncService {
    public init() {}
    public func sync(signedTransactions: [String]) async throws(APIError) -> ServerPlan {
        throw .providerUnavailable
    }
}

/// Records what it was sent and answers `plan` (tests, `-useFakes`).
public actor FakePlanSyncService: PlanSyncService {
    public private(set) var sent: [[String]] = []
    public var plan: ServerPlan
    public var nextError: APIError?

    public init(plan: ServerPlan = ServerPlan(isPro: false)) { self.plan = plan }

    public func setNextError(_ error: APIError?) { nextError = error }

    public func sync(signedTransactions: [String]) async throws(APIError) -> ServerPlan {
        sent.append(signedTransactions)
        if let e = nextError { nextError = nil; throw e }
        return signedTransactions.isEmpty ? plan : ServerPlan(isPro: true, expiresAt: plan.expiresAt)
    }
}
