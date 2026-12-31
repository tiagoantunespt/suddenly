import CoreGraphics
import CoreText
import Foundation

/// The finished outlines of a balloon and its text.
public struct BalloonArt {
    public var text: BalloonText
    public var body: CGPath
    public var outline: CGPath
    public var puffs: [CGRect]
    public var rect: CGRect

    public init(_ b: Balloon, style: ComicStyle) {
        text = BalloonText(b, style: style)
        rect = CGRect(center: b.center, size: text.body)
        let unit = text.fontSize == 0 ? style.letteringSize : text.fontSize
        body = BalloonShape.body(b.kind, center: b.center, size: text.body, seed: b.id, unit: unit)
        var shape = body
        puffs = []
        for t in b.tails {
            let tail = BalloonShape.tail(b.kind, t, center: b.center, size: text.body, unit: unit)
            if let joined = tail.joined { shape = shape.union(joined, using: .winding) }
            puffs += tail.loose
        }
        outline = shape
    }

    public var bounds: CGRect { puffs.reduce(outline.boundingBoxOfPath) { $0.union($1) } }
}

/// Remembers finished art between redraws.
public final class ArtCache: @unchecked Sendable {
    private var balloons: [UUID: (Balloon, ComicStyle, BalloonArt)] = [:]
    private var effects: [UUID: (SoundEffect, EffectArt)] = [:]
    private let lock = NSLock()

    public init() {}

    public func art(_ b: Balloon, _ style: ComicStyle) -> BalloonArt {
        lock.lock()
        defer { lock.unlock() }
        if let hit = balloons[b.id], hit.0 == b, hit.1 == style { return hit.2 }
        let art = BalloonArt(b, style: style)
        balloons[b.id] = (b, style, art)
        return art
    }

    public func art(_ e: SoundEffect) -> EffectArt {
        lock.lock()
        defer { lock.unlock() }
        var shape = e
        shape.center = .zero
        shape.rotation = 0
        if let hit = effects[e.id], hit.0 == shape { return hit.1 }
        let art = EffectArt(e)
        effects[e.id] = (shape, art)
        return art
    }
}

/// Draws a page into any graphics context: the screen, a bitmap or a PDF.
/// The context must run y-down with one unit per point.
public final class PageRenderer {
    public let comic: Comic
    public let store: AssetStore
    public let cache: ArtCache
    /// Supplies inked pictures. The default works them out on the spot.
    public var pictures: (PictureJob) -> CGImage?
    /// Marks panels that still need a picture. For editing, never for export.
    public var showsPlaceholders = false
    public var hidden: Set<UUID> = []
    /// How far pictures that run off the page go on past its edge. For printing on larger paper that is then cut.
    public var bleed: CGFloat = 0

    public init(_ comic: Comic, store: AssetStore, cache: ArtCache = ArtCache()) {
        self.comic = comic
        self.store = store
        self.cache = cache
        pictures = { Inker.shared.render($0, from: store) }
    }

    public func draw(_ page: Page, in ctx: CGContext, scale: CGFloat) {
        let layout = comic.layout(page, bleed: bleed)
        let style = comic.style
        ctx.saveGState()
        ctx.setFillColor((page.paper ?? style.paper).cgColor)
        ctx.fill(comic.bounds.insetBy(dx: -bleed, dy: -bleed))
        let figures = Dictionary(grouping: page.figures.filter { !hidden.contains($0.id) }) { $0.within! }
        for p in layout.panels { draw(p, figures[p.id] ?? [], in: ctx, scale: scale) }
        for p in layout.panels where p.panel.popsOut { drawPopOut(p, figures[p.id] ?? [], in: ctx, scale: scale) }
        drawElements(of: page, in: ctx, scale: scale)
        ctx.restoreGState()
    }

    /// Just what is on top of the panels: balloons, effects and stickers.
    public func drawElements(of page: Page, in ctx: CGContext, scale: CGFloat) {
        var drawn = Set(page.figures.map(\.id))
        for element in page.elements where !hidden.contains(element.id) && !drawn.contains(element.id) {
            switch element {
            case .effect(let e): draw(e, in: ctx)
            case .sticker(let s): draw(s, in: ctx, scale: scale)
            case .balloon(let b):
                guard !drawn.contains(b.id) else { continue }
                let family = Self.family(of: b, in: page)
                // A joined group is drawn once, at its frontmost member.
                guard family.last?.id == b.id else { continue }
                family.forEach { drawn.insert($0.id) }
                draw(family.filter { !hidden.contains($0.id) }, in: ctx)
            }
        }
    }

