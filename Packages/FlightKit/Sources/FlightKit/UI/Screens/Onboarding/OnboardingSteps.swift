import AuthenticationServices
import SwiftUI

/// A question step: the content from the top (under the bar), the button at the bottom.
struct StepPage<Content: View, Footer: View>: View {
    var top: CGFloat = 92
    @ViewBuilder var content: () -> Content
    @ViewBuilder var footer: () -> Footer

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { content() }
                    .padding(.top, top)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            footer()
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
        }
    }
}

extension OnboardingFlow {
    // MARK: 1. Entry

    var entryStep: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                // The pill names the plane once it has reached its place on the arc.
                livePill
                    .opacity(planeArrived ? 1 : 0)
                    .offset(y: planeArrived || reduceMotion ? 0 : 14)
                    .animation(reduceMotion ? OnboardingMotion.calm : OnboardingMotion.arrive, value: planeArrived)
                    .frame(maxWidth: .infinity)
                    .position(x: geo.size.width / 2, y: geo.size.height * 0.88)
            }
            VStack(spacing: 0) {
                Text(verbatim: "Soma Flight")
                    .scaledFont(40, weight: .bold, relativeTo: .largeTitle)
                    .tracking(-1)
                    .foregroundStyle(.white)
                Text("Every flight you care about, live.")
                    .scaledFont(19, weight: .semibold)
                    .foregroundStyle(Color(white: 0.84))
                    .multilineTextAlignment(.center)
                    .padding(.top, 6)
                OnboardingButton(title: "Get Started") { next() }
                    .padding(.top, 28)
                OnboardingLink(title: "Sign In", action: onSignIn)
                    .padding(.top, 6)
            }
            .rise()
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }

    /// AF 84 live over the turning globe: the tail, the flight, In the Air and the time left.
    private var livePill: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            HStack(spacing: 8) {
                AirlineTailMark(airline: "AFR", size: 24)
                Text(verbatim: OnboardingDemo.shownIdent)
                PulseDot(color: Theme.onTime)
                Text("In the Air").foregroundStyle(Theme.secondary)
                Text(verbatim: onboardingDuration(demo?.minutesLeft(at: ctx.date) ?? 252))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
            }
            .scaledFont(14, weight: .semibold)
            .foregroundStyle(.white)
            .padding(.leading, 8)
            .padding(.trailing, 14)
            .frame(height: 40)
            .background(Capsule().fill(Color(white: 0.125).opacity(0.86)))
            .background(Capsule().fill(.ultraThinMaterial))
            .fixedSize()
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: 2. How often

    var frequencyStep: some View {
        StepPage {
            OnboardingTitle(text: "How often do you fly?")
            VStack(spacing: 10) {
                ForEach(Array(OnboardingAnswers.Frequency.allCases.enumerated()), id: \.element) { i, f in
                    AnswerRow(title: Self.title(f), selected: answers.frequency == f) {
                        IconTile { CalendarDots(count: i + 1) }
                    } action: {
                        withAnimation(OnboardingMotion.spring(reduceMotion)) { answers.frequency = f }
                    }
                }
            }
            .padding(.top, 26)
            .sensoryFeedback(.selection, trigger: answers.frequency)
            if let f = answers.frequency {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    CountUp(value: f.flightsAYear)
                        .scaledFont(44, weight: .heavy)
                        .foregroundStyle(.white)
                    Text("flights a year")
                        .scaledFont(16, weight: .semibold)
                        .foregroundStyle(Theme.secondary)
                }
                .padding(.top, 22)
                .transition(.opacity.combined(with: .offset(y: 10)))
            }
        } footer: {
            OnboardingButton(title: "Continue", enabled: answers.frequency != nil) { next() }
        }
    }

    static func title(_ f: OnboardingAnswers.Frequency) -> String {
        switch f {
        case .fewTimesAYear: "A few times a year"
        case .everyMonth: "Every month"
        case .everyWeek: "Every week"
        case .mostDays: "Most days"
        }
    }

    // MARK: 4. First live flight

    var liveStep: some View {
        LiveFlightStep(answers: answers, demo: demo, namespace: flightCard, picked: $routeShown, onNext: next)
    }

    // MARK: 6. What you follow

    var followsStep: some View {
        StepPage {
            OnboardingTitle(text: "What do you follow?")
            HStack(spacing: 8) {
                previewTile(.trips) { ArcMini(color: Color(red: 0.23, green: 0.51, blue: 0.96)) }
                previewTile(.family) { ArcMini(color: Theme.friend) }
                previewTile(.spotting) { BundledSideViewImage(key: "AFR-A359").frame(width: 70) }
                previewTile(.work) {
                    Image(systemName: "briefcase").font(.system(size: 26, weight: .semibold)).foregroundStyle(Theme.diverted)
                }
            }
            .padding(.top, 22)
            VStack(spacing: 10) {
                ForEach(Array(OnboardingAnswers.Follows.allCases.enumerated()), id: \.element) { i, f in
                    AnswerRow(title: Self.title(f), selected: answers.follows.contains(f), multi: true) {
                        IconTile { Self.icon(f) }
                    } action: {
                        withAnimation(OnboardingMotion.pop) { answers.follows.formSymmetricDifference([f]) }
                    }
                }
            }
            .padding(.top, 22)
            .sensoryFeedback(.selection, trigger: answers.follows)
        } footer: {
            OnboardingButton(title: "Continue", enabled: !answers.follows.isEmpty) { next() }
        }
    }

    private func previewTile<C: View>(_ f: OnboardingAnswers.Follows, @ViewBuilder _ c: () -> C) -> some View {
        let on = answers.follows.contains(f)
        return c()
            .frame(maxWidth: .infinity)
            .frame(height: 74)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(on ? Color(white: 0.14) : Theme.card))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .opacity(on ? 1 : 0.35)
            .scaleEffect(on || reduceMotion ? 1 : 0.94)
            .animation(OnboardingMotion.pop, value: on)
            .accessibilityHidden(true)
    }

    static func title(_ f: OnboardingAnswers.Follows) -> String {
        switch f {
        case .trips: "My trips"
        case .family: "Family and friends"
        case .spotting: "Planes I spot"
        case .work: "Work trips"
        }
    }

    @ViewBuilder static func icon(_ f: OnboardingAnswers.Follows) -> some View {
        switch f {
        case .trips: Image(systemName: "airplane").rotationEffect(.degrees(-35)).foregroundStyle(Color(red: 0.23, green: 0.51, blue: 0.96))
        case .family: Image(systemName: "person.2.fill").foregroundStyle(Theme.friend)
        case .spotting: Image(systemName: "binoculars").foregroundStyle(Color(red: 0.96, green: 0.71, blue: 0.27))
        case .work: Image(systemName: "briefcase").foregroundStyle(Theme.diverted)
        }
    }

    // MARK: 7. Seat

    var seatStep: some View {
        StepPage {
            OnboardingTitle(text: "Where do you like to sit?")
            SeatMap(seat: answers.seat)
                .frame(maxWidth: .infinity)
                .padding(.top, 22)
            VStack(spacing: 10) {
                ForEach(Array(OnboardingAnswers.Seat.allCases.enumerated()), id: \.element) { i, s in
                    AnswerRow(title: Self.title(s), selected: answers.seat == s) {
                        withAnimation(OnboardingMotion.pop) { answers.seat = s }
                    }
                }
            }
            .padding(.top, 22)
            .sensoryFeedback(.selection, trigger: answers.seat)
        } footer: {
            OnboardingButton(title: "Continue", enabled: answers.seat != nil) { next() }
        }
    }

    static func title(_ s: OnboardingAnswers.Seat) -> String {
        switch s {
        case .window: "Window"
        case .aisle: "Aisle"
        case .middle: "Middle"
        case .any: "No preference"
        }
    }

    // MARK: 8. Favourite aircraft

    var favouriteStep: some View {
        StepPage {
            OnboardingTitle(text: "Any favorite aircraft?")
            BundledSideViewImage(key: "AFR-A359")
                .frame(width: 230, height: 58)
                .frame(maxWidth: .infinity)
                .opacity(answers.favourites.contains("A350") ? 1 : 0)
                .offset(x: answers.favourites.contains("A350") || reduceMotion ? 0 : 30)
                .animation(OnboardingMotion.screen, value: answers.favourites)
                .padding(.top, 20)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(Array(OnboardingAnswers.aircraft.enumerated()), id: \.element) { i, a in
                    AnswerRow(title: a, selected: answers.favourites.contains(a), multi: true, height: 56) {
                        withAnimation(OnboardingMotion.pop) { answers.favourites.formSymmetricDifference([a]) }
                    }
                }
            }
            .padding(.top, 22)
            .sensoryFeedback(.selection, trigger: answers.favourites)
        } footer: {
            OnboardingButton(title: answers.favourites.isEmpty ? "Skip" : "Continue") { next() }
        }
    }

    // MARK: 10. The change

    var changeStep: some View {
        StepPage {
            OnboardingTitle(text: "Stop watching the board.")
            ChangeStack()
                .padding(.top, 30)
        } footer: {
            OnboardingButton(title: "Continue") { next() }
        }
    }

    // MARK: 11. Your plan

    var planStep: some View {
        StepPage(top: 80) {
            OnboardingTitle(text: answers.name.isEmpty ? UIText.localized("Your plan")
                            : String(localized: "\(answers.name)'s plan", bundle: .main))
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Built from your")
                CountUp(value: answers.answerCount)
                    .scaledFont(44, weight: .heavy)
                    .foregroundStyle(.white)
                Text("answers")
            }
            .scaledFont(16, weight: .semibold)
            .foregroundStyle(Theme.secondary)
            .padding(.top, 10)
            ChipFlow(spacing: 6) {
                ForEach(Array(planChips.enumerated()), id: \.offset) { i, c in
                    PlanChip(text: c, index: i)
                }
            }
            .padding(.top, 14)
            PlanRows(rows: planRows)
                .padding(.top, 18)
        } footer: {
            OnboardingButton(title: "Continue") { next() }
        }
    }

    /// One chip per answer, in the order they were given.
    var planChips: [String] {
        var c: [String] = []
        if !answers.name.isEmpty { c.append(answers.name) }
        if let f = answers.frequency { c.append(String(localized: "\(f.flightsAYear) flights a year", bundle: .main)) }
        c.append(homeIATA)
        if answers.followed { c.append(OnboardingDemo.shownIdent) }
        c += OnboardingAnswers.Follows.allCases.filter(answers.follows.contains).map { UIText.localized(Self.title($0)) }
        if let s = answers.seat { c.append(UIText.localized(Self.title(s))) }
        c += OnboardingAnswers.aircraft.filter(answers.favourites.contains)
        c += OnboardingAnswers.Alert.allCases.filter(answers.alerts.contains).map { UIText.localized(AlertsStep.title($0)) }
        return c
    }

    var homeAirport: Airport? { answers.homeAirport.flatMap(home.env.lookup) }
    /// "Gates and landing": one list, only the first word capitalised.
    static func sentence(_ words: [String]) -> String {
        let lower = words.enumerated().map { $0.offset == 0 ? $0.element : $0.element.localizedLowercase }
        return ListFormatter.localizedString(byJoining: lower)
    }

    var homeIATA: String { homeAirport?.iata ?? answers.homeAirport ?? "SFO" }

    var planRows: [PlanRows.Row] {
        var rows: [PlanRows.Row] = [
            .init(icon: .badge(homeIATA), tint: Theme.pill, title: "Home airport", value: homeAirport?.city ?? homeIATA),
            .init(icon: .symbol("airplane"), tint: Color(red: 0.23, green: 0.51, blue: 0.96), title: "Following", value: OnboardingDemo.shownIdent),
        ]
        let alerts = OnboardingAnswers.Alert.allCases.filter(answers.alerts.contains).map { UIText.localized(AlertsStep.short($0)) }
        rows.append(.init(icon: .symbol("door.left.hand.open"), tint: Theme.gateBadge, title: "Alerts",
                          value: alerts.isEmpty ? UIText.localized("Gates") : Self.sentence(alerts)))
        rows.append(.init(icon: .symbol("iphone.gen3"), tint: Theme.onTime, title: "Live Activity", value: UIText.localized("Every trip")))
        if answers.follows.contains(.family) { rows.append(.init(icon: .symbol("person.2.fill"), tint: Theme.friend, title: "Friends", value: UIText.localized("On your globe"))) }
        if answers.follows.contains(.spotting) { rows.append(.init(icon: .symbol("binoculars.fill"), tint: Color(red: 0.96, green: 0.71, blue: 0.27), title: "Aircraft", value: UIText.localized("Side views"))) }
        if answers.follows.contains(.work) { rows.append(.init(icon: .symbol("briefcase.fill"), tint: Theme.diverted, title: "Expenses", value: UIText.localized("PDF per trip"))) }
        if answers.seat == .window {
            rows.append(.init(icon: .symbol("sun.max.fill"), tint: Theme.late, title: "Window seat", value: UIText.localized("Sun side shown")))
        } else if answers.seat == .aisle {
            rows.append(.init(icon: .symbol("chair.fill"), tint: SettingsStyle.indigo, title: "Aisle seat", value: UIText.localized("Boarding alert first")))
        }
        if !answers.favourites.isEmpty {
            rows.append(.init(icon: .symbol("airplane"), tint: Color(red: 0.96, green: 0.71, blue: 0.27), title: "Favorites",
                              value: OnboardingAnswers.aircraft.filter(answers.favourites.contains).joined(separator: ", ")))
        }
        return rows
    }

    // MARK: 12. Hold to sign

    var signStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            OnboardingTitle(text: "One promise")
            Text("I'll let Soma Flight watch my flights, and I'll stop refreshing the board.")
                .scaledFont(22, weight: .semibold)
                .foregroundStyle(Color(white: 0.91))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 26)
            Spacer()
            HoldToSignButton(signed: answers.signedAt != nil) {
                answers.signedAt = .now
                Task {
                    try? await Task.sleep(for: .seconds(1.3))
                    next()
                }
            }
            .frame(maxWidth: .infinity)
            HoldLabel(signedAt: answers.signedAt)
                .frame(maxWidth: .infinity)
                .padding(.top, 14)
        }
        .padding(.top, 92)
        .padding(.horizontal, 20)
        .padding(.bottom, 30)
    }

    // MARK: 13. Save your plan

    var accountStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            OnboardingTitle(text: answers.name.isEmpty ? UIText.localized("Save your plan")
                            : String(localized: "Save \(answers.name)'s plan", bundle: .main))
            PlanRows(rows: [
                .init(icon: nil, tint: .clear, title: "Home airport", value: homeIATA),
                .init(icon: nil, tint: .clear, title: "Following", value: OnboardingDemo.shownIdent),
                .init(icon: nil, tint: .clear, title: "Answers", value: "\(answers.answerCount)"),
            ])
            .padding(.top, 22)
            Spacer()
            if let error = home.session.error {
                ErrorBanner(error: error, message: SignInView.failureMessage(error, otherWays: home.env.emailSignIn))
                    .padding(.bottom, 10)
            }
            appleButton
            if home.env.emailSignIn {
                OnboardingButton(title: "Continue with Email", kind: .dark) {
                    if home.env.requiresSignIn {
                        emailSheet = true
                    } else {
                        Task { _ = await home.session.signInWithEmail("traveller@example.com") }
                    }
                }
                .padding(.top, 10)
            }
        }
        .padding(.top, 92)
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }

    @ViewBuilder private var appleButton: some View {
        if home.env.requiresSignIn {
            AppleContinueButton(session: home.session)
        } else {
            // The fakes have no Apple: the same button signs them in.
            OnboardingButton(title: "Continue with Apple", systemImage: "apple.logo") {
                Task { await home.session.signInWithApple(idToken: "fake", nonce: "fake") }
            }
        }
    }

    // MARK: 14. Note from Quentin

    var noteStep: some View {
        VStack(spacing: 0) {
            ScrollView {
                FounderPostcard(name: answers.name, home: homeIATA, follows: answers.follows,
                                whereNow: demo?.whereNow(at: .now) ?? "somewhere over Canada",
                                postscript: answers.postscript)
                    .padding(.top, 92)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
            VStack(spacing: 10) {
                Link(destination: URL(string: "mailto:quentin@somalabs.me?subject=Soma%20Flight")!) {
                    Label("Reply to Quentin", systemImage: "envelope")
                        .scaledFont(17, weight: .semibold)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(Capsule().fill(Theme.card))
                }
                OnboardingButton(title: "Continue") { next() }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
    }

    // MARK: 15. Pro

    @ViewBuilder var proStep: some View {
        if let pro {
            PaywallView(store: pro, style: .onboarding(freeFlightsUsed: answers.freeFlightsUsed) {
                answers.proDismissed = true
                go(to: .app)
            })
        }
    }

    // MARK: 16. App

    var appStep: some View {
        AppArrival(answers: answers, demo: demo, namespace: flightCard, home: homeAirport,
                   overview: home.env.airportOverview, onDone: finish)
    }
}

// MARK: - Steps with their own state

/// 3. Home airport: a search field, three airports near the device's time zone (no location asked), and
/// the picked airport's live card: on time, departures Calm or Moderate (the app's own rule), weather.
struct HomeAirportStep: View {
    var answers: OnboardingAnswers
    var env: AppEnvironment
    var onNext: () -> Void
    @State private var query = ""
    @State private var suggestions: [Airport] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stats: (onTime: Int?, moderate: Bool?, tempC: Double?) = (nil, nil, nil)
    @FocusState private var focused: Bool

    /// Big airports, the first three in the device's time zone are offered.
    nonisolated static let hubs = ["KSFO", "KSJC", "KOAK", "KLAX", "KSEA", "KLAS", "KPHX", "KDEN", "KDFW", "KORD", "KMSP", "KATL",
                       "KJFK", "KEWR", "KBOS", "KIAD", "KMIA", "KDTW", "CYYZ", "CYVR", "EGLL", "EGKK", "LFPG", "LFPO",
                       "LFMN", "LFLL", "EDDF", "EDDM", "EHAM", "LEMD", "LEBL", "LIRF", "LSZH", "LOWW", "EKCH", "ESSA",
                       "ENGM", "EIDW", "LPPT", "OMDB", "VIDP", "WSSS", "VHHH", "RJTT", "RJAA", "RKSI", "ZBAA", "ZSPD",
                       "YSSY", "NZAA", "SBGR", "MMMX", "FAOR"]

    /// Nothing typed: the airports near the device. Typed: Search's own ranking, so accents, codes, other names
    /// and small typos all find their airport.
    nonisolated static func suggestions(for query: String, lookup: (String) -> Airport?, timeZone: String = TimeZone.current.identifier,
                                        suggester: @autoclosure () -> SearchSuggester = .bundled()) -> [Airport] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.isEmpty else {
            return Array(suggester().airports(matching: q, limit: 12).filter { $0.iata != nil }.prefix(4))
        }
        let near = hubs.compactMap(lookup).filter { $0.tz == timeZone }
        return Array((near.isEmpty ? ["KSFO", "KSJC", "KOAK"].compactMap(lookup) : near).prefix(3))
    }

    private func pick(_ a: Airport) {
        focused = false
        withAnimation(OnboardingMotion.spring(reduceMotion)) { answers.homeAirport = a.id }
    }

    /// Return takes the first match. With none, the keyboard stays up to fix the word.
    private func submit() {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        if let first = suggestions.first { pick(first) } else { focused = true }
    }

    var body: some View {
        StepPage {
            OnboardingTitle(text: "Your home airport")
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.secondary)
                TextField("", text: $query, prompt: Text("Airport or city").foregroundStyle(Color(white: 0.42)))
                    .focused($focused)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.words)
                    #endif
                    .submitLabel(.done)
                    .onSubmit(submit)
                    .accessibilityLabel(Text("Airport or city"))
                if !query.isEmpty {
                    Button { query = ""; focused = true } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondary)
                            .padding(14).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(-14)
                    .accessibilityLabel("Clear")
                }
            }
            .scaledFont(17)
            .padding(.horizontal, 14)
            .frame(height: 50)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card))
            .padding(.top, 24)
            VStack(spacing: 10) {
                ForEach(Array(suggestions.enumerated()), id: \.element.id) { i, a in
                    AnswerRow(title: a.city, selected: answers.homeAirport == a.id) {
                        IconTile { Text(verbatim: a.iata ?? a.id).font(.system(size: 12, weight: .heavy)).foregroundStyle(.white) }
                    } action: {
                        pick(a)
                    }
                }
            }
            .padding(.top, 12)
            .sensoryFeedback(.selection, trigger: answers.homeAirport)
            if suggestions.isEmpty, !query.trimmingCharacters(in: .whitespaces).isEmpty {
                Text("No airport found")
                    .scaledFont(15)
                    .foregroundStyle(Theme.secondary)
            }
            if let code = answers.homeAirport, let a = env.lookup(code) {
                card(a)
                    .id(code)
                    .padding(.top, 16)
                    .transition(.asymmetric(insertion: .offset(y: 16).combined(with: .opacity).combined(with: .scale(scale: 0.98)),
                                            removal: .opacity))
            }
        } footer: {
            OnboardingButton(title: "Continue", enabled: answers.homeAirport != nil) { onNext() }
        }
        .onChange(of: query, initial: true) { suggestions = Self.suggestions(for: query, lookup: env.lookup) }
        .task(id: answers.homeAirport) { await loadStats() }
    }

    private func card(_ a: Airport) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: a.iata ?? a.id).scaledFont(28, weight: .heavy).foregroundStyle(.white)
                Text(verbatim: a.city).scaledFont(15, weight: .semibold).foregroundStyle(Theme.secondary)
                Spacer()
                HStack(spacing: 6) { PulseDot(color: Theme.onTime); Text("Live") }
                    .scaledFont(14, weight: .semibold)
            }
            HStack(spacing: 8) {
                if let p = stats.onTime {
                    stat(label: "On time") { CountUp(value: p, duration: 1, format: { "\($0)%" }) }
                }
                if let m = stats.moderate {
                    stat(label: "Departures") { Text(m ? "Moderate" : "Calm").foregroundStyle(m ? Theme.late : Theme.onTime) }
                }
                if let t = stats.tempC {
                    stat(label: "Weather") {
                        Text(Measurement(value: t, unit: UnitTemperature.celsius)
                            .formatted(.measurement(width: .narrow, numberFormatStyle: .number.precision(.fractionLength(0)))))
                    }
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.card))
    }

    private func stat<V: View>(label: String, @ViewBuilder _ value: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            value().scaledFont(22, weight: .bold).foregroundStyle(.white)
            Text(ui: label).scaledFont(12, weight: .semibold).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.background))
        .accessibilityElement(children: .combine)
    }

    /// The airport's live numbers and weather when the backend gives them (signed out, live builds have none).
    private func loadStats() async {
        stats = (nil, nil, nil)
        guard let code = answers.homeAirport else { return }
        let live = try? await env.airportOverview.liveStats(code)
        let weather = try? await env.airportOverview.overviews([code]).first?.weather
        let dep = live?.departures
        stats = (dep.flatMap { $0.total > 0 ? $0.onTime * 100 / $0.total : nil },
                 dep.map { $0.avgDelayMinutes >= AirportStatus.moderateDelay },
                 weather?.tempC)
    }
}

