import AVFoundation
import CoreImage
import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

/// When each page shows in the film, in seconds. Pure, so the tests and the preview read it.
struct FilmScript: Equatable {
    /// The booklet's closing spread (`BookletContent.last`).
    var last: Int
    static let cover = 1.1, hold = 1.3, turn = 0.7, end = 1.9
    static let fps: Int32 = 30

    var duration: Double { Self.cover + Double(last) * Self.turn + Double(max(0, last - 1)) * Self.hold + Self.end }
    var frames: Int { Int((duration * Double(Self.fps)).rounded()) }

    /// Where the booklet lies at `t`: still on a page, or on its way to the next, slow at both ends.
    func position(at t: Double) -> Double {
        let run = t - Self.cover
        guard run > 0, last > 0 else { return 0 }
        let leg = Self.turn + Self.hold, n = Int(run / leg)
        guard n < last else { return Double(last) }
        let x = min(1, (run - Double(n) * leg) / Self.turn)
        return Double(n) + x * x * (3 - 2 * x)
    }
}

/// The geometry of a leaf seen on the page: what `rotation3DEffect` draws on screen, as four corners for the
/// film. Points, y down, from the middle of the booklet's stage.
enum FilmGeometry {
    static let perspective = 0.42

    /// A point of a leaf, `x` from its spine and `y` from its middle, once the leaf is `turn` over and the booklet
    /// lies in `pose`, `k` times its size.
    static func project(_ p: CGPoint, turn: Double, pose: BookletMotion.Pose, k: Double) -> CGPoint {
        let a = .pi * turn, z = p.x * sin(a)
        let near = 1 / (1 - z * perspective / max(Booklet.leaf.width, Booklet.leaf.height))
        let x = p.x * cos(a) * near * k * pose.scale, y = p.y * near * k * pose.scale
        let q = pose.turn * .pi / 180
        return CGPoint(x: x * cos(q) - y * sin(q) + k * pose.x, y: x * sin(q) + y * cos(q) + k * pose.y)
    }
}

/// The passport turning its own pages, as a video to send: 1080 x 1920, 30 frames a second, no sound. Its pages
/// are drawn once, then only moved, so a film takes seconds. Made on the device, kept in the temporary folder.
struct PassportFilm: Transferable, Sendable {
    var content: BookletContent
    var backdrop: PassportShareBackdrop
    var unit: DistanceUnit
    var traveller: Traveller
    var lookup: @Sendable (String) -> Airport? = PassportStore.bundledAirports
    /// Pixels per point: 3 for 1080 x 1920; the tests make a small one.
    var scale: CGFloat = 3

    struct Failed: Error {}
    static let canvas = CGSize(width: 360, height: 640)
    /// The booklet's size on the canvas, and where its middle lies.
    static let k = 0.82, centre = CGPoint(x: 180, y: 306)

