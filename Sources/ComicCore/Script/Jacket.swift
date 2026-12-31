import CoreGraphics
import Foundation

// What goes around a story: its cover and its back. Both are pages like any other, so everything on them can be moved, written over
// or drawn anew. This only makes a good start.

extension Page.Role {
    public var name: String { self == .cover ? "Cover" : "Back Cover" }
}

extension Comic {
    /// Puts a cover on it, or a new one in place of the one it had.
    ///
    /// In front are the people of the story where it begins, or its best picture, with the title and whoever made it. At the back is the smallest
    /// of them, some words, and room for a barcode. `usual` and `tone` are for a script that doesn't say where it is or how it feels.
    public mutating func putOn(_ role: Page.Role, usual: Staging.Setting = .init(.home), tone: String = "", store: AssetStore) {
        var page = Page(root: .panel(Panel(border: .none, bleeds: true)), role: role)
        if let old = pages.first(where: { $0.role == role }) {
            page.id = old.id
            pages.removeAll { $0.role == role }
        }
        pages.insert(page, at: role == .cover ? 0 : pages.count)
        bind()
        guard let i = pages.firstIndex(where: { $0.role == role }), let p = layout(pages[i]).panels.first else { return }

        // Cut-outs go with cut-outs and paintings with paintings. A comic with neither yet gets its people already.
        let pictures = story.contains { pages[$0].root.panels.contains { $0.picture != nil } }
        let people = pictures && !pages.contains { !$0.figures.isEmpty } ? [] : players
        if !people.isEmpty { fillParts() }
        var staging = Staging(store, usual: Staging.opening(of: self, usual: usual), tone: tone)
        switch role {
        case .cover:
            var atTop = true
            if !people.isEmpty {
                staging.stage(&self, page: i, panels: [p.id], .init(who: people.prefix(6).map(\.name), setting: staging.now))
            } else if let best = best(for: p, store) {
                let picture = SmartLayout.framed(best.asset, in: p, store: store)
                pages[i].root.updatePanel(p.id) {
                    $0.picture = picture
                    $0.look = best.look
                    $0.lookStrength = best.strength
                }
                atTop = busy(titleRoom(atTop: true), picture, p, store) <= busy(titleRoom(atTop: false), picture, p, store) + 0.05
            } else {
                let c = Self.cards[1]
                pages[i].root.updatePanel(p.id) { $0.backdrop = Backdrop(kind: .dots, front: Ink(hex: c.0), back: Ink(hex: c.1)) }
            }
            pages[i].elements += titled(title, atTop: atTop).map(Element.effect)
            if let name = author?.trimmed, !name.isEmpty { pages[i].elements.append(.effect(signed(name, atTop: !atTop))) }
        case .back:
            // The same color every time for the same comic.
            var dice = Dice(title.unicodeScalars.reduce(0) { $0 &* 31 &+ UInt64($1.value) })
            let c = [.noir, .manga].contains(style.look) ? (0xD2D2D8, 0xF4F4F6) : Self.cards[Int(dice.next() * Double(Self.cards.count))]
            let backdrop = Backdrop(kind: .dots, front: Ink(hex: c.0), back: Ink(hex: c.1), focus: CGPoint(x: 0.3, y: 0.78))
            pages[i].root.updatePanel(p.id) { $0.backdrop = backdrop }
            if let smallest = people.enumerated().min(by: { ($0.1.stature, $0.0) < ($1.1.stature, $1.0) })?.1 {
                staging.stage(&self, page: i, panels: [p.id], .init(who: [smallest.name], backdrop: backdrop))
            }
            pages[i].elements.append(
                .balloon(
                    Balloon(
                        kind: .plain, text: opening ?? title, center: CGPoint(x: size.width / 2, y: size.height * 0.24),
                        width: size.width * 0.76,
                        scale: 24 * min(size.width, size.height) / 477 / (style.storybook?.size ?? style.letteringSize))))
        }
    }

