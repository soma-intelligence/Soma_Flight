import Foundation
import Testing
@testable import FlightKit

@MainActor @Suite struct OnboardingAnswersTests {
    @Test func postscriptPicksTheFirstAnswerWithSomethingToSay() {
        let a = OnboardingAnswers(defaults: nil)
        #expect(a.postscript == "Write back anytime, even one line.")
        a.seat = .aisle
        #expect(a.postscript.hasPrefix("Aisle, noted."))
        a.follows = [.family]
        #expect(a.postscript.hasPrefix("When family flies"))
        a.seat = .window
        #expect(a.postscript.hasPrefix("Window seat, noted."))
        a.favourites = ["A350"]
        #expect(a.postscript.hasPrefix("AF 84 is an A350 today."))
    }

    @Test func answerCountAndFreeFlights() {
        let a = OnboardingAnswers(defaults: nil)
        #expect(a.answerCount == 0)
        a.firstName = "  alex "
        a.frequency = .everyMonth
        a.homeAirport = "KSFO"
        a.followed = true
        a.follows = [.trips, .family]
        a.seat = .window
        a.favourites = ["A350"]
        a.alerts = [.gates, .landing]
        #expect(a.name == "Alex")
        #expect(a.answerCount == 10)
        #expect(a.freeFlightsUsed == 3)
        a.follows = [.trips]
        #expect(a.freeFlightsUsed == 1)
    }

    @Test func alertsTurnTheirCategoriesOnAndTheOthersOff() {
        let p = NotificationPreferences.allOn.applying([.gates, .landing])
        #expect(p.gates && p.takeoffLanding)
        #expect(!p.delays && !p.boarding)
        #expect(p.baggage && p.cancellations)
    }

    @Test func answersSurviveARelaunch() throws {
        let suite = "onboarding-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let a = OnboardingAnswers(defaults: defaults)
        a.homeAirport = "KSFO"
        a.alerts = [.delays]
        a.proDismissed = true
        let b = OnboardingAnswers(defaults: defaults)
        #expect(b.homeAirport == "KSFO")
        #expect(b.alerts == [.delays])
        #expect(b.proDismissed)
        b.reset()
        #expect(OnboardingAnswers(defaults: defaults).homeAirport == nil)
    }
}