/// 4. The first live flight: what lands at the home airport now; one tap spins the globe to AF 84, draws
/// the arc, puts the plane where it is and counts up the time left; Follow (success haptic).
struct LiveFlightStep: View {
    var answers: OnboardingAnswers
    var demo: OnboardingDemo?
    var namespace: Namespace.ID
    @Binding var picked: Bool
    var onNext: () -> Void
    @State private var cardShown = false
    @State private var followShown = false
    @State private var justFollowed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var landingTitle: String {
        answers.homeAirport == "KSFO" ? UIText.localized("Landing at SFO") : UIText.localized("In the air now")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            OnboardingTitle(text: picked || answers.followed ? OnboardingDemo.shownIdent : landingTitle)
                .contentTransition(.opacity)
            if !(picked || answers.followed) {
                VStack(spacing: 10) {
                    Button(action: pick) {
                        row(tail: true, ident: OnboardingDemo.shownIdent, from: "from Paris CDG",
                            left: demo.map { onboardingDuration($0.minutesLeft(at: .now)) } ?? "4h 12m")
                    }
                    .buttonStyle(CardPressStyle(cornerRadius: 16))
                    .overlay(HintRing())
                    row(tail: false, ident: "LH 454", from: "from Frankfurt", left: "6h 30m")
                    row(tail: false, ident: "BA 287", from: "from London", left: "2h 05m")
                }
                .padding(.top, 14)
                .transition(.opacity)
            }
            Spacer()
            if cardShown || answers.followed, let demo {
                WowFlightCard(demo: demo)
                    .matchedGeometryEffect(id: "flightCard", in: namespace)
                    .transition(.offset(y: 40).combined(with: .opacity))
            }
            if followShown || answers.followed {
                OnboardingButton(title: justFollowed ? "Following" : answers.followed ? "Continue" : "Follow",
                                 systemImage: justFollowed ? "checkmark" : nil, kind: justFollowed ? .success : .primary) {
                    if answers.followed && !justFollowed { onNext() } else if !answers.followed { follow() }
                }
                .padding(.top, 16)
                .transition(.offset(y: 20).combined(with: .opacity))
            }
        }
        .padding(.top, 92)
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .sensoryFeedback(.success, trigger: answers.followed) { _, new in new }
        .sensoryFeedback(.selection, trigger: picked)
    }

    private func row(tail: Bool, ident: String, from: String, left: String) -> some View {
        HStack(spacing: 12) {
            if tail {
                AirlineTailMark(airline: "AFR", size: 34)
            } else {
                Image(systemName: "airplane").rotationEffect(.degrees(-35))
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(red: 0.16, green: 0.18, blue: 0.27)))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: ident).scaledFont(16, weight: .bold).foregroundStyle(.white)
                Text(ui: from).scaledFont(13, weight: .medium).foregroundStyle(Theme.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                Text(verbatim: left).scaledFont(15, weight: .semibold).foregroundStyle(.white).monospacedDigit()
                Text("left").scaledFont(12, weight: .medium).foregroundStyle(Theme.secondary)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 64)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card))
        .accessibilityElement(children: .combine)
    }

    private func pick() {
        withAnimation(OnboardingMotion.spring(reduceMotion)) { picked = true }
        Task {
            // The card and its button come in together, as the arc reaches the plane.
            try? await Task.sleep(for: .seconds(reduceMotion ? 0 : OnboardingGlobe.arrival))
            withAnimation(OnboardingMotion.spring(reduceMotion)) { cardShown = true; followShown = true }
        }
    }

    private func follow() {
        withAnimation(OnboardingMotion.pop) { answers.followed = true; justFollowed = true }
        Task {
            try? await Task.sleep(for: .seconds(1.3))
            withAnimation(OnboardingMotion.calm) { justFollowed = false }
        }
    }
}

