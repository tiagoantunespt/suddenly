import CoreGraphics
import Foundation

/// Places balloons the way a letterer would: in reading order, clear of faces, close to whoever is talking,
/// with the tail aimed at their mouth.
public struct AutoLetterer {
    public let comic: Comic
    public let store: AssetStore

    public init(_ comic: Comic, store: AssetStore) {
        self.comic = comic
        self.store = store
    }

    /// Letters a whole page. Panels and script panels are paired in reading order.
    public func letter(_ page: Page, with script: Script.Page) -> Page {
        var page = page
        let told = comic.told(on: page)
        page.elements.removeAll {
            if case .sticker = $0 { return false }
            return $0.id != told?.id
        }
        // First the words under the pictures, since they decide how much room there is for the rest.
        if comic.style.storybook != nil { comic.tell(script.told, on: &page, store: store) }
        for (placed, panel) in zip(comic.layout(page).panels, script.panels) {
            page.elements += letter(placed, comic.inside(panel), with: page.figures(in: placed.id))
            page.root.updatePanel(placed.id) { $0.note = panel.description }
        }
        return page
    }

    struct Spot {
        var tip: CGPoint?
        var face: CGRect?
        var offPanel = false
    }

    /// What to keep clear in a panel, in page coordinates. Where people stand in it, it is all about them, and what is behind them matters less.
    func scenery(_ p: PageLayout.PlacedPanel, _ figures: [Sticker] = []) -> (
        faces: [SceneInfo.Face], subject: CGRect?, attention: (CGRect) -> CGFloat
    ) {
        guard !figures.isEmpty else { return scenery(of: p) }
        let behind = scenery(of: p).attention
        let way: CGFloat = comic.style.rightToLeft ? -1 : 1
        let faces = figures.flatMap { s -> [SceneInfo.Face] in
            // Hair is part of a head.
            let top = s.pageRect(store.extent(s.asset).box, of: store.size(s.asset)).minY
            return store.faces(of: s).map { f in
                let y = max(top, f.box.minY - f.box.height * 0.5)
                return y < f.box.minY
                    ? .init(box: CGRect(x: f.box.minX, y: y, width: f.box.width, height: f.box.maxY - y), mouth: f.mouth, name: f.name) : f
            }
        }.filter { p.outline.contains($0.box.center) }.sorted { $0.box.midX * way < $1.box.midX * way }
        let bodies = figures.map { s in
            (
                s, size: store.size(s.asset), scene: store.scene(s.asset),
                box: s.pageRect(store.extent(s.asset).box, of: store.size(s.asset)).intersection(p.bounds)
            )
        }.filter { !$0.box.isNull }
        return (
            faces, bodies.map(\.box).reduce(nil) { $0?.union($1) ?? $1 },
            { r in
                bodies.reduce(behind(r) * 0.25) { most, b in
                    let part = r.intersection(b.box)
                    guard part.area > 0 else { return most }
                    let a = b.0.picturePoint(part.origin, of: b.size)
                    let c = b.0.picturePoint(CGPoint(x: part.maxX, y: part.maxY), of: b.size)
                    return max(
                        most,
                        b.scene.attention(in: CGRect(x: min(a.x, c.x), y: min(a.y, c.y), width: abs(a.x - c.x), height: abs(a.y - c.y)))
                            * part.area / max(r.area, 1))
                }
            }
        )
    }

