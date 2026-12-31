import CoreGraphics
import Foundation

/// Drawn places, for panels where the people are cut-outs.
///
/// People and balloons go in front, so the top is calm, the middle is plain and what there is to see stands at the sides.
public enum Place: String, CaseIterable, Codable, Sendable {
    case home, kitchen, bedroom, classroom, street, park, beach, rooftops, forest, space, party, road

    public var name: String {
        switch self {
        case .home: "Living room"
        case .kitchen: "Kitchen"
        case .bedroom: "Bedroom"
        case .classroom: "Classroom"
        case .street: "Street"
        case .park: "Park"
        case .beach: "Beach"
        case .rooftops: "Rooftops"
        case .forest: "Forest"
        case .space: "Space"
        case .party: "Party"
        case .road: "Road"
        }
    }

    /// `size` is the panel in points. The same seed draws the same picture; another one moves things about.
    public func picture(_ size: CGSize, night: Bool = false, seed: UInt64 = 1, scale: CGFloat = 3) -> CGImage {
        Sketch.picture(CGSize(width: max(8, size.width), height: max(8, size.height)), scale: scale) {
            draw($0, $1, $2, night: night, seed: seed)
        }
    }

    /// The two actors on nothing, standing the way people do in a panel. For checking that they stand out.
    package static func actors(_ size: CGSize) -> CGImage {
        Sketch.picture(size, scale: 3) { s, w, h in
            let k = min(h * 0.15, w * 0.17)
            s.at(w * 0.3, h * 0.5, k) { Robot(look: 0.5).draw($0) }
            s.at(w * 0.7, h - k * 2.8, k) { Cat(look: -0.6).sitting($0) }
        }
    }

    func draw(_ s: Sketch, _ w: CGFloat, _ h: CGFloat, night: Bool, seed: UInt64) {
        // Everything is measured in `u`, about the height of a room, and lines get finer in a small panel.
        let u = min(h * 0.74, w * 1.08)
        let fine = 0.74 * min(1.4, max(0.58, (u / 200).squareRoot()))
        let luck = Luck(seed &* 0x9E37 &+ UInt64(Self.allCases.firstIndex(of: self)!))
        let p = Props(s: Sketch(c: s.c, pen: s.pen * fine), night: night, luck: luck)
        s.clip(Sketch.box(0, 0, w, h)) {
            // Half of them are seen the other way round.
            if luck.roll() < 0.5 {
                s.c.translateBy(x: w, y: 0)
                s.c.scaleBy(x: -1, y: 1)
            }
            switch self {
            case .home: p.livingRoom(w, h, u)
            case .kitchen: p.kitchen(w, h, u)
            case .bedroom: p.bedroom(w, h, u)
            case .classroom: p.classroom(w, h, u)
            case .street: p.street(w, h, u)
            case .park: p.park(w, h, u)
            case .beach: p.beach(w, h, u)
            case .rooftops: p.rooftops(w, h, u)
            case .forest: p.forest(w, h, u)
            case .space: p.space(w, h, u)
            case .party: p.party(w, h, u)
            case .road: p.road(w, h, u)
            }
        }
    }
}

// MARK: - The rooms and the views

extension Props {
    typealias L = CGFloat

    func livingRoom(_ w: L, _ h: L, _ u: L) {
        let g = h * 0.76
        let deep = (h - g) / u
        wall(w, h, g, u, 0xFDEBCF, 0xFBE0C0)
        stripes(w, g, u, 0xF7D3AE, 0.5)
        skirting(w, g, u)
        boards(w, h, g, u, 0xEBC69D, 0xD9AC82)
        let high = luck.roll(-0.6, -0.56)
        let sill = luck.roll(-0.34, -0.3)
        let window = Thing(width: 0.62, hangs: true) { p in
            p.sunbeam(0, 0, deep, 1)
            p.at(0, sill) { $0.window(0.34, 0.35, curtains: 0xF3B09A) }
        }
        // At night the lamp stands by the sofa, and is on.
        along(
            w, g, u, out: (night ? 0.3 : 0.16, 0.08),
            [
                Thing(width: night ? 1.14 : 0.9) { p in
                    p.at(p.night ? -0.12 : 0, 0) { p in
                        if p.night { p.at(0.56, 0) { $0.lamp() } }
                        p.at(-0.17, high, turn: -0.02) { $0.frame(0.15, 0.18) }
                        p.at(0.12, high + 0.03) { $0.frame(0.24, 0.16, 0xE8B45E) }
                        p.sofa()
                    }
                },
                window,
            ] + (night ? [] : [Thing(width: 0.24) { $0.lamp() }]) + [
                Thing(width: 0.42) { $0.shelf() },
                Thing(width: 0.36) { $0.plant() },
                Thing(width: 0.6) { p in
                    p.at(0, -0.62) { $0.frame(0.26, 0.17) }
                    p.sideboard()
                },
                window,
                Thing(width: 0.56) { p in
                    p.at(0.02, high) { $0.frame(0.14, 0.18) }
                    p.sofa(0xF3B7A4, 0.5)
                },
                Thing(width: 0.36) { $0.plant(0.9, pot: 0x9FC4DC) },
            ])
        rug(w * 0.52, g + (h - g) * 0.66, min(w * 0.4, u * 0.62), (h - g) * 0.24, 0xF3B7A4, 0xFFF3DA)
    }

    func kitchen(_ w: L, _ h: L, _ u: L) {
        let g = h * 0.78
        let top = g - u * 0.36
        wall(w, h, g, u, 0xFFF5DD, 0xFDEBCB)
        // Tiles behind the worktop.
        let tiles = box(-2, top - u * 0.3, w + 4, u * 0.3)
        let step = u * 0.075
        shape(tiles, 0xE4F2EF, 0.8)
        s.clip(tiles) {
            for r in 0..<4 { line([(0, top - L(r) * step), (w, top - L(r) * step)], 0.5, ink.with(alpha: 0.45)) }
            for k in 0...Int(w / step) { line([(L(k) * step, top - u * 0.3), (L(k) * step, top)], 0.5, ink.with(alpha: 0.45)) }
            for _ in 0..<Int(w / u * 5) {
                fill(box(L(Int(luck.roll(0, w / step))) * step, top - L(1 + Int(luck.roll(0, 3.99))) * step, step, step), 0xF9D9C4, 0.8)
            }
        }
        squares(w, h, g, u, 0xFFF9EC, 0xC9E0DA)
        counter(w, g, u)
        along(
            w, g, u, out: (0.05, 0.08), gap: 0.04,
            [
                Thing(width: 0.4) { $0.fridge() },
                Thing(width: 0.52, hangs: true) { $0.sink() },
                Thing(width: 0.42) { $0.stove() },
                Thing(width: 0.42, hangs: true) { $0.jars() },
                Thing(width: 0.24) { $0.bowl() },
                Thing(width: 0.46, hangs: true) { $0.rail() },
                Thing(width: 0.5, hangs: true) { $0.sink(tap: false) },
                Thing(width: 0.42, hangs: true) { $0.jars() },
                Thing(width: 0.24) { p in p.at(0, -0.375, 0.7) { $0.plant(pot: 0xF6D083) } },
                Thing(width: 0.36) { $0.toaster() },
            ])
        if night { s.fade(box(0, 0, w, h), hex(0x10143F, 0), hex(0x10143F, 0.22), (0, h * 0.5), (0, h)) }
    }