/// The blue ring that breathes around the row to tap (still with Reduce Motion).
private struct HintRing: View {
    @State private var on = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(Theme.accent.opacity(on ? 0.6 : 0), lineWidth: 1.5)
            .allowsHitTesting(false)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.1).repeatForever()) { on = true }
            }
    }
}

/// AF 84's card: tail, status, CDG and SFO with their local times, the time left counting down, progress.
struct WowFlightCard: View {
    var demo: OnboardingDemo
    var compact = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let p = demo.progress(at: ctx.date)
            VStack(spacing: compact ? 10 : 12) {
                HStack(spacing: 10) {
                    AirlineTailMark(airline: "AFR", size: compact ? 26 : 30)
                    Text(verbatim: OnboardingDemo.shownIdent).scaledFont(compact ? 15 : 17, weight: .bold)
                    Spacer()
                    Circle().fill(Theme.onTime).frame(width: 8, height: 8)
                    Text("In the Air").foregroundStyle(compact ? Theme.secondary : .white)
                }
                .scaledFont(14, weight: .semibold)
                HStack(alignment: .lastTextBaseline) {
                    end(demo.flight.originIata ?? "CDG", time: demo.takeOff, tz: demo.origin?.timeZone, leading: true)
                    Spacer()
                    VStack(spacing: 0) {
                        CountUp(value: demo.minutesLeft(at: ctx.date), duration: 1.2, format: onboardingDuration)
                            .scaledFont(compact ? 24 : 30, weight: .heavy)
                        if !compact { Text("left").scaledFont(12.5, weight: .semibold).foregroundStyle(Theme.secondary) }
                    }
                    Spacer()
                    end(demo.flight.destinationIata ?? "SFO", time: demo.arrival, tz: demo.destination?.timeZone, leading: false)
                }
                OnboardingProgressBar(progress: p)
            }
            .foregroundStyle(.white)
            .padding(compact ? 14 : 16)
            .background(RoundedRectangle(cornerRadius: compact ? 18 : 26, style: .continuous).fill(Color(white: 0.125).opacity(0.92)))
            .background(RoundedRectangle(cornerRadius: compact ? 18 : 26, style: .continuous).fill(.ultraThinMaterial))
            .accessibilityElement(children: .combine)
        }
    }

    private func end(_ code: String, time: Date, tz: TimeZone?, leading: Bool) -> some View {
        var style = Date.FormatStyle.dateTime.hour().minute()
        style.timeZone = tz ?? .current
        return VStack(alignment: leading ? .leading : .trailing, spacing: 0) {
            Text(verbatim: code).scaledFont(compact ? 24 : 28, weight: .bold)
            if !compact {
                Text(verbatim: time.formatted(style)).scaledFont(14, weight: .semibold).foregroundStyle(Theme.secondary).monospacedDigit()
            }
        }
    }
}