    private func scenery(of p: PageLayout.PlacedPanel) -> (faces: [SceneInfo.Face], subject: CGRect?, attention: (CGRect) -> CGFloat) {
        guard let picture = p.panel.picture else { return ([], nil, { _ in 0 }) }
        let size = store.size(picture.asset)
        let rect = PageRenderer.pictureRect(p)
        let scene = store.scene(picture.asset)
        let faces = scene.faces.map {
            SceneInfo.Face(
                box: picture.pageRect($0.box, size: size, in: rect), mouth: picture.pagePoint($0.mouth, size: size, in: rect), name: $0.name
            )
        }
        .filter { p.outline.contains($0.box.center) }.sorted {
            comic.style.rightToLeft ? $0.box.midX > $1.box.midX : $0.box.midX < $1.box.midX
        }
        let subject = scene.subject.map { picture.pageRect($0, size: size, in: rect).intersection(p.bounds) }.flatMap {
            $0.isNull ? nil : $0
        }
        let placed = picture.placement(of: size, in: rect)
        return (
            faces, subject,
            { r in
                var u = CGRect(
                    x: (r.minX - placed.minX) / placed.width, y: (r.minY - placed.minY) / placed.height, width: r.width / placed.width,
                    height: r.height / placed.height)
                if picture.flipped { u.origin.x = 1 - u.maxX }
                return scene.attention(in: u)
            }
        )
    }

    /// Whom each speaker's tail should point at: first to speak, first in reading direction.
    func spots(_ lines: [Script.Line], _ p: PageLayout.PlacedPanel, _ faces: [SceneInfo.Face], _ subject: CGRect?, cast: Bool = false)
        -> [String: Spot]
    {
        var speakers: [String] = []
        for l in lines where !l.speaker.isEmpty && !speakers.contains(l.speaker) { speakers.append(l.speaker) }
        let off = Set(lines.filter(\.offPanel).map(\.speaker))
        let present = speakers.filter { !off.contains($0) }
        var out: [String: Spot] = [:]
        let b = p.bounds
        // Known faces first; everyone else takes the remaining faces in order.
        var free = faces
        for s in present {
            if let k = free.firstIndex(where: { $0.name == s }) {
                let f = free.remove(at: k)
                out[s] = Spot(tip: f.mouth, face: f.box)
            }
        }
        // Where everybody is known, nobody speaks with somebody else's mouth.
        if cast { free.removeAll { $0.name != nil } }
        for (i, s) in present.enumerated() where out[s] == nil {
            if !free.isEmpty {
                let f = free.removeFirst()
                out[s] = Spot(tip: f.mouth, face: f.box)
            } else if faces.isEmpty {
                let t = (CGFloat(comic.style.rightToLeft ? present.count - 1 - i : i) + 0.5) / CGFloat(present.count)
                let area =
                    subject
                    ?? CGRect(x: b.minX + b.width * 0.12, y: b.minY + b.height * 0.55, width: b.width * 0.76, height: b.height * 0.4)
                out[s] = Spot(tip: CGPoint(x: area.minX + area.width * t, y: area.minY + area.height * (subject == nil ? 0.35 : 0.28)))
            } else {
                out[s] = Spot(offPanel: true)
            }
        }
        for s in off { out[s] = Spot(offPanel: true) }
        return out
    }

