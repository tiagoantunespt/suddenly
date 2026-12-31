import CoreGraphics
import Foundation

private func hex(_ v: UInt32, _ a: Double = 1) -> Ink { Ink(hex: v, alpha: a) }

/// The cat. One unit is half the width of its head; the middle of the head is at 0, 0.
struct Cat {
    enum Eyes { case bored, wide, narrow, soft }
    var eyes = Eyes.bored
    /// Where it looks: -1 left to 1 right.
    var look: CGFloat = 0
    var puffed = false
    var back = false
    var lit: Ink?
    /// Another face than its own, and a tilt of the head: for the moods it has in the troupe.
    var mask: ((Sketch) -> Void)?
    var turn: CGFloat = 0

    static let fur = hex(0xF7EFE0), patch = hex(0x454056), pink = hex(0xF08FA0), scarf = hex(0xE23B30)

    private var headPath: CGPath {
        var out: CGPath
        if puffed {
            var p: [Sketch.P] = []
            for i in 0..<44 {
                let a = CGFloat(i) / 44 * 2 * .pi
                let r: CGFloat = i % 2 == 0 ? 1.0 : 1.17
                p.append((cos(a) * r * 1.04, sin(a) * r * 0.84 + 0.02))
            }
            out = Sketch.poly(p)
        } else {
            out = Sketch.blob([
                (0, -0.78), (0.55, -0.68), (0.95, -0.22), (1.04, 0.2), (0.78, 0.62), (0, 0.8), (-0.78, 0.62), (-1.04, 0.2), (-0.95, -0.22),
                (-0.55, -0.68),
            ])
        }
        for s in [CGFloat(-1), 1] { out = out.union(ear(s)) }
        return out
    }
    private func ear(_ s: CGFloat, _ k: CGFloat = 1) -> CGPath {
        let tip: Sketch.P = puffed ? (1.22, -1.12) : (0.92, -1.32)
        let c = CGMutablePath()
        let base1: Sketch.P = (0.97, -0.1)
        let base2: Sketch.P = (0.18, -0.7)
        let mid: Sketch.P = ((base1.0 + base2.0 + tip.0) / 3, (base1.1 + base2.1 + tip.1) / 3)
        func q(_ p: Sketch.P) -> CGPoint { CGPoint(x: s * (mid.0 + (p.0 - mid.0) * k), y: mid.1 + (p.1 - mid.1) * k) }
        c.move(to: q(base1))
        c.addQuadCurve(to: q(tip), control: q((tip.0 + 0.16, (tip.1 + base1.1) / 2 - 0.1)))
        c.addQuadCurve(to: q(base2), control: q((0.52, -1.05)))
        c.closeSubpath()
        return c
    }

    func head(_ s: Sketch) {
        let all = headPath
        s.fill(all, Self.fur)
        s.clip(all) {
            // One dark ear, running down over the eye.
            s.fill(
                Sketch.blob([
                    (back ? 1.4 : -1.4, -1.6), (back ? 0.2 : -0.2, -1.2), (back ? 0.12 : -0.12, -0.5), (back ? 0.2 : -0.24, -0.02),
                    (back ? 0.6 : -0.62, 0.3), (back ? 1.3 : -1.3, 0.1),
                ]), Self.patch)
            if back { s.fill(Sketch.blob([(-1.3, -0.3), (-0.7, -0.35), (-0.4, 0.1), (-0.7, 0.6), (-1.3, 0.6)]), hex(0xD9CDBB)) }
            s.fade(all, hex(0x3A3560, 0), hex(0x3A3560, 0.34), (-0.1, 0.15), (0.55, 1.05))
            if let lit { s.fade(all, lit.with(alpha: 0.55), lit.with(alpha: 0), (1.0, -0.7), (0.15, -0.1)) }
        }
        if !back { for e in [CGFloat(-1), 1] { s.fill(ear(e, 0.52), Self.pink) } }
        s.line(all, 1.35)
        if !back { if let mask { mask(s) } else { face(s) } }
    }

