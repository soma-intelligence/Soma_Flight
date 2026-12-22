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

/// What can be shared of a year's passport: the open spread, or one of its pages.
enum PassportShareItem: Hashable, Identifiable, Sendable {
    case spread, page(YearInReview.Page)

    var id: String { name }
    var name: String {
        switch self {
        case .spread: "spread"
        case .page(let page): page.rawValue
        }
    }

    /// Its size on its own, in the booklet's points.
    var size: CGSize {
        switch self {
        case .spread: CGSize(width: Booklet.leaf.height, height: Booklet.leaf.width * 2)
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

    var body: some View {
        let canvas = format.canvas(item)
        let room = format == .sticker ? canvas : CGSize(width: canvas.width * 0.84, height: canvas.height * 0.86)
        let k = min(room.width / item.size.width, room.height / item.size.height)
        ZStack {
            if format != .sticker { ground }
            Group {
                switch item {
                case .spread: BookletSpread(review: review, unit: unit, lookup: lookup)
                case .page(let page): BookletPage(page: page, review: review, unit: unit, lookup: lookup)
                }
            }
            .shadow(color: .black.opacity(format == .sticker || backdrop == .none ? 0 : 0.35), radius: 22, y: 12)
            .scaleEffect(k)
            .frame(width: item.size.width * k, height: item.size.height * k)
        }
        .frame(width: canvas.width, height: canvas.height)
        .environment(\.colorScheme, .dark)
        .environment(\.artProgress, 1)
    }

    @ViewBuilder private var ground: some View {
        switch backdrop {
        case .violet: PassportStage()
        case .light: Color(red: 0.945, green: 0.94, blue: 0.915)
        case .map:
            ZStack {
                Color(red: 0.04, green: 0.05, blue: 0.13)
                RuledWorld(routes: review.routes, lookup: lookup).scaleEffect(3.4).opacity(0.7)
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
    var lookup: @Sendable (String) -> Airport? = PassportStore.bundledAirports

    struct RenderFailed: Error {}

    @MainActor func cgImage() -> CGImage? {
        let renderer = ImageRenderer(content: PassportShareImage(item: item, format: format, backdrop: backdrop, review: review, unit: unit, lookup: lookup)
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

/// Choosing what to share: the spread and the pages side by side, the format and the backdrop under them, and
/// where it goes. The image is drawn on the device and goes only where the traveller sends it.
struct PassportShareView: View {
    var review: YearInReview
    var unit: DistanceUnit
    var lookup: (String) -> Airport?
    var onClose: () -> Void

    @State private var item: PassportShareItem? = .spread
    @State private var format = PassportShareFormat.story
    @State private var backdrop = PassportShareBackdrop.violet
    @State private var done: Action?
    @State private var failed = false
    @State private var message: MessageImage?
    @Environment(\.traveller) private var traveller

    private enum Action: Hashable { case copy, save }
    private struct MessageImage: Identifiable { var id = UUID(); var png: Data; var name: String }

    private var items: [PassportShareItem] { [.spread] + review.pages.map(PassportShareItem.page) }
    private var image: PassportImage {
        PassportImage(item: item ?? .spread, format: format, backdrop: format == .sticker ? .none : backdrop, review: review, unit: unit, traveller: traveller)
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
                .padding(.top, 18)
                .padding(.bottom, 14)
        }
        .background(Color.black.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .sensoryFeedback(.success, trigger: done) { _, new in new != nil }
        .alert("Couldn't Save the Image", isPresented: $failed) {} message: { Text("Allow Soma Flight to add photos in Settings, then try again.") }
        #if os(iOS)
        .sheet(item: $message) { MessageComposer(png: $0.png, name: $0.name).ignoresSafeArea() }
        #endif
    }

    private var carousel: some View {
        GeometryReader { geo in
            let canvas = PassportShareFormat.story.canvas(.spread)
            let k = min(geo.size.width * 0.66 / canvas.width, (geo.size.height - 44) / canvas.height)
            ScrollView(.horizontal) {
                HStack(spacing: 16) {
                    ForEach(items) { one in
                        preview(one, k)
                            .frame(width: canvas.width * k, height: geo.size.height)
                            .scrollTransition(axis: .horizontal) { $0.scaleEffect($1.isIdentity ? 1 : 0.92).opacity($1.isIdentity ? 1 : 0.7) }
                            .id(one)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(Text(verbatim: YearInReviewFacts.title(review.year)))
                            .accessibilityIdentifier("yearPassport.share.\(one.name)")
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, (geo.size.width - canvas.width * k) / 2, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $item)
            .scrollIndicators(.hidden)
        }
    }

    private func preview(_ one: PassportShareItem, _ k: CGFloat) -> some View {
        let size = format.canvas(one), fit = min(1, PassportShareFormat.story.canvas(one).height / size.height)
        let plain = format == .sticker || backdrop == .none
        return PassportShareImage(item: one, format: format, backdrop: plain ? .none : backdrop, review: review, unit: unit, lookup: lookup)
            .clipShape(RoundedRectangle(cornerRadius: plain ? 0 : 26, style: .continuous))
            .overlay { if !plain { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white.opacity(0.2), lineWidth: 1) } }
            .scaleEffect(k * fit)
            .frame(width: size.width * k * fit, height: size.height * k * fit)
            .animation(.smooth(duration: 0.3), value: format)
    }

    private var choices: some View {
        HStack(spacing: 10) {
            ForEach(PassportShareFormat.allCases) { f in
                choice(on: format == f, label: f.label) { format = f } content: {
                    Image(systemName: f.symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(.white)
                }
            }
            Rectangle().fill(.white.opacity(0.2)).frame(width: 1, height: 34).padding(.horizontal, 3)
            ForEach(PassportShareBackdrop.allCases) { b in
                choice(on: format != .sticker && backdrop == b, label: b.label) { backdrop = b } content: {
                    switch b {
                    case .violet: Circle().fill(LinearGradient(colors: [Color(red: 0.53, green: 0.37, blue: 0.89), Color(red: 0.15, green: 0.11, blue: 0.38)], startPoint: .leading, endPoint: .trailing)).padding(4)
                    case .light: Circle().fill(Color(red: 0.945, green: 0.94, blue: 0.915)).padding(4)
                    case .map: Circle().fill(Color(red: 0.04, green: 0.05, blue: 0.13)).padding(4).overlay { Image(systemName: "globe.americas.fill").font(.system(size: 18)).foregroundStyle(Booklet.lavender) }
                    case .none: Image(systemName: "circle.slash").font(.system(size: 19, weight: .medium)).foregroundStyle(.white)
                    }
                }
                .disabled(format == .sticker)
                .opacity(format == .sticker ? 0.4 : 1)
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
                action("Message", "message.fill", tint: Color(red: 0.20, green: 0.78, blue: 0.35)) {
                    if let png = try? image.png() { message = MessageImage(png: png, name: image.fileName) }
                }
            }
            #endif
            action(done == .copy ? "Copied" : "Copy", done == .copy ? "checkmark" : "doc.on.doc") { copy() }
            #if os(iOS)
            action(done == .save ? "Saved" : "Save", done == .save ? "checkmark" : "square.and.arrow.down") { Task { await save() } }
            #endif
            ShareLink(item: image, preview: SharePreview(Text(verbatim: YearInReviewFacts.title(review.year)))) { tile("More", "square.and.arrow.up", nil) }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 12)
    }

    private func action(_ label: LocalizedStringKey, _ symbol: String, tint: Color? = nil, run: @escaping () -> Void) -> some View {
        Button(action: run) { tile(label, symbol, tint) }.buttonStyle(.plain).frame(maxWidth: .infinity)
    }

    private func tile(_ label: LocalizedStringKey, _ symbol: String, _ tint: Color?) -> some View {
        VStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: 19, weight: .medium)).contentTransition(.symbolEffect(.replace))
                .frame(width: 46, height: 46)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tint ?? .white.opacity(0.13)))
            Text(label).font(.system(size: 13.5))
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

    private func copy() {
        guard let png = try? image.png() else { return }
        #if os(iOS)
        UIPasteboard.general.setData(png, forPasteboardType: UTType.png.identifier)
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(png, forType: .png)
        #endif
        show(.copy)
    }

    #if os(iOS)
    /// Asks to add to the photo library, never to read it, the first time Save is tapped.
    private func save() async {
        guard let png = try? image.png() else { return }
        guard [.authorized, .limited].contains(await PHPhotoLibrary.requestAuthorization(for: .addOnly)) else { failed = true; return }
        do {
            try await PassportPhotoSaver.add(png)
            show(.save)
        } catch { failed = true }
    }
    #endif
}

#if os(iOS)
/// Off the main actor: Photos calls its change block on a queue of its own.
private enum PassportPhotoSaver {
    nonisolated static func add(_ png: Data) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .photo, data: png, options: nil)
        }
    }
}

/// Apple's own message sheet with the image attached.
private struct MessageComposer: UIViewControllerRepresentable {
    var png: Data
    var name: String
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let controller = MFMessageComposeViewController()
        controller.messageComposeDelegate = context.coordinator
        controller.addAttachmentData(png, typeIdentifier: UTType.png.identifier, filename: name)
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
