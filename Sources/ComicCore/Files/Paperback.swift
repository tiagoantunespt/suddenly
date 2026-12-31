import CoreGraphics
import Foundation

/// A comic as the two files Amazon prints a paperback from: what is between the covers, and one wide picture that goes around it.
///
/// The measures are from its own guides, for books of up to 150 pages printed in color on white paper:
/// https://kdp.amazon.com/en_US/help/topic/GVBQ3CMEQW3W2VL6 and https://kdp.amazon.com/en_US/help/topic/G201857950
public struct Paperback {
    /// With fewer pages there is nothing to glue the cover to.
    public static let fewest = 24
    private static let cut = Wrap.cut
    /// Pages bend where they are bound. Nothing that matters is closer to it than three eighths of an inch.
    static let safe: CGFloat = 28

    /// The comic with both its covers, and everything on its pages where it can't get lost.
    public let comic: Comic
    private let store: AssetStore, dpi: CGFloat

    public init(_ comic: Comic, store: AssetStore, dpi: CGFloat = 300) {
        var c = comic
        if c.front == nil { c.putOn(.cover, store: store) }
        if c.back == nil { c.putOn(.back, store: store) }
        if c.style.margin < Self.safe { c.reshape(store: store) { $0.style.margin = Self.safe } }
        self.comic = c
        self.store = store
        self.dpi = dpi
    }

    /// How many pages are between the covers. Always an even number, since every sheet has two sides.
    public static func count(_ comic: Comic) -> Int { (comic.story.count + 1) / 2 * 2 }
    /// The book that makes. Few pages are only printed in premium color.
    private var volume: Volume { Volume(pages: Self.count(comic), paper: .premium) }
    /// What keeps Amazon from printing it, in a sentence. nil when nothing does.
    public static func obstacle(_ comic: Comic) -> String? {
        let n = count(comic)
        if n < fewest, Volume(pages: fewest, paper: .premium).obstacle(comic.size) == nil {
            return "Amazon prints books from \(fewest) pages. This one has \(n) between its covers."
        }
        return Volume(pages: n, paper: .premium).obstacle(comic.size)
    }

    /// The first one is on the right, or on the left where people read from the right. They have more picture on the three sides that are cut.
    public func pages(progress: (Double) -> Void = { _ in }) throws -> Data {
        let size = comic.size
        let story = comic.story.map { comic.pages[$0] }
        let renderer = PageRenderer(comic, store: store)
        renderer.bleed = Self.cut
        let sheets = (0..<Self.count(comic)).map { n -> Exporter.Sheet in
            let isOnTheRight = (n % 2 == 0) != comic.style.rightToLeft
            let trim = CGRect(x: isOnTheRight ? 0 : Self.cut, y: Self.cut, width: size.width, height: size.height)
            return .init(trim: trim) { ctx in
                ctx.translateBy(x: trim.minX, y: trim.minY)
                renderer.draw(story.indices.contains(n) ? story[n] : Page(root: .panel(Panel(border: .none))), in: ctx, scale: dpi / 72)
            }
        }
        return try Exporter.document(
            nil, CGSize(width: size.width + Self.cut, height: size.height + Self.cut * 2), sheets, progress: progress)
    }

    /// The back, the spine and the front in one.
    public func cover() throws -> Data { try Wrap(comic, volume, store: store).pdf(dpi: dpi) }

    /// Both files, in a folder of their own.
    public func write(to folder: URL, progress: (Double) -> Void = { _ in }) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try cover().write(to: folder.appendingPathComponent("Cover.pdf"), options: .atomic)
        try pages(progress: progress).write(to: folder.appendingPathComponent("Pages.pdf"), options: .atomic)
    }
}

extension PageSize {
    /// The way printers ask for it: 6.625 × 10.25 inches.
    public var inches: String { "\(Self.short(width)) × \(Self.short(height)) inches" }
    /// Points as inches, to the thousandth where that makes a difference.
    public static func short(_ points: Double) -> String {
        (points / 72).formatted(.number.precision(.fractionLength(0...3)).locale(Locale(identifier: "en_US")))
    }
}