    private func face(_ s: Sketch) {
        s.fill(Sketch.blob([(0, 0.12), (0.4, 0.26), (0.4, 0.56), (0, 0.66), (-0.4, 0.56), (-0.4, 0.26)]), hex(0xFFFFFF))
        for side in [CGFloat(-1), 1] {
            let wide = eyes == .wide
            let rx: CGFloat = wide ? 0.33 : 0.27
            let ry: CGFloat = wide ? 0.37 : 0.3
            let x = side * 0.42
            let y: CGFloat = wide ? -0.12 : -0.08
            let eye = Sketch.oval(x, y, rx, ry)
            s.fill(eye, wide ? hex(0xF4FBB0) : hex(0xC6E268))
            s.clip(eye) {
                let px = x + look * rx * 0.42
                switch eyes {
                case .wide: s.fill(Sketch.oval(px, y, 0.075), .black)
                case .soft: s.fill(Sketch.oval(px, y + 0.02, 0.17, 0.21), .black)
                default: s.fill(Sketch.oval(px, y + 0.08, 0.1, 0.2), .black)
                }
                if !wide { s.fill(Sketch.oval(px - 0.05, y - 0.02, 0.045), .white) }
                let lid = side < 0 ? Self.patch : Self.fur
                switch eyes {
                case .bored:
                    s.fill(Sketch.box(x - 0.5, y - 0.6, 1, 0.56), lid)
                    s.line(Sketch.curve([(x - 0.4, y - 0.04), (x + 0.4, y - 0.04)]), 1.5)
                case .narrow:
                    s.fill(
                        Sketch.poly([
                            (x - 0.5, y - 0.6), (x + 0.5, y - 0.6), (x + 0.5, y - 0.04 - side * 0.12), (x - 0.5, y - 0.04 + side * 0.12),
                        ]), lid)
                    s.line(Sketch.curve([(x - 0.4, y - 0.04 + side * 0.1), (x + 0.4, y - 0.04 - side * 0.1)]), 1.8)
                    s.fill(Sketch.box(x - 0.5, y + 0.17, 1, 0.3), lid)
                    s.line(Sketch.curve([(x - 0.4, y + 0.17), (x + 0.4, y + 0.17)]), 0.9)
                case .soft:
                    s.fill(Sketch.box(x - 0.5, y - 0.6, 1, 0.42), lid)
                    s.line(Sketch.curve([(x - 0.4, y - 0.14), (x, y - 0.2), (x + 0.4, y - 0.14)]), 1.2)
                case .wide: break
                }
            }
            s.line(eye, 1.05)
        }
        let nose = Sketch.blob([(-0.12, 0.2), (0, 0.17), (0.12, 0.2), (0.04, 0.31), (-0.04, 0.31)])
        s.shape(nose, Self.pink, 0.7)
        if eyes == .wide {
            s.shape(Sketch.oval(0, 0.49, 0.09, 0.12), hex(0x7A2030), 0.9)
        } else {
            s.brush([(0, 0.3), (0, 0.4)], 1)
            let droop: CGFloat = eyes == .soft ? -0.07 : 0.03
            for e in [CGFloat(-1), 1] { s.brush([(0, 0.4), (e * 0.12, 0.46), (e * 0.28, 0.42 + droop)], 1.1) }
        }
        for e in [CGFloat(-1), 1] {
            for k in 0..<3 {
                let y = 0.34 + CGFloat(k) * 0.1
                let lift: CGFloat = eyes == .wide ? -0.32 : 0.05
                s.brush(
                    [(e * 0.5, y), (e * 1.0, y + CGFloat(k - 1) * 0.07 + lift * 0.4), (e * 1.42, y + CGFloat(k - 1) * 0.17 + lift)], 0.75)
            }
        }
    }

