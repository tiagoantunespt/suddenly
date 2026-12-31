import CoreGraphics
import Foundation

/// A cover for each kind of story, drawn with the app's own two actors.
public enum Cover: String, CaseIterable, Sendable {
    case family, bedtime, lesson, birthday, pet, trip, hero, gag, idea

    /// `size` is anything from a small card to a tall poster. On a poster the top stays calm, for a title.
    public func picture(_ size: CGSize, scale: CGFloat = 3) -> CGImage {
        Sketch.picture(CGSize(width: max(8, size.width), height: max(8, size.height)), scale: scale) { draw($0, $1, $2) }
    }

    func draw(_ sheet: Sketch, _ w: CGFloat, _ h: CGFloat) {
        let tall = h > w * 1.05
        let q = tall ? min(w, h * 0.7) : min(h, w / 1.5)
        let a = CoverArt(
            s: Sketch(c: sheet.c, pen: sheet.pen * 0.95 * min(2, max(0.3, (q / 200).squareRoot()))), w: w, h: h, tall: tall, q: q)
        sheet.clip(Sketch.box(0, 0, w, h)) {
            switch self {
            case .family: a.family()
            case .bedtime: a.bedtime()
            case .lesson: a.lesson()
            case .birthday: a.birthday()
            case .pet: a.pet()
            case .trip: a.trip()
            case .hero: a.hero()
            case .gag: a.gag()
            case .idea: a.idea()
            }
        }
    }
}

private func hex(_ v: UInt32, _ a: Double = 1) -> Ink { Ink(hex: v, alpha: a) }

private struct CoverArt {
    typealias P = Sketch.P
    let s: Sketch, w: CGFloat, h: CGFloat, tall: Bool
    /// What the figures are measured in, whatever the shape.
    let q: CGFloat

    /// One number for a card, another for a poster.
    func n(_ card: CGFloat, _ poster: CGFloat) -> CGFloat { tall ? poster : card }
    /// What stands behind: finer lines, the colors as they are.
    func props(night: Bool = false, _ seed: UInt64 = 4) -> Props {
        Props(s: Sketch(c: s.c, pen: s.pen * 0.8), night: night, luck: Luck(seed))
    }
    /// A place on the picture, in parts of it, with a size in parts of `q`.
    func put(_ x: CGFloat, _ y: CGFloat, _ k: CGFloat, turn: CGFloat = 0, flip: Bool = false, _ body: (Sketch) -> Void) {
        s.at(w * x, h * y, q * k, turn: turn, flip: flip, body)
    }

    func rays(_ x: CGFloat, _ y: CGFloat, _ n: Int, _ i: Ink, from r: CGFloat = 0, turn: CGFloat = 0) {
        let far = w + h
        for k in 0..<n {
            let a = (CGFloat(k) + turn) / CGFloat(n) * 2 * .pi
            let d = .pi / CGFloat(n) * 0.5
            s.fill(
                Sketch.poly([
                    (x + cos(a) * r, y + sin(a) * r), (x + cos(a - d) * far, y + sin(a - d) * far),
                    (x + cos(a + d) * far, y + sin(a + d) * far),
                ]), i)
        }
    }
    /// Printed dots that grow from one place to another.
    func dots(_ i: Ink, _ from: P, _ to: P, _ most: CGFloat = 0.62, in p: CGPath? = nil) {
        props().dots(p ?? Sketch.box(0, 0, w, h), i, pitch: max(3, q * 0.034), from, to, most: most)
    }

    // MARK: The stories

    func family() {
        let p = props()
        let floor = h * n(0.88, 0.85)
        let all = Sketch.box(0, 0, w, h)
        s.fade(all, hex(0xFFCB4F), hex(0xFFB347), (0, 0), (0, floor))
        dots(hex(0xF7892B, 0.75), (w * 0.5, h * 0.45), (w, 0), 0.6)
        dots(hex(0xF7892B, 0.75), (w * 0.5, h * 0.45), (0, 0), 0.6)
        let x = w * 0.5
        let y = h * n(0.5, 0.56)
        let r = q * n(0.62, 0.47)
        s.fill(Sketch.oval(x, y, r), hex(0xFFF1BF))
        for (a, b, t) in tall
            ? [(0.12, 0.38, -0.05), (0.89, 0.4, 0.05)]
            : [(0.055, 0.2, -0.06), (0.51, 0.19, 0.03), (0.95, 0.16, 0.05)] as [(CGFloat, CGFloat, CGFloat)]
        { p.at(w * a, h * b, q * 0.95, turn: t) { $0.frame(0.15, 0.17, 0xB9713F) } }
        s.fill(Sketch.box(0, floor, w, h - floor), hex(0xD9824A))
        s.line(Sketch.curve([(0, floor), (w, floor)]), 0.8)
        p.at(w * 0.5, floor + q * 0.03, q * n(1.42, 1.06)) { $0.sofa(0x3FA9C9) }
        s.shape(Sketch.oval(w * 0.5, h * n(1.02, 0.945), w * 0.47, h * n(0.07, 0.05)), hex(0xE2553F), 0.8)
        put(n(0.25, 0.28), n(0.475, 0.5), n(0.172, 0.152)) {
            Robot(
                look: 0.5, down: 0.35, left: [(-1.05, 1.5), (-1.55, 2.1), (-1.3, 2.9)], right: [(1.05, 1.5), (1.75, 1.95), (2.15, 1.35)]
            ).draw($0)
        }
        put(n(0.745, 0.735), n(0.5, 0.61), n(0.17, 0.148)) { Cat(eyes: .soft, look: -0.6).sitting($0) }
        put(n(0.505, 0.51), n(0.725, 0.755), n(0.108, 0.096)) { Cat(eyes: .soft, look: 0).sitting($0) }
    }

