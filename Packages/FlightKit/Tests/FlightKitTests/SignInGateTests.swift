import Foundation
import Testing
@testable import FlightKit

@MainActor private func eventually(_ cond: () -> Bool) async {
    for _ in 0..<1500 where !cond() { try? await Task.sleep(for: .milliseconds(10)) }
}

/// Task 9: the shells show Sign In while the backend needs an account, and the sign-in calls the
/// session store makes.
@Suite @MainActor struct SignInGateTests {
    private func home(requiresSignIn: Bool) async throws -> HomeModel {
        var env = try await AppEnvironment.fake()
        env.requiresSignIn = requiresSignIn
        return HomeModel(env: env)
    }

    @Test func fakesNeverAskToSignIn() async throws {
        let home = try await home(requiresSignIn: false)
        #expect(!home.awaitingSession)
        await home.start()
        await eventually { home.session.isResolved }
        #expect(home.session.session == nil)
        #expect(!home.needsSignIn)
    }

    @Test func theBackendAsksToSignInOnceTheSessionIsKnown() async throws {
        let home = try await home(requiresSignIn: true)
        #expect(home.awaitingSession)
        #expect(!home.needsSignIn)
        home.session.startIfNeeded()
        await eventually { home.session.isResolved }
        #expect(home.needsSignIn)
        #expect(await home.session.signInWithEmail("a@example.com"))
        await eventually { home.session.session != nil }
        #expect(!home.needsSignIn)
    }

    /// The home first appears after a sign-in it did not see: `start()` builds the stores for that account.
    @Test func startRebuildsStoresForTheAccountSignedInBehindSignIn() async throws {
        let home = try await home(requiresSignIn: true)
        let before = home.myFlights
        home.session.startIfNeeded()
        await eventually { home.session.isResolved }
        try await home.env.auth.signInWithApple(idToken: "t", nonce: "n")
        await eventually { home.owner != nil }
        await home.start()
        #expect(home.myFlights !== before)
        let rebuilt = home.myFlights
        await home.start()
        #expect(home.myFlights === rebuilt)
    }

    /// First release: a switch is on only when the build says YES, so a forgotten one never sells Pro or
    /// offers a sign-in link that cannot go out.
    @Test func buildSwitchesAreOffUnlessYes() {
        #expect(AppEnvironment.isOn("YES") && AppEnvironment.isOn("yes"))
        for raw in ["NO", "", "$(PRO_ENABLED)", nil] as [String?] { #expect(!AppEnvironment.isOn(raw)) }
    }

    @Test func proNotForSaleLeavesNoStore() async throws {
        var env = try await AppEnvironment.fake()
        #expect(env.makeProStore() != nil)
        env.proForSale = false
        #expect(env.makeProStore() == nil)
    }

    /// With Sign in with Apple as the only way in, no message sends the traveller to an email form that is
    /// not there.
    @Test func appleOnlyWordsNameNoOtherWay() {
        #expect(SignInView.failureMessage(.unauthorized, otherWays: false) == "That sign-in didn't go through. Try again.")
        #expect(SignInView.appleFailedMessage(email: false) == "Sign in with Apple didn't work. Try again in a moment.")
        #expect(SignInView.appleFailedMessage(email: true).contains("email"))
    }

    /// App Review has no mailbox for a link and the first release shows no email form: its own link opens
    /// the password form, and no other link does.
    @Test func reviewLinkIsItsOwn() {
        #expect(FlightLink.isReviewSignIn(FlightLink.reviewSignInURL))
        #expect(FlightLink.reviewSignInURL.absoluteString == "somaflight://review")
        for url in [FlightLink.passportURL, FlightLink.avinorURL, URL(string: "somaflight://auth-callback")!] {
            #expect(!FlightLink.isReviewSignIn(url))
        }
        #expect(FlightLink.flightID(from: FlightLink.reviewSignInURL) == nil)
        #expect(!FlightLink.isPassport(FlightLink.reviewSignInURL))
    }

    @Test func signInFailuresLandOnTheSession() async throws {
        let auth = FakeAuthService()
        let store = SessionStore(auth: auth)
        await auth.setNextError(.rateLimited)
        #expect(await store.signInWithEmail("a@example.com") == false)
        #expect(store.error == .rateLimited)
        await auth.setNextError(.unauthorized)
        await store.signInWithApple(idToken: "t", nonce: "n")
        #expect(store.error == .unauthorized)
        await store.handle(url: URL(string: "somaflight://auth-callback?code=x")!)
        #expect(store.error == .unauthorized)
    }

    @Test func fakesLaunchWithoutABackend() async throws {
        let env = try await AppEnvironment.forLaunch(arguments: ["app", "-useFakes"])
        #expect(!env.requiresSignIn)
        #expect(env.flights is FakeFlightService)
    }
}
