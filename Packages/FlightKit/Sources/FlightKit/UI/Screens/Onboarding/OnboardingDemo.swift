import CoreLocation
import Foundation

/// The first live flight of the onboarding: AF 84, Paris CDG to San Francisco, from the app's own sample
/// flight (Resources/Fakes/followed.json) moved to today, the way the Debug fakes and the store screenshots
/// show it. Its plane sits where the times put it now; `progress(at:)` moves it on as the screen stays open.
struct OnboardingDemo {
    var flight: Flight
    var origin: Airport?
    var destination: Airport?

    static let ident = "AF84"
    static let shownIdent = "AF 84"

    static func load(lookup: (String) -> Airport?, now: Date = .now) -> OnboardingDemo? {
        let flights = FakeSeed.flights("followed", shift: FakeSeed.shift(now: now))
        guard let f = flights.first(where: { $0.ident == ident }) else { return nil }
        return OnboardingDemo(flight: f, origin: lookup(f.originIcao), destination: lookup(f.destinationIcao))
    }

    var from: CLLocationCoordinate2D {
        origin.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
            ?? CLLocationCoordinate2D(latitude: 49.0097, longitude: 2.5479)
    }

    var to: CLLocationCoordinate2D {
        destination.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
            ?? CLLocationCoordinate2D(latitude: 37.6213, longitude: -122.379)
    }

    var takeOff: Date { flight.actualOff ?? flight.actualOut ?? flight.estimatedOut ?? flight.scheduledOut ?? .now }
    var arrival: Date { flight.estimatedIn ?? flight.scheduledIn ?? .now }

    /// Share of the flight flown at `now`, 0 to 0.999.
    func progress(at now: Date) -> Double {
        let total = arrival.timeIntervalSince(takeOff)
        guard total > 0 else { return 0 }
        return min(0.999, max(0, now.timeIntervalSince(takeOff) / total))
    }

    /// Minutes left in the air at `now`.
    func minutesLeft(at now: Date) -> Int { max(0, Int(arrival.timeIntervalSince(now) / 60)) }

    /// The great circle from CDG to SFO, as the globe draws it.
    var path: [CLLocationCoordinate2D] { greatCircle(from: from, to: to, segments: 96) }

    /// Where the plane is on the great circle at `progress`.
    func position(at progress: Double) -> CLLocationCoordinate2D {
        let p = path
        guard p.count > 1 else { return from }
        let x = progress * Double(p.count - 1)
        let i = min(p.count - 2, Int(x)), t = x - Double(i)
        return CLLocationCoordinate2D(latitude: p[i].latitude + (p[i + 1].latitude - p[i].latitude) * t,
                                      longitude: p[i].longitude + (p[i + 1].longitude - p[i].longitude) * t)
    }

    /// The part flown at `progress` as short pieces of the great circle. A piece never changes once the plane is
    /// past it, so the map only adds new ones; the last, up to the plane itself, comes once it is `parked`.
    func flown(at progress: Double, parked: Bool) -> [[CLLocationCoordinate2D]] {
        let p = path, x = min(max(progress, 0), 1) * Double(p.count - 1), done = Int(x)
        var pieces = (0..<done).map { [p[$0], p[$0 + 1]] }
        if parked, x > Double(done) { pieces.append([p[done], position(at: progress)]) }
        return pieces
    }

    /// The plane's heading at `progress`, in degrees from north.
    func heading(at progress: Double) -> Double {
        let a = position(at: max(0, progress - 0.01)), b = position(at: min(1, progress + 0.01))
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let la = a.latitude * .pi / 180, lb = b.latitude * .pi / 180
        let y = sin(dLon) * cos(lb), x = cos(la) * sin(lb) - sin(la) * cos(lb) * cos(dLon)
        return atan2(y, x) * 180 / .pi
    }

    /// Where the plane is, in words for the founder's note (by longitude on this route).
    func whereNow(at now: Date) -> String {
        let lon = position(at: progress(at: now)).longitude
        if lon > -55 { return "over the Atlantic" }
        if lon > -118 { return "somewhere over Canada" }
        return "on its way down into SFO"
    }
}

/// Hands the onboarding's answers to the account once someone is signed in (or to the fakes): the first
/// name to the profile, the alerts to the notification preferences, the home airport to the favourite
/// airports, and AF 84 to My Flights through the same follow call as Search. Each part is best effort: a
/// failure leaves the user's settings as they were, and Settings can change them later.
@MainActor
enum OnboardingApply {
    static func run(_ answers: OnboardingAnswers, home: HomeModel, now: Date = .now) async {
        guard !answers.applied, !home.env.requiresSignIn || home.owner != nil else { return }
        answers.applied = true
        if let code = answers.homeAirport, !home.airportsList.favorites.contains(code) {
            home.airportsList.favorites.toggle(code)
        }
        await home.prepareProfile()
        if home.profile.gate == .show, !answers.name.isEmpty {
            _ = await home.profile.save(firstName: answers.name, lastName: home.profile.draft.lastName, photo: .keep,
                                        finishOnboarding: true)
        }
        if !answers.alerts.isEmpty {
            let settings = home.notificationSettings
            await settings.load()
            let want = settings.preferences.applying(answers.alerts)
            for c in [NotificationPreferences.Category.gates, .delays, .boarding, .takeoffLanding]
            where settings.preferences[keyPath: c.keyPath] != want[keyPath: c.keyPath] {
                await settings.set(c, want[keyPath: c.keyPath])
            }
        }
        if answers.followed { await follow(home: home, now: now) }
    }

    /// AF 84 today through the flight service, followed with alerts on, unless My Flights has it already.
    private static func follow(home: HomeModel, now: Date) async {
        guard let found = try? await home.env.flights.lookup(.ident(OnboardingDemo.ident, date: now)),
              let flight = found.first(where: { $0.status == .enRoute || $0.status == .departed }) ?? found.first
        else { return }
        if home.myFlights.contains(flight.id) { return }
        do {
            try await home.env.flights.follow(flight.id, notify: true)
            await home.didFollow(flight)
        } catch {}
    }
}
