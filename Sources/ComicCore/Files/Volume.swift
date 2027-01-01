import CoreGraphics
import Foundation

/// A printed book, as far as its cover has to know it: how thick it is.
///
/// The measures and limits are Amazon's: https://kdp.amazon.com/en_US/help/topic/G201953020 for how thick paper is, and
/// https://kdp.amazon.com/en_US/help/topic/G201857950 for how much of it can be bound.
public struct Volume: Codable, Equatable, Hashable, Sendable {
    /// What it is printed with and on, the way Amazon asks for it when a book is set up there.
    public enum Paper: String, Codable, CaseIterable, Sendable {
        case cream, white, groundwood, color, premium

        public var name: String {
            switch self {
            case .cream: "Black ink, cream paper"
            case .white: "Black ink, white paper"
            case .groundwood: "Black ink, groundwood paper"
            case .color: "Standard color"
            case .premium: "Premium color"
            }
        }
        /// Whether everything inside is printed in black ink. Covers are in color all the same.
        public var isBlack: Bool { self != .color && self != .premium }
        /// Of one page, in inches.
        var thickness: CGFloat {
            switch self {
            case .cream: 0.0025
            case .white, .color: 0.002252
            case .groundwood: 0.00235
            case .premium: 0.002347
            }
        }
    }

    public var pages: Int
    public var paper: Paper

    public init(pages: Int, paper: Paper = .cream) {
        self.pages = pages
        self.paper = paper
    }

    /// The book in a few words: “354 pages (black ink, cream paper), with a spine of 0.885 inches”.
    public var described: String {
        "\(pages) page\(pages == 1 ? "" : "s") (\(paper.name.lowercased())), with a spine of \(PageSize.short(spine)) inches"
    }

    /// In points. Every sheet has two sides, so there is always an even number of pages.
    public var spine: CGFloat { CGFloat((pages + 1) / 2 * 2) * paper.thickness * 72 }

    /// How many pages can be bound, by how large they are. nil for a size this paper doesn't come in.
    func bindable(_ size: PageSize) -> ClosedRange<Int>? {
        let wide = size.width / 72
        let isA4 = (8.26...8.3).contains(wide)
        let most: Int
        switch paper {
        case .cream: most = wide > 8.3 ? 550 : isA4 ? 730 : wide > 8.2 ? 750 : 776
        case .white: most = wide > 8.3 ? 590 : isA4 ? 780 : wide > 8.2 ? 800 : 828
        case .groundwood: most = wide > 8.3 ? 578 : isA4 ? 764 : wide > 8.2 ? 784 : 812
        case .color: most = isA4 ? 0 : 600
        case .premium: most = wide > 8.26 ? 590 : wide > 8.2 ? 800 : 828
        }
        return most == 0 ? nil : (paper == .color ? 72 : 24)...most
    }

    /// What keeps Amazon from printing this book in this size, in a sentence. nil when nothing does.
    public func obstacle(_ size: PageSize) -> String? {
        // A4 is a hair over 11.69 inches.
        guard (4...8.5).contains(size.width / 72), (6...11.7).contains(size.height / 72) else {
            return "Amazon prints books from 4 × 6 to 8.5 × 11.69 inches. These pages are \(size.inches)."
        }
        guard let range = bindable(size) else { return "Amazon doesn’t print A4 in standard color. Premium color works." }
        return range.contains(pages)
            ? nil
            : "In this size, Amazon binds \(range.lowerBound) to \(range.upperBound) pages of “\(paper.name)”. This book has \(pages)."
    }

    /// Whether words can go on the spine. On a thinner one they could end up around the corner.
    public var hasWordsOnItsSpine: Bool { pages > 79 }
}

/// A cover the way it is printed: its back, its spine and its front side by side, as they lie when the book is open on its face.
public struct Wrap {
    /// The comic with both its covers.
    public let comic: Comic
    public let volume: Volume
    private let store: AssetStore

    public init(_ comic: Comic, _ volume: Volume, store: AssetStore) {
        var c = comic
        if c.front == nil { c.putOn(.cover, store: store) }
        if c.back == nil { c.putOn(.back, store: store) }
        self.comic = c
        self.volume = volume
        self.store = store
    }

    /// An eighth of an inch more than will be left of it, on every side.
    static let cut: CGFloat = 9
    public var size: CGSize {
        CGSize(width: (comic.size.width + Self.cut) * 2 + volume.spine, height: comic.size.height + Self.cut * 2)
    }

    /// One picture, letters and all. Amazon asks for that, since whatever shines through something else may get lost on the way to the printer.
    /// `dpi` is for the pictures; letters are twice as fine, up to what a printer can tell apart.
    public func pdf(dpi: CGFloat = 300) throws -> Data {
        guard let image = bitmap(scale: min(600, dpi * 2) / 72, pictures: dpi / 72), let jpeg = Exporter.jpeg(image),
            let provider = CGDataProvider(data: jpeg as CFData),
            let flat = CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { throw Exporter.Failure.couldNotDraw }
        let trim = CGRect(origin: .zero, size: size).insetBy(dx: Self.cut, dy: Self.cut)
        return try Exporter.document(
            nil, size,
            [
                .init(trim: trim) { ctx in
                    ctx.translateBy(x: 0, y: size.height)
                    ctx.scaleBy(x: 1, y: -1)
                    ctx.draw(flat, in: CGRect(origin: .zero, size: size))
                }
            ])
    }