    func bedroom(_ w: L, _ h: L, _ u: L) {
        let g = h * 0.76
        let deep = (h - g) / u
        let sill = luck.roll(-0.36, -0.32)
        wall(w, h, g, u, 0xE7DDF6, 0xDCD3F1)
        for r in 0..<Int(g / (u * 0.13)) + 1 {
            for k in 0..<Int(w / (u * 0.17)) + 2 {
                star((L(k) + (r % 2 == 0 ? 0 : 0.5)) * u * 0.17, L(r) * u * 0.13 + u * 0.05, u * 0.006, c(0xF8F2FF, night ? 0.35 : 0.9))
            }
        }
        skirting(w, g, u)
        boards(w, h, g, u, 0xEBCBA4, 0xDAB08A)
        let window = Thing(width: 0.6, hangs: true) { p in
            p.sunbeam(0, 0, deep, 1)
            p.at(0, sill) { $0.window(0.32, 0.34, curtains: 0xF7CE8A) }
        }
        along(
            w, g, u, out: (0.34, 0.06),
            [
                Thing(width: 1.26) { p in
                    p.at(-0.12, 0, flip: true) { $0.bed() }
                    p.at(0.53, 0) { $0.nightstand() }
                },
                window,
                Thing(width: 0.44, hangs: true) { $0.toys() },
                Thing(width: 0.46) { $0.wardrobe() },
                Thing(width: 0.42) { p in
                    p.at(0, -0.44) { $0.frame(0.18, 0.15) }
                    p.at(-0.06, 0) { $0.gift(0.16, 0xA9CDE3, 0xFFF3DA) }
                    p.at(0.11, -0.055) {
                        $0.shape($0.oval(0, 0, 0.055), 0xF0A08F)
                        $0.line([(-0.05, -0.01), (0, 0.015), (0.05, -0.01)], 1.4, $0.c(0xFFF3DA))
                    }
                },
                window,
                Thing(width: 0.42) { $0.shelf() },
                Thing(width: 0.36) { $0.plant() },
            ])
        rug(w * 0.56, g + (h - g) * 0.64, min(w * 0.36, u * 0.52), (h - g) * 0.22, 0xA9CDE3, 0xFFF9EE)
    }

    func classroom(_ w: L, _ h: L, _ u: L) {
        let g = h * 0.76
        let band = g - u * 0.3
        let wide = min(1.7, max(0.62, w / u * 0.52))
        let x = w * 0.5 + u * luck.roll(-0.05, 0.05)
        wall(w, h, g, u, 0xFFF6DE, 0xFCEFCF)
        fill(box(0, band, w, g - band), 0xCFE4D3)
        line([(0, band), (w, band)], 0.9)
        line([(0, band + u * 0.018), (w, band + u * 0.018)], 0.5)
        skirting(w, g, u, 0xEBC596)
        boards(w, h, g, u, 0xEBC99E, 0xDCB188)
        at(x, g - u * 0.33, u) { $0.blackboard(wide, 0.38) }
        // On both sides of the board, as far as the walls go.
        let side = (x / u) - wide / 2 - 0.04
        for e in [L(-1), 1] {
            at(x + e * (wide / 2 + 0.04) * u, g, u, flip: e < 0) { p in
                let room = e < 0 ? side : w / u - side - wide - 0.08
                let sill: L = -0.34
                let tall: L = 0.35
                if e < 0 {
                    p.at(0.2, 0, flip: true) { $0.at(0, sill) { $0.window(0.27, tall) } }
                    if room > 0.62 { p.at(0.6, -0.12, 1.15) { $0.papers() } }
                    if room > 1.1 { p.at(1.02, 0, flip: true) { $0.at(0, sill) { $0.window(0.27, tall) } } }
                } else {
                    p.at(0.18, 0) { $0.globe() }
                    p.at(0.18, -0.68) { $0.clock() }
                    if room > 0.66 { p.at(0.6, -0.12, 1.15) { $0.papers() } }
                    if room > 1.1 { p.at(1.04, 0) { $0.shelf(0.38, 0.52) } }
                }
            }
        }
        // Desks close to us, with the middle left free.
        let k = u * 1.12
        let y = h - u * 0.02
        var q = max(w * 0.5 - u * 0.62, u * 0.1)
        if w / u < 1.2 { q = u * 0.02 }
        while q > -u * 0.24 {
            at(q, y, k) { $0.desk() }
            at(w - q, y, k) { $0.desk() }
            q -= u * 0.62
        }
    }

    func street(_ w: L, _ h: L, _ u: L) {
        let g = h * 0.76
        let k = u * 0.92
        sky(w, h, horizon: g)
        light(w, h, u, x: 0.55, y: 0.15)
        // Houses behind the houses.
        var x = -u * luck.roll(0, 0.2)
        while x < w {
            let a = u * luck.roll(0.2, 0.36)
            let t = u * luck.roll(0.54, 0.7)
            s.fill(
                poly([(x, g), (x, g - t), (x + a / 2, g - t - u * 0.07), (x + a, g - t), (x + a, g)]), night ? hex(0x4A69B0) : hex(0xC9E4EC)
            )
            x += a + u * luck.roll(0, 0.05)
        }
        x = -k * luck.roll(0.05, 0.3)
        var kind = Int(luck.roll(0, 3))
        var tint = Int(luck.roll(0, 5))
        while x < w {
            let a = [0.5, 0.56, 0.46][kind % 3] + luck.roll(-0.02, 0.04)
            let t = [0.46, 0.6, 0.48][kind % 3] + luck.roll(-0.02, 0.05)
            let v = ([0xFBD9B4, 0xF9C9BB, 0xD6E6BE, 0xF8E3A4, 0xCFDDF0] as [UInt32])[tint % 5]
            let n = kind
            at(x, g, k) { $0.house(a, t, v, kind: n) }
            x += a * k
            kind += 1
            tint += 2
        }
        // Pavement, kerb and road.
        let kerb = g + (h - g) * 0.4
        fade(box(0, g, w, kerb - g), 0xF1E9E3, 0xE2D9DC, (0, g), (0, kerb))
        line([(0, g), (w, g)], 1)
        s.clip(box(0, g, w, kerb - g)) {
            for i in -8...8 {
                let a = w / 2 + (L(i) + 0.5) * u * 0.28
                line([(a, g), (a + (a - w / 2) * 0.3, kerb)], 0.55, ink.with(alpha: 0.6))
            }
        }
        fade(box(0, kerb, w, h - kerb), 0xC3BFD3, 0xAFABC4, (0, kerb), (0, h))
        shape(box(-3, kerb - u * 0.004, w + 6, u * 0.026), 0xFBF7F0, 0.8)
        let dash = kerb + (h - kerb) * 0.62
        x = -u * luck.roll(0, 0.3)
        while x < w {
            fill(poly([(x, dash), (x + u * 0.2, dash), (x + u * 0.21, dash + u * 0.022), (x - u * 0.01, dash + u * 0.022)]), 0xFFF6DE, 0.9)
            x += u * 0.36
        }
        let lamps = w / u > 2.3
        along(
            w, g + (kerb - g) * 0.62, u, out: (0.14, 0.02),
            [
                Thing(width: 0.6) { p in p.at(0, 0, 0.86) { $0.tree() } },
                Thing(width: 0.14) { $0.lamppost() },
                Thing(width: 0.62) { p in p.at(0, 0.075, 1.12) { $0.car([0xF2AC9A, 0x9CC6DE, 0xF6D083][Int($0.luck.roll(0, 2.99))]) } },
                Thing(width: 0.5) { p in
                    if lamps { p.at(-0.31, 0) { $0.lamppost() } }
                    p.bench()
                },
                Thing(width: 0.6) { p in p.at(0, 0, 0.8) { $0.tree(0xB9DB95) } },
            ])
    }

