import SwiftUI
#if os(iOS)
import UIKit
#endif

/// A row that slides left to show a red Delete button, like Mail's rows. The rows live in a plain
/// scroll view, not a List, so `swipeActions` is not available: this does the same by hand. A short
/// pull opens the button, a long or fast one deletes straight away, a tap anywhere on an open row
/// closes it. A vertical drag is left to the scroll view and the sheet.
struct SwipeToDelete: ViewModifier {
    var label: String
    var onDelete: () -> Void

    @State private var offset: CGFloat = 0
    @State private var resting: CGFloat = 0
    @State private var width: CGFloat = 0
    #if !os(iOS)
    /// Set once a drag turns out horizontal; a vertical one never moves the row.
    @State private var horizontal: Bool?
    #endif
    @State private var armed = false

    /// Where a let-go drag ends up.
    enum Outcome: Equatable { case closed, open, delete }

    /// The open button's width.
    static let buttonWidth: CGFloat = 84

    /// Past this share of the row's width (where it stops or where its speed carries it), the row
    /// deletes on release.
    static let deleteShare: CGFloat = 0.55

    static func outcome(offset: CGFloat, predicted: CGFloat, width: CGFloat) -> Outcome {
        guard width > 0 else { return .closed }
        if -offset > width * deleteShare || -predicted > width * 0.9 { return .delete }
        if -offset > buttonWidth / 2 || -predicted > buttonWidth * 1.5 { return .open }
        return .closed
    }

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .overlay {
                // While open, the row itself only closes it: a tap there must not open the flight.
                if resting != 0 {
                    Color.clear.contentShape(Rectangle()).onTapGesture { close() }
                }
            }
            .background(alignment: .trailing) {
                if offset < 0 { deleteButton }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .modifier(RowDrag(gesture: drag))
            .sensoryFeedback(Haptics.destructive, trigger: armed) { _, now in now }
            .clipped()
    }

    private var deleteButton: some View {
        Button(role: .destructive) { delete() } label: {
            Image(systemName: "trash.fill")
                .scaledFont(17, weight: .semibold)
                .foregroundStyle(.white)
                .frame(width: max(-offset, 0))
                .frame(maxHeight: .infinity)
                .background(Theme.destructive)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// More sideways than up or down: the row's drag. Anything else belongs to the scroll view.
    static func isHorizontal(_ x: CGFloat, _ y: CGFloat) -> Bool { abs(x) > abs(y) * 1.3 }

    private func moved(_ x: CGFloat) {
        // No pull to the right past closed; a little give, not a slide.
        let raw = resting + x
        offset = raw > 0 ? raw / 6 : raw
        armed = -offset > width * Self.deleteShare
    }

    private func released(predicted x: CGFloat) {
        switch Self.outcome(offset: offset, predicted: resting + x, width: width) {
        case .delete: delete()
        case .open: settle(-Self.buttonWidth)
        case .closed: close()
        }
    }

    #if os(iOS)
    private var drag: HorizontalPan { HorizontalPan(onChanged: moved, onEnded: released, onCancelled: { settle(resting) }) }
    #else
    private var drag: some Gesture {
        DragGesture(minimumDistance: 14)
            .onChanged { value in
                let t = value.translation
                if horizontal == nil { horizontal = Self.isHorizontal(t.width, t.height) }
                if horizontal == true { moved(t.width) }
            }
            .onEnded { value in
                defer { horizontal = nil }
                if horizontal == true { released(predicted: value.predictedEndTranslation.width) }
            }
    }
    #endif

    private func settle(_ x: CGFloat) {
        withAnimation(.spring(duration: 0.3, bounce: 0.1)) { offset = x; resting = x }
        armed = false
    }

    private func close() { settle(0) }

    private func delete() {
        withAnimation(.easeOut(duration: 0.2)) { offset = -width; resting = -width }
        armed = false
        onDelete()
        // A removal hides the row at once (`HomeModel.unfollowWithUndo`, E15), and Undo or a refused call
        // brings a fresh row back. A row still here once the slide is over was not removed (a confirmation
        // dialog is up, or a removal was already on its way): it slides back rather than stay blank.
        Task { @MainActor in
            try? await Task.sleep(for: Self.settleBack)
            close()
        }
    }

    /// How long a row that was not removed waits off screen before it slides back.
    static let settleBack: Duration = .milliseconds(450)
}

#if os(iOS)
/// A sideways pan that never starts on a vertical drag. A SwiftUI `DragGesture` on the row claims the
/// touch before it knows the direction, so a quick flick that began on a flight did not scroll the page.
private struct HorizontalPan: UIGestureRecognizerRepresentable {
    var onChanged: (CGFloat) -> Void
    /// The travel the release speed would add up to.
    var onEnded: (CGFloat) -> Void
    /// The system took the touch: nothing was asked, so nothing is deleted.
    var onCancelled: () -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let speed = pan.velocity(in: pan.view)
            return SwipeToDelete.isHorizontal(speed.x, speed.y)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let x = pan.translation(in: pan.view).x
        switch pan.state {
        case .began, .changed: onChanged(x)
        case .ended: onEnded(x + pan.velocity(in: pan.view).x * 0.25)
        case .cancelled, .failed: onCancelled()
        default: break
        }
    }
}

private struct RowDrag: ViewModifier {
    var gesture: HorizontalPan
    func body(content: Content) -> some View { content.gesture(gesture) }
}
#else
private struct RowDrag<G: Gesture>: ViewModifier {
    var gesture: G
    func body(content: Content) -> some View { content.simultaneousGesture(gesture) }
}
#endif

extension View {
    /// Slide left to delete (see `SwipeToDelete`).
    func swipeToDelete(_ label: String = "Delete", perform onDelete: @escaping () -> Void) -> some View {
        modifier(SwipeToDelete(label: label, onDelete: onDelete))
    }
}
