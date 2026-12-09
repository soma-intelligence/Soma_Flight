import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// The onboarding's springs: one for screens and cards, one with a little bounce for checks and chips.
enum OnboardingMotion {
    static let screen = Animation.spring(duration: 0.6, bounce: 0.12)
    static let pop = Animation.spring(duration: 0.45, bounce: 0.35)
    static let calm = Animation.easeInOut(duration: 0.25)

    static func spring(_ reduceMotion: Bool) -> Animation { reduceMotion ? calm : screen }
}

/// Staggered entry: each element rises 22 pt and fades in, 70 ms after the one before it (mockup `.st`).
/// With Reduce Motion it only fades.
struct Rise: ViewModifier {
    var index: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 22)
            .onAppear {
                withAnimation(reduceMotion ? OnboardingMotion.calm
                              : .spring(duration: 0.75, bounce: 0.12).delay(Double(index) * 0.07 + 0.14)) {
                    shown = true
                }
            }
    }
}

extension View {
    func rise(_ index: Int) -> some View { modifier(Rise(index: index)) }
}

/// The onboarding's big question title.
struct OnboardingTitle: View {
    var text: String
    var body: some View {
        Text(ui: text)
            .scaledFont(34, weight: .bold, relativeTo: .largeTitle)
            .tracking(-0.8)
            .foregroundStyle(Theme.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The full-width capsule button at the bottom of each step: white on the dark page, grey while disabled.
struct OnboardingButton: View {
    enum Kind { case primary, dark, success }
    var title: String
    var systemImage: String?
    var kind: Kind = .primary
    var enabled = true
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage { Image(systemName: systemImage).accessibilityHidden(true) }
                Text(ui: title)
            }
            .scaledFont(17, weight: .semibold)
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 56)
            .background(Capsule().fill(background))
            .contentShape(Capsule())
            .contentTransition(.opacity)
        }
        .buttonStyle(CardPressStyle(cornerRadius: 28))
        .disabled(!enabled)
        .animation(OnboardingMotion.calm, value: enabled)
    }

    private var foreground: Color {
        guard enabled else { return Color(white: 0.42) }
        switch kind {
        case .primary: return .black
        case .dark, .success: return .white
        }
    }

    private var background: Color {
        guard enabled else { return Theme.pill }
        switch kind {
        case .primary: return .white
        case .dark: return Theme.card
        case .success: return Theme.onTime
        }
    }
}

/// A text button in the accent (Sign In on the entry, Not Now on the paywall).
struct OnboardingLink: View {
    var title: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(ui: title)
                .scaledFont(16, weight: .semibold)
                .foregroundStyle(Theme.accentText)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// One answer: an icon tile, the answer, and a round check (single choice) or a square one (multi).
struct AnswerRow<Icon: View>: View {
    var title: String
    var selected: Bool
    var multi = false
    var height: CGFloat = 62
    @ViewBuilder var icon: () -> Icon
    var action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        Button(action: action) {
            HStack(spacing: 14) {
                icon()
                Text(ui: title)
                    .scaledFont(17, weight: .semibold)
                    .foregroundStyle(Theme.primary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                check
            }
            .padding(.horizontal, 16)
            .frame(minHeight: height)
            .background(shape.fill(selected ? Theme.accent.opacity(0.13) : Theme.card))
            .overlay(shape.strokeBorder(selected ? Theme.accent : .clear, lineWidth: 1.5))
            .contentShape(shape)
        }
        .buttonStyle(CardPressStyle(cornerRadius: 18))
        .animation(OnboardingMotion.calm, value: selected)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private var check: some View {
        let r: CGFloat = multi ? 7 : 12
        return RoundedRectangle(cornerRadius: r, style: .continuous)
            .fill(selected ? Theme.accent : .clear)
            .overlay(RoundedRectangle(cornerRadius: r, style: .continuous)
                .strokeBorder(selected ? .clear : Color(white: 0.23), lineWidth: 2))
            .frame(width: 24, height: 24)
            .overlay {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .scaleEffect(selected ? 1 : 0.3)
                    .opacity(selected ? 1 : 0)
                    .animation(OnboardingMotion.pop, value: selected)
            }
            .accessibilityHidden(true)
    }
}

extension AnswerRow where Icon == EmptyView {
    init(title: String, selected: Bool, multi: Bool = false, height: CGFloat = 62, action: @escaping () -> Void) {
        self.init(title: title, selected: selected, multi: multi, height: height, icon: { EmptyView() }, action: action)
    }
}

/// The 34 pt tile an answer's icon sits on.
struct IconTile<Content: View>: View {
    var fill: Color = Theme.pill
    @ViewBuilder var content: () -> Content
    var body: some View {
        content()
            .frame(width: 34, height: 34)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(fill))
            .accessibilityHidden(true)
    }
}

/// A number that counts up to `value` (the small wins: flights a year, on time, answers), each step rolling
/// in with `.numericText()`. Reduce Motion shows the value at once.
struct CountUp: View {
    var value: Int
    var duration: Double = 0.9
    var format: (Int) -> String = { "\($0)" }
    @State private var shown = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Text(verbatim: format(shown))
            .monospacedDigit()
            .contentTransition(.numericText(value: Double(shown)))
            .task(id: value) {
                guard !reduceMotion else { shown = value; return }
                let start = shown, steps = 14
                for i in 1...steps {
                    try? await Task.sleep(for: .seconds(duration / Double(steps)))
                    if Task.isCancelled { return }
                    let x = Double(i) / Double(steps), eased = 1 - pow(1 - x, 3)
                    withAnimation(.snappy(duration: 0.12)) { shown = start + Int((Double(value - start) * eased).rounded()) }
                }
            }
            .accessibilityLabel(Text(verbatim: format(value)))
    }
}