    /// The whole cat, sitting. Its paws rest at about y = 2.95.
    func sitting(_ s: Sketch) {
        let tail = Sketch.tube([(0.7, 2.65), (1.5, 2.72), (2.0, 2.2), (1.75, 1.6)], 0.36)
        s.fill(tail, Self.fur)
        s.clip(tail) { s.fill(Sketch.oval(1.8, 1.55, 0.5, 0.45), Self.patch) }
        s.line(tail, 1.2)
        let body = Sketch.blob([
            (-0.45, 0.4), (-0.78, 1.2), (-1.02, 2.1), (-0.92, 2.78), (0, 2.92), (0.92, 2.78), (1.02, 2.1), (0.78, 1.2), (0.45, 0.4),
        ])
        s.fill(body, Self.fur)
        s.clip(body) {
            s.fill(
                back
                    ? Sketch.blob([(-0.2, 1.2), (0.7, 1.3), (0.8, 2.1), (0.1, 2.3), (-0.4, 1.8)])
                    : Sketch.blob([(0.45, 1.5), (1.2, 1.4), (1.2, 2.5), (0.6, 2.4)]), Self.patch)
            s.fade(body, hex(0x3A3560, 0), hex(0x3A3560, 0.38), (0, 1.5), (0.7, 3.0))
        }
        s.line(body, 1.35)
        if back {
            s.brush([(0, 1.5), (0.02, 2.2), (0, 2.8)], 0.9)
        } else {
            for e in [CGFloat(-1), 1] {
                s.shape(Sketch.blob([(e * 0.06, 2.75), (e * 0.32, 2.6), (e * 0.6, 2.76), (e * 0.55, 2.95), (e * 0.1, 2.95)]), Self.fur, 1)
            }
            s.brush([(0.0, 1.7), (0.02, 2.3), (0, 2.78)], 1)
            s.brush([(-0.62, 1.8), (-0.6, 2.2), (-0.5, 2.62)], 0.9)
            s.brush([(0.62, 1.8), (0.6, 2.2), (0.5, 2.62)], 0.9)
        }
        let knot = Sketch.poly(
            back ? [(-0.7, 0.72), (0, 0.98), (0.7, 0.72), (0.12, 1.5)] : [(-0.72, 0.74), (0, 0.95), (0.72, 0.74), (0.08, 1.55)])
        s.shape(knot, Self.scarf, 1.1)
        s.shape(Sketch.blob([(-0.78, 0.55), (0, 0.84), (0.78, 0.55), (0.76, 0.82), (0, 1.08), (-0.76, 0.82)]), Self.scarf, 1.1)
        if turn == 0 { head(s) } else { s.at(0, 0.7, turn: turn) { $0.at(0, -0.7) { head($0) } } }
    }
}

/// The new keeper. One unit is half the width of its head; the middle of the head is at 0, 0.
struct Robot {
    var look: CGFloat = 0
    var down: CGFloat = 0
    var sleepy = false
    var left: [Sketch.P] = [(-1.05, 1.5), (-1.62, 2.1), (-1.5, 2.95)]
    var right: [Sketch.P] = [(1.05, 1.5), (1.62, 2.1), (1.5, 2.95)]
    var book = false
    var back = false
    /// Other eyes and another mouth than its own, and a tilt of the head: for the moods it has in the troupe.
    var mask: ((Sketch) -> Void)?
    var turn: CGFloat = 0

    static let shell = hex(0x9ADBCB), shade = hex(0x57A79C), brass = hex(0xF0B23E), dark = hex(0x1C2748), cap = hex(0x2B3C82)