    /// Whoever is in the story. Somebody can be in the cast and never come up.
    private var players: [CastMember] {
        var seen = Set(story.flatMap { pages[$0].figures.compactMap(\.who) })
        for p in Script(parsing: script).pages.flatMap(\.panels) {
            if Staging.says(p.description, Staging.everybody) { return cast }
            seen.formUnion(p.lines.map(\.speaker))
            seen.formUnion(named(in: p.description))
        }
        let some = cast.filter { seen.contains($0.name) }
        return some.isEmpty ? cast : some
    }

    /// What the story opens with, which is how people decide whether to read on.
    private var opening: String? {
        for l in Script(parsing: script).pages.flatMap(\.panels).flatMap(\.lines) where l.kind != .effect && l.text.count < 160 {
            return l.kind == .balloon(.caption) ? l.text : "“" + l.text + "”"
        }
        return nil
    }

    // MARK: The picture

    /// The picture that makes the best cover: one that fills the page without losing much, sharp enough for it, and with somebody in it.
    private func best(for p: PageLayout.PlacedPanel, _ store: AssetStore) -> (asset: String, look: Look?, strength: Double)? {
        let r = PageRenderer.pictureRect(p)
        var seen: Set<String> = []
        var best: (score: CGFloat, panel: Panel)?
        for (n, panel) in story.flatMap({ pages[$0].root.panels }).enumerated() {
            guard let asset = panel.picture?.asset, seen.insert(asset).inserted else { continue }
            let s = store.size(asset)
            guard s.width > 0, s.height > 0, r.width > 0, r.height > 0 else { continue }
            let shape = (s.width / s.height) / (r.width / r.height)
            let kept = min(shape, 1 / shape)
            let sharp = min(1, min(s.width / r.width, s.height / r.height) / 2)
            // Of two that are as good, the earlier one: a cover shouldn't give away the end.
            let score = kept + sharp * 0.5 + (store.scene(asset).faces.isEmpty ? 0 : 0.35) - CGFloat(n) * 0.01
            if score > best?.score ?? 0 { best = (score, panel) }
        }
        return best.flatMap { b in b.panel.picture.map { ($0.asset, b.panel.look, b.panel.lookStrength) } }
    }

    /// How much there is to see in this part of the page. A face is worth more than anything.
    private func busy(_ r: CGRect, _ picture: Picture, _ p: PageLayout.PlacedPanel, _ store: AssetStore) -> CGFloat {
        let all = picture.placement(of: store.size(picture.asset), in: PageRenderer.pictureRect(p))
        guard all.width > 0, all.height > 0 else { return 0 }
        let part = CGRect(
            x: (r.minX - all.minX) / all.width, y: (r.minY - all.minY) / all.height, width: r.width / all.width,
            height: r.height / all.height)
        let scene = store.scene(picture.asset)
        return scene.attention(in: part) + (scene.faces.contains { $0.box.intersects(part) } ? 1 : 0)
    }

    // MARK: The title and whoever made it

    private func titleRoom(atTop: Bool) -> CGRect {
        let h = size.height * 0.25
        return CGRect(x: size.width * 0.07, y: atTop ? size.height * 0.055 : size.height * 0.945 - h, width: size.width * 0.86, height: h)
    }

    /// The title in letters as big as the page has room for.
    private func titled(_ title: String, atTop: Bool, like: SoundEffect? = nil) -> [SoundEffect] {
        let room = titleRoom(atTop: atTop)
        var lines = Self.lettered(title, in: room, most: size.height * 0.16, like: like)
        // At the bottom it ends where it would have started at the top.
        if !atTop, let last = lines.last {
            let low = room.maxY - last.center.y - last.size * Self.leading / 2
            for k in lines.indices { lines[k].center.y += low }
        }
        return lines
    }

    /// A name for the other end of the cover, small enough that the title stays the title.
    private func signed(_ name: String, atTop: Bool) -> SoundEffect {
        let s = nameSize(name)
        return SoundEffect(
            text: name, center: CGPoint(x: size.width / 2, y: size.height * (atTop ? 0.05 : 0.955)), size: s, rotation: 0, shape: .straight,
            top: .white, bottom: .white, outlineWidth: max(1.6, s * 0.1), halo: nil, depth: 0)
    }
    private func nameSize(_ name: String) -> CGFloat {
        let wide = EffectArt(SoundEffect(text: name, center: .zero, size: 100, rotation: 0, shape: .straight)).bounds.width / 100
        return min(size.height * 0.032, size.width * 0.8 / max(wide, 0.1))
    }

