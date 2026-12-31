import CoreGraphics
import Foundation

private func hex(_ v: UInt32, _ a: Double = 1) -> Ink { Ink(hex: v, alpha: a) }
private typealias P = Sketch.P

/// Drawn actors who play whoever has no photo.
public enum Player: String, CaseIterable, Codable, Sendable {
    case man, woman, boy, girl, grandpa, grandma, baby, hero, dog, cat, robot
    public enum Mood: String, CaseIterable, Codable, Sendable { case calm, happy, shouting, surprised, sad, thinking, sleepy }

    /// As shown under them.
    public var name: String { rawValue.capitalized }

    /// Tall figure on nothing: feet at the bottom edge, a few pixels of room around it. `height` is in pixels.
    public func picture(_ mood: Mood = .calm, height: CGFloat = 1200) -> CGImage {
        let f = frame(mood)
        let room = Self.room(height)
        let k = max(1, height - room * 2) / f.height
        return Self.canvas(Int((f.width * k + room * 2).rounded(.up)), max(1, Int(height.rounded()))) { c in
            c.translateBy(x: room - f.minX * k, y: room - f.minY * k)
            c.scaleBy(x: k, y: k)
            act(Sketch(c: c, pen: pen), mood)
        }.makeImage()!
    }

    /// Where the face is in that picture, for balloon tails: fractions from the top left. `mouth` is the middle of the mouth.
    public func face(_ mood: Mood = .calm) -> (box: CGRect, mouth: CGPoint) {
        let f = frame(mood)
        let room = Self.room(1200) / (1200 - Self.room(1200) * 2) * f.height
        let all = f.insetBy(dx: -room, dy: -room)
        let (box, mouth) = features(mood)
        func at(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - all.minX) / all.width, y: (p.y - all.minY) / all.height) }
        let a = at(box.origin)
        let b = at(CGPoint(x: box.maxX, y: box.maxY))
        return (CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y), at(mouth))
    }

    private static func room(_ height: CGFloat) -> CGFloat { max(1, height * 0.004) }

    /// The room a figure takes up, in its own units: drawn small once and measured. All moods of somebody have one scale and stand on the bottom edge, so nobody grows or hops when the mood changes.
    private func frame(_ m: Mood) -> CGRect {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        if Self.frames[self] == nil {
            let each = Mood.allCases.map(measure)
            let tall = each.map(\.height).max()!
            Self.frames[self] = Dictionary(
                uniqueKeysWithValues: zip(Mood.allCases, each.map { CGRect(x: $0.minX, y: $0.maxY - tall, width: $0.width, height: tall) }))
        }
        return Self.frames[self]![m]!
    }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var frames: [Player: [Mood: CGRect]] = [:]

    private func measure(_ m: Mood) -> CGRect {
        let k: CGFloat = 30
        let w = 330
        let h = 360
        let ox: CGFloat = 165
        let oy: CGFloat = 75
        let c = Self.canvas(w, h) { c in
            c.translateBy(x: ox, y: oy)
            c.scaleBy(x: k, y: k)
            act(Sketch(c: c, pen: pen), m)
        }
        let px = c.data!.assumingMemoryBound(to: UInt32.self)
        let row = c.bytesPerRow / 4
        var x0 = w
        var x1 = 0
        var y0 = h
        var y1 = 0
        for y in 0..<h {
            for x in 0..<w where px[y * row + x] != 0 {
                x0 = min(x0, x)
                x1 = max(x1, x)
                y0 = min(y0, y)
                y1 = max(y1, y)
            }
        }
        return CGRect(
            x: (CGFloat(x0) - ox) / k, y: (CGFloat(y0) - oy) / k, width: CGFloat(x1 - x0 + 1) / k, height: CGFloat(y1 - y0 + 1) / k)
    }

    private static func canvas(_ w: Int, _ h: Int, _ body: (CGContext) -> Void) -> CGContext {
        let c = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.translateBy(x: 0, y: CGFloat(h))
        c.scaleBy(x: 1, y: -1)
        body(c)
        return c
    }

    /// The pen in this figure's units. Children and animals stand smaller in a panel, so theirs is a little heavier: side by side, everybody is drawn with the same pen.
    private var pen: CGFloat {
        switch self {
        case .man, .woman, .grandpa, .grandma, .hero: 0.05
        case .boy, .girl: 0.046
        case .baby, .dog: 0.04
        case .cat: 0.037
        case .robot: 0.032
        }
    }

    private func act(_ s: Sketch, _ m: Mood) {
        switch self {
        case .cat: Cat.act(s, m)
        case .robot: Robot.act(s, m)
        case .dog: Dog(m).sitting(s)
        default: Person.of(self).draw(s, m)
        }
    }
    private func features(_ m: Mood) -> (CGRect, CGPoint) {
        switch self {
        case .cat: Cat.features(m)
        case .robot: Robot.features(m)
        case .dog: Dog(m).features
        default: Person.of(self).features(m)
        }
    }
}

// MARK: Paths and flat color

extension Sketch {
    /// A closed outline out of several soft curves, with corners where they meet.
    fileprivate static func shape(_ parts: [P]...) -> CGPath {
        let out = CGMutablePath()
        for (k, p) in parts.enumerated() {
            if k == 0 { out.move(to: CGPoint(x: p[0].0, y: p[0].1)) } else { out.addLine(to: CGPoint(x: p[0].0, y: p[0].1)) }
            func at(_ i: Int) -> P { p[max(0, min(p.count - 1, i))] }
            for i in 0..<(p.count - 1) {
                let (a, b, c, d) = (at(i - 1), at(i), at(i + 1), at(i + 2))
                out.addCurve(
                    to: CGPoint(x: c.0, y: c.1), control1: CGPoint(x: b.0 + (c.0 - a.0) / 6, y: b.1 + (c.1 - a.1) / 6),
                    control2: CGPoint(x: c.0 - (d.0 - b.0) / 6, y: c.1 - (d.1 - b.1) / 6))
            }
        }
        out.closeSubpath()
        return out
    }

    /// A straight piece of arm or leg, `r` and `q` half as thick at its ends. `flat` cuts the far end off, for sleeves.
    fileprivate static func bone(_ a: P, _ b: P, _ r: CGFloat, _ q: CGFloat, flat: Bool = false) -> CGPath {
        let d = max(0.001, hypot(b.0 - a.0, b.1 - a.1))
        let t = atan2(b.1 - a.1, b.0 - a.0)
        let u = acos(max(-1, min(1, (r - q) / d)))
        let out = CGMutablePath()
        out.addArc(center: CGPoint(x: a.0, y: a.1), radius: r, startAngle: t + u, endAngle: t - u + 2 * .pi, clockwise: false)
        if flat {
            out.addLine(to: CGPoint(x: b.0 + cos(t - .pi / 2) * q, y: b.1 + sin(t - .pi / 2) * q))
            out.addQuadCurve(
                to: CGPoint(x: b.0 + cos(t + .pi / 2) * q, y: b.1 + sin(t + .pi / 2) * q),
                control: CGPoint(x: b.0 + cos(t) * q * 0.3, y: b.1 + sin(t) * q * 0.3))
        } else {
            out.addArc(center: CGPoint(x: b.0, y: b.1), radius: q, startAngle: t - u, endAngle: t + u, clockwise: false)
        }
        out.closeSubpath()
        return out
    }

    /// A cuff or a turn-up: a slice of a sleeve between `a` and `b`.
    fileprivate static func band(_ a: P, _ b: P, _ r: CGFloat, _ q: CGFloat? = nil) -> CGPath {
        let q = q ?? r
        let t = atan2(b.1 - a.1, b.0 - a.0)
        let out = CGMutablePath()
        let n: P = (cos(t + .pi / 2), sin(t + .pi / 2))
        let f: P = (cos(t) * r * 0.45, sin(t) * r * 0.45)
        out.move(to: CGPoint(x: a.0 + n.0 * r, y: a.1 + n.1 * r))
        out.addQuadCurve(to: CGPoint(x: a.0 - n.0 * r, y: a.1 - n.1 * r), control: CGPoint(x: a.0 + f.0, y: a.1 + f.1))
        out.addLine(to: CGPoint(x: b.0 - n.0 * q, y: b.1 - n.1 * q))
        out.addQuadCurve(to: CGPoint(x: b.0 + n.0 * q, y: b.1 + n.1 * q), control: CGPoint(x: b.0 + f.0, y: b.1 + f.1))
        out.closeSubpath()
        return out
    }
    /// Points along an oval, from one angle to another, in degrees clockwise from the right.
    fileprivate static func arc(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ from: CGFloat, _ to: CGFloat) -> [P] {
        (0...6).map {
            let a = (from + (to - from) * CGFloat($0) / 6) * .pi / 180
            return (x + cos(a) * rx, y + sin(a) * ry)
        }
    }

    /// A curly outline, clockwise: every stretch between two points swells outwards.
    fileprivate static func puffs(_ p: [P], _ out: CGFloat, closed: Bool = true) -> CGPath {
        let c = CGMutablePath()
        c.move(to: CGPoint(x: p[0].0, y: p[0].1))
        for i in 0..<(closed ? p.count : p.count - 1) {
            let a = p[i]
            let b = p[(i + 1) % p.count]
            let n: P = ((b.1 - a.1) * out, (a.0 - b.0) * out)
            c.addCurve(
                to: CGPoint(x: b.0, y: b.1), control1: CGPoint(x: a.0 + n.0, y: a.1 + n.1), control2: CGPoint(x: b.0 + n.0, y: b.1 + n.1))
        }
        if closed { c.closeSubpath() }
        return c
    }
    fileprivate static func ring(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ n: Int, from: CGFloat = 0) -> [P] {
        (0..<n).map {
            let a = from + CGFloat($0) / CGFloat(n) * 2 * .pi
            return (x + cos(a) * rx, y + sin(a) * ry)
        }
    }
    fileprivate static func mix(_ a: P, _ b: P, _ t: CGFloat) -> P { (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t) }

    fileprivate static let dim = hex(0x2C2560, 0.27)

    /// Flat color, whatever is on it, one tone darker on the side away from the light, and the pen around it. Neither shade nor line where it `joins` something of the same cloth, and no line along a `seam`.
    fileprivate func solid(
        _ p: CGPath, _ i: Ink, _ w: CGFloat = 1.25, light: P = (-0.17, -0.1), joins: CGPath = CGMutablePath(),
        seam: CGPath = CGMutablePath(), _ on: () -> Void = {}
    ) {
        fill(p, i)
        clip(p) {
            on()
            outside(joins) { shade(p, light) }
        }
        outside(joins) { outside(seam) { line(p, w) } }
    }
    /// Cloth with a pattern, cut out in one go. Layer by layer, the ground would show as a thread along the edge.
    fileprivate func sheet(_ p: CGPath, _ on: (CGPath) -> Void) {
        let r = p.boundingBoxOfPath
        let all = CGPath(rect: r.insetBy(dx: -1, dy: -1), transform: nil)
        c.saveGState()
        c.setShouldAntialias(false)
        c.clip(to: r.insetBy(dx: -0.1, dy: -0.1))
        c.setShouldAntialias(true)
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        on(all)
        c.setBlendMode(.clear)
        c.addPath(all)
        c.addPath(p)
        c.fillPath(using: .evenOdd)
        c.endTransparencyLayer()
        c.restoreGState()
    }
    /// A limb from `a` to `b` that grows out of `body`: one piece of cloth or fur, with creases on these `sides` that fade out where the two meet. `dark` is the shade of the whole limb, and `tip` the hand it runs on into.
    fileprivate func grow(
        _ p: CGPath, _ a: P, _ b: P, _ r: CGFloat, _ q: CGFloat, from body: CGPath, dark: CGPath, tip: CGPath = CGMutablePath(),
        sides: [CGFloat] = [-1, 1], _ i: Ink, _ on: (() -> Void)?
    ) {
        let d = max(0.001, hypot(b.0 - a.0, b.1 - a.1))
        let t = atan2(b.1 - a.1, b.0 - a.0)
        let u = acos(max(-1, min(1, (r - q) / d)))
        if let on {
            sheet(p) {
                fill($0, i)
                on()
            }
        } else {
            fill(p, i)
        }
        clip(p) { outside(tip) { fill(dark, Sketch.dim) } }
        outside(tip) { outside(body.isEmpty ? body : body.intersection(Sketch.oval(a.0, a.1, r * 1.5))) { line(p, 1.25) } }
        guard !body.isEmpty else { return }
        clip(body) {
            for n in sides {
                brush(
                    [0.15, 0.9, 1.7, 2.6].map { (k: CGFloat) -> P in
                        let x = min(1, k * r / d)
                        let w = r + (q - r) * x
                        return (a.0 + (b.0 - a.0) * x + cos(t + n * u) * w, a.1 + (b.1 - a.1) * x + sin(t + n * u) * w)
                    }, 1.4)
            }
        }
        clip(Sketch.oval(a.0, a.1, r * 1.7)) { outside(tip) { line(body.union(p), 1.25) } }
    }
    /// The shade on a limb that starts at `a`: none where it runs into the body.
    fileprivate static func dark(_ p: CGPath, _ a: P, _ b: P, _ r: CGFloat, joined: Bool) -> CGPath {
        var t = CGAffineTransform(translationX: -0.13, y: -0.07)
        var lie = CGAffineTransform(translationX: a.0, y: a.1).rotated(by: atan2(b.1 - a.1, b.0 - a.0))
        let all = p.subtracting(p.copy(using: &t)!)
        return joined
            ? all.subtracting(Sketch.oval(0, 0, min(r * 2.8, hypot(b.0 - a.0, b.1 - a.1) * 0.85), r * 1.06).copy(using: &lie)!) : all
    }
    /// The part of `p` that its copy, moved towards the light, leaves uncovered.
    fileprivate func shade(_ p: CGPath, _ light: P, _ i: Ink = Sketch.dim) {
        var t = CGAffineTransform(translationX: light.0, y: light.1)
        outside(p.copy(using: &t)!) { fill(p, i) }
    }
    fileprivate func outside(_ p: CGPath, _ body: () -> Void) {
        guard !p.isEmpty else { return body() }
        c.saveGState()
        c.addRect(CGRect(x: -40, y: -40, width: 80, height: 80))
        c.addPath(p)
        c.clip(using: .evenOdd)
        body()
        c.restoreGState()
    }
}

// MARK: Moods

/// What a mood does to a head: how it sits, the eyes, the brows and the mouth.
private struct Mimic {
    enum Mouth { case smile, grin, shout, gasp, frown, wonder, snooze }
    var turn: CGFloat = 0.02, drop: CGFloat = 0, lean: CGFloat = 0, jaw: CGFloat = 0
    /// How big the eyes are, how far the lids are down, and whether they slope: + is worried, - is cross. `cheek` pushes the lower lids up.
    var open: CGFloat = 1, lid: CGFloat = 0, slope: CGFloat = 0, cheek: CGFloat = 0, shut = false
    var gaze: P = (0.6, 0.1), pupil: CGFloat = 1
    /// How high the brows are and how they tilt, the near one and the far one.
    var lift: P = (0, 0), tilt: P = (0.1, 0.1)
    var mouth = Mouth.smile

