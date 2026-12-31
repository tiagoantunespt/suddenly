import CoreGraphics
import Foundation

/// Draws panels from their descriptions, keeping the characters looking the same from one to the next.
public struct Illustrator: Sendable {
    public enum Style: String, CaseIterable, Codable, Sendable {
        case clear, heroic, manga, storybook, noir, retro, cartoon

        public var name: String {
            switch self {
            case .clear: "Clear line"
            case .heroic: "Bold inks"
            case .manga: "Manga"
            case .storybook: "Storybook"
            case .noir: "Noir"
            case .retro: "Vintage print"
            case .cartoon: "Cartoon"
            }
        }
        var words: String {
            switch self {
            case .clear: "European clear-line comic art: even black outlines, flat harmonious color, detailed backgrounds, no hatching"
            case .heroic:
                "modern American comic book art: confident brush inks with varied line weight, spotted blacks, dramatic lighting, saturated color"
            case .manga: "black and white manga: fine pen lines, screentone shading, expressive faces, strong use of white space"
            case .storybook: "watercolor and pencil storybook illustration: soft edges, visible paper grain, warm muted color"
            case .noir: "high-contrast black and white noir comic art: heavy shadows, silhouettes, a single source of light"
            case .retro:
                "1960s printed comic art: thick outlines, limited four-color palette, visible halftone dots, slightly off-register color"
            case .cartoon: "playful cartoon art: rounded simple shapes, big expressions, bright flat color, clean thick outlines"
            }
        }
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

    static func prompt(_ scene: String, style: Style, cast: [CastMember], talking: [String], references: [Reference]) -> String {
        let here = present(scene, cast, talking)
        var out = "The artwork for one comic panel. Scene: \(scene)\n"
        if !here.isEmpty {
            out +=
                "Characters, who must look exactly like this: "
                + here.map { "\($0.name): \([$0.role, $0.look].filter { !$0.isEmpty }.joined(separator: ", "))" }.joined(separator: ". ")
                + ".\n"
        }
        out += "Style: \(style.words).\n"
        out += explain(references)
        out +=
            talking.isEmpty
            ? ""
            : "Leave calm, empty space near the top for lettering that will be added later. Show the faces of the characters who are talking.\n"
        out +=
            "Fill the whole picture edge to edge. Absolutely no text, letters, speech balloons, captions, sound effects, borders, frames, signatures or watermarks."
        return out
    }

    /// Says what each reference picture is there for.
    private static func explain(_ references: [Reference]) -> String {
        var out = ""
        for (i, r) in references.enumerated() {
            switch r.kind {
            case .sheet(let names):
                out +=
                    "Reference picture \(i + 1) is the cast sheet of this comic. From left to right: \(names.joined(separator: ", ")). Everybody must look just as they do there: same face, hair, clothes and colors.\n"
            case .photo(let name):
                out +=
                    "Reference picture \(i + 1) is a photo of \(name). Draw them in the style above, so that anybody who knows them would recognize them. Do not paste the photo in.\n"
            case .panel: break
            }
        }
        let panels = references.indices.filter { references[$0].kind == .panel }.map { "\($0 + 1)" }
        if !panels.isEmpty {
            out +=
                "Reference picture\(panels.count == 1 ? "" : "s") \(panels.joined(separator: " and ")) \(panels.count == 1 ? "is an earlier panel" : "are earlier panels") of the same comic. Keep the same characters, clothes, colors and drawing style. Draw a new scene; do not copy their composition.\n"
        }
        return out
    }

    public func draw(
        _ scene: String, style: Style, cast: [CastMember], talking: [String] = [], aspect: Double, references: [Reference] = []
    ) async throws -> OpenRouter.Drawing {
        let references = Array(references.prefix(4))
        return try await ai.draw(
            Self.prompt(scene, style: style, cast: cast, talking: talking, references: references), aspect: aspect,
            references: references.map(\.data))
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
        out += "Style: \(style.words).\n" + Self.explain(photos)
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
        }
    }
}
