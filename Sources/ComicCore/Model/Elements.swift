import CoreGraphics
import Foundation

/// Anything that sits on top of the panels.
public enum Element: Codable, Equatable, Identifiable, Sendable {
    case balloon(Balloon)
    case effect(SoundEffect)
    case sticker(Sticker)

    public var id: UUID {
        switch self {
        case .balloon(let b): b.id
        case .effect(let e): e.id
        case .sticker(let s): s.id
        }
    }

    public var center: CGPoint {
        get {
            switch self {
            case .balloon(let b): b.center
            case .effect(let e): e.center
            case .sticker(let s): s.center
            }
        }
        set {
            switch self {
            case .balloon(var b):
                b.center = newValue
                self = .balloon(b)
            case .effect(var e):
                e.center = newValue
                self = .effect(e)
            case .sticker(var s):
                s.center = newValue
                self = .sticker(s)
            }
        }
    }

    public func duplicated(offset: CGFloat) -> Element {
        var copy = self
        switch copy {
        case .balloon(var b):
            b.id = UUID()
            b.joinedTo = nil
            b.tails = b.tails.map { Tail(tip: CGPoint(x: $0.tip.x + offset, y: $0.tip.y + offset), bend: $0.bend, width: $0.width) }
            copy = .balloon(b)
        case .effect(var e):
            e.id = UUID()
            copy = .effect(e)
        case .sticker(var s):
            s.id = UUID()
            copy = .sticker(s)
        }
        copy.center = CGPoint(x: center.x + offset, y: center.y + offset)
        return copy
    }
}

public struct Balloon: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case speech, thought, shout, whisper, electric, caption
        /// Words with nothing around them, the way a storybook has them.
        case plain

        public var name: String {
            switch self {
            case .speech: "Speech"
            case .thought: "Thought"
            case .shout: "Shout"
            case .whisper: "Whisper"
            case .electric: "Radio"
            case .caption: "Caption"
            case .plain: "Plain"
            }
        }
        /// Whether somebody says it, so there is a tail to point at them.
        public var isSaid: Bool { self != .caption && self != .plain }
    }

    public var id: UUID
    public var kind: Kind
    /// `*Stars*` make bold italics, the way comics stress a word.
    public var text: String
    public var center: CGPoint
    /// Wrapping width chosen by hand. nil finds the best shape for the text.
    public var width: Double?
    public var tails: [Tail]
    /// Another balloon by the same speaker, drawn as one connected shape.
    public var joinedTo: UUID?
    public var speaker: String
    public var scale: Double
    public var fill: Ink?
    public var textColor: Ink?
    public var font: String?

    public init(
        id: UUID = UUID(), kind: Kind = .speech, text: String, center: CGPoint, width: Double? = nil, tails: [Tail] = [],
        joinedTo: UUID? = nil, speaker: String = "", scale: Double = 1, fill: Ink? = nil, textColor: Ink? = nil, font: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.text = text
        self.center = center
        self.width = width
        self.tails = tails
        self.joinedTo = joinedTo
        self.speaker = speaker
        self.scale = scale
        self.fill = fill
        self.textColor = textColor
        self.font = font
    }

    public var defaultFill: Ink { kind == .caption ? .yellow : .white }
}

public struct Tail: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    /// Where it points, on the page.
    public var tip: CGPoint
    /// -1...1: how much it curves, and which way.
    public var bend: Double
    public var width: Double

    public init(id: UUID = UUID(), tip: CGPoint, bend: Double = 0.25, width: Double = 1) {
        self.id = id
        self.tip = tip
        self.bend = bend
        self.width = width
    }
}

public struct SoundEffect: Codable, Equatable, Identifiable, Sendable {
    public enum Shape: String, Codable, CaseIterable, Sendable {
        case straight, arch, bulge, rise, wave, rattle

        public var name: String { rawValue.capitalized }
    }

    public var id: UUID
    public var text: String
    public var center: CGPoint
    /// Letter height in points.
    public var size: Double
    /// Radians, clockwise.
    public var rotation: Double
    public var shape: Shape
    public var amount: Double
    public var font: String
    public var top: Ink
    public var bottom: Ink
    public var outline: Ink
    public var outlineWidth: Double
    /// A second, wider outline that lifts the letters off a busy picture.
    public var halo: Ink?
    /// Depth of the block shadow, in points.
    public var depth: Double
    public var burst: Ink?
    /// Books are set in other letters than sounds are, so each of these is nil for a sound. false has large and small letters, as typed.
    public var allCaps: Bool?
    /// false is as heavy as the words inside a book are, not as heavy as the font gets.
    public var bold: Bool?
    /// Extra room between the letters, in parts of their height.
    public var spacing: Double?
    /// The halo fades away from the letters, instead of ending in a line.
    public var glows: Bool?

    /// Whether an app from before there were books would draw these letters differently.
    public var isSetLikeABook: Bool { allCaps != nil || bold != nil || spacing != nil || glows != nil }

    public init(
        id: UUID = UUID(), text: String, center: CGPoint, size: Double = 64, rotation: Double = -0.12, shape: Shape = .rise,
        amount: Double = 0.5, font: String = LetteringFonts.effectFamily, top: Ink = .yellow, bottom: Ink = .orange, outline: Ink = .black,
        outlineWidth: Double = 3, halo: Ink? = .white, depth: Double = 5, burst: Ink? = nil, allCaps: Bool? = nil, bold: Bool? = nil,
        spacing: Double? = nil, glows: Bool? = nil
    ) {
        self.id = id
        self.text = text
        self.center = center
        self.size = size
        self.rotation = rotation
        self.shape = shape
        self.amount = amount
        self.font = font
        self.top = top
        self.bottom = bottom
        self.outline = outline
        self.outlineWidth = outlineWidth
        self.halo = halo
        self.depth = depth
        self.burst = burst
        self.allCaps = allCaps
        self.bold = bold
        self.spacing = spacing
        self.glows = glows
    }
}

public struct Sticker: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var asset: String
    public var center: CGPoint
    /// Width on the page, in points.
    public var width: Double
    public var rotation: Double
    public var flipped: Bool
    /// Cut the subject out of its background.
    public var cutout: Bool
    /// White die-cut edge, in points.
    public var edge: Double
    public var look: Look?
    /// The panel somebody stands in. They are part of its picture and end where it ends. nil for what is stuck on top of the page.
    public var within: UUID?
    /// Who it is, by their name in the cast.
    public var who: String?

    public init(
        id: UUID = UUID(), asset: String, center: CGPoint, width: Double, rotation: Double = 0, flipped: Bool = false, cutout: Bool = true,
        edge: Double = 4, look: Look? = nil, within: UUID? = nil, who: String? = nil
    ) {
        self.id = id
        self.asset = asset
        self.center = center
        self.width = width
        self.rotation = rotation
        self.flipped = flipped
        self.cutout = cutout
        self.edge = edge
        self.look = look
        self.within = within
        self.who = who
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(UUID.self, forKey: .id), asset: try c.decode(String.self, forKey: .asset),
            center: try c.decode(CGPoint.self, forKey: .center), width: try c.decode(Double.self, forKey: .width),
            rotation: try c.decode(Double.self, forKey: .rotation), flipped: try c.decodeIfPresent(Bool.self, forKey: .flipped) ?? false,
            cutout: try c.decode(Bool.self, forKey: .cutout), edge: try c.decode(Double.self, forKey: .edge),
            look: try c.decodeIfPresent(Look.self, forKey: .look), within: try c.decodeIfPresent(UUID.self, forKey: .within),
            who: try c.decodeIfPresent(String.self, forKey: .who))
    }
}