    init(_ m: Player.Mood) {
        switch m {
        case .calm: break
        case .happy:
            turn = -0.05
            lean = -0.02
            jaw = 0.03
            cheek = 0.24
            lift = (0.12, 0.12)
            tilt = (0.2, 0.2)
            mouth = .grin
        case .shouting:
            turn = -0.07
            drop = -0.02
            lean = 0.05
            jaw = 0.16
            lid = 0.2
            slope = -0.6
            pupil = 0.8
            lift = (-0.05, -0.05)
            tilt = (-1.1, -1.1)
            mouth = .shout
        case .surprised:
            turn = -0.03
            drop = -0.06
            lean = -0.035
            jaw = 0.1
            open = 1.18
            pupil = 0.55
            gaze = (0.3, 0)
            lift = (0.24, 0.24)
            tilt = (0.1, 0.1)
            mouth = .gasp
        case .sad:
            turn = 0.1
            drop = 0.08
            lean = 0.03
            lid = 0.24
            slope = 0.6
            gaze = (0.4, 0.6)
            lift = (0.05, 0.05)
            tilt = (1.3, 1.3)
            mouth = .frown
        case .thinking:
            turn = 0.05
            gaze = (0.62, -0.7)
            lift = (-0.02, 0.2)
            tilt = (-0.45, 0.35)
            mouth = .wonder
        case .sleepy:
            turn = 0.15
            drop = 0.08
            lean = 0.025
            shut = true
            lift = (0.1, 0.1)
            tilt = (0.45, 0.45)
            mouth = .snooze
        }
    }
}

// MARK: People

/// Somebody with a head, a body and clothes. One unit is half the width of the head; the middle of the head is at 0, 0, and they look a little to the right.
private struct Person {
    enum Hand { case rest, open, fist, chin, cup, hip, none }
    /// An arm goes behind the body, in front of it, or ends on the face.
    enum Depth { case behind, front, top }
    enum Part { case upper, lower }
    enum Ease { case pocket, hip, back, clasped, proud, sit, hang }
    /// Where a hand goes. It carries on from the forearm, turned a little, unless it has a direction of its own to `aim` in.
    struct Reach { var to: P, hand = Hand.rest, turn: CGFloat = 0, aim: CGFloat? = nil, depth = Depth.front, thumb: CGFloat = 1 }

    // The head. `forehead` is how much room the brows have under the hair.
    var skin = hex(0xEDB98F), blush = hex(0xE8604F, 0.3), hair = hex(0x35262B), browInk: Ink?, bushy = false, tooth = false
    var skull: [P] = [
        (0, -1), (0.52, -0.9), (0.86, -0.52), (0.89, -0.14), (0.93, 0.2), (0.86, 0.62), (0.56, 1.0), (0.14, 1.12), (-0.36, 0.98),
        (-0.76, 0.58), (-0.9, 0.04), (-0.88, -0.5), (-0.52, -0.9),
    ]
    var middle: P = (0.2, -0.08), eye: P = (0.215, 0.275), apart: CGFloat = 0.34, brow: CGFloat = 1, forehead: CGFloat = 0.8,
        lashes = false, mouthAt: P = (0.24, 0.66), wide: CGFloat = 1
    var ear: P? = (-0.9, 0.08), chin = true
    var nose: (Sketch, Person) -> Void = { s, p in s.line(Sketch.curve([(0.3, 0.12), (0.46, 0.36), (0.4, 0.44), (0.26, 0.42)]), 1.15) }
    // The body
    var shoulders: (P, P) = ((-1.0, 1.84), (0.9, 1.78)), upper: CGFloat = 1.3, lower: CGFloat = 1.2
    /// Half as thick as the sleeve and the bare arm are at the shoulder, elbow and wrist. `cuff` is where the sleeve ends: 1 at the elbow, 2 at the wrist.
    var sleeve: [CGFloat] = [0.37, 0.31, 0.27], bare: [CGFloat] = [0.24, 0.21, 0.18], cuff: CGFloat = 2, palm: CGFloat = 0.86
    var cloth = hex(0x3F7FC4), trim: Ink?, glove: Ink?
    /// Where hands rest on the hips and where they meet in front.
    var hips: (P, P) = ((-0.98, 3.7), (0.86, 3.66)), lap: P = (0.1, 3.4), root: CGFloat = 4.1
    var ease = Ease.hang, throat: P = (0.36, 1.5), rubs = false
    var chest: CGPath = CGMutablePath(), reaches = false

    var legs: (Sketch, Person) -> Void = { _, _ in }
    var clothes: (Sketch, Person) -> Void = { _, _ in }
    /// What lies over the shoulders: collars, straps, a bib.
    var collar: (Sketch, Person) -> Void = { _, _ in }
    var weave: ((Sketch) -> Void)?
    var behind: (Sketch, Person, Mimic) -> Void = { _, _, _ in }
    var hairBehind: (Sketch, Person) -> Void = { _, _ in }
    /// The hair in front, and the strands on it. It throws a shadow on the face.
    var mop: CGPath = CGMutablePath(), strands: (Sketch, Person) -> Void = { _, _ in }
    var hairFront: (Sketch, Person) -> Void = { s, p in s.solid(p.mop, p.hair, 1.3) { p.strands(s, p) } }
    var under: (Sketch, Person) -> Void = { _, _ in }
    var over: (Sketch, Person, Mimic) -> Void = { _, _, _ in }

    // MARK: Putting somebody together

    private func stance(_ x: Mimic) -> CGAffineTransform {
        CGAffineTransform(translationX: 0, y: root).rotated(by: x.lean).translatedBy(x: 0, y: -root)
    }
    private func seat(_ x: Mimic) -> CGAffineTransform {
        CGAffineTransform(translationX: 0, y: 0.95 + x.drop).rotated(by: x.turn).translatedBy(x: 0, y: -0.95)
    }

    func features(_ m: Player.Mood) -> (CGRect, CGPoint) {
        let x = Mimic(m)
        let t = seat(x).concatenating(stance(x))
        let c = CGPoint(x: 0.04, y: 0.08).applying(t)
        return (
            CGRect(x: c.x - 0.92, y: c.y - 0.95, width: 1.84, height: 1.98), CGPoint(x: mouthAt.0, y: mouthAt.1 + x.jaw * 0.5).applying(t)
        )
    }

    func draw(_ s: Sketch, _ m: Player.Mood) {
        let x = Mimic(m)
        let (near, far) = pose(m)
        var dressed = self
        dressed.reaches = far.depth != .behind
        func leaning(_ body: () -> Void) {
            s.c.saveGState()
            s.c.concatenate(stance(x))
            body()
            s.c.restoreGState()
        }
        func arms(_ d: Depth, _ parts: Set<Part> = [.upper, .lower]) {
            if far.depth == d { arm(s, 1, far, parts) }
            if near.depth == d { arm(s, -1, near, parts) }
        }
        leaning {
            behind(s, self, x)
            arms(.behind)
        }
        legs(s, self)
        leaning {
            neck(s)
            clothes(s, dressed)
            arms(.top, [.upper])
            arms(.front)
            collar(s, self)
            s.c.saveGState()
            s.c.concatenate(seat(x))
            head(s, x)
            s.c.restoreGState()
            arms(.top, [.lower])
        }
    }

    /// Where the hands go. The near arm is on the left of the picture.
    func pose(_ m: Player.Mood) -> (near: Reach, far: Reach) {
        let (l, r) = shoulders
        let all = upper + lower
        let hangs =
            ease == .sit
            ? (Reach(to: (l.0 - 0.16, l.1 + all * 0.9), turn: -0.3), Reach(to: (r.0 + 0.16, r.1 + all * 0.9), turn: 0.3, thumb: -1))
            : (
                Reach(to: (l.0 - all * 0.1, l.1 + all * 0.965), turn: -0.1),
                Reach(to: (r.0 + all * 0.1, r.1 + all * 0.965), turn: 0.1, depth: .behind, thumb: -1)
            )
        let akimbo = (Reach(to: hips.0, hand: .hip, turn: 0.3), Reach(to: hips.1, hand: .hip, turn: -0.3, thumb: -1))
        switch m {
        case .calm:
            switch ease {
            case .hang, .sit: return hangs
            case .pocket: return (hangs.0, Reach(to: hips.1, hand: .none, depth: .behind))
            case .hip: return (akimbo.0, hangs.1)
            case .proud: return akimbo
            case .back:
                return (
                    Reach(to: (l.0 + 0.5, l.1 + all * 0.62), hand: .none, depth: .behind),
                    Reach(to: (r.0 - 0.5, r.1 + all * 0.62), hand: .none, depth: .behind)
                )
            case .clasped:
                return (Reach(to: (lap.0 - 0.34, lap.1), turn: 0.05), Reach(to: (lap.0 + 0.4, lap.1 - 0.02), turn: -0.05, thumb: -1))
            }
        case .happy:
            return (
                Reach(to: (l.0 - all * 0.5, l.1 - all * 0.14), hand: .open, turn: 0.2, thumb: -1),
                rubs ? Reach(to: (r.0 + all * 0.5, r.1 - all * 0.14), hand: .open, turn: -0.2, thumb: 1) : akimbo.1
            )
        case .shouting:
            return (
                Reach(to: (l.0 - all * 0.36, l.1 - all * 0.2), hand: .fist, turn: 0.15, thumb: -1),
                Reach(to: (r.0 + all * 0.22, r.1 - all * 0.22), hand: .cup, turn: -0.35, depth: .top)
            )
        case .surprised:
            let out = all * 0.33 + (rubs ? 0.26 : 0)
            return (
                Reach(to: (l.0 - out, l.1 - all * 0.09), hand: .open, turn: 0.05, thumb: -1),
                Reach(to: (r.0 + out, r.1 - all * 0.1), hand: .open, turn: -0.05, thumb: 1)
            )
        case .sad:
            return ease == .sit
                ? hangs
                : (
                    Reach(to: (l.0 - all * 0.02, l.1 + all * 0.99), turn: -0.06),
                    Reach(to: (r.0 + all * 0.06, r.1 + all * 0.985), depth: .behind, thumb: -1)
                )
        case .thinking:
            return (
                ease == .sit ? hangs.0 : Reach(to: (lap.0 + 0.14, lap.1 - 0.3), turn: -0.1),
                Reach(to: (throat.0 + 0.24, throat.1 + 0.3), hand: .chin, aim: -1.5, depth: .top, thumb: -1)
            )
        case .sleepy:
            return (
                hangs.0,
                rubs
                    ? Reach(to: (1.14, middle.1 + 0.62), hand: .fist, turn: -0.35, depth: .top)
                    : Reach(to: (r.0 + all * 0.04, r.1 + all * 0.98), depth: .behind, thumb: -1)
            )
        }
    }

    /// The chest in its clothes. Its shade starts below an arm in front of it: above, only a scrap of it would show.
    func torso(_ s: Sketch, _ light: P, _ on: () -> Void = {}) {
        s.fill(chest, cloth)
        s.clip(chest) {
            on()
            s.clip(Sketch.box(-9, reaches ? shoulders.1.1 : -9, 18, 40)) { s.shade(chest, light) }
        }
        s.line(chest, 1.25)
    }

    private func neck(_ s: Sketch) {
        let n = Sketch.box(-0.33, 0.7, 0.7, throat.1 - 0.4, 0.1)
        s.fill(n, skin)
        s.clip(n) { s.fill(Sketch.blob([(-0.8, 0.5), (0.8, 0.5), (0.7, 1.24), (0.1, throat.1 - 0.12), (-0.6, 1.2)]), Sketch.dim) }
        s.line(n, 1.1)
    }

    /// The elbow is wherever it hangs lowest and furthest out.
    private func elbow(_ a: P, _ b: P, _ side: CGFloat) -> P {
        let l = max(0.001, hypot(b.0 - a.0, b.1 - a.1))
        let ux = (b.0 - a.0) / l
        let uy = (b.1 - a.1) / l
        let d = min(max(l, abs(upper - lower) + 0.01), (upper + lower) * 0.998)
        let t = (upper * upper - lower * lower + d * d) / (2 * d)
        let h = sqrt(max(0, upper * upper - t * t))
        let p: P = (a.0 + ux * t - uy * h, a.1 + uy * t + ux * h)
        let q: P = (a.0 + ux * t + uy * h, a.1 + uy * t - ux * h)
        return p.0 * side + p.1 * 0.8 > q.0 * side + q.1 * 0.8 ? p : q
    }

    /// One arm. Its lines stop where it runs into the chest, in the crook of the elbow and at a bare wrist, so that it looks like one piece.
    private func arm(_ s: Sketch, _ side: CGFloat, _ a: Reach, _ parts: Set<Part>) {
        let from = side < 0 ? shoulders.0 : shoulders.1
        let e = elbow(from, a.to, side)
        let angle = a.aim ?? atan2(a.to.1 - e.1, a.to.0 - e.0) + a.turn
        let body = a.depth == .behind ? CGMutablePath() : chest
        let (u, v) = ((e.0 - from.0, e.1 - from.1), (a.to.0 - e.0, a.to.1 - e.1))
        let bent = u.0 * v.0 + u.1 * v.1 < upper * lower * 0.62
        let crook: [CGFloat] = bent && !(ease == .back && a.hand == .none) ? [u.0 * v.1 > u.1 * v.0 ? 1 : -1] : []
        var lie = CGAffineTransform(translationX: a.to.0, y: a.to.1).rotated(by: angle).scaledBy(x: palm, y: palm)
        if parts.contains(.lower) { hand(s, a.hand, a.to, angle, a.thumb) }
        func limb(_ to: P, _ w: [CGFloat], _ i: Ink, flat: Bool, tip: CGPath = CGMutablePath(), _ on: (() -> Void)?) {
            let up = Sketch.bone(from, e, w[0], w[1])
            let low = Sketch.bone(e, to, w[1], w[2], flat: flat)
            let dark = Sketch.dark(up.union(low), from, e, w[0], joined: !body.isEmpty)
            if parts.contains(.upper) { s.grow(up, from, e, w[0], w[1], from: body, dark: dark, i, on) }
            if parts.contains(.lower) { s.grow(low, e, to, w[1], w[2], from: up, dark: dark, tip: tip, sides: crook, i, on) }
        }
        let end = cuff <= 1 ? Sketch.mix(from, e, cuff) : Sketch.mix(e, a.to, cuff - 1)
        let on: (() -> Void)? = weave.map { w in { w(s) } }
        let tip = Self.outline(a.hand, a.thumb).copy(using: &lie)!
        if cuff <= 1 {
            limb(a.to, bare, glove ?? skin, flat: false, tip: tip, nil)
        } else {
            if cuff < 2, parts.contains(.lower) {
                let p = Sketch.bone(e, a.to, bare[1], bare[2])
                s.grow(
                    p, e, a.to, bare[1], bare[2], from: CGMutablePath(), dark: Sketch.dark(p, e, a.to, 0, joined: false), tip: tip,
                    glove ?? skin, nil)
            }
            limb(end, sleeve, cloth, flat: true, on)
        }
        if cuff <= 1, parts.contains(.upper) {
            let p = Sketch.bone(from, end, sleeve[0], sleeve[1], flat: true)
            s.grow(
                p, from, end, sleeve[0], sleeve[1], from: body, dark: Sketch.dark(p, from, end, sleeve[0], joined: !body.isEmpty), cloth, on
            )
        }
        if let trim, parts.contains(cuff > 1 ? .lower : .upper) {
            let l = hypot(end.0 - e.0, end.1 - e.1)
            s.solid(
                Sketch.band(Sketch.mix(e, end, 1 - 0.2 / l), Sketch.mix(e, end, 1 + 0.02 / l), sleeve[2] * 1.12), trim, 1.1,
                light: (-0.1, -0.05))
        }
    }

