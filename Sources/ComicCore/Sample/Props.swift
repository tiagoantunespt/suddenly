import CoreGraphics
import Foundation

private func hex(_ v: UInt32, _ a: Double = 1) -> Ink { Ink(hex: v, alpha: a) }

/// Chance that falls the same way every time.
final class Luck {
    private var d: Dice
    init(_ seed: UInt64) { d = Dice(seed) }
    func roll(_ a: CGFloat = 0, _ b: CGFloat = 1) -> CGFloat { d.roll(a, b) }
    func pick<T>(_ a: [T]) -> T { a[min(a.count - 1, Int(roll() * CGFloat(a.count)))] }
    /// Goes round `n` of something, from anywhere, so that neighbors differ.
    func turn(_ n: Int) -> Int {
        if count == nil { count = Int(roll(0, 60)) }
        count! += 1
        return count! % n
    }
    private var count: Int?
}

/// What places are furnished with. Things stand on 0, 0 and reach up from there; one unit is about the height of a room.
/// Lines are finer than those of the people in front, colors are softer, and one switch turns day into night.
struct Props {
    typealias P = Sketch.P
    let s: Sketch, night: Bool, luck: Luck

    static let lit = hex(0xFFE391)

    // MARK: Pens and light

    /// A color by day, or what the night leaves of it.
    func c(_ v: UInt32, _ a: Double = 1) -> Ink {
        let i = hex(v, a)
        return night ? Ink(i.r * 0.42 + 0.03, i.g * 0.46 + 0.045, i.b * 0.66 + 0.16, a) : i
    }
    /// The same, lighter above zero and darker below.
    func c(_ v: UInt32, shade t: Double) -> Ink {
        t >= 0 ? c(v).mixed(with: night ? hex(0xB9C6F4) : hex(0xFFFFFF), t) : c(v).mixed(with: night ? hex(0x14163F) : hex(0x5A3D6B), -t)
    }
    var ink: Ink { night ? hex(0x14163C) : hex(0x4A4262) }

    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat = 0) -> CGPath { Sketch.box(x, y, w, h, r) }
    func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat? = nil) -> CGPath { Sketch.oval(x, y, rx, ry) }
    func poly(_ p: [P]) -> CGPath { Sketch.poly(p) }
    func blob(_ p: [P]) -> CGPath { Sketch.blob(p) }

    func at(_ x: CGFloat, _ y: CGFloat, _ k: CGFloat = 1, turn: CGFloat = 0, flip: Bool = false, _ body: (Props) -> Void) {
        s.at(x, y, k, turn: turn, flip: flip) { body(Props(s: $0, night: night, luck: luck)) }
    }
    func fill(_ p: CGPath, _ v: UInt32, _ a: Double = 1) { s.fill(p, c(v, a)) }
    func shape(_ p: CGPath, _ i: Ink, _ w: CGFloat = 1) {
        s.fill(p, i)
        s.line(p, w, ink)
    }
    func shape(_ p: CGPath, _ v: UInt32, _ w: CGFloat = 1) { shape(p, c(v), w) }
    func line(_ p: [P], _ w: CGFloat = 1, _ i: Ink? = nil) { s.line(Sketch.curve(p), w, i ?? ink) }
    func brush(_ p: [P], _ w: CGFloat = 1, _ i: Ink? = nil) { s.brush(p, w, i ?? ink) }
    func fade(_ p: CGPath, _ a: UInt32, _ b: UInt32, _ from: P, _ to: P) { s.fade(p, c(a), c(b), from, to) }
    /// Darkens one side of something.
    func shade(_ p: CGPath, _ from: P, _ to: P, _ a: Double = 0.26) {
        let i = night ? hex(0x0D1036) : hex(0x5B3A78)
        s.fade(p, i.with(alpha: 0), i.with(alpha: a), from, to)
    }
    /// Lamplight: coral far out and yellow close by, so it never turns gray on a blue wall.
    func warm(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ a: Double = 1) {
        s.glow(x, y, r, hex(0xFF9A7E, 0.5 * a))
        s.glow(x, y, r * 0.62, hex(0xFFD88A, 0.75 * a))
    }
    /// The shadow something throws on the ground.
    func ground(_ a: CGFloat, _ b: CGFloat = 0.02) { s.fill(oval(0, 0, a * 1.04, b), night ? hex(0x0D1036, 0.4) : hex(0x5B3A78, 0.2)) }
    func star(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ i: Ink = hex(0xFFF9DF)) {
        let a = r * 2.2
        let b = r * 0.5
        s.fill(poly([(x, y - a), (x + b, y - b), (x + a, y), (x + b, y + b), (x, y + a), (x - b, y + b), (x - a, y), (x - b, y - b)]), i)
    }
    /// Printed dots, from nothing at `from` to their full size at `to`.
    func dots(_ p: CGPath, _ i: Ink, pitch: CGFloat, _ from: P, _ to: P, most: CGFloat = 0.62) {
        let r = p.boundingBoxOfPath
        let dx = to.0 - from.0
        let dy = to.1 - from.1
        let l = max(0.0001, dx * dx + dy * dy)
        guard pitch > 0, r.width / pitch < 400, r.height / pitch < 400 else { return }
        s.clip(p) {
            s.c.setFillColor(i.cgColor)
            var y = r.minY
            var row = 0
            while y < r.maxY + pitch {
                var x = r.minX + (row % 2 == 0 ? 0 : pitch / 2)
                while x < r.maxX + pitch {
                    let t = min(1, max(0, ((x - from.0) * dx + (y - from.1) * dy) / l))
                    let d = pitch * most * sqrt(t)
                    if d > pitch * 0.12 { s.c.fillEllipse(in: CGRect(x: x - d / 2, y: y - d / 2, width: d, height: d)) }
                    x += pitch
                }
                y += pitch * 0.5
                row += 1
            }
        }
    }

    /// A ring of lobes: leaves, a bush, a cloud of smoke.
    func lobes(_ n: Int, _ rx: CGFloat, _ ry: CGFloat) -> CGPath {
        var out: CGPath = oval(0, 0, rx * 0.74, ry * 0.74)
        for i in 0..<n {
            let a = (CGFloat(i) + luck.roll(-0.22, 0.22)) / CGFloat(n) * 2 * .pi
            let r = luck.roll(0.32, 0.44)
            out = out.union(oval(cos(a) * rx * 0.62, sin(a) * ry * 0.62, r * rx, r * ry))
        }
        return out
    }

    // MARK: Setting things out

    struct Thing {
        var width: CGFloat
        var hangs = false
        var draw: (Props) -> Void
    }

    /// Stands things along a wall: the first at one side, the second at the other, and so on inward while there is room.
    /// What is left over becomes space between them. The outer two may stick out of the picture, and only they may stand in `clear`, a path for one.
    func along(
        _ w: CGFloat, _ g: CGFloat, _ u: CGFloat, out: (CGFloat, CGFloat) = (0.1, 0.1), gap: CGFloat = 0.05,
        clear: ClosedRange<CGFloat>? = nil, _ things: [Thing]
    ) {
        guard things.count > 1 else { return }
        let room = w / u + out.0 + out.1
        var left = [things[0]]
        var right = [things[1]]
        var used = things[0].width + things[1].width
        for t in things.dropFirst(2) where used + t.width + gap * CGFloat(left.count + right.count) <= room {
            if left.count > right.count { right.append(t) } else { left.append(t) }
            used += t.width
        }
        let row = left + right.reversed()
        let slack = (room - used) / CGFloat(row.count - 1)
        var x = -out.0
        var places: [(CGFloat, Thing)] = []
        for (i, t) in row.enumerated() {
            let at = x + t.width / 2
            x += t.width + slack
            if let c = clear, i > 0, i < row.count - 1, at * u > c.lowerBound - u * 0.2, at * u < c.upperBound + u * 0.2 { continue }
            places.append((at, t))
        }
        for hangs in [true, false] { for (x, t) in places where t.hangs == hangs { at(x * u, g, u) { t.draw($0) } } }
    }

    // MARK: Rooms

    func wall(_ w: CGFloat, _ h: CGFloat, _ g: CGFloat, _ u: CGFloat, _ a: UInt32, _ b: UInt32) {
        fade(box(0, 0, w, h), a, b, (0, 0), (0, g))
    }
    func stripes(_ w: CGFloat, _ g: CGFloat, _ u: CGFloat, _ v: UInt32, _ a: Double = 0.5) {
        var x = -u * luck.roll(0, 0.09)
        while x < w {
            fill(box(x, 0, u * 0.045, g), v, a)
            x += u * 0.1
        }
    }
    func skirting(_ w: CGFloat, _ g: CGFloat, _ u: CGFloat, _ v: UInt32 = 0xFFF4E2) {
        shape(box(-2, g - u * 0.042, w + 4, u * 0.042), v, 0.8)
        line([(0, g - u * 0.03), (w, g - u * 0.03)], 0.45, ink.with(alpha: 0.5))
    }
    /// Boards running away from us.
    func boards(_ w: CGFloat, _ h: CGFloat, _ g: CGFloat, _ u: CGFloat, _ a: UInt32, _ b: UInt32) {
        let r = box(0, g, w, h - g)
        let vx = w / 2
        let vy = g - u * 0.55
        let k = (h - vy) / (g - vy)
        let step = u * 0.1
        let n = Int(w / 2 / step) + 2
        fade(r, a, b, (0, g), (0, h))
        s.clip(r) {
            for i in -n...n {
                let x = vx + (CGFloat(i) + 0.3) * step
                line([(x, g), (vx + (x - vx) * k, h)], 0.6, ink.with(alpha: 0.6))
                for t in [luck.roll(0.05, 0.5), luck.roll(0.5, 1)] {
                    let y = g + (h - g) * t
                    let m = 1 + (k - 1) * t
                    line([(vx + (x - vx) * m, y), (vx + (x + step - vx) * m, y)], 0.6, ink.with(alpha: 0.6))
                }
            }
        }
        line([(0, g), (w, g)], 1)
    }
    /// A floor like a chessboard.
    func squares(_ w: CGFloat, _ h: CGFloat, _ g: CGFloat, _ u: CGFloat, _ a: UInt32, _ b: UInt32) {
        let r = box(0, g, w, h - g)
        let vx = w / 2
        let vy = g - u * 0.55
        let f = g - vy
        let step = u * 0.15
        let n = Int(w / 2 / step) + 2
        fill(r, a)
        s.clip(r) {
            var z: CGFloat = 1
            var row = 0
            while vy + f / z < h, z > 0.12 {
                let near = z - 0.1
                let y0 = vy + f / z
                let y1 = vy + f / near
                for i in -n...n where (i + row) & 1 == 0 {
                    let l = CGFloat(i) * step
                    let m = l + step
                    fill(poly([(vx + l / z, y0), (vx + m / z, y0), (vx + m / near, y1), (vx + l / near, y1)]), b)
                }
                z = near
                row += 1
            }
            shade(r, (0, g), (0, h), 0.14)
        }
        line([(0, g), (w, g)], 1)
    }
    /// Daylight, or the moon, falling through a window onto the floor.
    func sunbeam(_ x: CGFloat, _ g: CGFloat, _ h: CGFloat, _ u: CGFloat) {
        let y = g + (h - g) * 0.22
        let z = g + (h - g) * 0.86
        s.fill(
            poly([(x - u * 0.16, y), (x + u * 0.12, y), (x + u * 0.02, z), (x - u * 0.34, z)]),
            night ? hex(0xBFD2FF, 0.2) : hex(0xFFFBE6, 0.42))
    }
    func rug(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ v: UInt32, _ rim: UInt32) {
        shape(oval(x, y, rx, ry), rim, 0.9)
        shape(oval(x, y, rx * 0.88, ry * 0.82), v, 0.6)
        s.line(oval(x, y, rx * 0.62, ry * 0.55), 1.6, c(rim))
    }

    /// Its lower edge is at 0.
    func window(_ w: CGFloat = 0.3, _ h: CGFloat = 0.36, curtains: UInt32? = nil) {
        let glass = box(-w / 2, -h, w, h)
        let f: CGFloat = 0.02
        shape(box(-w / 2 - f, -h - f, w + f * 2, h + f * 2, 0.008), 0xFFF9EE)
        s.clip(glass) {
            if night {
                s.fade(glass, hex(0x1F2B72), hex(0x6C97D6), (0, -h), (0, 0))
                for _ in 0..<6 { star(luck.roll(-w / 2, w / 2), luck.roll(-h, -h * 0.25), luck.roll(0.004, 0.008)) }
                Stage.moon(s, w * luck.roll(-0.24, 0.24), -h * luck.roll(0.58, 0.72), w * 0.18)
            } else {
                s.fade(glass, hex(0xA6DBF3), hex(0xEAF8F8), (0, -h), (0, 0))
                cloud(w * luck.roll(-0.3, 0.3), -h * luck.roll(0.62, 0.78), w * 0.42)
                at(w * luck.roll(-0.4, 0.4), h * 0.05) { $0.s.fill($0.lobes(7, w * 0.42, h * 0.3), hex(0xB5D99B)) }
            }
        }
        s.line(glass, 0.8, ink)
        for l in [[(0, -h), (0, 0)], [(-w / 2, -h * 0.52), (w / 2, -h * 0.52)]] as [[P]] {
            line(l, 3)
            line(l, 1.7, c(0xFFF9EE))
        }
        shape(box(-w / 2 - 0.045, f * 0.6, w + 0.09, 0.024, 0.006), 0xFFF9EE)
        guard let curtains else { return }
        for e in [CGFloat(-1), 1] {
            at(e * w / 2, 0, flip: e < 0) { p in
                let cloth = CGMutablePath()
                cloth.move(to: CGPoint(x: -0.085, y: -h - 0.045))
                cloth.addQuadCurve(to: CGPoint(x: 0.022, y: -h * 0.36), control: CGPoint(x: -0.05, y: -h * 0.55))
                cloth.addQuadCurve(to: CGPoint(x: -0.012, y: 0.07), control: CGPoint(x: 0.004, y: -h * 0.14))
                cloth.addLine(to: CGPoint(x: 0.09, y: 0.07))
                cloth.addLine(to: CGPoint(x: 0.085, y: -h - 0.045))
                cloth.closeSubpath()
                p.shape(cloth, curtains)
                p.shade(cloth, (0, 0), (0.1, 0), 0.22)
                for (a, b) in [(-0.03, 0.036), (0.025, 0.05), (0.06, 0.066)] as [(CGFloat, CGFloat)] {
                    p.line([(a, -h - 0.04), (b - 0.006, -h * 0.6), (b, -h * 0.36)], 0.55)
                }
                for x in [CGFloat(0.02), 0.052] { p.line([(0.045, -h * 0.34), (x, 0.065)], 0.55) }
                p.line([(0.018, -h * 0.36), (0.088, -h * 0.36)], 2.6, p.c(0xFFF3C9))
                p.line([(0.018, -h * 0.37), (0.088, -h * 0.37)], 0.6)
                p.line([(0.018, -h * 0.35), (0.088, -h * 0.35)], 0.6)
            }
        }
        line([(-w / 2 - 0.12, -h - 0.048), (w / 2 + 0.12, -h - 0.048)], 2)
        for e in [CGFloat(-1), 1] { shape(oval(e * (w / 2 + 0.125), -h - 0.048, 0.013), 0xE8B45E, 0.8) }
    }

    /// Its middle is at 0. Nobody will ask what is in it.
    func frame(_ w: CGFloat, _ h: CGFloat, _ wood: UInt32 = 0xD3A274) {
        shape(box(-w / 2 - 0.016, -h / 2 - 0.016, w + 0.032, h + 0.032, 0.005), wood)
        let r = box(-w / 2, -h / 2, w, h)
        fill(r, 0xFFFBF1)
        s.clip(r) {
            switch luck.turn(4) {
            case 0:
                fill(r, 0xCDEBF4)
                fill(oval(w * 0.22, -h * 0.18, h * 0.13), 0xFFD979)
                fill(blob([(-w * 0.7, h * 0.6), (-w * 0.35, h * 0.02), (0, h * 0.25), (w * 0.3, h * 0.08), (w * 0.8, h * 0.6)]), 0xA9D08B)
            case 1: s.fill(Self.heart(0, 0, min(w, h) * 0.3), c(0xEE8E86))
            case 2:
                fill(box(-w / 2, 0, w, h), 0x9BCBE4)
                fill(poly([(-w * 0.02, -h * 0.34), (-w * 0.02, 0), (w * 0.26, 0)]), 0xF6C1AE)
                fill(poly([(-w * 0.06, -h * 0.24), (-w * 0.06, 0), (-w * 0.22, 0)]), 0xFFFBF1)
                fill(poly([(-w * 0.28, h * 0.04), (w * 0.3, h * 0.04), (w * 0.2, h * 0.18), (-w * 0.18, h * 0.18)]), 0xC98C64)
            default: Stage.fish(s, 0, 0, min(w, h) * 0.26, c(0xF6B26B))
            }
        }
        s.line(r, 0.7, ink)
    }
    static func heart(_ x: CGFloat, _ y: CGFloat, _ k: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: x, y: y + k * 0.95))
        p.addCurve(
            to: CGPoint(x: x, y: y - k * 0.4), control1: CGPoint(x: x - k * 1.7, y: y - k * 0.15),
            control2: CGPoint(x: x - k * 0.75, y: y - k * 1.35))
        p.addCurve(
            to: CGPoint(x: x, y: y + k * 0.95), control1: CGPoint(x: x + k * 0.75, y: y - k * 1.35),
            control2: CGPoint(x: x + k * 1.7, y: y - k * 0.15))
        p.closeSubpath()
        return p
    }

    func sofa(_ v: UInt32 = 0x8FBCCD, _ w: CGFloat = 0.86) {
        let a = w / 2
        ground(a)
        for e in [CGFloat(-1), 1] { shape(box(e * (a - 0.1) - 0.014, -0.05, 0.028, 0.052), 0xA9785A) }
        let back = box(-a + 0.06, -0.37, w - 0.12, 0.3, 0.065)
        shape(back, v)
        shade(back, (0, -0.3), (0, -0.16), 0.3)
        if w > 0.6 { line([(0, -0.367), (0.004, -0.2)], 0.7) }
        for e in w > 0.6 ? [CGFloat(-1), 1] : [0] {
            shape(box(e < 0 ? -a + 0.1 : e > 0 ? 0.002 : -a + 0.1, -0.215, e == 0 ? w - 0.2 : a - 0.102, 0.1, 0.03), c(v, shade: 0.28), 0.9)
        }
        shape(box(-a + 0.06, -0.125, w - 0.12, 0.082, 0.02), c(v, shade: -0.08))
        for e in [CGFloat(-1), 1] {
            let arm = box(e * (a - 0.062) - 0.062, -0.285, 0.124, 0.242, 0.055)
            shape(arm, v)
            shade(arm, (e * (a - 0.1), 0), (e * (a - 0.1) + 0.1, 0), 0.2)
        }
        for (x, t, col) in w > 0.6
            ? [(-a + 0.2, -0.24, 0xF8CF7C), (a - 0.22, 0.2, 0xF0A08F)] : [(0.04, 0.2, 0xF8CF7C)] as [(CGFloat, CGFloat, UInt32)]
        {
            at(x, -0.27, turn: t) {
                $0.shape($0.box(-0.068, -0.068, 0.136, 0.136, 0.03), col, 0.9)
                $0.line([(-0.04, 0.045), (0, 0.03), (0.045, 0.04)], 0.5)
            }
        }
    }

    /// Stands on the floor beside the sofa, and is on at night.
    func lamp() {
        ground(0.075, 0.016)
        if night { warm(0, -0.6, 0.72) }
        shape(box(-0.065, -0.022, 0.13, 0.024, 0.012), 0x8D7B98)
        line([(0, -0.02), (0, -0.56)], 2.6)
        line([(0, -0.02), (0, -0.56)], 1.1, c(0xE8B45E))
        let hood = poly([(-0.058, -0.72), (0.058, -0.72), (0.105, -0.54), (-0.105, -0.54)])
        shape(hood, night ? hex(0xFFEDB0) : c(0xFFF0C4))
        if !night { shade(hood, (0, 0), (0.12, 0), 0.18) }
    }

    func leaf(_ a: P, _ b: P, _ wide: CGFloat, _ v: UInt32) {
        let dx = b.0 - a.0
        let dy = b.1 - a.1
        let l = max(0.001, hypot(dx, dy))
        let nx = -dy / l * wide
        let ny = dx / l * wide
        shape(
            blob([
                a, (a.0 + dx * 0.4 + nx, a.1 + dy * 0.4 + ny), (a.0 + dx * 0.78 + nx * 0.7, a.1 + dy * 0.78 + ny * 0.7), b,
                (a.0 + dx * 0.78 - nx * 0.7, a.1 + dy * 0.78 - ny * 0.7), (a.0 + dx * 0.4 - nx, a.1 + dy * 0.4 - ny),
            ]), v, 0.8)
        line([a, (a.0 + dx * 0.8, a.1 + dy * 0.8)], 0.45)
    }
    func plant(_ k: CGFloat = 1, pot: UInt32 = 0xEFA486) {
        ground(0.09 * k, 0.018)
        for (x, y, q, v) in [
            (-0.2, -0.3, 0.036, 0x8DBE86), (0.2, -0.32, 0.036, 0x8DBE86), (-0.13, -0.43, 0.038, 0x9ACB8C), (0.14, -0.44, 0.038, 0x9ACB8C),
            (0.01, -0.5, 0.04, 0xA8D596), (-0.19, -0.19, 0.03, 0xA8D596), (0.18, -0.2, 0.03, 0x9ACB8C),
        ] as [(CGFloat, CGFloat, CGFloat, UInt32)] {
            leaf((x * 0.12 * k, -0.13 * k), ((x + luck.roll(-0.025, 0.025)) * k, y * k), q * k, v)
        }
        let p = poly([(-0.085 * k, -0.15 * k), (0.085 * k, -0.15 * k), (0.062 * k, 0), (-0.062 * k, 0)])
        shape(p, pot)
        shade(p, (0, 0), (0.09 * k, 0), 0.24)
        shape(box(-0.095 * k, -0.17 * k, 0.19 * k, 0.035 * k, 0.008), pot)
    }

    func shelf(_ w: CGFloat = 0.4, _ h: CGFloat = 0.62) {
        ground(w / 2)
        shape(box(-w / 2, -h, w, h, 0.008), 0xD9AC80)
        fill(box(-w / 2 + 0.018, -h + 0.018, w - 0.036, h - 0.05), 0xB9896A)
        let rows = max(2, Int(h / 0.19))
        let step = (h - 0.05) / CGFloat(rows)
        for r in 0..<rows {
            let floor = -h + 0.018 + CGFloat(r + 1) * step - 0.016
            var x = -w / 2 + 0.026
            while x < w / 2 - 0.05 {
                let b = luck.roll(0.018, 0.034)
                let t = step * luck.roll(0.58, 0.8)
                if luck.roll() < 0.12 {
                    x += luck.roll(0.03, 0.06)
                    continue
                }
                if x + b > w / 2 - 0.022 { break }
                shape(box(x, floor - t, b, t, 0.003), luck.pick([0xEFA08F, 0xF6D083, 0x93BBD8, 0xA9CF9B, 0xF7EBD3, 0xC0A8D6]), 0.6)
                x += b
            }
            shape(box(-w / 2 + 0.01, floor, w - 0.02, 0.016), 0xD9AC80, 0.7)
        }
        s.line(box(-w / 2, -h, w, h, 0.008), 1, ink)
    }
    /// A low cupboard with a radio and a photo on it.
    func sideboard() {
        ground(0.29)
        for e in [CGFloat(-1), 1] { shape(poly([(e * 0.24, -0.08), (e * 0.2, -0.08), (e * 0.24, 0), (e * 0.255, 0)]), 0xA9785A, 0.8) }
        let b = box(-0.28, -0.28, 0.56, 0.21, 0.012)
        shape(b, 0xD9AC80)
        shade(b, (0, 0), (0.3, 0), 0.16)
        line([(0, -0.28), (0, -0.07)], 0.8)
        for e in [CGFloat(-1), 1] {
            shape(box(e * 0.14 - 0.11, -0.255, 0.22, 0.16, 0.008), c(0xD9AC80, shade: 0.2), 0.7)
            shape(oval(e * 0.05, -0.175, 0.009), 0xF6D083, 0.6)
        }
        shape(box(-0.2, -0.4, 0.2, 0.12, 0.02), 0xF0A08F)
        shape(oval(-0.145, -0.34, 0.035), 0xFFF3DA, 0.7)
        line([(-0.08, -0.36), (-0.02, -0.36)], 0.8)
        line([(-0.08, -0.335), (-0.02, -0.335)], 0.8)
        line([(-0.03, -0.4), (0.03, -0.5)], 0.7)
        at(0.14, -0.35, turn: 0.04) { $0.frame(0.09, 0.11) }
    }

    // MARK: The kitchen

    func fridge(_ v: UInt32 = 0xF3AE9E) {
        ground(0.18)
        let b = box(-0.18, -0.8, 0.36, 0.78, 0.05)
        shape(b, v)
        shade(b, (0.02, 0), (0.2, 0), 0.22)
        line([(-0.18, -0.54), (0.18, -0.54)], 1)
        s.brush([(-0.14, -0.74), (-0.145, -0.68), (-0.14, -0.62)], 1.6, c(0xFFFFFF, 0.8))
        for (a, b) in [(-0.66, -0.58), (-0.49, -0.34)] as [(CGFloat, CGFloat)] {
            line([(0.13, a), (0.13, b)], 3)
            line([(0.13, a), (0.13, b)], 1.6, c(0xFFFDF6))
        }
        at(-0.05, -0.42, turn: -0.08) {
            $0.shape($0.box(-0.05, -0.06, 0.1, 0.12), 0xFFFBF1, 0.7)
            $0.s.fill(Self.heart(0, 0, 0.022), $0.c(0xEE8E86))
            $0.shape($0.oval(0, -0.055, 0.01), 0xF6D083, 0.6)
        }
        at(0.03, -0.27, turn: 0.1) {
            $0.shape($0.box(-0.04, -0.03, 0.08, 0.06), 0xFFF0B8, 0.7)
            $0.line([(-0.02, -0.008), (0, -0.014), (0.022, -0.006)], 0.5)
            $0.line([(-0.02, 0.01), (0.012, 0.008)], 0.5)
        }
    }
    /// The run of cupboards under the worktop.
    func counter(_ w: CGFloat, _ g: CGFloat, _ u: CGFloat, _ v: UInt32 = 0xB4CFE2) {
        let top = g - u * 0.36
        let n = max(2, Int((w / (u * 0.27)).rounded(.up)))
        let d = w / CGFloat(n)
        fill(box(0, top, w, g - top), v)
        fill(box(0, g - u * 0.04, w, u * 0.04), 0x8E8AA6)
        line([(0, g - u * 0.04), (w, g - u * 0.04)], 0.8)
        for i in 0..<n {
            let x = CGFloat(i) * d
            shape(box(x + d * 0.05, top + u * 0.05, d * 0.9, u * 0.06, u * 0.008), c(v, shade: 0.22), 0.7)
            line([(x + d * 0.42, top + u * 0.08), (x + d * 0.58, top + u * 0.08)], 1.6)
            shape(box(x + d * 0.05, top + u * 0.125, d * 0.9, u * 0.185, u * 0.008), c(v, shade: 0.22), 0.7)
            shape(oval(x + d * (i % 2 == 0 ? 0.84 : 0.16), top + u * 0.17, u * 0.009), 0xF6D083, 0.6)
        }
        shade(box(0, top, w, u * 0.06), (0, top + u * 0.06), (0, top), 0.3)
        shape(box(-3, top - u * 0.012, w + 6, u * 0.034, u * 0.006), 0xEBC596)
    }
    func stove() {
        shape(box(-0.17, -0.372, 0.34, 0.37, 0.01), 0xFBF4E8)
        shape(box(-0.13, -0.24, 0.26, 0.16, 0.015), 0x6E6A8C, 0.9)
        s.brush([(-0.09, -0.12), (-0.05, -0.18), (-0.02, -0.215)], 1.4, c(0xFFFFFF, 0.5))
        line([(-0.12, -0.265), (0.12, -0.265)], 2)
        for k in 0..<4 { shape(oval(-0.105 + CGFloat(k) * 0.07, -0.32, 0.015), 0xF0A08F, 0.7) }
        for (x, y, r) in [(-0.075, -0.56, 0.02), (-0.045, -0.66, 0.03), (-0.085, -0.76, 0.038)] as [(CGFloat, CGFloat, CGFloat)] {
            s.fill(oval(x, y, r * 1.4, r), c(0xFFFFFF, 0.7))
        }
        let pot = box(-0.14, -0.47, 0.15, 0.095, 0.02)
        shape(pot, 0x9FB4D6)
        shade(pot, (-0.05, 0), (0.02, 0), 0.24)
        shape(box(-0.15, -0.488, 0.17, 0.022, 0.01), 0xB9CBE4)
        shape(oval(-0.065, -0.498, 0.012), 0x8D7B98, 0.7)
        shape(box(0.045, -0.405, 0.1, 0.032, 0.014), 0x8D7B98)
        line([(0.14, -0.395), (0.24, -0.42)], 2.4)
        shape(box(-0.18, -0.38, 0.36, 0.016), 0xD8D2E0, 0.8)
    }
    /// Spoons and pans on a rail.
    func rail() {
        line([(-0.2, -0.6), (0.2, -0.6)], 2.2)
        for e in [CGFloat(-1), 1] { shape(oval(e * 0.2, -0.6, 0.011), 0xF6D083, 0.7) }
        line([(-0.13, -0.6), (-0.13, -0.53)], 1.8)
        shape(oval(-0.13, -0.495, 0.045), 0x9FB4D6)
        s.line(oval(-0.13, -0.495, 0.03), 0.6, ink)
        line([(-0.03, -0.6), (-0.03, -0.51)], 2.4)
        shape(blob([(-0.055, -0.52), (-0.005, -0.52), (-0.008, -0.47), (-0.03, -0.455), (-0.052, -0.47)]), 0xDDE6F0, 0.9)
        line([(0.055, -0.6), (0.055, -0.5)], 2.4)
        shape(box(0.032, -0.52, 0.046, 0.065, 0.008), 0xEBC596, 0.9)
        for x in [CGFloat(0.047), 0.062] { line([(x, -0.507), (x, -0.47)], 0.6) }
        shape(poly([(0.115, -0.6), (0.185, -0.6), (0.18, -0.47), (0.12, -0.47)]), 0xF0A08F, 0.9)
        fill(box(0.119, -0.51, 0.062, 0.018), 0xFFF9EE)
    }
    /// A tap in front of the window, or only the window.
    func sink(tap: Bool = true) {
        at(0, -0.47) { $0.window(0.32, 0.3) }
        guard tap else {
            for (x, v) in [(-0.1, 0xF0A08F), (0, 0xF6D083), (0.1, 0x9FC4DC)] as [(CGFloat, UInt32)] {
                at(x, -0.375, 0.42) { $0.plant(pot: v) }
            }
            return
        }
        line([(0, -0.37), (0, -0.47), (0.02, -0.505), (0.055, -0.505), (0.07, -0.47)], 3.4)
        line([(0, -0.37), (0, -0.47), (0.02, -0.505), (0.055, -0.505), (0.07, -0.47)], 1.9, c(0xDDE6F0))
        shape(box(-0.11, -0.385, 0.24, 0.014, 0.006), 0xDDE6F0, 0.8)
        at(-0.17, -0.375, 0.42) { $0.plant(pot: 0xF6D083) }
    }
    func jars() {
        for y in [CGFloat(-0.56)] {
            var x: CGFloat = -0.17
            for v in [0xF0A08F, 0xF6D083, 0xB9D59F, 0xC0A8D6] as [UInt32] {
                let t = luck.roll(0.07, 0.1)
                shape(box(x, y - t, 0.066, t, 0.012), 0xEAF4F6, 0.8)
                fill(box(x + 0.008, y - t * 0.7, 0.05, t * 0.64, 0.008), v)
                shape(box(x + 0.006, y - t - 0.016, 0.054, 0.018, 0.004), 0xD3A274, 0.7)
                x += 0.085
            }
            shape(box(-0.2, y, 0.4, 0.02, 0.004), 0xD9AC80)
        }
        for (k, v) in ([0xF7C4B0, 0x9FC4DC, 0xFFF3DA] as [UInt32]).enumerated() {
            let x = -0.12 + CGFloat(k) * 0.12
            line([(x, -0.54), (x + 0.012, -0.522), (x, -0.512)], 0.8)
            shape(poly([(x - 0.028, -0.515), (x + 0.03, -0.515), (x + 0.024, -0.455), (x - 0.022, -0.455)]), v, 0.8)
            s.line(oval(x + 0.035, -0.487, 0.014, 0.016), 0.9, ink)
        }
    }
    /// Breakfast, nearly.
    func toaster() {
        for x in [CGFloat(-0.11), -0.055] {
            shape(box(x, -0.5, 0.05, 0.08, 0.014), 0xF0C58E, 0.9)
            fill(box(x + 0.009, -0.489, 0.032, 0.05, 0.008), 0xFBE3B4)
        }
        let t = box(-0.14, -0.465, 0.16, 0.09, 0.024)
        shape(t, 0xF0A08F)
        shade(t, (-0.05, 0), (0.03, 0), 0.22)
        line([(0.02, -0.435), (0.035, -0.435)], 2)
        s.brush([(-0.118, -0.4), (-0.122, -0.425), (-0.112, -0.445)], 1.4, c(0xFFFFFF, 0.8))
        s.line(oval(0.115, -0.475, 0.05, 0.045), 1.8, ink)
        line([(0.17, -0.425), (0.2, -0.455)], 3)
        let k = blob([(0.06, -0.378), (0.055, -0.43), (0.085, -0.47), (0.145, -0.47), (0.175, -0.43), (0.17, -0.378)])
        shape(k, 0x9FC4DC)
        shade(k, (0.1, 0), (0.18, 0), 0.24)
        shape(oval(0.115, -0.48, 0.012), 0xF6D083, 0.7)
    }
    func bowl() {
        for (x, y, v) in [(-0.05, -0.425, 0xF6B26B), (0.045, -0.43, 0xEE8E86), (0, -0.45, 0xF6D083)] as [(CGFloat, CGFloat, UInt32)] {
            shape(oval(x, y, 0.038), v, 0.8)
        }
        shape(blob([(-0.1, -0.425), (0, -0.415), (0.1, -0.425), (0.06, -0.38), (0, -0.373), (-0.06, -0.38)]), 0xFBF4E8)
    }

    // MARK: The bedroom

    /// From the side, with the pillow on the left.
    func bed(_ v: UInt32 = 0x98B9E8) {
        ground(0.5, 0.024)
        shape(box(-0.53, -0.44, 0.06, 0.44, 0.02), 0xDDB083)
        shape(oval(-0.5, -0.45, 0.032), 0xDDB083)
        shape(box(-0.48, -0.14, 0.96, 0.08), 0xDDB083)
        shape(box(-0.475, -0.23, 0.95, 0.11, 0.035), 0xFFFBF3)
        shape(blob([(-0.45, -0.24), (-0.42, -0.33), (-0.3, -0.34), (-0.2, -0.29), (-0.21, -0.225), (-0.33, -0.215)]), 0xFFFBF3)
        line([(-0.4, -0.25), (-0.34, -0.265)], 0.6)
        let quilt = blob([
            (-0.22, -0.275), (0.02, -0.295), (0.3, -0.27), (0.475, -0.24), (0.485, -0.1), (0.3, -0.055), (0.05, -0.075), (-0.2, -0.05),
            (-0.265, -0.13),
        ])
        shape(quilt, v)
        s.clip(quilt) {
            for i in 0..<5 {
                for j in 0..<3 {
                    star(-0.13 + CGFloat(i) * 0.145 + (j % 2 == 0 ? 0 : 0.07), -0.245 + CGFloat(j) * 0.075, 0.011, c(0xFFF3C4))
                }
            }
            shade(quilt, (0, -0.2), (0, -0.04), 0.26)
            fill(blob([(-0.3, -0.31), (-0.19, -0.3), (-0.17, -0.18), (-0.19, -0.03), (-0.3, -0.03)]), 0xFFF3DA)
            line([(-0.19, -0.3), (-0.17, -0.18), (-0.19, -0.03)], 0.8)
        }
        s.line(quilt, 1, ink)
        s.brush([(0.05, -0.08), (0.08, -0.14), (0.07, -0.2)], 0.8, ink)
        s.brush([(0.3, -0.07), (0.32, -0.12), (0.31, -0.16)], 0.8, ink)
        shape(box(0.46, -0.3, 0.05, 0.3, 0.018), 0xDDB083)
        shape(oval(0.485, -0.31, 0.028), 0xDDB083)
    }
    func nightstand() {
        ground(0.1)
        if night { warm(0, -0.36, 0.72) }
        shape(box(-0.095, -0.21, 0.19, 0.2, 0.01), 0xDDB083)
        shape(box(-0.075, -0.185, 0.15, 0.065, 0.006), c(0xDDB083, shade: 0.25), 0.8)
        shape(oval(0, -0.152, 0.009), 0xF6D083, 0.6)
        shape(blob([(-0.03, -0.215), (-0.04, -0.25), (0, -0.285), (0.04, -0.25), (0.03, -0.215)]), 0xF0A08F, 0.9)
        line([(0, -0.285), (0, -0.31)], 1.6)
        shape(poly([(-0.04, -0.41), (0.04, -0.41), (0.075, -0.3), (-0.075, -0.3)]), night ? hex(0xFFEDB0) : c(0xFFF0C4))
    }
    /// A shelf on the wall with a bear, a ball and a rocket.
    func toys() {
        shape(box(-0.2, -0.46, 0.4, 0.02, 0.004), 0xDDB083)
        for x in [CGFloat(-0.14), 0.14] { line([(x, -0.44), (x, -0.4), (x + 0.03, -0.44)], 0.8) }
        at(-0.1, -0.46) { p in
            for e in [CGFloat(-1), 1] {
                p.shape(p.oval(e * 0.034, -0.125, 0.018), 0xD9A87C, 0.8)
                p.shape(p.oval(e * 0.036, -0.012, 0.024, 0.016), 0xD9A87C, 0.8)
            }
            p.shape(p.oval(0, -0.035, 0.036, 0.036), 0xD9A87C, 0.8)
            p.shape(p.oval(0, -0.095, 0.042, 0.038), 0xD9A87C, 0.8)
            p.fill(p.oval(0, -0.082, 0.018, 0.013), 0xFFF0DA)
            for e in [CGFloat(-1), 1] { p.s.fill(p.oval(e * 0.015, -0.102, 0.005), p.ink) }
            p.s.fill(p.oval(0, -0.088, 0.006, 0.004), p.ink)
        }
        at(0.02, -0.46) { p in
            p.shape(p.oval(0, -0.04, 0.04), 0xF0A08F, 0.9)
            p.s.clip(p.oval(0, -0.04, 0.04)) { p.fill(p.box(-0.05, -0.05, 0.1, 0.02), 0xFFF3DA) }
            p.s.line(p.oval(0, -0.04, 0.04), 0.9, p.ink)
        }
        at(0.13, -0.46, 0.2) { $0.rocket() }
    }
    func wardrobe() {
        ground(0.2)
        let b = box(-0.2, -0.74, 0.4, 0.72, 0.015)
        shape(b, 0xF5DCC0)
        shade(b, (0, 0), (0.22, 0), 0.16)
        shape(box(-0.22, -0.765, 0.44, 0.035, 0.01), 0xF5DCC0)
        line([(0, -0.73), (0, -0.05)], 0.9)
        for e in [CGFloat(-1), 1] {
            for (y, t) in [(-0.7, 0.26), (-0.41, 0.33)] as [(CGFloat, CGFloat)] { s.line(box(e * 0.1 - 0.075, y, 0.15, t, 0.01), 0.7, ink) }
            shape(oval(e * 0.025, -0.4, 0.01), 0xF6D083, 0.7)
        }
        line([(-0.2, -0.05), (0.2, -0.05)], 0.8)
    }

    // MARK: The classroom

    func chalk(_ p: [P], _ w: CGFloat = 1.1) { s.line(Sketch.curve(p), w, c(0xF6FAF1, 0.9)) }
    /// Its lower edge is at 0. Whoever teaches stands before the middle, so what is drawn on it is at the ends.
    func blackboard(_ w: CGFloat, _ h: CGFloat) {
        shape(box(-w / 2 - 0.025, -h - 0.025, w + 0.05, h + 0.05, 0.01), 0xDDB083)
        let r = box(-w / 2, -h, w, h)
        fade(r, 0x7FAE97, 0x6B9C87, (0, -h), (0, 0))
        s.line(r, 0.8, ink)
        s.clip(r) {
            for (x, y, l) in [(-0.3, 0.3, 0.2), (0.12, 0.72, 0.3), (0.36, 0.36, 0.14)] as [(CGFloat, CGFloat, CGFloat)] {
                s.brush([(w * x, -h * y), (w * x + l * 0.5, -h * y - 0.02), (w * x + l, -h * y)], 9, c(0xF6FAF1, 0.13))
            }
        }
        at(-w / 2 + 0.13, -h + 0.12) { p in  // the sun
            p.s.line(p.oval(0, 0, 0.045), 1.1, p.c(0xFFE79A))
            for k in 0..<8 {
                let a = CGFloat(k) * .pi / 4
                p.s.line(Sketch.curve([(cos(a) * 0.062, sin(a) * 0.062), (cos(a) * 0.086, sin(a) * 0.086)]), 1.1, p.c(0xFFE79A))
            }
        }
        at(-w / 2 + 0.13, -0.05) { p in
            p.chalk([(-0.08, 0), (0.09, 0)])
            p.chalk([(-0.05, 0), (-0.05, -0.06)])
            p.chalk([(0, 0), (0, -0.09)])
            p.chalk([(0.05, 0), (0.05, -0.045)])
            for (x, y) in [(-0.05, -0.075), (0, -0.105), (0.05, -0.06)] as [(CGFloat, CGFloat)] {
                p.s.line(p.oval(x, y, 0.016), 1, p.c(0xFBC9BE))
            }
        }
        at(w / 2 - 0.15, -h + 0.07) { p in  // lines of writing nobody can read
            for (k, l) in [0.2, 0.24, 0.16].enumerated() as EnumeratedSequence<[CGFloat]> {
                let y = CGFloat(k) * 0.045
                p.chalk((0...8).map { i -> P in (-0.11 + l * CGFloat(i) / 8, y + (i % 2 == 0 ? 0 : -0.012)) }, 0.9)
            }
        }
        at(w / 2 - 0.14, -0.05) { p in
            p.s.line(p.poly([(-0.09, 0), (-0.02, 0), (-0.055, -0.07)]), 1.1, p.c(0xBFE3F2))
            p.s.line(p.box(0.02, -0.065, 0.065, 0.065), 1.1, p.c(0xFFE79A))
        }
        shape(box(-w / 2 - 0.02, 0.02, w + 0.04, 0.02, 0.004), 0xDDB083)
        for (x, v) in [(-0.2, 0xFFFFFF), (-0.14, 0xFBC9BE)] as [(CGFloat, UInt32)] {
            shape(box(w * 0.3 + x, 0.008, 0.04, 0.012, 0.004), v, 0.5)
        }
    }
    func globe() {
        shape(box(-0.17, -0.27, 0.34, 0.26, 0.01), 0xD9AC80)
        line([(0, -0.27), (0, -0.01)], 0.8)
        for e in [CGFloat(-1), 1] { shape(oval(e * 0.03, -0.14, 0.009), 0xF6D083, 0.6) }
        shape(box(-0.05, -0.29, 0.1, 0.02, 0.008), 0xA9785A, 0.8)
        s.line(oval(0, -0.385, 0.092), 1.6, c(0xE8B45E))
        line([(0, -0.29), (0, -0.3)], 2)
        let ball = oval(0, -0.385, 0.078)
        shape(ball, 0xA8D6EA)
        s.clip(ball) {
            fill(
                blob([(-0.06, -0.44), (-0.01, -0.45), (0.005, -0.41), (-0.03, -0.39), (-0.02, -0.35), (-0.05, -0.34), (-0.075, -0.4)]),
                0xB5D99B)
            fill(blob([(0.03, -0.42), (0.08, -0.42), (0.07, -0.36), (0.04, -0.35)]), 0xB5D99B)
            shade(ball, (0, -0.4), (0.07, -0.33), 0.3)
        }
        s.line(ball, 1, ink)
    }
    /// Papers on the wall, by the class.
    func papers() {
        for (x, y, t, v) in [
            (-0.1, -0.5, -0.07, 0xFFFBF1), (0.07, -0.52, 0.06, 0xFFF3C4), (-0.05, -0.35, 0.05, 0xD8EDF5), (0.11, -0.37, -0.05, 0xFFFBF1),
        ] as [(CGFloat, CGFloat, CGFloat, UInt32)] {
            at(x, y, turn: t) { p in
                p.shape(p.box(-0.066, -0.052, 0.132, 0.104), v, 0.7)
                switch p.luck.turn(3) {
                case 0: p.s.fill(Self.heart(0, 0.002, 0.024), p.c(0xEE8E86))
                case 1:
                    p.fill(p.oval(0.02, -0.02, 0.016), 0xF6B26B)
                    p.line([(-0.05, 0.03), (-0.015, 0.006), (0.012, 0.028), (0.05, 0.018)], 1, p.c(0x8FBF82))
                default: p.line([(-0.035, 0.03), (-0.035, -0.005), (-0.005, -0.03), (0.025, -0.005), (0.025, 0.03)], 0.9, p.c(0xD98873))
                }
                p.shape(p.oval(0, -0.044, 0.008), 0xEE8E86, 0.5)
            }
        }
    }
    func clock() {
        shape(oval(0, 0, 0.055), 0xFFFBF1)
        for k in 0..<12 {
            let a = CGFloat(k) * .pi / 6
            line([(cos(a) * 0.04, sin(a) * 0.04), (cos(a) * 0.047, sin(a) * 0.047)], 0.6)
        }
        line([(0, 0), (0, -0.034)], 1.2)
        line([(0, 0), (0.022, 0.012)], 1.2)
    }
    /// Seen from behind, close to us.
    func desk() {
        for e in [CGFloat(-1), 1] { shape(poly([(e * 0.17, -0.2), (e * 0.195, -0.2), (e * 0.225, 0.2), (e * 0.2, 0.2)]), 0x9FB0C8, 0.9) }
        shape(box(-0.2, -0.215, 0.4, 0.06, 0.008), 0xC69468)
        shape(poly([(-0.17, -0.29), (0.17, -0.29), (0.23, -0.205), (-0.23, -0.205)]), 0xE4BA8C)
        at(-0.05, -0.25, turn: -0.03) {
            $0.shape(
                $0.poly([(-0.07, 0.022), (-0.055, -0.026), (0.005, -0.022), (0.065, -0.026), (0.078, 0.022), (0.004, 0.028)]), 0xFFFBF1, 0.8
            )
            $0.line([(0.005, -0.022), (0.004, 0.026)], 0.6)
        }
        line([(0.08, -0.235), (0.14, -0.262)], 3)
        line([(0.08, -0.235), (0.14, -0.262)], 1.7, c(0xF6D083))
    }

    // MARK: Outdoors

    func sky(_ w: CGFloat, _ h: CGFloat, horizon y: CGFloat, _ a: UInt32 = 0x9FD6F0, _ b: UInt32 = 0xEAF6F3) {
        let all = box(0, 0, w, h)
        guard night else {
            s.fade(all, hex(a), hex(b), (0, 0), (0, y))
            return
        }
        s.fade(all, hex(0x1B2564), hex(0x7FA6DC), (0, 0), (0, y))
        for _ in 0..<max(8, Int(w * h / 2400)) { star(luck.roll(0, w), luck.roll(0, y * 0.8), luck.roll(0.6, 1.3), hex(0xFFF9DF, 0.9)) }
    }
    func cloud(_ x: CGFloat, _ y: CGFloat, _ k: CGFloat) {
        var p: CGPath = box(-0.62, -0.05, 1.24, 0.2, 0.1)
        for (cx, cy, r) in [(-0.33, -0.08, 0.2), (-0.03, -0.18, 0.27), (0.29, -0.09, 0.2)] as [(CGFloat, CGFloat, CGFloat)] {
            p = p.union(oval(cx, cy, r))
        }
        at(x, y, k) { q in
            q.s.fill(p, night ? hex(0x5F82C6, 0.75) : hex(0xFFFFFF, 0.96))
            q.s.clip(p) { q.s.fill(q.box(-0.7, 0.05, 1.4, 0.2), night ? hex(0x4567AC, 0.8) : hex(0xD5EAF4)) }
        }
    }
    /// Leaves on a trunk, about one unit tall.
    func tree(_ v: UInt32 = 0xA9D38D, trunk: CGFloat = 1) {
        ground(0.12 * trunk, 0.02)
        let t = 0.045 * trunk
        let wood = blob([
            (-t * 1.9, 0.005), (-t, -0.12), (-t * 0.8, -0.34), (-t * 1.1, -0.56), (t * 1.1, -0.56), (t * 0.8, -0.34), (t, -0.12),
            (t * 1.9, 0.005), (0, 0.012),
        ])
        shape(wood, 0xC39C78)
        shade(wood, (0, 0), (t * 1.6, 0), 0.3)
        for (x, y) in [(-0.3, -0.12), (0.2, -0.22), (-0.1, -0.3)] as [(CGFloat, CGFloat)] {
            s.brush([(t * x, y), (t * (x + 0.3), y - 0.05), (t * x, y - 0.1)], 0.6, ink)
        }
        at(0, -0.67) { p in
            let leaves = p.lobes(9, 0.31, 0.27)
            p.shape(leaves, v)
            p.s.clip(leaves) {
                p.s.fill(
                    p.blob([(0.4, -0.2), (0.2, -0.02), (0.02, 0.1), (-0.2, 0.13), (-0.36, 0.2), (0, 0.5), (0.5, 0.3)]), p.c(v, shade: -0.17)
                )
                p.s.fill(p.oval(-0.12, -0.13, 0.12, 0.085), p.c(v, shade: 0.24))
            }
            for _ in 0..<7 {
                let x = p.luck.roll(-0.2, 0.2)
                let y = p.luck.roll(-0.16, 0.15)
                p.line([(x - 0.022, y), (x - 0.008, y + 0.014), (x + 0.008, y), (x + 0.022, y + 0.012)], 0.6)
            }
        }
    }
    func pine(_ v: UInt32 = 0x93C29A) {
        ground(0.1)
        shape(box(-0.025, -0.12, 0.05, 0.12), 0xC39C78)
        for (y, a, t) in [(-0.09, 0.24, 0.34), (-0.31, 0.19, 0.32), (-0.52, 0.135, 0.3)] as [(CGFloat, CGFloat, CGFloat)] {
            let skirt = poly([
                (0, y - t), (a * 0.55, y - t * 0.4), (a * 0.42, y - t * 0.38), (a, y), (a * 0.5, y - 0.022), (a * 0.2, y + 0.018),
                (-a * 0.2, y - 0.018), (-a * 0.55, y + 0.014), (-a, y), (-a * 0.42, y - t * 0.38), (-a * 0.55, y - t * 0.4),
            ])
            shape(skirt, v)
            shade(skirt, (0, 0), (a, 0), 0.24)
        }
    }
    func bush(_ v: UInt32 = 0x9ACB86, _ k: CGFloat = 1) {
        var p: CGPath = box(-0.17 * k, -0.06 * k, 0.34 * k, 0.06 * k)
        for (x, y, r) in [(-0.13, -0.06, 0.075), (-0.04, -0.12, 0.09), (0.07, -0.1, 0.085), (0.15, -0.05, 0.065)]
            as [(CGFloat, CGFloat, CGFloat)]
        { p = p.union(oval(x * k, y * k, r * k)) }
        shape(p, v)
        s.clip(p) { s.fill(blob([(0.3 * k, -0.12 * k), (0.02 * k, -0.04 * k), (-0.25 * k, -0.02 * k), (0, 0.1 * k)]), c(v, shade: -0.16)) }
        s.line(p, 1, ink)
        for (x, y, t) in [(-0.13, -0.1, -0.9), (-0.045, -0.165, -0.3), (0.015, -0.135, 0.1), (0.135, -0.13, 0.8)]
            as [(CGFloat, CGFloat, CGFloat)]
        { at(x * k, y * k, k, turn: t) { $0.brush([(-0.018, 0.006), (0, -0.006), (0.02, 0.003)], 0.9) } }
    }
    func grass(_ v: UInt32 = 0x7DB473) {
        for (x, t) in [(-0.016, -0.03), (0, -0.045), (0.017, -0.032)] as [(CGFloat, CGFloat)] {
            brush([(x * 0.4, 0), (x * 0.7, t * 0.6), (x * 1.5, t)], 1.3, c(v))
        }
    }
    func flower(_ v: UInt32) {
        brush([(0, 0), (0.004, -0.03), (0, -0.06)], 1.2, c(0x7DB473))
        for k in 0..<5 {
            let a = CGFloat(k) * 2 * .pi / 5
            fill(oval(cos(a) * 0.014, -0.066 + sin(a) * 0.014, 0.011), v)
        }
        fill(oval(0, -0.066, 0.009), 0xFFE39A)
    }
    func bench() {
        ground(0.22)
        for e in [CGFloat(-1), 1] {
            line([(e * 0.15, -0.024), (e * 0.15, -0.26)], 2.6)
            line([(e * 0.2, 0), (e * 0.195, -0.11)], 2.6)
        }
        for y in [CGFloat(-0.275), -0.222] { shape(box(-0.22, y, 0.44, 0.036, 0.008), 0xE0AE80, 0.9) }
        shape(poly([(-0.215, -0.14), (0.215, -0.14), (0.235, -0.105), (-0.235, -0.105)]), 0xEBC596, 0.9)
        shape(box(-0.235, -0.105, 0.47, 0.018), 0xC69468, 0.8)
        for e in [CGFloat(-1), 1] { line([(e * 0.15, -0.19), (e * 0.185, -0.188), (e * 0.215, -0.17), (e * 0.215, -0.12)], 2) }
    }
    func lamppost() {
        ground(0.05, 0.012)
        if night { warm(0, -0.7, 0.5) }
        shape(poly([(-0.035, 0), (-0.018, -0.07), (0.018, -0.07), (0.035, 0)]), 0x8A89A8, 0.9)
        shape(box(-0.011, -0.64, 0.022, 0.57), 0x8A89A8, 0.9)
        shape(box(-0.026, -0.65, 0.052, 0.016, 0.005), 0x8A89A8, 0.8)
        shape(poly([(-0.03, -0.65), (0.03, -0.65), (0.046, -0.755), (-0.046, -0.755)]), night ? hex(0xFFEFB5) : c(0xF3F6EF))
        line([(0, -0.65), (0, -0.755)], 0.6)
        shape(poly([(-0.056, -0.755), (0.056, -0.755), (0.02, -0.805), (-0.02, -0.805)]), 0x8A89A8, 0.9)
        shape(oval(0, -0.815, 0.011), 0x8A89A8, 0.8)
    }

    private func pane(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, sill: Bool = true) {
        let on = night && luck.roll() < 0.55
        shape(box(x, y, w, h, 0.004), 0xFFF9EE, 0.8)
        let r = box(x + w * 0.12, y + h * 0.09, w * 0.76, h * 0.82)
        s.fill(r, night ? (on ? Self.lit : hex(0x34427E)) : hex(0xBFE2EE))
        if !night {
            s.brush([(x + w * 0.24, y + h * 0.6), (x + w * 0.42, y + h * 0.36), (x + w * 0.6, y + h * 0.2)], 1.2, hex(0xFFFFFF, 0.85))
        }
        s.line(r, 0.5, ink)
        line([(x + w / 2, y + h * 0.09), (x + w / 2, y + h * 0.91)], 0.7)
        line([(x + w * 0.12, y + h * 0.48), (x + w * 0.88, y + h * 0.48)], 0.7)
        if sill { shape(box(x - w * 0.1, y + h, w * 1.2, 0.012), 0xFFF9EE, 0.7) }
    }
    /// A house front, from its lower left corner. Three kinds, so a row of them is a street.
    func house(_ w: CGFloat, _ h: CGFloat, _ v: UInt32, kind: Int) {
        let front = box(0, -h, w, h)
        let roof: UInt32 = [0xDE9180, 0x9AA3C4, 0xC98F7B][kind % 3]
        if kind % 3 != 1 {
            shape(box(w * 0.68, -h - 0.17, 0.055, 0.12), 0xD89B86, 0.9)
            shape(box(w * 0.68 - 0.008, -h - 0.18, 0.071, 0.018), 0xF1D7C0, 0.8)
        }
        shape(front, v)
        shade(front, (w * 0.3, 0), (w, 0), 0.1)
        for _ in 0..<4 {
            let x = luck.roll(w * 0.08, w * 0.85)
            let y = -luck.roll(h * 0.35, h * 0.95)
            line([(x, y), (x + 0.022, y)], 0.5)
            line([(x + 0.012, y + 0.012), (x + 0.036, y + 0.012)], 0.5)
        }
        switch kind % 3 {
        case 0:
            shape(poly([(-0.022, -h + 0.006), (w / 2, -h - 0.17), (w + 0.022, -h + 0.006)]), roof)
            shape(oval(w / 2, -h - 0.055, 0.03), night ? Self.lit : c(0xD6EDF3), 0.8)
            line([(w / 2, -h - 0.085), (w / 2, -h - 0.025)], 0.6)
        case 1:
            shape(box(-0.014, -h - 0.032, w + 0.028, 0.045, 0.004), 0xFFF3DE)
            for k in 0..<Int(w / 0.05) { line([(0.025 + CGFloat(k) * 0.05, -h + 0.002), (0.025 + CGFloat(k) * 0.05, -h + 0.012)], 0.8) }
        default:
            shape(poly([(-0.012, -h + 0.004), (0.045, -h - 0.13), (w - 0.045, -h - 0.13), (w + 0.012, -h + 0.004)]), roof)
            for y in [CGFloat(0.04), 0.085] { line([(0.03, -h - y), (w - 0.03, -h - y)], 0.45) }
            pane(w / 2 - 0.035, -h - 0.105, 0.07, 0.085, sill: false)
            line([(w / 2 - 0.055, -h - 0.1), (w / 2, -h - 0.14), (w / 2 + 0.055, -h - 0.1)], 1.4)
        }
        let cols = w > 0.44 ? 3 : 2
        let pw = w * (cols == 3 ? 0.19 : 0.25)
        let gap = (w - pw * CGFloat(cols)) / CGFloat(cols + 1)
        for k in 0..<cols { pane(gap + CGFloat(k) * (pw + gap), -h + 0.05, pw, 0.125) }
        if kind % 3 == 1 {  // a shop
            let on = night ? Self.lit : c(0xCDE7EE)
            shape(box(w * 0.09, -0.2, w * 0.52, 0.17, 0.006), on, 0.9)
            for (x, r) in [(0.2, 0.03), (0.34, 0.04), (0.49, 0.028)] as [(CGFloat, CGFloat)] {
                shape(oval(w * x, -0.03 - r, r), luck.pick([0xF0A08F, 0xF6D083, 0xB9D59F]), 0.6)
            }
            shape(box(w * 0.68, -0.21, w * 0.22, 0.21, 0.006), 0xC98F7B, 0.9)
            shape(box(w * 0.72, -0.19, w * 0.14, 0.1), on, 0.6)
            let n = 7
            let a = w * 0.9 / CGFloat(n)
            for k in 0..<n {
                let x = w * 0.05 + CGFloat(k) * a
                shape(
                    poly([(x + 0.008, -0.265), (x + a + 0.008 * CGFloat(1 - k), -0.265), (x + a, -0.205), (x, -0.205)]),
                    k % 2 == 0 ? 0xEE9B8C : 0xFFF9EE, 0.6)
                let hem = oval(x + a / 2, -0.205, a / 2, 0.018)
                shape(hem, k % 2 == 0 ? 0xEE9B8C : 0xFFF9EE, 0.6)
            }
        } else {
            let left = kind % 2 == 0
            let x = left ? w * 0.14 : w * 0.62
            let d = w * 0.25
            shape(box(x - 0.014, -0.225, d + 0.028, 0.225, 0.008), 0xFFF9EE, 0.8)
            shape(box(x, -0.21, d, 0.21, 0.006), [0x8FB3D4, 0xD98873, 0x9FC49A][kind % 3], 0.9)
            shape(oval(x + d * 0.8, -0.1, 0.008), 0xF6D083, 0.6)
            shape(box(x + d * 0.2, -0.19, d * 0.6, 0.06, 0.004), night ? Self.lit : c(0xD6EDF3), 0.6)
            shape(box(x - 0.03, -0.018, d + 0.06, 0.02), 0xE9DED2, 0.8)
            pane(left ? w * 0.55 : w * 0.13, -0.19, w * 0.32, 0.12)
        }
    }
    func car(_ v: UInt32 = 0xF2AC9A) {
        ground(0.27, 0.018)
        shape(blob([(-0.14, -0.13), (-0.1, -0.215), (0.02, -0.235), (0.12, -0.21), (0.175, -0.13)]), v)
        shape(poly([(-0.105, -0.135), (-0.078, -0.198), (0.005, -0.212), (0.005, -0.135)]), night ? hex(0x4B5C9C) : c(0xD6EDF3), 0.8)
        shape(poly([(0.022, -0.135), (0.022, -0.212), (0.098, -0.194), (0.138, -0.135)]), night ? hex(0x4B5C9C) : c(0xD6EDF3), 0.8)
        let body = blob([
            (-0.265, -0.05), (-0.265, -0.115), (-0.16, -0.145), (0.12, -0.145), (0.245, -0.115), (0.27, -0.06), (0.2, -0.032),
            (-0.2, -0.032),
        ])
        shape(body, v)
        shade(body, (0, -0.1), (0, -0.03), 0.24)
        line([(0.012, -0.142), (0.012, -0.05)], 0.7)
        line([(-0.02, -0.105), (0, -0.105)], 1.4)
        shape(oval(0.248, -0.09, 0.014, 0.018), night ? Self.lit : c(0xFFF3C4), 0.8)
        for x in [CGFloat(-0.155), 0.155] {
            shape(oval(x, -0.035, 0.05), 0x6E6A8C)
            shape(oval(x, -0.035, 0.022), 0xDDE1EC, 0.8)
        }
    }
    func signpost() {
        ground(0.04, 0.012)
        shape(box(-0.012, -0.46, 0.024, 0.46, 0.004), 0xC39C78, 0.9)
        shape(poly([(-0.1, -0.44), (0.1, -0.45), (0.145, -0.41), (0.1, -0.37), (-0.1, -0.37)]), 0xEBC596)
        shape(poly([(0.1, -0.335), (-0.09, -0.345), (-0.135, -0.305), (-0.09, -0.27), (0.1, -0.27)]), 0xEBC596)
        for (y, x) in [(-0.41, -0.05), (-0.305, -0.04)] as [(CGFloat, CGFloat)] {
            line([(x, y), (x + 0.03, y - 0.008), (x + 0.06, y + 0.004), (x + 0.1, y - 0.004)], 0.9)
        }
    }

    // MARK: The sea

    func umbrella(_ a: UInt32 = 0xF09C8B, _ b: UInt32 = 0xFFF6E3) {
        s.fill(oval(0.16, 0.012, 0.26, 0.03), night ? hex(0x0D1036, 0.35) : hex(0xB98A4E, 0.32))
        at(0, 0, turn: -0.16) { p in
            p.line([(0, 0.01), (0, -0.62)], 3.2)
            p.line([(0, 0.01), (0, -0.62)], 1.7, p.c(0xFFF6E3))
            let top: P = (0, -0.68)
            let hood = CGMutablePath()
            hood.move(to: CGPoint(x: -0.36, y: -0.42))
            hood.addCurve(to: CGPoint(x: 0.36, y: -0.42), control1: CGPoint(x: -0.3, y: -0.76), control2: CGPoint(x: 0.3, y: -0.76))
            hood.closeSubpath()
            p.shape(hood, b)
            p.s.clip(hood) {
                let q: [CGFloat] = [-0.36, -0.235, -0.085, 0.085, 0.235, 0.36]
                for k in stride(from: 0, to: 5, by: 2) {
                    let wedge = CGMutablePath()
                    wedge.move(to: CGPoint(x: top.0, y: top.1))
                    wedge.addQuadCurve(to: CGPoint(x: q[k], y: -0.42), control: CGPoint(x: q[k] * 0.85, y: -0.62))
                    wedge.addLine(to: CGPoint(x: q[k + 1], y: -0.42))
                    wedge.addQuadCurve(to: CGPoint(x: top.0, y: top.1), control: CGPoint(x: q[k + 1] * 0.85, y: -0.62))
                    p.shape(wedge, a, 0.8)
                }
                p.shade(hood, (0, -0.55), (0.36, -0.42), 0.2)
            }
            p.s.line(hood, 1, p.ink)
            for (l, r) in [(-0.36, -0.235), (-0.235, -0.085), (-0.085, 0.085), (0.085, 0.235), (0.235, 0.36)] as [(CGFloat, CGFloat)] {
                p.line([(l, -0.42), ((l + r) / 2, -0.436), (r, -0.42)], 1)
            }
            p.shape(p.oval(0, -0.675, 0.013), 0xF6D083, 0.8)
        }
    }
    func sandcastle(_ v: UInt32 = 0xEBC88B) {
        ground(0.19, 0.022)
        shape(blob([(-0.2, 0.004), (-0.15, -0.05), (0, -0.06), (0.15, -0.05), (0.2, 0.004)]), v)
        for (x, t) in [(-0.1, 0.13), (0.1, 0.12), (0, 0.2)] as [(CGFloat, CGFloat)] {
            let q = poly([(x - 0.05, -0.02), (x - 0.042, -t), (x + 0.042, -t), (x + 0.05, -0.02)])
            shape(q, v)
            shade(q, (x, 0), (x + 0.05, 0), 0.2)
            for k in 0..<3 { shape(box(x - 0.045 + CGFloat(k) * 0.033, -t - 0.02, 0.022, 0.024), v, 0.8) }
        }
        shape(box(-0.016, -0.075, 0.032, 0.055, 0.016), 0xB98A5E, 0.8)
        line([(0, -0.22), (0, -0.31)], 1)
        shape(poly([(0, -0.31), (0.06, -0.29), (0, -0.265)]), 0xF09C8B, 0.8)
    }
    func bucket() {
        let b = poly([(-0.045, -0.085), (0.045, -0.085), (0.034, 0), (-0.034, 0)])
        shape(b, 0x92C2DE)
        shade(b, (0, 0), (0.05, 0), 0.22)
        s.line(Sketch.curve([(-0.045, -0.085), (0, -0.14), (0.045, -0.085)]), 1, ink)
        line([(0.06, 0), (0.095, -0.09)], 1.8)
        shape(oval(0.098, -0.105, 0.02, 0.026), 0xF6D083, 0.8)
    }
    func boat() {
        shape(poly([(-0.09, 0), (0.1, 0), (0.07, 0.035), (-0.06, 0.035)]), 0xE9A08F, 0.8)
        line([(0, 0), (0, -0.19)], 1)
        shape(poly([(0.008, -0.18), (0.008, -0.015), (0.09, -0.015)]), 0xFFFBF1, 0.8)
        shape(poly([(-0.008, -0.15), (-0.008, -0.015), (-0.065, -0.015)]), 0xFBE3B4, 0.8)
    }
    func gull(_ i: Ink? = nil) {
        brush([(-0.05, -0.012), (-0.026, -0.03), (0, 0)], 1.2, i)
        brush([(0, 0), (0.026, -0.03), (0.05, -0.012)], 1.2, i)
    }
    func palm() {
        ground(0.09)
        let wood = Sketch.tube([(0, 0), (0.03, -0.25), (0.1, -0.5), (0.2, -0.7)], 0.052)
        shape(wood, 0xD3AC84)
        s.clip(wood) {
            for k in 0..<12 {
                let t = CGFloat(k) / 12
                let x = 0.2 * t * t + 0.02 * t
                let y = -0.7 * t
                line([(x - 0.04, y - 0.004), (x, y + 0.012), (x + 0.04, y - 0.01)], 0.7)
            }
        }
        for (x, y, m) in [
            (-0.3, -0.1, -0.1), (0.34, -0.06, -0.1), (-0.2, 0.08, -0.06), (0.25, 0.1, -0.06), (-0.12, -0.2, -0.06), (0.17, -0.2, -0.06),
        ] as [(CGFloat, CGFloat, CGFloat)] {
            let a: P = (0.2, -0.7)
            let b: P = (0.2 + x, -0.7 + y)
            let mid: P = (0.2 + x * 0.5, -0.7 + y * 0.5 + m)
            shape(blob([a, (mid.0, mid.1 - 0.03), b, (mid.0, mid.1 + 0.035)]), 0x9ACB8C, 0.9)
            line([a, mid, b], 0.5)
        }
        for (x, y) in [(0.18, -0.67), (0.225, -0.665)] as [(CGFloat, CGFloat)] { shape(oval(x, y, 0.024), 0xB98A5E, 0.8) }
    }

    // MARK: Over the roofs

    /// A tank on legs.
    func tank() {
        for e in [CGFloat(-1), 1] {
            line([(e * 0.13, 0), (e * 0.11, -0.2)], 3)
            line([(e * 0.05, 0), (e * 0.04, -0.2)], 2)
        }
        line([(-0.13, -0.02), (0.12, -0.19)], 1.2)
        line([(0.13, -0.02), (-0.12, -0.19)], 1.2)
        shape(box(-0.16, -0.215, 0.32, 0.022), 0xB28A72)
        let b = box(-0.14, -0.48, 0.28, 0.265, 0.01)
        shape(b, 0xDDB28C)
        s.clip(b) {
            for k in 1..<8 {
                let x = -0.14 + CGFloat(k) * 0.035
                line([(x, -0.48), (x, -0.21)], 0.5)
            }
        }
        shade(b, (0, 0), (0.15, 0), 0.28)
        for y in [CGFloat(-0.42), -0.27] { line([(-0.14, y), (0.14, y)], 1.6) }
        shape(poly([(-0.165, -0.475), (0, -0.59), (0.165, -0.475)]), 0x9AA3C4)
        shape(oval(0, -0.592, 0.012), 0x9AA3C4, 0.8)
    }
    func chimney(_ v: UInt32 = 0xE0A08A) {
        let b = box(-0.09, -0.36, 0.18, 0.36)
        shape(b, v)
        s.clip(b) {
            for r in 0..<9 {
                let y = -0.36 + CGFloat(r) * 0.042
                line([(-0.09, y), (0.09, y)], 0.45)
                for k in 0..<4 {
                    let x = -0.09 + CGFloat(k) * 0.06 + (r % 2 == 0 ? 0 : 0.03)
                    line([(x, y), (x, y + 0.042)], 0.45)
                }
            }
        }
        shade(b, (0, 0), (0.1, 0), 0.26)
        shape(box(-0.108, -0.39, 0.216, 0.036, 0.005), 0xF1D7C0)
        for x in [CGFloat(-0.045), 0.045] {
            shape(poly([(x - 0.026, -0.39), (x - 0.02, -0.455), (x + 0.02, -0.455), (x + 0.026, -0.39)]), 0xCF8E78, 0.9)
        }
    }
    func aerial() {
        line([(0, 0), (0, -0.44)], 1.6)
        for (y, a) in [(-0.42, 0.1), (-0.37, 0.075), (-0.32, 0.055)] as [(CGFloat, CGFloat)] {
            line([(-a, y + 0.012), (a, y - 0.012)], 1.1)
        }
    }
    /// A pipe with a tin hat.
    func vent() {
        let pipe = box(-0.028, -0.15, 0.056, 0.15)
        shape(pipe, 0xCBD2E2)
        shade(pipe, (0, 0), (0.03, 0), 0.3)
        shape(box(-0.036, -0.075, 0.072, 0.018, 0.004), 0xDDE1EC, 0.8)
        shape(box(-0.042, -0.012, 0.084, 0.014, 0.004), 0xDDE1EC, 0.8)
        for x in [CGFloat(-0.02), 0.02] { line([(x, -0.15), (x, -0.185)], 1.4) }
        let hat = poly([(-0.062, -0.18), (0, -0.225), (0.062, -0.18)])
        shape(hat, 0xDDE1EC)
        shade(hat, (0, 0), (0.06, 0), 0.24)
    }

    // MARK: Among the trees

    /// A tree too close to see the top of: `h` high, and `a` to each side of 0.
    func trunk(_ a: CGFloat, _ h: CGFloat, _ v: UInt32 = 0xC2A183) {
        let b = Sketch.curve([(-a * 1.9, 0.04), (-a * 1.12, -0.09), (-a * 0.9, -h * 0.45), (-a, -h)]).mutableCopy()!
        b.addLine(to: CGPoint(x: a, y: -h))
        b.addPath(CGMutablePath())
        let right: [P] = [(a, -h), (a * 0.88, -h * 0.45), (a * 1.15, -0.09), (a * 2, 0.045)]
        for i in 0..<3 {
            let p0 = right[max(0, i - 1)]
            let p1 = right[i]
            let p2 = right[i + 1]
            let p3 = right[min(3, i + 2)]
            b.addCurve(
                to: CGPoint(x: p2.0, y: p2.1), control1: CGPoint(x: p1.0 + (p2.0 - p0.0) / 6, y: p1.1 + (p2.1 - p0.1) / 6),
                control2: CGPoint(x: p2.0 - (p3.0 - p1.0) / 6, y: p2.1 - (p3.1 - p1.1) / 6))
        }
        b.closeSubpath()
        shape(b, v)
        shade(b, (-a * 0.2, 0), (a * 1.1, 0), 0.34)
        s.clip(b) {
            var y = -h
            while y < 0 {
                for x in [-0.6, -0.15, 0.3, 0.7] as [CGFloat] {
                    let l = luck.roll(0.06, 0.16)
                    let j = luck.roll(-0.1, 0.1)
                    brush([(a * (x + j), y), (a * (x + j + 0.12), y + l * 0.5), (a * (x + j), y + l)], luck.roll(0.5, 1.1))
                }
                y += luck.roll(0.1, 0.16)
            }
            fill(blob([(-a * 1.3, -0.2), (-a * 0.7, -0.24), (-a * 0.62, -0.08), (-a * 0.9, 0.05), (-a * 2.2, 0.06)]), 0xB5D99B, 0.75)
        }
    }
    /// Fronds that hang over, each a stem with small leaves to both sides.
    func fern(_ v: UInt32 = 0x9ACB86) {
        for (x, y, dark) in [(-0.13, -0.2, true), (0.14, -0.19, true), (-0.21, -0.07, false), (0.21, -0.08, false), (0.02, -0.23, false)]
            as [(CGFloat, CGFloat, Bool)]
        {
            let m: P = (x * 0.35, min(-0.13, y * 1.15))
            let n = 8
            var all: CGPath = Sketch.tube([(0, 0), (m.0 * 0.75 + x * 0.12, m.1 * 0.75), (x, y)], 0.007)
            for k in 1...n {
                let q = CGFloat(k) / CGFloat(n)
                let px = 2 * (1 - q) * q * m.0 + q * q * x
                let py = 2 * (1 - q) * q * m.1 + q * q * y
                let dx = 2 * (1 - q) * m.0 + 2 * q * (x - m.0)
                let dy = 2 * (1 - q) * m.1 + 2 * q * (y - m.1)
                let l = max(0.001, hypot(dx, dy))
                let long = 0.052 * (1.15 - q * 0.8)
                let t: P = (dx / l, dy / l)
                for e in [CGFloat(-1), 1] {
                    let tip: P = (px + (t.0 * 0.45 - e * t.1 * 0.85) * long, py + (t.1 * 0.45 + e * t.0 * 0.85) * long)
                    let half: P = ((px + tip.0) / 2, (py + tip.1) / 2)
                    all = all.union(
                        blob([(px, py), (half.0 + t.0 * 0.011, half.1 + t.1 * 0.011), tip, (half.0 - t.0 * 0.011, half.1 - t.1 * 0.011)]))
                }
            }
            let green = c(v, shade: dark ? -0.16 : 0)
            s.line(all, 1.5, c(v, shade: -0.45))
            s.fill(all, green)
        }
    }
    func mushroom(_ k: CGFloat = 1, _ v: UInt32 = 0xEE9B8C) {
        shape(blob([(-0.014 * k, 0), (-0.012 * k, -0.05 * k), (0.012 * k, -0.05 * k), (0.016 * k, 0)]), 0xFFF6E3, 0.8)
        let cap = blob([
            (-0.05 * k, -0.045 * k), (-0.03 * k, -0.088 * k), (0, -0.1 * k), (0.03 * k, -0.088 * k), (0.05 * k, -0.045 * k),
            (0, -0.036 * k),
        ])
        shape(cap, v, 0.9)
        for (x, y) in [(-0.02, -0.07), (0.014, -0.08), (0.022, -0.056)] as [(CGFloat, CGFloat)] {
            fill(oval(x * k, y * k, 0.006 * k), 0xFFF6E3)
        }
    }
    func stone(_ k: CGFloat = 1, _ v: UInt32 = 0xC9C6D6) {
        let p = blob([(-0.1 * k, 0), (-0.085 * k, -0.05 * k), (-0.02 * k, -0.08 * k), (0.06 * k, -0.06 * k), (0.1 * k, 0), (0, 0.012 * k)])
        shape(p, v)
        shade(p, (0, -0.05 * k), (0.09 * k, 0), 0.3)
        line([(-0.03 * k, -0.075 * k), (-0.015 * k, -0.045 * k), (0.02 * k, -0.035 * k)], 0.6)
    }

    // MARK: Far out

    /// One unit from its fins to its nose.
    func rocket() {
        for e in [CGFloat(-1), 1] { shape(poly([(e * 0.14, -0.3), (e * 0.3, -0.08), (e * 0.28, 0.01), (e * 0.12, -0.1)]), 0xEE9B8C) }
        let b = blob([(0, -1), (0.13, -0.78), (0.18, -0.45), (0.13, -0.1), (0, -0.07), (-0.13, -0.1), (-0.18, -0.45), (-0.13, -0.78)])
        shape(b, 0xFFF9EE)
        s.clip(b) {
            fill(blob([(-0.25, -0.76), (0, -0.72), (0.25, -0.76), (0.2, -1.1), (-0.2, -1.1)]), 0xEE9B8C)
            line([(-0.2, -0.76), (0, -0.725), (0.2, -0.76)], 0.9)
            shade(b, (0, 0), (0.2, 0), 0.26)
        }
        s.line(b, 1, ink)
        shape(oval(0, -0.52, 0.075), 0x9FC4DC)
        s.line(oval(0, -0.52, 0.052), 0.6, ink)
        shape(box(-0.025, -0.24, 0.05, 0.26, 0.02), 0xEE9B8C, 0.9)
    }
    func planet(_ r: CGFloat, _ v: UInt32, ring: UInt32?) {
        let ball = oval(0, 0, r)
        if let ring {
            at(0, 0, turn: -0.28) { p in
                p.s.line(p.oval(0, 0, r * 1.75, r * 0.42), r * 90 / 9, p.ink)
                p.s.line(p.oval(0, 0, r * 1.75, r * 0.42), r * 90 / 13, p.c(ring))
            }
        }
        shape(ball, v)
        s.clip(ball) {
            for (y, t) in [(-0.45, 0.16), (0.02, 0.2), (0.5, 0.14)] as [(CGFloat, CGFloat)] {
                s.fill(
                    blob([
                        (-r * 1.2, r * y), (0, r * (y + 0.09)), (r * 1.2, r * (y - 0.05)), (r * 1.2, r * (y + t)), (0, r * (y + t + 0.09)),
                        (-r * 1.2, r * (y + t)),
                    ]), c(v, shade: 0.28))
            }
            shade(ball, (-r * 0.1, -r * 0.1), (r * 0.9, r * 0.8), 0.5)
        }
        s.line(ball, 1, ink)
        if let ring {
            at(0, 0, turn: -0.28) { p in
                p.s.clip(p.box(-r * 3, 0, r * 6, r * 2)) {
                    p.s.line(p.oval(0, 0, r * 1.75, r * 0.42), r * 90 / 9, p.ink)
                    p.s.line(p.oval(0, 0, r * 1.75, r * 0.42), r * 90 / 13, p.c(ring))
                }
            }
        }
    }

    // MARK: A party

    func balloon(_ v: UInt32, _ k: CGFloat = 1, string: CGFloat = 0.4) {
        line([(0, 0.12 * k), (0.018, 0.12 * k + string * 0.35), (-0.014, 0.12 * k + string * 0.7), (0.004, 0.12 * k + string)], 0.7)
        let b = blob([
            (0, -0.12 * k), (0.085 * k, -0.075 * k), (0.092 * k, 0.012 * k), (0.045 * k, 0.09 * k), (0, 0.115 * k), (-0.045 * k, 0.09 * k),
            (-0.092 * k, 0.012 * k), (-0.085 * k, -0.075 * k),
        ])
        shape(poly([(-0.014 * k, 0.13 * k), (0, 0.108 * k), (0.014 * k, 0.13 * k)]), v, 0.8)
        shape(b, v)
        shade(b, (0, 0), (0.09 * k, 0.09 * k), 0.26)
        s.brush([(-0.052 * k, 0.0), (-0.055 * k, -0.04 * k), (-0.03 * k, -0.08 * k)], 2, c(0xFFFFFF, 0.85))
    }
    func gift(_ a: CGFloat, _ v: UInt32, _ ribbon: UInt32) {
        ground(a / 2)
        let b = box(-a / 2, -a * 0.8, a, a * 0.8, 0.005)
        shape(b, v)
        shade(b, (0, 0), (a / 2, 0), 0.2)
        shape(box(-a * 0.09, -a * 0.8, a * 0.18, a * 0.8), ribbon, 0.7)
        shape(box(-a * 0.55, -a * 0.86, a * 1.1, a * 0.2, 0.005), v)
        shape(box(-a * 0.09, -a * 0.86, a * 0.18, a * 0.2), ribbon, 0.7)
        for e in [CGFloat(-1), 1] {
            shape(blob([(0, -a * 0.86), (e * a * 0.13, -a * 1.12), (e * a * 0.32, -a * 1.08), (e * a * 0.24, -a * 0.9)]), ribbon, 0.8)
        }
        shape(oval(0, -a * 0.89, a * 0.065), ribbon, 0.7)
    }
    /// With candles that burn whatever the hour.
    func cake() {
        shape(oval(0, 0, 0.16, 0.02), 0xEAF4F6)
        for (a, y, t, v) in [(0.13, 0.0, 0.085, 0xF9C6C9), (0.085, -0.085, 0.07, 0xFFF3DA)] as [(CGFloat, CGFloat, CGFloat, UInt32)] {
            let b = box(-a, y - t, a * 2, t, 0.012)
            shape(b, v)
            shade(b, (0, 0), (a, 0), 0.16)
            let drip = CGMutablePath()
            drip.move(to: CGPoint(x: -a, y: y - t))
            let n = 6
            for k in 0..<n {
                let x0 = -a + a * 2 * CGFloat(k) / CGFloat(n)
                let x1 = -a + a * 2 * CGFloat(k + 1) / CGFloat(n)
                let deep = y - t + 0.02 + (k % 2 == 0 ? 0.018 : 0.006)
                drip.addLine(to: CGPoint(x: x0, y: y - t + 0.012))
                drip.addQuadCurve(to: CGPoint(x: x1, y: y - t + 0.012), control: CGPoint(x: (x0 + x1) / 2, y: deep + 0.012))
            }
            drip.addLine(to: CGPoint(x: a, y: y - t))
            drip.closeSubpath()
            shape(drip, 0xFFFDF6, 0.8)
        }
        for (k, v) in ([0x9FC4DC, 0xF6D083, 0xEE9B8C] as [UInt32]).enumerated() {
            let x = CGFloat(k - 1) * 0.045
            shape(box(x - 0.006, -0.205, 0.012, 0.05), v, 0.7)
            s.glow(x, -0.225, 0.05, hex(0xFFE07A, 0.8))
            s.fill(blob([(x, -0.245), (x + 0.009, -0.222), (x, -0.21), (x - 0.009, -0.222)]), hex(0xFFB43C))
        }
    }
    /// A string of flags between two points that hangs through by `sag`.
    func bunting(_ a: P, _ b: P, _ sag: CGFloat, _ k: CGFloat) {
        let n = max(3, Int(hypot(b.0 - a.0, b.1 - a.1) / (k * 1.35)))
        func on(_ t: CGFloat) -> P { (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t + sag * 4 * t * (1 - t)) }
        for i in 0..<n {
            let t0 = (CGFloat(i) + 0.12) / CGFloat(n)
            let t1 = (CGFloat(i) + 0.88) / CGFloat(n)
            let p = on(t0)
            let q = on(t1)
            let m = on((t0 + t1) / 2)
            shape(poly([p, q, (m.0, m.1 + k * 1.05)]), [0xF3AE9E, 0xF8D78F, 0xA9CDE3, 0xBFDDA9, 0xCDB9E2][i % 5], 0.8)
        }
        line((0...12).map { on(CGFloat($0) / 12) }, 1.1)
    }
    /// The same with small lamps.
    func bulbs(_ a: P, _ b: P, _ sag: CGFloat, _ k: CGFloat) {
        let n = max(3, Int(hypot(b.0 - a.0, b.1 - a.1) / (k * 1.5)))
        func on(_ t: CGFloat) -> P { (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t + sag * 4 * t * (1 - t)) }
        line((0...12).map { on(CGFloat($0) / 12) }, 1)
        for i in 0..<n {
            let p = on((CGFloat(i) + 0.5) / CGFloat(n))
            warm(p.0, p.1 + k * 0.3, k * 2.6, 0.62)
            shape(oval(p.0, p.1 + k * 0.32, k * 0.17, k * 0.23), hex([0xFFE9A0, 0xFFC3A0, 0xBDE7F2, 0xD6F0B0][i % 4]), 0.7)
            fill(box(p.0 - k * 0.08, p.1 - k * 0.04, k * 0.16, k * 0.16), 0x8A89A8)
        }
    }
    func confetti(_ r: CGRect, _ n: Int, _ k: CGFloat) {
        for _ in 0..<n {
            at(luck.roll(r.minX, r.maxX), luck.roll(r.minY, r.maxY), k, turn: luck.roll(0, 3)) {
                $0.fill(
                    $0.luck.roll() < 0.5 ? $0.box(-0.5, -0.25, 1, 0.5) : $0.oval(0, 0, 0.36),
                    $0.luck.pick([0xEE9B8C, 0xF6CF74, 0x8FBCDC, 0xA9CF92, 0xC0A8D6]))
            }
        }
    }
    func table(_ w: CGFloat = 0.62, _ v: UInt32 = 0xFFF9EE) {
        ground(w / 2, 0.024)
        for e in [CGFloat(-1), 1] { shape(box(e * (w / 2 - 0.05) - 0.014, -0.12, 0.028, 0.12), 0xC69468, 0.9) }
        let cloth = CGMutablePath()
        let n = 6
        cloth.move(to: CGPoint(x: -w / 2, y: -0.3))
        cloth.addLine(to: CGPoint(x: w / 2, y: -0.3))
        cloth.addLine(to: CGPoint(x: w / 2 + 0.02, y: -0.11))
        for k in 0..<n {
            let x0 = w / 2 + 0.02 - (w + 0.04) * CGFloat(k) / CGFloat(n)
            let x1 = w / 2 + 0.02 - (w + 0.04) * CGFloat(k + 1) / CGFloat(n)
            cloth.addQuadCurve(to: CGPoint(x: x1, y: -0.11), control: CGPoint(x: (x0 + x1) / 2, y: -0.075))
        }
        cloth.closeSubpath()
        shape(cloth, v)
        s.clip(cloth) {
            for i in 0..<Int(w / 0.08) + 1 {
                for j in 0..<3 {
                    fill(oval(-w / 2 + CGFloat(i) * 0.08 + (j % 2 == 0 ? 0.02 : 0.06), -0.25 + CGFloat(j) * 0.055, 0.011), 0xF9C6C9)
                }
            }
            shade(cloth, (0, 0), (w / 2, 0), 0.14)
            for k in 1..<n {
                let x = -w / 2 + w * CGFloat(k) / CGFloat(n)
                line([(x, -0.24), (x + 0.004, -0.1)], 0.5)
            }
        }
        shape(box(-w / 2 - 0.012, -0.312, w + 0.024, 0.024, 0.008), v)
    }
}
