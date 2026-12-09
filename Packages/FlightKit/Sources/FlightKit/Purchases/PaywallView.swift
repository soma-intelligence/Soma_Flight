import StoreKit
import SwiftUI

public extension View {
    /// Presents the Soma Flight Pro paywall over this view when a view below calls `\.showPaywall` (the
    /// follow limit's Upgrade, Settings' Pro row). Needs a `ProStore` in the environment; without one the
    /// Upgrade buttons stay hidden. Each sheet that can show an Upgrade button hosts its own, since a sheet
    /// cannot present from under another one.
    func paywallHost() -> some View { modifier(PaywallHost()) }
}

private struct PaywallHost: ViewModifier {
    @Environment(ProStore.self) private var pro: ProStore?
    @State private var showing = false

    func body(content: Content) -> some View {
        let presented = $showing
        var open: (@MainActor @Sendable () -> Void)?
        if pro != nil { open = { @MainActor in presented.wrappedValue = true } }
        return content
            .environment(\.showPaywall, open)
            .sheet(isPresented: $showing) {
                if let pro { PaywallView(store: pro) }
            }
            #if DEBUG
            // Screenshot runs and the paywall UI test: `-sheet paywall` opens it once, over the first home.
            .task {
                guard pro != nil, !Self.openedForLaunch, UserDefaults.standard.string(forKey: "sheet") == "paywall" else { return }
                Self.openedForLaunch = true
                // After the home sheet has settled: a presentation started during its own is dropped.
                try? await Task.sleep(for: .seconds(1))
                showing = true
            }
            #endif
    }

    #if DEBUG
    @MainActor private static var openedForLaunch = false
    #endif
}

// Contract
// - Name: `PaywallView`, Soma Flight Pro (FL-30).
// - Use: from the follow limit's Upgrade and from Settings, through `paywallHost()`.
// - Hierarchy: the promise, four real benefits, the plan cards (annual picked first), one primary button
//   with the price terms under it, Restore Purchases, Terms of Use and Privacy Policy.
// - Prices: `Product.displayPrice` and the product's `priceFormatStyle` only; the trial only from the
//   annual product's introductory offer, when this Apple Account can take it.
// - States: loading (placeholders), failed (Try Again), purchasing (spinner), pending (Ask to Buy note),
//   failed purchase (message), success (the button turns into a check, success haptic, then closes),
//   already Pro (what the user has, Manage Subscription).
// - Layout: one column, at most `maxWidth` wide and centred (iPad, Mac); Dynamic Type grows every line.
// - Honesty (FL-32, after Cal AI's removal in April 2026): the billed amount is the main number on every
//   plan, a per-month figure only small and grey under the annual one, never a per-week price; the line
//   right above the button says what is charged and when; the renewal terms stay under it; no countdown,
//   crossed-out price, pre-ticked trial or offer after a decline. `.onboarding` adds Not Now, which goes
//   straight to the app, and the flow never shows the paywall again.

/// The Soma Flight Pro paywall.
public struct PaywallView: View {
    /// A sheet over the app (Close in the header), or a step of the first-run onboarding (no header, the
    /// free plan's meter, Not Now under the button; `onClose` runs on Not Now and after a purchase).
    public enum Style {
        case sheet
        case onboarding(freeFlightsUsed: Int, onClose: () -> Void)
    }

    var store: ProStore
    var style: Style = .sheet
    /// How long the check stays on the button before the sheet closes.
    var successDelay: Duration = .seconds(1.2)