    /// The outline of a hand that points right. One unit is about its length; a negative `f` has the thumb below.
    private static func outline(_ h: Hand, _ f: CGFloat) -> CGPath {
        let p: [P]
        switch h {
        case .none: return CGMutablePath()
        case .rest:
            p = [
                (-0.1, -0.2), (0.22, -0.27), (0.56, -0.28), (0.86, -0.2), (1.02, -0.02), (0.96, 0.16), (0.72, 0.26), (0.36, 0.28),
                (-0.1, 0.2),
            ]
        case .open:
            var all = Sketch.oval(0.34, 0.01, 0.35, 0.33)
            for (a, l) in [(-0.4, 0.68), (0, 0.76), (0.4, 0.64)] as [(CGFloat, CGFloat)] {
                all = all.union(Sketch.bone((0.36, sin(a) * 0.4 * f), (0.36 + cos(a) * l, sin(a) * (l + 0.14) * f), 0.145, 0.13))
            }
            return all.union(Sketch.bone((0.2, -0.16 * f), (0.42, -0.6 * f), 0.15, 0.12))
        case .fist:
            p = [
                (-0.08, -0.2), (0.18, -0.33), (0.5, -0.36), (0.74, -0.24), (0.8, 0.02), (0.72, 0.27), (0.46, 0.36), (0.16, 0.32),
                (-0.08, 0.2),
            ]
        case .chin:
            p = [
                (-0.08, -0.2), (0.18, -0.34), (0.5, -0.36), (0.72, -0.2), (0.74, 0.04), (0.64, 0.27), (0.4, 0.34), (0.14, 0.3),
                (-0.08, 0.2),
            ]
        case .hip: p = [(-0.1, -0.2), (0.2, -0.28), (0.48, -0.26), (0.64, -0.08), (0.62, 0.14), (0.42, 0.27), (0.16, 0.27), (-0.1, 0.2)]
        case .cup:
            p = [
                (-0.08, -0.18), (0.26, -0.27), (0.6, -0.3), (0.92, -0.2), (1.1, -0.02), (1.06, 0.1), (0.82, 0.1), (0.5, 0.16), (0.2, 0.24),
                (-0.08, 0.18),
            ]
        }
        return Sketch.blob(p.map { ($0.0, $0.1 * f) })
    }

    /// A hand at the end of an arm that points along `angle`.
    private func hand(_ s: Sketch, _ h: Hand, _ at: P, _ angle: CGFloat, _ f: CGFloat) {
        guard h != .none else { return }
        let i = glove ?? skin
        let lit: P = (-0.1, -0.06)
        s.at(at.0, at.1, palm, turn: angle) { s in
            func bone(_ a: P, _ b: P, _ r: CGFloat, _ k: CGFloat) -> CGPath { Sketch.bone((a.0, a.1 * f), (b.0, b.1 * f), r, k) }
            func finger(_ p: P...) { s.brush(p.map { ($0.0, $0.1 * f) }, 0.9) }
            func thumb(_ p: CGPath, _ root: P, _ r: CGFloat) {
                s.fill(p, i)
                s.outside(Sketch.oval(root.0, root.1 * f, r)) { s.line(p, 1.05) }
            }
            if h == .chin { s.solid(bone((0.4, 0.2), (0.98, 0.3), 0.125, 0.11), i, 1.05, light: lit) }
            s.solid(Self.outline(h, f), i, 1.1, light: lit)
            switch h {
            case .none: break
            case .rest:
                finger((0.7, -0.05), (0.84, -0.04), (0.98, -0.03))
                finger((0.66, 0.1), (0.8, 0.11), (0.93, 0.13))
                thumb(bone((0.2, -0.14), (0.56, -0.36), 0.135, 0.11), (0.18, -0.12), 0.2)
            case .open: finger((0.16, 0.14), (0.34, 0.18), (0.5, 0.08))
            case .fist:
                for y in [CGFloat(-0.13), 0.04, 0.2] { finger((0.54, y), (0.67, y + 0.01), (0.79, y)) }
                thumb(bone((0.27, -0.19), (0.38, 0.14), 0.13, 0.12), (0.22, -0.25), 0.17)
            case .chin: for y in [CGFloat(-0.15), 0.01] { finger((0.48, y), (0.61, y + 0.01), (0.72, y)) }
            case .hip: for y in [CGFloat(-0.08), 0.08] { finger((0.36, y), (0.5, y + 0.01), (0.62, y + 0.02)) }
            case .cup: finger((0.62, -0.12), (0.82, -0.08), (1.02, 0.02))
            }
        }
    }

    // MARK: Heads

    private func head(_ s: Sketch, _ x: Mimic) {
        hairBehind(s, self)
        if let e = ear {
            s.solid(Sketch.oval(e.0, e.1, 0.2, 0.26), skin, 1.1, light: (0.1, -0.05))
            s.brush([(e.0 + 0.06, e.1 - 0.13), (e.0 - 0.07, e.1 - 0.03), (e.0 + 0.03, e.1 + 0.11)], 1)
        }
        let all = Sketch.blob(skull.map { ($0.0, $0.1 + max(0, $0.1 - 0.35) * x.jaw * 1.4) })
        s.solid(all, skin, 1.35, light: (-0.13, -0.09)) {
            under(s, self)
            for (dx, dy, r) in [(-apart - 0.2, 0.42, 0.19), (apart + 0.17, 0.42, 0.15)] as [(CGFloat, CGFloat, CGFloat)] {
                s.fill(Sketch.oval(middle.0 + dx, middle.1 + dy - x.cheek * 0.2, r, r * 0.62), blush)
            }
            s.at(0.03, 0.13) { $0.fill(mop, Sketch.dim) }
        }
        eyes(s, x)
        nose(s, self)
        s.at(0, x.jaw * 0.5) { mouth($0, x) }
        hairFront(s, self)
        over(s, self, x)
        brows(s, x)
        if x.mouth == .frown {
            let a: P = (middle.0 - apart - 0.1, middle.1 + 0.34)
            s.shape(
                Sketch.shape([(a.0, a.1 - 0.12), (a.0 + 0.11, a.1 + 0.08), (a.0, a.1 + 0.18), (a.0 - 0.11, a.1 + 0.08), (a.0, a.1 - 0.12)]),
                hex(0x8AD8F6), 0.8)
        }
    }

    private func eyes(_ s: Sketch, _ x: Mimic) {
        for side in [CGFloat(-1), 1] {
            let ex = middle.0 + side * apart
            let ey = middle.1
            let rx = eye.0 * (side > 0 ? 0.92 : 1) * (0.55 + x.open * 0.45)
            let ry = eye.1 * x.open
            func lash(_ y: CGFloat, _ up: CGFloat) {
                if lashes {
                    for k in [CGFloat(0.85), 1.12] {
                        s.brush(
                            [
                                (ex + side * rx * 0.72, y), (ex + side * rx * (0.55 + k * (up < 0.5 ? 0.45 : 0.6)), y - up * 0.06 * k),
                                (ex + side * rx * (0.6 + k * (up < 0.5 ? 0.5 : 0.75)), y - up * 0.15 * k),
                            ], 1.7)
                    }
                }
            }
            if x.shut {
                s.line(
                    Sketch.curve([
                        (ex - rx, ey + 0.03), (ex - rx * 0.45, ey + ry * 0.5), (ex + rx * 0.45, ey + ry * 0.5), (ex + rx, ey + 0.03),
                    ]), 1.6)
                lash(ey + 0.1, -0.7)
                continue
            }
            let round = Sketch.oval(ex, ey, rx, ry)
            let top = ey - ry + x.lid * ry * 2
            let d = x.slope * 0.14 * side
            var all = round
            if x.lid > 0 {
                all = all.subtracting(Sketch.poly([(ex - 1, ey - 1), (ex + 1, ey - 1), (ex + 1, top + d / rx), (ex - 1, top - d / rx)]))
            }
            if x.cheek > 0 {
                let y = ey + ry * (1 - x.cheek)
                all = all.subtracting(
                    Sketch.shape(
                        [(ex - 0.5, y + 0.24), (ex, y - 0.06), (ex + 0.5, y + 0.24)],
                        [(ex + 0.5, y + 0.24), (ex, y + 1), (ex - 0.5, y + 0.24)]))
            }
            s.fill(all, .white)
            s.clip(all) {
                let px = ex + x.gaze.0 * rx * 0.42
                let py = ey + x.gaze.1 * ry * 0.36
                let pr = 0.14 * x.pupil * eye.0 / 0.215
                s.fill(Sketch.oval(px, py, pr, pr * 1.28), .black)
                s.fill(Sketch.oval(px - pr * 0.32, py - pr * 0.5 + max(0, x.lid - 0.15) * ry, pr * 0.36), .white)
            }
            s.line(all, 1)
            // The upper lid is the strongest line in the eye.
            if x.lid > 0 {
                s.clip(Sketch.oval(ex, ey, rx * 1.12, ry * 1.1)) {
                    s.line(Sketch.curve([(ex - 1, top - d / rx), (ex + 1, top + d / rx)]), 1.9)
                }
            } else {
                s.brush(Sketch.arc(ex, ey - 0.01, rx, ry, 180, 360), lashes ? 2.6 : 2.1)
            }
            lash(max(top + x.slope * 0.13, ey - ry * 0.75), x.slope > 0 ? 0.1 : 1)
        }
    }

    private func brows(_ s: Sketch, _ x: Mimic) {
        for side in [CGFloat(-1), 1] {
            let up = side < 0 ? x.lift.0 : x.lift.1
            let lift = up > 0 ? up * forehead : up
            let tilt = side < 0 ? x.tilt.0 : x.tilt.1
            let ex = middle.0 + side * (apart + 0.02)
            let y = middle.1 - eye.1 - 0.17 - lift
            let line: [P] = [
                (ex + side * 0.28, y + 0.04 + tilt * 0.1), (ex + side * 0.04, y - 0.06), (ex - side * 0.24, y + 0.02 - tilt * 0.12),
            ]
            let ink = browInk ?? hair.mixed(with: .black, 0.35)
            if bushy {
                let all = Sketch.brush(line, s.pen * 4.2 * brow).copy(
                    strokingWithWidth: s.pen * 0.6, lineCap: .round, lineJoin: .round, miterLimit: 1
                ).union(Sketch.brush(line, s.pen * 4.2 * brow))
                s.shape(all, ink, 1)
            } else {
                s.brush(line, 2.7 * brow, ink)
            }
        }
    }

    private func mouth(_ s: Sketch, _ x: Mimic) {
        let (mx, my) = mouthAt
        let w = wide
        let dark = hex(0x6B1D2C)
        let tongue = hex(0xF07F86)
        switch x.mouth {
        case .smile:
            s.line(
                Sketch.curve([(mx - 0.32 * w, my - 0.06), (mx - 0.1 * w, my + 0.06), (mx + 0.13 * w, my + 0.05), (mx + 0.3 * w, my - 0.08)]
                ), 1.45)
        case .grin:
            let all = Sketch.shape(
                [(mx - 0.4 * w, my - 0.13), (mx - 0.1, my - 0.05), (mx + 0.14, my - 0.06), (mx + 0.4 * w, my - 0.18)],
                [
                    (mx + 0.4 * w, my - 0.18), (mx + 0.31 * w, my + 0.12), (mx + 0.05, my + 0.26), (mx - 0.23 * w, my + 0.16),
                    (mx - 0.4 * w, my - 0.13),
                ])
            s.fill(all, dark)
            s.clip(all) {
                s.fill(Sketch.oval(mx + 0.05, my + 0.28, 0.22 * w, 0.14), tongue)
                if tooth {
                    s.shape(Sketch.box(mx - 0.02, my - 0.2, 0.17, 0.24, 0.05), .white, 0.9)
                } else {
                    s.fill(
                        Sketch.blob([
                            (mx - 0.6, my - 0.3), (mx + 0.6, my - 0.35), (mx + 0.5, my - 0.05), (mx + 0.05, my + 0.04),
                            (mx - 0.5, my - 0.02),
                        ]), .white)
                }
            }
            s.line(all, 1.25)
        case .shout:
            let all = Sketch.shape(
                [(mx - 0.34 * w, my - 0.14), (mx - 0.02, my - 0.26), (mx + 0.36 * w, my - 0.19)],
                [
                    (mx + 0.36 * w, my - 0.19), (mx + 0.38 * w, my + 0.1), (mx + 0.18 * w, my + 0.34), (mx - 0.12 * w, my + 0.34),
                    (mx - 0.35 * w, my + 0.12), (mx - 0.34 * w, my - 0.14),
                ])
            s.fill(all, dark)
            s.clip(all) {
                s.fill(Sketch.oval(mx + 0.03, my + 0.34, 0.25 * w, 0.18), tongue)
                if tooth {
                    s.shape(Sketch.box(mx - 0.06, my - 0.4, 0.17, 0.32, 0.05), .white, 0.9)
                } else {
                    s.fill(Sketch.box(mx - 0.6, my - 0.5, 1.2, 0.38), .white)
                }
            }
            s.line(all, 1.3)
        case .gasp:
            let all = Sketch.oval(mx, my + 0.02, 0.16, 0.22)
            s.fill(all, dark)
            s.clip(all) { s.fill(Sketch.oval(mx, my + 0.24, 0.14, 0.11), tongue) }
            s.line(all, 1.25)
        case .frown:
            s.line(
                Sketch.curve([
                    (mx - 0.25 * w, my + 0.09), (mx - 0.08 * w, my - 0.03), (mx + 0.12 * w, my - 0.03), (mx + 0.27 * w, my + 0.08),
                ]), 1.45)
            if chin { s.brush([(mx - 0.1, my + 0.15), (mx + 0.01, my + 0.18), (mx + 0.12, my + 0.15)], 1.1) }
        case .wonder:
            s.line(
                Sketch.curve([(mx - 0.2 * w, my + 0.03), (mx - 0.02, my - 0.03), (mx + 0.12, my + 0.02), (mx + 0.28 * w, my - 0.05)]), 1.45)
        case .snooze:
            let all = Sketch.oval(mx + 0.02, my + 0.02, 0.11, 0.12)
            s.fill(all, dark)
            s.line(all, 1.15)
        }
    }

    // MARK: Clothes everybody shares

    /// Trousers in one piece. A leg is its hip, knee and ankle; `w` is half as thick as it is there.
    static func trousers(_ s: Sketch, _ i: Ink, seat: CGPath, near: [P], far: [P], _ w: [CGFloat], turnUp: Ink? = nil, knees: Bool = true) {
        func leg(_ p: [P]) -> CGPath { Sketch.bone(p[0], p[1], w[0], w[1]).union(Sketch.bone(p[1], p[2], w[1], w[2], flat: true)) }
        // Where the inside of one leg leaves the inside of the other.
        func dark(_ p: CGPath) -> CGPath {
            var t = CGAffineTransform(translationX: -0.2, y: 0)
            return p.subtracting(p.copy(using: &t)!)
        }
        // Where the inside of one leg leaves the inside of the other.
        let top = near[0].1
        let l = (near[0].0 + w[0], near[1].0 + w[1])
        let r = (far[0].0 - w[0], far[1].0 - w[1])
        let t = min(1, (l.0 - r.0) / max(0.01, r.1 - l.1 + l.0 - r.0))
        let fork: P = (l.0 + (l.1 - l.0) * t, top + (near[1].1 - top) * t)
        let a = leg(near)
        let all = a.union(seat).union(leg(far))
        let inside = dark(a).intersection(
            Sketch.poly([(fork.0 + 0.04, top - 0.1), (9, top), (9, 20), (-9, 20), (fork.0 - 0.24, fork.1 + 0.3)]))
        s.fill(all, i)
        s.fill(dark(all).union(inside), Sketch.dim)
        s.line(all, 1.25)
        s.brush([(fork.0 + 0.09, top - 0.18), (fork.0 - 0.05, (top + fork.1) / 2), (fork.0, fork.1 + 0.06)], 1.3)
        for p in [near, far] {
            if knees {
                s.brush([(p[1].0 - w[1] * 0.75, p[1].1 - 0.02), (p[1].0 - 0.05, p[1].1 + 0.1), (p[1].0 + w[1] * 0.5, p[1].1 + 0.02)], 1)
            }
            if let turnUp {
                let q = Sketch.mix(p[1], p[2], 0.86)
                s.solid(Sketch.band(q, p[2], w[2] * 1.14), turnUp, 1.1)
            }
        }
    }

