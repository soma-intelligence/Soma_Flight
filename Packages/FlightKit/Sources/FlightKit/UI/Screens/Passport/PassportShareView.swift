import CoreTransferable
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import MessageUI
import Photos
import UIKit
#else
import AppKit
#endif

/// What can be shared of a year's passport: the open spread, the film of it turning, or one of its pages.
enum PassportShareItem: Hashable, Identifiable, Sendable {
    case spread, film, page(YearInReview.Page)

    var id: String { name }
    var name: String {
        switch self {
        case .spread: "spread"
        case .film: "film"
        case .page(let page): page.rawValue
        }
    }

    /// Its size on its own, in the booklet's points.
    var size: CGSize {
        switch self {
        case .spread: CGSize(width: Booklet.leaf.height, height: Booklet.leaf.width * 2)
        case .film: PassportFilm.canvas
        case .page: Booklet.leaf
        }
    }
}

/// The shape of the shared image.
enum PassportShareFormat: String, CaseIterable, Identifiable, Sendable {
    case story, card, sticker
    var id: String { rawValue }

    /// Points; rendered at 3x (a story is 1080 x 1920). A sticker takes the passport's own size.
    func canvas(_ item: PassportShareItem) -> CGSize {
        switch self {
        case .story: CGSize(width: 360, height: 640)
        case .card: CGSize(width: 360, height: 450)
        case .sticker: CGSize(width: 320, height: 320 * item.size.height / item.size.width)
        }
    }

    var symbol: String {
        switch self {
        case .story: "rectangle.portrait"
        case .card: "square"
        case .sticker: "seal"
        }
    }

    var label: LocalizedStringKey {
        switch self {
        case .story: "Story"
        case .card: "Card"
        case .sticker: "Sticker"
        }
    }
}

/// What lies behind the passport in the image.
enum PassportShareBackdrop: String, CaseIterable, Identifiable, Sendable {
    case violet, light, map, none
    var id: String { rawValue }

    var label: LocalizedStringKey {
        switch self {
        case .violet: "Violet"
        case .light: "Light"
        case .map: "Map"
        case .none: "No Background"
        }
    }
}

/// The image itself: the spread or a page, on its backdrop, at the format's size.
struct PassportShareImage: View {
    var item: PassportShareItem
    var format: PassportShareFormat
    var backdrop: PassportShareBackdrop
    var review: YearInReview
    var unit: DistanceUnit
    var lookup: (String) -> Airport?
    var photos: [BookletPhoto] = []

    var body: some View {
        let canvas = format.canvas(item)
        let room = format == .sticker ? canvas : CGSize(width: canvas.width * 0.84, height: canvas.height * 0.86)
        let k = min(room.width / item.size.width, room.height / item.size.height)
        ZStack {
            if format != .sticker { PassportGround(backdrop: backdrop, routes: review.routes, lookup: lookup) }
            Group {
                switch item {
                case .spread: BookletSpread(review: review, unit: unit, lookup: lookup)
                case .page(let page): BookletPage(page: page, review: review, unit: unit, lookup: lookup)
                // The film is not an image (`PassportFilm`).
                case .film: Color.clear
                }
            }
            .shadow(color: .black.opacity(format == .sticker || backdrop == .none ? 0 : 0.35), radius: 22, y: 12)
            .scaleEffect(k)
            .frame(width: item.size.width * k, height: item.size.height * k)
        }
        .frame(width: canvas.width, height: canvas.height)
        .environment(\.colorScheme, .dark)
        .environment(\.artProgress, 1)
        .environment(\.bookletPhotos, photos)
        .dynamicTypeSize(.large)
    }
}

/// What lies behind the passport, in an image and in the film.
struct PassportGround: View {
    var backdrop: PassportShareBackdrop
    var routes: [YearInReview.Route]
    var lookup: (String) -> Airport?

    var body: some View {
        switch backdrop {
        case .violet: PassportStage()
        case .light: Color(red: 0.945, green: 0.94, blue: 0.915)
        case .map:
            ZStack {
                Color(red: 0.04, green: 0.05, blue: 0.13)
                RuledWorld(routes: routes, lookup: lookup).scaleEffect(3.4).opacity(0.7)
            }
            .clipped()
        case .none: Color.clear
        }
    }
}

/// One image, drawn only when someone asks for it.
struct PassportImage: Transferable, Sendable {
    var item: PassportShareItem
    var format: PassportShareFormat
    var backdrop: PassportShareBackdrop
    var review: YearInReview
    var unit: DistanceUnit
    var traveller: Traveller
    var photos: [BookletPhoto] = []
    var lookup: @Sendable (String) -> Airport? = PassportStore.bundledAirports