    /// The sun or the moon, and clouds that keep to the sides.
    func light(_ w: L, _ h: L, _ u: L, x: L = 0.79, y: L = 0.2, clouds: Bool = true) {
        let x = w * (x + luck.roll(-0.05, 0.05))
        let y = h * y
        let r = u * 0.075
        if night {
            Stage.moon(s, x, y, r * 1.15)
        } else if !clouds {
            s.glow(x, y, r * 4, hex(0xFFF6C8, 0.9))
            s.fill(oval(x, y, r), hex(0xFFF3B0))
            s.line(oval(x, y, r), 0.8, hex(0xF0B25A))
        }
        guard clouds else { return }
        cloud(w * luck.roll(0.08, 0.2), h * luck.roll(0.16, 0.24), u * 0.26)
        if w / u > 1.1 { cloud(w * luck.roll(0.88, 0.98), h * luck.roll(0.28, 0.34), u * 0.2) }
        if w / u > 2.2 {
            cloud(w * luck.roll(0.36, 0.44), h * luck.roll(0.1, 0.16), u * 0.17)
            cloud(w * luck.roll(0.6, 0.66), h * luck.roll(0.26, 0.3), u * 0.15)
        }
    }

    /// Hills across the whole width, highest at the sides.
    func hills(_ w: L, _ y: L, _ rise: L, _ bottom: L, _ v: UInt32, _ width: L = 0.9) {
        let n = 6
        let a = luck.roll(-0.5, 0.5)
        let top = (0...n).map { k -> P in
            let t = L(k) / L(n)
            let x = -w * 0.05 + w * 1.1 * t
            return (x, y - rise * (0.35 + 0.65 * abs(t - 0.5) * 2) * (0.72 + 0.28 * sin(L(k) * 2.4 + a * 6)))
        }
        let p = Sketch.curve(top).mutableCopy()!
        p.addLine(to: CGPoint(x: w * 1.05, y: bottom))
        p.addLine(to: CGPoint(x: -w * 0.05, y: bottom))
        p.closeSubpath()
        fill(p, v)
        if width > 0 { line(top, width) }
    }

    func park(_ w: L, _ h: L, _ u: L) {
        let g = h * 0.64
        let front = h * 0.8
        sky(w, h, horizon: g)
        light(w, h, u, x: 0.42, y: 0.16)
        hills(w, g + u * 0.02, u * 0.2, h, 0xCBE6BE, 0.6)
        // Trees a long way off.
        var x = -u * luck.roll(0, 0.1)
        while x < w {
            let k = u * luck.roll(0.15, 0.24)
            at(x, g + u * 0.035, k) { q in
                q.shape(q.box(-0.05, -0.3, 0.1, 0.32), 0xCDB193, 0.6)
                q.at(0, -0.62) {
                    let l = $0.lobes(7, 0.4, 0.42)
                    $0.shape(l, 0xB3D9A6, 0.7)
                }
            }
            x += k * luck.roll(0.75, 1.3)
        }
        hills(w, g + u * 0.07, u * 0.05, h, 0xB7DD9A, 0.9)
        fade(box(0, g + u * 0.11, w, h), 0xB7DD9A, 0x9BCB84, (0, g), (0, h))
        // The path comes toward us.
        let a = w * luck.roll(0.4, 0.6)
        let way = CGMutablePath()
        way.move(to: CGPoint(x: a, y: g + u * 0.06))
        way.addCurve(
            to: CGPoint(x: w * 0.2, y: h + 4), control1: CGPoint(x: a - u * 0.24, y: g + u * 0.14), control2: CGPoint(x: w * 0.46, y: front)
        )
        way.addLine(to: CGPoint(x: w * 0.82, y: h + 4))
        way.addCurve(
            to: CGPoint(x: a + u * 0.03, y: g + u * 0.06), control1: CGPoint(x: w * 0.68, y: front),
            control2: CGPoint(x: a - u * 0.08, y: g + u * 0.13))
        way.closeSubpath()
        shape(way, 0xF7E6C4, 0.8)
        for _ in 0..<Int(w / u * 9) {
            let y = luck.roll(g + u * 0.12, h)
            let x = luck.roll(0, w)
            if !way.contains(CGPoint(x: x, y: y)) { at(x, y, u * (0.5 + (y - g) / (h - g) * 0.8)) { $0.grass() } }
        }
        let on = stride(from: 0, through: w, by: 2).filter { way.contains(CGPoint(x: $0, y: front)) }
        along(
            w, front, u, out: (0.18, 0.1), clear: (on.first ?? w / 2)...(on.last ?? w / 2),
            [
                Thing(width: 0.66) { p in p.at(0, 0, 0.98) { $0.tree(trunk: 1.2) } },
                Thing(width: 0.48) { p in
                    p.at(w / u > 1.2 ? -0.27 : -0.08, -0.05) { $0.lamppost() }
                    p.at(0.03, 0) { $0.bench() }
                },
                Thing(width: 0.4) { $0.bush() },
                Thing(width: 0.56) { p in p.at(0, -0.03, 0.8) { $0.tree(0xBFDF9E) } },
                Thing(width: 0.4) { $0.bush(0xB3D98F) },
                Thing(width: 0.56) { p in p.at(0, -0.04, 0.84) { $0.pine() } },
                Thing(width: 0.6) { p in p.at(0, 0, 0.9) { $0.tree() } },
            ])
        // Flowers in the near corners.
        for e in [L(0), 1] {
            for k in 0..<4 {
                at(w * e + (e == 0 ? 1 : -1) * u * (0.05 + L(k) * 0.075), h - u * luck.roll(0.01, 0.07), u * 1.5) {
                    $0.flower([0xF6A79A, 0xFFF9EE, 0xF6D083, 0xCDB9E2][k])
                }
            }
        }
    }

