import CoreGraphics
import Foundation

/// Draws panels from their descriptions, keeping the characters looking the same from one to the next.
public struct Illustrator: Sendable {
    public enum Style: String, CaseIterable, Codable, Sendable {
        case clear, heroic, manga, storybook, noir, retro, cartoon

        public var name: String {
            switch self { case .clear: "Clear line"; case .heroic: "Bold inks"; case .manga: "Manga"; case .storybook: "Storybook"; case .noir: "Noir"; case .retro: "Vintage print"; case .cartoon: "Cartoon" }
        }
        var words: String {
            switch self {
            case .clear: "European clear-line comic art: even black outlines, flat harmonious color, detailed backgrounds, no hatching"
            case .heroic: "modern American comic book art: confident brush inks with varied line weight, spotted blacks, dramatic lighting, saturated color"
            case .manga: "black and white manga: fine pen lines, screentone shading, expressive faces, strong use of white space"
            case .storybook: "watercolor and pencil storybook illustration: soft edges, visible paper grain, warm muted color"
            case .noir: "high-contrast black and white noir comic art: heavy shadows, silhouettes, a single source of light"
            case .retro: "1960s printed comic art: thick outlines, limited four-color palette, visible halftone dots, slightly off-register color"
            case .cartoon: "playful cartoon art: rounded simple shapes, big expressions, bright flat color, clean thick outlines"
            }
        }
    }

    public var ai: OpenRouter
    public init(_ ai: OpenRouter) { self.ai = ai }

    static func prompt(_ scene: String, style: Style, cast: [CastMember], talking: [String], hasReferences: Bool) -> String {
        let here = cast.filter { c in talking.contains(c.name) || scene.range(of: "\\b\(NSRegularExpression.escapedPattern(for: c.name))\\b", options: [.regularExpression, .caseInsensitive]) != nil }
        var out = "The artwork for one comic panel. Scene: \(scene)\n"
        if !here.isEmpty { out += "Characters, who must look exactly like this: " + here.map { "\($0.name): \($0.look)" }.joined(separator: " ") + "\n" }
        out += "Style: \(style.words).\n"
        if hasReferences { out += "The reference pictures are earlier panels of the same comic. Keep the same characters, clothes, colors and drawing style. Draw a new scene; do not copy their composition.\n" }
        out += talking.isEmpty ? "" : "Leave calm, empty space near the top for lettering that will be added later. Show the faces of the characters who are talking.\n"
        out += "Fill the whole picture edge to edge. Absolutely no text, letters, speech balloons, captions, sound effects, borders, frames, signatures or watermarks."
        return out
    }

    public func draw(_ scene: String, style: Style, cast: [CastMember], talking: [String] = [], aspect: Double, references: [Data] = []) async throws -> OpenRouter.Drawing {
        try await ai.draw(Self.prompt(scene, style: style, cast: cast, talking: talking, hasReferences: !references.isEmpty), aspect: aspect, references: Array(references.prefix(4)))
    }

    /// A picture small enough to send along.
    public static func reference(_ image: CGImage, longest: CGFloat = 768) -> Data? {
        let k = min(1, longest / CGFloat(max(image.width, image.height))), w = max(1, Int(CGFloat(image.width) * k)), h = max(1, Int(CGFloat(image.height) * k))
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.interpolationQuality = .high
        c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return c.makeImage().flatMap(Exporter.jpeg)
    }
}