    public func letter(_ p: PageLayout.PlacedPanel, _ lines: [Script.Line], with figures: [Sticker] = []) -> [Element] {
        guard !lines.isEmpty, !p.outline.isEmpty else { return [] }
        let (faces, subject, attention) = scenery(p, figures)
        let spots = spots(lines, p, faces, subject, cast: !figures.isEmpty)
        let style = comic.style
        var room = p.outline.inset(by: style.borderWidth / 2 + 4)
        // Where a panel runs off the paper, its words don't: whoever prints it cuts a little off.
        if p.panel.bleeds { room = room.clipped(to: comic.bounds.insetBy(dx: min(style.margin, 18), dy: min(style.margin, 18))) }
        let b = room.bounds
        guard b.width > 10, b.height > 10 else { return [] }
        let keepClear = faces.map { $0.box.insetBy(dx: -$0.box.width * 0.06, dy: -$0.box.height * 0.06) }

        // Smaller lettering only when the words would not fit otherwise.
        let spoken = lines.filter { $0.kind != .effect }
        var scale = 1.0
        while scale > 0.72 {
            let need = spoken.reduce(0) { sum, l -> CGFloat in
                guard case .balloon(let k) = l.kind else { return sum }
                let s = BalloonText(Balloon(kind: k, text: l.text, center: .zero, scale: scale), style: style).body
                return sum + s.width * s.height
            }
            if need < p.outline.area * 0.44 { break }
            scale -= 0.07
        }

        struct Item {
            var line: Script.Line
            var balloon: Balloon?
            var size: CGSize
            var spot: Spot?
        }
        var items: [Item] = []
        for l in lines {
            guard case .balloon(let k) = l.kind else { continue }
            var ball = Balloon(kind: k, text: l.text, center: .zero, speaker: l.speaker, scale: scale)
            var size = BalloonText(ball, style: style).body
            // A one-word shout fills its balloon.
            if k == .shout, l.text.filter({ $0 != "*" }).count <= 6 {
                let louder = Balloon(kind: k, text: l.text, center: .zero, speaker: l.speaker, scale: scale * 1.6)
                let big = BalloonText(louder, style: style).body
                if big.width < b.width * 0.5, big.height < b.height * 0.3 {
                    ball = louder
                    size = big
                }
            }
            if size.width > b.width * 0.94 {
                ball.width = Double(b.width * (k.isSaid ? 0.9 : 0.94))
                size = BalloonText(ball, style: style).body
            }
            // Spikes and puffs reach past the body.
            let reach = CGFloat(style.letteringSize * ball.scale) * (k == .shout ? 1.25 : k == .thought ? 0.7 : k == .electric ? 0.4 : 0)
            items.append(
                Item(
                    line: l, balloon: ball,
                    size: CGSize(width: min(size.width + reach * 2, b.width), height: min(size.height + reach * 2, b.height)),
                    spot: spots[l.speaker]))
        }

        // A narrow beam search over a grid of positions, one balloon at a time.
        struct Layout {
            var rects: [CGRect]
            var cost: CGFloat
        }
        var beam = [Layout(rects: [], cost: 0)]
        let across = b.width
        let down = b.height
        let ltr: CGFloat = style.rightToLeft ? -1 : 1
        for (i, item) in items.enumerated() {
            let w = item.size.width
            let h = item.size.height
            let isCaption = item.balloon?.kind.isSaid == false
            let xs = spread(b.minX + w / 2, b.maxX - w / 2, 11)
            let ys = spread(b.minY + h / 2, b.maxY - h / 2, 13)
            let isClosing = isCaption && i > 0 && i == items.count - 1
            var next: [Layout] = []
            for state in beam {
                for y in ys {
                    for x in xs {
                        let r = CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h)
                        var cost = state.cost
                        let body = max(r.area, 1)
                        for f in keepClear {
                            let o = r.insetBy(dx: w * 0.05, dy: h * 0.05).intersection(f).area
                            if o > 0 { cost += 500 + 1600 * o / max(f.area, 1) }
                        }
                        // Without a face to steer by, stay off whatever draws the eye.
                        cost += (faces.isEmpty ? 420 : 130) * attention(r)
                        for (j, old) in state.rects.enumerated() {
                            let related = items[j].line.speaker == item.line.speaker && !item.line.speaker.isEmpty
                            let o = r.insetBy(dx: related ? 3 : -3, dy: related ? 3 : -2).intersection(old).area
                            if o > 0 { cost += 700 + 4000 * o / body }
                        }
                        if i > 0, let last = state.rects.last, items[i - 1].line.speaker == item.line.speaker, !item.line.speaker.isEmpty {
                            // Two balloons from one speaker belong together, slightly staggered.
                            let gap = hypot(
                                max(0, abs(r.midX - last.midX) - (w + last.width) / 2),
                                max(0, abs(r.midY - last.midY) - (h + last.height) / 2))
                            cost += 520 * gap / min(across, down) + (abs(r.midX - last.midX) < w * 0.08 ? 25 : 0)
                            for f in keepClear where Self.segment(r.center, last.center, hits: f) { cost += 500 }
                        }
                        // Reading order: each balloon comes after the last, down the page or along it.
                        if let last = state.rects.last {
                            let before = last.midY / down + ltr * last.midX / across * 0.42
                            let now = y / down + ltr * x / across * 0.42
                            cost += 900 * max(0, before + 0.07 - now)
                            cost += 400 * max(0, (last.minY - r.minY) / down)
                        }
                        // Corners must stay inside slanted panels.
                        for c in [
                            CGPoint(x: r.minX + w * 0.12, y: r.minY + h * 0.12), CGPoint(x: r.maxX - w * 0.12, y: r.minY + h * 0.12),
                            CGPoint(x: r.minX + w * 0.12, y: r.maxY - h * 0.12), CGPoint(x: r.maxX - w * 0.12, y: r.maxY - h * 0.12),
                        ] where !room.contains(c) { cost += 420 }
                        if isCaption {
                            let corner =
                                isClosing
                                ? CGPoint(x: ltr > 0 ? b.maxX : b.minX, y: b.maxY) : CGPoint(x: ltr > 0 ? b.minX : b.maxX, y: b.minY)
                            cost += 240 * (abs(r.midX - corner.x) - w / 2) / across + 300 * (abs(r.midY - corner.y) - h / 2) / down
                        } else {
                            cost += 95 * (r.minY - b.minY) / down
                            if let tip = item.spot?.tip {
                                cost += 85 * abs(x - tip.x) / across + 45 * CGPoint(x: x, y: y).distance(to: tip) / hypot(across, down)
                                // Tails read best going down, and need somewhere to go. A long way isn't better, where we know how far up their hair goes.
                                if y > tip.y { cost += 60 }
                                if !figures.isEmpty { cost += 420 * max(0, (item.spot?.face?.minY ?? tip.y) - r.maxY - down * 0.16) / down }
                                if CGPoint(x: x, y: y).distance(to: tip) < h * 0.7 { cost += 120 }
                                // Thoughts need room for their bubbles.
                                if item.balloon?.kind == .thought, let f = item.spot?.face {
                                    let unit = CGFloat(style.letteringSize)
                                    let gap = hypot(
                                        max(0, max(f.minX - r.maxX, r.minX - f.maxX)), max(0, max(f.minY - r.maxY, r.minY - f.maxY)))
                                    cost += 90 * max(0, 1 - gap / (unit * 1.9))
                                }
                                for f in keepClear where !f.contains(tip) {
                                    if Self.segment(CGPoint(x: x, y: y), tip, hits: f) { cost += 260 }
                                }
                            }
                        }
                        next.append(Layout(rects: state.rects + [r], cost: cost))
                    }
                }
            }
            beam = Array(next.sorted { $0.cost < $1.cost }.prefix(10))
        }