    /// A shoe with its ankle at `a`, pointing right or, with a negative `way`, left. `long` is how much of its side we see, and a `shaft` makes it a boot.
    static func shoe(
        _ s: Sketch, _ a: P, _ way: CGFloat, _ i: Ink, sole: Ink = hex(0xFFF9EC), long: CGFloat = 1, k: CGFloat = 1, laces: Bool = true,
        shaft: CGPath? = nil
    ) {
        s.at(a.0, a.1, k) { s in
            func q(_ p: [P]) -> [P] { p.map { ($0.0 * way * ($0.0 > 0 ? long : 1), $0.1) } }
            var lie = CGAffineTransform(translationX: -a.0, y: -a.1)
            let low = Sketch.shape(
                q([(-0.32, -0.16), (0.0, -0.1), (0.3, -0.16)]), q([(0.3, -0.16), (0.4, 0.06), (0.7, 0.14), (0.95, 0.3), (1.0, 0.5)]),
                q([(1.0, 0.5), (-0.38, 0.5)]), q([(-0.38, 0.5), (-0.42, 0.18), (-0.32, -0.16)]))
            let top = shaft.map { low.union($0.copy(using: &lie)!) } ?? low
            s.solid(top, i, 1.2, light: (-0.1, -0.12)) { if laces { s.fill(Sketch.oval(1.02 * way * long, 0.5, 0.34 * long, 0.3), sole) } }
            if laces { s.brush(q([(0.68, 0.5), (0.7, 0.3), (0.86, 0.22)]), 1) }
            s.solid(Sketch.box(way > 0 ? -0.44 : -1.06 * long, 0.4, 0.44 + 1.06 * long, 0.19, 0.09), sole, 1.1, light: (0, -0.1))
            for t in [CGFloat(0), 0.17] where laces {
                let a = q([(0.16 + t, 0.14 + t * 0.3), (0.4 + t, 0.06 + t * 0.4)])
                s.shape(Sketch.bone(a[0], a[1], 0.05, 0.05), sole, 0.75)
            }
        }
    }
}

// MARK: The troupe

extension Person {
    fileprivate static func of(_ p: Player) -> Person {
        switch p {
        case .woman: woman
        case .boy: boy
        case .girl: girl
        case .grandpa: grandpa
        case .grandma: grandma
        case .baby: baby
        case .hero: hero
        default: man
        }
    }

    fileprivate static let man: Person = {
        var p = Person()
        p.middle.1 = -0.04
        p.brow = 1.15
        p.trim = hex(0x6FA5DC)
        p.ease = .pocket
        p.hips = ((-1.06, 3.72), (0.98, 3.7))
        p.shoulders = ((-1.0, 1.93), (0.9, 1.9))
        p.forehead = 0.7
        p.chest = Sketch.shape(
            [(-0.42, 1.34), (-0.74, 1.42), (-1.1, 1.58), (-1.24, 1.92), (-1.14, 2.6), (-1.02, 3.4), (-1.06, 4.12)],
            [(-1.06, 4.12), (-0.3, 4.28), (0.4, 4.26), (0.94, 4.08)],
            [(0.94, 4.08), (0.9, 3.4), (0.98, 2.6), (1.1, 1.9), (0.98, 1.54), (0.7, 1.4), (0.42, 1.34)],
            [(0.42, 1.34), (0.02, 1.5), (-0.42, 1.34)])
        p.legs = { s, p in
            shoe(s, (0.92, 7.16), 1, hex(0xE8482F))
            shoe(s, (-0.52, 7.22), -1, hex(0xE8482F), long: 0.8)
            trousers(
                s, hex(0x2F3E78), seat: Sketch.box(-0.98, 3.7, 1.86, 0.95, 0.3), near: [(-0.46, 4.3), (-0.55, 5.7), (-0.5, 7.12)],
                far: [(0.4, 4.3), (0.72, 5.65), (0.88, 7.06)], [0.52, 0.42, 0.37], turnUp: hex(0x7C8CC6))
        }
        p.clothes = { s, p in
            p.torso(s, (-0.26, -0.06)) {
                let tee = Sketch.blob([(-0.3, 1.2), (0.44, 1.2), (0.4, 2.4), (0.48, 4.6), (-0.2, 4.6), (-0.2, 2.4)])
                s.solid(tee, hex(0xFFF6E2), 1.1, light: (0.16, 0))
                s.shape(Sketch.box(-0.74, 2.3, 0.42, 0.46, 0.06), p.cloth, 0.9)
                s.line(Sketch.curve([(-0.74, 2.43), (-0.32, 2.43)]), 0.8)
                for k in 0..<4 { s.fill(Sketch.oval(0.58, 2.2 + CGFloat(k) * 0.52, 0.045), .black) }
            }
        }
        p.collar = { s, p in
            s.solid(Sketch.poly([(-0.42, 1.18), (-0.62, 1.58), (-0.24, 1.98), (-0.04, 1.6)]), p.cloth.mixed(with: .white, 0.16), 1.15)
            s.solid(Sketch.poly([(0.42, 1.18), (0.62, 1.56), (0.4, 1.94), (0.14, 1.6)]), p.cloth.mixed(with: .white, 0.16), 1.15)
        }
        p.mop = Sketch.shape(
            [(-0.74, 0.14), (-0.96, 0.0), (-1.05, -0.42), (-0.99, -0.92), (-0.66, -1.28), (-0.12, -1.46), (0.4, -1.47)],
            [(0.4, -1.47), (0.82, -1.52), (1.14, -1.32), (1.16, -1.04), (0.94, -0.86)],
            [(0.94, -0.86), (0.6, -0.93), (0.18, -0.9), (-0.26, -0.72)], [(-0.26, -0.72), (-0.56, -0.54), (-0.67, -0.18), (-0.74, 0.14)])
        p.strands = { s, p in
            s.brush([(-0.8, -0.6), (-0.52, -1.02), (-0.04, -1.24)], 3.4, p.hair.mixed(with: .white, 0.3))
            s.brush([(0.5, -1.32), (0.76, -1.34), (0.96, -1.22)], 2.6, p.hair.mixed(with: .white, 0.3))
            s.brush([(-0.26, -0.72), (0.12, -1.0), (0.56, -1.14), (0.98, -1.1)], 1.3)
            s.brush([(-0.52, -0.6), (-0.3, -0.92), (0.02, -1.08)], 1.1)
        }
        return p
    }()

    fileprivate static let woman: Person = {
        var p = Person()
        p.skin = hex(0x9A5F3E)
        p.blush = hex(0xD8432F, 0.28)
        p.hair = hex(0x2B1F2B)
        p.lashes = true
        p.brow = 0.9
        p.middle.1 = -0.03
        p.skull = [
            (0, -1), (0.52, -0.9), (0.85, -0.5), (0.87, -0.12), (0.9, 0.18), (0.78, 0.6), (0.48, 0.92), (0.16, 1.04), (-0.24, 0.92),
            (-0.68, 0.56), (-0.87, 0.04), (-0.87, -0.5), (-0.52, -0.9),
        ]
        p.mouthAt = (0.22, 0.62)
        p.wide = 0.95
        p.nose = { s, p in s.line(Sketch.curve([(0.42, 0.24), (0.47, 0.34), (0.38, 0.4), (0.28, 0.37)]), 1.1) }
        p.shoulders = ((-0.82, 1.9), (0.74, 1.88))
        p.upper = 1.18
        p.lower = 1.12
        p.sleeve = [0.31, 0.32, 0.27]
        p.forehead = 0.35
        p.bare = [0.2, 0.18, 0.15]
        p.cuff = 1.55
        p.palm = 0.76
        p.cloth = hex(0xF6B92E)
        p.trim = hex(0xE09A1C)
        p.ease = .hip
        p.hips = ((-0.9, 3.3), (0.84, 3.26))
        p.lap = (0.1, 3.0)
        p.root = 3.6
        p.chest = Sketch.shape(
            [(-0.32, 1.34), (-0.6, 1.46), (-0.88, 1.6), (-1.0, 1.9), (-0.88, 2.6), (-0.74, 3.2)], [(-0.74, 3.2), (0, 3.36), (0.68, 3.18)],
            [(0.68, 3.18), (0.8, 2.6), (0.92, 1.88), (0.8, 1.58), (0.56, 1.45), (0.32, 1.34)], [(0.32, 1.34), (0, 1.46), (-0.32, 1.34)])
        p.legs = { s, p in
            let i = hex(0x1C8C8A)
            for (x, y) in [(0.74, 6.5), (-0.46, 6.56)] as [P] { s.solid(Sketch.box(x - 0.2, y - 0.5, 0.4, 0.95), p.skin, 1.1) }
            shoe(s, (0.76, 7.0), 1, hex(0xFFF3DA), sole: hex(0xE8482F), long: 0.95, k: 0.9)
            shoe(s, (-0.46, 7.06), -1, hex(0xFFF3DA), sole: hex(0xE8482F), long: 0.72, k: 0.9)
            trousers(
                s, i,
                seat: Sketch.shape(
                    [(-0.72, 3.0), (-0.9, 3.55), (-0.98, 4.15), (-0.99, 4.7)], [(-0.99, 4.7), (0.98, 4.6)],
                    [(0.98, 4.6), (0.95, 4.1), (0.86, 3.55), (0.66, 3.0)]), near: [(-0.44, 4.3), (-0.5, 5.4), (-0.52, 6.5)],
                far: [(0.42, 4.2), (0.62, 5.4), (0.74, 6.42)], [0.54, 0.52, 0.54])
        }
        p.clothes = { s, p in
            p.torso(s, (-0.22, -0.06)) {
                for k in 0..<9 {
                    let x = -0.8 + CGFloat(k) * 0.2
                    s.line(Sketch.curve([(x, 3.08), (x, 3.5)]), 0.8, hex(0xB87410))
                }
                s.line(Sketch.curve([(-1, 3.0), (0, 3.12), (1, 2.98)]), 0.9)
            }
        }
        p.collar = { s, p in
            s.solid(
                Sketch.shape(
                    [(-0.38, 1.22), (0, 1.38), (0.38, 1.22)], [(0.38, 1.22), (0.42, 1.42), (0, 1.62), (-0.42, 1.44), (-0.38, 1.22)]),
                p.trim!, 1.1)
        }
        p.hairBehind = { s, p in
            s.solid(Sketch.puffs(Sketch.ring(-0.14, -0.42, 1.24, 1.12, 11, from: 0.2), 0.42), p.hair, 1.35) {
                for (x, y) in [(-1.0, -0.9), (-0.5, -1.4), (0.3, -1.44)] as [P] {
                    s.brush([(x - 0.12, y + 0.16), (x, y), (x + 0.24, y - 0.06)], 3, p.hair.mixed(with: .white, 0.28))
                }
            }
        }
        p.hairFront = { s, p in
            let line: [P] = [(-0.94, 0.12), (-0.88, -0.28), (-0.66, -0.62), (-0.26, -0.84), (0.2, -0.9), (0.62, -0.82), (0.93, -0.46)]
            let edge = Sketch.puffs(line.reversed(), 0.32, closed: false)
            let all = CGMutablePath()
            all.addPath(edge)
            for (x, y) in [(-1.1, -0.4), (-0.7, -1.05), (0, -1.25), (0.7, -1.05), (1.04, -0.5)] as [P] {
                all.addLine(to: CGPoint(x: x, y: y))
            }
            all.closeSubpath()
            s.fill(all, p.hair)
            s.line(edge, 1.2)
            s.solid(
                Sketch.shape(
                    [(-1.06, -0.46), (-0.68, -0.9), (-0.1, -1.1), (0.5, -1.06), (1.0, -0.74)],
                    [(1.0, -0.74), (0.98, -0.98), (0.5, -1.33), (-0.12, -1.38), (-0.74, -1.17), (-1.14, -0.7), (-1.06, -0.46)]),
                hex(0xEE5A44), 1.2)
        }
        p.over = { s, _, _ in
            s.line(Sketch.oval(-0.94, 0.5, 0.17, 0.2), 2.6)
            s.line(Sketch.oval(-0.94, 0.5, 0.17, 0.2), 1.1, hex(0xFFC93C))
        }
        return p
    }()

    /// What children share: big eyes low in a round head, short arms, a small nose.
    fileprivate static let child: Person = {
        var p = Person()
        p.skull = [
            (0, -1), (0.56, -0.87), (0.9, -0.42), (0.95, 0.06), (0.93, 0.42), (0.66, 0.8), (0.16, 0.94), (-0.36, 0.86), (-0.8, 0.54),
            (-0.95, 0.1), (-0.9, -0.42), (-0.55, -0.87),
        ]
        p.middle = (0.19, 0.06)
        p.eye = (0.235, 0.29)
        p.apart = 0.36
        p.mouthAt = (0.2, 0.63)
        p.wide = 0.88
        p.brow = 0.8
        p.ear = (-0.94, 0.16)
        p.nose = { s, _ in s.line(Sketch.curve([(0.24, 0.36), (0.34, 0.42), (0.42, 0.34)]), 1.1) }
        p.shoulders = ((-0.7, 1.52), (0.6, 1.49))
        p.upper = 0.86
        p.lower = 0.82
        p.bare = [0.2, 0.17, 0.15]
        p.sleeve = [0.28, 0.27, 0.23]
        p.palm = 0.68
        p.hips = ((-0.7, 2.72), (0.64, 2.7))
        p.lap = (0.06, 2.4)
        p.root = 3.0
        p.throat = (0.3, 1.24)
        p.rubs = true
        p.chest = Sketch.shape(
            [(-0.3, 1.06), (-0.52, 1.16), (-0.78, 1.26), (-0.86, 1.6), (-0.76, 2.2), (-0.8, 2.86)], [(-0.8, 2.86), (0, 3.0), (0.74, 2.84)],
            [(0.74, 2.84), (0.68, 2.2), (0.76, 1.58), (0.68, 1.23), (0.46, 1.14), (0.28, 1.06)], [(0.28, 1.06), (0, 1.18), (-0.3, 1.06)])
        return p
    }()

