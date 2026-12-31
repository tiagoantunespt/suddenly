import CoreGraphics
import CryptoKit
import Foundation

/// A comic taken apart the way a web page can put it back together: finished pages, the same pages without their
/// lettering, and every balloon as a picture of its own, so a reader can bring them in one by one.
public final class Edition: @unchecked Sendable {
    /// Where things are is in fractions of the page, from the top left. Pictures go by their SHA-256.
    public struct Manifest: Codable, Sendable {
        public var book: UUID?
        public var title: String
        public var right_to_left: Bool
        public var pages: [Page]
    }
    public struct Page: Codable, Sendable {
        public var w: Double, h: Double
        public var image: String
        public var art: String?
        public var panels: [Panel]
        public var letters: [Letter]
    }
    public struct Panel: Codable, Sendable {
        public var points: [[Double]]
        public var box: [Double]
        public var words: String
    }
    public struct Letter: Codable, Sendable {
        public var image: String
        public var box: [Double]
        public var panel: Int?
        public var kind: String
        public var text: String
    }

    public private(set) var manifest: Manifest
    /// Kept on disk, since the pages of a long book together don't fit in memory.
    private let folder: URL

    public init(_ comic: Comic, store: AssetStore, book: UUID? = nil, progress: (Double) throws -> Void = { _ in }) throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("Suddenly-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let title = comic.title.trimmingCharacters(in: .whitespacesAndNewlines)
        manifest = Manifest(
            book: book, title: title.isEmpty ? "Untitled" : String(title.prefix(120)), right_to_left: comic.style.rightToLeft, pages: [])
        for (i, page) in comic.pages.enumerated() {
            try progress(Double(i) / Double(comic.pages.count))
            manifest.pages.append(try autoreleasepool { try take(page, of: comic, store) })
        }
        try progress(1)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    public func data(_ hash: String) throws -> Data { try Data(contentsOf: folder.appendingPathComponent(hash)) }

    private func keep(_ data: Data?) throws -> String {
        guard let data else { throw Exporter.Failure.couldNotDraw }
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        try data.write(to: folder.appendingPathComponent(hash))
        return hash
    }

    private func take(_ page: ComicCore.Page, of comic: Comic, _ store: AssetStore) throws -> Page {
        let size = comic.size
        let scale = min(4, 2400 / max(size.width, size.height))
        guard let sheet = Sheet(comic, scale: scale) else { throw Exporter.Failure.couldNotDraw }
        let renderer = PageRenderer(comic, store: store)
        let closeUps = comic.closeUps(of: page)
        let layout = comic.layout(page)
        func box(_ r: CGRect) -> [Double] { [r.minX / size.width, r.minY / size.height, r.width / size.width, r.height / size.height] }

        // Stickers under all the lettering are part of the art. One stuck on top of a balloon has to come in after it.
        let inside = Set(page.figures.map(\.id))
        let over = page.elements.filter { !inside.contains($0.id) }
        let lettering = over[(over.firstIndex { !$0.isSticker } ?? over.count)...]

        renderer.draw(page, in: sheet.ctx, scale: scale)
        let whole = try keep(sheet.ctx.makeImage().flatMap(Exporter.jpeg))
        var out = Page(
            w: size.width, h: size.height, image: whole, art: nil,
            panels: closeUps.map { c in
                Panel(points: c.panel.outline.points.map { [$0.x / size.width, $0.y / size.height] }, box: box(c.rect), words: c.words)
            }, letters: [])
        guard !lettering.isEmpty else { return out }
        sheet.clear()
        renderer.hidden = Set(lettering.map(\.id))
        renderer.draw(page, in: sheet.ctx, scale: scale)
        out.art = try keep(sheet.ctx.makeImage().flatMap(Exporter.jpeg))

        var drawn = Set<UUID>()
        for e in lettering where !drawn.contains(e.id) {
            var ids: Set<UUID> = [e.id]
            var kind = "sticker"
            var text = ""
            switch e {
            case .balloon(let b):
                // Joined balloons are one shape, so they come in together.
                let family = PageRenderer.family(of: b, in: page)
                ids = Set(family.map(\.id))
                // Words under a picture are to a reader what a caption is, and readers from before there were any know that one.
                kind = (b.kind == .plain ? .caption : b.kind).rawValue
                text = family.map(\.text).joined(separator: " ").replacingOccurrences(of: "*", with: "")
            case .effect(let x):
                kind = "effect"
                text = x.text
            case .sticker: break
            }
            drawn.formUnion(ids)
            renderer.hidden = Set(page.elements.map(\.id)).subtracting(ids)
            sheet.clear()
            renderer.drawElements(of: page, in: sheet.ctx, scale: scale)
            guard let ink = sheet.inked, let image = sheet.ctx.makeImage()?.cropping(to: ink) else { continue }
            let place = CGRect(
                x: ink.minX / sheet.scale.width, y: ink.minY / sheet.scale.height, width: ink.width / sheet.scale.width,
                height: ink.height / sheet.scale.height)
            let panel = layout.home(of: e).flatMap { p in closeUps.firstIndex { $0.panel.id == p.id } }
            out.letters.append(
                Letter(image: try keep(Exporter.png(image)), box: box(place), panel: panel, kind: kind, text: String(text.prefix(1000))))
        }
        return out
    }

    /// One bitmap the size of a page, used over and over.
    private struct Sheet {
        let ctx: CGContext, scale: CGSize, page: CGRect

        init?(_ comic: Comic, scale k: CGFloat) {
            let w = Int((comic.size.width * k).rounded())
            let h = Int((comic.size.height * k).rounded())
            guard w > 0, h > 0,
                let ctx = CGContext(
                    data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            scale = CGSize(width: CGFloat(w) / comic.size.width, height: CGFloat(h) / comic.size.height)
            ctx.translateBy(x: 0, y: CGFloat(h))
            ctx.scaleBy(x: scale.width, y: -scale.height)
            self.ctx = ctx
            page = comic.bounds
        }

        func clear() { ctx.clear(page.insetBy(dx: -1, dy: -1)) }

        /// The part of the bitmap with something on it, in pixels from the top left.
        var inked: CGRect? {
            guard let data = ctx.data else { return nil }
            let w = ctx.width
            let h = ctx.height
            let stride = ctx.bytesPerRow
            var left = w
            var right = -1
            var top = h
            var bottom = -1
            for y in 0..<h {
                // Premultiplied, so where there is no ink all four bytes are zero.
                let row = data.advanced(by: y * stride).assumingMemoryBound(to: UInt32.self)
                var x = 0
                while x < w, row[x] == 0 { x += 1 }
                guard x < w else { continue }
                left = min(left, x)
                top = min(top, y)
                bottom = y
                x = w - 1
                while x > right, row[x] == 0 { x -= 1 }
                right = max(right, x)
            }
            return right < 0 ? nil : CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
        }
    }
}