    func bedtime() {
        let p = props(night: true, 7)
        let all = Sketch.box(0, 0, w, h)
        s.fade(all, hex(0x232A73), hex(0x4C58B4), (0, 0), (0, h))
        for (x, y, r) in [
            (0.08, 0.1, 1.1), (0.2, 0.2, 0.7), (0.34, 0.07, 0.9), (0.47, 0.17, 0.7), (0.9, 0.08, 0.8), (0.62, 0.06, 0.6), (0.06, 0.3, 0.6),
            (0.95, 0.22, 0.6),
        ] as [(CGFloat, CGFloat, CGFloat)] { p.star(w * x, h * y, q * 0.011 * r, hex(0x8E9BE8, 0.8)) }
        p.warm(w * n(0.45, 0.46), h * n(0.62, 0.62), q * n(1.05, 0.85))
        // The moon looks in.
        let wx = w * n(0.6, 0.72)
        let wy = h * n(0.3, 0.465)
        let ww = q * n(0.36, 0.38)
        let wh = q * n(0.27, 0.27)
        let pane = Sketch.box(wx - ww / 2, wy - wh, ww, wh, ww * 0.02)
        s.shape(Sketch.box(wx - ww / 2 - q * 0.02, wy - wh - q * 0.02, ww + q * 0.04, wh + q * 0.04, q * 0.015), hex(0x8C99E6), 0.9)
        s.fade(pane, hex(0x111748), hex(0x3E62B8), (0, wy - wh), (0, wy))
        s.clip(pane) {
            for (x, y) in [(-0.38, -0.78), (-0.24, -0.35), (0.4, -0.16), (-0.12, -0.7)] as [(CGFloat, CGFloat)] {
                p.star(wx + ww * x, wy + wh * y, q * 0.007)
            }
            Stage.moon(s, wx + ww * 0.24, wy - wh * 0.56, wh * 0.26)
        }
        s.line(pane, 0.8)
        s.line(Sketch.curve([(wx, wy - wh), (wx, wy)]), 2.4)
        s.line(Sketch.curve([(wx, wy - wh), (wx, wy)]), 1.2, hex(0x8C99E6))
        s.shape(Sketch.box(wx - ww / 2 - q * 0.05, wy + q * 0.012, ww + q * 0.1, q * 0.026, q * 0.008), hex(0x8C99E6), 0.9)
        // The bed from its foot, with somebody in it.
        let bx = w * n(0.71, 0.69)
        let by = h * n(0.61, 0.635)
        let k = q * n(0.152, 0.118)
        let bed = k * n(3.1, 3.0)
        s.shape(
            Sketch.blob([
                (bx - bed, h * 1.1), (bx - bed, by - k * 0.7), (bx - bed * 0.55, by - k * 1.5), (bx, by - k * 1.75),
                (bx + bed * 0.55, by - k * 1.5), (bx + bed, by - k * 0.7), (bx + bed, h * 1.1),
            ]), hex(0xC9814F))
        s.line(
            Sketch.curve([
                (bx - bed * 0.86, by + k), (bx - bed * 0.84, by - k * 0.5), (bx - bed * 0.45, by - k * 1.22), (bx, by - k * 1.42),
                (bx + bed * 0.45, by - k * 1.22), (bx + bed * 0.84, by - k * 0.5), (bx + bed * 0.86, by + k),
            ]), 0.8, hex(0x6B3524))
        let pillow = Sketch.blob([
            (bx - k * 2.1, by - k * 0.15), (bx - k * 1.75, by - k * 0.85), (bx, by - k * 0.98), (bx + k * 1.75, by - k * 0.85),
            (bx + k * 2.1, by - k * 0.15), (bx + k * 1.85, by + k * 0.85), (bx, by + k * 1.0), (bx - k * 1.85, by + k * 0.85),
        ])
        s.fill(pillow, hex(0xFFF3D6))
        s.fade(pillow, hex(0x5866C4, 0), hex(0x5866C4, 0.5), (bx, by), (bx + k * 2.2, by + k * 0.8))
        s.line(pillow)
        s.at(bx, by, k) { asleep($0) }
        let quilt = Sketch.blob([
            (bx - bed * 1.04, h * 1.15), (bx - bed * 1.02, by + k * 1.3), (bx - bed * 0.5, by + k * 0.95), (bx, by + k * 0.84),
            (bx + bed * 0.5, by + k * 0.95), (bx + bed * 1.02, by + k * 1.3), (bx + bed * 1.04, h * 1.15),
        ])
        s.fade(quilt, hex(0xE2503F), hex(0x8E2C5E), (bx - bed, by + k), (bx + bed * 0.9, h))
        s.clip(quilt) {
            for r in 0..<9 {
                for c in -4...4 {
                    p.star(
                        bx + (CGFloat(c) + (r % 2 == 0 ? 0 : 0.5)) * k * 0.95, by + k * (1.75 + CGFloat(r) * 0.62), k * 0.085, hex(0xFFD97A)
                    )
                }
            }
        }
        s.line(quilt, 1.1)
        let fold = Sketch.blob([
            (bx - bed * 1.02, by + k * 1.52), (bx - bed * 0.98, by + k * 1.08), (bx - bed * 0.5, by + k * 0.82), (bx, by + k * 0.72),
            (bx + bed * 0.5, by + k * 0.82), (bx + bed * 0.98, by + k * 1.08), (bx + bed * 1.02, by + k * 1.52),
            (bx + bed * 0.5, by + k * 1.3), (bx, by + k * 1.2), (bx - bed * 0.5, by + k * 1.3),
        ])
        s.fill(fold, hex(0xFFF3D6))
        s.fade(fold, hex(0x5866C4, 0), hex(0x5866C4, 0.4), (bx, by), (bx + bed, by + k))
        s.line(fold)
        for e in [CGFloat(-1), 1] {
            s.at(bx + e * k * 0.62, by + k * 0.95, k) {
                $0.shape(Sketch.blob([(-0.27, 0.05), (-0.2, -0.17), (0.2, -0.17), (0.27, 0.05), (0.15, 0.2), (-0.15, 0.2)]), Cat.fur, 1)
                for x in [CGFloat(-0.08), 0.08] { $0.line(Sketch.curve([(x, 0.02), (x, 0.17)]), 0.7) }
            }
        }
        put(n(0.225, 0.26), n(0.44, 0.52), n(0.17, 0.148)) {
            Robot(
                look: 0.45, down: 1, left: [(-1.05, 1.5), (-1.75, 2.0), (-1.36, 2.55)], right: [(1.05, 1.5), (1.75, 2.0), (1.36, 2.55)],
                book: true
            ).draw($0)
        }
        s.glow(w * n(0.235, 0.27), h * n(0.72, 0.72), q * 0.26, hex(0xFFE7A6, 0.38))
    }