    struct RenderFailed: Error {}

    @MainActor func cgImage() -> CGImage? {
        let renderer = ImageRenderer(content: PassportShareImage(item: item, format: format, backdrop: backdrop, review: review, unit: unit, lookup: lookup, photos: photos)
            .environment(\.traveller, traveller))
        renderer.scale = 3
        renderer.isOpaque = false
        return renderer.cgImage
    }

    @MainActor func png() throws -> Data {
        let data = NSMutableData()
        guard let image = cgImage(),
              let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil) else { throw RenderFailed() }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw RenderFailed() }
        return data as Data
    }

    var fileName: String { YearInReviewFacts.fileName(item.name, year: review.year) }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { try await $0.png() }
            .suggestedFileName { $0.fileName }
    }
}

/// Choosing what to share: the spread, the film and the pages side by side, the format and the backdrop under
/// them, and where it goes. PDF takes the whole booklet. All of it is drawn on the device and goes only where
/// the traveller sends it.
struct PassportShareView: View {
    var review: YearInReview
    var content: BookletContent
    var unit: DistanceUnit
    var lookup: (String) -> Airport?
    var onClose: () -> Void

    @State private var item: PassportShareItem?
    @State private var format = PassportShareFormat.story
    @State private var backdrop = PassportShareBackdrop.violet
    @State private var done: Action?
    @State private var failure: Failure?
    @State private var message: Attachment?
    /// How far the film is, while one of the buttons waits for it.
    @State private var making: (action: Action, share: Double)?
    @State private var work: Task<Void, Never>?
    @Environment(\.traveller) private var traveller

    private enum Action: Hashable { case message, copy, save }
    /// Photos said no, or the picture could not be made.
    private enum Failure { case photos, making }

    init(review: YearInReview, content: BookletContent, unit: DistanceUnit, lookup: @escaping (String) -> Airport?, item: PassportShareItem = .spread, onClose: @escaping () -> Void) {
        self.review = review; self.content = content; self.unit = unit; self.lookup = lookup; self.onClose = onClose
        _item = State(initialValue: item)
    }

