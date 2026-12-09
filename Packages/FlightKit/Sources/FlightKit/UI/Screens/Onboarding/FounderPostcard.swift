import SwiftUI

/// The note from Quentin, as a postcard (screen 14 of the onboarding): a cream card with an airmail edge,
/// a stamp, a postmark with the home airport and today's date, and "Palo Alto" with the date at the top.
/// The letter writes itself word by word (a left to right wipe on each word, `WriteRenderer`), then the
/// signature draws (a `Path` trimmed from 0 to 1), then the P.S. With Reduce Motion it is all there at once.
struct FounderPostcard: View {
    var name: String
    /// IATA code of the home airport, for the letter and the postmark.
    var home: String
    var follows: Set<OnboardingAnswers.Follows>
    /// Where AF 84 is now, in words ("somewhere over Canada").
    var whereNow: String
    var postscript: String
    var date: Date = .now

    /// Seconds between two words, and for one word's wipe.
    static let wordStep = 0.085
    static let wordWipe = 0.32
    static let signatureDuration = 2.1

    @State private var elapsed = 0.0
    @State private var signature = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // DRAFT: Quentin rewrites this text. Only promise a reply if someone really reads that inbox.
    private var paragraphs: [String] {
        let greeting = name.isEmpty ? UIText.localized("Hello,") : name + ","
        let body = String(localized: "You call \(home) home and you follow \(followsWords). AF 84 is the first flight you followed, and right now it's \(UIText.localized(whereNow)).", bundle: .main)
        let me = UIText.localized("I'm building Soma Flight on my own, from Palo Alto. No ads and no tracking. If you reply, it lands in my inbox and I read it.")
        return [greeting, body, me]
    }

    private var ps: String { String(localized: "P.S. \(UIText.localized(postscript))", bundle: .main) }

    private var followsWords: String {
        let words: [String] = OnboardingAnswers.Follows.allCases.filter(follows.contains).map {
            switch $0 {
            case .trips: UIText.localized("your own trips")
            case .family: UIText.localized("family and friends")
            case .spotting: UIText.localized("the planes you spot")
            case .work: UIText.localized("work trips")
            }
        }
        guard !words.isEmpty else { return UIText.localized("your trips") }
        return ListFormatter.localizedString(byJoining: words)
    }

    private var bodyWordCount: Int { paragraphs.reduce(0) { $0 + Self.words($1).count } }
    /// When the body's last word is written: the signature starts half a second later.
    private var bodyEnd: Double { Double(bodyWordCount) * Self.wordStep + Self.wordWipe }
    private var psStart: Double { bodyEnd + 0.5 + Self.signatureDuration - 0.2 }
    private var total: Double { psStart + Double(Self.words(ps).count) * Self.wordStep + Self.wordWipe }

