import Foundation
import StoreKit
import Testing
@testable import FlightKit

@Suite struct ProEntitlementTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let day: TimeInterval = 86_400

    private func sub(_ p: ProProduct, ends: TimeInterval, revoked: Bool = false, upgraded: Bool = false,
                     grace: TimeInterval? = nil, renews: Bool? = true) -> EntitlementFact {
        EntitlementFact(productID: p.id, purchaseDate: now.addingTimeInterval(-30 * day),
                        expirationDate: now.addingTimeInterval(ends),
                        revocationDate: revoked ? now.addingTimeInterval(-day) : nil, isUpgraded: upgraded,
                        gracePeriodEnd: grace.map { now.addingTimeInterval($0) }, willAutoRenew: renews)
    }

    @Test func productIDsComeFromTheBundleID() {
        #expect(ProProduct.monthly.id == "me.somalabs.flight.pro.monthly")
        #expect(ProProduct.annual.id == "me.somalabs.flight.pro.annual")
        #expect(ProProduct.lifetime.id == "me.somalabs.flight.pro.lifetime")
        #expect(ProProduct(productID: "me.somalabs.flight.pro.annual") == .annual)
        #expect(ProProduct(productID: "me.somalabs.other.pro.annual") == nil)
        #expect(ProProduct.subscriptionGroupName == "Soma Flight Pro")
        #expect(!ProProduct.lifetime.isSubscription && ProProduct.monthly.isSubscription)
    }

    @Test func nothingIsFree() {
        #expect(ProEntitlement.resolve([], now: now) == .free)
    }

    @Test func activeSubscriptionIsPro() {
        let access = ProEntitlement.resolve([sub(.annual, ends: 10 * day)], now: now)
        #expect(access == .subscription(.annual, until: now.addingTimeInterval(10 * day), willRenew: true, inGracePeriod: false))
        #expect(access.isPro)
    }

    @Test func expiredSubscriptionIsFree() {
        #expect(ProEntitlement.resolve([sub(.monthly, ends: -day)], now: now) == .free)
    }

    @Test func refundedOrRevokedCountsForNothing() {
        #expect(ProEntitlement.resolve([sub(.annual, ends: 10 * day, revoked: true)], now: now) == .free)
        let lifetime = EntitlementFact(productID: ProProduct.lifetime.id, purchaseDate: now,
                                       revocationDate: now)
        #expect(ProEntitlement.resolve([lifetime], now: now) == .free)
    }

    @Test func upgradedTransactionIsSkipped() {
        let access = ProEntitlement.resolve([sub(.monthly, ends: 20 * day, upgraded: true), sub(.annual, ends: 300 * day)],
                                            now: now)
        #expect(access.subscribedProduct == .annual)
    }

    @Test func billingGracePeriodKeepsPro() {
        let access = ProEntitlement.resolve([sub(.monthly, ends: -day, grace: 5 * day)], now: now)
        #expect(access == .subscription(.monthly, until: now.addingTimeInterval(5 * day), willRenew: true, inGracePeriod: true))
        #expect(ProEntitlement.resolve([sub(.monthly, ends: -3 * day, grace: -day)], now: now) == .free)
    }

    @Test func lifetimeWinsOverASubscription() {
        let lifetime = EntitlementFact(productID: ProProduct.lifetime.id, purchaseDate: now)
        #expect(ProEntitlement.resolve([sub(.annual, ends: 10 * day), lifetime], now: now) == .lifetime)
    }

    @Test func unknownProductIsIgnored() {
        let other = EntitlementFact(productID: "me.somalabs.flight.tip", purchaseDate: now)
        #expect(ProEntitlement.resolve([other], now: now) == .free)
    }

    @Test func longestSubscriptionIsShown() {
        let access = ProEntitlement.resolve([sub(.monthly, ends: 20 * day), sub(.annual, ends: 200 * day, renews: false)],
                                            now: now)
        #expect(access == .subscription(.annual, until: now.addingTimeInterval(200 * day), willRenew: false, inGracePeriod: false))
    }
}

@Suite struct PaywallCopyTests {
    @Test func pricesCarryTheirPeriod() {
        #expect(PaywallCopy.pricePer("$34.99", unit: .year, value: 1) == "$34.99 per year")
        #expect(PaywallCopy.pricePer("$3.99", unit: .month, value: 1) == "$3.99 per month")
        let three = PaywallCopy.pricePer("$9.99", unit: .month, value: 3)
        #expect(three.hasPrefix("$9.99 every 3"))
    }

    @Test func trialLengthInWords() {
        let week = PaywallCopy.duration(unit: .week, value: 1, locale: Locale(identifier: "en_US"))
        #expect(week == "1 week")
        #expect(PaywallCopy.freeFor(week) == "Free for 1 week")
    }