    fileprivate static let boy: Person = {
        var p = child
        p.skin = hex(0xFAD3B2)
        p.hair = hex(0xDB6326)
        p.browInk = hex(0x9C3E12)
        p.forehead = 0.5
        p.cloth = hex(0xFFF6E2)
        p.cuff = 0.66
        p.weave = { s in for k in 0..<9 { s.fill(Sketch.box(-4, 1.2 + CGFloat(k) * 0.4, 8, 0.2), hex(0xE8482F)) } }
        p.legs = { s, p in
            for (a, b) in [((0.42, 3.4), (0.62, 4.98)), ((-0.42, 3.4), (-0.44, 5.04))] as [(P, P)] {
                s.solid(Sketch.bone(a, b, 0.25, 0.19), p.skin, 1.15)
                s.solid(Sketch.bone(Sketch.mix(a, b, 0.76), b, 0.215, 0.2, flat: true), .white, 1.05) {
                    s.fill(Sketch.box(-3, 4.72, 6, 0.09), hex(0x2F6FC0))
                }
            }
            s.at(-0.45, 4.12, turn: -0.35) { s in
                s.shape(Sketch.box(-0.2, -0.08, 0.4, 0.16, 0.08), hex(0xF3B77F), 0.9)
                s.fill(Sketch.box(-0.07, -0.05, 0.14, 0.1), hex(0xFFE3C2))
            }
            shoe(s, (0.64, 5.1), 1, hex(0x2F6FC0), k: 0.86)
            shoe(s, (-0.44, 5.16), -1, hex(0x2F6FC0), long: 0.76, k: 0.86)
            trousers(
                s, hex(0x3C8A5A), seat: Sketch.box(-0.74, 2.6, 1.42, 0.8, 0.2), near: [(-0.36, 3.1), (-0.4, 3.5), (-0.43, 3.88)],
                far: [(0.32, 3.1), (0.42, 3.5), (0.5, 3.84)], [0.38, 0.38, 0.38], knees: false)
        }
        p.clothes = { s, p in
            p.torso(s, (-0.18, -0.05)) { p.weave!(s) }
            s.line(Sketch.curve([(-0.32, 1.1), (0, 1.27), (0.32, 1.1)]), 1.1)
        }
        p.under = { s, _ in
            for (x, y) in [(-0.4, 0.44), (-0.26, 0.52), (-0.18, 0.42), (0.56, 0.44), (0.68, 0.52), (0.76, 0.42)] as [P] {
                s.fill(Sketch.oval(x, y, 0.028), hex(0xC4703A))
            }
        }
        p.mop = Sketch.shape(
            [(-0.78, 0.14), (-0.98, 0.0), (-1.06, -0.36), (-1.24, -0.56)], [(-1.24, -0.56), (-1.02, -0.72), (-0.98, -0.9), (-1.06, -1.12)],
            [(-1.06, -1.12), (-0.78, -1.1), (-0.56, -1.2), (-0.44, -1.44)], [(-0.44, -1.44), (-0.18, -1.26), (0.12, -1.3), (0.34, -1.54)],
            [(0.34, -1.54), (0.46, -1.26), (0.7, -1.16), (1.0, -1.24)], [(1.0, -1.24), (0.98, -0.94), (1.06, -0.62), (0.98, -0.3)],
            [(0.98, -0.3), (0.82, -0.52), (0.71, -0.82)], [(0.71, -0.82), (0.6, -0.73), (0.48, -0.68)],
            [(0.48, -0.68), (0.45, -0.8), (0.37, -0.91)], [(0.37, -0.91), (0.16, -0.75), (-0.1, -0.66)],
            [(-0.1, -0.66), (-0.13, -0.77), (-0.2, -0.86)], [(-0.2, -0.86), (-0.5, -0.62), (-0.68, -0.26), (-0.78, 0.14)])
        p.strands = { s, p in
            s.brush([(-0.78, -0.62), (-0.5, -0.92), (-0.12, -1.04)], 3.2, p.hair.mixed(with: .white, 0.38))
            s.brush([(0.2, -1.08), (0.42, -1.04), (0.6, -0.94)], 2.6, p.hair.mixed(with: .white, 0.38))
        }
        return p
    }()

    fileprivate static let girl: Person = {
        var p = child
        p.skin = hex(0xF1C08E)
        p.hair = hex(0x2A2233)
        p.lashes = true
        p.forehead = 0.35
        p.cloth = hex(0xFFF6E2)
        p.cuff = 2
        p.ease = .back
        p.sleeve = [0.26, 0.23, 0.19]
        p.weave = { s in for k in 0..<11 { s.fill(Sketch.box(-4, 1.24 + CGFloat(k) * 0.32, 8, 0.15), hex(0xF08A2C)) } }
        p.legs = { s, p in
            trousers(
                s, hex(0x7A5CC8), seat: Sketch.box(-0.8, 2.4, 1.54, 1.1, 0.25), near: [(-0.4, 3.2), (-0.42, 3.75), (-0.42, 4.36)],
                far: [(0.34, 3.2), (0.5, 3.75), (0.56, 4.3)], [0.4, 0.39, 0.3])
            for (x, y, way, long) in [(0.56, 5.0, 1, 1), (-0.42, 5.06, -1, 0.76)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                func q(_ p: [P]) -> [P] { p.map { (x + $0.0 * way * ($0.0 > 0.3 ? long : 1), y + $0.1) } }
                s.solid(
                    Sketch.shape(
                        q([(-0.3, -0.85), (0.3, -0.85)]), q([(0.3, -0.85), (0.3, -0.05), (0.62, 0.12), (0.86, 0.36), (0.84, 0.58)]),
                        q([(0.84, 0.58), (-0.36, 0.58)]), q([(-0.36, 0.58), (-0.34, 0.1), (-0.3, -0.85)])), hex(0xFFCB2E), 1.2
                ) { s.fill(Sketch.box(-3, y + 0.42, 6, 0.3), hex(0xE09A1C)) }
                s.solid(Sketch.box(x - 0.37, y - 0.93, 0.74, 0.17, 0.07), hex(0xFFCB2E), 1.1)
            }
        }
        p.clothes = { s, p in
            let i = hex(0x7A5CC8)
            p.torso(s, (-0.18, -0.05)) { p.weave!(s) }
            s.solid(
                Sketch.shape(
                    [(-0.44, 1.6), (0, 1.66), (0.42, 1.58)], [(0.42, 1.58), (0.48, 2.1), (0.76, 2.4), (0.74, 3.08)],
                    [(0.74, 3.08), (-0.8, 3.08)], [(-0.8, 3.08), (-0.8, 2.42), (-0.5, 2.12), (-0.44, 1.6)]), i, 1.25, light: (-0.2, 0),
                seam: Sketch.box(-0.775, 2.8, 1.49, 0.5))
            s.solid(
                Sketch.shape([(-0.26, 2.0), (0, 2.04), (0.26, 2.0)], [(0.26, 2.0), (0.24, 2.36), (0, 2.46), (-0.24, 2.38), (-0.26, 2.0)]),
                i.mixed(with: .white, 0.2), 1)
        }
        p.collar = { s, _ in
            let i = hex(0x7A5CC8)
            for e in [CGFloat(-1), 1] {
                s.solid(Sketch.poly([(e * 0.3 - 0.01, 1.74), (e * 0.5, 1.12), (e * 0.72, 1.24), (e * 0.48, 1.76)]), i, 1.1)
                s.shape(Sketch.oval(e * 0.38, 1.76, 0.085), hex(0xFFCB2E), 0.9)
            }
        }
        p.hairBehind = { s, p in
            for x in [CGFloat(-0.74), 0.74] {
                s.solid(Sketch.oval(x, -1.08, 0.42, 0.4), p.hair, 1.3) {
                    s.brush([(x - 0.24, -1.12), (x - 0.08, -1.3), (x + 0.14, -1.32)], 2.8, p.hair.mixed(with: .white, 0.32))
                }
            }
            s.solid(
                Sketch.blob([
                    (0, -1.14), (0.7, -0.98), (1.06, -0.4), (1.04, 0.3), (0.98, 0.8), (0.6, 0.94), (-0.6, 0.94), (-1.06, 0.78), (-1.1, 0.2),
                    (-1.06, -0.4), (-0.7, -0.98),
                ]), p.hair, 1.3)
        }
        p.ear = nil
        p.mop = Sketch.shape(
            [
                (-0.84, 0.8), (-1.08, 0.5), (-1.12, -0.1), (-1.02, -0.62), (-0.62, -1.04), (0, -1.18), (0.62, -1.04), (1.0, -0.62),
                (1.06, -0.1), (1.0, 0.3),
            ], [(1.0, 0.3), (0.87, -0.1), (0.86, -0.5)], [(0.86, -0.5), (0.5, -0.62), (0.1, -0.63), (-0.36, -0.56), (-0.72, -0.42)],
            [(-0.72, -0.42), (-0.8, 0.2), (-0.84, 0.8)])
        p.hairFront = { s, p in
            s.solid(p.mop, p.hair, 1.3) {
                s.brush([(-0.72, -0.56), (-0.36, -0.8), (0.1, -0.88)], 3.4, p.hair.mixed(with: .white, 0.32))
                s.brush([(0.36, -0.84), (0.52, -0.78), (0.64, -0.68)], 2.4, p.hair.mixed(with: .white, 0.32))
            }
            for (a, b) in [((-0.2, -0.82), (-0.27, -0.58)), ((0.34, -0.86), (0.34, -0.62))] as [(P, P)] {
                s.brush([a, Sketch.mix(a, b, 0.5), b], 1.3, hex(0x6B5F80))
            }
            for x in [CGFloat(-0.58), 0.56] { s.solid(Sketch.oval(x, -0.92, 0.2, 0.1), hex(0xEE5A8A), 1.1) }
        }
        return p
    }()

    fileprivate static let grandpa: Person = {
        var p = Person()
        p.skin = hex(0xF7C9A8)
        p.blush = hex(0xE8604F, 0.4)
        p.hair = hex(0xF7F4EC)
        p.browInk = hex(0xF7F4EC)
        p.bushy = true
        p.skull = [
            (0, -1.06), (0.52, -0.95), (0.86, -0.55), (0.88, -0.1), (0.95, 0.26), (0.92, 0.66), (0.62, 1.02), (0.14, 1.14), (-0.38, 1.04),
            (-0.82, 0.68), (-0.91, 0.1), (-0.89, -0.5), (-0.52, -0.95),
        ]
        p.middle = (0.2, 0.0)
        p.eye = (0.17, 0.2)
        p.apart = 0.35
        p.mouthAt = (0.24, 0.82)
        p.wide = 0.62
        p.ear = (-0.92, 0.12)
        p.chin = false
        p.forehead = 1
        p.nose = { _, _ in }
        p.shoulders = ((-0.94, 1.97), (0.86, 1.93))
        p.upper = 1.2
        p.lower = 1.12
        p.sleeve = [0.36, 0.32, 0.27]
        p.palm = 0.84
        p.cloth = hex(0x5F9A4E)
        p.trim = hex(0x4A7F3C)
        p.hips = ((-1.2, 3.62), (1.16, 3.56))
        p.lap = (0.1, 3.2)
        p.ease = .back
        p.chest = Sketch.shape(
            [(-0.4, 1.34), (-0.7, 1.44), (-1.04, 1.62), (-1.2, 2.0), (-1.3, 2.8), (-1.34, 3.5), (-1.16, 4.1)],
            [(-1.16, 4.1), (-0.3, 4.32), (0.5, 4.32), (1.12, 4.06)],
            [(1.12, 4.06), (1.36, 3.5), (1.32, 2.8), (1.1, 2.0), (0.96, 1.58), (0.68, 1.42), (0.4, 1.34)],
            [(0.4, 1.34), (0.02, 1.48), (-0.4, 1.34)])
        p.legs = { s, p in
            shoe(s, (0.74, 6.34), 1, hex(0xA9343C), sole: hex(0x5A2630), long: 0.95, laces: false)
            shoe(s, (-0.6, 6.4), -1, hex(0xA9343C), sole: hex(0x5A2630), long: 0.78, laces: false)
            trousers(
                s, hex(0x8A5F3C), seat: Sketch.box(-1.08, 3.7, 2.12, 1.0, 0.35), near: [(-0.52, 4.3), (-0.6, 5.3), (-0.6, 6.3)],
                far: [(0.5, 4.3), (0.66, 5.25), (0.72, 6.24)], [0.56, 0.46, 0.4])
        }
        p.clothes = { s, p in
            p.torso(s, (-0.26, -0.08)) {
                s.shape(Sketch.poly([(-0.5, 1.2), (0.52, 1.2), (0.1, 3.0)]), hex(0xFFF6E2), 1.1)
                s.line(Sketch.curve([(0.1, 3.0), (0.16, 3.6), (0.12, 4.4)]), 1.1)
                for k in 0..<3 { s.shape(Sketch.oval(0.32, 3.12 + CGFloat(k) * 0.42, 0.075), hex(0xF2C14E), 0.8) }
                for x in [CGFloat(-1.02), 0.54] { s.line(Sketch.curve([(x, 3.5), (x + 0.24, 3.55), (x + 0.5, 3.5)]), 1.1) }
                for k in 0..<13 {
                    let x = -1.3 + CGFloat(k) * 0.21
                    s.line(Sketch.curve([(x, 4.0), (x, 4.5)]), 0.7, hex(0x3C6B30))
                }
            }
            for e in [CGFloat(-1), 1] { s.solid(Sketch.poly([(e * 0.4, 1.2), (e * 0.46, 1.62), (e * 0.1, 1.56)]), hex(0xFFF6E2), 1) }
            for e in [CGFloat(-1), 1] {
                s.solid(
                    Sketch.shape([(e * 0.04 + 0.02, 1.66), (e * 0.3 + 0.02, 1.5), (e * 0.36 + 0.02, 1.84), (e * 0.04 + 0.02, 1.72)]),
                    hex(0xE8482F), 1.05, light: (-0.05, -0.06))
            }
            s.shape(Sketch.box(-0.06, 1.6, 0.17, 0.18, 0.05), hex(0xE8482F), 1)
        }
        p.hairBehind = { s, p in
            s.solid(Sketch.puffs([(0.8, -0.56), (1.0, -0.38), (1.02, -0.12), (0.92, 0.1), (0.7, 0.1)], 0.3), p.hair, 1.2)
            s.solid(
                Sketch.puffs(
                    [(-0.7, -0.62), (-0.98, -0.56), (-1.2, -0.28), (-1.22, 0.06), (-1.1, 0.36), (-0.84, 0.46), (-0.6, 0.2)], -0.3), p.hair,
                1.3)
        }
        p.under = { s, _ in
            s.brush([(-0.62, -0.5), (-0.38, -0.82), (0.0, -0.94)], 3.4, hex(0xFFFFFF, 0.55))
            s.brush([(-0.5, 0.26), (-0.56, 0.36), (-0.52, 0.46)], 0.9)
            s.brush([(-0.1, -0.66), (0.2, -0.7), (0.46, -0.65)], 0.9, hex(0xC98B6A))
        }
        p.over = { s, p, x in
            glasses(s, p, 0.3, hex(0x35262B))
            let nose = Sketch.blob([(0.3, 0.16), (0.5, 0.2), (0.62, 0.36), (0.54, 0.52), (0.32, 0.54), (0.18, 0.42), (0.2, 0.26)])
            // Its ends hang when he is sad.
            let d: CGFloat = x.mouth == .frown ? 0.2 : x.mouth == .grin ? -0.05 : 0
            s.solid(
                Sketch.shape(
                    [(0.28, 0.5), (0.02, 0.46), (-0.26, 0.62 + d * 0.5), (-0.48, 0.58 + d)],
                    [(-0.48, 0.58 + d), (-0.34, 0.84 + d * 0.5), (0.0, 0.84), (0.26, 0.7)],
                    [(0.26, 0.7), (0.5, 0.82), (0.76, 0.8 + d * 0.5), (0.9, 0.52 + d)],
                    [(0.9, 0.52 + d), (0.72, 0.58 + d * 0.5), (0.52, 0.46), (0.28, 0.5)]), p.hair, 1.2, light: (-0.04, -0.1))
            s.solid(nose, p.skin.mixed(with: hex(0xF08A78), 0.35), 1.15, light: (-0.08, -0.08))
            s.brush([(0.3, 0.26), (0.38, 0.22), (0.46, 0.26)], 1.6, hex(0xFFFFFF, 0.6))
        }
        return p
    }()