    func draw(_ s: Sketch) {
        for x in [CGFloat(-0.78), 0.28] {
            s.shape(Sketch.box(x, 3.1, 0.5, 0.8), Self.shade, 1.1)
            for k in 0..<3 { s.line(Sketch.curve([(x, 3.45 + CGFloat(k) * 0.15), (x + 0.5, 3.45 + CGFloat(k) * 0.15)]), 0.6) }
            s.shape(Sketch.box(x - 0.18, 3.82, 0.86, 0.36, 0.18), Self.dark, 1.1)
        }
        s.shape(Sketch.box(-0.32, 0.6, 0.64, 0.5), Self.dark, 1)
        let body = Sketch.blob([
            (-0.95, 1.0), (0, 0.9), (0.95, 1.0), (1.18, 1.6), (1.16, 2.7), (0.85, 3.3), (0, 3.4), (-0.85, 3.3), (-1.16, 2.7), (-1.18, 1.6),
        ])
        s.fill(body, Self.shell)
        s.clip(body) {
            s.fade(body, hex(0x205560, 0), hex(0x205560, 0.55), (0.1, 1.6), (1.25, 2.9))
            s.fill(Sketch.box(-1.5, 2.72, 3, 0.16), Self.brass)
            s.line(Sketch.box(-1.5, 2.72, 3, 0.16), 0.8)
        }
        s.line(body, 1.35)
        if back {
            s.shape(Sketch.box(-0.5, 1.35, 1, 1.05, 0.12), Self.shade, 0.9)
            for k in 0..<4 { s.line(Sketch.curve([(-0.32, 1.55 + CGFloat(k) * 0.2), (0.32, 1.55 + CGFloat(k) * 0.2)]), 0.9) }
        } else {
            s.shape(Sketch.oval(0.44, 1.7, 0.36), .white, 1)
            for k in 0..<7 {
                let a = CGFloat.pi * (0.8 + CGFloat(k) * 0.233)
                s.line(Sketch.curve([(0.44 + cos(a) * 0.29, 1.7 + sin(a) * 0.29), (0.44 + cos(a) * 0.23, 1.7 + sin(a) * 0.23)]), 0.6)
            }
            s.line(Sketch.curve([(0.44, 1.72), (0.6, 1.52)]), 1.2, hex(0xE23B30))
            for k in 0..<3 { s.shape(Sketch.oval(-0.42, 1.42 + CGFloat(k) * 0.42, 0.11), Self.brass, 0.8) }
        }
        for a in [left, right] { arm(s, a) }
        if book { manual(s) }
        if turn == 0 { head(s) } else { s.at(0, 0.7, turn: turn) { $0.at(0, -0.7) { head($0) } } }
    }

    func arm(_ s: Sketch, _ p: [Sketch.P]) {
        let t = Sketch.tube(p, 0.38)
        s.shape(t, Self.shade, 1.1)
        s.clip(t) {
            for k in 1..<9 {
                let r = CGFloat(k) * 0.24
                s.line(Sketch.oval(p[0].0, p[0].1, r), 0.55, .black.with(alpha: 0.75))
            }
        }
        s.shape(Sketch.oval(p[0].0, p[0].1, 0.27), Self.brass, 1)
        guard let h = p.last, !book else { return }
        hand(s, h)
    }
    func hand(_ s: Sketch, _ h: Sketch.P) {
        s.shape(Sketch.oval(h.0 + (h.0 < 0 ? 0.24 : -0.24), h.1 - 0.04, 0.13, 0.19), Self.shell, 0.9)
        s.shape(Sketch.oval(h.0, h.1, 0.29), Self.shell, 1.1)
    }

    private func manual(_ s: Sketch) {
        for e in [CGFloat(-1), 1] {
            s.shape(Sketch.poly([(0, 1.62), (e * 1.24, 1.38), (e * 1.24, 1.5), (0, 1.74)]), hex(0xFFF6DD), 0.8)
            let cover = Sketch.poly([(0, 1.7), (e * 1.32, 1.46), (e * 1.32, 2.86), (0, 3.1)])
            s.fill(cover, hex(0xD8432F))
            if e > 0 { s.fade(cover, hex(0x5A0F1C, 0), hex(0x5A0F1C, 0.45), (0.2, 2.0), (1.4, 3.0)) }
            s.line(cover, 1.3)
        }
        s.line(Sketch.curve([(0, 1.66), (0, 3.1)]), 1.4)
        s.c.saveGState()
        s.c.concatenate(CGAffineTransform(a: 1, b: -0.18, c: 0, d: 1, tx: 0.62, ty: 2.12))
        s.shape(Sketch.oval(0, 0, 0.4), hex(0xFFF0BE), 0.8)
        s.fill(Sketch.poly([(-0.14, 0.28), (-0.08, -0.08), (0.08, -0.08), (0.14, 0.28)]), .black)
        s.fill(Sketch.poly([(-0.12, -0.14), (0, -0.28), (0.12, -0.14)]), .black)
        for e in [CGFloat(-1), 1] { s.brush([(e * 0.13, -0.12), (e * 0.31, -0.17)], 1.6) }
        s.c.restoreGState()
        for e in [CGFloat(-1), 1] { hand(s, (e * 1.36, 2.55)) }
    }