    func beach(_ w: L, _ h: L, _ u: L) {
        let sea = h * 0.5
        let sand = h * 0.7
        let front = h * 0.84
        sky(w, h, horizon: sea, 0x9ADAF2, 0xEFF8F0)
        light(w, h, u, y: 0.22, clouds: false)
        cloud(w * luck.roll(0.1, 0.24), h * luck.roll(0.2, 0.28), u * 0.24)
        if w / u > 1.8 { cloud(w * luck.roll(0.46, 0.56), h * luck.roll(0.34, 0.38), u * 0.17) }
        fade(box(0, sea, w, h - sea), 0x8CCBE4, 0xB9E6E8, (0, sea), (0, sand))
        line([(0, sea), (w, sea)], 0.9)
        // An island and a sail on the line.
        let i = w * luck.roll(0.2, 0.36)
        shape(
            blob([
                (i - u * 0.2, sea), (i - u * 0.1, sea - u * 0.05), (i + u * 0.02, sea - u * 0.09), (i + u * 0.12, sea - u * 0.035),
                (i + u * 0.22, sea),
            ]), 0xB9DBB4, 0.7)
        fill(box(i - u * 0.3, sea + 0.6, u * 0.6, u * 0.03), 0x8CCBE4)
        at(w * luck.roll(0.56, 0.7), sea + u * 0.02, u) { $0.boat() }
        var y = sea + u * 0.045
        while y < sand - u * 0.03 {
            let near = (y - sea) / (sand - sea)
            var x = -u * luck.roll(0, 0.2)
            while x < w {
                let l = u * luck.roll(0.05, 0.12) * (0.7 + near)
                brush(
                    [(x, y), (x + l * 0.3, y - u * 0.008), (x + l * 0.7, y + u * 0.003), (x + l, y - u * 0.004)], 0.7 + near * 0.5,
                    luck.roll() < 0.6 ? c(0xFFFFFF, 0.95) : c(0x5FA6C8))
                x += l + u * luck.roll(0.08, 0.26)
            }
            y += u * (0.035 + near * 0.035)
        }
        if night {
            let m = w * 0.79
            for k in 0..<6 {
                let y = sea + u * (0.02 + L(k) * 0.035)
                s.brush([(m - u * luck.roll(0.04, 0.09), y), (m, y - 1), (m + u * luck.roll(0.04, 0.09), y)], 1.4, hex(0xFFF0B8, 0.9))
            }
        }
        // Foam, then sand.
        let edge = (0...8).map { k -> P in (w * L(k) / 8, sand + u * 0.028 * sin(L(k) * 1.9 + luck.roll(0, 0.7))) }
        func shore(_ d: L) -> CGPath {
            let p = Sketch.curve(edge.map { ($0.0, $0.1 + d) }).mutableCopy()!
            p.addLine(to: CGPoint(x: w + 4, y: h + 4))
            p.addLine(to: CGPoint(x: -4, y: h + 4))
            p.closeSubpath()
            return p
        }
        fill(shore(-u * 0.032), 0xFFFFFF)
        line(edge.map { ($0.0, $0.1 - u * 0.032) }, 0.7)
        s.fade(shore(0), c(0xE9CF9F), c(0xF9E3B6), (0, sand), (0, sand + u * 0.1))
        line(edge, 0.7)
        for _ in 0..<Int(w / u * 26) { fill(oval(luck.roll(0, w), luck.roll(sand + u * 0.05, h), u * 0.0035), 0xCFA56E, 0.8) }
        along(
            w, front, u, out: (0.16, 0.06),
            [
                Thing(width: 0.74) { p in
                    p.towel()
                    p.at(0.06, 0) { $0.umbrella() }
                },
                Thing(width: 0.46) { p in
                    p.at(-0.04, 0, 1.1) { $0.sandcastle() }
                    p.at(0.2, 0.03, 1.2) { $0.bucket() }
                },
                Thing(width: 0.6) { p in p.at(-0.12, -0.06, 1) { $0.palm() } },
                Thing(width: 0.5) { p in
                    p.at(0, 0.02, 0.8) { $0.star5(0xF6A79A) }
                    p.at(0.14, 0.05, 0.7) { $0.shell() }
                },
                Thing(width: 0.7) { p in p.at(0.06, 0) { $0.umbrella(0x9CC6DE) } },
            ])
        at(w * luck.roll(0.3, 0.42), h * luck.roll(0.27, 0.32), u) { $0.gull() }
        at(w * luck.roll(0.44, 0.52), h * luck.roll(0.34, 0.37), u * 0.7) { $0.gull() }
    }
    private func towel() {
        let t = poly([(-0.34, 0.055), (0.2, 0.03), (0.27, 0.105), (-0.33, 0.14)])
        shape(t, 0xA9CDE3)
        s.clip(t) {
            for k in 0..<5 {
                let x = -0.34 + L(k) * 0.13
                fill(poly([(x, 0), (x + 0.06, 0), (x + 0.075, 0.2), (x + 0.015, 0.2)]), 0xFFF9EE)
            }
        }
        s.line(t, 1, ink)
    }
    private func star5(_ v: UInt32) {
        let p = (0..<10).map { k -> P in
            let a = L(k) * .pi / 5 + 0.2
            let r: L = k % 2 == 0 ? 0.075 : 0.034
            return (cos(a) * r, sin(a) * r * 0.55)
        }
        shape(blob(p), v, 0.9)
        for k in 0..<5 {
            let a = L(k) * .pi * 2 / 5 + 0.2
            fill(oval(cos(a) * 0.03, sin(a) * 0.017, 0.005), 0xFFF3DA)
        }
    }
    private func shell() {
        shape(blob([(-0.045, 0), (-0.03, -0.04), (0, -0.052), (0.03, -0.04), (0.045, 0), (0, 0.012)]), 0xFBD9C6, 0.9)
        for x in [L(-0.024), 0, 0.024] { line([(0, 0.008), (x, -0.036)], 0.5) }
    }

    func rooftops(_ w: L, _ h: L, _ u: L) {
        let g = h * 0.78
        let far = h * 0.6
        sky(w, h, horizon: g, 0xF8CFA0, 0xFDEFD2)
        light(w, h, u, y: 0.24)
        // The town, in two rows.
        for (base, low, high, v, on) in [(far, 0.1, 0.34, 0xF0C9B8, 0.3), (g, 0.1, 0.3, 0xD9B7C2, 0.55)] as [(L, L, L, UInt32, L)] {
            var x = -u * luck.roll(0, 0.12)
            while x < w {
                let a = u * luck.roll(0.16, 0.3)
                let side = abs((x + a / 2) / w - 0.5) * 2
                let t = u * (luck.roll(low, high) + side * 0.14)
                let y = base - t
                shape(
                    luck.roll() < 0.35 ? poly([(x, h), (x, y), (x + a / 2, y - u * 0.07), (x + a, y), (x + a, h)]) : box(x, y, a, h - y), v,
                    0.7)
                let n = max(2, Int(a / (u * 0.07)))
                let d = a / L(n)
                var r = y + u * 0.035
                while r < g {
                    for k in 0..<n where luck.roll() < 0.8 {
                        let lit = night && luck.roll() < on
                        s.fill(box(x + (L(k) + 0.28) * d, r, d * 0.44, u * 0.036), lit ? Self.lit : c(v, shade: night ? -0.35 : -0.16))
                    }
                    r += u * 0.075
                }
                x += a + (luck.roll() < 0.3 ? u * 0.02 : 0)
            }
        }
        // Our own roof, with a low wall around it.
        fade(box(0, g, w, h - g), 0xD8D3E2, 0xBFB9D0, (0, g), (0, h))
        for k in 1..<4 {
            let y = g + (h - g) * L(k * k) / 11
            line([(0, y), (w, y)], 0.5, ink.with(alpha: 0.5))
        }
        let low = box(-2, g - u * 0.1, w + 4, u * 0.1)
        fill(low, 0xE6AE98)
        s.clip(low) {
            for r in 0..<3 {
                let y = g - u * 0.1 + L(r) * u * 0.034
                line([(0, y), (w, y)], 0.45)
                for k in 0...Int(w / (u * 0.07)) {
                    let x = (L(k) + (r % 2 == 0 ? 0 : 0.5)) * u * 0.07
                    line([(x, y), (x, y + u * 0.034)], 0.45)
                }
            }
        }
        shape(box(-3, g - u * 0.125, w + 6, u * 0.032, u * 0.004), 0xFBE9D6, 0.9)
        line([(0, g), (w, g)], 0.9)
        along(
            w, g + u * 0.035, u, out: (0.06, 0.04),
            [
                Thing(width: 0.36) { p in p.at(0, 0, 1.12) { $0.tank() } },
                Thing(width: 0.26) { p in p.at(0, 0, 1.1) { $0.chimney() } },
                Thing(width: 0.2) { $0.aerial() },
                Thing(width: 0.34) { p in
                    p.at(-0.08, 0.01, 1.2) { $0.vent() }
                    p.at(0.08, 0.02, 0.9) { $0.vent() }
                },
                Thing(width: 0.6) { $0.washing() },
                Thing(width: 0.26) { p in p.at(0, 0, 0.94) { $0.chimney(0xF1C3A8) } },
                Thing(width: 0.36) { $0.tank() },
            ])
    }
    /// A line of clothes between two poles.
    private func washing() {
        for e in [L(-1), 1] { line([(e * 0.27, 0), (e * 0.27, -0.42)], 2.2) }
        line([(-0.27, -0.4), (0, -0.37), (0.27, -0.4)], 0.9)
        shape(poly([(-0.21, -0.385), (-0.09, -0.375), (-0.095, -0.2), (-0.205, -0.21)]), 0xFFF9EE, 0.9)
        shape(
            poly([
                (-0.045, -0.372), (0.075, -0.374), (0.115, -0.32), (0.085, -0.3), (0.068, -0.315), (0.07, -0.21), (-0.04, -0.21),
                (-0.04, -0.315), (-0.06, -0.3), (-0.09, -0.32),
            ]), 0xF3B09A, 0.9)
        for x in [L(0.14), 0.18] {
            shape(
                blob([(x, -0.382), (x + 0.026, -0.385), (x + 0.028, -0.31), (x + 0.045, -0.285), (x + 0.02, -0.278), (x, -0.3)]), 0x9CC6DE,
                0.8)
        }
    }