/// The app's mark in a notification banner: the jet on the night tile.
struct AppMarkTile: View {
    var side: CGFloat = 38
    var body: some View {
        RoundedRectangle(cornerRadius: side * 0.24, style: .continuous)
            .fill(LinearGradient(colors: [Color(red: 0.11, green: 0.16, blue: 0.27), Color(red: 0.03, green: 0.04, blue: 0.07)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(RoundedRectangle(cornerRadius: side * 0.24, style: .continuous).strokeBorder(.white.opacity(0.15), lineWidth: 0.5))
            .overlay {
                Image(systemName: "airplane")
                    .font(.system(size: side * 0.42, weight: .semibold))
                    .foregroundStyle(.white)
                    .rotationEffect(.degrees(-45))
            }
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }
}

/// A push as iOS shows it: the app's mark, the title, the time on the right, the body under it. The words
/// are the real ones the push sender writes for AF 84.
struct PushBanner: View {
    var title: String
    var message: String
    var time: String?

    var body: some View {
        HStack(spacing: 11) {
            AppMarkTile()
            VStack(alignment: .leading, spacing: 1) {
                HStack {
                    Text(ui: title).scaledFont(15, weight: .semibold).foregroundStyle(.white)
                    Spacer(minLength: 4)
                    Group {
                        if let time { Text(verbatim: time) } else { Text("now") }
                    }
                    .scaledFont(13)
                    .foregroundStyle(.white.opacity(0.55))
                }
                Text(ui: message).scaledFont(15).foregroundStyle(.white.opacity(0.85)).lineLimit(2)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(.ultraThinMaterial))
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color(white: 0.24).opacity(0.55)))
        .accessibilityElement(children: .combine)
    }
}

/// A pulsing status dot (still with Reduce Motion).
struct PulseDot: View {
    var color: Color
    var size: CGFloat = 8
    @State private var on = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Circle().fill(color)
            .frame(width: size, height: size)
            .overlay(Circle().stroke(color.opacity(on ? 0 : 0.6), lineWidth: on ? 6 : 0).scaleEffect(on ? 1.8 : 1))
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { on = true }
            }
            .accessibilityHidden(true)
    }
}

/// "4h 12m": hours and minutes left, as the flight card writes them.
func onboardingDuration(_ minutes: Int) -> String {
    let h = minutes / 60, m = minutes % 60
    return h > 0 ? "\(h)h \(String(format: "%02d", m))m" : "\(m)m"
}

/// The progress bar of a flight card: the flown part in white, the plane at the front.
struct OnboardingProgressBar: View {
    var progress: Double

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.pill).frame(height: 4)
                Capsule().fill(Color.white).frame(width: max(4, w * progress), height: 4)
                Image(systemName: "airplane")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .offset(x: min(w - 16, max(0, w * progress - 8)))
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 18)
        .accessibilityHidden(true)
    }
}

/// A side view from the bundle ("AFR-A359"), decoded once.
struct BundledSideViewImage: View {
    var key: String
    var body: some View {
        #if canImport(UIKit)
        if let data = BundledSideViews.asset(key: key)?.data, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                .accessibilityHidden(true)
        }
        #else
        if let data = BundledSideViews.asset(key: key)?.data, let image = NSImage(data: data) {
            Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                .accessibilityHidden(true)
        }
        #endif
    }
}