    var script: FilmScript { FilmScript(last: content.last) }
    var fileName: String { YearInReviewFacts.fileName("film", year: content.review?.year, type: "mp4") }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .mpeg4Movie) { SentTransferredFile(try await FilmDesk.shared.file(for: $0)) }
            .suggestedFileName { $0.fileName }
    }

    /// Two films with the same key are the same film.
    var key: String {
        [content.review.map { "\($0.year ?? 0)-\($0.flights)-\($0.distanceKm)-\($0.airlines.count)" } ?? "", content.photos.map(\.id.uuidString).joined(), backdrop.rawValue,
         unit.rawValue, traveller.name ?? "", String(traveller.photo?.count ?? 0), "\(scale)"].joined(separator: "|")
    }

    // MARK: Drawing

    /// Every picture the film moves about.
    private struct Sheets: @unchecked Sendable {
        var ground: CIImage
        var fronts: [CIImage]
        var backs: [CIImage]
        var cover: CIImage
        var shade: CIImage
    }

    /// Clear points around a leaf's picture, so its edge stays smooth once turned.
    private static let rim: CGFloat = 3
    private static let coverRim: CGFloat = 70

    @MainActor private func draw(_ view: some View, scale: CGFloat) throws -> CIImage {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .dark).environment(\.artProgress, 1)
            .environment(\.bookletPhotos, content.photos).environment(\.traveller, traveller))
        renderer.scale = scale
        renderer.isOpaque = false
        guard let image = renderer.cgImage else { throw Failed() }
        return CIImage(cgImage: image)
    }

    @MainActor private func sheets() async throws -> Sheets {
        guard let review = content.review else { throw Failed() }
        let last = content.last, leaf = Booklet.leaf
        let ground = try draw(FilmGround(review: review, backdrop: backdrop, lookup: lookup), scale: scale)
        var fronts: [CIImage] = [], backs: [CIImage] = []
        for i in 0...last {
            // The spreads show smaller than a page: drawn nearer their size, their fine lines stay clean.
            let s = scale * Self.k * (BookletMotion.isSpread(i, last: last) ? 0.8 : 1.05)
            let onSpread = i == 0 || i == last - 1
            fronts.append(try draw(LeafFront(index: i, content: content, unit: unit, lookup: lookup).frame(width: leaf.width, height: leaf.height).padding(Self.rim), scale: s))
            backs.append(try draw(LeafBack(index: i, content: content, lookup: lookup).frame(width: leaf.width, height: leaf.height).padding(Self.rim),
                                  scale: scale * Self.k * (onSpread ? 0.8 : 1.05)))
            await Task.yield()
            try Task.checkCancellation()
        }
        let cover = try draw(BookletCover.shape.fill(Color(red: 0.12, green: 0.05, blue: 0.24)).frame(width: leaf.width, height: leaf.height - 4)
            .shadow(color: .black.opacity(0.34), radius: 26, y: 14).padding(Self.coverRim), scale: scale * Self.k)
        let shade = try draw(LeafShade().frame(width: leaf.width, height: leaf.height).padding(Self.rim), scale: scale * Self.k * 0.5)
        return Sheets(ground: ground, fronts: fronts, backs: backs, cover: cover, shade: shade)
    }

    // MARK: Frames

    /// The picture at `position`.
    private static func frame(_ sheets: Sheets, position: Double, last: Int, scale: CGFloat) -> CIImage {
        let pose = BookletMotion.pose(position, last: last), leaf = Booklet.leaf
        let height = canvas.height * scale

        /// `image` laid on the rectangle `rect` of a leaf, `turn` over.
        func lay(_ image: CIImage, _ rect: CGRect, turn: Double, mirrored: Bool = false) -> CIImage {
            func at(_ x: CGFloat, _ y: CGFloat) -> CIVector {
                let p = FilmGeometry.project(CGPoint(x: x, y: y), turn: turn, pose: pose, k: k)
                return CIVector(x: (centre.x + p.x) * scale, y: height - (centre.y + p.y) * scale)
            }
            let left = mirrored ? rect.maxX : rect.minX, right = mirrored ? rect.minX : rect.maxX
            return image.applyingFilter("CIPerspectiveTransform", parameters: [
                "inputTopLeft": at(left, rect.minY), "inputTopRight": at(right, rect.minY),
                "inputBottomLeft": at(left, rect.maxY), "inputBottomRight": at(right, rect.maxY),
            ])
        }
        func dimmed(_ image: CIImage, _ light: Double) -> CIImage {
            image.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: light, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: light, z: 0, w: 0),
                                                               "inputBVector": CIVector(x: 0, y: 0, z: light, w: 0)])
        }
        func faded(_ image: CIImage, _ alpha: Double) -> CIImage {
            image.applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: alpha)])
        }

        let sheet = CGRect(x: 0, y: -leaf.height / 2, width: leaf.width, height: leaf.height)
        let page = sheet.insetBy(dx: -rim, dy: -rim)
        let edge = BookletMotion.coverEdge(at: position, last: last)
        let board = sheet.insetBy(dx: 0, dy: 2).insetBy(dx: -coverRim, dy: -coverRim).offsetBy(dx: edge, dy: 0)
        var out = lay(sheets.cover, board, turn: 0).composited(over: sheets.ground)

        let nearest = Int(position.rounded()), lifted = Int(position)
        let order = (max(0, nearest - 2)...min(last, nearest + 2)).sorted {
            BookletMotion.depth(of: $0, at: position, lifted: lifted) < BookletMotion.depth(of: $1, at: position, lifted: lifted)
        }
        for i in order {
            let turn = BookletMotion.turn(of: i, at: position, last: last)
            // Edge on, a leaf has no face to show.
            guard abs(cos(.pi * turn)) > 0.012 else { continue }
            let shade = BookletMotion.shade(on: i, at: position)
            // Wholly in the shade of the leaf that still covers it: nothing to draw.
            if shade >= 1, turn == 0, i > lifted + 1 { continue }
            let back = turn > 0.5, light = 1 - 0.3 * sin(.pi * turn)
            var image = lay(back ? sheets.backs[i] : sheets.fronts[i], page, turn: turn, mirrored: back)
            if light < 0.999 { image = dimmed(image, light) }
            out = image.composited(over: out)
            if shade > 0.001 { out = faded(lay(sheets.shade, page, turn: turn), shade).composited(over: out) }
        }
        return out.cropped(to: CGRect(x: 0, y: 0, width: canvas.width * scale, height: height))
    }

    /// Writes the film at `url`; `progress` goes from 0 to 1.
    func write(to url: URL, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        let sheets = try await sheets()
        try await Self.encode(sheets, script: script, scale: scale, to: url, progress: progress)
    }

    @concurrent private static func encode(_ sheets: Sheets, script: FilmScript, scale: CGFloat, to url: URL, progress: @Sendable (Double) -> Void) async throws {
        try? FileManager.default.removeItem(at: url)
        let width = Int(canvas.width * scale), height = Int(canvas.height * scale)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                                        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 5 * width * height / 2, AVVideoExpectedSourceFrameRateKey: FilmScript.fps],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: String](),
        ])
        guard writer.canAdd(input) else { throw Failed() }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? Failed() }
        writer.startSession(atSourceTime: .zero)
        // Blended as the screen blends: in sRGB as it is, not in linear light.
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let context = CIContext(options: [.workingColorSpace: space, .cacheIntermediates: false])
        var held: (position: Double, buffer: CVPixelBuffer)?
        do {
            for n in 0..<script.frames {
                while !input.isReadyForMoreMediaData {
                    guard writer.status == .writing else { throw writer.error ?? Failed() }
                    try await Task.sleep(for: .milliseconds(3))
                }
                try Task.checkCancellation()
                let position = script.position(at: Double(n) / Double(FilmScript.fps))
                // A page that lies still is the frame before.
                if held?.position != position {
                    guard let pool = adaptor.pixelBufferPool else { throw writer.error ?? Failed() }
                    var made: CVPixelBuffer?
                    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
                    guard let buffer = made else { throw Failed() }
                    autoreleasepool {
                        context.render(frame(sheets, position: position, last: script.last, scale: scale), to: buffer,
                                       bounds: CGRect(x: 0, y: 0, width: width, height: height), colorSpace: space)
                    }
                    held = (position, buffer)
                }
                guard let buffer = held?.buffer, adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: FilmScript.fps)) else {
                    throw writer.error ?? Failed()
                }
                if n % 10 == 0 { progress(Double(n) / Double(script.frames)) }
            }
        } catch {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue(script.frames), timescale: FilmScript.fps))
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Failed() }
        progress(1)
    }
}