    func forest(_ w: L, _ h: L, _ u: L) {
        let g = h * 0.72
        fade(box(0, 0, w, h), 0xD5ECC0, 0xF4F8DC, (0, 0), (0, g))
        let moon: P = (w * luck.roll(0.6, 0.72), h * 0.3)
        let wide = u * 0.095
        if night {
            s.glow(moon.0, moon.1, u * 0.7, hex(0xCFE0FF, 0.4))
            Stage.moon(s, moon.0, moon.1, wide, full: true)
        }
        // Trunks, paler the farther they are.
        for (n, a, foot, v) in [(9.0, 0.014, 0.62, 0xD5E3BE), (6.5, 0.024, 0.665, 0xC4D3A6)] as [(L, L, L, UInt32)] {
            let step = u / n
            var x = -step * luck.roll(0, 1)
            while x < w + step {
                let t = u * a * luck.roll(0.8, 1.4)
                let b = x + luck.roll(-0.3, 0.3) * step
                if !night || abs(b - moon.0) > wide + t {
                    fill(poly([(b - t, 0), (b + t, 0), (b + t * 1.3, h * foot), (b - t * 1.3, h * foot)]), v)
                }
                x += step
            }
        }
        if !night {
            for (x, a) in [(0.3, 0.09), (0.52, 0.14), (0.72, 0.07)] as [(L, L)] {
                s.fade(
                    poly([(w * x, 0), (w * x + u * a, 0), (w * x + u * (a * 1.5 - 0.3), h * 0.8), (w * x - u * 0.38, h * 0.8)]),
                    hex(0xFFFDE8, 0.6), hex(0xFFFDE8, 0), (0, 0), (0, h * 0.72))
            }
        }
        hills(w, h * 0.66, u * 0.06, h, 0xB9DA9C, 0.7)
        for x in stride(from: u * luck.roll(0, 0.1), to: w, by: u * 0.27) {
            at(x, h * 0.665, u * luck.roll(0.55, 0.8)) { $0.bush(0xB0D595) }
        }
        fade(box(0, g, w, h - g), 0xB3D592, 0x96C07C, (0, g), (0, h))
        hills(w, g + u * 0.015, u * 0.03, g + u * 0.04, 0xB3D592, 0.9)
        fill(box(0, g + u * 0.02, w, u * 0.03), 0xB3D592)
        // Leaves along the very top.
        var x = -u * 0.05
        while x < w + u * 0.1 {
            let side = min(1, abs(x / w - 0.5) * 2.2)
            let r = u * (0.09 + side * 0.07)
            at(x, -r * 0.15, r) {
                let l = $0.lobes(8, 1.15, 0.95)
                $0.shape(l, $0.luck.roll() < 0.5 ? 0xA5D08C : 0x98C783, 0.8)
            }
            x += r * 1.35
        }
        for _ in 0..<Int(w / u * 8) { at(luck.roll(0, w), luck.roll(g + u * 0.06, h), u * luck.roll(0.7, 1.2)) { $0.grass(0x6FA868) } }
        // Two big trees at the sides, and more behind when there is room.
        if w / u > 2 {
            for (q, k) in [(0.3, 0.05), (0.69, 0.045)] as [(L, L)] {
                at(w * (q + luck.roll(-0.03, 0.03)), g + u * 0.05, u) { $0.trunk(k, h / u, 0xCDB294) }
            }
        }
        let a = u * luck.roll(0.0, 0.05)
        let b = w - u * luck.roll(0.0, 0.04)
        let foot = g + (h - g) * 0.42
        at(a, foot, u) { p in
            p.trunk(0.105, h / u)
            p.at(0.19, 0.02, 0.9) { $0.fern() }
            p.at(0.33, 0.06, 1.1) { $0.mushroom() }
        }
        at(b, foot - u * 0.03, u) { p in
            p.trunk(0.085, h / u, 0xB99878)
            p.at(-0.2, 0.04) { $0.stone(1.1) }
            p.at(-0.13, 0.07, 1.3) { $0.mushroom(0.8, 0xF6D083) }
            p.at(-0.34, 0.05, 0.8) { $0.fern(0xA9D38D) }
        }
        if w / u > 1.7 {
            at(w * 0.4, g + u * 0.09, u * 0.7) { $0.fern(0xA9D38D) }
            at(w * 0.63, g + u * 0.1, u) { $0.mushroom(1.1) }
        }
    }

