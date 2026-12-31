import CoreGraphics
import Foundation

/// The outlines of balloons and their tails.
public enum BalloonShape {
    /// Exponent of the superellipse: 2 is an ellipse, higher is boxier. Hand-drawn balloons sit a little above 2.
    static let squareness: CGFloat = 2.3

    public static func body(_ kind: Balloon.Kind, center c: CGPoint, size: CGSize, seed: UUID, unit: CGFloat) -> CGPath {
        var dice = Dice(seed)
        let a = size.width / 2
        let b = size.height / 2
        switch kind {
        case .speech, .whisper:
            let p1 = dice.next() * 6.28
            let p2 = dice.next() * 6.28
            return smooth(
                (0..<44).map { i in
                    let t = Double(i) / 44 * 2 * .pi
                    let wobble = 1 + 0.010 * sin(2 * t + p1) + 0.007 * sin(3 * t + p2)
                    return edge(t, a * wobble, b * wobble, c)
                })
        case .thought:
            // A ring of overlapping puffs.
            let around = .pi * (3 * (a + b) - sqrt((3 * a + b) * (a + 3 * b)))
            let n = max(8, Int(around / (unit * 2.5)))
            var path: CGPath = CGPath(
                ellipseIn: CGRect(center: c, size: CGSize(width: size.width * 0.93, height: size.height * 0.91)), transform: nil)
            for i in 0..<n {
                let t = (Double(i) + dice.signed() * 0.12) / Double(n) * 2 * .pi
                let e = edge(t, a * 0.88, b * 0.85, c)
                let r = around / Double(n) * dice.range(0.60...0.72)
                path = path.union(CGPath(ellipseIn: CGRect(center: e, size: CGSize(width: r * 2, height: r * 1.9)), transform: nil))
            }
            return path
        case .shout:
            let n = max(13, Int((a + b) / (unit * 0.92)))
            let path = CGMutablePath()
            for i in 0..<(n * 2) {
                let t = (Double(i) + dice.signed() * 0.22) / Double(n * 2) * 2 * .pi
                let spike = i % 2 == 0
                let reach = spike ? unit * dice.range(0.75...1.9) : 0
                let e = edge(t, a, b, c)
                let l = max(e.distance(to: c), 1)
                let q = CGPoint(x: e.x + (e.x - c.x) / l * reach, y: e.y + (e.y - c.y) / l * reach)
                if i == 0 { path.move(to: q) } else { path.addLine(to: q) }
            }
            path.closeSubpath()
            return path
        case .electric:
            // A box with nervous edges.
            let r = CGRect(center: c, size: size)
            let step = unit * 1.15
            let jag = unit * 0.34
            let path = CGMutablePath()
            var points: [CGPoint] = []
            func side(_ from: CGPoint, _ to: CGPoint, _ nx: CGFloat, _ ny: CGFloat) {
                let n = max(4, Int(from.distance(to: to) / step) * 2)
                for i in 0..<n {
                    let t = CGFloat(i) / CGFloat(n)
                    let out = i % 2 == 0 ? 0 : jag * dice.range(0.7...1.3)
                    points.append(CGPoint(x: from.x + (to.x - from.x) * t + nx * out, y: from.y + (to.y - from.y) * t + ny * out))
                }
            }
            side(CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), 0, -1)
            side(CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), 1, 0)
            side(CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY), 0, 1)
            side(CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.minY), -1, 0)
            path.addLines(between: points)
            path.closeSubpath()
            return path
        case .caption, .plain:
            return CGPath(rect: CGRect(center: c, size: size), transform: nil)
        }
    }

    /// A tail as part of the balloon's outline, or as separate puffs for a thought.
    public static func tail(_ kind: Balloon.Kind, _ tail: Tail, center c: CGPoint, size: CGSize, unit: CGFloat) -> (
        joined: CGPath?, loose: [CGRect]
    ) {
        let tip = tail.tip
        let length = c.distance(to: tip)
        guard length > 1, kind != .plain, kind != .caption || tail.width > 0 else { return (nil, []) }
        let angle = atan2(tip.y - c.y, tip.x - c.x)
        let rim = edge(angleParameter(angle, size), size.width / 2, size.height / 2, c)
        let reach = c.distance(to: rim)
        guard length > reach + unit * 0.25 else { return (nil, []) }
        let d = CGVector(dx: (tip.x - c.x) / length, dy: (tip.y - c.y) / length)
        let n = CGVector(dx: -d.dy, dy: d.dx)
        let out = length - reach
        switch kind {
        case .thought:
            return (
                nil,
                [(0.24, 0.62), (0.58, 0.42), (0.9, 0.26)].map { t, r in
                    let sag = sin(t * .pi) * out * tail.bend * 0.3
                    let k = reach + out * t
                    return CGRect(
                        center: CGPoint(x: c.x + d.dx * k + n.dx * sag, y: c.y + d.dy * k + n.dy * sag),
                        size: CGSize(width: unit * r * 2.1 * tail.width, height: unit * r * 1.8 * tail.width))
                }
            )
        case .electric:
            let base = CGPoint(x: c.x + d.dx * reach * 0.7, y: c.y + d.dy * reach * 0.7)
            let w = unit * 0.62 * tail.width
            let mid = CGPoint(x: rim.x + d.dx * out * 0.45, y: rim.y + d.dy * out * 0.45)
            let k = unit * 0.7
            let p = CGMutablePath()
            p.addLines(between: [
                CGPoint(x: base.x + n.dx * w, y: base.y + n.dy * w), CGPoint(x: mid.x + n.dx * k, y: mid.y + n.dy * k),
                CGPoint(x: mid.x + n.dx * k * 0.2 + d.dx * unit * 0.3, y: mid.y + n.dy * k * 0.2 + d.dy * unit * 0.3), tip,
                CGPoint(x: mid.x - n.dx * k * 0.7, y: mid.y - n.dy * k * 0.7),
                CGPoint(x: mid.x + n.dx * k * 0.15 - d.dx * unit * 0.3, y: mid.y + n.dy * k * 0.15 - d.dy * unit * 0.3),
                CGPoint(x: base.x - n.dx * w, y: base.y - n.dy * w),
            ])
            p.closeSubpath()
            return (p, [])
        default:
            let base = CGPoint(x: c.x + d.dx * reach * 0.62, y: c.y + d.dy * reach * 0.62)
            let w = min(unit * (kind == .shout ? 0.95 : 0.78) * tail.width, min(size.width, size.height) * 0.3)
            let run = base.distance(to: tip)
            let sag = run * tail.bend * 0.42
            let mid = CGPoint(x: base.x + d.dx * run * 0.52 + n.dx * sag, y: base.y + d.dy * run * 0.52 + n.dy * sag)
            let p = CGMutablePath()
            p.move(to: CGPoint(x: base.x + n.dx * w, y: base.y + n.dy * w))
            p.addQuadCurve(to: tip, control: CGPoint(x: mid.x + n.dx * w * 0.5, y: mid.y + n.dy * w * 0.5))
            p.addQuadCurve(
                to: CGPoint(x: base.x - n.dx * w, y: base.y - n.dy * w),
                control: CGPoint(x: mid.x - n.dx * w * 0.5, y: mid.y - n.dy * w * 0.5))
            p.closeSubpath()
            return (p, [])
        }
    }

    /// The neck between two balloons by the same speaker.
    public static func neck(_ a: CGPoint, _ b: CGPoint, unit: CGFloat) -> CGPath {
        let l = max(a.distance(to: b), 1)
        let n = CGVector(dx: -(b.y - a.y) / l, dy: (b.x - a.x) / l)
        let w = unit * 0.55
        let p = CGMutablePath()
        let m = CGPoint(x: (a.x + b.x) / 2 + n.dx * unit * 0.6, y: (a.y + b.y) / 2 + n.dy * unit * 0.6)
        p.move(to: a.moved(n.dx * w, n.dy * w))
        p.addQuadCurve(to: b.moved(n.dx * w, n.dy * w), control: m.moved(n.dx * w, n.dy * w))
        p.addLine(to: b.moved(-n.dx * w, -n.dy * w))
        p.addQuadCurve(to: a.moved(-n.dx * w, -n.dy * w), control: m.moved(-n.dx * w, -n.dy * w))
        p.closeSubpath()
        return p
    }

    static func edge(_ t: CGFloat, _ a: CGFloat, _ b: CGFloat, _ c: CGPoint) -> CGPoint {
        let k = 2 / squareness
        let ct = cos(t)
        let st = sin(t)
        return CGPoint(x: c.x + a * pow(abs(ct), k) * (ct < 0 ? -1 : 1), y: c.y + b * pow(abs(st), k) * (st < 0 ? -1 : 1))
    }

    /// The curve parameter whose point lies in the direction `angle` from the center.
    static func angleParameter(_ angle: CGFloat, _ size: CGSize) -> CGFloat {
        let p = squareness / 2
        let x = abs(cos(angle)) / max(size.width, 1)
        let y = abs(sin(angle)) / max(size.height, 1)
        let t = atan2(pow(y, p), pow(x, p))
        return cos(angle) >= 0 ? (sin(angle) >= 0 ? t : -t) : (sin(angle) >= 0 ? .pi - t : .pi + t)
    }

    /// A closed smooth curve through points.
    static func smooth(_ p: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        let n = p.count
        guard n > 2 else { return path }
        path.move(to: p[0])
        for i in 0..<n {
            let a = p[(i + n - 1) % n]
            let b = p[i]
            let c = p[(i + 1) % n]
            let d = p[(i + 2) % n]
            path.addCurve(
                to: c, control1: CGPoint(x: b.x + (c.x - a.x) / 6, y: b.y + (c.y - a.y) / 6),
                control2: CGPoint(x: c.x - (d.x - b.x) / 6, y: c.y - (d.y - b.y) / 6))
        }
        path.closeSubpath()
        return path
    }
}
