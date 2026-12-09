import Foundation
import StoreKit

/// The paywall's words built from what the App Store says (prices, periods, the free trial). Pure on plain
/// values so they are tested without StoreKit; every price comes from `Product.displayPrice` or the
/// product's own `priceFormatStyle`, never from the app.
public enum PaywallCopy {
    /// A subscription period's unit, as StoreKit gives it.
    public enum Unit: Sendable, Equatable { case day, week, month, year }

    /// "$34.99 per year", "$3.99 per month", "$9.99 every 3 months".
    public static func pricePer(_ price: String, unit: Unit, value: Int) -> String {
        guard value == 1 else {
            return String(localized: "\(price) every \(duration(unit: unit, value: value))", bundle: .main)
        }
        return switch unit {
        case .day: String(localized: "\(price) per day", bundle: .main)
        case .week: String(localized: "\(price) per week", bundle: .main)
        case .month: String(localized: "\(price) per month", bundle: .main)
        case .year: String(localized: "\(price) per year", bundle: .main)
        }
    }

    /// "1 week", "3 days", "1 month" in the user's language (Foundation's own words).
    public static func duration(unit: Unit, value: Int, locale: Locale = .current) -> String {
        var components = DateComponents()
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.maximumUnitCount = 1
        var calendar = Calendar.current
        calendar.locale = locale
        formatter.calendar = calendar
        switch unit {
        case .day: components.day = value; formatter.allowedUnits = [.day]
        case .week: components.weekOfMonth = value; formatter.allowedUnits = [.weekOfMonth]
        case .month: components.month = value; formatter.allowedUnits = [.month]
        case .year: components.year = value; formatter.allowedUnits = [.year]
        }
        return formatter.string(from: components) ?? "\(value)"
    }

    /// The annual card's badge and the button's footnote: "Free for 1 week".
    public static func freeFor(_ duration: String) -> String {
        String(localized: "Free for \(duration)", bundle: .main)
    }

    /// The renewal terms under the button, shown before every subscription purchase (App Review 3.1.2).
    public static let renewalTerms = "Renews automatically unless canceled at least 24 hours before the end of the period. Cancel anytime in Settings."

    /// The footnote under the button: what is charged, when, and how it renews.
    /// - Parameters:
    ///   - pricePer: "$34.99 per year" (`pricePer`), or the lifetime price alone.
    ///   - trial: the free trial's length ("1 week") when the user can take it, else nil.
    public static func disclosure(pricePer: String, trial: String?, subscription: Bool) -> String {
        guard subscription else {
            return String(localized: "One payment of \(pricePer). No subscription.", bundle: .main)
        }
        let terms = UIText.localized(renewalTerms)
        if let trial {
            return String(localized: "Free for \(trial), then \(pricePer).", bundle: .main) + " " + terms
        }
        return pricePer + ". " + terms
    }

    /// The line right above the buy button, what is charged and when: "Free for 1 week, then $34.99 per
    /// year", "$3.99 per month", "$149.99, one payment".
    public static func chargeLine(pricePer: String, trial: String?, subscription: Bool) -> String {
        guard subscription else { return String(localized: "\(pricePer), one payment", bundle: .main) }
        if let trial { return String(localized: "Free for \(trial), then \(pricePer)", bundle: .main) }
        return pricePer
    }

    /// Under the button: the renewal terms of a subscription (App Review 3.1.2), "No subscription." else.
    public static func terms(subscription: Bool) -> String {
        UIText.localized(subscription ? renewalTerms : "No subscription.")
    }

    /// The lifetime card's price: "$149.99 once".
    public static func once(_ price: String) -> String { String(localized: "\(price) once", bundle: .main) }

    /// The annual card's small figure under the billed amount: "$2.91 per month".
    public static func perMonth(_ price: String) -> String { String(localized: "\(price) per month", bundle: .main) }

    /// How much the annual plan saves over twelve monthly payments, in whole percent; nil under 5 %.
    public static func annualSaving(annual: Decimal, monthly: Decimal) -> Int? {
        guard monthly > 0, annual > 0 else { return nil }
        let yearOfMonths = monthly * 12
        guard annual < yearOfMonths else { return nil }
        let percent = NSDecimalNumber(decimal: (yearOfMonths - annual) / yearOfMonths * 100).doubleValue
        let whole = Int(percent.rounded(.down))
        return whole >= 5 ? whole : nil
    }

    /// The Pro row in Settings and the "You have Pro" page: what the user has and until when.
    public static func status(_ access: ProAccess, serverPlan: ServerPlan?) -> String {
        switch access {
        case .lifetime: return UIText.localized("Lifetime")
        case .subscription(_, let until, let willRenew, let inGrace):
            let day = until.formatted(date: .abbreviated, time: .omitted)
            if inGrace { return UIText.localized("Payment issue. Update your payment method in Settings.") }
            if willRenew == false { return String(localized: "Ends on \(day)", bundle: .main) }
            return String(localized: "Renews on \(day)", bundle: .main)
        case .free:
            guard serverPlan?.isPro == true else { return UIText.localized("Follow as many flights as you like") }
            return UIText.localized("On your account")
        }
    }
}

extension PaywallCopy.Unit {
    init(_ unit: Product.SubscriptionPeriod.Unit) {
        switch unit {
        case .day: self = .day
        case .week: self = .week
        case .month: self = .month
        case .year: self = .year
        @unknown default: self = .month
        }
    }
}

extension Product {
    /// "$34.99 per year" for a subscription, the price alone for the lifetime unlock.
    var pricePerPeriod: String {
        guard let period = subscription?.subscriptionPeriod else { return displayPrice }
        return PaywallCopy.pricePer(displayPrice, unit: .init(period.unit), value: period.value)
    }

    /// The free trial's length ("1 week") when the introductory offer is a free trial, else nil.
    var freeTrialLength: String? {
        guard let offer = subscription?.introductoryOffer, offer.paymentMode == .freeTrial else { return nil }
        return PaywallCopy.duration(unit: .init(offer.period.unit), value: offer.period.value)
    }

    /// The annual price spread over twelve months, in the product's own currency format ("$2.91").
    var monthlyEquivalent: String? {
        guard let period = subscription?.subscriptionPeriod, period.unit == .year, period.value == 1 else { return nil }
        var monthly = price / 12
        var rounded = Decimal()
        NSDecimalRound(&rounded, &monthly, 2, .down)
        return rounded.formatted(priceFormatStyle)
    }
}