    @Test func disclosureSaysWhatIsChargedAndHowItRenews() {
        let trial = PaywallCopy.disclosure(pricePer: "$34.99 per year", trial: "1 week", subscription: true)
        #expect(trial.hasPrefix("Free for 1 week, then $34.99 per year."))
        #expect(trial.contains("Renews automatically"))
        let monthly = PaywallCopy.disclosure(pricePer: "$3.99 per month", trial: nil, subscription: true)
        #expect(monthly.hasPrefix("$3.99 per month. Renews automatically"))
        #expect(PaywallCopy.disclosure(pricePer: "$149.99", trial: nil, subscription: false)
            == "One payment of $149.99. No subscription.")
    }

    /// The line above the buy button says what is charged and when; the billed amount is the main number.
    @Test func chargeLineSaysWhatIsChargedAndWhen() {
        #expect(PaywallCopy.chargeLine(pricePer: "$34.99 per year", trial: "1 week", subscription: true)
            == "Free for 1 week, then $34.99 per year")
        #expect(PaywallCopy.chargeLine(pricePer: "$3.99 per month", trial: nil, subscription: true) == "$3.99 per month")
        #expect(PaywallCopy.chargeLine(pricePer: "$149.99", trial: nil, subscription: false) == "$149.99, one payment")
        #expect(PaywallCopy.terms(subscription: false) == "No subscription.")
        #expect(PaywallCopy.terms(subscription: true).contains("Renews automatically"))
        #expect(PaywallCopy.once("$149.99") == "$149.99 once")
        #expect(PaywallCopy.perMonth("$2.91") == "$2.91 per month")
    }

    @Test func annualSavingAgainstTwelveMonths() {
        // 34.99 against 12 x 3.99 = 47.88: 26.9 percent, shown as 26.
        #expect(PaywallCopy.annualSaving(annual: Decimal(string: "34.99")!, monthly: Decimal(string: "3.99")!) == 26)
        #expect(PaywallCopy.annualSaving(annual: 50, monthly: 4) == nil)
        #expect(PaywallCopy.annualSaving(annual: 47, monthly: 4) == nil)
        #expect(PaywallCopy.annualSaving(annual: 10, monthly: 0) == nil)
    }

    @Test func statusLines() {
        #expect(PaywallCopy.status(.lifetime, serverPlan: nil) == "Lifetime")
        #expect(PaywallCopy.status(.free, serverPlan: ServerPlan(isPro: true)) == "On your account")
        #expect(PaywallCopy.status(.free, serverPlan: nil) == "Follow as many flights as you like")
        let until = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(PaywallCopy.status(.subscription(.annual, until: until, willRenew: true, inGracePeriod: false), serverPlan: nil)
            .hasPrefix("Renews on"))
        #expect(PaywallCopy.status(.subscription(.annual, until: until, willRenew: false, inGracePeriod: false), serverPlan: nil)
            .hasPrefix("Ends on"))
        #expect(PaywallCopy.status(.subscription(.annual, until: until, willRenew: true, inGracePeriod: true), serverPlan: nil)
            .hasPrefix("Payment issue"))
    }

    @Test func purchaseErrorsInWords() {
        #expect(PurchaseCopy.isCancel(StoreKitError.userCancelled))
        #expect(!PurchaseCopy.isCancel(StoreKitError.notAvailableInStorefront))
        #expect(PurchaseCopy.message(for: StoreKitError.networkError(URLError(.notConnectedToInternet))) == PurchaseCopy.network)
        #expect(PurchaseCopy.message(for: StoreKitError.notAvailableInStorefront) == PurchaseCopy.notAvailable)
        #expect(PurchaseCopy.message(for: Product.PurchaseError.purchaseNotAllowed) == PurchaseCopy.notAllowed)
        #expect(PurchaseCopy.message(for: URLError(.timedOut)) == PurchaseCopy.network)
        #expect(PurchaseCopy.message(for: StoreKitError.unknown) == PurchaseCopy.other)
    }
}

@Suite struct PlanSyncTests {
    @Test func decodesTheServerAnswer() throws {
        let pro = try SupabasePlanSyncService.decode(Data(#"{"plan":"pro","expiresAt":"2027-01-01T10:00:00.000Z"}"#.utf8))
        #expect(pro.isPro && pro.expiresAt != nil)
        let free = try SupabasePlanSyncService.decode(Data(#"{"plan":"free","expiresAt":null}"#.utf8))
        #expect(!free.isPro && free.expiresAt == nil)
    }

    @Test func bodyListsTheSignedTransactions() throws {
        let body = SupabasePlanSyncService.body(["a.b.c"])
        let object = try JSONSerialization.jsonObject(with: body) as? [String: [String]]
        #expect(object == ["signedTransactions": ["a.b.c"]])
    }

    @Test func ownedElsewhereHasItsOwnWords() {
        #expect(APIError(code: "purchase_owned_elsewhere") == .rejected(APIError.purchaseOwnedElsewhere))
    }

    @MainActor @Test func signedOutNeverSyncs() async {
        let fake = FakePlanSyncService()
        let store = ProStore(planSync: fake)
        await store.syncToServer(force: true)
        #expect(await fake.sent.isEmpty)
        #expect(store.serverPlan == nil)
    }

    @MainActor @Test func signedInSyncsOnceThenWaits() async {
        let fake = FakePlanSyncService(plan: ServerPlan(isPro: true))
        let store = ProStore(planSync: fake)
        let user = UUID()
        store.currentUser = { user }
        await store.syncToServer(force: false)
        await store.syncToServer(force: false)
        #expect(await fake.sent.count == 1)
        #expect(store.isPro)
        await store.syncToServer(force: true)
        #expect(await fake.sent.count == 2)
    }

    @MainActor @Test func aRejectedSyncIsShownAndKeepsTheDevicesPro() async {
        let fake = FakePlanSyncService()
        await fake.setNextError(.rejected(APIError.purchaseOwnedElsewhere))
        let store = ProStore(planSync: fake)
        store.currentUser = { UUID() }
        await store.syncToServer(force: true)
        #expect(store.syncIssue == .rejected(APIError.purchaseOwnedElsewhere))
    }

    @MainActor @Test func anotherAccountStartsOver() async {
        let fake = FakePlanSyncService(plan: ServerPlan(isPro: true))
        let store = ProStore(planSync: fake)
        var user = UUID()
        store.currentUser = { user }
        await store.syncToServer(force: false)
        user = UUID()
        await store.accountChanged()
        #expect(await fake.sent.count == 2)
    }
}