    /// All balloons connected to this one, back to front.
    public static func family(of b: Balloon, in page: Page) -> [Balloon] {
        let all = page.elements.compactMap { e -> Balloon? in
            if case .balloon(let b) = e { return b }
            return nil
        }
        var ids: Set<UUID> = [b.id]
        var grew = true
        while grew {
            grew = false
            for x in all {
                if let j = x.joinedTo, ids.contains(x.id) != ids.contains(j), all.contains(where: { $0.id == j }) {
                    ids.insert(x.id)
                    ids.insert(j)
                    grew = true
                }
            }
        }
        return all.filter { ids.contains($0.id) }
    }

    // MARK: Panels

    /// The rectangle a panel's picture is fitted to. Panels that let their subject out leave headroom above the border.
    public static func pictureRect(_ p: PageLayout.PlacedPanel) -> CGRect {
        let r = p.bounds
        guard p.panel.popsOut else { return r }
        let up = r.height * 0.17
        let side = r.width * 0.05
        return CGRect(x: r.minX - side, y: r.minY - up, width: r.width + side * 2, height: r.height + up)
    }

    public func job(for p: PageLayout.PlacedPanel, scale: CGFloat, region: CGRect? = nil, cutout: Bool = false) -> PictureJob? {
        guard let picture = p.panel.picture else { return nil }
        let placed = picture.placement(of: store.size(picture.asset), in: Self.pictureRect(p))
        return PictureJob(
            asset: picture.asset, placed: placed, region: region ?? p.bounds, flipped: picture.flipped,
            look: p.panel.look ?? comic.style.look, strength: p.panel.lookStrength, scale: scale, cutout: cutout, owner: p.id)
    }

    private func draw(_ p: PageLayout.PlacedPanel, _ figures: [Sticker], in ctx: CGContext, scale: CGFloat) {
        guard !p.outline.isEmpty else { return }
        ctx.saveGState()
        ctx.addPath(p.outline.path)
        ctx.clip()
        if p.panel.picture == nil && p.panel.backdrop.kind == .blank {
            if showsPlaceholders, figures.isEmpty { drawPlaceholder(p, in: ctx) }
        } else {
            BackdropArt.draw(p.panel.backdrop, in: p.bounds, ctx, seed: p.id)
        }
        if let job = job(for: p, scale: scale), let image = pictures(job) { ctx.draw(upright: image, in: job.region) }
        for s in figures { draw(s, seen: p.bounds, in: ctx, scale: scale) }
        ctx.restoreGState()
        drawBorder(p, in: ctx)
    }

    private func drawPlaceholder(_ p: PageLayout.PlacedPanel, in ctx: CGContext) {
        // Non-photo blue: the pencil artists use because it never shows up in print.
        ctx.setFillColor(Ink(hex: 0xA4DDED, alpha: 0.16).cgColor)
        ctx.fill(p.bounds)
    }

    private func drawBorder(_ p: PageLayout.PlacedPanel, in ctx: CGContext) {
        let w = comic.style.borderWidth
        guard p.panel.border != .none, w > 0 else { return }
        ctx.saveGState()
        if p.panel.border == .ink {
            ctx.setStrokeColor(Ink.black.cgColor)
            ctx.setLineWidth(w)
            ctx.setLineJoin(.miter)
            ctx.addPath(p.outline.path)
            ctx.strokePath()
        } else {
            // One stroke of the brush per side: swelling in the middle, overshooting the corners.
            var dice = Dice(p.id)
            ctx.setFillColor(Ink.black.cgColor)
            let q = p.outline.points
            for i in q.indices {
                let a = q[i]
                let b = q[(i + 1) % q.count]
                let l = max(a.distance(to: b), 1)
                let d = CGVector(dx: (b.x - a.x) / l, dy: (b.y - a.y) / l)
                let n = CGVector(dx: -d.dy, dy: d.dx)
                let o0 = dice.range(0.5...2.2) * w
                let o1 = dice.range(0.5...2.2) * w
                let bow = dice.signed() * w * 0.7
                let s = a.moved(-d.dx * o0, -d.dy * o0)
                let e = b.moved(d.dx * o1, d.dy * o1)
                let m = CGPoint(x: (s.x + e.x) / 2 + n.dx * bow, y: (s.y + e.y) / 2 + n.dy * bow)
                let t0 = w * dice.range(0.25...0.6)
                let t1 = w * dice.range(0.8...1.25)
                let t2 = w * dice.range(0.2...0.55)
                ctx.move(to: s.moved(n.dx * t0, n.dy * t0))
                ctx.addQuadCurve(to: e.moved(n.dx * t2, n.dy * t2), control: m.moved(n.dx * t1 * 1.6, n.dy * t1 * 1.6))
                ctx.addLine(to: e.moved(-n.dx * t2, -n.dy * t2))
                ctx.addQuadCurve(to: s.moved(-n.dx * t0, -n.dy * t0), control: m.moved(-n.dx * t1 * 1.6, -n.dy * t1 * 1.6))
                ctx.closePath()
                ctx.fillPath()
            }
        }
        ctx.restoreGState()
    }

