import CoreGraphics
import CoreText
import Foundation

/// The drawn letters of a sound effect, bent into shape and centered on zero.
public struct EffectArt {
    public var letters: CGPath
    public var bounds: CGRect
    /// What the letters stand on, before they were bent. Lines that are set below each other go by it, whatever hangs down from them.
    public var baseline: CGFloat

    public init(_ e: SoundEffect) {
        let font = Self.font(e)
        let line = Self.line(e, font)
        var dice = Dice(e.id)
        let all = CGMutablePath()
        var count = 0
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let n = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: n)
            var positions = [CGPoint](repeating: .zero, count: n)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: 0), &positions)
            let attributes = CTRunGetAttributes(run) as NSDictionary
            let used = attributes[kCTFontAttributeName as String].map { $0 as! CTFont } ?? font
            for i in 0..<n {
                guard let glyph = CTFontCreatePathForGlyph(used, glyphs[i], nil) else { continue }
                var t = CGAffineTransform(translationX: positions[i].x, y: 0).scaledBy(x: 1, y: -1)
                if e.shape == .rattle {
                    let box = glyph.boundingBoxOfPath
                    let k = CGFloat(e.amount)
                    let sign: CGFloat = count % 2 == 0 ? 1 : -1
                    let turn = (sign * 0.10 + dice.signed() * 0.10) * k
                    let grow = 1 + (sign * 0.07 + dice.signed() * 0.08) * k
                    t = CGAffineTransform(
                        translationX: positions[i].x + box.midX, y: -box.midY + CGFloat(dice.signed()) * box.height * 0.10 * k
                    )
                    .rotated(by: turn).scaledBy(x: grow, y: -grow).translatedBy(x: -box.midX, y: -box.midY)
                }
                all.addPath(glyph, transform: t)
                count += 1
            }
        }
        let box = all.isEmpty ? CGRect(x: -20, y: -20, width: 40, height: 40) : all.boundingBoxOfPath
        let bent = e.shape == .straight || e.shape == .rattle ? all : Self.warp(all, in: box, e.shape, CGFloat(e.amount))
        let done = bent.isEmpty ? box : bent.boundingBoxOfPath
        var center = CGAffineTransform(translationX: -done.midX, y: -done.midY)
        letters = bent.copy(using: &center) ?? bent
        bounds = done.offsetBy(dx: -done.midX, dy: -done.midY)
        baseline = -done.midY
    }

    /// The font these letters are cut from, in the size that makes its capitals as high as they should be.
    static func font(_ e: SoundEffect) -> CTFont {
        let probe = LetteringFonts.font(e.font, size: 100, bold: e.bold ?? true)
        return LetteringFonts.font(e.font, size: CGFloat(e.size) / max(CTFontGetCapHeight(probe), 1) * 100, bold: e.bold ?? true)
    }

    private static func line(_ e: SoundEffect, _ font: CTFont) -> CTLine {
        let ours = LetteringFonts.hasAlternates(e.font)
        let said = e.text.isEmpty ? " " : e.text
        // Our own fonts have no small letters.
        let text = e.allCaps == false && !ours ? said : LetteringRules.capitals(said, alternates: ours)
        var attributes = [NSAttributedString.Key(kCTFontAttributeName as String): font as Any]
        if let s = e.spacing { attributes[NSAttributedString.Key(kCTTrackingAttributeName as String)] = s * e.size }
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    }

    /// How much room these letters take in a line, without drawing them.
    static func width(_ e: SoundEffect) -> CGFloat {
        max(0, CGFloat(CTLineGetTypographicBounds(line(e, font(e)), nil, nil, nil)) - (e.spacing ?? 0) * e.size)
    }

    /// Everything that gets drawn, including the star, before turning.
    public func reach(_ e: SoundEffect) -> CGRect {
        let r = e.burst == nil ? bounds : Self.star(around: bounds, seed: e.id).boundingBoxOfPath
        let edge = e.outlineWidth + (e.halo == nil ? 0 : e.glows == true ? Self.glow(e) : max(4, e.size * 0.09) / 2) + e.depth
        return r.insetBy(dx: -edge, dy: -edge)
    }

    /// How far a halo that fades out goes.
    static func glow(_ e: SoundEffect) -> CGFloat { max(6, e.size * 0.5) }
    /// The strokes it is made of, the widest first: how far each goes, and how much of it lets the picture through. A shadow would do the same,
    /// but it comes out different at every size a page is drawn in, and as a picture in a PDF.
    static let fading: [(reach: CGFloat, alpha: Double)] = {
        let n = 18
        func seen(_ i: Int) -> Double { i > n ? 0 : pow(1 - (Double(i) - 0.5) / Double(n), 1.7) }
        return (1...n).reversed().map { i in (CGFloat(i) / CGFloat(n), 1 - (1 - seen(i)) / (1 - seen(i + 1))) }
    }()

    static func warp(_ path: CGPath, in box: CGRect, _ shape: SoundEffect.Shape, _ amount: CGFloat) -> CGPath {
        let w = max(box.width, 1)
        let h = max(box.height, 1)
        func bend(_ p: CGPoint) -> CGPoint {
            let u = (p.x - box.minX) / w
            let y = p.y - box.midY
            switch shape {
            case .rise:
                let k = amount * 1.1
                let grow = 1 - k * 0.42 + k * u
                let x = u * (1 - k * 0.32) + u * u * k * 0.32
                return CGPoint(x: box.minX + w * x, y: box.midY + y * grow - h * k * 0.10 * u)
            case .arch:
                let sweep = max(amount, 0.02) * 1.9
                let r = w / sweep
                let a = (u - 0.5) * sweep
                return CGPoint(x: box.midX + sin(a) * (r - y), y: box.midY + r - cos(a) * (r - y))
            case .bulge:
                return CGPoint(x: p.x, y: box.midY + y * (1 - amount * 0.3 + amount * 1.05 * sin(u * .pi)))
            case .wave:
                return CGPoint(x: p.x, y: p.y + sin(u * 2 * .pi) * h * 0.32 * amount)
            case .straight, .rattle: return p
            }
        }
        // Lines and curves are chopped up first so straight stems bend too.
        let out = CGMutablePath()
        var last = CGPoint.zero
        var first = CGPoint.zero
        let step = max(h / 14, 1.5)
        func run(_ to: CGPoint, _ at: (CGFloat) -> CGPoint) {
            let n = max(1, min(24, Int(last.distance(to: to) / step)))
            for i in 1...n { out.addLine(to: bend(at(CGFloat(i) / CGFloat(n)))) }
            last = to
        }
        path.applyWithBlock { e in
            let p = e.pointee.points
            let a = last
            switch e.pointee.type {
            case .moveToPoint:
                out.move(to: bend(p[0]))
                last = p[0]
                first = p[0]
            case .addLineToPoint:
                let b = p[0]
                run(b) { t in CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }
            case .addQuadCurveToPoint:
                let c = p[0]
                let b = p[1]
                run(b) { t in
                    let u = 1 - t
                    return CGPoint(x: u * u * a.x + 2 * u * t * c.x + t * t * b.x, y: u * u * a.y + 2 * u * t * c.y + t * t * b.y)
                }
            case .addCurveToPoint:
                let c = p[0]
                let d = p[1]
                let b = p[2]
                run(b) { t in
                    let u = 1 - t
                    return CGPoint(
                        x: u * u * u * a.x + 3 * u * u * t * c.x + 3 * u * t * t * d.x + t * t * t * b.x,
                        y: u * u * u * a.y + 3 * u * u * t * c.y + 3 * u * t * t * d.y + t * t * t * b.y)
                }
            case .closeSubpath:
                let b = first
                if a.distance(to: b) > 0.01 { run(b) { t in CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) } }
                out.closeSubpath()
            @unknown default: break
            }
        }
        return out
    }

    /// A ragged star that sits behind the letters.
    public static func star(around r: CGRect, seed: UUID) -> CGPath {
        var dice = Dice(seed)
        let n = 15
        let path = CGMutablePath()
        let a = r.width * 0.70
        let b = r.height * 0.98
        for i in 0..<(n * 2) {
            let t = (Double(i) + dice.signed() * 0.25) / Double(n * 2) * 2 * .pi
            let k = i % 2 == 0 ? dice.range(1.04...1.42) : dice.range(0.74...0.86)
            let p = CGPoint(x: r.midX + cos(t) * a * k, y: r.midY + sin(t) * b * k)
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.closeSubpath()
        return path
    }
}