    func lesson() {
        let p = props()
        let ledge = h * n(0.72, 0.655)
        let floor = h * n(0.93, 0.83)
        let all = Sketch.box(0, 0, w, h)
        s.fade(all, hex(0x2F8A6D), hex(0x256B5A), (0, 0), (0, ledge))
        for (x, y, l, t) in [(0.05, 0.16, 0.4, 0.06), (0.45, 0.09, 0.5, 0.05), (0.2, 0.4, 0.3, 0.05), (0.6, 0.62, 0.35, 0.05)]
            as [(CGFloat, CGFloat, CGFloat, CGFloat)]
        { s.brush([(w * x, h * y), (w * (x + l * 0.5), h * (y - 0.03)), (w * (x + l), h * y)], q * t / s.pen, hex(0xFFFFFF, 0.07)) }
        // How the planets go round, in chalk.
        let cx = w * n(0.61, 0.69)
        let cy = h * n(0.3, 0.42)
        let r = q * n(0.31, 0.25)
        s.at(cx, cy, 1, turn: -0.16) { t in
            for (a, b) in [(0.62, 0.28), (1, 0.5)] as [(CGFloat, CGFloat)] {
                t.line(Sketch.oval(0, 0, r * a, r * b), 0.9, hex(0xF2FBF4, 0.9))
            }
            t.line(Sketch.oval(0, 0, r * 0.19), 1.1, hex(0xFFE27A))
            t.fill(Sketch.oval(0, 0, r * 0.13), hex(0xFFE27A, 0.55))
            for k in 0..<10 {
                let a = CGFloat(k) * .pi / 5
                t.line(Sketch.curve([(cos(a) * r * 0.25, sin(a) * r * 0.25), (cos(a) * r * 0.34, sin(a) * r * 0.34)]), 1, hex(0xFFE27A))
            }
            for (a, x, y, m, i) in [(2.5, 0.62, 0.28, 0.075, 0x9FE3F2), (0.5, 1, 0.5, 0.11, 0xFFB7A3), (4.3, 1, 0.5, 0.085, 0xBFF0B4)]
                as [(CGFloat, CGFloat, CGFloat, CGFloat, UInt32)]
            {
                let o = Sketch.oval(cos(a) * r * x, sin(a) * r * y, r * m)
                t.fill(o, hex(0x2B7B63))
                t.fill(o, hex(i, 0.6))
                t.line(o, 1.1, hex(i))
            }
            t.line(Sketch.oval(cos(0.5) * r, sin(0.5) * r * 0.5, r * 0.2, r * 0.05), 0.9, hex(0xFFB7A3))
        }
        s.shape(Sketch.box(-4, ledge, w + 8, h * 0.022 + 2), hex(0xC9814F), 0.9)
        for (x, i) in [(0.46, 0xFFFFFF), (0.53, 0xFFB7A3)] as [(CGFloat, UInt32)] {
            s.shape(Sketch.box(w * x, ledge - q * 0.012, q * 0.045, q * 0.014, q * 0.005), hex(i), 0.6)
        }
        s.fade(Sketch.box(0, ledge + h * 0.022 + 2, w, h), hex(0xFFD97A), hex(0xF7B84E), (0, ledge), (0, floor))
        s.fill(Sketch.box(0, floor, w, h), hex(0xC27A45))
        s.line(Sketch.curve([(0, floor), (w, floor)]), 0.8)
        // The robot points, the cat has seen it.
        let rx = n(0.22, 0.25)
        let ry = n(0.49, 0.525)
        let k = n(0.166, 0.145)
        let hand: P = (w * rx + q * k * 2.05, h * ry + q * k * 0.15)
        let tip: P = (cx - r * n(1.0, 0.86), cy + r * n(0.42, 0.36))
        s.line(Sketch.curve([hand, tip]), 2.6)
        s.line(Sketch.curve([hand, tip]), 1.3, hex(0xFFE7B0))
        s.shape(Sketch.oval(tip.0, tip.1, q * 0.011), hex(0xE23B30), 0.7)
        put(rx, ry, k) {
            Robot(look: 0.8, left: [(-1.05, 1.5), (-1.62, 2.1), (-1.02, 2.75)], right: [(1.05, 1.5), (1.75, 1.1), (2.05, 0.15)]).draw($0)
        }
        let dx = w * n(0.765, 0.7)
        let dy = h * n(0.86, 0.79)
        let dw = q * n(0.36, 0.33)
        put(n(0.765, 0.7), n(0.63, 0.67), n(0.158, 0.132)) {
            if tall { Cat(eyes: .bored, look: 0.1).sitting($0) } else { behind($0, Cat(eyes: .bored, look: 0.1)) }
        }
        for e in [CGFloat(-1), 1] { s.shape(Sketch.box(dx + e * dw * 0.78 - q * 0.016, dy, q * 0.032, h), hex(0x6F86A8), 0.9) }
        s.shape(Sketch.box(dx - dw * 0.86, dy, dw * 1.72, q * 0.13), hex(0xC27A45))
        s.shape(
            Sketch.poly([
                (dx - dw * 0.86, dy - q * 0.055), (dx + dw * 0.86, dy - q * 0.055), (dx + dw, dy + q * 0.022), (dx - dw, dy + q * 0.022),
            ]), hex(0xF0B26B))
        for e in [CGFloat(-1), 1] {
            s.at(dx + e * q * 0.115, dy - q * 0.045, q * n(0.158, 0.132)) {
                $0.shape(Sketch.blob([(-0.3, 0.05), (-0.2, -0.16), (0.2, -0.16), (0.3, 0.05), (0, 0.13)]), Cat.fur, 1)
            }
        }
        p.at(dx - dw * 0.6, dy - q * 0.012, q * 1.05, turn: -0.03) {
            $0.shape(
                $0.poly([(-0.07, 0.02), (-0.055, -0.026), (0.005, -0.022), (0.065, -0.026), (0.078, 0.02), (0.004, 0.026)]), 0xFFFFFF, 0.9)
            $0.line([(0.005, -0.022), (0.004, 0.024)], 0.7)
        }
        s.line(Sketch.curve([(dx + dw * 0.5, dy + q * 0.004), (dx + dw * 0.72, dy - q * 0.03)]), 3.2)
        s.line(Sketch.curve([(dx + dw * 0.5, dy + q * 0.004), (dx + dw * 0.72, dy - q * 0.03)]), 1.8, hex(0xFFD62E))
    }

    func birthday() {
        let p = props(night: false, 5)
        let x = w * n(0.64, 0.64)
        let y = h * n(0.55, 0.56)
        let table = h * n(0.87, 0.8)
        s.fill(Sketch.box(0, 0, w, h), hex(0xF2609A))
        rays(x, y, 18, hex(0xF883B0), turn: 0.3)
        s.glow(x, y, q * 0.75, hex(0xFFE2EC, 0.75))
        let m = tall ? 1 : 2
        let d = w / CGFloat(m)
        for i in 0..<m {
            p.bunting(
                (CGFloat(i) * d - q * 0.02, h * n(0.02, -0.012)), (CGFloat(i + 1) * d + q * 0.02, h * n(0.02, -0.012)), q * n(0.06, 0.04),
                q * n(0.085, 0.062))
        }
        p.confetti(CGRect(x: 0, y: h * n(0.18, 0.16), width: w, height: h * 0.62), tall ? 46 : 30, q * 0.03)
        // The robot has the balloons.
        let rx = w * n(0.21, 0.215)
        let ry = h * n(0.6, 0.6)
        let k = q * n(0.135, 0.122)
        let hand: P = (rx - k * 1.75, ry + k * 0.55)
        for (a, b, i) in tall
            ? [(0.09, 0.385, 0x3DB5E8), (0.33, 0.375, 0xFFD62E), (0.205, 0.345, 0x6BC26B)]
            : [(0.07, 0.22, 0x3DB5E8), (0.33, 0.2, 0xFFD62E), (0.2, 0.13, 0x6BC26B)] as [(CGFloat, CGFloat, UInt32)]
        {
            let bx = w * a
            let by = h * b
            s.line(Sketch.curve([(bx, by + q * 0.12), ((bx + hand.0) / 2 + q * 0.01, (by + hand.1) / 2 + q * 0.03), hand]), 0.7)
            p.at(bx, by, q * n(1.02, 0.95), turn: (a - 0.2) * 1.2) { $0.balloon(i, 1, string: 0) }
        }
        s.at(rx, ry, k) {
            Robot(look: 0.8, left: [(-1.05, 1.5), (-1.7, 1.35), (-1.75, 0.55)], right: [(1.05, 1.5), (1.62, 2.1), (1.5, 2.95)]).draw($0)
            hat($0, 0.42, -1.5, 0.26, 0xFFD62E, 0xE23B30)
        }
        // The cat has the cake.
        s.at(x, h * n(0.405, 0.462), q * n(0.168, 0.152)) {
            behind($0, Cat(eyes: .soft))
            hat($0, 0, -0.62, 0, 0x3DB5E8, 0xFFD62E)
        }
        let cloth = CGMutablePath()
        cloth.move(to: CGPoint(x: -4, y: h + 4))
        cloth.addLine(to: CGPoint(x: -4, y: table))
        cloth.addLine(to: CGPoint(x: w + 4, y: table))
        cloth.addLine(to: CGPoint(x: w + 4, y: h + 4))
        cloth.closeSubpath()
        s.fill(cloth, hex(0xFFFDF4))
        s.clip(cloth) {
            for i in 0..<Int(w / (q * 0.09)) + 2 {
                for j in 0..<Int((h - table) / (q * 0.06)) + 2 {
                    s.fill(
                        Sketch.oval((CGFloat(i) + (j % 2 == 0 ? 0 : 0.5)) * q * 0.09, table + q * 0.05 + CGFloat(j) * q * 0.06, q * 0.012),
                        hex(0xFFB3CD))
                }
            }
        }
        s.line(Sketch.curve([(-4, table), (w + 4, table)]))
        p.at(x, table + q * 0.015, q * n(1.12, 1.16)) { $0.cake() }
        p.at(w * n(0.92, 0.905), table + q * 0.05, q) { $0.gift(n(0.19, 0.16), 0x3DB5E8, 0xFFD62E) }
    }

