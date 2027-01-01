import CoreGraphics
import Foundation

/// Draws panels from their descriptions, keeping the characters looking the same from one to the next.
public struct Illustrator: Sendable {
    public enum Style: String, CaseIterable, Codable, Sendable {
        case clear, heroic, manga, storybook, noir, retro, cartoon
        /// For books more than for comics.
        case painted, engraved

        /// Those a comic is offered. Photos can be made to look like any of them.
        public static let comic: [Style] = [.clear, .heroic, .manga, .storybook, .noir, .retro, .cartoon]

        public var name: String {
            switch self {
            case .clear: "Clear line"
            case .heroic: "Bold inks"
            case .manga: "Manga"
            case .storybook: "Storybook"
            case .noir: "Noir"
            case .retro: "Vintage print"
            case .cartoon: "Cartoon"
            case .painted: "Painted"
            case .engraved: "Pen and ink"
            }
        }
        /// For an image model. `inBlack` is for a page printed in black ink, which has no colors to speak of.
        func words(inBlack: Bool = false) -> String {
            guard !inBlack else {
                return switch self {
                case .clear: "European clear-line art: even black outlines, a few flat grays, detailed backgrounds, no hatching"
                case .heroic: "bold brush and ink drawing: varied line weight, spotted blacks, dramatic lighting, a few grays"
                case .storybook: "pencil and gray wash storybook illustration: soft edges, visible paper grain"
                case .retro: "1960s printed art in black ink only: thick outlines, visible halftone dots"
                case .cartoon: "playful cartoon art: rounded simple shapes, big expressions, a few flat grays, clean thick outlines"
                case .painted:
                    "painting in black and white, like ink wash or charcoal: believable light, deep blacks, soft grays, visible brushwork"
                case .engraved:
                    "pen and ink book illustration: black lines on white paper, fine hatching for the shadows, like the pictures in an old novel"
                case .manga, .noir: words()
                }
            }
            return switch self {
            case .clear: "European clear-line comic art: even black outlines, flat harmonious color, detailed backgrounds, no hatching"
            case .heroic:
                "modern American comic book art: confident brush inks with varied line weight, spotted blacks, dramatic lighting, saturated color"
            case .manga: "black and white manga: fine pen lines, screentone shading, expressive faces, strong use of white space"
            case .storybook: "watercolor and pencil storybook illustration: soft edges, visible paper grain, warm muted color"
            case .noir: "high-contrast black and white noir comic art: heavy shadows, silhouettes, a single source of light"
            case .retro:
                "1960s printed comic art: thick outlines, limited four-color palette, visible halftone dots, slightly off-register color"
            case .cartoon: "playful cartoon art: rounded simple shapes, big expressions, bright flat color, clean thick outlines"
            case .painted:
                "a painting in oil or gouache: believable light, rich but restrained color, visible brushwork, a strong mood"
            case .engraved:
                "pen and ink book illustration with fine hatching for the shadows, tinted with two or three flat, muted colors, like an old print"
            }
        }
    }

    /// What a picture is for. A panel leaves room for balloons, a cover for its title, and a page in a book for nothing at all.
    public enum Purpose: Equatable, Sendable {
        case panel
        case cover(ofBook: Bool)
        case back(ofBook: Bool)
        /// `inBlack` when the book is printed in black ink.
        case page(inBlack: Bool)

        var isPrinted: Bool { self != .panel && self != .cover(ofBook: false) && self != .back(ofBook: false) }
        var inBlack: Bool { self == .page(inBlack: true) }
        /// What the other pictures belong to.
        var work: String { isPrinted ? "book" : "comic" }
    }

    public var ai: OpenRouter
    public init(_ ai: OpenRouter) { self.ai = ai }

