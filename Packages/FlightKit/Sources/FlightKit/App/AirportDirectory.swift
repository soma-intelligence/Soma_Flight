import Foundation

/// Every airport the app knows, by ICAO and by IATA, for the synchronous lookups the screens need
/// (far-end city names, local times, globe pins, search suggestions). Built once from the bundled reference list.
public struct AirportDirectory: Sendable {
    public let all: [Airport]
    private let byCode: [String: Airport]

    /// `formerCodes` maps an airport's old code (an OurAirports ident the backend once keyed it by) to its
    /// current ICAO code, so a code saved before the rename still finds the airport.
    public init(_ airports: [Airport], formerCodes: [String: String] = [:]) {
        all = airports.sorted { $0.id < $1.id }
        var map: [String: Airport] = [:]
        for a in all {
            map[a.id.uppercased()] = a
            if let iata = a.iata, map[iata.uppercased()] == nil { map[iata.uppercased()] = a }
        }
        for (old, current) in formerCodes where map[old.uppercased()] == nil {
            if let a = map[current.uppercased()] { map[old.uppercased()] = a }
        }
        byCode = map
    }

    /// The bundled list: every airport the backend seeds (Resources/Reference/airports.tsv, 3,975 of them,
    /// built by `Scripts/build_airport_directory.py` from the seed migration). Read once per process.
    public static func bundled() -> AirportDirectory { shared }

    private static let shared = loadBundled()

    /// Reads and indexes the bundled list again; `bundled()` keeps the one the app uses.
    static func loadBundled() -> AirportDirectory {
        let rows = rows(readBundled())
        return AirportDirectory(airports(rows), formerCodes: formerCodes(rows))
    }

    /// One line per airport, tab separated: ICAO, IATA, name, city, country, lat, lon, time zone, then an
    /// optional former code. An empty field is a missing value; a line the app cannot read is left out.
    static func parse(_ text: String) -> [Airport] { airports(rows(text)) }

    /// Former code to current ICAO code, from the optional ninth field ("SPIM" to "SPJC").
    static func formerCodes(_ text: String) -> [String: String] { formerCodes(rows(text)) }

    /// The fields of each line, cut on bytes: every launch reads the 3,975 lines before the home shows, and
    /// cutting on characters, once per question asked of them, took several times longer.
    private static func rows(_ text: String) -> [[Substring.UTF8View]] {
        text.utf8.split { $0 == 0x0A || $0 == 0x0D }.map { $0.split(separator: 0x09, omittingEmptySubsequences: false) }
    }

    private static func airports(_ rows: [[Substring.UTF8View]]) -> [Airport] {
        rows.compactMap { row in
            guard row.count >= 8, row[0].count == 4 else { return nil }
            func field(_ i: Int) -> String { String(Substring(row[i])) }
            guard let lat = Double(Substring(row[5])), let lon = Double(Substring(row[6])) else { return nil }
            let iata = field(1), name = field(2), city = field(3)
            return Airport(id: field(0), iata: iata.isEmpty ? nil : iata, name: name, city: city.isEmpty ? name : city,
                           country: field(4), lat: lat, lon: lon, tz: field(7))
        }
    }

    private static func formerCodes(_ rows: [[Substring.UTF8View]]) -> [String: String] {
        var out: [String: String] = [:]
        for row in rows where row.count >= 9 && row[0].count == 4 && row[8].count == 4 {
            out[String(Substring(row[8])).uppercased()] = String(Substring(row[0])).uppercased()
        }
        return out
    }

    private static func readBundled() -> String {
        guard let url = Bundle.module.url(forResource: "airports", withExtension: "tsv", subdirectory: "Reference")
                ?? Bundle.module.url(forResource: "airports", withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            fatalError("Missing reference list airports.tsv")
        }
        return text
    }

    /// Airport by ICAO or IATA code, any case.
    public func airport(_ code: String) -> Airport? {
        byCode[code.trimmingCharacters(in: .whitespaces).uppercased()]
    }

    /// The lookup closure the screens take.
    public var lookup: @Sendable (String) -> Airport? {
        let me = self
        return { me.airport($0) }
    }
}