    private func drawPopOut(_ p: PageLayout.PlacedPanel, _ figures: [Sticker], in ctx: CGContext, scale: CGFloat) {
        let room = Self.pictureRect(p)
        // With people in the panel, it is they who step out of it, not what is behind them.
        let job = figures.isEmpty ? job(for: p, scale: scale, region: room, cutout: true) : nil
        let image = job.flatMap(pictures)
        guard image != nil || !figures.isEmpty else { return }
        ctx.saveGState()
        // Free above and to the sides, but the bottom stays behind the border.
        ctx.clip(to: CGRect(x: room.minX, y: room.minY, width: room.width, height: p.bounds.maxY - room.minY - comic.style.borderWidth / 2))
        if let image { ctx.draw(upright: image, in: room) }
        for s in figures { draw(s, seen: room, in: ctx, scale: scale) }
        ctx.restoreGState()
        // The bottom line goes back on top.
        let q = p.outline.points
        if p.panel.border == .ink, let i = q.indices.max(by: { q[$0].y + q[($0 + 1) % q.count].y < q[$1].y + q[($1 + 1) % q.count].y }) {
            ctx.setStrokeColor(Ink.black.cgColor)
            ctx.setLineWidth(comic.style.borderWidth)
            ctx.setLineCap(.square)
            ctx.move(to: q[i])
            ctx.addLine(to: q[(i + 1) % q.count])
            ctx.strokePath()
        }
    }

    // MARK: Balloons

    private func draw(_ family: [Balloon], in ctx: CGContext) {
        guard let lead = family.last else { return }
        let style = comic.style
        let arts = family.map { (b: $0, art: cache.art($0, style)) }
        var outline = arts[0].art.outline
        for a in arts.dropFirst() { outline = outline.union(a.art.outline, using: .winding) }
        for a in arts {
            if let id = a.b.joinedTo, let other = family.first(where: { $0.id == id }) {
                outline = outline.union(BalloonShape.neck(other.center, a.b.center, unit: a.art.text.fontSize), using: .winding)
            }
        }
        var w = style.balloonStroke
        if lead.kind == .shout { w *= 1.7 }
        let fill = (lead.fill ?? lead.defaultFill).cgColor
        let line = Ink.black.cgColor
        if lead.kind == .plain {
            // Straight onto the paper, unless somebody put a color behind them.
            if lead.fill != nil {
                ctx.addPath(outline)
                ctx.setFillColor(fill)
                ctx.fillPath()
            }
            for a in arts { Self.draw(a.art.text, of: a.b, in: ctx) }
            return
        }
        ctx.saveGState()
        ctx.setLineJoin(lead.kind == .shout || lead.kind == .electric || lead.kind == .caption ? .miter : .round)
        ctx.setMiterLimit(6)
        for puff in arts.flatMap(\.art.puffs) {
            ctx.setFillColor(fill)
            ctx.setStrokeColor(line)
            ctx.setLineWidth(w)
            ctx.fillEllipse(in: puff)
            ctx.strokeEllipse(in: puff)
        }
        if lead.kind == .whisper {
            ctx.addPath(outline)
            ctx.setFillColor(fill)
            ctx.fillPath()
            ctx.setLineDash(phase: 0, lengths: [w * 3.2, w * 2.4])
            ctx.setLineCap(.round)
        } else {
            // A touch more ink on the lower right, as if a nib had been pressed there.
            ctx.saveGState()
            ctx.translateBy(x: w * 0.42, y: w * 0.5)
            ctx.addPath(outline)
            ctx.setFillColor(line)
            ctx.setStrokeColor(line)
            ctx.setLineWidth(w * 0.9)
            ctx.drawPath(using: .fillStroke)
            ctx.restoreGState()
            ctx.addPath(outline)
            ctx.setFillColor(fill)
            ctx.fillPath()
        }
        ctx.addPath(outline)
        ctx.setStrokeColor(line)
        ctx.setLineWidth(w)
        ctx.strokePath()
        ctx.restoreGState()
        for a in arts { Self.draw(a.art.text, of: a.b, in: ctx) }
    }