/// 5. First name, asked after the wow: "Hi, {Name}." answers as it is typed.
struct NameStep: View {
    var answers: OnboardingAnswers
    var onNext: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        StepPage {
            OnboardingTitle(text: "What's your first name?")
            TextField("", text: Binding(get: { answers.firstName }, set: { answers.firstName = String($0.prefix(24)) }),
                      prompt: Text("First name").foregroundStyle(Color(white: 0.42)))
                .textContentType(.givenName)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.words)
                #endif
                .submitLabel(.next)
                .focused($focused)
                .accessibilityLabel(Text("First name"))
                .onSubmit { if answers.name.isEmpty { focused = true } else { onNext() } }
                .scaledFont(20, weight: .semibold)
                .padding(.horizontal, 16)
                .frame(height: 56)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(focused ? Theme.accent : .clear, lineWidth: 1.5))
                .padding(.top, 26)
            if !answers.name.isEmpty {
                Text("Hi, \(answers.name).")
                    .scaledFont(28, weight: .bold)
                    .foregroundStyle(.white)
                    .padding(.top, 18)
                    .transition(.opacity.combined(with: .offset(y: 8)))
            }
        } footer: {
            OnboardingButton(title: "Continue", enabled: !answers.name.isEmpty) { onNext() }
        }
        .animation(OnboardingMotion.screen, value: answers.name.isEmpty)
        // At once: the keyboard rises with the page, as one movement.
        .onAppear { focused = true }
    }
}