    fileprivate static let grandma: Person = {
        var p = Person()
        p.skin = hex(0xD79E70)
        p.blush = hex(0xE0503F, 0.34)
        p.hair = hex(0xC8C4D4)
        p.browInk = hex(0x8F8AA0)
        p.brow = 0.8
        p.skull = [
            (0, -1), (0.53, -0.88), (0.87, -0.46), (0.89, -0.04), (0.93, 0.3), (0.84, 0.68), (0.5, 0.96), (0.12, 1.03), (-0.34, 0.94),
            (-0.76, 0.62), (-0.91, 0.14), (-0.9, -0.42), (-0.54, -0.88),
        ]
        p.middle = (0.2, 0.02)
        p.eye = (0.17, 0.2)
        p.apart = 0.35
        p.mouthAt = (0.22, 0.66)
        p.wide = 0.86
        p.ear = (-0.9, 0.16)
        p.nose = { s, p in
            s.solid(
                Sketch.blob([(0.32, 0.2), (0.44, 0.28), (0.48, 0.42), (0.36, 0.48), (0.22, 0.44), (0.22, 0.32)]),
                p.skin.mixed(with: hex(0xE8705A), 0.22), 1.05, light: (-0.06, -0.06))
        }
        p.shoulders = ((-0.8, 1.9), (0.72, 1.86))
        p.upper = 1.12
        p.lower = 1.04
        p.sleeve = [0.32, 0.31, 0.26]
        p.forehead = 0.6
        p.palm = 0.74
        p.cloth = hex(0x2FA39A)
        p.trim = hex(0x237F79)
        p.hips = ((-1.04, 3.3), (0.98, 3.26))
        p.lap = (0.06, 3.06)
        p.root = 3.9
        p.ease = .clasped
        p.chest = Sketch.shape(
            [(-0.34, 1.3), (-0.6, 1.42), (-0.88, 1.58), (-1.02, 1.94), (-1.02, 2.7), (-1.08, 3.4), (-1.16, 3.92)],
            [(-1.16, 3.92), (-0.4, 4.1), (0.4, 4.1), (1.08, 3.88)],
            [(1.08, 3.88), (1.02, 3.4), (0.96, 2.7), (0.94, 1.92), (0.8, 1.54), (0.56, 1.4), (0.34, 1.3)],
            [(0.34, 1.3), (0, 1.42), (-0.34, 1.3)])
        p.legs = { s, p in
            for (x, y) in [(0.52, 6.1), (-0.46, 6.16)] as [P] { s.solid(Sketch.box(x - 0.19, y - 0.7, 0.38, 0.9), hex(0xB98A66), 1.1) }
            shoe(s, (0.54, 6.3), 1, hex(0x6A2C4E), sole: hex(0x3C1A30), long: 0.86, k: 0.86, laces: false)
            shoe(s, (-0.46, 6.36), -1, hex(0x6A2C4E), sole: hex(0x3C1A30), long: 0.7, k: 0.86, laces: false)
        }
        p.clothes = { s, p in
            let dress = Sketch.shape(
                [(-0.98, 3.2), (-1.16, 4.3), (-1.32, 5.5)], [(-1.32, 5.5), (-0.7, 5.74), (0.1, 5.8), (0.8, 5.68), (1.24, 5.44)],
                [(1.24, 5.44), (1.1, 4.3), (0.92, 3.2)])
            let pattern = {
                for r in 0..<14 {
                    for c in 0..<8 {
                        s.fill(
                            Sketch.oval(-1.5 + CGFloat(c) * 0.42 + (r % 2 == 0 ? 0 : 0.21), 1.5 + CGFloat(r) * 0.32, 0.06), hex(0xFFD8E4))
                    }
                }
            }
            s.solid(dress, hex(0xB4386F), 1.25, light: (-0.26, -0.05)) {
                pattern()
                s.brush([(-0.3, 4.2), (-0.36, 4.9), (-0.5, 5.6)], 1.1)
                s.brush([(0.42, 4.3), (0.5, 4.9), (0.62, 5.5)], 1.1)
            }
            p.torso(s, (-0.24, -0.06)) {
                let front = Sketch.shape(
                    [(-0.44, 1.1), (-0.3, 2.2), (-0.36, 4.3)], [(-0.36, 4.3), (0.42, 4.3)], [(0.42, 4.3), (0.36, 2.2), (0.46, 1.1)])
                s.solid(front, hex(0xB4386F), 1.15, light: (0.12, 0), pattern)
            }
            for k in 0..<7 {
                let a = CGFloat.pi * (0.1 + CGFloat(k) * 0.133)
                s.shape(Sketch.oval(0.02 + cos(a) * 0.4, 1.24 + sin(a) * 0.42, 0.075), hex(0xFFF9EC), 0.8)
            }
        }
        p.hairBehind = { s, p in
            s.solid(Sketch.oval(-0.34, -1.3, 0.5, 0.44), p.hair, 1.3) {
                s.brush([(-0.62, -1.2), (-0.36, -1.54), (-0.04, -1.3), (-0.3, -1.14), (-0.42, -1.3)], 1.3)
            }
            s.solid(
                Sketch.blob([(0, -1.14), (0.7, -0.96), (1.0, -0.4), (0.94, 0.1), (0, 0.4), (-0.96, 0.24), (-1.06, -0.3), (-0.72, -0.94)]),
                p.hair, 1.3)
        }
        p.mop = Sketch.shape(
            [
                (-0.78, 0.06), (-1.0, -0.14), (-1.04, -0.56), (-0.74, -0.98), (-0.1, -1.2), (0.56, -1.06), (0.94, -0.66), (0.99, -0.26),
                (0.9, -0.02),
            ], [(0.9, -0.02), (0.84, -0.36), (0.62, -0.62), (0.32, -0.8)],
            [(0.32, -0.8), (-0.1, -0.7), (-0.52, -0.48), (-0.72, -0.16), (-0.78, 0.06)])
        p.strands = { s, p in
            s.brush([(-0.8, -0.4), (-0.5, -0.8), (0.0, -0.98)], 3.2, .white.with(alpha: 0.7))
            s.brush([(0.28, -0.82), (-0.2, -0.92), (-0.66, -0.68), (-0.9, -0.24)], 1.1)
            s.brush([(0.36, -0.86), (0.66, -0.74), (0.86, -0.44)], 1.1)
        }
        p.over = { s, p, _ in
            glasses(s, p, 0.29, hex(0xC23B5E))
            s.shape(Sketch.oval(-0.94, 0.48, 0.09), hex(0xFFF9EC), 0.9)
        }
        return p
    }()

    fileprivate static let hero: Person = {
        var p = Person()
        let suit = hex(0x5C41B8)
        let gold = hex(0xFFC52E)
        let red = hex(0xEE4E3A)
        p.skin = hex(0xC68655)
        p.blush = hex(0xD8432F, 0.2)
        p.hair = hex(0x2A2140)
        p.brow = 1.15
        p.middle.1 = -0.06
        p.skull = [
            (0, -1), (0.53, -0.89), (0.87, -0.5), (0.89, -0.12), (0.93, 0.22), (0.89, 0.62), (0.64, 0.98), (0.3, 1.13), (-0.08, 1.1),
            (-0.48, 0.92), (-0.82, 0.56), (-0.9, 0.02), (-0.89, -0.48), (-0.53, -0.89),
        ]
        p.shoulders = ((-1.08, 1.94), (0.98, 1.91))
        p.forehead = 0.5
        p.upper = 1.32
        p.lower = 1.2
        p.sleeve = [0.4, 0.34, 0.27]
        p.bare = [0.26, 0.26, 0.2]
        p.cuff = 1.5
        p.palm = 0.9
        p.cloth = suit
        p.glove = red
        p.trim = gold
        p.hips = ((-0.92, 3.62), (0.84, 3.58))
        p.root = 4.0
        p.ease = .proud
        p.chest = Sketch.shape(
            [(-0.4, 1.34), (-0.8, 1.42), (-1.2, 1.56), (-1.34, 1.92), (-1.14, 2.6), (-0.84, 3.3), (-0.84, 3.9)],
            [(-0.84, 3.9), (0, 4.04), (0.78, 3.88)],
            [(0.78, 3.88), (0.78, 3.3), (1.02, 2.6), (1.22, 1.9), (1.08, 1.52), (0.76, 1.4), (0.4, 1.34)],
            [(0.4, 1.34), (0, 1.48), (-0.4, 1.34)])
        p.behind = { s, p, x in
            let cape = Sketch.shape(
                [(-0.8, 1.42), (-1.36, 2.3), (-1.7, 3.6), (-2.3, 5.1), (-2.86, 5.9)],
                [(-2.86, 5.9), (-2.2, 5.86), (-1.8, 6.14), (-1.2, 6.06), (-0.7, 6.4), (0.0, 6.2), (0.62, 6.42), (1.3, 6.16)],
                [(1.3, 6.16), (1.42, 4.6), (1.22, 2.8), (0.8, 1.42)])
            s.solid(cape, gold, 1.3) {
                for l in [
                    [(-0.9, 2.2), (-1.3, 4.0), (-1.84, 6.1)], [(-0.4, 3.6), (-0.6, 5.0), (-0.72, 6.3)],
                    [(0.7, 3.8), (0.84, 5.2), (0.64, 6.3)],
                ] as [[P]] { s.brush(l, 1.4) }
                s.fade(cape, hex(0xE8752A, 0), hex(0xE8752A, 0.8), (-1.6, 3.0), (0.4, 4.4))
            }
        }
        p.legs = { s, p in
            let near: [P] = [(-0.42, 4.2), (-0.6, 5.5), (-0.68, 6.9)]
            let far: [P] = [(0.38, 4.2), (0.7, 5.45), (0.92, 6.84)]
            trousers(s, suit, seat: Sketch.box(-0.86, 3.5, 1.66, 1.05, 0.3), near: near, far: far, [0.47, 0.37, 0.29])
            for (l, way, long) in [(far, 1, 1), (near, -1, 0.8)] as [([P], CGFloat, CGFloat)] {
                let top = Sketch.mix(l[1], l[2], 0.36)
                shoe(
                    s, l[2], way, red, sole: hex(0xA52A2C), long: long, laces: false,
                    shaft: Sketch.band(top, (l[2].0, l[2].1 + 0.06), 0.42, 0.33))
                s.solid(Sketch.band(top, Sketch.mix(l[1], l[2], 0.5), 0.45, 0.42), gold, 1.1)
            }
        }
        p.clothes = { s, p in
            p.torso(s, (-0.24, -0.05)) {
                for e in [CGFloat(-1), 1] {
                    s.fill(Sketch.blob([(e * 1.3, 2.3), (e * 0.72, 2.8), (e * 0.52, 3.4), (e * 0.6, 4.2), (e * 1.4, 4.2)]), hex(0x3E2A8C))
                }
                s.brush([(-0.86, 2.62), (-0.62, 2.88), (-0.34, 2.96)], 1)
                s.brush([(0.78, 2.6), (0.56, 2.86), (0.3, 2.94)], 1)
            }
            s.solid(Sketch.band((-0.02, 3.6), (-0.02, 3.84), 0.86), gold, 1.15)
            s.solid(Sketch.oval(-0.02, 3.86, 0.24, 0.2), hex(0xFFF3C4), 1.1)
            let star = Sketch.poly(
                (0..<18).map {
                    let a = CGFloat($0) / 18 * 2 * .pi - .pi / 2
                    let r: CGFloat = $0 % 2 == 0 ? ($0 % 4 == 0 ? 0.6 : 0.52) : 0.38
                    return (-0.02 + cos(a) * r * 1.0, 2.56 + sin(a) * r * 0.92)
                })
            s.shape(star, hex(0xFFF3C4), 1.15)
            s.fill(Sketch.poly([(-0.13, 2.22), (0.1, 2.22), (0.04, 2.64), (-0.07, 2.64)]), red)
            s.fill(Sketch.oval(-0.015, 2.78, 0.085), red)
        }
        p.collar = { s, _ in
            s.solid(
                Sketch.shape(
                    [(-0.44, 1.2), (-0.86, 1.4), (-1.12, 1.62)], [(-1.12, 1.62), (-0.6, 1.74), (-0.02, 1.98)],
                    [(-0.02, 1.98), (0.54, 1.7), (1.02, 1.58)], [(1.02, 1.58), (0.8, 1.38), (0.44, 1.2), (0, 1.44), (-0.44, 1.2)]), gold,
                1.2)
            s.shape(Sketch.oval(-0.02, 1.72, 0.17), red, 1.1)
        }
        p.under = { s, _ in
            s.shape(
                Sketch.shape(
                    [(-1.1, -0.34), (-0.6, -0.5), (-0.16, -0.5), (0.2, -0.36), (0.56, -0.5), (1.1, -0.42)],
                    [(1.1, -0.42), (1.1, 0.12), (0.8, 0.3), (0.5, 0.28), (0.3, 0.1)], [(0.3, 0.1), (0.2, 0.04), (0.1, 0.1)],
                    [(0.1, 0.1), (-0.12, 0.3), (-0.5, 0.32), (-1.1, 0.08)], [(-1.1, 0.08), (-1.1, -0.34)]), red, 1.15)
        }
        p.mop = Sketch.shape(
            [(-0.76, 0.06), (-0.98, -0.1), (-1.08, -0.48)], [(-1.08, -0.48), (-1.38, -0.62), (-1.6, -0.54)],
            [(-1.6, -0.54), (-1.42, -0.86), (-1.16, -1.0)], [(-1.16, -1.0), (-1.3, -1.18), (-1.52, -1.24)],
            [(-1.52, -1.24), (-1.1, -1.42), (-0.7, -1.34)], [(-0.7, -1.34), (-0.8, -1.5), (-0.96, -1.6)],
            [(-0.96, -1.6), (-0.3, -1.66), (0.4, -1.5), (0.88, -1.18), (1.0, -0.84)], [(1.0, -0.84), (0.6, -0.95), (0.24, -0.94)],
            [(0.24, -0.94), (-0.14, -0.86), (-0.44, -0.66)], [(-0.44, -0.66), (-0.4, -0.78), (-0.42, -0.88)],
            [(-0.42, -0.88), (-0.62, -0.62), (-0.72, -0.28), (-0.76, 0.06)])
        p.strands = { s, p in
            s.brush([(-0.86, -0.8), (-0.4, -1.16), (0.16, -1.26)], 3.4, hex(0x7F6FC0))
            s.brush([(0.36, -1.18), (0.6, -1.08), (0.76, -0.98)], 2.6, hex(0x7F6FC0))
            s.brush([(0.26, -0.9), (-0.3, -1.04), (-0.86, -0.92)], 1.2)
        }
        return p
    }()