    private var items: [PassportShareItem] { [.spread, .film] + content.pages.map(PassportShareItem.page) }
    private var isFilm: Bool { item == .film }
    private var image: PassportImage {
        PassportImage(item: item ?? .spread, format: format, backdrop: format == .sticker ? .none : backdrop, review: review, unit: unit,
                      traveller: traveller, photos: content.photos)
    }
    private var film: PassportFilm {
        PassportFilm(content: content, backdrop: backdrop == .none ? .violet : backdrop, unit: unit, traveller: traveller)
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                ZStack {
                    Text("Share Your Passport").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
                    HStack { StageButton(symbol: "xmark", label: "Close", action: onClose); Spacer() }
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                carousel
                Rectangle().fill(.white.opacity(0.12)).frame(height: 1)
                choices.padding(.vertical, 16)
            }
            .background { PassportStage().clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 38, bottomTrailingRadius: 38, style: .continuous)).ignoresSafeArea(edges: .top) }
            actions
                .frame(maxWidth: 480)
                .padding(.top, 18)
                .padding(.bottom, 14)
        }
        .background(Color.black.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .sensoryFeedback(.success, trigger: done) { _, new in new != nil }
        .alert(failure == .photos ? "Couldn't Save to Photos" : "Couldn't Prepare Your Passport",
               isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {} message: {
            Text(failure == .photos ? "Allow Soma Flight to add photos in Settings, then try again." : "Free up some space on this device, then try again.")
        }
        .onDisappear { work?.cancel() }
        #if os(iOS)
        .sheet(item: $message) { MessageComposer(attachment: $0).ignoresSafeArea() }
        #endif
    }

    private var carousel: some View {
        GeometryReader { geo in
            let canvas = PassportShareFormat.story.canvas(.spread)
            let k = min(geo.size.width * 0.66 / canvas.width, (geo.size.height - 44) / canvas.height)
            let items = items, here = items.firstIndex(of: item ?? .spread) ?? 0
            ScrollViewReader { row in
                ScrollView(.horizontal) {
                    // Every place is there from the start, a page far down the row is drawn when it comes near.
                    HStack(spacing: 16) {
                        ForEach(Array(items.enumerated()), id: \.element) { i, one in
                            ZStack { if abs(i - here) <= 2 { preview(one, k) } }
                                .frame(width: canvas.width * k, height: geo.size.height)
                                .scrollTransition(axis: .horizontal) { $0.scaleEffect($1.isIdentity ? 1 : 0.92).opacity($1.isIdentity ? 1 : 0.7) }
                                .id(one)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(name(one))
                                .accessibilityIdentifier("yearPassport.share.\(one.name)")
                        }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, (geo.size.width - canvas.width * k) / 2, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $item)
                .scrollIndicators(.hidden)
                // `scrollPosition` alone can leave the row on its first page when it opens on another.
                .onAppear { if let item { row.scrollTo(item, anchor: .center) } }
            }
        }
    }

    private func name(_ one: PassportShareItem) -> Text {
        switch one {
        case .spread: title
        case .film: Text("Film")
        case .page(let page): Text(verbatim: BookletPage.heading(page))
        }
    }

    private func preview(_ one: PassportShareItem, _ k: CGFloat) -> some View {
        let size = one == .film ? PassportFilm.canvas : format.canvas(one)
        let fit = min(1, PassportShareFormat.story.canvas(one).height / size.height)
        let plain = one != .film && (format == .sticker || backdrop == .none)
        return Group {
            if one == .film {
                FilmPreview(content: content, backdrop: backdrop, unit: unit, lookup: lookup, plays: isFilm)
            } else {
                PassportShareImage(item: one, format: format, backdrop: plain ? .none : backdrop, review: review, unit: unit, lookup: lookup, photos: content.photos)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: plain ? 0 : 26, style: .continuous))
        .overlay { if !plain { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white.opacity(0.2), lineWidth: 1) } }
        .overlay(alignment: .topTrailing) {
            if one == .film {
                Image(systemName: "play.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 38, height: 38).background(Circle().fill(.black.opacity(0.4))).padding(14)
            }
        }
        .scaleEffect(k * fit)
        .frame(width: size.width * k * fit, height: size.height * k * fit)
        .animation(.smooth(duration: 0.3), value: format)
    }

    private var choices: some View {
        HStack(spacing: 10) {
            ForEach(PassportShareFormat.allCases) { f in
                choice(on: format == f && !isFilm, label: f.label) { format = f } content: {
                    Image(systemName: f.symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(.white)
                }
                // A film has one shape.
                .disabled(isFilm)
                .opacity(isFilm ? 0.4 : 1)
            }
            Rectangle().fill(.white.opacity(0.2)).frame(width: 1, height: 34).padding(.horizontal, 3)
            ForEach(PassportShareBackdrop.allCases) { b in
                let off = isFilm ? b == .none : format == .sticker
                choice(on: !off && (isFilm ? film.backdrop : backdrop) == b, label: b.label) { backdrop = b } content: {
                    switch b {
                    case .violet: Circle().fill(LinearGradient(colors: [Color(red: 0.53, green: 0.37, blue: 0.89), Color(red: 0.15, green: 0.11, blue: 0.38)], startPoint: .leading, endPoint: .trailing)).padding(4)
                    case .light: Circle().fill(Color(red: 0.945, green: 0.94, blue: 0.915)).padding(4)
                    case .map: Circle().fill(Color(red: 0.04, green: 0.05, blue: 0.13)).padding(4).overlay { Image(systemName: "globe.americas.fill").font(.system(size: 18)).foregroundStyle(Booklet.lavender) }
                    case .none: Image(systemName: "circle.slash").font(.system(size: 19, weight: .medium)).foregroundStyle(.white)
                    }
                }
                .disabled(off)
                .opacity(off ? 0.4 : 1)
            }
        }
    }

    private func choice(on: Bool, label: LocalizedStringKey, action: @escaping () -> Void, @ViewBuilder content: () -> some View) -> some View {
        Button(action: action) {
            content()
                .frame(width: 38, height: 38)
                .background(Circle().fill(.white.opacity(0.1)))
                .overlay(Circle().strokeBorder(on ? Booklet.lavender : .clear, lineWidth: 2.5))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Where it goes

    private var actions: some View {
        HStack(alignment: .top, spacing: 0) {
            #if os(iOS)
            if MFMessageComposeViewController.canSendText(), MFMessageComposeViewController.canSendAttachments() {
                action(.message, "Message", "message.fill", tint: Color(red: 0.20, green: 0.78, blue: 0.35))
            }
            #endif
            action(.copy, done == .copy ? "Copied" : "Copy", done == .copy ? "checkmark" : "doc.on.doc")
            #if os(iOS)
            action(.save, done == .save ? "Saved" : "Save", done == .save ? "checkmark" : "square.and.arrow.down")
            #endif
            // The whole booklet, whatever the picture chosen.
            ShareLink(item: PassportBook(content: content, unit: unit, traveller: traveller), preview: SharePreview(title)) { tile("PDF", "book.closed", nil) }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
            Group {
                if isFilm {
                    ShareLink(item: film, preview: SharePreview(title)) { tile("More", "square.and.arrow.up", nil) }
                } else {
                    ShareLink(item: image, preview: SharePreview(title)) { tile("More", "square.and.arrow.up", nil) }
                }
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 12)
    }

    private var title: Text { Text(verbatim: YearInReviewFacts.title(review.year)) }

    private func action(_ action: Action, _ label: LocalizedStringKey, _ symbol: String, tint: Color? = nil) -> some View {
        Button { run(action) } label: {
            tile(label, symbol, tint, waiting: making?.action == action ? making?.share : nil)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .disabled(making != nil)
        .accessibilityValue(making?.action == action ? Text("In progress") : Text(verbatim: ""))
    }

    private func tile(_ label: LocalizedStringKey, _ symbol: String, _ tint: Color?, waiting: Double? = nil) -> some View {
        VStack(spacing: 7) {
            Group {
                if let waiting {
                    Circle().trim(from: 0, to: max(0.04, waiting)).stroke(.white, style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                        .rotationEffect(.degrees(-90)).frame(width: 22, height: 22)
                        .animation(.linear(duration: 0.2), value: waiting)
                } else {
                    Image(systemName: symbol).font(.system(size: 19, weight: .medium)).contentTransition(.symbolEffect(.replace))
                }
            }
            .frame(width: 46, height: 46)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tint ?? .white.opacity(0.13)))
            Text(label).font(.system(size: 13.5)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .foregroundStyle(.white)
        .contentShape(Rectangle())
    }

    private func show(_ action: Action) {
        withAnimation(.smooth(duration: 0.2)) { done = action }
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            withAnimation(.smooth(duration: 0.2)) { if done == action { done = nil } }
        }
    }

    /// Draws the image, or makes the film with its button counting up, then hands it over.
    private func run(_ action: Action) {
        work = Task {
            do {
                let ready: Attachment
                if isFilm {
                    let film = film
                    making = (action, 0)
                    defer { making = nil }
                    let url = try await FilmDesk.shared.file(for: film) { share in
                        Task { @MainActor in if making?.action == action { making?.share = share } }
                    }
                    ready = Attachment(url: url, data: nil, type: .mpeg4Movie, name: film.fileName)
                } else {
                    ready = Attachment(url: nil, data: try image.png(), type: .png, name: image.fileName)
                }
                try Task.checkCancellation()
                switch action {
                case .message: message = ready
                case .copy:
                    try copy(ready)
                    show(.copy)
                case .save:
                    #if os(iOS)
                    // Asks to add to the photo library, never to read it, the first time Save is tapped.
                    guard [.authorized, .limited].contains(await PHPhotoLibrary.requestAuthorization(for: .addOnly)) else { failure = .photos; return }
                    try await PassportPhotoSaver.add(ready)
                    show(.save)
                    #endif
                }
            } catch is CancellationError {} catch { failure = .making }
        }
    }

    private func copy(_ ready: Attachment) throws {
        let data = try ready.bytes()
        #if os(iOS)
        UIPasteboard.general.setData(data, forPasteboardType: ready.type.identifier)
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(data, forType: NSPasteboard.PasteboardType(ready.type.identifier))
        #endif
    }
}

/// What leaves the share screen: an image in memory or a film on disk.
struct Attachment: Identifiable, Sendable {
    let id = UUID()
    var url: URL?
    var data: Data?
    var type: UTType
    var name: String

    func bytes() throws -> Data {
        if let data { return data }
        guard let url else { throw PassportFilm.Failed() }
        return try Data(contentsOf: url, options: .mappedIfSafe)
    }
}

#if os(iOS)
/// Off the main actor: Photos calls its change block on a queue of its own.
private enum PassportPhotoSaver {
    nonisolated static func add(_ one: Attachment) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            if let url = one.url { request.addResource(with: .video, fileURL: url, options: nil) }
            if let data = one.data { request.addResource(with: .photo, data: data, options: nil) }
        }
    }
}

/// Apple's own message sheet with the image or the film attached.
private struct MessageComposer: UIViewControllerRepresentable {
    var attachment: Attachment
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let controller = MFMessageComposeViewController()
        controller.messageComposeDelegate = context.coordinator
        if let data = try? attachment.bytes() { controller.addAttachmentData(data, typeIdentifier: attachment.type.identifier, filename: attachment.name) }
        return controller
    }

    func updateUIViewController(_ controller: MFMessageComposeViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator { dismiss() } }

    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let done: () -> Void
        init(done: @escaping () -> Void) { self.done = done }
        func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) { done() }
    }
}
#endif