/// 9. "Tell me when": each tap drops the real push for AF 84 into the slot.
struct AlertsStep: View {
    var answers: OnboardingAnswers
    var onNext: () -> Void
    @State private var shown: OnboardingAnswers.Alert = .gates
    @State private var serial = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func title(_ a: OnboardingAnswers.Alert) -> String {
        switch a {
        case .gates: "Gate changes"
        case .delays: "Delays"
        case .boarding: "Boarding"
        case .landing: "Landing"
        }
    }

    /// The plan row's word for each alert.
    static func short(_ a: OnboardingAnswers.Alert) -> String {
        switch a {
        case .gates: "Gates"
        case .delays: "Delays"
        case .boarding: "Boarding"
        case .landing: "Landing"
        }
    }

    /// The push the sender writes for AF 84 (push-sender copy): title and body.
    static func push(_ a: OnboardingAnswers.Alert) -> (String, String) {
        switch a {
        case .gates: ("Gate changed to K36", "AF 84 to SFO")
        case .delays: ("AF 84 is 25m late", "Departs 13:35.")
        case .boarding: ("AF 84 is boarding", "Gate K36.")
        case .landing: ("AF 84 landed", "Landed at SFO at 15:31.")
        }
    }

    static func icon(_ a: OnboardingAnswers.Alert) -> some View {
        Group {
            switch a {
            case .gates: Image(systemName: "door.left.hand.open").foregroundStyle(Theme.gateBadge)
            case .delays: Image(systemName: "clock").foregroundStyle(Theme.late)
            case .boarding: Image(systemName: "airplane.departure").foregroundStyle(Color(red: 0.23, green: 0.51, blue: 0.96))
            case .landing: Image(systemName: "airplane.arrival").foregroundStyle(Theme.onTime)
            }
        }
    }