        var out: [Element] = []
        var previous: (speaker: String, id: UUID, kind: Balloon.Kind)?
        let chosen = beam.first?.rects ?? []
        for (item, r) in zip(items, chosen) {
            guard var ball = item.balloon else { continue }
            ball.center = r.center
            if ball.kind.isSaid {
                if let last = previous, last.speaker == ball.speaker, !ball.speaker.isEmpty, last.kind == ball.kind, ball.kind == .speech {
                    ball.joinedTo = last.id
                } else if let spot = item.spot {
                    ball.tails = [tail(from: r, to: spot, in: p, kind: ball.kind)]
                }
                previous = (ball.speaker, ball.id, ball.kind)
            }
            out.append(.balloon(ball))
        }

        aimTails(&out, chosen, items.map { $0.line.speaker }, items.map(\.spot), p)

        for l in lines where l.kind == .effect {
            let links = zip(chosen, chosen.dropFirst()).enumerated().compactMap { i, pair in
                items[i].line.speaker == items[i + 1].line.speaker ? (pair.0.center, pair.1.center) : nil
            }
            let tails = out.flatMap { e -> [(CGPoint, CGPoint)] in
                if case .balloon(let b) = e { return b.tails.map { (b.center, $0.tip) } }
                return []
            }
            out.append(
                .effect(place(l.text, in: p, room: b, avoiding: keepClear, balloons: chosen, lines: links + tails, attention: attention)))
        }
        // Effects sit behind the balloons so speech is never covered.
        return out.filter {
            if case .effect = $0 { return true }
            return false
        }
            + out.filter {
                if case .effect = $0 { return false }
                return true
            }
    }

    /// In a run of joined balloons the tail belongs on the one with the clearest way to the speaker.
    private func aimTails(_ out: inout [Element], _ rects: [CGRect], _ speakers: [String], _ spots: [Spot?], _ p: PageLayout.PlacedPanel) {
        var i = 0
        func balloon(_ k: Int) -> Balloon? {
            if out.indices.contains(k), case .balloon(let b) = out[k] { return b }
            return nil
        }
        while i < out.count {
            var j = i + 1
            while let b = balloon(j), b.joinedTo != nil { j += 1 }
            defer { i = j }
            guard j - i > 1, let spot = spots[i], let tip = spot.tip else { continue }
            let group = i..<j
            let best = group.min { a, b in
                func cost(_ k: Int) -> CGFloat {
                    group.reduce(rects[k].center.distance(to: tip)) {
                        $0 + ($1 != k && Self.segment(rects[k].center, tip, hits: rects[$1]) ? 1000 : 0)
                    } + (rects[k].contains(tip) ? 5000 : 0)
                }
                return cost(a) < cost(b)
            }!
            for k in group {
                if case .balloon(var b) = out[k] {
                    b.tails = k == best ? [tail(from: rects[k], to: spot, in: p)] : []
                    out[k] = .balloon(b)
                }
            }
        }
    }

    func tail(from r: CGRect, to spot: Spot, in p: PageLayout.PlacedPanel, kind: Balloon.Kind = .speech) -> Tail {
        let c = r.center
        let b = p.bounds
        if spot.offPanel || spot.tip == nil {
            let right = c.x > b.midX
            return Tail(
                tip: CGPoint(x: right ? b.maxX - 2 : b.minX + 2, y: min(b.maxY - 10, r.maxY + b.height * 0.16)), bend: right ? -0.2 : 0.2)
        }
        var mouth = spot.tip!
        if spot.face == nil {
            // With no mouth to aim for, make sure the tail is long enough to be seen.
            let dx = mouth.x - c.x
            let dy = mouth.y - c.y
            let l = hypot(dx, dy)
            let unit = CGFloat(comic.style.letteringSize)
            let way = l < 1 ? CGVector(dx: 0, dy: 1) : CGVector(dx: dx / l, dy: dy / l)
            let rim = min(
                abs(way.dx) < 0.01 ? .infinity : r.width / 2 / abs(way.dx), abs(way.dy) < 0.01 ? .infinity : r.height / 2 / abs(way.dy))
            // Nor so long that it wanders off across the picture.
            let reach = min(max(l, rim + unit * 2.6), rim + unit * (p.panel.picture == nil ? 3 : 6))
            if reach != l { mouth = CGPoint(x: c.x + way.dx * reach, y: c.y + way.dy * reach) }
        }
        let unit = CGFloat(comic.style.letteringSize)
        guard let face = spot.face else {
            let d = max(c.distance(to: mouth), 1)
            let gap = min(unit * 0.5, d * 0.45)
            let tip = CGPoint(x: mouth.x + (c.x - mouth.x) / d * gap, y: mouth.y + (c.y - mouth.y) / d * gap)
            return Tail(tip: tip, bend: tip.x > c.x ? -0.28 : 0.28)
        }
        let tip = Self.tip(from: c, to: mouth, of: face, short: kind == .thought ? unit * 0.3 : 0, clear: kind == .thought ? 0.8 : 0.72)
        return Tail(tip: tip, bend: tip.x > c.x ? -0.28 : 0.28)
    }

    /// Where a tail that points at a mouth ends: where the face begins, so it covers neither eyes nor smile.
    /// It always gets some of the way, however close the balloon is: `clear` is how much of it may be left.
    public static func tip(from c: CGPoint, to mouth: CGPoint, of f: CGRect, short: CGFloat = 0, clear: CGFloat = 0.72) -> CGPoint {
        let d = max(c.distance(to: mouth), 1)
        let way = CGVector(dx: (c.x - mouth.x) / d, dy: (c.y - mouth.y) / d)
        let across = abs(way.dx) < 0.01 ? .infinity : ((way.dx > 0 ? f.maxX : f.minX) - mouth.x) / way.dx
        let down = abs(way.dy) < 0.01 ? .infinity : ((way.dy > 0 ? f.maxY : f.minY) - mouth.y) / way.dy
        let gap = max(min(f.height * 0.5, d * 0.45), min(min(across, down) + short, d * clear))
        return CGPoint(x: mouth.x + way.dx * gap, y: mouth.y + way.dy * gap)
    }

    private func place(
        _ text: String, in p: PageLayout.PlacedPanel, room b: CGRect, avoiding faces: [CGRect], balloons: [CGRect],
        lines: [(CGPoint, CGPoint)], attention: (CGRect) -> CGFloat
    ) -> SoundEffect {
        var e = EffectPreset.best(for: text).effect(text)
        let probe = EffectArt(e).reach(e)
        let fit = min(
            b.width * (e.burst == nil ? 0.66 : 0.86) / max(probe.width, 1), b.height * (e.burst == nil ? 0.30 : 0.42) / max(probe.height, 1)
        )
        e.size = max(12, min(e.size * 1.5, e.size * fit))
        let k = e.size / 64
        e.outlineWidth *= max(0.45, min(k, 1.2))
        e.depth *= max(0.4, min(k, 1.3))
        // Below a face there is somebody.
        let bodies = faces.map {
            CGRect(x: $0.midX - $0.width * 0.85, y: $0.maxY, width: $0.width * 1.7, height: $0.width * 2.6).intersection(b)
        }.filter { !$0.isNull && $0.area > 1 }
        var best = (cost: CGFloat.infinity, at: b.center, k: 1.0)
        // Smaller if that is what it takes to keep off the faces.
        for k in [1.0, 0.82, 0.66] {
            var trial = e
            trial.size *= k
            let size = EffectArt(trial).reach(trial).size
            let w = size.width
            let h = size.height + w * abs(sin(e.rotation)) * 0.7
            for y in spread(b.minY + h / 2, b.maxY - h / 2, 11) {
                for x in spread(b.minX + w / 2, b.maxX - w / 2, 9) {
                    let r = CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h)
                    var cost = CGFloat(1 - k) * 130
                    for f in faces {
                        let o = r.insetBy(dx: w * 0.04, dy: h * 0.06).intersection(f).area
                        if o > 0 { cost += 130 + 1100 * o / max(f.area, 1) }
                    }
                    for o in bodies { cost += 220 * r.intersection(o).area / min(o.area, r.area) }
                    for o in balloons { cost += 700 * r.intersection(o).area / max(o.area, 1) }
                    for l in lines where Self.segment(l.0, l.1, hits: r) { cost += 260 }
                    cost += 160 * attention(r)
                    cost += 24 * (1 - (y - b.minY) / b.height)
                    if cost < best.cost { best = (cost, CGPoint(x: x, y: y), k) }
                }
            }
        }
        e.size *= best.k
        e.outlineWidth *= best.k
        e.depth *= best.k
        e.center = best.at
        return e
    }

    private func spread(_ lo: CGFloat, _ hi: CGFloat, _ n: Int) -> [CGFloat] {
        hi <= lo ? [(lo + hi) / 2] : (0..<n).map { lo + (hi - lo) * CGFloat($0) / CGFloat(n - 1) }
    }

    static func segment(_ a: CGPoint, _ b: CGPoint, hits r: CGRect) -> Bool {
        (0...14).contains { i in
            let t = CGFloat(i) / 14
            return r.contains(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
        }
    }
}
