import AuthenticationServices
import MapKit
import SwiftUI

/// First screen without a session: the satellite globe behind, the app's icon and name, one line on what
/// the app does, Sign in with Apple, and an email link when the backend can send one. Apple sign-in signs into `session` with a nonce; the email link comes back through
/// the app's URL handler (`SessionStore.handle(url:)`).
public struct SignInView: View {
    var session: SessionStore
    var onEmail: ((String) async -> Bool)?
    var onGoogle: (() async -> Void)?
    var focusesEmail: Bool
    var reviewSignIn: Bool

    private enum Field: Hashable { case email, password }
    @FocusState private var focus: Field?

    /// `failed`: the link did not go out. `passwordFailed`: the App Review account's password was refused
    /// (the server said `.unauthorized`), which has its own words, not the link's (F4). Any other password
    /// failure (offline, too many tries, our outage) shows in the banner with its own copy (F14).
    private enum EmailState: Equatable { case idle, sending, sent(String), failed, passwordFailed }

    @State private var email = ""
    @State private var emailState: EmailState = .idle
    /// The App Review account's password (that one address signs in with a password, not a link).
    @State private var password = ""
    /// The nonce of the Apple request in flight: its hash goes in the request, the raw value to Supabase.
    @State private var nonce: AppleNonce?
    @State private var appleFailed = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.airportStaticControls) private var staticControls
    @ScaledMetric(relativeTo: .body) private var logo = 128
    /// The height of every control in the form, as Apple's own sign-in sheets use.
    @ScaledMetric(relativeTo: .body) private var controlHeight: CGFloat = 54

    /// - Parameters:
    ///   - onEmail: sends a sign-in link to the (trimmed) address and returns whether it went out. The
    ///     button is disabled while it runs. Nil hides the email form: Sign in with Apple is the one way in.
    ///   - onGoogle: Google sign-in; nil hides the button (it stays hidden until the owner turns Google on).
    ///   - reviewSignIn: shows the email and password form with no email link on offer (App Review's own link).
    ///   - focusesEmail: opens with the keyboard on the email field, for a way in that already said "email".
    public init(session: SessionStore, onEmail: ((String) async -> Bool)? = nil, onGoogle: (() async -> Void)? = nil,
                focusesEmail: Bool = false, reviewSignIn: Bool = false) {
        self.session = session; self.onEmail = onEmail; self.onGoogle = onGoogle; self.focusesEmail = focusesEmail
        self.reviewSignIn = reviewSignIn
    }

    private var trimmed: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var emailLooksValid: Bool { Self.isValid(email) }

    /// Whitespace around the address (autofill often adds a trailing space) does not make it invalid.
    static func isValid(_ raw: String) -> Bool {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).wholeMatch(of: /[^@\s]+@[^@\s]+\.[^@\s]+/) != nil
    }

    /// An Apple or Google sign-in is in flight: every way in waits for it (B1).
    private var providerBusy: Bool { session.signingIn != nil }

    private var canSend: Bool { emailLooksValid && onEmail != nil && emailState != .sending && !providerBusy }

    private var isReviewAccount: Bool { AppReviewAccount.matches(email) }

    /// The password form instead of the link: the one address that has a password, or App Review's link
    /// while no link can be sent.
    private var usesPassword: Bool { isReviewAccount || (reviewSignIn && onEmail == nil) }

    private var canSignInWithPassword: Bool { usesPassword && emailLooksValid && !password.isEmpty && emailState != .sending && !providerBusy }

    public var body: some View {
        // One stable layout: a scroll view whose content is at least as tall as the screen, so the form sits
        // low with the intro above it. Large text or the keyboard make it scroll. The view tree never
        // changes with the available height, so the email field keeps focus when the keyboard rises.
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 40)
                    intro
                    Spacer(minLength: 40)
                    form
                }
                .frame(minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear { if focusesEmail, !staticControls { focus = .email } }
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity)
        .background { backdrop }
    }

    /// A globe turning slowly, fading into the page below the intro so the form sits on the plain page: the
    /// night satellite globe in dark mode, a daylit globe of our own in light mode (MapKit draws no day globe),
    /// so the type always sits on its own scheme's ground.
    /// Snapshots get the plain page (ImageRenderer cannot draw a map).
    @ViewBuilder private var backdrop: some View {
        if staticControls {
            Theme.background.ignoresSafeArea()
        } else {
            ZStack {
                Theme.background
                Group {
                    if scheme == .dark { SpinningGlobe() } else { DaylitGlobe() }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                LinearGradient(stops: [.init(color: Theme.background.opacity(scheme == .dark ? 0.15 : 0.1), location: 0),
                                       .init(color: Theme.background.opacity(scheme == .dark ? 0.55 : 0.6), location: 0.35),
                                       .init(color: Theme.background, location: 0.62)],
                               startPoint: .top, endPoint: .bottom)
            }
            .ignoresSafeArea()
        }
    }

    private var intro: some View {
        VStack(spacing: 14) {
            // The jet alone, as the launch screen and the splash show it (no icon tile).
            Self.plane
                .resizable()
                .interpolation(.high)
                .frame(width: logo, height: logo)
                .shadow(color: .black.opacity(scheme == .dark ? 0.5 : 0.18), radius: 12, y: 8)
                .accessibilityHidden(true)
            Text("Soma Flight")
                .scaledFont(34, weight: .bold, relativeTo: .largeTitle)
                .foregroundStyle(Theme.primary)
            Text("Every flight you care about, live.")
                .scaledFont(17)
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .scaledPadding(.horizontal, 28)
    }

    /// The sign-in failure in sign-in words: what to check first, then whether to wait or write to us.
    /// `otherWays`: Sign In shows more than Sign in with Apple, so the words may point to it.
    static func failureMessage(_ error: APIError, otherWays: Bool = true) -> String {
        switch error {
        case .offline: "No connection. Check Wi-Fi or mobile data, then try again."
        case .unauthorized: otherWays ? "That sign-in didn't go through. Try again, or use another way below."
            : "That sign-in didn't go through. Try again."
        case .rateLimited: "Too many tries in a short time. Wait a few minutes, then try again."
        default: "We can't reach Soma Flight right now. Try again in a moment."
        }
    }

    /// Apple's own sheet failed: the email form is the way around it, when Sign In shows one.
    static func appleFailedMessage(email: Bool) -> String {
        email ? "Sign in with Apple didn't work. You can use your email instead."
            : "Sign in with Apple didn't work. Try again in a moment."
    }

    /// The email link that did not go out: offline first, else the address, else us.
    static func emailFailedMessage(online: Bool) -> String {
        online ? "The link didn't go out. Check the address and try again."
            : "No connection, so the link didn't go out. Check Wi-Fi or mobile data, then try again."
    }

    /// The App Review account's password refused by the server (`.unauthorized` only, F14).
    static let passwordFailedMessage = "Wrong email or password. Check both and try again."

    /// The password state a failed password sign-in leaves: the field's own message only when the server
    /// refused the password; any other failure is the banner's (F14).
    static func passwordState(after error: APIError?) -> Bool { error == .unauthorized }

    /// The jet on its own (`PlaneMark` in Resources/AppIconPreviews.xcassets, built by
    /// assets/app-icon/plane_mark.py), placed in its square as the app icon places it: black by day, white at night.
    static var plane: Image { Image("PlaneMark", bundle: .module) }

    private var form: some View {
        VStack(spacing: 12) {
            // The password's own message under its field says it all; the banner would only repeat it (F4).
            if let error = session.error, emailState != .passwordFailed {
                // Sign-in words, not the flight data copy: what to check, and Contact Support when it is on our side.
                ErrorBanner(error: error, message: Self.failureMessage(error, otherWays: onEmail != nil || onGoogle != nil))
            }
            appleButton
            if let onGoogle {
                Button { Task { await onGoogle() } } label: {
                    Group {
                        if session.signingIn == .google {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Continue with Google", systemImage: "g.circle.fill")
                                .scaledFont(17, weight: .semibold)
                        }
                    }
                        .foregroundStyle(Theme.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: controlHeight)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.pill))
                }
                .buttonStyle(.plain)
                .disabled(providerBusy)
                // The spinner replaces the label: the button keeps its name for VoiceOver (X17).
                .accessibilityLabel(Text("Continue with Google"))
                .accessibilityValue(session.signingIn == .google ? Text("In progress") : Text(verbatim: ""))
            }
            if appleFailed {
                Text(ui: Self.appleFailedMessage(email: onEmail != nil))
                    .scaledFont(13)
                    .foregroundStyle(Theme.veryLate)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if onEmail != nil || reviewSignIn {
                Text("or")
                    .scaledFont(13)
                    .foregroundStyle(Theme.secondary)
                    .scaledPadding(.vertical, 2)
                if case .sent(let address) = emailState {
                    sentNotice(address)
                } else {
                    emailForm
                }
            }
            Text("We only use your email to sign you in.")
                .scaledFont(13)
                .foregroundStyle(Theme.secondary)
                .scaledPadding(.top, 4)
        }
        .scaledPadding(.horizontal, 20)
        .scaledPadding(.bottom, 28)
    }

    @ViewBuilder private var emailForm: some View {
        emailField
            .scaledFont(17)
            .textFieldStyle(.plain)
            .textContentType(.emailAddress)
            .autocorrectionDisabled()
            #if os(iOS)
            .keyboardType(.emailAddress)
            .textInputAutocapitalization(.never)
            #endif
            .scaledPadding(.horizontal, 14)
            .scaledPadding(.vertical, 4)
            .frame(height: controlHeight)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.pill))
            .focused($focus, equals: .email)
            .accessibilityLabel(Text("Email address"))
            .submitLabel(usesPassword ? .next : .send)
            .onSubmit(submitEmail)
        if emailState == .failed {
            VStack(alignment: .leading, spacing: 0) {
                Text(ui: Self.emailFailedMessage(online: Connectivity.shared.isOnline))
                    .scaledFont(13)
                    .foregroundStyle(Theme.veryLate)
                    .fixedSize(horizontal: false, vertical: true)
                if Connectivity.shared.isOnline {
                    ContactSupportLink(subject: SupportContact.subject(for: "Sign-in link didn't arrive"))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        if usesPassword {
            SecureField("", text: $password, prompt: Text("Password").foregroundStyle(Theme.secondary.opacity(0.75)))
                .scaledFont(17)
                .textFieldStyle(.plain)
                .textContentType(.password)
                .scaledPadding(.horizontal, 14)
                .scaledPadding(.vertical, 4)
                .frame(height: controlHeight)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.pill))
                .focused($focus, equals: .password)
                .accessibilityLabel(Text("Password"))
                .submitLabel(.go)
                .onSubmit(signInWithPassword)
                .onChange(of: password) {
                    // Retyping answers the failure: neither its message nor the banner stays (B20).
                    if emailState == .passwordFailed { emailState = .idle }
                    if session.error != nil { session.clearError() }
                }
            if emailState == .passwordFailed {
                Text(ui: Self.passwordFailedMessage)
                    .scaledFont(13)
                    .foregroundStyle(Theme.veryLate)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button(action: signInWithPassword) {
                Group {
                    if emailState == .sending {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Sign In").scaledFont(17, weight: .semibold)
                    }
                }
                .foregroundStyle(canSignInWithPassword || emailState == .sending ? Color.white : Theme.secondary)
                .frame(maxWidth: .infinity)
                .frame(height: controlHeight)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(canSignInWithPassword || emailState == .sending ? Theme.accent : Theme.pill))
            }
            .buttonStyle(.plain)
            .disabled(!canSignInWithPassword)
        } else {
            emailLinkButton
        }
    }

    private var emailLinkButton: some View {
        Button(action: sendEmail) {
            Group {
                if emailState == .sending {
                    ProgressView().controlSize(.small)
                } else {
                    Text("Send Sign-In Link").scaledFont(17, weight: .semibold)
                }
            }
            .foregroundStyle(canSend || emailState == .sending ? Color.white : Theme.secondary)
            .frame(maxWidth: .infinity)
            .frame(height: controlHeight)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(canSend || emailState == .sending ? Theme.accent : Theme.pill))
        }
        .buttonStyle(.plain)
        .disabled(!canSend)
    }

    private func sentNotice(_ address: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "envelope.badge")
                .scaledFont(24, weight: .semibold)
                .foregroundStyle(Theme.onTime)
                .accessibilityHidden(true)
            Text("Check your email")
                .scaledFont(17, weight: .semibold)
                .foregroundStyle(Theme.primary)
            Text("We sent a sign-in link to \(address). Open it on this device.")
                .scaledFont(15)
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button("Use a different email") { emailState = .idle }
                .scaledFont(15, weight: .semibold)
                .foregroundStyle(Theme.accent)
                .buttonStyle(.plain)
                .scaledPadding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .scaledPadding(.all, 16)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.pill))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var emailField: some View {
        if staticControls {
            Text("Email address")
                .foregroundStyle(Theme.secondary.opacity(0.75))
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            TextField("", text: $email, prompt: Text("Email address").foregroundStyle(Theme.secondary.opacity(0.75)))
        }
    }

    private func signInWithPassword() {
        guard canSignInWithPassword else { return }
        // No other account has a password: the same words as the server's refusal, without asking it.
        guard isReviewAccount else { emailState = .passwordFailed; return }
        emailState = .sending
        Task {
            let ok = await session.signInWithPassword(email: trimmed, password: password)
            emailState = !ok && Self.passwordState(after: session.error) ? .passwordFailed : .idle
        }
    }

    /// Return: the password for the one address that has one, the link once the address reads as one, else
    /// the keyboard stays up to finish it.
    private func submitEmail() {
        if usesPassword { focus = .password } else if canSend { sendEmail() } else { focus = .email }
    }

    private func sendEmail() {
        guard canSend, !isReviewAccount, let onEmail else { return }
        let address = trimmed
        focus = nil
        emailState = .sending
        Task {
            let ok = await onEmail(address)
            emailState = ok ? .sent(address) : .failed
        }
    }

    /// Hands Apple's identity token and the raw nonce to the session. Cancelling is not a failure.
    private func completeApple(_ result: Result<ASAuthorization, any Error>) {
        let raw = nonce?.raw
        nonce = nil
        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let data = credential.identityToken, let token = String(data: data, encoding: .utf8), let raw else {
                appleFailed = true
                return
            }
            appleFailed = false
            // Apple's name comes only on the very first authorization: hand it over now or lose it.
            let name = credential.fullName
            Task { await session.signInWithApple(idToken: token, nonce: raw, fullName: name) }
        case .failure(let error):
            appleFailed = (error as? ASAuthorizationError)?.code != .canceled
        }
    }

    @ViewBuilder private var appleButton: some View {
        if staticControls {
            // ImageRenderer cannot draw the system button; snapshots get a plain stand-in.
            Label("Sign in with Apple", systemImage: "apple.logo")
                .scaledFont(17, weight: .semibold)
                .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                .frame(maxWidth: .infinity)
                .frame(height: controlHeight)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(scheme == .dark ? Color.white : Color.black))
        } else {
            SignInWithAppleButton(.signIn) { request in
                let fresh = AppleNonce.random()
                nonce = fresh
                request.requestedScopes = [.fullName, .email]
                request.nonce = fresh.hashed
            } onCompletion: { result in
                completeApple(result)
            }
            // The system button keeps the style it was built with, so a scheme change rebuilds it.
            .signInWithAppleButtonStyle(scheme == .dark ? .white : .black)
            .id(scheme)
            // A fixed height: given only a minimum, the system button grows to fill the free space.
            .frame(height: controlHeight)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            // Under the spinner the dimmed system button would be a second element: only the spinner speaks (X17).
            .accessibilityHidden(session.signingIn == .apple)
            // While Apple's token goes to the server the screen would sit still: a spinner over the button,
            // and no second sign-in (B1).
            .overlay {
                if session.signingIn == .apple {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(scheme == .dark ? Color.white : Color.black)
                        .overlay { ProgressView().controlSize(.small).tint(scheme == .dark ? .black : .white) }
                        .accessibilityElement()
                        .accessibilityLabel(Text("Signing in with Apple"))
                }
            }
            .disabled(providerBusy)
        }
    }
}

