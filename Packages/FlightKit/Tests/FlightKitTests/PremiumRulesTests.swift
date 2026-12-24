import Foundation
import SwiftUI
import Testing
@testable import FlightKit

// FL-30, the premium app rules pass (2026-12-06): undo over confirm, haptics by weight, a way to
// support under errors on our side, sign-in failures in sign-in words.

@MainActor private func eventually(_ cond: () -> Bool) async {
    for _ in 0..<1500 where !cond() { try? await Task.sleep(for: .milliseconds(10)) }
}

@MainActor @Suite struct PremiumRulesTests {
    private static func home(window: Duration) async throws -> HomeModel {
        var env = try await AppEnvironment.fake()
        env.fixedConnectivity = true
        let home = HomeModel(env: env)
        home.toastSleep = { _ in try await Task.sleep(for: window) }
        await home.passport.load()
        return home
    }

    @Test func aPassportDeleteHidesAtOnceAndUndoBringsItBack() async throws {
        let home = try await Self.home(window: .seconds(30))
        let f = try #require(home.passport.allFlights.first)
        home.deletePastFlightWithUndo(f)
        #expect(!home.passport.allFlights.contains { $0.id == f.id })
        #expect(home.isDeletePending(f.id))
        #expect(home.toast?.hasPrefix("Deleted") == true)
        #expect(home.toastAction?.title == "Undo")
        home.runToastAction()
        await eventually { home.passport.allFlights.contains { $0.id == f.id } }
        #expect(home.passport.allFlights.contains { $0.id == f.id })
        #expect(!home.isDeletePending(f.id))
    }

    @Test func aPassportDeleteReachesTheServerOnceTheWindowEnds() async throws {
        let home = try await Self.home(window: .milliseconds(40))
        let f = try #require(home.passport.allFlights.first)
        home.deletePastFlightWithUndo(f)
        home.deletePastFlightWithUndo(f) // a second tap while one waits does nothing
        await eventually { !home.isDeletePending(f.id) && home.passport.flight(f.id) == nil }
        #expect(home.passport.flight(f.id) == nil)
        #expect(!home.passport.hidden.contains(f.id))
    }

    /// FL-33, S1: a followed flight that landed but is not archived yet shows in the Passport; deleting it
    /// there unfollows it with Undo instead of doing nothing.
    @Test func aLandedRowDeletesByUnfollowingWithUndo() async throws {
        let home = try await Self.home(window: .seconds(30))
        await home.myFlights.load()
        home.passport.showLanded(home.myFlights.flights, now: .distantFuture)
        let f = try #require(home.passport.allFlights.first { home.passport.flight($0.id) == nil })
        home.deletePastFlightWithUndo(f)
        #expect(!home.passport.allFlights.contains { $0.id == f.id })
        #expect(home.isUnfollowPending(f.id))
        #expect(home.toast?.hasPrefix("Deleted") == true)
        #expect(home.toastAction?.title == "Undo")
        home.runToastAction()
        await eventually { home.passport.allFlights.contains { $0.id == f.id } }
        #expect(home.passport.allFlights.contains { $0.id == f.id })
        #expect(home.myFlights.flights.contains { $0.id == f.id })
    }

    /// FL-33, S2: going to the background sends the waiting delete, so its Undo toast closes with it.
    @Test func backgroundCommitClosesTheUndoToast() async throws {
        let home = try await Self.home(window: .seconds(30))
        let f = try #require(home.passport.allFlights.first)
        home.deletePastFlightWithUndo(f)
        #expect(home.toastAction?.title == "Undo")
        await home.commitPendingUnfollows()
        #expect(home.toast == nil)
        #expect(home.toastAction == nil)
        #expect(!home.isDeletePending(f.id))
    }

    @Test func toastsPlayOneFeedbackByWeight() {
        let undo = ToastAction("Undo") {}
        #expect(ToastSlot.feedback(shown: nil, isError: false, action: nil) == nil)
        #expect(ToastSlot.feedback(shown: "Added UA 990", isError: false, action: nil) == Haptics.success)
        #expect(ToastSlot.feedback(shown: "Removed UA 990", isError: false, action: undo) == Haptics.destructive)
        #expect(ToastSlot.feedback(shown: "Couldn't remove UA 990", isError: true, action: undo) == Haptics.error)
    }

    @Test func onlyErrorsOnOurSideOfferSupport() {
        #expect(APIError.providerUnavailable.offersSupport)
        #expect(APIError.decoding("x").offersSupport)
        #expect(APIError.localData.offersSupport)
        for e: APIError in [.offline, .notFound, .rateLimited, .planLimit, .unauthorized, .outOfWindow] {
            #expect(!e.offersSupport)
        }
    }

    /// App Store rule 1.2: a friend can be reported, and the mail says which account.
    @Test func aReportNamesTheAccount() {
        let id = UUID(uuidString: "A3A3A3A3-0000-0000-0000-000000000001")!
        let url = SupportContact.mailURL(subject: SupportContact.reportSubject(friend: id)).absoluteString
        #expect(url.hasPrefix("mailto:support@somalabs.me?subject=Soma%20Flight%20report"))
        #expect(url.contains("a3a3a3a3-0000-0000-0000-000000000001"))
    }

    @Test func supportMailCarriesTheProblem() {
        let url = SupportContact.mailURL(subject: SupportContact.subject(for: "Flight data is down"))
        #expect(url.absoluteString == "mailto:support@somalabs.me?subject=Soma%20Flight%20problem%3A%20Flight%20data%20is%20down")
    }

    @Test func signInFailuresSayWhatToCheck() {
        #expect(SignInView.failureMessage(.offline).contains("Wi-Fi"))
        #expect(SignInView.failureMessage(.providerUnavailable) == "We can't reach Soma Flight right now. Try again in a moment.")
        #expect(SignInView.emailFailedMessage(online: false).hasPrefix("No connection"))
        #expect(SignInView.emailFailedMessage(online: true).contains("Check the address"))
    }
}