    func pet() {
        let table = h * n(0.8, 0.765)
        let bx = w * n(0.33, 0.34)
        let r = q * n(0.27, 0.215)
        let by = table - r * 0.92
        s.fade(Sketch.box(0, 0, w, h), hex(0x1FA9DE), hex(0x7AD3F0), (0, 0), (0, table))
        dots(hex(0x0F86C0, 0.6), (0, table * 0.75), (0, 0), 0.62)
        // Light from a window that isn't in the picture.
        s.c.saveGState()
        s.c.concatenate(CGAffineTransform(a: 1, b: 0, c: -0.32, d: 1, tx: w * n(0.2, 0.32), ty: 0))
        for (a, b) in [(0, 0), (1, 0), (0, 1), (1, 1)] as [(CGFloat, CGFloat)] {
            s.fill(Sketch.box(q * (n(0.2, 0.1) + a * 0.25), h * n(0.1, 0.33) + b * q * 0.235, q * 0.225, q * 0.21), hex(0xE3F8FF, 0.6))
        }
        s.c.restoreGState()
        s.at(w * n(0.72, 0.7), h * n(0.42, 0.515), q * n(0.2, 0.172)) { behind($0, Cat(eyes: .wide, look: -1)) }
        s.fade(Sketch.box(-4, table, w + 8, h), hex(0xE88A4A), hex(0xB95A33), (0, table), (0, h))
        s.line(Sketch.curve([(-4, table), (w + 4, table)]))
        for (y, a, b) in [(0.3, 0.05, 0.4), (0.55, 0.5, 0.95), (0.75, 0.15, 0.6)] as [(CGFloat, CGFloat, CGFloat)] {
            let yy = table + (h - table) * y
            s.brush([(w * a, yy), (w * (a + b) / 2, yy + 2), (w * b, yy)], 0.8, hex(0x8E3F22))
        }
        // Two paws at the edge of the table.
        for e in [CGFloat(-0.5), 0.35] {
            s.at(w * n(0.72, 0.7) + e * q * 0.2, table + q * 0.008, q * n(0.19, 0.165)) {
                $0.shape(Sketch.blob([(-0.3, 0.05), (-0.22, -0.2), (0.22, -0.2), (0.3, 0.05), (0.18, 0.2), (-0.18, 0.2)]), Cat.fur, 1)
                for x in [CGFloat(-0.09), 0.09] { $0.line(Sketch.curve([(x, 0.02), (x, 0.17)]), 0.7) }
            }
        }
        // The bowl, and who lives there.
        s.fill(Sketch.oval(bx + r * 0.12, table + r * 0.06, r * 0.95, r * 0.11), hex(0x5A1F14, 0.35))
        let bowl = Sketch.blob([
            (bx - r * 0.62, by - r * 0.8), (bx - r * 0.97, by - r * 0.25), (bx - r * 0.95, by + r * 0.4), (bx - r * 0.55, by + r * 0.92),
            (bx, by + r * 0.98), (bx + r * 0.55, by + r * 0.92), (bx + r * 0.95, by + r * 0.4), (bx + r * 0.97, by - r * 0.25),
            (bx + r * 0.62, by - r * 0.8), (bx, by - r * 0.84),
        ])
        s.fill(bowl, hex(0xDDF6FF, 0.92))
        s.clip(bowl) {
            let top = by - r * 0.42
            s.fade(Sketch.box(bx - r, top, r * 2, r * 2), hex(0x8FE0F2), hex(0x3FA9D8), (0, top), (0, by + r))
            s.shape(Sketch.oval(bx, top, r * 0.93, r * 0.11), hex(0xC3F1FA), 0.7)
            for (x, i) in [(-0.55, 0xF7892B), (-0.3, 0xFFD62E), (-0.05, 0xE5247F), (0.22, 0xFFD62E), (0.48, 0xF7892B)]
                as [(CGFloat, UInt32)]
            { s.shape(Sketch.oval(bx + r * x, by + r * 0.92, r * 0.17, r * 0.12), hex(i), 0.6) }
            for (x, t, b) in [(-0.62, 0.55, 0.1), (-0.5, 0.38, -0.08)] as [(CGFloat, CGFloat, CGFloat)] {
                s.brush(
                    [(bx + r * x, by + r * 0.9), (bx + r * (x + b), by + r * 0.55), (bx + r * (x - b * 0.6), by + r * (0.9 - t * 1.6))], 5,
                    hex(0x3DAF4A))
            }
            for (x, y, m) in [(0.42, -0.18, 0.05), (0.5, -0.3, 0.035)] as [(CGFloat, CGFloat, CGFloat)] {
                s.line(Sketch.oval(bx + r * x, by + r * y, r * m), 0.7, .white)
            }
        }
        s.at(bx + r * 0.02, by + r * 0.14, r * 0.44) { f in
            f.shape(Sketch.blob([(-0.7, 0), (-1.15, -0.55), (-1.3, -0.3), (-1.12, 0), (-1.3, 0.35), (-1.1, 0.55)]), hex(0xFFB03A), 0.9)
            f.shape(Sketch.blob([(-0.25, -0.42), (0, -0.78), (0.4, -0.62), (0.3, -0.38)]), hex(0xFFB03A), 0.9)
            let b = Sketch.blob([(-0.85, 0), (-0.3, -0.46), (0.4, -0.46), (0.9, -0.08), (0.72, 0.3), (0.1, 0.5), (-0.45, 0.36)])
            f.fill(b, hex(0xF7892B))
            f.fade(b, hex(0xC23A1E, 0), hex(0xC23A1E, 0.6), (0, 0), (0, 0.55))
            f.line(b, 1.1)
            f.shape(Sketch.oval(0.48, -0.12, 0.19), .white, 0.8)
            f.fill(Sketch.oval(0.54, -0.12, 0.09), .black)
            f.brush([(0.68, 0.16), (0.76, 0.12), (0.84, 0.15)], 1)
            f.brush([(-0.05, 0.02), (-0.2, 0.14), (-0.12, 0.28)], 1.2)
        }
        s.line(bowl, 1.15)
        s.shape(Sketch.oval(bx, by - r * 0.82, r * 0.64, r * 0.085), hex(0xEAFBFF, 0.9), 1)
        s.brush([(bx - r * 0.72, by + r * 0.25), (bx - r * 0.8, by - r * 0.1), (bx - r * 0.62, by - r * 0.52)], 2.6, .white)
    }