    public func bitmap(scale: CGFloat, pictures: CGFloat? = nil) -> CGImage? {
        let (w, h) = (Int((size.width * scale).rounded()), Int((size.height * scale).rounded()))
        guard w > 0, h > 0, w * h < 200_000_000,
            let ctx = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: CGFloat(w) / size.width, y: -CGFloat(h) / size.height)
        ctx.setFillColor(Ink.white.cgColor)
        ctx.fill(CGRect(origin: .zero, size: size))
        draw(in: ctx, scale: pictures ?? scale)
        return ctx.makeImage()
    }

    private func draw(in ctx: CGContext, scale: CGFloat) {
        let covers = [comic.back, comic.front].map { comic.pages[$0!] }
        let (left, right) = comic.style.rightToLeft ? (covers[1], covers[0]) : (covers[0], covers[1])
        let spine = volume.spine
        let middle = size.width / 2
        let renderer = PageRenderer(comic, store: store)
        // No further than it takes: pictures get larger with it on all sides, and then things are no longer where somebody put them. It is enough
        // to meet in the middle of a thin spine, and a thick one has a color of its own.
        renderer.bleed = Self.cut
        for (page, x, half) in [
            (left, Self.cut, CGRect(x: 0, y: 0, width: middle, height: size.height)),
            (right, middle + spine / 2, CGRect(x: middle, y: 0, width: middle, height: size.height)),
        ] {
            ctx.saveGState()
            ctx.clip(to: half)
            ctx.translateBy(x: x, y: Self.cut)
            renderer.draw(page, in: ctx, scale: scale)
            ctx.restoreGState()
        }
        // Words need something calm behind them. Without any, a back in one color goes on around the corner, but two pictures meet in the middle.
        let words = words
        let isPlain = comic.style.isBookish && covers[0].root.panels.allSatisfy { $0.picture == nil }
        guard !words.isEmpty || isPlain || spine / 2 > Self.cut else { return }
        ctx.setFillColor(ground.cgColor)
        ctx.fill(CGRect(x: middle - spine / 2, y: 0, width: spine, height: size.height))
        for e in words {
            let art = EffectArt(e)
            ctx.saveGState()
            ctx.translateBy(x: middle, y: Self.cut + e.center.x)
            // Read from the top down, so that the title is the right way up when the book lies on its back.
            ctx.rotate(by: .pi / 2)
            ctx.translateBy(x: 0, y: e.center.y)
            ctx.addPath(art.letters)
            ctx.setFillColor(e.top.cgColor)
            ctx.fillPath()
            ctx.restoreGState()
        }
    }

    /// The back goes on around the corner, in the color it has there.
    private var ground: Ink {
        let page = comic.pages[comic.back!]
        guard let image = comic.bare(page, store) else { return .white }
        let part = CGFloat(image.width) * 0.06
        let edge = CGRect(x: comic.style.rightToLeft ? 0 : CGFloat(image.width) - part, y: 0, width: part, height: CGFloat(image.height))
        return image.cropping(to: edge.integral).flatMap(Ink.init(mostOf:)) ?? .white
    }

    /// The title and whoever wrote it, in letters that can neither end up around the corner nor be too small to print: centered on where they go,
    /// counted from the top of the book, as if it lay on its side. Empty where there is no room for them.
    var words: [SoundEffect] {
        guard volume.hasWordsOnItsSpine else { return [] }
        let title =
            TitleStyle.parts(comic.title == "Untitled" ? "" : comic.title, small: false).lines.first?.words.joined(separator: " ") ?? ""
        let name = comic.author?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !title.isEmpty else { return [] }
        let ground = Ground(ground)
        let letters = comic.suited(comic.style.titles ?? .comic, to: ground)
        // In front, some have a line around them to be read on anything. Here they are too small for one.
        let inks = [letters.title.top, letters.name.top, letters.under.top, .black, .white]
        let long = comic.size.height
        /// As large as fits both ways, for capitals no higher than `most`.
        func set(_ text: String, _ like: SoundEffect, _ room: CGFloat, most: CGFloat) -> (letters: SoundEffect, wide: CGFloat)? {
            var e = like.sized(100)
            e.text = text
            (e.halo, e.glows, e.outlineWidth) = (nil, nil, 0)
            if ground.contrast(e.top) < 4.5 { e.top = inks.first { ground.contrast($0) >= 4.5 } ?? e.top }
            e.bottom = e.top
            // On a thin book there is no room for anything that hangs down, which capitals don't.
            for caps in Set([e.allCaps ?? true, true]).sorted(by: { !$0 && $1 }) {
                e.allCaps = caps
                let box = EffectArt(e).bounds
                // A sixteenth of an inch on both sides is for books that aren't folded quite where they should be.
                let size = min(most, (volume.spine - 9) / max(box.height, 1) * 100, room / max(box.width, 1) * 100)
                // That is about 7 point type.
                if size >= 4.6 { return (e.sized(size), box.width * size / 100) }
            }
            return nil
        }
        let edge = long * 0.06
        let most = min(volume.spine * 0.44, long * 0.034)
        guard var first = set(title, letters.title, long * (name.isEmpty ? 0.88 : 0.58), most: most) else { return [] }
        first.letters.center = CGPoint(x: edge + first.wide / 2, y: 0)
        var out = [first.letters]
        if !name.isEmpty,
            var last = set(name, letters.name, long * 0.26, most: first.letters.size * 0.72)
                ?? set(name, letters.name, long * 0.26, most: 5)
        {
            last.letters.center = CGPoint(x: long - edge - last.wide / 2, y: 0)
            out.append(last.letters)
        }
        return out
    }
}
