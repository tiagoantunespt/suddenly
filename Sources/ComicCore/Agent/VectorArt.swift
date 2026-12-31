import AppKit

/// Turns a drawing written as SVG into a picture. The Mac draws it: shapes, gradients, patterns, clips, masks,
/// blurs and text all work. Nothing it refers to outside itself is loaded.
public enum VectorArt {
    public enum Failure: LocalizedError, Equatable {
        case unreadable, empty, outside
        case broken(line: Int, column: Int)
        public var errorDescription: String? {
            switch self {
            case .unreadable: "That isn't an SVG drawing Suddenly can read. Check that it starts with <svg …> and has a viewBox."
            case .broken(let l, let c): "The SVG isn't well-formed XML. Reading it stopped at line \(l), column \(c)."
            case .outside:
                "The SVG points to another file, and those aren't loaded. Draw it in shapes, or put the picture in a panel with `file`."
            case .empty: "The SVG came out empty. Check the viewBox, and that shapes have a fill or a stroke."
            }
        }
    }

    /// `longest` is the picture's longer side in pixels. When left out it is enough to print: agents draw in the size a panel has on its page,
    /// and printers ask for 300 dots per inch, with a little more around the edges.
    public static func render(_ svg: String, longest: CGFloat? = nil) throws -> CGImage {
        LetteringFonts.register()
        var text = svg.trimmingCharacters(in: .whitespacesAndNewlines)
        // Often left out by people and agents alike.
        if let tag = text.firstMatch(of: #/<svg(?=[\s>\/])[^>]*/#), tag.output.firstMatch(of: #/\sxmlns\s*=/#) == nil {
            text.insert(contentsOf: " xmlns=\"http://www.w3.org/2000/svg\"", at: text.index(tag.range.lowerBound, offsetBy: 4))
        }
        guard text.contains("<svg"), let image = NSImage(data: Data(text.utf8)), image.size.width > 0, image.size.height > 0,
            image.size.width.isFinite, image.size.height.isFinite
        else {
            let xml = XMLParser(data: Data(text.utf8))
            throw text.contains("<svg") && !xml.parse() ? Failure.broken(line: xml.lineNumber, column: xml.columnNumber) : .unreadable
        }
        // The Mac would draw a box for a missing picture there.
        guard text.firstMatch(of: #/<(?:image|use|feImage)\s[^>]*?href\s*=\s*["'](?!\s*(?:#|data:))/#.ignoresCase()) == nil else {
            throw Failure.outside
        }
        let side = max(image.size.width, image.size.height)
        let k = (longest ?? min(4000, max(2000, side / 72 * 324))) / side
        let w = max(1, Int(image.size.width * k))
        let h = max(1, Int(image.size.height * k))
        guard
            let c = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw Failure.unreadable }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
        NSGraphicsContext.restoreGraphicsState()
        guard let out = c.makeImage(), !isEmpty(out) else { throw Failure.empty }
        return out
    }

    private static func isEmpty(_ image: CGImage) -> Bool {
        var pixels = [UInt8](repeating: 0, count: 64 * 64 * 4)
        guard
            let c = CGContext(
                data: &pixels, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 256, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return false }
        c.interpolationQuality = .medium
        c.draw(image, in: CGRect(x: 0, y: 0, width: 64, height: 64))
        return stride(from: 3, to: pixels.count, by: 4).allSatisfy { pixels[$0] == 0 }
    }
}