    /// The comic is called something else now, so its cover says that. Whatever somebody did to the letters there, the new ones are like them.
    /// A cover that says something of its own keeps it.
    mutating func retitle(from old: String) {
        guard let i = front else { return }
        let blank = old.trimmed.isEmpty
        guard let now = blank ? [] : lines(saying: old, on: pages[i]), blank || !now.isEmpty else { return }
        guard let first = now.first else {
            pages[i].elements += titled(title, atTop: true).map(Element.effect)
            return
        }
        func middle(_ of: [SoundEffect]) -> CGPoint {
            CGPoint(x: of.map(\.center.x).reduce(0, +) / CGFloat(of.count), y: of.map(\.center.y).reduce(0, +) / CGFloat(of.count))
        }
        let there = middle(now)
        let atTop = there.y < size.height / 2
        let was = titled(old, atTop: atTop, like: first)
        var new = titled(title, atTop: atTop, like: first)
        guard let usual = was.first else { return }
        let from = middle(was)
        let widest = new.map { EffectArt($0).bounds.width }.max() ?? 1
        let k = min(first.size / max(usual.size, 1), size.width * 0.96 / max(widest, 1))
        for n in new.indices {
            new[n].center = CGPoint(x: there.x + (new[n].center.x - from.x) * k, y: there.y + (new[n].center.y - from.y) * k)
            new[n].size *= k
            new[n].outlineWidth *= k
            new[n].depth *= k
            if now.indices.contains(n) { new[n].id = now[n].id }
        }
        let at = pages[i].elements.firstIndex { $0.id == first.id } ?? pages[i].elements.count
        let gone = Set(now.map(\.id))
        pages[i].elements.removeAll { gone.contains($0.id) }
        pages[i].elements.insert(contentsOf: new.map(Element.effect), at: min(at, pages[i].elements.count))
    }

    /// Somebody else made it now, or nobody says who.
    mutating func sign(from old: String?) {
        guard let i = front else { return }
        let name = author?.trimmed ?? ""
        let before = old?.trimmed ?? ""
        guard name != before else { return }
        if before.isEmpty {
            let atTop = lines(saying: title, on: pages[i])?.first.map { $0.center.y > size.height / 2 } ?? false
            pages[i].elements.append(.effect(signed(name, atTop: atTop)))
            return
        }
        guard let e = lines(saying: before, on: pages[i])?.first, let k = pages[i].elements.firstIndex(where: { $0.id == e.id }) else {
            return
        }
        guard !name.isEmpty else {
            pages[i].elements.remove(at: k)
            return
        }
        var new = e
        let grown = nameSize(name) / max(nameSize(before), 1)
        new.text = name
        new.size *= grown
        new.outlineWidth *= grown
        pages[i].elements[k] = .effect(new)
    }

    /// The big letters that say something, line by line. nil when nothing on the page does.
    private func lines(saying text: String, on page: Page) -> [SoundEffect]? {
        let words = text.split(whereSeparator: \.isWhitespace)
        let all = page.elements.compactMap { e -> SoundEffect? in if case .effect(let x) = e { x } else { nil } }
        for a in all.indices where !words.isEmpty {
            var left = words[...]
            for b in a..<all.count {
                let part = all[b].text.split(whereSeparator: \.isWhitespace)
                guard !part.isEmpty, left.starts(with: part) else { break }
                left = left.dropFirst(part.count)
                if left.isEmpty { return Array(all[a...b]) }
            }
        }
        return nil
    }
}

extension CastMember {
    /// Animals before children before everybody else.
    fileprivate var stature: Int {
        switch photos.isEmpty ? player?.build ?? build : build {
        case .pet: 0
        case .child: 1
        case .grown: 2
        }
    }
}

extension String {
    fileprivate var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