    func head(_ s: Sketch) {
        for e in [CGFloat(-1), 1] { s.shape(Sketch.box(e * 1.08 - 0.15, -0.38, 0.3, 0.62, 0.14), Self.brass, 1) }
        let h = Sketch.blob([(-0.9, -0.75), (0, -0.88), (0.9, -0.75), (1.05, -0.1), (0.9, 0.62), (0, 0.76), (-0.9, 0.62), (-1.05, -0.1)])
        s.fill(h, Self.shell)
        s.fade(h, hex(0x205560, 0), hex(0x205560, 0.5), (0.1, 0), (0.95, 0.85))
        s.line(h, 1.35)
        if !back {
            s.shape(Sketch.box(-0.8, -0.44, 1.6, 0.74, 0.37), Self.dark, 1.1)
            if let mask {
                mask(s)
            } else {
                for e in [CGFloat(-1), 1] {
                    let x = e * 0.36 + look * 0.12
                    let y = -0.07 + down * 0.09
                    let eye = Sketch.oval(x, y, 0.23)
                    s.glow(x, y, 0.42, hex(0xFFDF5A, 0.7))
                    s.fill(eye, hex(0xFFE15A))
                    s.fill(Sketch.oval(x - 0.06, y - 0.07, 0.08), hex(0xFFFFFF))
                    if sleepy { s.clip(eye) { s.fill(Sketch.box(x - 0.3, y - 0.3, 0.6, 0.26), Self.dark) } }
                }
                for k in 0..<3 { s.shape(Sketch.box(-0.32, 0.4 + CGFloat(k) * 0.1, 0.64, 0.045, 0.02), Self.dark, 0.35) }
            }
        }
        let crown = Sketch.blob([
            (-0.92, -0.78), (-1.16, -1.22), (-0.66, -1.52), (0, -1.6), (0.66, -1.52), (1.16, -1.22), (0.92, -0.78), (0, -0.86),
        ])
        s.fill(crown, Self.cap)
        s.fade(crown, hex(0x0D1440, 0), hex(0x0D1440, 0.5), (0, -1.3), (1.1, -0.8))
        s.line(crown, 1.3)
        s.shape(Sketch.blob([(-0.94, -0.98), (0, -1.08), (0.94, -0.98), (0.93, -0.74), (0, -0.82), (-0.93, -0.74)]), Self.dark, 1)
        if back { return }
        s.shape(Sketch.oval(0, -1.2, 0.2), Self.brass, 1)
        s.shape(Sketch.blob([(-0.84, -0.78), (0, -0.86), (0.84, -0.78), (0.62, -0.56), (0, -0.5), (-0.62, -0.56)]), .black, 0.6)
    }
}