    func space(_ w: L, _ h: L, _ u: L) {
        let g = h * 0.74
        let all = box(0, 0, w, h)
        s.fade(all, night ? hex(0x1A1A52) : hex(0x5C55A8), night ? hex(0x4A4FA8) : hex(0xC79AD6), (0, 0), (0, g))
        // A band of far-off light.
        s.clip(all) {
            for k in 0..<5 { s.glow(w * (0.1 + L(k) * 0.22), h * (0.5 - L(k) * 0.07), u * 0.34, hex(0xFFC9E6, night ? 0.14 : 0.26)) }
        }
        for _ in 0..<Int(max(14, w * h / 1500)) {
            star(luck.roll(0, w), luck.roll(0, g), luck.roll(0.5, 1.5) * max(0.6, min(1.3, u / 220)), hex(0xFFF9DF, 0.95))
        }
        let day = Props(s: s, night: false, luck: luck)
        day.at(w * luck.roll(0.72, 0.8), h * luck.roll(0.3, 0.36), u) { $0.planet(0.125, 0xF6C08F, ring: 0xFBE6B6) }
        day.at(w * luck.roll(0.1, 0.18), h * luck.roll(0.2, 0.24), u) { $0.planet(0.055, 0x9FD0D8, ring: nil) }
        if w / u > 2 { day.at(w * 0.42, h * 0.17, u) { $0.planet(0.04, 0xF3A9A0, ring: nil) } }
        // Ground with craters, and hills behind it.
        hills(w, g, u * 0.16, h, 0xCBBBE0, 0.8)
        hills(w, g + u * 0.06, u * 0.05, h, 0xE3D8EE, 0.9)
        fade(box(0, g + u * 0.06, w, h), 0xE3D8EE, 0xC9BADD, (0, g), (0, h))
        for _ in 0..<Int(4 + w / u * 4) {
            let y = luck.roll(0.14, 0.95)
            let x = luck.roll(0, w)
            let r = u * (0.025 + y * 0.06) * luck.roll(0.7, 1.4)
            let cy = g + (h - g) * y
            shape(oval(x, cy, r, r * 0.34), 0xB7A6CF, 0.8)
            s.clip(oval(x, cy, r, r * 0.34)) { fill(oval(x, cy + r * 0.22, r, r * 0.34), 0xD6C9E6) }
            s.line(oval(x, cy, r, r * 0.34), 0.8, ink)
        }
        along(
            w, h * 0.84, u, out: (0.02, 0.05),
            [
                Thing(width: 0.5) { p in
                    p.ground(0.2, 0.03)
                    p.at(0, 0, 0.62) {
                        $0.rocket()
                        for e in [L(-1), 1] { $0.line([(e * 0.24, -0.06), (e * 0.34, 0.03)], 2.4) }
                    }
                },
                Thing(width: 0.46) { p in
                    p.at(0.06, 0, 1.7) { $0.stone(1, 0xCBBBE0) }
                    p.at(-0.14, 0) { $0.flag() }
                },
                Thing(width: 0.4) { p in p.at(0, 0, 1.4) { $0.stone(1, 0xD8CBE8) } },
                Thing(width: 0.6) { $0.dish() },
                Thing(width: 0.4) { p in p.at(0, 0, 1.9) { $0.stone(1, 0xCBBBE0) } },
            ])
    }
    private func flag() {
        line([(0.06, -0.08), (0.06, -0.52)], 2)
        shape(blob([(0.07, -0.51), (0.16, -0.53), (0.26, -0.5), (0.26, -0.37), (0.16, -0.4), (0.07, -0.375)]), 0xEE9B8C)
        star(0.165, -0.45, 0.018, c(0xFFF3C4))
    }
    private func dish() {
        ground(0.16)
        for x in [L(-0.1), 0, 0.1] { line([(x, 0), (0, -0.2)], 1.8) }
        at(0, -0.26, turn: -0.5) { p in
            p.shape(p.blob([(-0.16, -0.02), (0, 0.075), (0.16, -0.02)]), 0xF3EEF8)
            p.shape(p.oval(0, -0.02, 0.16, 0.035), 0xD6C9E6)
            p.line([(0, -0.02), (0, -0.13)], 1.4)
            p.shape(p.oval(0, -0.14, 0.018), 0xEE9B8C, 0.8)
        }
    }

    func party(_ w: L, _ h: L, _ u: L) {
        let g = h * 0.76
        wall(w, h, g, u, 0xD9F0EC, 0xCBE8E4)
        dots(box(0, 0, w, g), c(0xF3FBF8), pitch: u * 0.075, (0, -g), (0, g * 0.5), most: 0.3)
        skirting(w, g, u)
        boards(w, h, g, u, 0xF1CFA6, 0xE0B68E)
        let k = u * 0.075
        let n = max(1, Int((w / u / 1.1).rounded()))
        let d = w / L(n)
        for i in 0..<n where night { bulbs((L(i) * d, h * 0.045 + k * 0.9), (L(i + 1) * d, h * 0.045 + k * 0.9), u * 0.13, k) }
        for i in 0..<n { bunting((L(i) * d, h * 0.045), (L(i + 1) * d, h * 0.045), u * luck.roll(0.07, 0.1), k) }
        func bunch(_ p: Props, _ a: [UInt32], tall: L) {
            for (i, (x, y)) in ([(-0.1, -0.52), (0.09, -0.56), (0, -0.66)] as [(L, L)]).enumerated() {
                p.line([(x, y - tall + 0.12), (x * 0.4, -0.3), (0, -0.06)], 0.6)
                p.at(x, y - tall, 1.05, turn: x * 0.8) { $0.balloon(a[i], 1, string: 0) }
            }
        }
        along(
            w, g + (h - g) * 0.2, u, out: (0.12, 0.08),
            [
                Thing(width: 0.72) { p in
                    p.table(0.66)
                    p.at(-0.04, -0.33, 1.05) { $0.cake() }
                    for x in [L(0.2), 0.27] {
                        p.at(x, -0.31) {
                            $0.shape(
                                $0.poly([(-0.022, -0.065), (0.022, -0.065), (0.016, 0), (-0.016, 0)]), x < 0.25 ? 0xA9CDE3 : 0xF6D083, 0.8)
                            $0.line([(0.004, -0.06), (0.018, -0.1)], 1.2)
                        }
                    }
                },
                Thing(width: 0.4) { p in
                    bunch(p, [0xF3A69A, 0xF8D78F, 0xA9CDE3], tall: 0)
                    p.at(-0.06, 0.02) { $0.gift(0.17, 0xCDB9E2, 0xFFF3C4) }
                    p.at(0.12, 0.03) { $0.gift(0.12, 0xF8D78F, 0xEE9B8C) }
                },
                Thing(width: 0.4) { p in
                    bunch(p, [0xBFDDA9, 0xCDB9E2, 0xF3A69A], tall: 0.04)
                    p.at(0, 0.02) { $0.gift(0.15, 0xA9CDE3, 0xEE9B8C) }
                },
                Thing(width: 0.62, hangs: true) { p in p.at(0, -0.33) { $0.window(0.34, 0.35, curtains: 0xF8D78F) } },
                Thing(width: 0.9) { $0.sofa(0xF3B7A4) },
                Thing(width: 0.4) { p in
                    bunch(p, [0xA9CDE3, 0xF3A69A, 0xF8D78F], tall: 0.02)
                    p.at(0, 0.02) { $0.gift(0.17, 0xBFDDA9, 0xFFF9EE) }
                },
                Thing(width: 0.62, hangs: true) { p in p.at(0, -0.33) { $0.window(0.34, 0.35, curtains: 0xF8D78F) } },
            ])
        confetti(CGRect(x: 0, y: g + (h - g) * 0.3, width: w, height: (h - g) * 0.7), Int(w / u * 16), u * 0.022)
        confetti(CGRect(x: 0, y: h * 0.16, width: w, height: g - h * 0.2), Int(w / u * 9), u * 0.018)
    }

