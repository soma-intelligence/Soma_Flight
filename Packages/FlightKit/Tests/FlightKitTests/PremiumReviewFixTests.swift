import Foundation
import Testing
@testable import FlightKit

/// The submission blockers of the 2026-12-06 premium review and the 2026-12-07 recheck and Pro audit (FL-31).
@Suite struct PremiumReviewFixTests {
    // MARK: S4, Pro on the device that the account has not got

    @MainActor @Test func aFailedSyncWithProOnTheDeviceIsKept() async {
        let fake = FakePlanSyncService()
        await fake.setNextError(.offline)
        let store = ProStore.preview(access: .lifetime, planSync: fake)
        store.currentUser = { UUID() }
        await store.syncToServer(force: true)
        #expect(store.syncFailed)
        #expect(store.syncIssue == nil)
        #expect(store.proNotOnAccount)
        #expect(ProSettingsSection.footer(store) == ProSettingsSection.notSyncedFooter)
    }

    @MainActor @Test func theNextSyncClearsIt() async {
        // A preview store sends no signed transactions, so the fake answers with the account's plan.
        let fake = FakePlanSyncService(plan: ServerPlan(isPro: true))
        await fake.setNextError(.providerUnavailable)
        let store = ProStore.preview(access: .lifetime, planSync: fake)
        let user = UUID()
        store.currentUser = { user }
        await store.syncToServer(force: true)
        await store.syncToServer(force: true)
        #expect(!store.syncFailed)
        #expect(!store.proNotOnAccount)
        #expect(store.serverPlan?.isPro == true)
        #expect(ProSettingsSection.footer(store) == nil)
    }

    @MainActor @Test func aFreeDeviceHasNothingToSync() async {
        let fake = FakePlanSyncService()
        await fake.setNextError(.offline)
        let store = ProStore.preview(access: .free, planSync: fake)
        store.currentUser = { UUID() }
        await store.syncToServer(force: true)
        #expect(!store.proNotOnAccount)
        #expect(ProSettingsSection.footer(store) == nil)
    }

    @MainActor @Test func signingOutForgetsTheFailure() async {
        let fake = FakePlanSyncService()
        await fake.setNextError(.offline)
        let store = ProStore.preview(access: .lifetime, planSync: fake)
        var user: UUID? = UUID()
        store.currentUser = { user }
        await store.syncToServer(force: true)
        user = nil
        await store.accountChanged()
        #expect(!store.syncFailed)
    }

    // MARK: S3, the account's Pro hides the buy button

    @MainActor @Test func proOnTheAccountCountsAsPro() async {
        let store = ProStore.preview(access: .free, planSync: FakePlanSyncService(plan: ServerPlan(isPro: true)))
        let user = UUID()
        store.currentUser = { user }
        await store.syncToServer(force: true)
        #expect(!store.access.isPro)
        #expect(store.isPro)
    }

    // MARK: F4, the review account's password has its own words

    @MainActor @Test func passwordFailureSaysPasswordNotLink() {
        #expect(SignInView.passwordFailedMessage.contains("password"))
        #expect(!SignInView.passwordFailedMessage.contains("link"))
    }

    // MARK: F14, only a refused password blames the password

    @MainActor @Test func onlyUnauthorizedIsAPasswordFailure() {
        #expect(SignInView.passwordState(after: .unauthorized))
        for e: APIError in [.offline, .rateLimited, .providerUnavailable] {
            #expect(!SignInView.passwordState(after: e))
        }
    }

    // MARK: B20, retyping clears the failure

    @MainActor @Test func clearErrorDropsTheBanner() async {
        let auth = FakeAuthService()
        let session = SessionStore(auth: auth)
        await auth.setNextError(.unauthorized)
        await session.signInWithGoogle()
        #expect(session.error == .unauthorized)
        session.clearError()
        #expect(session.error == nil)
    }

    // MARK: S14, S15, S16, one answer to the follow limit