/// Everything around them.
enum Stage {
    static func sky(
        _ s: Sketch, _ w: CGFloat, _ h: CGFloat, horizon: CGFloat, top: Ink = hex(0x182256), low: Ink = hex(0x5A8FC4), stars: Int = 24,
        seed: UInt64 = 3
    ) {
        s.fade(Sketch.box(0, 0, w, h), top, low, (0, 0), (0, horizon))
        var d = Dice(seed)
        for _ in 0..<stars {
            let x = d.roll(0, w)
            let y = d.roll(0, horizon * 0.72)
            let r = d.roll(0.9, 1.9)
            let a: CGFloat = r * 2.6
            let b: CGFloat = r * 0.55
            let star: [Sketch.P] = [
                (x, y - a), (x + b, y - b), (x + a, y), (x + b, y + b), (x, y + a), (x - b, y + b), (x - a, y), (x - b, y - b),
            ]
            s.fill(Sketch.poly(star), hex(0xFFF9DF))
        }
    }
    static func moon(_ s: Sketch, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, full: Bool = false) {
        s.glow(x, y, r * 2.4, hex(0xFFF3C4, 0.35))
        let disc = Sketch.oval(x, y, r)
        let moon = full ? disc : disc.subtracting(Sketch.oval(x + r * 0.52, y - r * 0.2, r * 0.86))
        s.shape(moon, hex(0xFFF0B8), 1)
        if full {
            s.clip(disc) {
                for (a, b, q) in [(-0.4, -0.3, 0.2), (0.25, 0.3, 0.26), (0.4, -0.35, 0.13), (-0.25, 0.45, 0.12)]
                    as [(CGFloat, CGFloat, CGFloat)]
                { s.fill(Sketch.oval(x + a * r, y + b * r, q * r), hex(0xEBD48C)) }
            }
        }
    }
    static func cloud(_ s: Sketch, _ x: CGFloat, _ y: CGFloat, _ k: CGFloat, _ i: Ink) {
        s.at(x, y, k) { $0.fill(Sketch.blob([(-30, 0), (-18, -7), (-4, -11), (12, -7), (34, -1), (20, 3), (-14, 3)]), i) }
    }
    static func sea(
        _ s: Sketch, _ w: CGFloat, _ h: CGFloat, from y: CGFloat, near: Ink = hex(0x12264F), far: Ink = hex(0x2F5F9B), seed: UInt64 = 5
    ) {
        s.fade(Sketch.box(0, y, w, h - y), far, near, (0, y), (0, h))
        s.line(Sketch.curve([(0, y), (w, y)]), 0.9)
        var d = Dice(seed)
        var row = y + 6
        while row < h {
            let near = (row - y) / max(1, h - y)
            var x = d.roll(-20, 20)
            while x < w {
                let l: CGFloat = d.roll(10, 26) * (0.6 + near * 1.6)
                let lift: CGFloat = 1.4 + near * 2.4
                let wave: [Sketch.P] = [(x, row), (x + l * 0.3, row - lift), (x + l * 0.65, row + 0.6), (x + l, row - 1)]
                s.brush(wave, 0.6 + near * 0.8, d.roll() > 0.4 ? hex(0x9CC8EE) : hex(0x0B1738))
                let gap: CGFloat = d.roll(14, 52) * (0.7 + near)
                x += l + gap
            }
            row += 7 + near * 13
        }
    }
    /// A rock, cut into planes that catch the light on one side.
    static func rock(_ s: Sketch, top: [Sketch.P], bottom: CGFloat, light: Ink = hex(0x7C84B2), dark: Ink = hex(0x3B4270), seed: UInt64 = 6)
    {
        let all = Sketch.poly(top + [(top[top.count - 1].0, bottom), (top[0].0, bottom)])
        s.fill(all, light)
        s.clip(all) {
            var d = Dice(seed)
            var row = top
            var step = 0
            while (row.map(\.1).min() ?? bottom) < bottom {
                let drop = (bottom - (top.map(\.1).min() ?? 0)) * 0.42
                let next: [Sketch.P] = row.map { ($0.0 + d.roll(-9, 9), $0.1 + drop * d.roll(0.7, 1.25)) }
                for i in 0..<(row.count - 1) {
                    let face = Sketch.poly([row[i], row[i + 1], next[i + 1], next[i]])
                    let t = CGFloat(i) / CGFloat(max(1, row.count - 2))
                    s.fill(
                        face,
                        light.mixed(
                            with: dark, Double(min(1, max(0, t * 0.75 + (((i + step) % 2 == 0) ? 0.22 : -0.12) + CGFloat(step) * 0.12)))))
                    s.brush(
                        [
                            row[i + 1], ((row[i + 1].0 + next[i + 1].0) / 2 + d.roll(-3, 3), (row[i + 1].1 + next[i + 1].1) / 2),
                            next[i + 1],
                        ], 1)
                }
                row = next
                step += 1
            }
        }
        s.line(all, 1.3)
    }

