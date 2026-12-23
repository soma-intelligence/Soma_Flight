import Foundation

/// Who a flight's data came from, read from its provider id: the backend's other sources write
/// `<source>:<ident>:<origin>:<day>` (supabase/functions/_shared/providers), AeroAPI its own ids.
enum FlightSource {
    private static let others: Set<Substring> = ["free", "avinor", "aerodatabox", "aviationstack", "flightlabs"]

    private static func prefix(_ flight: Flight) -> Substring? {
        flight.providerId.split(separator: ":", maxSplits: 1).first.flatMap { others.contains($0) ? $0 : nil }
    }

    /// The name shown beside "Updated 4 min. ago"; nil for a flight that did not come from FlightAware.
    static func name(_ flight: Flight) -> String? {
        prefix(flight) == nil ? "FlightAware" : nil
    }

    /// True when Avinor feeds this flight. "free" asks Avinor about every flight that touches Norway
    /// (ICAO codes in EN), and the id does not say which source answered last.
    static func creditsAvinor(_ flight: Flight) -> Bool {
        switch prefix(flight) {
        case "avinor": true
        case "free": flight.originIcao.hasPrefix("EN") || flight.destinationIcao.hasPrefix("EN")
        default: false
        }
    }
}