    func trip() {
        let p = props(night: false, 9)
        let sea = h * n(0.46, 0.5)
        let sand = h * n(0.68, 0.655)
        s.fade(Sketch.box(0, 0, w, h), hex(0x19B5D8), hex(0xC9F1EA), (0, 0), (0, sea))
        let sx = w * n(0.5, 0.15)
        let sy = h * n(0.3, 0.37)
        let r = q * n(0.2, 0.17)
        rays(sx, sy, 20, hex(0xFFFFFF, 0.14), from: r)
        s.fill(Sketch.oval(sx, sy, r), hex(0xFFD62E))
        s.line(Sketch.oval(sx, sy, r), 0.9)
        p.cloud(w * n(0.83, 0.86), h * n(0.13, 0.3), q * 0.2)
        s.fade(Sketch.box(0, sea, w, h), hex(0x1C86C9), hex(0x4FC4DE), (0, sea), (0, sand))
        s.line(Sketch.curve([(0, sea), (w, sea)]), 0.8)
        for k in 0..<5 {
            let y = sea + (sand - sea) * (0.14 + CGFloat(k) * 0.16)
            for (x, l) in [(0.06, 0.1), (0.3, 0.14), (0.53, 0.1), (0.8, 0.13)] as [(CGFloat, CGFloat)] {
                let xx = w * (x + CGFloat(k % 2) * 0.11)
                s.brush([(xx, y), (xx + w * l * 0.4, y - q * 0.008), (xx + w * l, y)], 0.8 + CGFloat(k) * 0.12, .white)
            }
        }
        let shore = Sketch.curve([
            (-6, sand + q * 0.02), (w * 0.25, sand - q * 0.012), (w * 0.55, sand + q * 0.02), (w * 0.8, sand - q * 0.01),
            (w + 6, sand + q * 0.015),
        ]).mutableCopy()!
        shore.addLine(to: CGPoint(x: w + 6, y: h + 6))
        shore.addLine(to: CGPoint(x: -6, y: h + 6))
        shore.closeSubpath()
        s.line(shore, 5, .white)
        s.fade(shore, hex(0xFFDD8A), hex(0xF9BE5C), (0, sand), (0, h))
        s.line(shore, 0.8)
        dots(hex(0xE79A3C, 0.6), (0, sand + (h - sand) * 0.35), (0, h * 1.05), 0.5, in: shore)
        p.at(w * n(0.8, 0.79), h * n(1.02, 0.875), q * n(1.42, 1.08)) { $0.umbrella(0xE23B30, 0xFFF6E3) }
        s.at(w * n(0.735, 0.72), h * n(0.645, 0.635), q * n(0.138, 0.12)) {
            Cat(eyes: .soft).sitting($0)
            shades($0)
        }
        // Packed for a month.
        s.at(w * n(0.49, 0.125), h * n(0.965, 0.9), q * n(0.19, 0.17)) { c in
            c.line(Sketch.curve([(-0.28, -1.0), (-0.25, -1.24), (0.25, -1.24), (0.28, -1.0)]), 3.6)
            c.line(Sketch.curve([(-0.28, -1.0), (-0.25, -1.24), (0.25, -1.24), (0.28, -1.0)]), 1.8, hex(0x8A4B2A))
            let b = Sketch.box(-0.8, -1.0, 1.6, 1.02, 0.12)
            c.fill(b, hex(0xC9703A))
            c.fade(b, hex(0x5A1F14, 0), hex(0x5A1F14, 0.45), (0, -0.4), (0.9, 0.2))
            c.line(b, 1.15)
            for x in [CGFloat(-0.5), 0.5] { c.shape(Sketch.box(x - 0.08, -1.0, 0.16, 1.02), hex(0x8A4B2A), 0.9) }
            c.at(-0.08, -0.62, 1, turn: -0.2) {
                $0.shape(Sketch.oval(0, 0, 0.22, 0.17), hex(0x3DB5E8), 0.8)
                $0.fill(Sketch.poly([(-0.02, -0.12), (-0.02, 0.04), (0.1, 0.04)]), .white)
                $0.brush([(-0.13, 0.07), (0, 0.1), (0.13, 0.07)], 1, .white)
            }
            c.at(0.14, -0.26, 1, turn: 0.15) { $0.shape(Props.heart(0, 0, 0.12), hex(0xFFD62E), 0.8) }
        }
        put(n(0.225, 0.4), n(0.45, 0.545), n(0.168, 0.14)) { r in
            Robot(look: 0.4, left: [(-1.05, 1.5), (-1.62, 1.95), (-0.95, 2.28)], right: [(1.05, 1.5), (1.62, 1.95), (0.95, 2.28)]).draw(r)
            for e in [CGFloat(-1), 1] { r.line(Sketch.curve([(e * 0.62, 0.98), (e * 0.5, 1.9)]), 1.6, hex(0x8A4B2A)) }
            r.shape(Sketch.box(-0.28, 1.72, 0.44, 0.24, 0.06), hex(0x3A3560), 1)
            let b = Sketch.box(-0.72, 1.88, 1.44, 0.86, 0.14)
            r.fill(b, hex(0x3A3560))
            r.fill(Sketch.box(-0.72, 1.88, 1.44, 0.22, 0.1), hex(0xC9CDE0))
            r.line(b, 1.15)
            r.shape(Sketch.oval(0, 2.36, 0.33), hex(0xC9CDE0), 1)
            r.shape(Sketch.oval(0, 2.36, 0.22), hex(0x1C2748), 0.9)
            r.fill(Sketch.oval(-0.08, 2.28, 0.07), hex(0x9FE3F2))
            r.shape(Sketch.oval(0.52, 2.0, 0.07), hex(0xE23B30), 0.7)
        }
        if tall {
            s.at(w * 0.93, h * 0.93, q * 0.9) { t in
                t.shape(
                    Sketch.blob(
                        (0..<10).map { k -> P in
                            let a = CGFloat(k) * .pi / 5 + 0.2
                            let r: CGFloat = k % 2 == 0 ? 0.07 : 0.032
                            return (cos(a) * r, sin(a) * r * 0.6)
                        }), hex(0xF2609A), 0.8)
            }
        }
    }