    fileprivate static let baby: Person = {
        var p = Person.child
        let suit = hex(0xFFD04A)
        p.skin = hex(0xB87B52)
        p.blush = hex(0xE0503F, 0.34)
        p.hair = hex(0x2E2026)
        p.browInk = hex(0x5C3524)
        p.brow = 0.65
        p.tooth = true
        p.wide = 0.82
        p.skull = [
            (0, -0.96), (0.58, -0.84), (0.96, -0.38), (1.04, 0.1), (1.02, 0.46), (0.72, 0.8), (0.16, 0.92), (-0.42, 0.84), (-0.9, 0.54),
            (-1.04, 0.12), (-0.97, -0.38), (-0.57, -0.84),
        ]
        p.middle = (0.17, 0.12)
        p.eye = (0.24, 0.3)
        p.apart = 0.39
        p.mouthAt = (0.17, 0.62)
        p.ear = (-1.02, 0.18)
        p.nose = { s, _ in s.line(Sketch.curve([(0.14, 0.36), (0.22, 0.41), (0.3, 0.35)]), 1.2) }
        p.ease = .sit
        p.shoulders = ((-0.72, 1.36), (0.64, 1.33))
        p.upper = 0.62
        p.lower = 0.58
        p.sleeve = [0.27, 0.27, 0.22]
        p.palm = 0.56
        p.cloth = suit
        p.trim = .white
        p.cuff = 2
        p.hips = ((-0.86, 2.0), (0.8, 2.0))
        p.lap = (0.05, 1.96)
        p.root = 2.7
        p.throat = (0.28, 1.12)
        p.chest = Sketch.shape(
            [(-0.28, 0.86), (-0.56, 0.98), (-0.84, 1.14), (-0.96, 1.8), (-1.02, 2.36), (-0.82, 2.8)],
            [(-0.82, 2.8), (0, 2.94), (0.78, 2.78)], [(0.78, 2.78), (0.98, 2.34), (0.9, 1.8), (0.78, 1.12), (0.5, 0.96), (0.28, 0.86)],
            [(0.28, 0.86), (0, 0.95), (-0.28, 0.86)])
        p.clothes = { s, p in
            p.torso(s, (-0.2, -0.08))
            for (hip, foot, e) in [((0.5, 2.44), (1.0, 2.6), 1), ((-0.54, 2.46), (-1.04, 2.62), -1)] as [(P, P, CGFloat)] {
                s.solid(Sketch.bone(hip, foot, 0.4, 0.33), suit, 1.25, joins: Sketch.oval(hip.0 - e * 0.1, hip.1, 0.42, 0.34))
                s.at(foot.0 + e * 0.2, foot.1 - 0.1, turn: e * 0.24) { s in
                    s.solid(
                        Sketch.blob([
                            (0, -0.44), (0.27, -0.3), (0.3, 0.06), (0.2, 0.4), (-0.04, 0.46), (-0.26, 0.32), (-0.3, -0.06), (-0.22, -0.34),
                        ]), hex(0xFFE9A6), 1.25, light: (-0.08, -0.08))
                }
            }
        }
        p.collar = { s, _ in
            s.solid(
                Sketch.shape(
                    [(-0.38, 0.96), (-0.48, 1.38), (-0.26, 1.76), (0.02, 1.82), (0.3, 1.74), (0.5, 1.36), (0.4, 0.96)],
                    [(0.4, 0.96), (0, 1.12), (-0.38, 0.96)]), .white, 1.15, light: (-0.1, -0.08))
            s.at(0.02, 1.46, 0.2) { s in
                s.shape(
                    Sketch.poly(
                        (0..<10).map {
                            let a = CGFloat($0) / 10 * 2 * .pi - .pi / 2
                            let r: CGFloat = $0 % 2 == 0 ? 1 : 0.5
                            return (cos(a) * r, sin(a) * r)
                        }), hex(0xEE5A44), 0.9)
            }
        }
        p.hairFront = { s, p in
            let curl = Sketch.tube([(-0.16, -0.92), (-0.2, -1.2), (0.06, -1.36), (0.26, -1.2), (0.14, -1.06), (0.04, -1.14)], 0.13)
            s.shape(curl, p.hair, 1.1)
        }
        return p
    }()

    /// Round glasses, with an arm to the ear.
    fileprivate static func glasses(_ s: Sketch, _ p: Person, _ r: CGFloat, _ i: Ink) {
        let (x, y) = p.middle
        let a = p.apart
        for (cx, q) in [(x - a, r), (x + a, r * 0.94)] {
            s.line(Sketch.oval(cx, y, q, q * 1.04), 1.5, i)
            s.brush(
                [(cx - q * 0.72, y - q * 0.1), (cx - q * 0.55, y - q * 0.55), (cx - q * 0.12, y - q * 0.76)], 1.3, .white.with(alpha: 0.85))
        }
        s.line(Sketch.curve([(x - a + r, y - 0.04), (x, y - 0.1), (x + a - r * 0.94, y - 0.04)]), 1.4, i)
        s.line(Sketch.curve([(x - a - r, y - 0.05), (-0.88, y - 0.02)]), 1.4, i)
    }
}

// MARK: Animals and the robot

/// The dog, sitting. One unit is half the width of its head; the middle of the head is at 0, 0.
private struct Dog {
    let m: Player.Mood, x: Mimic
    init(_ m: Player.Mood) {
        self.m = m
        x = Mimic(m)
    }
    private let fur = hex(0xE79C4A), cream = hex(0xFFF1DC), dark = hex(0x8C4C2C), collar = hex(0x2F6FC0)

    private var nod: CGAffineTransform {
        let (turn, drop): (CGFloat, CGFloat) =
            switch m {
            case .calm: (0.03, 0)
            case .happy: (-0.06, -0.04)
            case .shouting: (-0.22, -0.06)
            case .surprised: (-0.03, -0.08)
            case .sad: (0.12, 0.14)
            case .thinking: (0.3, 0.02)
            case .sleepy: (0.14, 0.2)
            }
        return CGAffineTransform(translationX: 0, y: 0.8 + drop).rotated(by: turn).translatedBy(x: 0, y: -0.8)
    }
    private var lip: P { (0.18, m == .shouting ? 0.68 : m == .happy || m == .surprised ? 0.64 : 0.52) }
    var features: (CGRect, CGPoint) {
        let c = CGPoint(x: 0.06, y: 0.08).applying(nod)
        return (CGRect(x: c.x - 0.95, y: c.y - 0.95, width: 1.9, height: 1.96), CGPoint(x: lip.0, y: lip.1).applying(nod))
    }

    func sitting(_ s: Sketch) {
        let up = m == .happy || m == .surprised || m == .shouting
        let tail =
            up
            ? Sketch.tube([(-0.9, 2.9), (-1.6, 2.7), (-1.92, 2.0), (-1.6, 1.36)], 0.36)
            : m == .sad
                ? Sketch.tube([(-0.9, 2.96), (-1.5, 3.06), (-2.0, 3.02)], 0.34)
                : Sketch.tube([(-0.9, 2.9), (-1.62, 2.9), (-1.98, 2.4), (-1.8, 1.96)], 0.36)
        let body = Sketch.blob([
            (-0.44, 0.5), (-0.74, 1.2), (-1.04, 2.0), (-1.2, 2.8), (-0.9, 3.2), (0, 3.24), (0.66, 3.16), (0.82, 2.4), (0.8, 1.4),
            (0.5, 0.5),
        ])
        s.solid(body, fur, 1.35, light: (-0.2, -0.06)) {
            s.fill(Sketch.blob([(0.08, 0.7), (0.56, 0.9), (0.7, 1.4), (0.5, 1.86), (0.2, 2.06), (-0.08, 1.8), (-0.16, 1.3)]), cream)
            s.fill(Sketch.blob([(-0.7, 1.1), (-0.3, 1.5), (-0.5, 2.1), (-1.1, 2.0), (-1.2, 1.4)]), dark)
        }
        // The tail grows out of the hind leg.
        s.solid(
            Sketch.blob([(-1.18, 2.5), (-0.8, 2.12), (-0.42, 2.3), (-0.26, 2.78), (-0.4, 3.16), (-1.1, 3.2), (-1.32, 2.94)]).union(tail),
            fur, 1.3
        ) {
            s.fill(
                m == .sad
                    ? Sketch.oval(-2.1, 3.0, 0.34, 0.4) : up ? Sketch.oval(-1.56, 1.26, 0.5, 0.42) : Sketch.oval(-1.76, 1.84, 0.5, 0.42),
                cream)
        }
        paw(s, -0.62, 3.14, 0.42)
        // The front legs belong to the body: a line where the near one begins, and the dark between the two.
        s.fill(
            Sketch.shape(
                [(-0.4, 2.2), (-0.35, 2.7), (-0.28, 3.2)], [(-0.28, 3.2), (0.13, 3.2)], [(0.13, 3.2), (0.12, 2.7), (0.18, 2.26)]), fur)
        s.fill(Sketch.shape([(0.18, 2.26), (0.12, 2.7), (0.13, 3.2)], [(0.13, 3.2), (-0.03, 3.2), (0.0, 2.7), (0.18, 2.26)]), Sketch.dim)
        s.fill(
            Sketch.shape([(0.18, 2.26), (0.31, 2.7), (0.35, 3.2)], [(0.35, 3.2), (0.13, 3.2)], [(0.13, 3.2), (0.12, 2.7), (0.18, 2.26)]),
            dark)
        s.brush([(-0.42, 2.12), (-0.36, 2.66), (-0.27, 3.3)], 1.6)
        s.brush([(0.18, 2.2), (0.12, 2.7), (0.13, 3.3)], 1.5)
        s.brush([(0.18, 2.2), (0.31, 2.7), (0.35, 3.3)], 1.5)
        paw(s, 0.58, 3.12)
        paw(s, -0.02, 3.16)
        s.solid(Sketch.blob([(-0.62, 0.62), (0, 0.88), (0.66, 0.62), (0.68, 0.92), (0.04, 1.22), (-0.68, 0.92)]), collar, 1.15)
        s.solid(Sketch.oval(0.12, 1.3, 0.18), hex(0xFFC52E), 1.1, light: (-0.06, -0.06))
        s.c.saveGState()
        s.c.concatenate(nod)
        head(s)
        s.c.restoreGState()
    }
    private func paw(_ s: Sketch, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat = 0.32) {
        s.solid(
            Sketch.blob([
                (x - r, y + 0.12), (x - r * 0.7, y - 0.12), (x, y - 0.18), (x + r * 0.8, y - 0.1), (x + r, y + 0.12), (x, y + 0.17),
            ]), cream, 1.15, light: (-0.05, -0.06))
        for e in [CGFloat(-0.25), 0.3] { s.brush([(x + r * e, y - 0.02), (x + r * e + 0.02, y + 0.06), (x + r * e, y + 0.13)], 0.9) }
    }

    private func head(_ s: Sketch) {
        let lift: CGFloat =
            switch m {
            case .surprised: 1.0
            case .shouting: 0.4
            case .happy: 0.5
            case .sad: -0.22
            default: 0
            }
        func ear(_ e: CGFloat, _ lift: CGFloat) {
            s.at(e * 0.62 + 0.02, -0.7, turn: -e * lift) { s in
                s.solid(
                    Sketch.blob([
                        (e * -0.14, -0.1), (e * 0.24, -0.2), (e * 0.6, 0.16), (e * 0.78, 0.74), (e * 0.62, 1.12), (e * 0.36, 0.98),
                        (e * 0.2, 0.5),
                    ]), dark, 1.3)
            }
        }
        ear(1, m == .thinking ? 0.9 : lift)
        let all = Sketch.blob([
            (0, -0.88), (0.5, -0.8), (0.84, -0.42), (0.88, 0.04), (0.78, 0.4), (0.6, 0.72), (0.14, 0.92), (-0.4, 0.76), (-0.74, 0.44),
            (-0.9, 0.04), (-0.86, -0.42), (-0.5, -0.8),
        ])
        let deep = hex(0x6B1D2C)
        let pink = hex(0xF07F86)
        s.solid(all, fur, 1.35, light: (-0.12, -0.09)) {
            s.fill(Sketch.blob([(-1.0, -0.5), (-0.6, -1.0), (-0.1, -1.05), (0.08, -0.6), (0.02, 0.0), (-0.36, 0.26), (-1.0, 0.2)]), dark)
            s.fill(
                Sketch.blob([
                    (0.12, -1.0), (0.24, -0.4), (0.34, 0.0), (0.72, 0.3), (0.72, 0.8), (0.14, 1.0), (-0.44, 0.8), (-0.42, 0.34),
                    (-0.02, 0.06), (0.02, -0.4),
                ]), cream)
        }
        ear(-1, lift)
        if m == .happy || m == .shouting {
            // The open jaw goes over the chin, the lip over the jaw.
            let far: CGFloat = m == .shouting ? 1.1 : 0.96
            let jaw = Sketch.shape(
                [(-0.26, 0.5), (0.18, 0.58), (0.6, 0.46)],
                [(0.6, 0.46), (0.54, far - 0.14), (0.18, far), (-0.16, far - 0.12), (-0.26, 0.5)])
            s.fill(jaw, deep)
            s.clip(jaw) {
                s.fill(Sketch.oval(0.2, far, 0.3, 0.26), pink)
                if m == .shouting {
                    for e in [CGFloat(-0.12), 0.46] { s.fill(Sketch.poly([(e - 0.07, 0.4), (e + 0.07, 0.4), (e, 0.7)]), .white) }
                }
            }
            s.line(jaw, 1.25)
            if m == .happy {
                let t = Sketch.bone((0.24, 0.78), (0.28, 1.08), 0.15, 0.16)
                s.solid(t, pink, 1.1, light: (-0.06, -0.04))
                s.brush([(0.25, 0.8), (0.27, 0.94), (0.28, 1.08)], 0.9)
            }
        } else if m == .surprised {
            let o = Sketch.oval(0.18, 0.66, 0.12, 0.14)
            s.fill(o, deep)
            s.line(o, 1.2)
        } else if m == .sad {
            s.line(Sketch.curve([(-0.1, 0.66), (0.04, 0.54), (0.18, 0.5), (0.32, 0.54), (0.44, 0.64)]), 1.35)
        } else if m == .sleepy {
            s.line(Sketch.curve([(-0.06, 0.52), (0.08, 0.58), (0.18, 0.5), (0.28, 0.58), (0.42, 0.5)]), 1.3)
        } else {
            s.line(Sketch.curve([(-0.2, 0.44), (-0.02, 0.58), (0.18, 0.46), (0.36, 0.58), (0.54, 0.4)]), 1.35)
        }
        if m != .surprised { s.brush([(0.18, 0.24), (0.18, 0.36), (0.18, 0.5)], 1.2) }
        s.shape(Sketch.blob([(-0.04, 0.12), (0.18, 0.05), (0.4, 0.12), (0.36, 0.26), (0.18, 0.36), (0.0, 0.26)]), .black, 1)
        s.fill(Sketch.oval(0.12, 0.14, 0.07, 0.035), .white.with(alpha: 0.85))
        for e in [CGFloat(-1), 1] { eye(s, e) }
        if m == .sad {
            let a: P = (-0.36, 0.26)
            s.shape(
                Sketch.shape([(a.0, a.1 - 0.12), (a.0 + 0.11, a.1 + 0.08), (a.0, a.1 + 0.18), (a.0 - 0.11, a.1 + 0.08), (a.0, a.1 - 0.12)]),
                hex(0x8AD8F6), 0.9)
        }
    }