    var body: some View {
        StepPage {
            OnboardingTitle(text: "Tell me when")
            ZStack(alignment: .top) {
                let (t, m) = Self.push(shown)
                PushBanner(title: t, message: m)
                    .id(serial)
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .offset(y: -26).combined(with: .scale(scale: 0.94)).combined(with: .opacity),
                        removal: .scale(scale: 0.94).combined(with: .opacity)))
            }
            .frame(height: 66, alignment: .top)
            .padding(.top, 22)
            VStack(spacing: 10) {
                ForEach(Array(OnboardingAnswers.Alert.allCases.enumerated()), id: \.element) { i, a in
                    AnswerRow(title: Self.title(a), selected: answers.alerts.contains(a), multi: true) {
                        IconTile { Self.icon(a) }
                    } action: {
                        let on = !answers.alerts.contains(a)
                        withAnimation(OnboardingMotion.pop) { answers.alerts.formSymmetricDifference([a]) }
                        if on { drop(a) }
                    }
                }
            }
            .padding(.top, 22)
            .sensoryFeedback(.selection, trigger: answers.alerts)
        } footer: {
            OnboardingButton(title: "Continue", enabled: !answers.alerts.isEmpty) { onNext() }
        }
        .onAppear {
            shown = OnboardingAnswers.Alert.allCases.first(where: answers.alerts.contains) ?? .gates
        }
    }

    private func drop(_ a: OnboardingAnswers.Alert) {
        withAnimation(OnboardingMotion.spring(reduceMotion)) {
            shown = a
            serial += 1
        }
    }
}