    /// Without a paywall (Pro is off in the first release) the limit shows its words alone: a Retry would
    /// only hit the limit again.
    @MainActor @Test func limitWithoutAPaywallHasNoPill() {
        if ErrorBanner.limitAction(showPaywall: nil) != nil { Issue.record("no pill without a paywall") }
        guard case .upgrade? = ErrorBanner.limitAction(showPaywall: {}) else {
            Issue.record("a paywall gives Upgrade")
            return
        }
    }

    @MainActor @Test func freeEverywhereMeansUpgrade() {
        let store = ProStore.preview(access: .free)
        #expect(store.planLimitFix == .upgrade)
        #expect(store.planLimitMessage == nil)
    }

    @MainActor @Test func proOnTheDeviceOnlyMeansSync() async {
        let fake = FakePlanSyncService()
        await fake.setNextError(.offline)
        let store = ProStore.preview(access: .lifetime, planSync: fake)
        store.currentUser = { UUID() }
        await store.syncToServer(force: true)
        #expect(store.planLimitFix == .sync)
        #expect(store.planLimitMessage == PlanLimitCopy.notSynced)
    }

    @MainActor @Test func aPurchaseOwnedElsewhereNeverRetries() async {
        let fake = FakePlanSyncService()
        await fake.setNextError(.rejected(APIError.purchaseOwnedElsewhere))
        let store = ProStore.preview(access: .lifetime, planSync: fake)
        store.currentUser = { UUID() }
        await store.syncToServer(force: true)
        #expect(store.planLimitFix == .ownedElsewhere(APIError.purchaseOwnedElsewhere))
        #expect(store.planLimitMessage == APIError.purchaseOwnedElsewhere)
        #expect(!APIError.purchaseOwnedElsewhere.contains("stays on this device"))
    }

    @MainActor @Test func aFailedLimitSyncSaysSoThenASuccessFollows() async {
        let fake = FakePlanSyncService(plan: ServerPlan(isPro: true))
        let store = ProStore.preview(access: .lifetime, planSync: fake)
        let user = UUID()
        store.currentUser = { user }
        await fake.setNextError(.offline)
        #expect(await store.syncForPlanLimit() == false)
        #expect(store.planLimitSyncFailed)
        #expect(store.planLimitMessage == PlanLimitCopy.stillNotSynced)
        #expect(!store.syncingForPlanLimit)
        #expect(await store.syncForPlanLimit())
        #expect(!store.planLimitSyncFailed)
        #expect(store.planLimitFix == .retry)
        #expect(store.planLimitMessage == PlanLimitCopy.nowPro)
    }

    // MARK: P-05, deleting the account warns a subscriber

    @MainActor @Test func deletionWarnsOnlyARenewingSubscription() {
        let end = Date(timeIntervalSince1970: 2_000_000_000)
        let renewing = ProAccess.subscription(.annual, until: end, willRenew: true, inGracePeriod: false)
        let canceled = ProAccess.subscription(.annual, until: end, willRenew: false, inGracePeriod: false)
        #expect(SettingsView.renews(renewing))
        #expect(SettingsView.deleteMessage(renewing).hasPrefix(SettingsView.deleteSubscriptionNote))
        #expect(!SettingsView.renews(canceled))
        #expect(!SettingsView.renews(.lifetime))
        #expect(!SettingsView.renews(nil))
        #expect(SettingsView.deleteMessage(.lifetime) == SettingsView.deleteMessage)
    }

    // MARK: B1, a provider sign-in in flight

    @MainActor @Test func providerSignInEndsBusyOnSuccessAndFailure() async {
        let auth = FakeAuthService()
        let session = SessionStore(auth: auth)
        await session.signInWithGoogle()
        #expect(session.signingIn == nil)
        await auth.setNextError(.offline)
        await session.signInWithApple(idToken: "t", nonce: "n")
        #expect(session.signingIn == nil)
        #expect(session.error == .offline)
    }
}
