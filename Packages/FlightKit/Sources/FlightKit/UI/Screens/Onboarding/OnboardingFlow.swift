import AuthenticationServices
import SwiftUI

// Contract
// - Name: `OnboardingFlow` (FL-32), the first run before any account, from the approved mockup
//   motion-onboarding/flight (v2, 16 steps).
// - Use: `SignInGate` shows it on iOS while nobody is signed in and the answers are not `completed`
//   (Debug fakes: `-welcome YES`). Sign In on the entry goes to the regular Sign In for existing accounts.
// - Order: Entry, How often, Home airport, First live flight, First name, What you follow, Seat, Favourite
//   aircraft, Alerts, The change, Your plan, Hold to sign, Save your plan, Note from Quentin, Pro, App.
// - Account only after value: Save your plan comes after the hold to sign and reuses the Sign In code
//   (Sign in with Apple, the email link sheet). Signed in already: the step is skipped.
// - Paywall: `PaywallView(.onboarding)`; Not Now goes to the app and the paywall is skipped from then on,
//   going back included. Skipped too when the user has Pro or there is no store.
// - Motion: on the entry the globe comes closer while AF 84 flies its arc, then the pill names it (1.6 s, any
//   button works from the first frame). Between steps the page pushes from the side in 0.4 s with its content
//   in place. Numeric text, the wow card moving into My Flights with `matchedGeometryEffect`, haptics on
//   picks, follow, hold and sign. Reduce Motion: cross-fades, no spin, no drawing.
// - Keyboard: up with the name page, Return goes on; on Home airport Return takes the first match.

/// One screen of the onboarding, in order.
enum OnboardingStep: Int, CaseIterable, Comparable {
    case entry, frequency, home, live, name, follows, seat, favourite, alerts, change, plan, sign, account, note, pro, app

    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    /// The progress bar's fill: the entry is 0, Pro is full (the app has no bar).
    var progress: Double { Double(rawValue) / Double(Self.allCases.count - 2) }
}

/// The 16-step first run.
public struct OnboardingFlow: View {
    var home: HomeModel
    var answers: OnboardingAnswers
    /// Sign In on the entry: the regular Sign In screen, for people who already have an account.
    var onSignIn: () -> Void
    /// The last step is over: the home takes the screen.
    var onFinish: () -> Void

    @State var step: OnboardingStep = .entry
    @State private var forward = true
    @State var demo: OnboardingDemo?
    /// The flight card of the first live flight is on screen (the arc has been drawn).
    @State var routeShown = false
    @State var emailSheet = false
    /// The entry's plane is in its place: the pill can name it.
    @State var planeArrived = false
    @Namespace var flightCard
    @Environment(ProStore.self) var pro: ProStore?
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    public init(home: HomeModel, answers: OnboardingAnswers, onSignIn: @escaping () -> Void, onFinish: @escaping () -> Void) {
        self.home = home; self.answers = answers; self.onSignIn = onSignIn; self.onFinish = onFinish
    }

    public var body: some View {
        ZStack(alignment: .top) {
            Color(red: 0.043, green: 0.043, blue: 0.051).ignoresSafeArea()
            globe
            ZStack {
                screen(step)
                    .id(step)
                    .transition(stepTransition)
            }
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if showsTopBar { topBar }
        }
        .environment(\.colorScheme, .dark)
        .animation(OnboardingMotion.spring(reduceMotion), value: step)
        .task {
            if demo == nil { demo = OnboardingDemo.load(lookup: home.env.lookup) }
            #if DEBUG
            // Screenshot runs: `-welcomeStep plan` opens that step with sample answers.
            if let name = UserDefaults.standard.string(forKey: "welcomeStep"),
               let s = OnboardingStep.allCases.first(where: { "\($0)" == name }) {
                if s > .home { answers.sample() }
                if s > .live { routeShown = true }
                step = s
            }
            #endif
        }
        // A sign-in on Save your plan (Apple, or the email link coming back) moves on to the note.
        .onChange(of: home.owner) { _, owner in
            if owner != nil, step == .account { emailSheet = false; next() }
        }
        .sheet(isPresented: $emailSheet) {
            SignInView(session: home.session, onEmail: { await home.session.signInWithEmail($0) }, focusesEmail: true)
                .presentationDetents([.large])
                .presentationBackground(Theme.background)
        }
    }

    private var stepTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                           removal: .offset(x: forward ? -120 : 120).combined(with: .opacity))
    }

    private var showsTopBar: Bool { step != .entry && step != .app && step != .pro }

    // MARK: Globe

    private var globe: some View {
        let mode: OnboardingGlobe.Mode = switch step {
        case .entry: .hero
        case .live where routeShown || answers.followed: .route
        case .app: .route
        default: .hidden
        }
        return GeometryReader { geo in
            OnboardingGlobe(mode: mode, demo: demo, progress: demo?.progress(at: .now) ?? 0.4,
                            showRoute: mode != .hidden) { planeArrived = true }
                .frame(height: geo.size.height * 0.62)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.7), .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
        }
        .ignoresSafeArea()
        .animation(OnboardingMotion.spring(reduceMotion), value: step)
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: 14) {
            Button(action: back) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .glassEffect(.regular.interactive(), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Back"))
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(white: 0.15))
                    Capsule().fill(.white).frame(width: geo.size.width * step.progress)
                }
            }
            .frame(height: 4)
            .padding(.trailing, 58)
            .animation(OnboardingMotion.spring(reduceMotion), value: step)
            .accessibilityElement()
            .accessibilityLabel(Text("Progress"))
            .accessibilityValue(Text(verbatim: "\(step.rawValue) / \(OnboardingStep.allCases.count - 2)"))
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .frame(maxWidth: 520)
    }

    // MARK: Navigation

    /// Steps the flow passes over: Save your plan once signed in, Pro after Not Now, with Pro or without a store.
    func skips(_ s: OnboardingStep) -> Bool {
        switch s {
        case .account: home.owner != nil
        case .pro: answers.proDismissed || pro == nil || pro?.isPro == true
        default: false
        }
    }

    func next() { move(by: 1) }

    func back() { move(by: -1) }

    private func move(by delta: Int) {
        var raw = step.rawValue + delta
        while let s = OnboardingStep(rawValue: raw), skips(s) { raw += delta }
        guard let target = OnboardingStep(rawValue: raw), target != .entry || delta < 0 else { return }
        go(to: target)
    }

    func go(to target: OnboardingStep) {
        forward = target > step
        step = target
    }

    /// The flow is over: the answers go to the account and the home takes the screen.
    func finish() {
        answers.completed = true
        Task {
            await OnboardingApply.run(answers, home: home)
            onFinish()
        }
    }

    @ViewBuilder private func screen(_ s: OnboardingStep) -> some View {
        switch s {
        case .entry: entryStep
        case .frequency: frequencyStep
        case .home: HomeAirportStep(answers: answers, env: home.env, onNext: next)
        case .live: liveStep
        case .name: NameStep(answers: answers, onNext: next)
        case .follows: followsStep
        case .seat: seatStep
        case .favourite: favouriteStep
        case .alerts: AlertsStep(answers: answers, onNext: next)
        case .change: changeStep
        case .plan: planStep
        case .sign: signStep
        case .account: accountStep
        case .note: noteStep
        case .pro: proStep
        case .app: appStep
        }
    }
}