    func hero() {
        let p = props(night: true, 11)
        let ledge = h * n(0.86, 0.835)
        let mx = w * n(0.54, 0.52)
        let my = h * n(0.45, 0.535)
        let r = q * n(0.42, 0.37)
        s.fade(Sketch.box(0, 0, w, h), hex(0x141A54), hex(0x3F63B8), (0, 0), (0, h))
        for _ in 0..<(tall ? 46 : 20) { p.star(p.luck.roll(0, w), p.luck.roll(0, h * 0.7), q * p.luck.roll(0.004, 0.009)) }
        s.glow(mx, my, r * 1.9, hex(0xB7A4F2, 0.6))
        s.glow(mx, my, r * 1.35, hex(0xFFEFB8, 0.6))
        let disc = Sketch.oval(mx, my, r)
        s.fade(disc, hex(0xFFF6CC), hex(0xFFDF82), (mx, my - r), (mx, my + r))
        for (a, b, m) in [
            (-0.7, -0.12, 0.12), (0.7, 0.16, 0.13), (0.5, -0.6, 0.1), (-0.52, 0.52, 0.1), (-0.42, -0.72, 0.065), (0.8, -0.24, 0.05),
            (0.52, 0.62, 0.07),
        ] as [(CGFloat, CGFloat, CGFloat)] { s.fill(Sketch.oval(mx + a * r, my + b * r, m * r), hex(0xF3CB66, 0.75)) }
        s.line(disc, 1)
        Stage.cloud(s, w * n(0.12, 0.14), h * n(0.36, 0.42), q * n(0.0075, 0.006), hex(0x4E6FC0))
        Stage.cloud(s, w * n(0.93, 0.9), h * n(0.24, 0.62), q * n(0.007, 0.006), hex(0x4E6FC0))
        // The town below.
        for (x, a, t, k) in [
            (-0.02, 0.17, 0.3, 0), (0.13, 0.13, 0.2, 1), (0.25, 0.11, 0.12, 0), (0.66, 0.12, 0.13, 0), (0.77, 0.13, 0.24, 1),
            (0.89, 0.16, 0.33, 0),
        ] as [(CGFloat, CGFloat, CGFloat, Int)] {
            let l = w * x
            let b = w * a
            let y = ledge - q * t * n(1.25, 1.1)
            s.shape(
                k == 1 ? Sketch.poly([(l, h), (l, y), (l + b / 2, y - q * 0.06), (l + b, y), (l + b, h)]) : Sketch.box(l, y, b, h),
                hex(0x1D2360), 0.8)
            let c = max(2, Int(b / (q * 0.065)))
            let d = b / CGFloat(c)
            var yy = y + q * 0.035
            while yy < ledge {
                for i in 0..<c where p.luck.roll() < 0.5 {
                    s.fill(Sketch.box(l + (CGFloat(i) + 0.3) * d, yy, d * 0.42, q * 0.03), hex(0xFFD85A, p.luck.roll() < 0.75 ? 1 : 0.4))
                }
                yy += q * 0.06
            }
        }
        // Our wall, with one who watches over all of it.
        s.fade(Sketch.box(-4, ledge, w + 8, h), hex(0x9A74B8), hex(0x5E4488), (0, ledge), (0, h))
        let row = q * 0.058
        for r in 0..<Int((h - ledge) / row) + 1 {
            let y = ledge + CGFloat(r) * row
            s.line(Sketch.curve([(-4, y), (w + 4, y)]), 0.7)
            for k in 0...Int(w / (row * 2.1)) + 1 {
                let x = (CGFloat(k) + (r % 2 == 0 ? 0 : 0.5)) * row * 2.1
                s.line(Sketch.curve([(x, y), (x, y + row)]), 0.7)
            }
        }
        s.shape(Sketch.box(-6, ledge - q * 0.03, w + 12, q * 0.06, q * 0.01), hex(0xC3ABDA), 1)
        let k = q * n(0.148, 0.136)
        s.at(w * n(0.52, 0.5), ledge - q * 0.028 - k * 4.08, k) { caped($0) }
    }

    func gag() {
        s.fill(Sketch.box(0, 0, w, h), tall ? hex(0xFFF6DF) : .white)
        if tall { dots(hex(0xFFD62E, 0.9), (0, h * 0.34), (0, -h * 0.05), 0.7) }
        let m = q * n(0.05, 0.06)
        let top = tall ? h * 0.315 : m
        let gap = q * n(0.045, 0.035)
        let bw = tall ? w - m * 2 : (w - m * 2 - gap * 2) / 3
        let bh = tall ? (h * 0.955 - top - gap * 2) / 3 : h - m * 2
        for i in 0..<3 {
            let x = m + (tall ? 0 : CGFloat(i) * (bw + gap))
            let y = top + (tall ? CGFloat(i) * (bh + gap) : 0)
            let r = Sketch.box(x, y, bw, bh)
            let k = tall ? bh * 0.37 : min(bw * 0.4, bh * 0.24)
            let cx = x + bw * n(0.5, 0.33)
            let cy = y + bh * n(0.4, 0.545)
            let px = x + bw * (tall ? 0.78 : [0.72, 0.64, 0.72][i])
            let shelf = y + bh * n(0.86, 0.84)
            s.fill(r, [hex(0xFFD62E), hex(0x17A9E1), hex(0xEE3524)][i])
            s.clip(r) {
                if i == 1 { rays(cx, cy, 20, hex(0x7FDBF7), from: k * 1.2) }
                if i == 2 { dots(hex(0xA31430, 0.85), (0, y + bh * 0.3), (0, y + bh * 1.1), 0.72, in: r) }
                let big = i == 2 ? k * n(1.12, 1.06) : k
                s.at(cx, cy, big) { Cat(eyes: [.bored, .wide, .narrow][i], look: [0.9, 1, 0][i], puffed: i == 1).sitting($0) }
                // What happened to the cup.
                s.shape(Sketch.box(x - 4, shelf, bw + 8, bh), [hex(0xF7892B), hex(0x0E6FA8), hex(0x8E1B34)][i])
                if i == 0 { s.at(px, shelf, k) { cup($0) } }
                if i == 1 {
                    s.at(px + k * 0.1, shelf - k * n(1.0, 1.1), k, turn: 0.75) { cup($0) }
                    for (a, b) in [(-0.75, 0.1), (-0.62, 0.45), (-0.3, 0.72)] as [(CGFloat, CGFloat)] {
                        s.brush(
                            [
                                (px + a * k, shelf - k * (1.0 - b)), (px + (a - 0.12) * k, shelf - k * (0.8 - b)),
                                (px + (a - 0.1) * k, shelf - k * (0.55 - b)),
                            ], 1.2, .white)
                    }
                }
                if i == 2 {
                    for (a, b, t) in [(-0.35, 0.02, 0.3), (0.02, 0.05, -0.6), (0.36, 0.0, 1.2), (0.16, -0.12, 2.2)]
                        as [(CGFloat, CGFloat, CGFloat)]
                    {
                        s.at(px + a * k, shelf + b * k, k, turn: t) {
                            $0.shape(Sketch.poly([(-0.17, 0.08), (-0.05, -0.15), (0.17, -0.06), (0.1, 0.1)]), hex(0xFFF6E3), 0.9)
                        }
                    }
                    s.fill(Sketch.oval(px, shelf + k * 0.2, k * 0.6, k * 0.09), hex(0x5B2A1C, 0.7))
                }
            }
            s.line(r, 1.5)
        }
    }

