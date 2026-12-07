import Foundation

/// The three Soma Flight Pro products in App Store Connect. The two subscriptions share the group
/// `subscriptionGroupName`; the lifetime unlock is a non-consumable. Prices and the free trial live in App
/// Store Connect only: the app shows what `Product` says, never a number of its own.
public enum ProProduct: String, CaseIterable, Sendable, Codable {
    case annual, monthly, lifetime

    /// The app's bundle id, the prefix of every product id (the iOS and Mac apps share it).
    public static let bundleID = "me.somalabs.flight"
    /// The subscription group of `monthly` and `annual` in App Store Connect.
    public static let subscriptionGroupName = "Soma Flight Pro"

    /// `me.somalabs.flight.pro.annual`.
    public var id: String { "\(Self.bundleID).pro.\(rawValue)" }

    public init?(productID: String) {
        guard let match = Self.allCases.first(where: { $0.id == productID }) else { return nil }
        self = match
    }

    /// Auto-renewable (monthly, annual) rather than bought once (lifetime).
    public var isSubscription: Bool { self != .lifetime }

    /// The order of the plan cards: the annual plan first (the one picked when the paywall opens).
    public static let displayOrder: [ProProduct] = [.annual, .monthly, .lifetime]
}

/// One verified App Store transaction as the entitlement rules read it: the latest transaction of a
/// product from `Transaction.currentEntitlements`, with the subscription's renewal state when it has one.
public struct EntitlementFact: Sendable, Equatable {
    public var productID: String
    public var purchaseDate: Date
    /// The end of the paid period (subscriptions); nil for the lifetime unlock.
    public var expirationDate: Date?
    /// Set when Apple refunded or revoked the purchase (Family Sharing removed, a refund granted).
    public var revocationDate: Date?
    /// The transaction was replaced by an upgrade to another plan of the group.
    public var isUpgraded: Bool
    /// The end of the billing grace period when the renewal failed and Apple is still retrying.
    public var gracePeriodEnd: Date?
    /// Whether the subscription renews at the end of the period; nil when unknown or for lifetime.
    public var willAutoRenew: Bool?

    public init(productID: String, purchaseDate: Date, expirationDate: Date? = nil, revocationDate: Date? = nil,
                isUpgraded: Bool = false, gracePeriodEnd: Date? = nil, willAutoRenew: Bool? = nil) {
        self.productID = productID; self.purchaseDate = purchaseDate; self.expirationDate = expirationDate
        self.revocationDate = revocationDate; self.isUpgraded = isUpgraded; self.gracePeriodEnd = gracePeriodEnd
        self.willAutoRenew = willAutoRenew
    }
}

/// What the user has of Soma Flight Pro on this device.
public enum ProAccess: Equatable, Sendable {
    case free
    /// Bought once, no end.
    case lifetime
    /// A subscription in its paid period, or in Apple's billing grace period (`inGracePeriod`), until `until`.
    case subscription(ProProduct, until: Date, willRenew: Bool?, inGracePeriod: Bool)

    public var isPro: Bool { self != .free }

    /// The subscription's product, nil for free and lifetime.
    public var subscribedProduct: ProProduct? {
        if case .subscription(let p, _, _, _) = self { return p }
        return nil
    }
}

/// The entitlement rules, pure so they are tested without StoreKit.
public enum ProEntitlement {
    /// What `facts` give at `now`:
    /// - an unknown product, a revoked purchase or an upgraded transaction counts for nothing;
    /// - the lifetime unlock wins over any subscription;
    /// - a subscription counts while `now` is before its period end, or before its grace period end when
    ///   the renewal failed (Apple keeps the service on while it retries the payment);
    /// - of several subscriptions the one that runs the longest is the one shown.
    public static func resolve(_ facts: [EntitlementFact], now: Date) -> ProAccess {
        var best: ProAccess = .free
        var bestEnd = Date.distantPast
        for fact in facts {
            guard let product = ProProduct(productID: fact.productID),
                  fact.revocationDate == nil, !fact.isUpgraded else { continue }
            if product == .lifetime { return .lifetime }
            let paidEnd = fact.expirationDate ?? .distantPast
            let graceEnd = fact.gracePeriodEnd ?? .distantPast
            let inGrace = paidEnd <= now && graceEnd > now
            let end = max(paidEnd, graceEnd)
            guard end > now, end > bestEnd else { continue }
            best = .subscription(product, until: end, willRenew: fact.willAutoRenew, inGracePeriod: inGrace)
            bestEnd = end
        }
        return best
    }
}
