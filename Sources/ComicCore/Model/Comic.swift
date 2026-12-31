import CoreGraphics
import Foundation

/// A whole comic: everything that is saved in a document except the pictures themselves.
public struct Comic: Codable, Equatable, Sendable {
    /// Only means something in a file: what an app has to know to read it. Worked out anew whenever it is saved.
    var formatVersion = 1
    /// What it is called. A cover that says so goes along with it, whoever changes it and wherever.
    public var title: String { didSet { if title != oldValue { retitle(from: oldValue) } } }
    /// Whose it is, the way it should say on the cover.
    public var author: String? { didSet { if author != oldValue { sign(from: oldValue) } } }
    public var size: PageSize
    public var style: ComicStyle
    public var pages: [Page]
    /// The script, as plain text. See `Script` for the format.
    public var script: String
    /// Who is in it and what they look like, so drawings stay consistent.
    public var cast: [CastMember]
    /// Which pictures an image model drew for this comic, oldest first, and in what style. Later ones are drawn to match.
    public var drawn: [String]?
    public var drawnIn: Illustrator.Style?
    /// What the cast looks like as drawings, once somebody had them drawn.
    public var sheet: CastSheet?

    public init(
        title: String = "Untitled", size: PageSize = .comicBook, style: ComicStyle = ComicStyle(),
        pages: [Page] = [Page()], script: String = "", cast: [CastMember] = []
    ) {
        self.title = title
        self.size = size
        self.style = style
        self.pages = pages
        self.script = script
        self.cast = cast
    }

    /// The part of the page panels are laid out in.
    public var frame: CGRect {
        let m = min(style.margin, min(size.width, size.height) * 0.2)
        return CGRect(x: 0, y: 0, width: size.width, height: size.height).insetBy(dx: m, dy: m)
    }

    public var bounds: CGRect { CGRect(x: 0, y: 0, width: size.width, height: size.height) }

    static let newestFormat = 3
    /// The oldest format that can hold everything in this comic. An app that is too old for it asks for an update, instead of dropping what it doesn't know.
    var neededFormat: Int {
        let plain = pages.flatMap(\.elements).contains { if case .balloon(let b) = $0 { b.kind == .plain } else { false } }
        if plain || style.storybook != nil || author != nil || pages.contains(where: { $0.role != nil || $0.words != nil }) { return 3 }
        let looks =
            [style.look]
            + pages.flatMap { p in
                p.root.panels.compactMap(\.look) + p.elements.compactMap { if case .sticker(let s) = $0 { s.look } else { nil } }
            }
        let cutOuts = pages.flatMap(\.elements).contains { if case .sticker(let s) = $0 { s.within != nil || s.flipped } else { false } }
        return cutOuts || sheet != nil || !looks.allSatisfy([.original, .ink, .newsprint, .pop, .noir, .manga].contains)
            || cast.contains { !$0.photos.isEmpty || $0.player != nil } ? 2 : 1
    }

    /// Every picture used anywhere in the comic.
    public var assetIDs: Set<String> {
        var ids = Set<String>()
        for page in pages {
            page.root.forEachPanel { if let id = $0.picture?.asset { ids.insert(id) } }
            for case .sticker(let s) in page.elements { ids.insert(s.asset) }
        }
        for m in cast { ids.formUnion(m.photos) }
        if let sheet { ids.insert(sheet.asset) }
        return ids
    }
}

public struct PageSize: Codable, Equatable, Hashable, Sendable {
    public var name: String
    /// Points: 72 to the inch.
    public var width: Double
    public var height: Double

    public init(name: String, width: Double, height: Double) {
        self.name = name
        self.width = width
        self.height = height
    }

    public static let comicBook = PageSize(name: "Comic book", width: 477, height: 738)
    public static let a4 = PageSize(name: "A4", width: 595, height: 842)
    public static let letter = PageSize(name: "US Letter", width: 612, height: 792)
    public static let manga = PageSize(name: "Manga", width: 364, height: 516)
    public static let strip = PageSize(name: "Newspaper strip", width: 936, height: 290)
    public static let square = PageSize(name: "Square post", width: 540, height: 540)
    public static let portraitPost = PageSize(name: "Portrait post", width: 540, height: 675)
    public static let story = PageSize(name: "Story", width: 540, height: 960)
    public static let screen = PageSize(name: "Widescreen", width: 960, height: 540)
    public static let all: [PageSize] = [.comicBook, .a4, .letter, .manga, .strip, .square, .portraitPost, .story, .screen]
}

