import Foundation

public enum TimeStyle: Sendable, Hashable {
    case h24, h12
}

/// Wall-clock time in `tz` with its abbreviation, e.g. `18:25 CDT`.
public func localTime(_ date: Date, in tz: TimeZone, style: TimeStyle) -> String {
    DateFormatters.string(date, style == .h24 ? "HH:mm zzz" : "h:mm a zzz", tz, locale: "en_US")
}
