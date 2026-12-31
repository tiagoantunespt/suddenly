import CoreGraphics
import Foundation

/// Drawing the way a cartoonist would: soft closed curves, and lines that swell and taper.
struct Sketch {
    typealias P = (CGFloat, CGFloat)
    let c: CGContext
    /// The outline's width in the units now in use. It stays the same on paper however a figure is scaled.
    var pen: CGFloat

    /// A picture of `size` points, drawn with y pointing down.
    static func picture(_ size: CGSize, scale: CGFloat = 3.5, _ body: (Sketch, CGFloat, CGFloat) -> Void) -> CGImage {
        let w = Int((size.width * scale).rounded())
        let h = Int((size.height * scale).rounded())
        let c = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.translateBy(x: 0, y: CGFloat(h))
        c.scaleBy(x: scale, y: -scale)
        body(Sketch(c: c, pen: 1.7), size.width, size.height)
        return c.makeImage()!
    }

    func at(_ x: CGFloat, _ y: CGFloat, _ k: CGFloat = 1, turn: CGFloat = 0, flip: Bool = false, _ body: (Sketch) -> Void) {
        c.saveGState()
        defer { c.restoreGState() }
        c.translateBy(x: x, y: y)
        c.rotate(by: turn)
        c.scaleBy(x: flip ? -k : k, y: k)
        body(Sketch(c: c, pen: pen / k))
    }

    func clip(_ p: CGPath, _ body: () -> Void) {
        c.saveGState()
        c.addPath(p)
        c.clip()
        body()
        c.restoreGState()
    }
    func fill(_ p: CGPath, _ i: Ink) {
        c.addPath(p)
        c.setFillColor(i.cgColor)
        c.fillPath()
    }
    func line(_ p: CGPath, _ w: CGFloat = 1, _ i: Ink = .black) {
        c.addPath(p)
        c.setStrokeColor(i.cgColor)
        c.setLineWidth(pen * w)
        c.setLineJoin(.round)
        c.setLineCap(.round)
        c.strokePath()
    }
    func shape(_ p: CGPath, _ i: Ink, _ w: CGFloat = 1) {
        fill(p, i)
        line(p, w)
    }
    func fade(_ p: CGPath, _ a: Ink, _ b: Ink, _ from: P, _ to: P) {
        clip(p) {
            guard
                let g = CGGradient(
                    colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [a.cgColor, b.cgColor] as CFArray, locations: nil)
            else { return }
            c.drawLinearGradient(
                g, start: CGPoint(x: from.0, y: from.1), end: CGPoint(x: to.0, y: to.1),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
    }
    func glow(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ i: Ink) {
        guard
            let g = CGGradient(
                colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [i.cgColor, i.with(alpha: 0).cgColor] as CFArray, locations: nil
            )
        else { return }
        c.drawRadialGradient(g, startCenter: CGPoint(x: x, y: y), startRadius: 0, endCenter: CGPoint(x: x, y: y), endRadius: r, options: [])
    }
    /// A stroke of the brush: thick in the middle, gone at the ends.
    func brush(_ p: [P], _ w: CGFloat = 1, _ i: Ink = .black) { fill(Self.brush(p, pen * w), i) }
    func words(_ t: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ i: Ink) {
        fill(
            EffectArt(SoundEffect(text: t, center: CGPoint(x: x, y: y), size: Double(size), rotation: 0, shape: .straight, amount: 0))
                .letters, i)
    }

    // MARK: Paths

    static func blob(_ p: [P]) -> CGPath {
        let out = CGMutablePath()
        let n = p.count
        func at(_ i: Int) -> P { p[(i + n) % n] }
        out.move(to: CGPoint(x: p[0].0, y: p[0].1))
        for i in 0..<n { add(out, at(i - 1), at(i), at(i + 1), at(i + 2)) }
        out.closeSubpath()
        return out
    }
    static func curve(_ p: [P]) -> CGPath {
        let out = CGMutablePath()
        let n = p.count
        func at(_ i: Int) -> P { p[max(0, min(n - 1, i))] }
        out.move(to: CGPoint(x: p[0].0, y: p[0].1))
        for i in 0..<(n - 1) { add(out, at(i - 1), at(i), at(i + 1), at(i + 2)) }
        return out
    }
    private static func add(_ out: CGMutablePath, _ a: P, _ b: P, _ c: P, _ d: P) {
        out.addCurve(
            to: CGPoint(x: c.0, y: c.1), control1: CGPoint(x: b.0 + (c.0 - a.0) / 6, y: b.1 + (c.1 - a.1) / 6),
            control2: CGPoint(x: c.0 - (d.0 - b.0) / 6, y: c.1 - (d.1 - b.1) / 6))
    }
    static func poly(_ p: [P]) -> CGPath {
        let out = CGMutablePath()
        out.addLines(between: p.map { CGPoint(x: $0.0, y: $0.1) })
        out.closeSubpath()
        return out
    }
    static func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat? = nil) -> CGPath {
        let ry = ry ?? rx
        return CGPath(ellipseIn: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2), transform: nil)
    }
    static func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat = 0) -> CGPath {
        let r = min(r, w / 2, h / 2)
        return CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil)
    }
    /// A limb or a tail: a curve with a thickness.
    static func tube(_ p: [P], _ width: CGFloat, cap: CGLineCap = .round) -> CGPath {
        curve(p).copy(strokingWithWidth: width, lineCap: cap, lineJoin: .round, miterLimit: 4).union(CGMutablePath())
    }

    static func brush(_ p: [P], _ width: CGFloat) -> CGPath {
        let n = p.count
        let steps = max(8, (n - 1) * 10)
        func at(_ i: Int) -> P { p[max(0, min(n - 1, i))] }
        func point(_ t: CGFloat) -> CGPoint {
            let f = t * CGFloat(n - 1)
            let i = min(n - 2, Int(f))
            let u = f - CGFloat(i)
            let a = at(i - 1)
            let b = at(i)
            let c = at(i + 1)
            let d = at(i + 2)
            func mix(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
                0.5 * (2 * b + (c - a) * u + (2 * a - 5 * b + 4 * c - d) * u * u + (3 * b - a - 3 * c + d) * u * u * u)
            }
            return CGPoint(x: mix(a.0, b.0, c.0, d.0), y: mix(a.1, b.1, c.1, d.1))
        }
        var left: [CGPoint] = []
        var right: [CGPoint] = []
        for k in 0...steps {
            let t = CGFloat(k) / CGFloat(steps)
            let q = point(t)
            let a = point(max(0, t - 0.01))
            let b = point(min(1, t + 0.01))
            let l = max(0.0001, hypot(b.x - a.x, b.y - a.y))
            let swell: CGFloat = sin(CGFloat.pi * min(1, max(0, t)))
            let half: CGFloat = width / 2 * pow(swell, 0.6)
            let nx = -(b.y - a.y) / l * half
            let ny = (b.x - a.x) / l * half
            left.append(CGPoint(x: q.x + nx, y: q.y + ny))
            right.append(CGPoint(x: q.x - nx, y: q.y - ny))
        }
        let out = CGMutablePath()
        out.addLines(between: left + right.reversed())
        out.closeSubpath()
        return out
    }
}

extension Dice {
    mutating func roll(_ a: CGFloat = 0, _ b: CGFloat = 1) -> CGFloat { a + (b - a) * CGFloat(next()) }
}
