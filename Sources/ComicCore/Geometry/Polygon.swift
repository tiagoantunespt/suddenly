import CoreGraphics
import Foundation

/// A convex polygon. Panels start as a rectangle and are only ever cut by straight lines, so they stay convex.
public struct Polygon: Equatable, Sendable {
    public var points: [CGPoint]

    public init(_ points: [CGPoint]) { self.points = points }

    public init(_ r: CGRect) {
        points = [
            CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY),
        ]
    }

    public var isEmpty: Bool { points.count < 3 }

    public var bounds: CGRect {
        guard let f = points.first else { return .zero }
        var lo = f
        var hi = f
        for p in points {
            lo.x = min(lo.x, p.x)
            lo.y = min(lo.y, p.y)
            hi.x = max(hi.x, p.x)
            hi.y = max(hi.y, p.y)
        }
        return CGRect(x: lo.x, y: lo.y, width: hi.x - lo.x, height: hi.y - lo.y)
    }

    public var area: CGFloat {
        guard points.count > 2 else { return 0 }
        var sum: CGFloat = 0
        for i in points.indices {
            let a = points[i]
            let b = points[(i + 1) % points.count]
            sum += a.x * b.y - b.x * a.y
        }
        return abs(sum) / 2
    }

    public var centroid: CGPoint {
        guard points.count > 2 else { return points.first ?? .zero }
        var x: CGFloat = 0
        var y: CGFloat = 0
        var sum: CGFloat = 0
        for i in points.indices {
            let a = points[i]
            let b = points[(i + 1) % points.count]
            let c = a.x * b.y - b.x * a.y
            x += (a.x + b.x) * c
            y += (a.y + b.y) * c
            sum += c
        }
        guard abs(sum) > 0.0001 else { return CGPoint(x: bounds.midX, y: bounds.midY) }
        return CGPoint(x: x / (3 * sum), y: y / (3 * sum))
    }

    public func contains(_ p: CGPoint) -> Bool {
        guard points.count > 2 else { return false }
        var sign: CGFloat = 0
        for i in points.indices {
            let a = points[i]
            let b = points[(i + 1) % points.count]
            let c = (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)
            if c != 0 { if sign == 0 { sign = c } else if (c > 0) != (sign > 0) { return false } }
        }
        return true
    }

    /// Distance from an inside point to the nearest edge; negative when outside.
    public func clearance(_ p: CGPoint) -> CGFloat {
        guard points.count > 2 else { return -.infinity }
        let d = points.indices.map { i -> CGFloat in p.distance(toSegment: points[i], points[(i + 1) % points.count]) }.min()!
        return contains(p) ? d : -d
    }

    /// The part of the polygon on the side of a line that `normal` points away from.
    public func clipped(at point: CGPoint, normal: CGVector) -> Polygon {
        func side(_ p: CGPoint) -> CGFloat { (p.x - point.x) * normal.dx + (p.y - point.y) * normal.dy }
        var out: [CGPoint] = []
        for i in points.indices {
            let a = points[i]
            let b = points[(i + 1) % points.count]
            let da = side(a)
            let db = side(b)
            if da <= 0 { out.append(a) }
            if (da < 0 && db > 0) || (da > 0 && db < 0) {
                let t = da / (da - db)
                out.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
        }
        return Polygon(out)
    }

    public func clipped(to r: CGRect) -> Polygon {
        let far = CGPoint(x: r.maxX, y: r.maxY)
        return clipped(at: r.origin, normal: CGVector(dx: -1, dy: 0)).clipped(at: r.origin, normal: CGVector(dx: 0, dy: -1))
            .clipped(at: far, normal: CGVector(dx: 1, dy: 0)).clipped(at: far, normal: CGVector(dx: 0, dy: 1))
    }

    public func inset(by d: CGFloat) -> Polygon {
        let c = centroid
        var result = self
        for i in points.indices {
            let a = points[i]
            let b = points[(i + 1) % points.count]
            let len = a.distance(to: b)
            guard len > 0.001 else { continue }
            var n = CGVector(dx: (b.y - a.y) / len, dy: -(b.x - a.x) / len)
            if (a.x - c.x) * n.dx + (a.y - c.y) * n.dy < 0 { n = CGVector(dx: -n.dx, dy: -n.dy) }
            result = result.clipped(at: CGPoint(x: a.x - n.dx * d, y: a.y - n.dy * d), normal: n)
        }
        return result
    }

    public var path: CGPath {
        let p = CGMutablePath()
        if points.count > 2 {
            p.addLines(between: points)
            p.closeSubpath()
        }
        return p
    }
}

extension CGPoint {
    public func distance(to p: CGPoint) -> CGFloat { hypot(x - p.x, y - p.y) }

    public func distance(toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let l = (b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)
        guard l > 0 else { return distance(to: a) }
        let t = max(0, min(1, ((x - a.x) * (b.x - a.x) + (y - a.y) * (b.y - a.y)) / l))
        return distance(to: CGPoint(x: a.x + t * (b.x - a.x), y: a.y + t * (b.y - a.y)))
    }

    public func moved(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint { CGPoint(x: x + dx, y: y + dy) }

    public func rotated(around c: CGPoint, by angle: CGFloat) -> CGPoint {
        let dx = x - c.x
        let dy = y - c.y
        return CGPoint(x: c.x + dx * cos(angle) - dy * sin(angle), y: c.y + dx * sin(angle) + dy * cos(angle))
    }
}

extension CGRect {
    public var center: CGPoint { CGPoint(x: midX, y: midY) }
    public init(center: CGPoint, size: CGSize) {
        self.init(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
    }
    public var area: CGFloat { isNull || isEmpty ? 0 : width * height }
}

/// Small repeatable random numbers, so hand-drawn wobble is the same every time a page is drawn.
public struct Dice: Sendable {
    var state: UInt64

    public init(_ seed: UInt64) {
        state = seed &* 0x9E37_79B9_7F4A_7C15 &+ 0x1234567
        for _ in 0..<3 { _ = next() }
    }

    public init(_ id: UUID) {
        let b = id.uuid
        self.init(UInt64(b.0) << 40 | UInt64(b.1) << 32 | UInt64(b.2) << 24 | UInt64(b.3) << 16 | UInt64(b.4) << 8 | UInt64(b.5))
    }

    /// 0..<1
    public mutating func next() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double((state >> 33) & 0xFFFFFFF) / Double(0x1000_0000)
    }

    public mutating func signed() -> Double { next() * 2 - 1 }
    public mutating func range(_ r: ClosedRange<Double>) -> Double { r.lowerBound + next() * (r.upperBound - r.lowerBound) }
}
