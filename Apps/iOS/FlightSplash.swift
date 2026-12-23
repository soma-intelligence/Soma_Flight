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

    static var enabled: Bool {
        #if DEBUG
        !UserDefaults.standard.bool(forKey: "noSplash")
        #else
        true
        #endif
    }

    var body: some View {
        SplashWindow(ready: !waiting && scenePhase == .active, reduceMotion: reduceMotion, finished: finished)
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

/// Puts the loading page in a window of its own, over the My Flights sheet: the home builds, draws and raises its
/// sheet out of sight, then the jet leaves.
private struct SplashWindow: UIViewRepresentable {
    let ready: Bool
    let reduceMotion: Bool
    let finished: () -> Void

    /// Holds the window for as long as the splash is in the app's view tree.
    final class Anchor: UIView {
        let page = SplashPage()
        private var splash: UIWindow?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard splash == nil, let scene = window?.windowScene else { return }
            let host = UIViewController()
            host.view = page
            let splash = UIWindow(windowScene: scene)
            splash.windowLevel = .normal + 1
            splash.rootViewController = host
            splash.isHidden = false
            self.splash = splash
        }

        func close() {
            splash?.isHidden = true
            splash = nil
        }
    }

    func makeUIView(context: Context) -> Anchor { Anchor() }

    func updateUIView(_ anchor: Anchor, context: Context) {
        anchor.page.reduceMotion = reduceMotion
        anchor.page.finished = finished
        if ready { anchor.page.leave() }
    }

    static func dismantleUIView(_ anchor: Anchor, coordinator: ()) { anchor.close() }
}

/// The jet on the app's background, centred like the launch screen, and its way out: up along its own heading
/// while the page behind it fades onto the app.
private final class SplashPage: UIView {
    /// The launch screen's mark, in points (`LaunchPlane` is 128 pt).
    private static let size: CGFloat = 128
    /// The longest the jet waits for the home to draw smoothly.
    private static let patience: Duration = .milliseconds(800)

    var reduceMotion = false
    var finished: () -> Void = {}
    private let jet = UIImageView(image: UIImage(named: "LaunchPlane"))
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var leaving = false
    /// Tapped: no flight, the app as soon as it is ready.
    private var skipped = false

    init() {
        super.init(frame: .zero)
        backgroundColor = UIColor(named: "LaunchBackground")
        accessibilityElementsHidden = true
        jet.bounds.size = CGSize(width: Self.size, height: Self.size)
        addSubview(jet)
        addSubview(spinner)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(skip)))
        Task { [weak self] in
            try? await Task.sleep(for: LaunchPlaceholder.progressDelay)
            if let self, !leaving { spinner.startAnimating() }
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        jet.center = CGPoint(x: bounds.midX, y: bounds.midY)
        spinner.center = CGPoint(x: bounds.midX, y: bounds.midY + Self.size * 0.75)
    }

    @objc private func skip() { skipped = true }

    /// The home has just appeared under the page. Building its map holds the main thread for a few frames, and a
    /// flight started now would be over before the first of them: the jet leaves once frames come smoothly.
    func leave() {
        guard !leaving else { return }
        leaving = true
        Task {
            if !skipped { await FramePace.settled(within: Self.patience) }
            fly()
        }
    }

    private func fly() {
        UIView.animate(withDuration: 0.15) { self.spinner.alpha = 0 }
        let still = reduceMotion || skipped
        if !still {
            // Out past the edge on any screen: the jet's nose points about 28 degrees above level.
            let reach = 0.5 * bounds.width + Self.size
            UIView.animate(withDuration: 0.4, delay: 0, options: .curveEaseInOut) {
                self.jet.transform = CGAffineTransform(translationX: reach, y: -0.53 * reach).scaledBy(x: 1.3, y: 1.3)
            }
        }
        // The app answers touches as soon as the page starts to clear.
        isUserInteractionEnabled = false
        window?.isUserInteractionEnabled = false
        UIView.animate(withDuration: still ? 0.2 : 0.3, delay: still ? 0 : 0.2, options: .curveEaseInOut) {
            self.backgroundColor = self.backgroundColor?.withAlphaComponent(0)
            if still { self.jet.alpha = 0 }
        } completion: { _ in self.finished() }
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