    @State private var selected: ProProduct = .annual
    @State private var managing = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.purchase) private var purchaseAction
    @Environment(\.openURL) private var openURL
    @Environment(\.metricsScale) private var scale

    static let maxWidth: CGFloat = 520
    /// Apple's standard licence agreement, the Terms of Use of an app without its own.
    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    static let title = "Soma Flight Pro"

    public init(store: ProStore, style: Style = .sheet) { self.store = store; self.style = style }

    private var isOnboarding: Bool { if case .onboarding = style { return true } else { return false } }

    /// Closes the paywall: the sheet's dismiss, or the onboarding's next step.
    private func close() {
        if case .onboarding(_, let onClose) = style { onClose() } else { dismiss() }
    }

    public var body: some View {
        VStack(spacing: 0) {
            if !isOnboarding {
                SheetHeader(.modal(title: "", leading: .close { dismiss() }))
                    .scaledPadding(.top, 8)
                    .accessibilityIdentifier("paywall.header")
            }
            ScrollView {
                VStack(spacing: Theme.metric(Theme.Space.lg, scale)) {
                    hero
                    if store.access.isPro || (store.serverPlan?.isPro == true && store.purchaseState != .succeeded) {
                        ProOwnedCard(store: store, onManage: manage)
                    } else {
                        benefits
                        plans
                    }
                    footerLinks
                }
                .frame(maxWidth: Theme.metric(Self.maxWidth, scale))
                .frame(maxWidth: .infinity)
                .scaledPadding(.horizontal, Theme.gutter)
                .scaledPadding(.bottom, Theme.Space.lg)
            }
            // Pro on the account (bought with another Apple Account, granted by hand) hides the buy button
            // too, not only Pro on this device: a tap would charge a second subscription (S3).
            if !store.isPro || store.purchaseState == .succeeded {
                actionArea
            }
        }
        .background(Theme.background)
        .task {
            if store.catalog == .idle || store.catalog == .failed { await store.loadProducts() }
            if store.products[selected] == nil, let first = ProProduct.displayOrder.first(where: { store.products[$0] != nil }) {
                selected = first
            }
        }
        .onChange(of: selected) { store.resetPurchaseState() }
        .onDisappear { store.resetPurchaseState() }
        .onChange(of: store.purchaseState) { _, state in
            guard state == .succeeded else { return }
            announce(UIText.localized("Soma Flight Pro is on."))
            Task {
                try? await Task.sleep(for: successDelay)
                close()
            }
        }
        .sensoryFeedback(Haptics.success, trigger: store.purchaseState == .succeeded) { _, new in new }
        .sensoryFeedback(Haptics.error, trigger: failureMessage) { _, new in new != nil }
        #if os(iOS)
        .manageSubscriptionsSheet(isPresented: $managing)
        .presentationDetents([.large])
        #else
        .frame(minWidth: 460, idealWidth: 520, minHeight: 640, idealHeight: 760)
        #endif
    }

    // MARK: Hero and benefits

    private var hero: some View {
        VStack(spacing: Theme.metric(Theme.Space.sm, scale)) {
            ProMark(size: 72)
            Text(ui: Self.title)
                .scaledFont(30, weight: .bold, relativeTo: .largeTitle)
                .foregroundStyle(Theme.primary)
                .accessibilityAddTraits(.isHeader)
            if case .onboarding(let used, _) = style {
                FreeFlightsMeter(used: used)
            } else {
                Text("Follow every flight of every trip, all at once.")
                    .themeFont(.body)
                    .foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .scaledPadding(.top, isOnboarding ? 40 : 4)
    }

    private var benefits: some View {
        VStack(alignment: .leading, spacing: Theme.metric(Theme.Space.md, scale)) {
            BenefitRow(icon: "infinity", tint: SettingsStyle.blue, title: "Unlimited flights",
                       detail: "The free plan follows 3 flights at a time. Pro follows as many as you like.")
            BenefitRow(icon: "bell.badge.fill", tint: SettingsStyle.red, title: "Alerts for each one",
                       detail: "Gate changes, delays, cancellations and boarding, for every flight you follow.")
            BenefitRow(icon: "iphone.gen3", tint: SettingsStyle.green, title: "On your Lock Screen and Watch",
                       detail: "Live Activities, widgets and the Apple Watch keep up with all of them.")
            BenefitRow(icon: "hand.raised.fill", tint: SettingsStyle.indigo, title: "Still private",
                       detail: "No ads and no tracking. Pro keeps Soma Flight independent.")
        }
        .scaledPadding(.all, Theme.Space.md)
        .background(RoundedRectangle(cornerRadius: Theme.metric(Theme.cardRadius, scale), style: .continuous)
            .fill(Theme.card))
    }

    // MARK: Plans

    @ViewBuilder private var plans: some View {
        VStack(alignment: .leading, spacing: Theme.metric(Theme.Space.xs, scale)) {
            switch store.catalog {
            case .idle, .loading:
                ForEach(0..<3, id: \.self) { _ in PlanPlaceholder() }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("Loading prices"))
            case .failed:
                CatalogFailure { Task { await store.loadProducts() } }
            case .loaded:
                ForEach(ProProduct.displayOrder.filter { store.products[$0] != nil }, id: \.self) { plan in
                    if let product = store.products[plan] {
                        PlanCard(plan: plan, product: product, badge: badge(for: plan), price: price(for: plan, product),
                                 perMonth: plan == .annual ? product.monthlyEquivalent.map(PaywallCopy.perMonth) : nil,
                                 isSelected: selected == plan) {
                            selected = plan
                        }
                        .disabled(isBusy)
                    }
                }
            }
        }
        .sensoryFeedback(Haptics.select, trigger: selected)
    }

    private func badge(for plan: ProProduct) -> String? {
        switch plan {
        case .annual:
            if store.trialEligible, let trial = store.products[.annual]?.freeTrialLength { return PaywallCopy.freeFor(trial) }
            if let a = store.products[.annual]?.price, let m = store.products[.monthly]?.price,
               let saving = PaywallCopy.annualSaving(annual: a, monthly: m) {
                return String(localized: "Save \(saving)%", bundle: .main)
            }
            return nil
        case .monthly, .lifetime: return nil
        }
    }

    /// The billed amount, the card's main number: "$34.99 per year", "$3.99 per month", "$149.99 once".
    private func price(for plan: ProProduct, _ product: Product) -> String {
        plan.isSubscription ? product.pricePerPeriod : PaywallCopy.once(product.displayPrice)
    }

    // MARK: Action

    private var isBusy: Bool {
        if case .purchasing = store.purchaseState { return true }
        return store.restoreState == .restoring
    }

    private var failureMessage: String? {
        if case .failed(let message) = store.purchaseState { return message }
        if case .failed(let message) = store.restoreState { return message }
        return nil
    }

    private var selectedProduct: Product? { store.products[selected] }

    private var trialForSelection: String? {
        guard selected == .annual, store.trialEligible else { return nil }
        return selectedProduct?.freeTrialLength
    }

    private var buttonTitle: String {
        if trialForSelection != nil { return "Start Free Trial" }
        return selected.isSubscription ? "Subscribe" : "Buy Lifetime"
    }

    private var actionArea: some View {
        VStack(spacing: Theme.metric(Theme.Space.sm, scale)) {
            if let note = statusNote {
                StatusNote(text: note.text, isError: note.isError)
            }
            if let product = selectedProduct {
                // What gets charged and when, right above the button.
                Text(ui: PaywallCopy.chargeLine(pricePer: selected.isSubscription ? product.pricePerPeriod : product.displayPrice,
                                                trial: trialForSelection, subscription: selected.isSubscription))
                    .scaledFont(14, weight: .semibold)
                    .foregroundStyle(Theme.primary)
                    .multilineTextAlignment(.center)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.snappy, value: selected)
                    .accessibilityIdentifier("paywall.charge")
            }
            PrimaryPurchaseButton(title: buttonTitle, state: store.purchaseState,
                                  disabled: selectedProduct == nil || isBusy || !AppStore.canMakePayments) {
                buy()
            }
            .accessibilityIdentifier("paywall.buy")
            if isOnboarding {
                OnboardingLink(title: "Not Now") { close() }
                    .accessibilityIdentifier("paywall.notNow")
            }
            if selectedProduct != nil {
                Text(ui: PaywallCopy.terms(subscription: selected.isSubscription))
                    .themeFont(.axis)
                    .foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: Theme.metric(Self.maxWidth, scale))
        .frame(maxWidth: .infinity)
        .scaledPadding(.horizontal, Theme.gutter)
        .scaledPadding(.top, Theme.Space.sm)
        .scaledPadding(.bottom, Theme.Space.sm)
        .background(Rectangle().fill(Theme.background.shadow(.drop(color: .black.opacity(0.08), radius: 8, y: -2))).ignoresSafeArea())
    }

    private var statusNote: (text: String, isError: Bool)? {
        if !AppStore.canMakePayments { return (PurchaseCopy.notAllowed, false) }
        if let failureMessage { return (failureMessage, true) }
        if store.purchaseState == .pending { return (PurchaseCopy.pending, false) }
        switch store.restoreState {
        case .restored: return (PurchaseCopy.restored, false)
        case .nothingFound: return (PurchaseCopy.nothingFound, false)
        default: return nil
        }
    }

    private func buy() {
        let plan = selected
        let action = purchaseAction
        Task {
            await store.purchase(plan) { product, options in try await action(product, options: options) }
        }
    }

    private func manage() {
        #if os(iOS)
        managing = true
        #else
        openURL(URL(string: "https://apps.apple.com/account/subscriptions")!)
        #endif
    }

    // MARK: Links

    private var footerLinks: some View {
        VStack(spacing: Theme.metric(Theme.Space.xs, scale)) {
            Button {
                Task { await store.restore() }
            } label: {
                Text("Restore Purchases")
                    .frame(minHeight: Theme.metric(44, scale))
            }
            .loadingButton(isLoading: store.restoreState == .restoring, variant: .plain)
            .foregroundStyle(Theme.accentText)
            .disabled(isBusy)
            ViewThatFits {
                HStack(spacing: Theme.metric(Theme.Space.md, scale)) { legalLinks }
                VStack(spacing: Theme.metric(Theme.Space.xxs, scale)) { legalLinks }
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var legalLinks: some View {
        Link(destination: Self.termsURL) { Text("Terms of Use").frame(minHeight: 44) }
        Link(destination: SettingsView.privacyURL) { Text("Privacy Policy").frame(minHeight: 44) }
    }

    private func announce(_ text: String) {
        #if os(iOS)
        AccessibilityNotification.Announcement(text).post()
        #endif
    }
}

// MARK: - Parts

/// The Pro mark: a jet on the accent, in a rounded tile like the app's icon.
struct ProMark: View {
    var size: CGFloat
    @Environment(\.metricsScale) private var scale

    var body: some View {
        let side = Theme.metric(size, scale)
        RoundedRectangle(cornerRadius: side * 0.27, style: .continuous)
            .fill(LinearGradient(colors: [Color(light: 0x3D9BFF, dark: 0x3D9BFF), Theme.accent, SettingsStyle.indigo],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: side, height: side)
            .overlay {
                Image(systemName: "airplane")
                    .font(.system(size: side * 0.46, weight: .semibold))
                    .foregroundStyle(.white)
                    .rotationEffect(.degrees(-45))
            }
            .accessibilityHidden(true)
    }
}

private struct BenefitRow: View {
    var icon: String
    var tint: Color
    var title: LocalizedStringKey
    var detail: LocalizedStringKey
    @Environment(\.metricsScale) private var scale

    var body: some View {
        HStack(alignment: .top, spacing: Theme.metric(Theme.Space.sm, scale)) {
            let side = Theme.metric(SettingsStyle.iconSide, scale)
            Image(systemName: icon)
                .scaledFont(15, weight: .semibold)
                .foregroundStyle(.white)
                .frame(width: side, height: side)
                .background(RoundedRectangle(cornerRadius: side * 0.27, style: .continuous).fill(tint))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .themeFont(.sectionTitle)
                    .foregroundStyle(Theme.primary)
                Text(detail)
                    .themeFont(.label)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

/// One plan: a card with a radio mark, the plan's name, its price line and an optional badge.
private struct PlanCard: View {
    var plan: ProProduct
    var product: Product
    var badge: String?
    /// The billed amount, the main number.
    var price: String
    /// The annual plan's per-month figure, small and grey under the price ("$2.91 per month").
    var perMonth: String?
    var isSelected: Bool
    var onSelect: () -> Void
    @Environment(\.metricsScale) private var scale

    private var name: LocalizedStringKey {
        switch plan {
        case .annual: "Yearly"
        case .monthly: "Monthly"
        case .lifetime: "Lifetime"
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.metric(Theme.cardRadius, scale), style: .continuous)
        Button(action: onSelect) {
            HStack(spacing: Theme.metric(Theme.Space.sm, scale)) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .scaledFont(22, weight: .regular)
                    .foregroundStyle(isSelected ? Theme.accent : Theme.secondary)
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: Theme.metric(Theme.Space.xs, scale)) {
                        Text(name)
                            .themeFont(.sectionTitle)
                            .foregroundStyle(Theme.primary)
                        if let badge {
                            Text(ui: badge)
                                .scaledFont(12, weight: .semibold)
                                .foregroundStyle(.white)
                                .scaledPadding(.horizontal, 8)
                                .scaledPadding(.vertical, 3)
                                .background(Capsule().fill(Theme.accent))
                                .fixedSize()
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(ui: price)
                        .scaledFont(15, weight: .semibold)
                        .foregroundStyle(Theme.primary)
                        .monospacedDigit()
                    if let perMonth {
                        Text(ui: perMonth)
                            .scaledFont(11.5)
                            .foregroundStyle(Theme.secondary)
                            .monospacedDigit()
                    }
                }
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
            }
            .scaledPadding(.all, Theme.Space.md)
            .frame(minHeight: Theme.metric(64, scale))
            .background(shape.fill(Theme.card))
            .overlay(shape.strokeBorder(isSelected ? Theme.accent : Theme.separator.opacity(0.6),
                                        lineWidth: isSelected ? 2 : 1))
            .contentShape(shape)
        }
        .buttonStyle(CardPressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

private struct PlanPlaceholder: View {
    @Environment(\.metricsScale) private var scale

    var body: some View {
        RoundedRectangle(cornerRadius: Theme.metric(Theme.cardRadius, scale), style: .continuous)
            .fill(Theme.card)
            .frame(height: Theme.metric(64, scale))
            .overlay { ProgressView().controlSize(.small) }
    }
}

private struct CatalogFailure: View {
    var retry: () -> Void

    var body: some View {
        RefinedCard(padding: 14) {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .scaledFont(17, weight: .semibold)
                    .foregroundStyle(Theme.late)
                    .accessibilityHidden(true)
                Text("Couldn't load the prices from the App Store. Check your connection and try again.")
                    .scaledFont(15)
                    .foregroundStyle(Theme.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ErrorActionPill(.retry(retry))
            }
        }
        .accessibilityElement(children: .contain)
    }
}

private struct StatusNote: View {
    var text: String
    var isError: Bool

    var body: some View {
        Label {
            Text(ui: text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: isError ? "exclamationmark.circle.fill" : "info.circle.fill")
        }
        .scaledFont(13, weight: .medium)
        .foregroundStyle(isError ? Theme.veryLateText : Theme.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The paywall's one strong button: the accent capsule, a spinner while the App Store answers, then a check
/// in place of the words once the purchase went through.
private struct PrimaryPurchaseButton: View {
    var title: String
    var state: ProStore.PurchaseState
    var disabled: Bool
    var action: () -> Void
    @Environment(\.metricsScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var purchasing: Bool { if case .purchasing = state { return true } else { return false } }
    private var done: Bool { state == .succeeded }

    var body: some View {
        Button(action: action) {
            ZStack {
                if done {
                    Image(systemName: "checkmark")
                        .scaledFont(20, weight: .bold)
                        .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
                } else if purchasing {
                    ProgressView().tint(.white)
                } else {
                    Text(ui: title)
                        .scaledFont(17, weight: .semibold)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .transition(.opacity)
                }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(minHeight: Theme.metric(52, scale))
            .background(Capsule().fill(done ? Theme.onTime : Theme.accent))
            .contentShape(Capsule())
        }
        .buttonStyle(CardPressStyle(cornerRadius: 26))
        .disabled(disabled || done)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.35, bounce: 0.3), value: done)
        .accessibilityLabel(Text(ui: done ? "Soma Flight Pro is on." : title))
        .accessibilityValue(purchasing ? Text("In progress") : Text(verbatim: ""))
    }
}

/// Already Pro: what the user has, until when, and the way to manage the subscription.
private struct ProOwnedCard: View {
    var store: ProStore
    var onManage: () -> Void
    @Environment(\.metricsScale) private var scale

    var body: some View {
        VStack(spacing: Theme.metric(Theme.Space.sm, scale)) {
            Label {
                Text("You have Soma Flight Pro")
            } icon: {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.onTime)
            }
            .themeFont(.sectionTitle)
            .foregroundStyle(Theme.primary)
            Text(ui: PaywallCopy.status(store.access, serverPlan: store.serverPlan))
                .themeFont(.label)
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text("Follow as many flights as you like. Thank you for supporting Soma Flight.")
                .themeFont(.label)
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if store.access.subscribedProduct != nil {
                Button("Manage Subscription", action: onManage)
                    .loadingButton(isLoading: false, variant: .tinted)
                    .scaledPadding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .scaledPadding(.all, Theme.Space.md)
        .background(RoundedRectangle(cornerRadius: Theme.metric(Theme.cardRadius, scale), style: .continuous)
            .fill(Theme.card))
        .accessibilityElement(children: .contain)
    }
}

#if DEBUG
#Preview("Paywall, no StoreKit") {
    PaywallView(store: .preview())
        .preferredColorScheme(.dark)
}

#Preview("Paywall, lifetime") {
    PaywallView(store: .preview(access: .lifetime))
}
#endif

/// "1 of 3 free flights": how much of the free plan the onboarding's answers would use.
private struct FreeFlightsMeter: View {
    var used: Int

    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<3, id: \.self) { i in
                Capsule().fill(i < used ? Theme.onTime : Theme.pill).frame(width: 22, height: 6)
            }
            Text("\(used) of 3 free flights")
                .scaledFont(13, weight: .semibold)
                .foregroundStyle(Theme.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
