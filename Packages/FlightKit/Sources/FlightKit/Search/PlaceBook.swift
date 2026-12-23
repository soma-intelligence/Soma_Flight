import Foundation

/// What travellers call a place when the airport list names it otherwise: a city in other languages
/// ("Londres", "Milano"), a nickname or a city code ("Roissy", "NYC"), an island, a region or a country
/// with its main airports ("Bali", "Japon"), and a place with no airport of its own ("Kyoto"). Bundled,
/// read once; nothing here comes from the network.
struct PlaceBook: Sendable {
    enum Kind: String, Sendable { case city, near, area, country }

    struct Place: Sendable {
        var kind: Kind
        /// The name shown; a country's ISO 3166 code.
        var name: String
        /// IATA codes, the main airport first.
        var codes: [String]
        /// Folded: every way of writing it but `name`.
        var aliases: [String]
    }

    var places: [Place] = []
    /// Folded nicknames by the airline's ICAO code ("swiss" for SWR).
    var airlines: [(icao: String, aliases: [String])] = []
    /// IATA codes, the most used first: they order rows that match equally well.
    var busy: [String] = []
    var carriers: [String] = []

    static let empty = PlaceBook()

    static func bundled() -> PlaceBook { shared }
    private static let shared: PlaceBook = {
        guard let url = Bundle.module.url(forResource: "places", withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            // Search still works without it, and quietly loses "Bali": say so while building the app.
            assertionFailure("places.tsv is not in the FlightKit bundle")
            return .empty
        }
        return PlaceBook(text)
    }()

    /// Lines of `kind`, name, codes separated by commas and aliases separated by bars, a tab between each.
    init(_ text: String) {
        for line in text.split(whereSeparator: \.isNewline) where !line.hasPrefix("#") {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 3 else { continue }
            let codes = f[2].split(separator: ",").map(String.init)
            let aliases = f.count > 3 ? f[3].split(separator: "|").map(String.init) : []
            switch f[0] {
            case "airline": airlines.append((f[1], aliases))
            case "busy": busy = codes
            case "carriers": carriers = codes
            default:
                if let kind = Kind(rawValue: f[0]) { places.append(Place(kind: kind, name: f[1], codes: codes, aliases: aliases)) }
            }
        }
    }

    private init() {}

    /// The languages a country's name is read in, whatever the phone speaks.
    static let languages = ["en", "fr", "es", "de", "it", "pt", "nl"]

    /// Every folded name of a country, in those languages and the device's.
    static func countryNames(_ code: String, locales: [Locale]) -> [String] {
        var names: [String] = []
        for l in locales {
            guard let name = l.localizedString(forRegionCode: code) else { continue }
            let folded = SearchText.fold(name)
            if !folded.isEmpty, folded != code.lowercased(), !names.contains(folded) { names.append(folded) }
        }
        return names
    }

    static func countryLocales(device: Locale = .current) -> [Locale] {
        var ids = languages
        if let own = device.language.languageCode?.identifier, !ids.contains(own) { ids.append(own) }
        return ids.map(Locale.init(identifier:))
    }
}

/// How a chip names the place it read.
public enum PlaceTitle: Sendable, Hashable {
    /// As the place book writes it: "Bali".
    case name(String)
    /// An ISO 3166 code, named in the app's language when shown.
    case country(String)
}