/// 10. Three pushes of one trip land in order: gate, boarding, landed.
private struct ChangeStack: View {
    @State private var count = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let items: [(OnboardingAnswers.Alert, Int, Int)] = [(.gates, 11, 52), (.boarding, 12, 30), (.landing, 15, 31)]

    var body: some View {
        VStack(spacing: 10) {
            ForEach(0..<count, id: \.self) { i in
                let (a, h, m) = Self.items[i]
                let (t, body) = AlertsStep.push(a)
                PushBanner(title: t, message: body, time: Self.time(h, m))
                    .transition(.offset(y: -26).combined(with: .scale(scale: 0.94)).combined(with: .opacity))
            }
        }
        .task {
            for i in 0..<Self.items.count {
                try? await Task.sleep(for: .seconds(reduceMotion ? 0 : (i == 0 ? 0.3 : 0.5)))
                withAnimation(OnboardingMotion.spring(reduceMotion)) { count = i + 1 }
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: count)
    }

    static func time(_ h: Int, _ m: Int) -> String {
        let d = Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: .now) ?? .now
        return d.formatted(.dateTime.hour().minute())
    }
}

/// A calendar with one to four dots, the frequency answers' icon.
private struct CalendarDots: View {
    var count: Int
    var body: some View {
        ZStack {
            Image(systemName: "calendar").font(.system(size: 19, weight: .regular)).foregroundStyle(Theme.secondary)
            HStack(spacing: 1.6) {
                ForEach(0..<count, id: \.self) { _ in Circle().fill(.white).frame(width: 2.4, height: 2.4) }
            }
            .offset(y: 3)
        }
    }
}

/// A small dashed arc with a plane, the trips and family preview tiles.
private struct ArcMini: View {
    var color: Color
    var body: some View {
        ZStack {
            Path { p in
                p.move(to: CGPoint(x: 6, y: 34))
                p.addQuadCurve(to: CGPoint(x: 64, y: 34), control: CGPoint(x: 35, y: -4))
            }
            .stroke(color, style: StrokeStyle(lineWidth: 2.6, lineCap: .round, dash: [4, 4]))
            Circle().fill(.white).frame(width: 6, height: 6).position(x: 6, y: 34)
            Image(systemName: "airplane").font(.system(size: 12, weight: .bold))
                .foregroundStyle(color == Theme.friend ? Theme.friend : Color(red: 0.96, green: 0.71, blue: 0.27))
                .position(x: 35, y: 15)
        }
        .frame(width: 70, height: 40)
    }
}

/// A row of seven seats (window, middle, aisle, gap, aisle, middle, window); the chosen kind lights up.
private struct SeatMap: View {
    var seat: OnboardingAnswers.Seat?
    private static let row: [OnboardingAnswers.Seat?] = [.window, .middle, .aisle, nil, .aisle, .middle, .window]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(Self.row.enumerated()), id: \.offset) { _, s in
                if let s {
                    let on = seat == s && s != .any
                    UnevenRoundedRectangle(topLeadingRadius: 9, bottomLeadingRadius: 6, bottomTrailingRadius: 6, topTrailingRadius: 9)
                        .fill(on ? Theme.accent : Theme.pill)
                        .frame(width: 34, height: 40)
                        .offset(y: on ? -4 : 0)
                        .animation(OnboardingMotion.pop, value: on)
                } else {
                    Color.clear.frame(width: 18, height: 40)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// One answer as a chip on the plan, popping in after the one before.
private struct PlanChip: View {
    var text: String
    var index: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Text(verbatim: text)
            .scaledFont(13, weight: .semibold)
            .foregroundStyle(Color(white: 0.9))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color(white: 0.14)))
            .scaleEffect(shown || reduceMotion ? 1 : 0.92)
            .opacity(shown ? 1 : 0)
            .onAppear {
                withAnimation(reduceMotion ? OnboardingMotion.calm : OnboardingMotion.pop.delay(Double(index) * 0.03)) { shown = true }
            }
    }
}

/// The plan's rows in one card, rising one after the other.
struct PlanRows: View {
    enum Icon: Hashable { case symbol(String), badge(String) }