    /// The tower. One unit is a tenth of its height; the foot is at 0, 0.
    static func lighthouse(_ s: Sketch, lit: Bool) {
        let tower = Sketch.poly([(-1.5, 0), (-0.95, -8), (0.95, -8), (1.5, 0)])
        s.fill(tower, lit ? hex(0xF4F1EA) : hex(0xC3CEE8))
        s.clip(tower) {
            for k in 0..<3 {
                let y = -7.1 + CGFloat(k) * 2.7
                s.shape(
                    Sketch.blob([(-2, y), (0, y + 0.22), (2, y), (2, y + 1.3), (0, y + 1.52), (-2, y + 1.3)]),
                    lit ? hex(0xE23B30) : hex(0xB23440), 0.8)
            }
            s.fade(tower, hex(0x20285C, 0), hex(0x20285C, 0.72), (-0.3, 0), (1.35, 0))
        }
        s.line(tower, 1.3)
        for (y, x) in [(-5.2, -0.15), (-2.4, 0.1)] as [(CGFloat, CGFloat)] {
            s.shape(Sketch.box(x - 0.2, y, 0.4, 0.75, 0.2), lit ? hex(0xFFE070) : hex(0x1C2748), 0.9)
        }
        s.shape(Sketch.box(-0.42, -1.15, 0.84, 1.15, 0.4), lit ? hex(0xFFE070) : hex(0x5B3440), 1)
        let glass = Sketch.box(-0.78, -9.9, 1.56, 1.6)
        s.fill(glass, lit ? hex(0xFFF7C8) : hex(0x38497E))
        if lit {
            s.fill(glass, hex(0xFFE24A))
            s.shape(Sketch.oval(0, -9.1, 0.44, 0.6), .white, 0.7)
        } else {
            s.brush([(-0.55, -8.7), (-0.35, -9.2), (-0.12, -9.7)], 1.2, hex(0x8CA6D8))
        }
        s.line(glass, 1.1)
        for x in [CGFloat(-0.26), 0.26] { s.line(Sketch.curve([(x, -9.9), (x, -8.3)]), 0.8) }
        s.shape(
            Sketch.blob([(-1.02, -9.85), (-0.72, -10.5), (0, -10.95), (0.72, -10.5), (1.02, -9.85), (0, -9.78)]),
            lit ? hex(0xE23B30) : hex(0x93303F), 1.2)
        s.shape(Sketch.oval(0, -11.1, 0.17), hex(0xF0B23E), 0.9)
        s.line(Sketch.curve([(0, -11.25), (0, -11.9)]), 0.9)
        s.shape(Sketch.box(-1.38, -8.35, 2.76, 0.36), lit ? hex(0xE8E4DA) : hex(0x8E9CC8), 1.1)
        for k in 0..<7 {
            let x = -1.3 + CGFloat(k) * 0.433
            s.line(Sketch.curve([(x, -8.35), (x, -9.02)]), 0.7)
        }
        s.line(Sketch.curve([(-1.34, -9.02), (1.34, -9.02)]), 1)
    }

