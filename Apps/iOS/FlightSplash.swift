import FlightKit
import SwiftUI
import UIKit

/// The first loading screen. It carries on from the launch screen (`LaunchPlane` on `LaunchBackground`, both in
/// the phone's light or dark look) without a jump: the jet holds still while the app loads, with a spinner under
/// it after a second, and flies off to the upper right once the app is ready and on screen. The jet
/// leaving is what says so. A tap skips the flight. Reduce Motion: a short fade. Skipped with `-noSplash YES`
/// (Debug screenshot runs).
struct FlightSplash: View {
    /// The app under it still shows its launch placeholder.
    let waiting: Bool
    let finished: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// A fast launch is ready before iOS shows the app: the jet waits for `.active`, or nobody sees it leave.
    @Environment(\.scenePhase) private var scenePhase
    /// Tapped: no flight, the app as soon as it is ready.
    @State private var skipped = false

    static var enabled: Bool {
        #if DEBUG
        !UserDefaults.standard.bool(forKey: "noSplash")
        #else
        true
        #endif
    }

    var body: some View {
        SplashJet(leaving: !waiting && !skipped && scenePhase == .active, reduceMotion: reduceMotion, finished: finished)
            .ignoresSafeArea()
            .contentShape(.rect)
            .onTapGesture {
                skipped = true
                if !waiting { finished() }
            }
            .accessibilityHidden(true)
            .onChange(of: waiting) {
                if !waiting, skipped { finished() }
            }
    }
}

/// The jet on the app's background, centred like the launch screen, and its way out: up along its own heading
/// while the page behind it fades onto the app. Core Animation runs it, not a SwiftUI clock: building the home
/// keeps the main thread busy at that very moment, and a clock on that thread would freeze, then jump.
private struct SplashJet: UIViewRepresentable {
    let leaving: Bool
    let reduceMotion: Bool
    let finished: () -> Void

    /// The launch screen's mark, in points (`LaunchPlane` is 128 pt).
    static let size: CGFloat = 128

    final class Page: UIView {
        let jet = UIImageView(image: UIImage(named: "LaunchPlane"))
        let spinner = UIActivityIndicatorView(style: .medium)
        var left = false

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = UIColor(named: "LaunchBackground")
            jet.bounds.size = CGSize(width: SplashJet.size, height: SplashJet.size)
            addSubview(jet)
            addSubview(spinner)
            Task { [weak self] in
                try? await Task.sleep(for: LaunchPlaceholder.progressDelay)
                if let self, !left { spinner.startAnimating() }
            }
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }

        override func layoutSubviews() {
            super.layoutSubviews()
            jet.center = CGPoint(x: bounds.midX, y: bounds.midY)
            spinner.center = CGPoint(x: bounds.midX, y: bounds.midY + SplashJet.size * 0.75)
        }
    }

    func makeUIView(context: Context) -> Page { Page() }

    func updateUIView(_ page: Page, context: Context) {
        guard leaving, !page.left else { return }
        page.left = true
        UIView.animate(withDuration: 0.15) { page.spinner.alpha = 0 }
        if !reduceMotion {
            // Out past the edge on any screen, clear of the My Flights sheet as it rises: the jet's nose points
            // about 28 degrees above level.
            let reach = 0.5 * page.bounds.width + Self.size
            UIView.animate(withDuration: 0.4, delay: 0, options: .curveEaseInOut) {
                page.jet.transform = CGAffineTransform(translationX: reach, y: -0.53 * reach).scaledBy(x: 1.3, y: 1.3)
            }
        }
        // The page waits its turn on the main thread, so it opens onto a home that has been drawn.
        DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 0 : 0.2)) {
            UIView.animate(withDuration: reduceMotion ? 0.2 : 0.3, delay: 0, options: .curveEaseInOut) {
                page.backgroundColor = page.backgroundColor?.withAlphaComponent(0)
                if reduceMotion { page.jet.alpha = 0 }
            } completion: { _ in finished() }
        }
    }
}

#Preview("Loading, then ready") {
    @Previewable @State var waiting = true
    FlightSplash(waiting: waiting) {}
        .task {
            try? await Task.sleep(for: .seconds(2))
            waiting = false
        }
}