    private func eye(_ s: Sketch, _ e: CGFloat) {
        let ex = 0.13 + e * 0.38
        let ey: CGFloat = -0.2
        let rx = (e < 0 ? 0.22 : 0.2) * (0.55 + x.open * 0.45)
        let ry = 0.26 * x.open
        let back = e < 0 ? dark : fur
        let lift = e < 0 ? x.lift.0 : x.lift.1
        let tilt = e < 0 ? x.tilt.0 : x.tilt.1
        let y = ey - 0.36 - lift * 0.6
        if x.shut {
            s.line(
                Sketch.curve([(ex - rx, ey + 0.03), (ex - rx * 0.4, ey + 0.14), (ex + rx * 0.4, ey + 0.14), (ex + rx, ey + 0.03)]), 1.7,
                e < 0 ? hex(0x2A1410) : .black)
        } else {
            let top = ey - ry + x.lid * ry * 2
            let d = x.slope * 0.14 * e
            let y = ey + ry * (1 - x.cheek)
            var all = Sketch.oval(ex, ey, rx, ry)
            if x.cheek > 0 {
                all = all.subtracting(
                    Sketch.shape(
                        [(ex - 0.5, y + 0.24), (ex, y - 0.06), (ex + 0.5, y + 0.24)],
                        [(ex + 0.5, y + 0.24), (ex, y + 1), (ex - 0.5, y + 0.24)]))
            }
            s.fill(all, .white)
            s.clip(all) {
                let px = ex + x.gaze.0 * rx * 0.36
                let py = ey + x.gaze.1 * ry * 0.34
                let r = 0.155 * x.pupil
                s.fill(Sketch.oval(px, py, r, r * 1.2), hex(0x3A1D14))
                s.fill(Sketch.oval(px - r * 0.3, py - r * 0.45, r * 0.38), .white)
                if x.lid > 0 {
                    s.fill(Sketch.poly([(ex - 1, ey - 1), (ex + 1, ey - 1), (ex + 1, top + d / rx), (ex - 1, top - d / rx)]), back)
                    s.line(Sketch.curve([(ex - 1, top - d / rx), (ex + 1, top + d / rx)]), 1.9)
                }
            }
            s.line(all, 1.1)
        }
        s.brush(
            [(ex + e * 0.2, y + 0.04 + tilt * 0.09), (ex + e * 0.02, y - 0.05), (ex - e * 0.17, y + 0.02 - tilt * 0.1)], 3.2,
            e < 0 ? fur : dark)
    }
}

extension Cat {
    fileprivate static func act(_ s: Sketch, _ m: Player.Mood) {
        // Bored is how it looks when all is well, and it has a fright of its own.
        var c = Cat(eyes: m == .surprised ? .wide : .bored, look: 0.7, puffed: m == .surprised || m == .shouting, turn: tilt(m))
        if m != .calm, m != .surprised { c.mask = { face($0, m) } }
        c.sitting(s)
        guard m == .thinking else { return }
        let leg = Sketch.tube([(0.5, 2.1), (0.72, 1.66), (0.7, 1.3), (0.4, 1.02)], 0.42)
        let root = Sketch.oval(0.46, 2.14, 0.4, 0.34)
        s.sheet(leg) {
            s.fill($0, fur)
            s.fill(Sketch.blob([(0.45, 1.5), (1.2, 1.4), (1.2, 2.5), (0.6, 2.4)]), patch)
            s.fade($0, hex(0x3A3560, 0), hex(0x3A3560, 0.38), (0, 1.5), (0.7, 3.0))
        }
        s.outside(root) {
            s.clip(leg) { s.shade(leg, (-0.1, -0.05)) }
            s.line(leg, 1.2)
        }
        s.brush([(0.5, 1.64), (0.427, 1.8), (0.33, 1.98), (0.27, 2.08)], 1.35)
        s.brush([(0.89, 1.79), (0.795, 2.0), (0.7, 2.17), (0.64, 2.28)], 1.35)
        for y in [CGFloat(0.92), 1.04] { s.brush([(0.2, y + 0.05), (0.3, y), (0.4, y - 0.02)], 0.9) }
    }
    fileprivate static func features(_ m: Player.Mood) -> (CGRect, CGPoint) {
        let t = CGAffineTransform(translationX: 0, y: 0.7).rotated(by: tilt(m)).translatedBy(x: 0, y: -0.7)
        let c = CGPoint.zero.applying(t)
        return (
            CGRect(x: c.x - 1, y: c.y - 0.82, width: 2, height: 1.66),
            CGPoint(x: 0, y: m == .shouting ? 0.6 : m == .happy ? 0.54 : 0.47).applying(t)
        )
    }
    private static func tilt(_ m: Player.Mood) -> CGFloat {
        switch m {
        case .calm: 0
        case .happy: -0.07
        case .shouting: -0.04
        case .surprised: 0
        case .sad: 0.12
        case .thinking: 0.14
        case .sleepy: 0.18
        }
    }

    private static func face(_ s: Sketch, _ m: Player.Mood) {
        let x = Mimic(m)
        let deep = hex(0x7A2030)
        let tongue = hex(0xF07F86)
        s.fill(Sketch.blob([(0, 0.12), (0.4, 0.26), (0.4, 0.56), (0, 0.66), (-0.4, 0.56), (-0.4, 0.26)]), .white)
        for side in [CGFloat(-1), 1] {
            let ex = side * 0.42
            let ey: CGFloat = -0.08
            let rx: CGFloat = 0.28
            let ry: CGFloat = m == .sad ? 0.33 : 0.3
            let back = side < 0 ? patch : fur
            if m == .happy || x.shut {
                let up: CGFloat = m == .happy ? -1 : 1
                s.line(
                    Sketch.curve([
                        (ex - 0.26, ey - up * 0.05), (ex - 0.13, ey + up * 0.1), (ex + 0.13, ey + up * 0.1), (ex + 0.26, ey - up * 0.05),
                    ]), 2.1, side < 0 ? fur : .black)
                continue
            }
            let eye = Sketch.oval(ex, ey, rx, ry)
            let low = m == .thinking && side < 0 ? 0.36 : x.lid
            let top = ey - ry + low * ry * 2
            let d = x.slope * 0.13 * side
            s.fill(eye, hex(0xC6E268))
            s.clip(eye) {
                let px = ex + x.gaze.0 * rx * 0.4
                let py = ey + x.gaze.1 * ry * 0.3 + 0.02
                s.fill(m == .sad ? Sketch.oval(px, py, 0.17, 0.22) : Sketch.oval(px, py, m == .shouting ? 0.06 : 0.11, 0.2), .black)
                s.fill(Sketch.oval(px - 0.05, py - 0.08, 0.05), .white)
                guard low > 0 else { return }
                s.fill(Sketch.poly([(ex - 1, ey - 1), (ex + 1, ey - 1), (ex + 1, top + d / rx), (ex - 1, top - d / rx)]), back)
                s.line(Sketch.curve([(ex - 1, top - d / rx), (ex + 1, top + d / rx)]), 1.8)
            }
            s.line(eye, 1.05)
        }
        s.shape(Sketch.blob([(-0.12, 0.2), (0, 0.17), (0.12, 0.2), (0.04, 0.31), (-0.04, 0.31)]), pink, 0.7)
        func open(_ p: CGPath, _ y: CGFloat, _ fang: CGFloat) {
            s.fill(p, deep)
            s.clip(p) {
                s.fill(Sketch.oval(0, y, 0.17, 0.13), tongue)
                for e in [CGFloat(-0.15), 0.15] { s.fill(Sketch.poly([(e - 0.055, 0.34), (e + 0.055, 0.34), (e, 0.44 + fang)]), .white) }
            }
            s.line(p, 1.05)
        }
        switch m {
        case .happy:
            open(
                Sketch.shape(
                    [(-0.29, 0.4), (-0.13, 0.45), (0, 0.4), (0.13, 0.45), (0.29, 0.4)],
                    [(0.29, 0.4), (0.19, 0.64), (0, 0.72), (-0.19, 0.64), (-0.29, 0.4)]), 0.7, 0.08)
        case .shouting:
            open(
                Sketch.shape(
                    [(-0.32, 0.46), (-0.14, 0.38), (0, 0.38), (0.14, 0.38), (0.32, 0.46)],
                    [(0.32, 0.46), (0.28, 0.74), (0, 0.84), (-0.28, 0.74), (-0.32, 0.46)]), 0.8, 0.14)
        case .sad:
            s.brush([(0, 0.3), (0, 0.42)], 1)
            s.line(Sketch.curve([(-0.2, 0.56), (-0.1, 0.46), (0, 0.43), (0.1, 0.46), (0.2, 0.56)]), 1.1)
            s.shape(Sketch.shape([(-0.5, 0.26), (-0.4, 0.44), (-0.5, 0.53), (-0.6, 0.44), (-0.5, 0.26)]), hex(0x8AD8F6), 0.8)
        case .thinking:
            s.brush([(0, 0.3), (0, 0.42)], 1)
            s.line(Sketch.curve([(-0.18, 0.44), (-0.04, 0.42), (0.1, 0.47), (0.26, 0.4)]), 1.1)
        default:
            s.brush([(0, 0.3), (0, 0.41)], 1)
            for e in [CGFloat(-1), 1] { s.line(Sketch.curve([(0, 0.41), (e * 0.11, 0.47), (e * 0.22, 0.42)]), 1) }
        }
        let lift: CGFloat = m == .happy ? -0.12 : m == .shouting ? -0.24 : m == .sad ? 0.2 : 0.05
        for e in [CGFloat(-1), 1] {
            for k in 0..<3 {
                let y = 0.34 + CGFloat(k) * 0.1
                s.brush(
                    [(e * 0.5, y), (e * 1.0, y + CGFloat(k - 1) * 0.07 + lift * 0.4), (e * 1.42, y + CGFloat(k - 1) * 0.17 + lift)], 0.75)
            }
        }
    }
}

extension Robot {
    fileprivate static func act(_ s: Sketch, _ m: Player.Mood) {
        var r = Robot(look: 0.7, turn: tilt(m))
        switch m {
        case .calm, .sleepy: break
        case .happy: r.left = [(-1.05, 1.5), (-1.9, 1.62), (-2.0, 0.62)]
        case .shouting:
            r.left = [(-1.05, 1.5), (-1.92, 1.36), (-1.7, 0.36)]
            r.right = [(1.05, 1.5), (1.94, 1.5), (1.5, 0.62)]
        case .surprised:
            r.left = [(-1.05, 1.5), (-1.86, 1.66), (-1.78, 0.66)]
            r.right = [(1.05, 1.5), (1.86, 1.62), (1.78, 0.6)]
        case .sad:
            r.left = [(-1.05, 1.5), (-1.42, 2.2), (-1.34, 3.05)]
            r.right = [(1.05, 1.5), (1.42, 2.2), (1.34, 3.05)]
        case .thinking: r.right = [(1.05, 1.5), (1.6, 1.76), (1.86, 2.26), (1.56, 2.66), (1.12, 2.4), (0.8, 1.72), (0.52, 1.0)]
        }
        if m != .calm { r.mask = { face($0, m) } }
        r.draw(s)
        if m == .shouting { r.arm(s, r.right) } else if m == .thinking { r.folded(s, r.right) }
    }
    /// An arm that bends back on itself, with its rings across it.
    private func folded(_ s: Sketch, _ p: [P]) {
        let t = Sketch.tube(p, 0.38)
        s.shape(t, Self.shade, 1.1)
        s.clip(t) {
            s.fill(
                Sketch.curve(p).copy(dashingWithPhase: 0, lengths: [s.pen * 0.55, 0.24]).copy(
                    strokingWithWidth: 0.4, lineCap: .butt, lineJoin: .round, miterLimit: 4), .black.with(alpha: 0.75))
        }
        s.shape(Sketch.oval(p[0].0, p[0].1, 0.27), Self.brass, 1)
        if let h = p.last { hand(s, h) }
    }
    fileprivate static func features(_ m: Player.Mood) -> (CGRect, CGPoint) {
        let t = CGAffineTransform(translationX: 0, y: 0.7).rotated(by: tilt(m)).translatedBy(x: 0, y: -0.7)
        let c = CGPoint(x: 0, y: -0.06).applying(t)
        return (CGRect(x: c.x - 1.05, y: c.y - 0.84, width: 2.1, height: 1.68), CGPoint(x: 0, y: 0.52).applying(t))
    }
    private static func tilt(_ m: Player.Mood) -> CGFloat {
        switch m {
        case .calm: 0
        case .happy: -0.07
        case .shouting: -0.05
        case .surprised: -0.03
        case .sad: 0.12
        case .thinking: 0.1
        case .sleepy: 0.16
        }
    }

    /// Its eyes are lamps, and the bars of its speaker bend with the mood.
    private static func face(_ s: Sketch, _ m: Player.Mood) {
        let x = Mimic(m)
        let lamp = hex(0xFFE15A)
        for e in [CGFloat(-1), 1] {
            let ex = e * 0.36 + x.gaze.0 * 0.12
            let ey = -0.07 + x.gaze.1 * 0.12
            let r: CGFloat = m == .surprised ? 0.28 : 0.23
            if m == .happy || x.shut {
                let up: CGFloat = m == .happy ? -1 : 1
                s.glow(ex, -0.06, 0.4, lamp.with(alpha: 0.5))
                s.line(
                    Sketch.curve([
                        (ex - 0.2, -0.07 - up * 0.08), (ex - 0.1, -0.07 + up * 0.07), (ex + 0.1, -0.07 + up * 0.07),
                        (ex + 0.2, -0.07 - up * 0.08),
                    ]), 3, lamp)
                continue
            }
            let eye = Sketch.oval(ex, ey, r)
            let low = m == .thinking && e < 0 ? 0.34 : x.lid * 1.2
            let top = ey - r + low * r * 2
            let d = x.slope * 0.14 * e
            s.glow(ex, ey, r * 1.8, lamp.with(alpha: 0.7))
            s.fill(eye, lamp)
            if m == .surprised {
                s.fill(Sketch.oval(ex, ey, 0.1), dark)
            } else {
                s.fill(Sketch.oval(ex - 0.06, ey - 0.07 + low * 0.2, 0.08), .white)
            }
            if low > 0 {
                s.clip(Sketch.oval(ex, ey, r * 1.9)) {
                    s.clip(Sketch.box(-0.78, -0.42, 1.56, 0.7, 0.35)) {
                        s.fill(Sketch.poly([(ex - 1, ey - 1), (ex + 1, ey - 1), (ex + 1, top + d / r), (ex - 1, top - d / r)]), dark)
                    }
                }
            }
        }
        func bars(_ n: Int, _ y: CGFloat, _ w: CGFloat, _ bend: CGFloat) {
            for k in 0..<n {
                let q = y + CGFloat(k) * 0.1
                let v = w - CGFloat(k) * (bend == 0 ? 0 : 0.05)
                s.line(Sketch.curve([(-v, q - bend), (0, q + bend * 0.6), (v, q - bend)]), 1.9, dark)
            }
        }
        switch m {
        case .happy: bars(3, 0.43, 0.38, 0.07)
        case .sad: bars(3, 0.45, 0.3, -0.06)
        case .surprised: s.shape(Sketch.oval(0, 0.53, 0.14, 0.17), dark, 1)
        case .shouting:
            let all = Sketch.box(-0.42, 0.36, 0.84, 0.35, 0.12)
            s.shape(all, dark, 1)
            s.clip(all) {
                s.line(
                    Sketch.poly([
                        (-0.6, 0.54), (-0.3, 0.54), (-0.22, 0.44), (-0.12, 0.65), (0, 0.4), (0.12, 0.66), (0.22, 0.45), (0.3, 0.54),
                        (0.6, 0.54), (0.6, 1), (-0.6, 1),
                    ]), 1.4, lamp)
            }
        case .thinking:
            for (k, w) in [CGFloat(0.2), 0.32, 0.14].enumerated() {
                let q = 0.42 + CGFloat(k) * 0.1
                s.line(Sketch.curve([(0.02 - w, q), (0.02 + w, q)]), 1.9, dark)
            }
        default: bars(1, 0.5, 0.16, 0.02)
        }
        if m == .sad {
            s.shape(Sketch.shape([(-0.34, 0.26), (-0.23, 0.46), (-0.34, 0.56), (-0.45, 0.46), (-0.34, 0.26)]), hex(0x8AD8F6), 0.9)
        }
    }
}