/// Choices that apply to the whole comic unless a panel or balloon overrides them.
public struct ComicStyle: Codable, Equatable, Sendable {
    public var letteringFont: String = LetteringFonts.defaultFamily
    public var letteringSize: Double = 10.5
    public var allCaps = true
    public var gutter: Double = 9
    public var margin: Double = 24
    public var borderWidth: Double = 2.2
    public var balloonStroke: Double = 1.3
    public var paper: Ink = .paper
    public var look: Look = .ink
    public var rightToLeft = false
    /// Told like a storybook, with the words under the pictures. nil for a comic, where they are in boxes inside them.
    public var storybook: Storybook?

    public init() {}
}

public struct Page: Codable, Equatable, Identifiable, Sendable {
    public enum Role: String, Codable, Sendable { case cover, back }

    public var id: UUID
    public var root: PanelNode
    /// Balloons, captions, sound effects and stickers, back to front.
    public var elements: [Element]
    public var paper: Ink?
    /// Which cover it is. nil for the pages of the story, which are the only ones the script knows.
    public var role: Role?
    /// In a storybook, how much of the page's height below the pictures is kept for words.
    public var words: Double?

    public init(
        id: UUID = UUID(), root: PanelNode = .panel(Panel()), elements: [Element] = [], paper: Ink? = nil, role: Role? = nil,
        words: Double? = nil
    ) {
        self.id = id
        self.root = root
        self.elements = elements
        self.paper = paper
        self.role = role
        self.words = words
    }

    /// Everybody who stands in a panel of this page, back to front. The rest of the cut-outs are stuck on top of it.
    public var figures: [Sticker] {
        let here = Set(root.panels.map(\.id))
        return elements.compactMap {
            if case .sticker(let s) = $0, let p = s.within, here.contains(p) { return s }
            return nil
        }
    }
    public func figures(in panel: UUID) -> [Sticker] {
        elements.compactMap {
            if case .sticker(let s) = $0, s.within == panel { return s }
            return nil
        }
    }
    /// Their names, from left to right.
    public func who(in panel: UUID) -> [String] { figures(in: panel).sorted { $0.center.x < $1.center.x }.compactMap(\.who) }
    /// Takes whoever stands in these panels out again.
    public mutating func clearFigures(in panels: Set<UUID>) {
        elements.removeAll {
            if case .sticker(let s) = $0, let p = s.within { return panels.contains(p) }
            return false
        }
    }
}

/// A color, stored as sRGB so documents are readable and stable.
public struct Ink: Codable, Equatable, Hashable, Sendable {
    public var r: Double, g: Double, b: Double, a: Double

    public init(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    public init(hex: UInt32, alpha: Double = 1) {
        self.init(Double((hex >> 16) & 255) / 255, Double((hex >> 8) & 255) / 255, Double(hex & 255) / 255, alpha)
    }

    public var cgColor: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
    public func with(alpha: Double) -> Ink { Ink(r, g, b, alpha) }

    public func mixed(with other: Ink, _ t: Double) -> Ink {
        Ink(r + (other.r - r) * t, g + (other.g - g) * t, b + (other.b - b) * t, a + (other.a - a) * t)
    }

    public var luminance: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }

    // The app's printing inks.
    public static let black = Ink(hex: 0x14121A)
    public static let white = Ink(hex: 0xFFFFFF)
    public static let paper = Ink(hex: 0xFFFFFF)
    public static let newsprint = Ink(hex: 0xF3EBDC)
    public static let yellow = Ink(hex: 0xFFD62E)
    public static let red = Ink(hex: 0xEE3524)
    public static let cyan = Ink(hex: 0x17A9E1)
    public static let magenta = Ink(hex: 0xE5247F)
    public static let green = Ink(hex: 0x3DAF4A)
    public static let orange = Ink(hex: 0xF7892B)
    public static let violet = Ink(hex: 0x5B3FA0)
    public static let navy = Ink(hex: 0x1C2B5E)
    public static let palette: [Ink] = [
        .white, .newsprint, .yellow, .orange, .red, .magenta, .violet, .navy, .cyan, .green, Ink(hex: 0x9AA3AE), .black,
    ]
}