    static func wall(_ s: Sketch, _ r: CGRect, brick: CGFloat = 26, light: Ink = hex(0x7A83AE), dark: Ink = hex(0x565E8C), seed: UInt64 = 9)
    {
        s.fill(CGPath(rect: r, transform: nil), hex(0x232849))
        s.clip(CGPath(rect: r, transform: nil)) {
            var d = Dice(seed)
            var y = r.minY
            var row = 0
            while y < r.maxY {
                let h = brick * 0.52
                var x = r.minX - (row % 2 == 0 ? 0 : brick * 0.5) - d.roll(0, 5)
                while x < r.maxX {
                    let w = brick * d.roll(0.8, 1.25)
                    s.shape(Sketch.box(x + 0.9, y + 0.9, w - 1.8, h - 1.8, 3), light.mixed(with: dark, Double(d.roll())), 0.6)
                    x += w
                }
                y += h
                row += 1
            }
        }
    }
    static func planks(_ s: Sketch, _ w: CGFloat, _ h: CGFloat, floor: CGFloat) {
        s.fade(Sketch.box(0, 0, w, h), hex(0xB5683A), hex(0x6E3722), (0, 0), (w, h))
        var d = Dice(21)
        var x: CGFloat = -6
        while x < w {
            s.line(Sketch.curve([(x, 0), (x, floor)]), 0.9)
            let top: CGFloat = d.roll(0, floor * 0.4)
            let end: CGFloat = d.roll(floor * 0.6, floor)
            let grain: [Sketch.P] = [(x + 6, top), (x + 8, floor * 0.5), (x + 6, end)]
            s.brush(grain, 0.6, hex(0x4C2214))
            x += d.roll(22, 30)
        }
        s.fade(Sketch.box(0, floor, w, h - floor), hex(0x4C2A22), hex(0x2C1820), (0, floor), (0, h))
        s.line(Sketch.curve([(0, floor), (w, floor)]), 1.2)
    }
    static func porthole(_ s: Sketch, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
        s.shape(Sketch.oval(x, y, r * 1.22), hex(0xF0B23E), 1.2)
        let glass = Sketch.oval(x, y, r)
        s.clip(glass) {
            s.at(x - r, y - r) { sky($0, r * 2, r * 2, horizon: r * 1.7, stars: 5, seed: 12) }
            moon(s, x + r * 0.2, y - r * 0.15, r * 0.32)
        }
        s.line(glass, 1.1)
        for k in 0..<8 {
            let a = CGFloat(k) * .pi / 4 + 0.2
            s.fill(Sketch.oval(x + cos(a) * r * 1.11, y + sin(a) * r * 1.11, r * 0.045), .black)
        }
    }
    static func lantern(_ s: Sketch, _ x: CGFloat, _ y: CGFloat, _ k: CGFloat) {
        s.glow(x, y, k * 5.5, hex(0xFFE27A, 0.75))
        s.line(Sketch.curve([(x, y - k * 9), (x, y - k * 1.9)]), 0.9)
        s.shape(Sketch.box(x - k, y - k * 1.1, k * 2, k * 2.2, k * 0.5), hex(0xFFF3B0), 1)
        s.fill(Sketch.blob([(x, y - k * 0.7), (x + k * 0.35, y + k * 0.2), (x, y + k * 0.7), (x - k * 0.35, y + k * 0.2)]), hex(0xFF9E2C))
        s.shape(
            Sketch.poly([(x - k * 1.1, y - k * 1.1), (x - k * 0.5, y - k * 1.9), (x + k * 0.5, y - k * 1.9), (x + k * 1.1, y - k * 1.1)]),
            hex(0x2B3C82), 1)
        s.shape(Sketch.box(x - k * 1.15, y + k * 1.0, k * 2.3, k * 0.45), hex(0x2B3C82), 1)
    }
    static func fish(_ s: Sketch, _ x: CGFloat, _ y: CGFloat, _ k: CGFloat, turn: CGFloat = 0, _ i: Ink = hex(0x9FD0E6)) {
        s.at(x, y, k, turn: turn) { s in
            s.shape(Sketch.poly([(-0.8, 0), (-1.5, -0.5), (-1.32, 0), (-1.5, 0.5)]), i, 0.9)
            s.shape(Sketch.blob([(-0.95, 0), (-0.2, -0.46), (0.65, -0.32), (1.0, 0.02), (0.6, 0.34), (-0.2, 0.42)]), i, 1)
            s.shape(Sketch.oval(0.6, -0.07, 0.1), .white, 0.6)
            s.brush([(0.3, -0.26), (0.2, 0), (0.3, 0.28)], 0.8)
        }
    }
}