    func road(_ w: L, _ h: L, _ u: L) {
        let g = h * 0.56
        let vx = w * luck.roll(0.42, 0.58)
        sky(w, h, horizon: g)
        light(w, h, u)
        hills(w, g + u * 0.02, u * 0.3, h, 0xC7DDEA, 0.6)
        hills(w, g + u * 0.03, u * 0.17, h, 0xC6E3B9, 0.7)
        // Fields, one behind another.
        fade(box(0, g + u * 0.015, w, h), 0xC9E3A2, 0xA4CF86, (0, g), (0, h))
        line([(0, g + u * 0.015), (w, g + u * 0.015)], 0.7)
        for (a, b, v) in [(0.05, 0.11, 0xF6DF9C), (0.17, 0.26, 0xB9DA8E), (0.34, 0.5, 0xD6E49C)] as [(L, L, UInt32)] {
            fill(poly([(0, g + u * a), (w, g + u * (a - 0.02)), (w, g + u * b), (0, g + u * (b + 0.02))]), v, 0.85)
        }
        let spread = min(w * 0.42, u * 0.62)
        let y = g + u * 0.018
        let way = poly([(vx - u * 0.012, y), (vx + u * 0.012, y), (w * 0.5 + spread, h + 2), (w * 0.5 - spread, h + 2)])
        fill(
            poly([(vx - u * 0.018, y), (vx + u * 0.018, y), (w * 0.5 + spread * 1.14, h + 2), (w * 0.5 - spread * 1.14, h + 2)]), 0xF6E9CC)
        fade(way, 0xC9C5D8, 0xB1ADC6, (0, g), (0, h))
        line([(vx - u * 0.012, y), (w * 0.5 - spread, h + 2)], 0.9)
        line([(vx + u * 0.012, y), (w * 0.5 + spread, h + 2)], 0.9)
        var t: L = 0.1
        while t < 1 {
            let b = min(1, t * 1.32)
            let m = w * 0.5 - vx
            let x0 = vx + m * t
            let x1 = vx + m * b
            fill(
                poly([
                    (x0 - spread * t * 0.035, y + (h - y) * t), (x0 + spread * t * 0.035, y + (h - y) * t),
                    (x1 + spread * b * 0.035, y + (h - y) * b), (x1 - spread * b * 0.035, y + (h - y) * b),
                ]), 0xFFF9EE)
            t *= 1.75
        }
        // Poles with a wire, smaller and smaller.
        let side: L = -1
        let near = w * 0.5 - spread * 1.5
        var last: P?
        for k in 0..<5 {
            let z = pow(0.56, L(k))
            let x = vx + (near - vx) * z * 1.0 + side * u * 0.1 * z
            let foot = y + (h * 0.84 - y) * z
            let tall = u * 0.72 * z
            let head: P = (x, foot - tall)
            guard z > 0.08 else { break }
            line([(x, foot), head], 3 * z)
            line([(x - u * 0.07 * z, foot - tall * 0.93), (x + u * 0.07 * z, foot - tall * 0.93)], 2.2 * z)
            if let l = last {
                for e in [L(-1), 1] {
                    line(
                        [
                            (l.0 + e * u * 0.06 * z / 0.56, l.1 + tall * 0.07 / 0.56),
                            ((l.0 + head.0) / 2, (l.1 + head.1) / 2 + tall * 0.2), (head.0 + e * u * 0.06 * z, head.1 + tall * 0.07),
                        ], 0.5)
                }
            }
            last = head
        }
        for (q, k, f) in [(0.02, 0.3, 0.1), (0.16, 0.2, 0.05), (0.84, 0.22, 0.05), (0.97, 0.34, 0.11)] as [(L, L, L)] {
            at(w * (q + luck.roll(-0.02, 0.02)), g + u * f, u * k) { $0.tree(0xB3D98F) }
        }
        for _ in 0..<Int(w / u * 9) {
            let yy = luck.roll(g + u * 0.2, h)
            let x = luck.roll(0, w)
            if abs(x - w * 0.5) > spread * (yy - g) / (h - g) * 1.25 { at(x, yy, u * (0.4 + (yy - g) / (h - g))) { $0.grass() } }
        }
        // Beside the road, never on it.
        let foot = h * 0.86
        let room = (w * 0.5 - spread * 1.2 * (foot - y) / (h - y)) / u
        if room > 1.15 { at(u * (room - 0.78), foot - u * 0.1, u * 0.8) { $0.tree() } }
        if room > 1.25 {
            at(w - u * (room - 0.4), foot - u * 0.06, u) { p in
                p.at(0, 0, 1.2) { $0.stone() }
                p.at(0.2, 0.01) { $0.bush(0xB3D98F, 0.8) }
            }
            at(w - u * 0.62, foot - u * 0.12, u * 0.74) { $0.pine() }
        }
        at(w - u * min(0.16, max(0.02, room * 0.3)), foot, u * 1.12) { $0.signpost() }
        at(u * min(0.12, max(0, room * 0.3)), foot + u * 0.03, u * 1.05) { $0.bush() }
    }
}

// MARK: - Which place a description speaks of

extension Place {
    /// The place a panel's description speaks of, and whether it is night there. nil when it names none.
    ///
    /// Whole words only, whatever their case and accents. A name counts for more than a thing found there, and that for more
    /// than a house or a town; between equals the first one wins, since a description opens with where we are.
    public static func named(in text: String) -> (place: Place, night: Bool)? {
        let words = text.replacingOccurrences(of: "ß", with: "ss").folding(
            options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX")
        )
        .split { !$0.isLetter && !$0.isNumber }.map(String.init)
        var best: (place: Place, weight: Int)?
        var dark = false
        var asleep = false
        var moon = false
        var morning = false
        var i = 0
        while i < words.count {
            let here = Lexicon.terms[words[i], default: []].filter { t in
                t.words.count <= words.count - i && zip(t.words, words[i...]).allSatisfy { $0 == $1 }
            }
            if let trap = here.first(where: { $0.means == .nothing }) {
                i += trap.words.count
                continue
            }
            for t in here {
                switch t.means {
                case .place(let p, let weight): if weight > best?.weight ?? 0 { best = (p, weight) }
                case .night: dark = true
                case .moon: moon = true
                case .sleep: asleep = true
                case .morning: morning = true
                case .nothing: break
                }
            }
            i += 1
        }
        guard let place = best?.place else { return nil }
        return (place, dark || (moon && place != .space) || (asleep && place == .bedroom && !morning))
    }
}

/// The words for places and for the night in English, Portuguese, Spanish, French and German, without accents.
private enum Lexicon {
    enum Meaning: Equatable {
        case place(Place, Int)
        case night, moon, sleep, morning, nothing
    }
    struct Term {
        let words: [String]
        let means: Meaning
    }

    /// By their first word.
    static let terms: [String: [Term]] = {
        var out: [String: [Term]] = [:]
        func add(_ list: String, _ m: Meaning) {
            for t in list.split(separator: ",") {
                let w = t.split { $0.isWhitespace }.map(String.init)
                if let first = w.first { out[first, default: []].append(Term(words: w, means: m)) }
            }
        }
        for (p, name, thing, loose) in places {
            add(name, .place(p, 3))
            add(thing, .place(p, 2))
            add(loose, .place(p, 1))
        }
        add(traps, .nothing)
        add(night, .night)
        add("moon, moonlight, moonlit, lua, luar, luna, lune, mond, mondlicht, mondschein", .moon)
        add(
            "asleep, sleep, sleeps, sleeping, sleepy, dream, dreams, dreaming, nightmare, nightlight, pyjamas, pajamas, tucked in, tucked up, tucks, dormir, dorme, dormindo, sonha, sonho, pesadelo, duerme, durmiendo, dormido, dormida, suena con, pesadilla, dort, dorment, endormi, endormie, reve, cauchemar, schlaft, schlafen, schlafend, eingeschlafen, traum, traumt, albtraum",
            .sleep)
        add(
            "morning, sunrise, dawn, wakes, wakes up, woke, noon, midday, afternoon, daylight, sunny, manha, acorda, por la manana, de la manana, despierta, amanece, matin, reveille, am morgen, morgens, wacht auf",
            .morning)
        return out
    }()

