import SwiftUI

/// Hold to sign: a 1.5 s press fills a ring around the jet, with a light tick six times on the way; at the
/// end a success haptic, the ring turns green and the jet becomes a check. Letting go early springs the ring
/// back. VoiceOver and Switch Control sign with one activation (the hold is not the only way).
struct HoldToSignButton: View {
    var signed: Bool
    var onSigned: () -> Void

    static let duration = 1.5
    static let ticks = 6

    @State private var pressing = false
    @State private var fill = 0.0
    @State private var tick = 0
    @State private var holdTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().stroke(Theme.pill, lineWidth: 5)
            Circle()
                .trim(from: 0, to: signed ? 1 : fill)
                .stroke(signed ? Theme.onTime : .white, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Circle()
                .fill(signed ? Theme.onTime : Theme.card)
                .frame(width: 104, height: 104)
                .scaleEffect(pressing && !reduceMotion ? 0.92 : 1)
                .overlay {
                    Image(systemName: signed ? "checkmark" : "airplane")
                        .font(.system(size: signed ? 40 : 34, weight: .bold))
                        .foregroundStyle(.white)
                        .rotationEffect(.degrees(signed ? 0 : -45))
                        .contentTransition(.symbolEffect(.replace))
                }
        }
        .frame(width: 132, height: 132)
        .contentShape(Circle())
        .animation(.spring(duration: 0.5, bounce: 0.35), value: pressing)
        .animation(.spring(duration: 0.5, bounce: 0.2), value: signed)
        .onLongPressGesture(minimumDuration: Self.duration, maximumDistance: 40) {
            finish()
        } onPressingChanged: { down in
            guard !signed else { return }
            pressing = down
            if down { start() } else { cancel() }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: tick) { _, new in new > 0 }
        .sensoryFeedback(.success, trigger: signed) { _, new in new }
        .accessibilityElement()
        .accessibilityLabel(Text("Hold to sign"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if !signed { finish() } }
    }

    private func start() {
        tick = 0
        holdTask?.cancel()
        withAnimation(.linear(duration: Self.duration)) { fill = 1 }
        holdTask = Task {
            for i in 1...Self.ticks {
                try? await Task.sleep(for: .seconds(Self.duration / Double(Self.ticks)))
                if Task.isCancelled { return }
                tick = i
            }
        }
    }

    private func cancel() {
        holdTask?.cancel()
        guard !signed else { return }
        withAnimation(.spring(duration: 0.5, bounce: 0.3)) { fill = 0 }
    }

    private func finish() {
        holdTask?.cancel()
        pressing = false
        fill = 1
        onSigned()
    }
}