    static func draw(_ text: BalloonText, of b: Balloon, in ctx: CGContext) {
        ctx.saveGState()
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for l in text.lines {
            let x = b.kind == .caption ? b.center.x - text.body.width / 2 + text.fontSize * 0.75 : b.center.x - l.width / 2
            ctx.textPosition = CGPoint(x: x, y: b.center.y + l.center + text.capHeight / 2)
            CTLineDraw(l.line, ctx)
        }
        ctx.restoreGState()
    }

    // MARK: Sound effects and stickers

    private func draw(_ e: SoundEffect, in ctx: CGContext) {
        let art = cache.art(e)
        ctx.saveGState()
        ctx.translateBy(x: e.center.x, y: e.center.y)
        ctx.rotate(by: e.rotation)
        ctx.setLineJoin(.round)
        if let burst = e.burst {
            let star = EffectArt.star(around: art.bounds, seed: e.id)
            ctx.addPath(star)
            ctx.setFillColor(burst.cgColor)
            ctx.setStrokeColor(e.outline.cgColor)
            ctx.setLineWidth(max(1.5, e.outlineWidth * 0.8))
            ctx.drawPath(using: .fillStroke)
        }
        // Depth runs down and to the right on the page whatever the lettering's angle.
        let away = CGVector(dx: cos(-e.rotation) * 0.8 - sin(-e.rotation) * 0.75, dy: sin(-e.rotation) * 0.8 + cos(-e.rotation) * 0.75)
        let steps = max(1, Int(e.depth / 0.8))
        func block(_ width: Double, _ color: Ink) {
            ctx.setStrokeColor(color.cgColor)
            ctx.setFillColor(color.cgColor)
            ctx.setLineWidth(width)
            for i in stride(from: e.depth > 0 ? steps : 0, through: 0, by: -1) {
                let t = e.depth * Double(i) / Double(steps)
                ctx.saveGState()
                ctx.translateBy(x: away.dx * t, y: away.dy * t)
                ctx.addPath(art.letters)
                ctx.drawPath(using: .fillStroke)
                ctx.restoreGState()
            }
        }
        if let halo = e.halo, e.glows == true {
            for ring in EffectArt.fading {
                ctx.setStrokeColor(halo.with(alpha: halo.a * ring.alpha).cgColor)
                ctx.setLineWidth(e.outlineWidth * 2 + EffectArt.glow(e) * 2 * ring.reach)
                ctx.addPath(art.letters)
                ctx.strokePath()
            }
        } else if let halo = e.halo {
            block(e.outlineWidth * 2 + max(4, e.size * 0.09), halo)
        }
        if e.outlineWidth > 0 || e.depth > 0 { block(e.outlineWidth * 2, e.outline) }
        ctx.addPath(art.letters)
        ctx.clip()
        let r = art.bounds
        if let g = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [e.top.cgColor, e.bottom.cgColor] as CFArray,
            locations: [0.12, 0.88])
        {
            ctx.drawLinearGradient(
                g, start: CGPoint(x: r.midX, y: r.minY), end: CGPoint(x: r.midX, y: r.maxY),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        if e.top != e.bottom {
            // Dots carry the top color down into the bottom one.
            let pitch = max(3, e.size * 0.085)
            ctx.setFillColor(e.top.cgColor)
            var row = 0
            for y in stride(from: r.midY - r.height * 0.05, through: r.maxY, by: pitch * 0.86) {
                let d = pitch * 0.78 * max(0, 1 - (y - r.midY + r.height * 0.05) / (r.height * 0.5))
                if d > 0.4 {
                    for x in stride(from: r.minX + (row % 2 == 0 ? 0 : pitch / 2), through: r.maxX, by: pitch) {
                        ctx.fillEllipse(in: CGRect(x: x - d / 2, y: y - d / 2, width: d, height: d))
                    }
                }
                row += 1
            }
        }
        ctx.restoreGState()
    }

    public func stickerRect(_ s: Sticker) -> CGRect {
        let size = store.size(s.asset)
        return CGRect(center: s.center, size: CGSize(width: s.width, height: s.width * size.height / max(size.width, 1)))
    }

    /// Something stuck on the page has a white edge around it. Somebody standing in a panel has a pen line instead, and only what can be `seen` of them is drawn.
    private func draw(_ s: Sticker, seen: CGRect? = nil, in ctx: CGContext, scale: CGFloat) {
        let r = stickerRect(s)
        let rim = seen == nil ? s.edge * 1.5 : 3
        var room = r.insetBy(dx: -rim, dy: -rim)
        var bare = r
        if let seen {
            // Close up, people are far bigger than their panel.
            let c = [
                CGPoint(x: seen.minX, y: seen.minY), CGPoint(x: seen.maxX, y: seen.minY), CGPoint(x: seen.maxX, y: seen.maxY),
                CGPoint(x: seen.minX, y: seen.maxY),
            ].map { $0.rotated(around: s.center, by: -s.rotation) }
            let part = Polygon(c).bounds
            room = room.intersection(part)
            bare = bare.intersection(part)
            guard room.area > 1 else { return }
        }
        var job = PictureJob(
            asset: s.asset, placed: r, region: s.cutout ? room : bare, flipped: s.flipped, look: s.look ?? comic.style.look, scale: scale,
            cutout: s.cutout, edge: s.cutout && seen == nil ? s.edge : 0, line: s.cutout && seen != nil ? 1.1 : 0, owner: s.id)
        var image = pictures(job)
        if image == nil, s.cutout, bare.area > 1 {
            job.cutout = false
            job.edge = 0
            job.line = 0
            job.region = bare
            image = pictures(job)
        }
        guard let image else { return }
        ctx.saveGState()
        ctx.translateBy(x: s.center.x, y: s.center.y)
        ctx.rotate(by: s.rotation)
        ctx.translateBy(x: -s.center.x, y: -s.center.y)
        ctx.draw(upright: image, in: job.region)
        ctx.restoreGState()
    }
}

extension CGContext {
    /// Draws an image the right way up in a y-down context.
    public func draw(upright image: CGImage, in r: CGRect) {
        saveGState()
        translateBy(x: r.minX, y: r.maxY)
        scaleBy(x: 1, y: -1)
        interpolationQuality = .high
        draw(image, in: CGRect(origin: .zero, size: r.size))
        restoreGState()
    }
}

/// Printed backgrounds for panels without a picture.
enum BackdropArt {
    static func draw(_ b: Backdrop, in r: CGRect, _ ctx: CGContext, seed: UUID) {
        guard b.kind != .blank else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        let front = b.front.cgColor
        let back = b.back.cgColor
        let focus = CGPoint(x: r.minX + b.focus.x * r.width, y: r.minY + b.focus.y * r.height)
        let reach = hypot(r.width, r.height)
        ctx.setFillColor(back)
        ctx.fill(r)
        switch b.kind {
        case .blank: break
        case .flat:
            ctx.setFillColor(front)
            ctx.fill(r)
        case .fade:
            if let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [front, back] as CFArray, locations: [0, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: r.midX, y: r.minY), end: CGPoint(x: r.midX, y: r.maxY), options: [])
            }
        case .dots:
            ctx.setFillColor(front)
            let pitch: CGFloat = 6.5
            var row = 0
            for y in stride(from: r.minY, through: r.maxY + pitch, by: pitch * 0.5) {
                let t = (y - r.minY) / max(r.height, 1)
                let d = pitch * 1.18 * pow(max(0, 1 - t * 0.92), 0.8)
                if d > 0.5 {
                    for x in stride(from: r.minX + (row % 2 == 0 ? 0 : pitch / 2), through: r.maxX + pitch, by: pitch) {
                        ctx.fillEllipse(in: CGRect(x: x - d / 2, y: y - d / 2, width: d, height: d))
                    }
                }
                row += 1
            }
        case .speed:
            var dice = Dice(seed)
            ctx.setFillColor(front)
            var a = 0.0
            while a < 2 * .pi {
                let w = dice.range(0.004...0.026)
                let inner = min(r.width, r.height) * dice.range(0.30...0.52)
                ctx.move(to: CGPoint(x: focus.x + cos(a) * inner, y: focus.y + sin(a) * inner))
                ctx.addLine(to: CGPoint(x: focus.x + cos(a - w) * reach, y: focus.y + sin(a - w) * reach))
                ctx.addLine(to: CGPoint(x: focus.x + cos(a + w) * reach, y: focus.y + sin(a + w) * reach))
                ctx.fillPath()
                a += w + dice.range(0.012...0.05)
            }
        case .burst:
            ctx.setFillColor(front)
            let n = 18
            for i in 0..<n {
                let a = Double(i) / Double(n) * 2 * .pi
                let h = .pi / Double(n) / 2 * 1.0
                ctx.move(to: focus)
                ctx.addLine(to: CGPoint(x: focus.x + cos(a - h) * reach, y: focus.y + sin(a - h) * reach))
                ctx.addLine(to: CGPoint(x: focus.x + cos(a + h) * reach, y: focus.y + sin(a + h) * reach))
                ctx.fillPath()
            }
        }
    }
}