    static func words(_ s: String) -> [String] { s.split(separator: " ").map(String.init) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "Palo Alto, " + date.formatted(.dateTime.day().month(.wide).year()))
                .scaledFont(12.5, weight: .semibold)
                .foregroundStyle(Color(red: 0.48, green: 0.45, blue: 0.42))
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(paragraphs.enumerated()), id: \.offset) { i, p in
                    written(p, startIndex: paragraphs.prefix(i).reduce(0) { $0 + Self.words($1).count }, offset: 0)
                }
                SignatureShape()
                    .trim(from: 0, to: signature)
                    .stroke(ink, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                    .frame(width: 150, height: 56)
                    .accessibilityLabel(Text(verbatim: "Quentin"))
                written(ps, startIndex: 0, offset: psStart)
            }
            .padding(.top, 46)
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(card)
        .overlay(alignment: .topTrailing) { stamp }
        .overlay(alignment: .topTrailing) { postmark.offset(x: -56, y: 12) }
        .shadow(color: .black.opacity(0.45), radius: 25, y: 20)
        .accessibilityElement(children: .combine)
        .task {
            guard !reduceMotion else { elapsed = 1_000; signature = 1; return }
            elapsed = 0
            signature = 0
            withAnimation(.linear(duration: total)) { elapsed = total }
            try? await Task.sleep(for: .seconds(bodyEnd + 0.5))
            withAnimation(.timingCurve(0.45, 0.05, 0.35, 1, duration: Self.signatureDuration)) { signature = 1 }
        }
    }

    private var ink: Color { Color(red: 0.11, green: 0.16, blue: 0.29) }

    /// One paragraph in the hand font, each word wiped in at its turn.
    private func written(_ text: String, startIndex: Int, offset: Double) -> some View {
        var t = Text(verbatim: "")
        for (i, w) in Self.words(text).enumerated() {
            t = t + Text(verbatim: (i == 0 ? "" : " ") + w).customAttribute(WordIndex(index: startIndex + i))
        }
        return t
            .font(.custom("BradleyHandITCTT-Bold", size: 19, relativeTo: .body))
            .foregroundStyle(ink)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .textRenderer(WriteRenderer(elapsed: elapsed - offset, step: Self.wordStep, wipe: Self.wordWipe))
            .accessibilityLabel(Text(verbatim: text))
    }

    private var card: some View {
        let cream = Color(red: 0.957, green: 0.937, blue: 0.894)
        return RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(cream)
            .overlay(alignment: .bottom) {
                // The airmail edge: red, cream, blue, cream stripes on the bottom 6 pt.
                Canvas { ctx, size in
                    let colors = [Color(red: 0.78, green: 0.06, blue: 0.18), cream, Color(red: 0.11, green: 0.16, blue: 0.42), cream]
                    var x = -size.height
                    var i = 0
                    while x < size.width + size.height {
                        var p = Path()
                        p.move(to: CGPoint(x: x, y: size.height))
                        p.addLine(to: CGPoint(x: x + size.height, y: 0))
                        p.addLine(to: CGPoint(x: x + size.height + 10, y: 0))
                        p.addLine(to: CGPoint(x: x + 10, y: size.height))
                        ctx.fill(p, with: .color(colors[i % 4]))
                        x += 10
                        i += 1
                    }
                }
                .frame(height: 6)
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var stamp: some View {
        ZStack {
            Rectangle().fill(.white)
            LinearGradient(colors: [Color(red: 0.13, green: 0.2, blue: 0.31), Color(red: 0.02, green: 0.03, blue: 0.05)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .padding(4)
            Image(systemName: "airplane")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white)
                .rotationEffect(.degrees(-35))
        }
        .frame(width: 58, height: 70)
        .overlay(Rectangle().strokeBorder(Color(red: 0.957, green: 0.937, blue: 0.894), style: StrokeStyle(lineWidth: 3, dash: [1, 3])))
        .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
        .padding(14)
        .accessibilityHidden(true)
    }

    private var postmark: some View {
        let blue = Color(red: 0.23, green: 0.29, blue: 0.48)
        return ZStack {
            Circle().stroke(blue, lineWidth: 2).frame(width: 60, height: 60)
            Circle().stroke(blue, lineWidth: 1).frame(width: 46, height: 46)
            VStack(spacing: 1) {
                Text(verbatim: home).font(.system(size: 11, weight: .heavy))
                Text(verbatim: date.formatted(.dateTime.day().month(.abbreviated).year()).uppercased())
                    .font(.system(size: 7, weight: .bold))
            }
            .foregroundStyle(blue)
            Canvas { ctx, size in
                for row in 0..<3 {
                    var p = Path()
                    let y = 30 + CGFloat(row) * 8
                    p.move(to: CGPoint(x: -40, y: y))
                    var x: CGFloat = -40
                    while x < 0 {
                        p.addQuadCurve(to: CGPoint(x: x + 16, y: y), control: CGPoint(x: x + 8, y: y - 5))
                        x += 16
                    }
                    ctx.stroke(p, with: .color(blue), lineWidth: 1.4)
                }
            }
            .frame(width: 84, height: 84)
        }
        .frame(width: 72, height: 72)
        .rotationEffect(.degrees(-14))
        .opacity(0.7)
        .accessibilityHidden(true)
    }
}

/// Which word of the note a run of text is, for `WriteRenderer`.
struct WordIndex: TextAttribute { var index: Int }

/// Draws each word of a text from left to right at its turn: word `i` starts `i * step` seconds in and takes
/// `wipe` seconds. Animating `elapsed` writes the note.
struct WriteRenderer: TextRenderer, Animatable {
    var elapsed: Double
    var step: Double
    var wipe: Double

    var animatableData: Double {
        get { elapsed }
        set { elapsed = newValue }
    }

    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
        for line in layout {
            for run in line {
                let index = run[WordIndex.self]?.index ?? 0
                let t = min(1, max(0, (elapsed - Double(index) * step) / wipe))
                guard t > 0 else { continue }
                var c = ctx
                let b = run.typographicBounds.rect
                c.clip(to: Path(CGRect(x: b.minX - 2, y: b.minY - 6, width: (b.width + 4) * t, height: b.height + 12)))
                c.draw(run)
            }
        }
    }
}

/// Quentin's signature, from the mockup's SVG path (viewBox 190 x 70), scaled to the frame.
struct SignatureShape: Shape {
    static let svg = "M8 44C6 22 34 6 46 22C56 36 40 56 22 50C10 46 18 32 34 40C44 46 50 58 60 56M62 40C62 47 63 51 67 50C71 49 72 44 73 39C73 46 74 51 79 49C82 48 83 45 85 43C89 44 95 40 93 36C91 32 84 36 85 43C86 50 94 50 99 44C101 41 102 38 103 39C104 43 102 50 104 50C106 46 108 39 112 38C116 38 114 47 117 49C120 50 122 46 124 42C126 35 128 28 129 22C128 32 127 45 130 49C133 51 137 45 139 40C139 46 139 50 143 49C146 48 147 44 149 41C150 39 151 38 151 41C151 45 150 50 152 50C154 45 157 39 161 39C165 40 163 48 166 49C170 50 176 44 182 42M118 31C125 30 133 29 140 30"

    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 190, sy = rect.height / 70
        func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy) }
        var path = Path()
        var command: Character = "M"
        var numbers: [Double] = []
        func flush() {
            switch command {
            case "M":
                guard numbers.count >= 2 else { return }
                path.move(to: pt(numbers[0], numbers[1]))
            case "C":
                var i = 0
                while i + 5 < numbers.count {
                    path.addCurve(to: pt(numbers[i + 4], numbers[i + 5]), control1: pt(numbers[i], numbers[i + 1]),
                                  control2: pt(numbers[i + 2], numbers[i + 3]))
                    i += 6
                }
            default: break
            }
            numbers = []
        }
        var token = ""
        for ch in Self.svg {
            if ch == "M" || ch == "C" {
                if !token.isEmpty { numbers.append(Double(token) ?? 0); token = "" }
                flush()
                command = ch
            } else if ch == " " {
                if !token.isEmpty { numbers.append(Double(token) ?? 0); token = "" }
            } else {
                token.append(ch)
            }
        }
        if !token.isEmpty { numbers.append(Double(token) ?? 0) }
        flush()
        return path
    }
}
