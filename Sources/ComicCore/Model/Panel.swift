import CoreGraphics
import Foundation

public struct Panel: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var picture: Picture?
    public var backdrop: Backdrop
    /// nil means the comic's own look.
    public var look: Look?
    public var lookStrength: Double
    public var border: Border
    /// Runs the panel out to the edge of the paper wherever it touches the margin.
    public var bleeds: Bool
    /// Lets the subject of the picture break out over the border.
    public var popsOut: Bool
    /// What the script says is happening here. Used for drawing with AI and as a reminder.
    public var note: String

    public init(
        id: UUID = UUID(), picture: Picture? = nil, backdrop: Backdrop = .blank, look: Look? = nil,
        lookStrength: Double = 1, border: Border = .ink, bleeds: Bool = false, popsOut: Bool = false, note: String = ""
    ) {
        self.id = id
        self.picture = picture
        self.backdrop = backdrop
        self.look = look
        self.lookStrength = lookStrength
        self.border = border
        self.bleeds = bleeds
        self.popsOut = popsOut
        self.note = note
    }

    public enum Border: String, Codable, CaseIterable, Sendable { case ink, brush, none }
}

/// A picture placed in a panel. The placement survives the panel changing shape: it says which
/// point of the picture sits in the middle of the panel, and how far it is zoomed past "just fills".
public struct Picture: Codable, Equatable, Sendable {
    public var asset: String
    public var center: CGPoint
    public var zoom: Double
    public var flipped: Bool

    public init(asset: String, center: CGPoint = CGPoint(x: 0.5, y: 0.5), zoom: Double = 1, flipped: Bool = false) {
        self.asset = asset
        self.center = center
        self.zoom = zoom
        self.flipped = flipped
    }

    /// Where the whole picture lands on the page when the panel's bounds are `rect`.
    public func placement(of size: CGSize, in rect: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0, rect.width > 0, rect.height > 0 else { return rect }
        let scale = max(rect.width / size.width, rect.height / size.height) * max(zoom, 1)
        let w = size.width * scale
        let h = size.height * scale
        let cx = flipped ? 1 - center.x : center.x
        let x = min(rect.minX, max(rect.maxX - w, rect.midX - cx * w))
        let y = min(rect.minY, max(rect.maxY - h, rect.midY - center.y * h))
        return CGRect(x: x, y: y, width: w, height: h)
    }

    /// The placement that keeps the picture exactly where it is on the page while the panel around it changes.
    public func kept(at placed: CGRect, size: CGSize, in rect: CGRect) -> Picture {
        var copy = self
        // Nothing sensible can be worked out for a panel with no room in it.
        guard min(size.width, size.height, rect.width, rect.height, placed.width, placed.height) > 0 else { return self }
        let fill = max(rect.width / size.width, rect.height / size.height)
        copy.zoom = max(1, placed.width / size.width / fill)
        let cx = (rect.midX - placed.minX) / placed.width
        copy.center = CGPoint(x: flipped ? 1 - cx : cx, y: (rect.midY - placed.minY) / placed.height)
        return copy
    }

    /// Page position of a point given in picture coordinates (0...1, from the top left).
    public func pagePoint(_ p: CGPoint, size: CGSize, in rect: CGRect) -> CGPoint {
        let placed = placement(of: size, in: rect)
        return CGPoint(x: placed.minX + (flipped ? 1 - p.x : p.x) * placed.width, y: placed.minY + p.y * placed.height)
    }

    public func pageRect(_ r: CGRect, size: CGSize, in rect: CGRect) -> CGRect {
        let a = pagePoint(r.origin, size: size, in: rect)
        let b = pagePoint(CGPoint(x: r.maxX, y: r.maxY), size: size, in: rect)
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    }
}

/// What a panel shows when it has no picture, or behind one that does not cover it.
public struct Backdrop: Codable, Equatable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case blank, flat, fade, dots, speed, burst }
    public var kind: Kind
    public var front: Ink
    public var back: Ink
    /// Where the lines point, in panel coordinates (0...1).
    public var focus: CGPoint

    public init(kind: Kind, front: Ink = .cyan, back: Ink = .white, focus: CGPoint = CGPoint(x: 0.5, y: 0.5)) {
        self.kind = kind
        self.front = front
        self.back = back
        self.focus = focus
    }

    public static let blank = Backdrop(kind: .blank)

    public func hash(into hasher: inout Hasher) {
        hasher.combine(kind)
        hasher.combine(front)
        hasher.combine(back)
        hasher.combine(focus.x)
        hasher.combine(focus.y)
    }
}

/// How pictures are inked.
public enum Look: String, Codable, CaseIterable, Sendable {
    case original, ink, bold, newsprint, pop, noir, manga, storybook, cartoon

    public var name: String {
        switch self {
        case .original: "Untouched"
        case .ink: "Ink"
        case .bold: "Bold"
        case .newsprint: "Newsprint"
        case .pop: "Pop"
        case .noir: "Noir"
        case .manga: "Manga"
        case .storybook: "Storybook"
        case .cartoon: "Cartoon"
        }
    }
}