    func idea() {
        let blue = hex(0x1A99DB)
        let cx = w * n(0.42, 0.47)
        let cy = h * n(0.375, 0.52)
        let k = q * n(0.168, 0.165)
        s.fill(Sketch.box(0, 0, w, h), hex(0xFFD62E))
        dots(hex(0xF7892B, 0.55), (w * 0.4, h * 0.4), (w, h), 0.6)
        // A sheet on the desk.
        let px = w * n(0.035, 0.045)
        let py = h * n(0.055, 0.03)
        let sheet = Sketch.box(px, py, w - px * 2, h - py * 2, q * 0.012)
        s.at(w * 0.5, h * 0.5, 1, turn: n(-0.012, -0.01)) { t in
            t.at(-w * 0.5, -h * 0.5) { t in
                t.fill(Sketch.box(px + q * 0.016, py + q * 0.022, w - px * 2, h - py * 2, q * 0.012), hex(0x7A3E10, 0.35))
                t.fill(sheet, .white)
                t.line(sheet, 0.9)
            }
        }
        // Left of the pencil a cat is planned, right of it there is one.
        let edge: [P] = [
            (cx + k * 0.5, cy - k * 2.4), (cx + k * 0.12, cy - k * 1.2), (cx + k * 0.2, cy), (cx - k * 0.12, cy + k * 1.2),
            (cx + k * 0.1, cy + k * 2.2), (cx - k * 0.2, cy + k * 3.4),
        ]
        let inked = Sketch.curve(edge).mutableCopy()!
        inked.addLine(to: CGPoint(x: cx + k * 4, y: cy + k * 3.4))
        inked.addLine(to: CGPoint(x: cx + k * 4, y: cy - k * 2.4))
        inked.closeSubpath()
        s.at(cx, cy, k) { penciled($0, blue) }
        s.clip(inked) { s.at(cx, cy, k) { Cat(eyes: .bored, look: 0.7).sitting($0) } }
        // The pencil, at work.
        let tip: P = (cx + k * 1.02, cy + k * 2.0)
        let long = q * n(0.92, 0.8)
        s.at(tip.0 + q * 0.018, tip.1 + q * 0.022, long, turn: n(-0.62, -0.72)) { pencil($0, shadow: true) }
        s.at(tip.0, tip.1, long, turn: n(-0.62, -0.72)) { pencil($0, shadow: false) }
    }

    // MARK: What the actors wear, hold and do here