/// The satellite globe turning eastward at about a third of a degree a second (one turn in 18 minutes),
/// still when Reduce Motion is on. The camera moves in small steps, and the loop stops with the view.
struct SpinningGlobe: View {
    /// Degrees of longitude per second.
    static let speed = 0.33
    static let latitude = 34.0
    static let distance = 24_000_000.0
    @State private var longitude = -40.0
    @State private var position: MapCameraPosition = .camera(SpinningGlobe.camera(longitude: -40))
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func camera(longitude: Double) -> MapCamera {
        MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
                  distance: distance, heading: 0, pitch: 0)
    }

    /// Longitude kept in -180...180 as it grows.
    static func advanced(_ longitude: Double, by seconds: Double) -> Double {
        var l = longitude + speed * seconds
        if l > 180 { l -= 360 }
        return l
    }

    var body: some View {
        Map(position: $position, interactionModes: [])
            .mapStyle(.imagery(elevation: .realistic))
            .mapControlVisibility(.hidden)
            .task(id: reduceMotion) {
                guard !reduceMotion else { return }
                var last = Date.now
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(50))
                    let now = Date.now
                    longitude = Self.advanced(longitude, by: now.timeIntervalSince(last))
                    last = now
                    position = .camera(Self.camera(longitude: longitude))
                }
            }
    }
}

#if DEBUG
// MARK: - Previews

struct SignInPreview: View {
    var failed = false
    @State private var session: SessionStore?

    var body: some View {
        Group {
            if let session { SignInView(session: session, onEmail: { _ in true }) } else { ProgressView() }
        }
        .task {
            let s = SessionStore(auth: FakeAuthService())
            s.seed(error: failed ? .providerUnavailable : nil)
            session = s
        }
    }
}

#Preview("Dark") { SignInPreview().preferredColorScheme(.dark) }
#Preview("Light") { SignInPreview().preferredColorScheme(.light) }
#Preview("Error") { SignInPreview(failed: true).preferredColorScheme(.dark) }
#endif