/// What the booklet lies on in the film: the backdrop and whose passport it is.
struct FilmGround: View {
    var review: YearInReview
    var backdrop: PassportShareBackdrop
    var lookup: (String) -> Airport?

    var body: some View {
        ZStack(alignment: .bottom) {
            PassportGround(backdrop: backdrop == .none ? .violet : backdrop, routes: review.routes, lookup: lookup)
            PassportOwner(year: review.year, ink: backdrop == .light ? Color(red: 0.13, green: 0.08, blue: 0.27) : .white)
                .padding(.horizontal, 20)
                .padding(.bottom, 34)
        }
        .frame(width: PassportFilm.canvas.width, height: PassportFilm.canvas.height)
    }
}

/// The film as the share screen shows it: the same script over the live booklet.
struct FilmPreview: View {
    var content: BookletContent
    var backdrop: PassportShareBackdrop
    var unit: DistanceUnit
    var lookup: (String) -> Airport?
    var plays: Bool
    @State private var began = Date.now
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let script = FilmScript(last: content.last), moves = plays && !reduceMotion
        ZStack {
            if let review = content.review { FilmGround(review: review, backdrop: backdrop, lookup: lookup) }
            TimelineView(.animation(minimumInterval: 1 / 60, paused: !moves)) { context in
                let t = moves ? context.date.timeIntervalSince(began).truncatingRemainder(dividingBy: script.duration) : 0
                let position = script.position(at: max(0, t))
                BookletStack(content: content, position: position, page: Int(position.rounded()), lifted: Int(position), unit: unit, lookup: lookup, k: PassportFilm.k)
                    .position(PassportFilm.centre)
            }
        }
        .frame(width: PassportFilm.canvas.width, height: PassportFilm.canvas.height)
        .clipped()
        .environment(\.colorScheme, .dark)
        .onChange(of: plays) { began = .now }
    }
}