    /// What names the place, what is found there, and what only hints at it.
    static let places: [(Place, String, String, String)] = [
        (
            .home, "living room, livingroom, sitting room, lounge, sala de estar, salon, wohnzimmer",
            "sofa, couch, armchair, fireplace, hallway, sala, lareira, poltrona, sillon, chimenea, canape, fauteuil, cheminee, sessel, kamin, christmas tree, arvore de natal, arbol de navidad, sapin de noel, weihnachtsbaum",
            "home, house, apartment, indoors, casa, apartamento, hogar, maison, appartement, haus, zuhause, hause, wohnung"
        ),
        (
            .kitchen, "kitchen, cozinha, cocina, cuisine, kuche, kueche",
            "stove, oven, fridge, refrigerator, kitchen table, worktop, cooking, cooks, bakes, baking, fogao, forno, frigorifico, geladeira, nevera, horno, frigo, refrigerateur, cuisiniere, kuhlschrank, backofen, kocht",
            "breakfast, dinner table, pequeno almoco, desayuno, petit dejeuner, fruhstuck"
        ),
        (
            .bedroom, "bedroom, bed room, nursery, quarto, dormitorio, habitacion, recamara, alcoba, chambre, schlafzimmer, kinderzimmer",
            "bed, beds, bunk, pillow, bedside, bedtime, duvet, cama, camas, almohada, travesseiro, hora de dormir, hora de deitar, au lit, dans le lit, dans son lit, sur le lit, son lit, oreiller, bett, bettchen, kissen, schlafenszeit, her room, his room, my room, their room, your room, su cuarto, mi cuarto",
            "blanket, asleep, tucked in, tucked up"
        ),
        (
            .classroom, "classroom, class room, schoolroom, sala de aula, aula, salle de classe, klassenzimmer, klassenraum",
            "school, blackboard, chalkboard, whiteboard, kindergarten, lesson, escola, quadro negro, escuela, colegio, pizarra, en clase, la clase, ecole, tableau noir, schule, tafel, unterricht",
            "in class, homework"
        ),
        (
            .street,
            "street, streets, sidewalk, pavement, crosswalk, alley, bus stop, rua, ruas, calle, calles, acera, rue, rues, trottoir, strasse, strassen, gehweg, burgersteig",
            "city, town, downtown, village, shop, shops, market, supermarket, front door, doorstep, in front of the house, outside the house, traffic, cidade, vila, loja, mercado, ciudad, pueblo, tienda, ville, village, magasin, marche, stadt, dorf, geschaft",
            "cafe, bakery, padaria, panaderia, boulangerie, backerei"
        ),
        (
            .park,
            "park, playground, garden, backyard, back yard, front yard, lawn, meadow, zoo, parque, jardim, quintal, jardin, parc, pelouse, garten, spielplatz, wiese",
            "yard, picnic, bench, flower bed, swing set, on the swing, on the swings, pond, lake, tree house, treehouse, sandbox, piquenique, relvado, baloico, picnic, cesped, columpio, balancoire, banc, schaukel, picknick",
            "tree, grass, flowers, river, arvore, arbol, arbre, baum"
        ),
        (
            .beach, "beach, seaside, seashore, shore, praia, playa, plage, strand",
            "sea, ocean, island, coast, sand, sandcastle, sand castle, lighthouse, harbor, harbour, mar, oceano, ilha, areia, farol, isla, la arena, castillo de arena, orilla, mer, ocean, ile, sable, phare, meer, ozean, insel, kuste, sandburg, leuchtturm",
            "surfing, seagull, seagulls, swimming, gaivota, gaviota, mouette, mowe"
        ),
        (
            .rooftops, "rooftop, rooftops, roof, roofs, telhado, telhados, tejado, tejados, azotea, toit, toits, dach, dacher, dachern",
            "skyline, skyscraper, skyscrapers, ledge, chimney, chimneys, arranha ceus, rascacielos, gratte ciel, hochhaus, wolkenkratzer, schornstein",
            "high above the city, over the city"
        ),
        (
            .forest, "forest, woods, jungle, woodland, floresta, selva, bosque, foret, dans les bois, wald, dschungel",
            "among the trees, between the trees, campfire, tent, camping, campsite, entre as arvores, entre los arboles, fogueira, hoguera, feu de camp, lagerfeuer, zelt",
            "trees, arvores, arboles, arbres, baume"
        ),
        (
            .space,
            "outer space, space, spaceship, spacecraft, space station, planet, planets, galaxy, on the moon, on mars, to mars, espaco, planeta, planetas, galaxia, nave espacial, espacio, na lua, en la luna, espace, planete, planetes, galaxie, vaisseau spatial, sur la lune, weltraum, weltall, raumschiff, planeten, auf dem mond",
            "rocket, orbit, astronaut, to the moon, foguetao, foguete, cohete, astronauta, fusee, astronaute, rakete",
            "alien, aliens, extraterrestre"
        ),
        (
            .party, "birthday party, party, fiesta de cumpleanos, geburtstagsfeier, geburtstagsparty",
            "birthday, birthday cake, celebration, festa, aniversario, fiesta, cumpleanos, fete, anniversaire, geburtstag, feier",
            "confetti, confetes, konfetti, blows out the candles, birthday candles"
        ),
        (
            .road, "road, highway, motorway, roadside, estrada, autoestrada, carretera, autopista, route, autoroute, landstrasse, autobahn",
            "countryside, farm, hills, mountains, in the car, driving, drives, road trip, campo, montanhas, montanas, campagne, montagnes, berge, bauernhof, auf dem land, im auto, no carro, en el coche, en voiture",
            "field, fields, mountain, hill, journey"
        ),
    ]

    static let night =
        "night, nights, nighttime, night time, midnight, tonight, evening, evenings, bedtime, dusk, after dark, dark, darkness, starry, under the stars, noite, noites, meia noite, madrugada, anoitecer, escuro, escura, escuridao, hora de dormir, hora de deitar, noche, noches, medianoche, anochecer, oscuro, oscura, oscuridad, nuit, nuits, minuit, soir, soiree, obscurite, dans le noir, heure du coucher, nacht, nachts, mitternacht, abend, abends, dunkel, dunkle, dunklen, dunkelheit, schlafenszeit"

    /// Words that only look like one of the others.
    static let traps = """
        car park, park the, park his, park her, park my, park our, park their, park it, park here, empty space, white space, blank space, more space, enough space, no space, some space, little space, personal space, parking space, space for, space between, space to, breathing space, \
        espaco vazio, espaco para, espacio vacio, espacio para, espace vide, third party, search party, party wall, high road, middle of the road, last night, over the moon, evening dress, \
        dark hair, dark haired, dark eyes, dark eyed, dark suit, dark coat, dark jacket, dark dress, dark shirt, dark clothes, dark glasses, dark skin, dark blue, dark green, dark red, dark brown, dark gray, dark grey, dark wood, dark chocolate, dark beard, dark circles, dark fur, dark cloud, dark clouds, dark horse, \
        azul escuro, verde escuro, cabelo escuro, azul oscuro, verde oscuro, pelo oscuro, river bed, sea bed, truck bed, bed of nails, after school, before school, old school, family tree, shoe tree, hair salon, beauty salon, white house, opera house, house music, full house, on the house, \
        ocean of, sea of, home run, home page, feel at home, feels at home, bring home, brings home, take home, field of view, through the roof, hit the roof, hits the roof, mountain of, sleep tight, strand of, coast is clear, a yard away, teach him a lesson, teach her a lesson, teaches him a lesson, teaches her a lesson, learned his lesson, learned her lesson, learns his lesson, learns her lesson
        """
}

private func hex(_ v: UInt32, _ a: Double = 1) -> Ink { Ink(hex: v, alpha: a) }