    /// The cat behind a table or a desk, where its tail doesn't show: the cut follows its back.
    func behind(_ s: Sketch, _ cat: Cat) {
        s.clip(
            Sketch.poly([
                (-3, -3), (3, -3), (3, 1.2), (1.16, 1.2), (1.16, 2.2), (1.04, 2.4), (0.96, 2.78), (0.85, 2.87), (0.67, 2.91), (0.67, 3.2),
                (-3, 3.2),
            ])
        ) { cat.sitting(s) }
    }
    /// Its head, with the eyes shut.
    func asleep(_ s: Sketch) {
        Cat(eyes: .soft).head(s)
        for e in [CGFloat(-1), 1] {
            let x = e * 0.42
            s.fill(Sketch.oval(x, -0.08, 0.32, 0.35), e < 0 ? Cat.patch : Cat.fur)
            s.line(Sketch.curve([(x - 0.25, -0.02), (x - 0.12, 0.09), (x + 0.12, 0.09), (x + 0.25, -0.02)]), 1.7, e < 0 ? Cat.fur : .black)
        }
    }
    func shades(_ s: Sketch) {
        for e in [CGFloat(-1), 1] { s.line(Sketch.curve([(e * 0.74, -0.14), (e * 1.0, -0.2)]), 2) }
        s.line(Sketch.curve([(-0.2, -0.16), (0, -0.2), (0.2, -0.16)]), 2.2)
        for e in [CGFloat(-1), 1] {
            let g = Sketch.blob([
                (e * 0.08, -0.3), (e * 0.42, -0.36), (e * 0.8, -0.32), (e * 0.76, 0.08), (e * 0.45, 0.24), (e * 0.14, 0.08),
            ])
            s.shape(g, hex(0x1C2748), 1.2)
            s.clip(g) {
                s.fill(
                    Sketch.poly([(e * 0.42 - 0.2, -0.5), (e * 0.42 - 0.02, -0.5), (e * 0.42 - 0.2, 0.4), (e * 0.42 - 0.38, 0.4)]),
                    hex(0x6F86D8, 0.7))
            }
        }
    }
    /// A paper hat; its rim is at x, y.
    func hat(_ s: Sketch, _ x: CGFloat, _ y: CGFloat, _ turn: CGFloat, _ a: UInt32, _ b: UInt32) {
        s.at(x, y, 1, turn: turn) { s in
            let cone = Sketch.poly([(-0.42, 0), (0, -1.05), (0.42, 0), (0.2, 0.08), (-0.2, 0.08)])
            s.fill(cone, hex(a))
            s.clip(cone) {
                for k in 0..<4 {
                    let y = -0.98 + CGFloat(k) * 0.32
                    s.fill(Sketch.poly([(-0.6, y + 0.2), (0.6, y - 0.05), (0.6, y + 0.09), (-0.6, y + 0.34)]), hex(b))
                }
            }
            s.line(cone, 1.15)
            s.shape(
                Sketch.blob(
                    (0..<12).map { k -> P in
                        let a = CGFloat(k) * .pi / 6
                        let r: CGFloat = k % 2 == 0 ? 0.17 : 0.11
                        return (cos(a) * r, -1.05 + sin(a) * r)
                    }), hex(b), 0.9)
        }
    }
    /// The cat on its hind legs. Its feet are at about y = 4.1.
    func caped(_ s: Sketch) {
        let cape = Sketch.blob([
            (-0.55, 0.75), (-1.5, 1.15), (-2.7, 0.95), (-3.7, 1.45), (-3.35, 2.0), (-3.9, 2.75), (-2.8, 2.85), (-2.0, 3.35), (-0.9, 3.25),
            (0.3, 3.3), (0.9, 2.3), (0.6, 0.75),
        ])
        s.fill(cape, Cat.scarf)
        s.fade(cape, hex(0x6A0F2C, 0), hex(0x6A0F2C, 0.75), (-2.2, 1.0), (0.3, 3.2))
        s.line(cape, 1.35)
        for f in [
            [(-0.5, 0.95), (-1.6, 1.6), (-3.2, 1.95)], [(-0.45, 1.15), (-1.3, 2.1), (-2.7, 2.75)],
            [(-0.4, 1.4), (-0.9, 2.4), (-1.7, 3.15)],
        ] as [[P]] { s.brush(f, 1.4, hex(0x6A0F2C)) }
        let tail = Sketch.tube([(0.5, 2.7), (1.35, 3.05), (2.0, 2.6), (1.85, 1.9)], 0.34)
        s.fill(tail, Cat.fur)
        s.clip(tail) { s.fill(Sketch.oval(1.9, 1.85, 0.5, 0.42), Cat.patch) }
        s.line(tail, 1.2)
        for e in [CGFloat(-1), 1] {
            let leg = Sketch.blob([(e * 0.02, 2.5), (e * 0.78, 2.4), (e * 0.86, 3.2), (e * 0.86, 3.85), (e * 0.42, 3.9), (e * 0.3, 3.3)])
            s.shape(leg, e < 0 ? Cat.fur : Cat.patch, 1.2)
            s.shape(
                Sketch.blob([(e * 0.3, 3.82), (e * 0.6, 3.68), (e * 1.06, 3.8), (e * 1.12, 4.05), (e * 0.7, 4.12), (e * 0.3, 4.06)]),
                Cat.fur, 1.1)
        }
        let body = Sketch.blob([
            (-0.45, 0.4), (-0.9, 1.15), (-0.78, 1.95), (-0.84, 2.6), (0, 2.88), (0.84, 2.6), (0.78, 1.95), (0.9, 1.15), (0.45, 0.4),
        ])
        s.fill(body, Cat.fur)
        s.fade(body, hex(0x3A3560, 0), hex(0x3A3560, 0.4), (0, 1.4), (0.8, 2.9))
        s.line(body, 1.35)
        s.brush([(-0.22, 1.75), (0, 1.84), (0.22, 1.75)], 1)
        for e in [CGFloat(-1), 1] {
            let arm = Sketch.tube([(e * 0.74, 1.12), (e * 1.42, 1.68), (e * 0.86, 2.24)], 0.36)
            s.shape(arm, e < 0 ? Cat.fur : Cat.patch, 1.2)
            s.shape(Sketch.oval(e * 0.82, 2.26, 0.25, 0.22), Cat.fur, 1.1)
        }
        s.shape(Sketch.poly([(-0.72, 0.74), (0, 0.95), (0.72, 0.74), (0.08, 1.4)]), Cat.scarf, 1.1)
        s.shape(Sketch.blob([(-0.8, 0.55), (0, 0.84), (0.8, 0.55), (0.78, 0.84), (0, 1.1), (-0.78, 0.84)]), Cat.scarf, 1.1)
        Cat(eyes: .narrow, look: 0.6, lit: hex(0xFFF0B8)).head(s)
    }
    /// It stands on 0, 0.
    func cup(_ s: Sketch) {
        s.line(Sketch.oval(0.4, -0.36, 0.17, 0.19), 3.4)
        s.line(Sketch.oval(0.4, -0.36, 0.17, 0.19), 1.6, hex(0xFFF6E3))
        let c = Sketch.blob([(-0.36, -0.7), (0, -0.67), (0.36, -0.7), (0.34, -0.2), (0.24, 0), (0, 0.02), (-0.24, 0), (-0.34, -0.2)])
        s.fill(c, hex(0xFFF6E3))
        s.fade(c, hex(0x3A3560, 0), hex(0x3A3560, 0.35), (0, 0), (0.4, 0))
        s.line(c, 1.1)
        s.shape(Sketch.oval(0, -0.69, 0.36, 0.08), hex(0x6B3A24), 1)
        s.fill(Props.heart(-0.03, -0.36, 0.12), hex(0xEE3524))
    }
    /// The same cat as a first drawing: circles, a cross for the face, and lines gone over twice.
    func penciled(_ s: Sketch, _ i: Ink) {
        func rough(_ p: [P], _ t: CGFloat = 1) {
            s.line(Sketch.curve(p), t, i.with(alpha: 0.9))
            s.line(
                Sketch.curve(p.enumerated().map { ($1.0 + ($0 % 2 == 0 ? 0.035 : -0.03), $1.1 + ($0 % 3 == 0 ? -0.03 : 0.028)) }), t * 0.6,
                i.with(alpha: 0.55))
        }
        let thin = i.with(alpha: 0.42)
        s.line(Sketch.oval(0, 0, 1.02, 0.84), 0.6, thin)
        s.line(Sketch.oval(0, 1.95, 1.06, 1.05), 0.6, thin)
        s.line(Sketch.curve([(-1.45, -0.08), (0.4, -0.08)]), 0.6, thin)
        s.line(Sketch.curve([(0, -1.35), (0, 3.2)]), 0.6, thin)
        s.line(Sketch.curve([(-1.7, 2.95), (0.5, 2.95)]), 0.6, thin)
        rough([(0.1, -0.79), (-0.18, -0.77)])
        rough([(-0.18, -0.77), (-0.5, -1.06), (-0.92, -1.34)])
        rough([(-0.92, -1.34), (-1.1, -0.75), (-0.98, -0.14)])
        rough([(-0.4, -0.78), (-0.66, -0.95), (-0.82, -1.08), (-0.88, -0.72), (-0.86, -0.45)], 0.6)
        rough([(-0.98, -0.14), (-1.05, 0.2), (-0.78, 0.62), (0, 0.8), (0.3, 0.77)])
        rough([(-0.69, -0.06), (-0.55, -0.3), (-0.3, -0.3), (-0.15, -0.06), (-0.3, 0.18), (-0.55, 0.18), (-0.69, -0.06)], 0.9)
        rough([(-0.72, -0.12), (-0.12, -0.12)], 0.8)
        s.line(Sketch.oval(-0.36, 0.0, 0.09, 0.15), 0.8, i)
        rough([(-0.13, 0.2), (0, 0.17), (0.12, 0.2), (0, 0.32), (-0.13, 0.2)], 0.8)
        rough([(0, 0.32), (0, 0.42), (-0.14, 0.47), (-0.28, 0.44)], 0.8)
        for k in 0..<3 {
            let y = 0.34 + CGFloat(k) * 0.1
            rough([(-0.52, y), (-1.0, y + CGFloat(k - 1) * 0.07), (-1.42, y + CGFloat(k - 1) * 0.17)], 0.6)
        }
        rough([(-0.8, 0.58), (0, 0.86), (0.3, 0.8)], 0.9)
        rough([(-0.78, 0.82), (0, 1.08), (0.3, 1.02)], 0.9)
        rough([(-0.7, 0.84), (-0.3, 1.25), (0.08, 1.55)], 0.9)
        rough([(-0.62, 0.95), (-0.86, 1.45), (-1.02, 2.1), (-0.92, 2.78), (0, 2.94)])
        rough([(-0.62, 1.8), (-0.6, 2.2), (-0.5, 2.62)], 0.8)
        rough([(-0.6, 2.78), (-0.32, 2.6), (-0.06, 2.76), (-0.12, 2.95), (-0.55, 2.95), (-0.6, 2.78)], 0.9)
        rough([(0, 1.7), (0.02, 2.3), (0, 2.8)], 0.8)
        for k in 0..<5 {
            s.line(
                Sketch.curve([(-0.95 + CGFloat(k) * 0.1, -0.5 - CGFloat(k) * 0.1), (-0.7 + CGFloat(k) * 0.11, -0.72 - CGFloat(k) * 0.05)]),
                0.6, i.with(alpha: 0.6))
        }
    }
    /// Its point is at 0, 0 and it is one unit long.
    func pencil(_ s: Sketch, shadow: Bool) {
        let a: CGFloat = 0.052
        let all = Sketch.poly([(0, 0), (0.13, -a), (1, -a), (1, a), (0.13, a)])
        if shadow {
            s.fill(all, hex(0x3A2A5A, 0.28))
            return
        }
        s.fill(Sketch.poly([(0, 0), (0.13, -a), (0.13, a)]), hex(0xFFE3B8))
        s.fill(Sketch.poly([(0, 0), (0.045, -a * 0.35), (0.045, a * 0.35)]), hex(0x1A99DB))
        for (y, t, i) in [(-a, a * 0.62, 0x5FC3F0), (-a * 0.38, a * 0.86, 0x1A99DB), (a * 0.48, a * 0.52, 0x0F6FA8)]
            as [(CGFloat, CGFloat, UInt32)]
        { s.fill(Sketch.box(0.125, y, 0.72, t), hex(i)) }
        s.line(
            Sketch.curve([(0.13, -a), (0.108, -a * 0.68), (0.135, -a * 0.38), (0.108, 0), (0.135, a * 0.48), (0.108, a * 0.75), (0.13, a)]),
            0.7)
        s.shape(Sketch.box(0.84, -a, 0.075, a * 2), hex(0xF0B23E), 0.9)
        for x in [CGFloat(0.862), 0.89] { s.line(Sketch.curve([(x, -a), (x, a)]), 0.7) }
        s.shape(Sketch.box(0.915, -a, 0.085, a * 2, a * 0.5), hex(0xF08FA0), 0.9)
        s.line(all.subtracting(Sketch.box(0.9, -a * 2, 0.3, a * 4)), 1.1)
    }
}