    /// A picture sent along, and what it is of.
    public struct Reference: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            /// The cast drawn side by side, from left to right.
            case sheet([String])
            case photo(String)
            /// An earlier panel of the same comic.
            case panel
        }
        public var data: Data, kind: Kind
        public init(_ data: Data, _ kind: Kind) {
            self.data = data
            self.kind = kind
        }
    }

    /// Who can be seen in a scene, going by what is written about it.
    static func present(_ scene: String, _ cast: [CastMember], _ talking: [String]) -> [CastMember] {
        cast.filter { talking.contains($0.name) || scene.names($0.name) }
    }

    static func prompt(
        _ scene: String, style: Style, cast: [CastMember], talking: [String], references: [Reference], for purpose: Purpose = .panel
    ) -> String {
        let here = present(scene, cast, talking)
        var out =
            switch purpose {
            case .panel: "The artwork for one comic panel. Scene: \(scene)\n"
            case .cover: "The artwork that goes behind the title on the front of a \(purpose.work). It shows: \(scene)\n"
            case .back: "The artwork that goes behind the words on the back of a \(purpose.work). It shows: \(scene)\n"
            // Which page it is for is a note to the writer, and a number a model might paint.
            case .page: "An illustration for a page of a book. It shows: \(Self.unnumbered(scene))\n"
            }
        if !here.isEmpty {
            out +=
                "Characters, who must look exactly like this: "
                + here.map { "\($0.name): \([$0.role, $0.look].filter { !$0.isEmpty }.joined(separator: ", "))" }.joined(separator: ". ")
                + ".\n"
        }
        out += "Style: \(style.words(inBlack: purpose.inBlack)).\n"
        out += explain(references, for: purpose)
        switch purpose {
        case .panel:
            if !talking.isEmpty {
                out +=
                    "Leave calm, empty space near the top for lettering that will be added later. Show the faces of the characters who are talking.\n"
            }
        case .cover:
            out +=
                "The title will be set across the top later, so keep the top two fifths calm: sky, a wall, darkness or distance, with nothing there that has to be seen. One thing, large, in strong light and dark, that can still be made out when the cover is as small as a stamp. Keep everything that matters away from the edges.\n"
        case .back:
            out +=
                "Words will be set over most of it later, so keep it calm and quiet all over, and the bottom right corner a single plain color.\n"
        case .page:
            if purpose.inBlack {
                out += "It is printed in black ink: only black, white and grays, well apart from each other. No color at all.\n"
            }
            out += "Keep everything that matters away from the edges, since the paper is cut there.\n"
        }
        out +=
            "Fill the whole picture edge to edge. Absolutely no text, letters, speech balloons, captions, sound effects, borders, frames, signatures or watermarks."
        return out
    }

    /// A scene without what it says about where it goes: “For page 41. Tom runs.”
    static func unnumbered(_ scene: String) -> String {
        scene.replacingOccurrences(of: #"^\s*For page [^.]{1,16}\.\s*"#, with: "", options: .regularExpression)
    }

    /// Says what each reference picture is there for.
    private static func explain(_ references: [Reference], for purpose: Purpose = .panel) -> String {
        let (one, work) = (purpose == .panel ? "panel" : "picture", purpose.work)
        var out = ""
        for (i, r) in references.enumerated() {
            switch r.kind {
            case .sheet(let names):
                out +=
                    "Reference picture \(i + 1) is the cast sheet of this \(work). From left to right: \(names.joined(separator: ", ")). Everybody must look just as they do there: same face, hair, clothes and colors.\n"
            case .photo(let name):
                out +=
                    "Reference picture \(i + 1) is a photo of \(name). Draw them in the style above, so that anybody who knows them would recognize them. Do not paste the photo in.\n"
            case .panel: break
            }
        }
        let panels = references.indices.filter { references[$0].kind == .panel }.map { "\($0 + 1)" }
        if !panels.isEmpty {
            out +=
                "Reference picture\(panels.count == 1 ? "" : "s") \(panels.joined(separator: " and ")) \(panels.count == 1 ? "is an earlier \(one)" : "are earlier \(one)s") of the same \(work). Keep the same characters, clothes, \(purpose.inBlack ? "" : "colors ")and drawing style. Draw a new scene; do not copy their composition.\n"
        }
        return out
    }

    public func draw(
        _ scene: String, style: Style, cast: [CastMember], talking: [String] = [], aspect: Double, references: [Reference] = [],
        for purpose: Purpose = .panel
    ) async throws -> OpenRouter.Drawing {
        let references = Array(references.prefix(4))
        return try await ai.draw(
            Self.prompt(scene, style: style, cast: cast, talking: talking, references: references, for: purpose), aspect: aspect,
            references: references.map(\.data), forPrint: purpose.isPrinted)
    }

    /// How many people fit on a sheet and can still be told apart.
    public static let mostOnSheet = 6

    /// Draws everybody side by side, so all later panels have the same people to go by.
    public func sheet(of cast: [CastMember], style: Style, photos: [Reference]) async throws -> OpenRouter.Drawing {
        let cast = cast.prefix(Self.mostOnSheet)
        var out =
            "A cast sheet for a comic: \(cast.count == 1 ? "one character" : "\(cast.count) characters side by side in one row"), each one from head to toe, standing, facing us with a friendly, neutral expression, well apart from each other, on a plain white background.\n"
        out +=
            "From left to right:\n"
            + cast.enumerated().map { i, m in
                "\(i + 1). \([m.role.isEmpty ? m.name : "\(m.name), \(m.role)", m.look].filter { !$0.isEmpty }.joined(separator: ". "))."
            }.joined(separator: "\n") + "\n"
        out += "Style: \(style.words()).\n" + Self.explain(photos)
        out +=
            "Keep their sizes next to each other natural. Absolutely no text, names, letters, numbers, arrows, borders, frames, signatures or watermarks."
        return try await ai.draw(out, aspect: cast.count == 1 ? 0.75 : cast.count == 2 ? 1 : 1.5, references: photos.prefix(4).map(\.data))
    }

    /// A picture small enough to send along.
    public static func reference(_ image: CGImage, longest: CGFloat = 768) -> Data? {
        let k = min(1, longest / CGFloat(max(image.width, image.height)))
        let w = max(1, Int(CGFloat(image.width) * k))
        let h = max(1, Int(CGFloat(image.height) * k))
        guard
            let c = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        c.setFillColor(CGColor(gray: 1, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.interpolationQuality = .high
        c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return c.makeImage().flatMap(Exporter.jpeg)
    }
}

extension Illustrator.Style {
    /// The look that gives photos the same feel, so one choice holds however a comic is made.
    public var look: Look {
        switch self {
        case .clear: .ink
        case .heroic: .bold
        case .manga: .manga
        case .storybook: .storybook
        case .noir: .noir
        case .retro: .newsprint
        case .cartoon: .cartoon
        // No photo can be made to look painted here. Watercolor comes closest.
        case .painted: .storybook
        case .engraved: .ink
        }
    }
}
