import Foundation
import Synchronization

/// Date formatters by pattern, zone and locale, each made once: making one costs more than thirty times what
/// using it does, and rows ask for their day and hours on every render.
enum DateFormatters {
    private struct Key: Hashable {
        var format: String
        var zone: String
        var locale: String
    }

    private static let held = Mutex<[Key: DateFormatter]>([:])

    /// Never changed once made, so it is safe to share between threads.
    static func formatter(_ format: String, _ zone: TimeZone, locale: String = "en_US_POSIX") -> DateFormatter {
        let key = Key(format: format, zone: zone.identifier, locale: locale)
        return held.withLock { held in
            if let f = held[key] { return f }
            let f = DateFormatter()
            f.locale = Locale(identifier: locale)
            f.timeZone = zone
            f.dateFormat = format
            held[key] = f
            return f
        }
    }

    static func string(_ date: Date, _ format: String, _ zone: TimeZone, locale: String = "en_US_POSIX") -> String {
        formatter(format, zone, locale: locale).string(from: date)
    }
}