/// Makes each film once: Save, Message and Share after it take the same file. Holds the latest one only.
actor FilmDesk {
    static let shared = FilmDesk()
    private var latest: (key: String, task: Task<URL, any Error>)?

    func file(for film: PassportFilm, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> URL {
        let key = film.key
        if let latest, latest.key == key, let url = try? await latest.task.value, FileManager.default.fileExists(atPath: url.path) { return url }
        latest?.task.cancel()
        let folder = FileManager.default.temporaryDirectory.appending(path: "PassportFilm", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: film.fileName)
        let task = Task { try await film.write(to: url, progress: progress); return url }
        latest = (key, task)
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }
}

// MARK: - The booklet on paper

/// The whole booklet as a PDF, a page per leaf in its own lines, to print or keep.
struct PassportBook: Transferable, Sendable {
    var content: BookletContent
    var unit: DistanceUnit
    var traveller: Traveller
    var lookup: @Sendable (String) -> Airport? = PassportStore.bundledAirports

    var fileName: String { YearInReviewFacts.fileName("booklet", year: content.review?.year, type: "pdf") }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .pdf) { try await $0.pdf() }.suggestedFileName { $0.fileName }
    }

    @MainActor func pdf() throws -> Data {
        guard let review = content.review else { throw PassportFilm.Failed() }
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData), let context = CGContext(consumer: consumer, mediaBox: nil, nil) else { throw PassportFilm.Failed() }
        func add(_ view: some View) {
            ImageRenderer(content: view.environment(\.colorScheme, .dark).environment(\.artProgress, 1)
                .environment(\.bookletPhotos, content.photos).environment(\.traveller, traveller)).render { size, draw in
                var box = CGRect(origin: .zero, size: size)
                context.beginPage(mediaBox: &box)
                draw(context)
                context.endPage()
            }
        }
        add(BookletCover(mark: content.mark))
        add(BookletSpread(review: review, unit: unit, lookup: lookup))
        for page in content.pages { add(BookletPage(page: page, review: review, unit: unit, lookup: lookup)) }
        context.closePDF()
        guard data.length > 0 else { throw PassportFilm.Failed() }
        return data as Data
    }
}