    struct Row: Hashable {
        var icon: Icon?
        var tint: Color
        var title: String
        var value: String
    }

    var rows: [Row]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                if i > 0 { Rectangle().fill(Color(white: 0.16)).frame(height: 1) }
                HStack(spacing: 12) {
                    switch r.icon {
                    case .symbol(let name):
                        Image(systemName: name).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(r.tint))
                    case .badge(let code):
                        Text(verbatim: code).font(.system(size: 10, weight: .heavy)).foregroundStyle(Theme.gateInk)
                            .lineLimit(1).fixedSize()
                            .padding(.horizontal, 3).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Theme.gateBadge))
                            .frame(width: 30, height: 30)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(r.tint))
                    case nil: EmptyView()
                    }
                    Text(ui: r.title).scaledFont(16, weight: .semibold).foregroundStyle(.white)
                    Spacer(minLength: 8)
                    Text(verbatim: r.value).scaledFont(15, weight: .medium).foregroundStyle(Theme.secondary)
                        .lineLimit(1).truncationMode(.tail)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 56)
                .rise(delay: Double(i) * 0.04)
                .accessibilityElement(children: .combine)
            }
        }
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.card))
    }
}

/// The hold's label: Hold to sign, then the day it was signed.
private struct HoldLabel: View {
    var signedAt: Date?
    var body: some View {
        Group {
            if let signedAt {
                Text("Signed, \(signedAt.formatted(.dateTime.day().month(.wide).year()))")
            } else {
                Text("Hold to sign")
            }
        }
        .scaledFont(15, weight: .semibold)
        .foregroundStyle(Theme.secondary)
        .contentTransition(.opacity)
        .animation(OnboardingMotion.calm, value: signedAt)
    }
}

/// Continue with Apple on Save your plan: the system button, the same nonce and session call as Sign In.
private struct AppleContinueButton: View {
    var session: SessionStore
    @State private var nonce: AppleNonce?

    var body: some View {
        SignInWithAppleButton(.continue) { request in
            let fresh = AppleNonce.random()
            nonce = fresh
            request.requestedScopes = [.fullName, .email]
            request.nonce = fresh.hashed
        } onCompletion: { result in
            let raw = nonce?.raw
            nonce = nil
            guard case .success(let auth) = result,
                  let credential = auth.credential as? ASAuthorizationAppleIDCredential,
                  let data = credential.identityToken, let token = String(data: data, encoding: .utf8), let raw else { return }
            Task { await session.signInWithApple(idToken: token, nonce: raw, fullName: credential.fullName) }
        }
        .signInWithAppleButtonStyle(.white)
        .frame(height: 56)
        .clipShape(Capsule())
        .disabled(session.signingIn != nil)
        .overlay {
            if session.signingIn == .apple {
                Capsule().fill(.white).overlay { ProgressView().tint(.black) }
            }
        }
    }
}

/// 16. The app: My Flights rises over the globe, and AF 84's card moves from where the wow showed it into
/// its row (`matchedGeometryEffect`). Then the real home takes over.
struct AppArrival: View {
    var answers: OnboardingAnswers
    var demo: OnboardingDemo?
    var namespace: Namespace.ID
    var home: Airport?
    var overview: any AirportOverviewService
    var onDone: () -> Void
    @State private var docked = false
    @State private var sheetUp = false
    @State private var onTime: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .bottom) {
            if !docked, let demo {
                WowFlightCard(demo: demo)
                    .matchedGeometryEffect(id: "flightCard", in: namespace)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 108)
            }
            if sheetUp {
                VStack(alignment: .leading, spacing: 10) {
                    Capsule().fill(Theme.sheetGrabber).frame(width: 36, height: 5).frame(maxWidth: .infinity).padding(.bottom, 2)
                    Text("My Flights").scaledFont(24, weight: .bold).foregroundStyle(.white).padding(.horizontal, 4)
                    if docked, let demo {
                        WowFlightCard(demo: demo, compact: true)
                            .matchedGeometryEffect(id: "flightCard", in: namespace)
                    }
                    if let home {
                        HStack(spacing: 12) {
                            Text(verbatim: home.iata ?? home.id).font(.system(size: 12, weight: .heavy)).foregroundStyle(Theme.gateInk)
                                .padding(.horizontal, 5).padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Theme.gateBadge))
                            Text(verbatim: home.city).foregroundStyle(.white)
                            Spacer()
                            if let onTime {
                                CountUp(value: onTime, format: { String(localized: "\($0)% on time", bundle: .main) })
                                    .foregroundStyle(Theme.onTime)
                            }
                        }
                        .scaledFont(15, weight: .semibold)
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.card))
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .frame(height: 360, alignment: .top)
                .frame(maxWidth: .infinity)
                .background(UnevenRoundedRectangle(topLeadingRadius: 34, topTrailingRadius: 34).fill(Color(white: 0.094).opacity(0.94)))
                .transition(.move(edge: .bottom))
            }
        }
        .ignoresSafeArea(edges: .bottom)
        .task {
            withAnimation(OnboardingMotion.spring(reduceMotion)) { sheetUp = true }
            try? await Task.sleep(for: .seconds(0.25))
            withAnimation(OnboardingMotion.spring(reduceMotion)) { docked = true }
            try? await Task.sleep(for: .seconds(1.3))
            onDone()
        }
        // On its own: a slow answer never holds the arrival.
        .task {
            guard let code = home?.id, let d = try? await overview.liveStats(code)?.departures, d.total > 0 else { return }
            withAnimation(OnboardingMotion.calm) { onTime = d.onTime * 100 / d.total }
        }
    }

}
