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
    /// of them, some words, and room for a barcode. `saying` is what those words are, if somebody wrote them. `showing` is what is going to be
    /// drawn there, so until then there is nothing but a note of it. `usual` and `tone` are for a script that doesn't say where it is or how it
    /// feels.
    public mutating func putOn(
        _ role: Page.Role, saying: String? = nil, showing: String? = nil, usual: Staging.Setting = .init(.home), tone: String = "",
        store: AssetStore
    ) {
        // Other words for the back don't take away what somebody has put there.
        if role == .back, showing == nil, let saying, let i = back, pages[i].root.panels.contains(where: { $0.picture != nil }),
            let k = pages[i].elements.firstIndex(where: { if case .balloon(let b) = $0 { b.kind == .plain } else { false } }),
            case .balloon(let old) = pages[i].elements[k]
        {
            var new = blurb(saying, on: .white)
            (new.id, new.font, new.textColor) = (old.id, old.font, old.textColor)
            pages[i].elements[k] = .balloon(new)
            return
        }
        var page = Page(root: .panel(Panel(border: .none, bleeds: true)), role: role)
        var words = saying
        if let old = pages.first(where: { $0.role == role }) {
            page.id = old.id
            // What a book is about has been written by somebody. How a comic opens can be looked up again.
            if words == nil, isBook { words = old.elements.lazy.compactMap { if case .balloon(let b) = $0 { b.text } else { nil } }.first }
            pages.removeAll { $0.role == role }
        }
        pages.insert(page, at: role == .cover ? 0 : pages.count)
        bind()
        guard let i = pages.firstIndex(where: { $0.role == role }), let p = layout(pages[i]).panels.first else { return }

        // Cut-outs go with cut-outs and paintings with paintings. A comic with neither yet gets its people already.
        let pictures = story.contains { pages[$0].root.panels.contains { $0.picture != nil } }
        let people = showing != nil || (pictures && !pages.contains { !$0.figures.isEmpty }) ? [] : players
        if !people.isEmpty { fillParts() }
        var staging = Staging(store, usual: Staging.opening(of: self, usual: usual), tone: tone)
        switch role {
        case .cover:
            var atTop = true
            if let showing {
                pages[i].root.updatePanel(p.id) { $0.note = showing }
            } else if !people.isEmpty {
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
            pages[i].elements += lettered(pages[i], atTop: atTop, store)
        case .back:
            let backdrop = behind(store)
            pages[i].root.updatePanel(p.id) {
                $0.backdrop = backdrop
                $0.note = showing ?? ""
            }
            if let smallest = people.enumerated().min(by: { ($0.1.stature, $0.0) < ($1.1.stature, $1.0) })?.1 {
                staging.stage(&self, page: i, panels: [p.id], .init(who: [smallest.name], backdrop: backdrop))
            }
            pages[i].elements.append(.balloon(blurb(words ?? opening ?? title, on: backdrop.front)))
        }
    }

    /// What the back is made of where nobody has put a picture.
    private func behind(_ store: AssetStore) -> Backdrop {
        guard !isBook else {
            // Printers want nothing but a color where the barcode goes, and the one the front ends in goes all the way around.
            let ink = calm(store)
            return Backdrop(kind: .flat, front: ink, back: ink, focus: Self.ours)
        }
        // The same color every time for the same comic.
        var dice = Dice(title.unicodeScalars.reduce(0) { $0 &* 31 &+ UInt64($1.value) })
        let c = [.noir, .manga].contains(style.look) ? Self.gray : Self.cards[Int(dice.next() * Double(Self.cards.count))]
        return Backdrop(kind: .dots, front: Ink(hex: c.0), back: Ink(hex: c.1), focus: Self.ours)
    }
    /// Nobody sees where a color or a card of dots points. It tells one that was made here from one that somebody chose.
    private static let ours = CGPoint(x: 0.3, y: 0.78)
    private static let gray: (UInt32, UInt32) = (0xD2D2D8, 0xF4F4F6)

    /// The front is set in other letters now, and the back goes along, as far as it is still the way it was made.
    private mutating func turnBack(from old: Comic, store: AssetStore) {
        guard let i = back, let panel = pages[i].root.panels.first else { return }
        let was = panel.backdrop
        let isOurs =
            was.kind == .flat
            ? was.front == was.back
            : was.kind == .dots && (Self.cards + [Self.gray]).contains { Ink(hex: $0.0) == was.front && Ink(hex: $0.1) == was.back }
        guard panel.picture == nil, isOurs, was.focus == Self.ours else { return }
        let now = behind(store)
        pages[i].root.updatePanel(panel.id) { $0.backdrop = now }
        for k in pages[i].elements.indices {
            guard case .balloon(var b) = pages[i].elements[k] else { continue }
            let (made, new) = (old.blurb(b.text, on: was.front), blurb(b.text, on: now.front))
            guard b.kind == .plain, b.font == made.font, b.textColor == made.textColor else { continue }
            (b.font, b.textColor) = (new.font, new.textColor)
            if b.center == made.center, b.width == made.width, b.scale == made.scale {
                (b.center, b.width, b.scale) = (new.center, new.width, new.scale)
            }
            pages[i].elements[k] = .balloon(b)
        }
    }

    /// What it says at the back, as large as it can be while everything stays above the barcode.
    private func blurb(_ text: String, on ink: Ink) -> Balloon {
        var b = Balloon(kind: .plain, text: text, center: CGPoint(x: size.width / 2, y: size.height * 0.24), width: size.width * 0.76)
        let k = min(size.width, size.height) / 477
        if isBook {
            let letters = suited(style.titles ?? .comic, to: Ground(ink))
            b.font = letters.under.font
            b.textColor = letters.under.top
            b.width = size.width * 0.78
        }
        let usual = style.storybook?.size ?? style.letteringSize
        let top = size.height * 0.1
        let room = max(size.height - top - Self.barcode, size.height * 0.4)
        var points = (isBook ? 18 : 24) * k
        repeat {
            b.scale = points / usual
            points -= 0.5
        } while points > 7 && BalloonText(b, style: style).body.height > room
        b.center.y = max(b.center.y, top + BalloonText(b, style: style).body.height / 2)
        return b
    }
    /// How much of the bottom of a back cover isn't ours. Barcodes are 1.2 inches high, and stay a quarter of an inch away from everything.
    static let barcode: CGFloat = 1.7 * 72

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

    private var isBook: Bool { style.isBookish }

    /// Whose letters to use: those of a comic, like some there are already, or those of a book.
    private enum Hand { case comic(SoundEffect?), book(TitleStyle.Letters) }
    private typealias TitleLine = (letters: SoundEffect, part: TitleStyle.Part)

    private func titleRoom(atTop: Bool) -> CGRect {
        let h = size.height * (isBook ? 0.3 : 0.25)
        let edge = size.height * (isBook ? 0.065 : 0.055)
        return CGRect(x: size.width * 0.07, y: atTop ? edge : size.height - edge - h, width: size.width * 0.86, height: h)
    }

    /// The title in letters as big as the page has room for.
    private func titled(_ title: String, atTop: Bool, _ hand: Hand) -> [TitleLine] {
        let room = titleRoom(atTop: atTop)
        switch hand {
        case .book(let letters): return Self.set(title, letters, in: room, most: size.height * 0.15, atTop: atTop)
        case .comic(let like):
            var lines = Self.lettered(title, in: room, most: size.height * 0.16, like: like)
            // At the bottom it ends where it would have started at the top.
            if !atTop, let last = lines.last {
                let low = room.maxY - last.center.y - last.size * Self.leading / 2
                for k in lines.indices { lines[k].center.y += low }
            }
            return lines.map { ($0, .title) }
        }
    }

    /// A name for the other end of the cover, small enough that the title stays the title.
    private func signed(_ name: String, atTop: Bool, _ hand: Hand) -> SoundEffect {
        if case .book(let letters) = hand {
            var e = letters.name.sized(nameSize(name, letters.name))
            e.id = UUID()
            e.text = name
            e.center = CGPoint(x: size.width / 2, y: size.height * (atTop ? 0.065 : 0.94) + (atTop ? e.size : 0) - EffectArt(e).baseline)
            return e
        }
        let e = SoundEffect(
            text: name, center: CGPoint(x: size.width / 2, y: size.height * (atTop ? 0.05 : 0.955)), size: 100, rotation: 0,
            shape: .straight, top: .white, bottom: .white, halo: nil, depth: 0)
        let s = nameSize(name, e)
        var small = e.sized(s)
        small.outlineWidth = max(1.6, s * 0.1)
        return small
    }
    private func nameSize(_ name: String, _ like: SoundEffect) -> CGFloat {
        var e = like.sized(100)
        e.text = name
        e.rotation = 0
        return min(size.height * (isBook ? 0.026 : 0.032), size.width * 0.8 / max(EffectArt(e).bounds.width / 100, 0.1))
    }

    /// What a cover says, in letters that can be read on this one.
    private func lettered(_ page: Page, atTop: Bool, _ store: AssetStore) -> [Element] {
        let name = author?.trimmed ?? ""
        guard isBook, let kind = style.titles else {
            return
                (titled(title, atTop: atTop, .comic(nil)).map(\.letters)
                + (name.isEmpty ? [] : [signed(name, atTop: !atTop, .comic(nil))])).map(Element.effect)
        }
        let image = bare(page, store)
        let whole = ground(image, bounds)
        /// Both are as large, so they are set once to see where they come, and then for what is there.
        func hand(_ trial: [SoundEffect]) -> Hand {
            .book(suited(kind, to: ground(image, Self.around(trial)), on: whole))
        }
        let any = Hand.book(kind.letters(light: true))
        var out = titled(title, atTop: atTop, hand(titled(title, atTop: atTop, any).map(\.letters))).map(\.letters)
        if !name.isEmpty { out.append(signed(name, atTop: !atTop, hand([signed(name, atTop: !atTop, any)]))) }
        return out.map(Element.effect)
    }

    /// Sets what the covers say in the letters of a style, for whatever picture is there by now. A cover without the title on it keeps what it
    /// says, where it says it, in those letters.
    public mutating func entitle(in kind: TitleStyle, store: AssetStore) {
        let old = self
        style.titles = kind == .comic ? nil : kind
        entitleFront(in: kind, store: store)
        turnBack(from: old, store: store)
    }

    private mutating func entitleFront(in kind: TitleStyle, store: AssetStore) {
        guard let i = front else { return }
        let now = lines(saying: title, on: pages[i]) ?? []
        let by = author.flatMap { lines(saying: $0, on: pages[i]) } ?? []
        guard let first = now.first else {
            let all = pages[i].elements.compactMap { if case .effect(let x) = $0 { x } else { nil } }
            guard let largest = all.map(\.size).max() else {
                pages[i].elements += lettered(pages[i], atTop: true, store)
                return
            }
            let image = isBook ? bare(pages[i], store) : nil
            let whole = ground(image, bounds)
            for k in pages[i].elements.indices {
                guard case .effect(let old) = pages[i].elements[k] else { continue }
                let there = EffectArt(old).bounds.offsetBy(dx: old.center.x, dy: old.center.y)
                let isTitle = old.size > largest * 0.6
                var e: SoundEffect
                if isBook {
                    let letters = suited(kind, to: ground(image, there), on: whole)
                    e = (isTitle ? letters.title : letters.name).sized(old.size)
                } else {
                    e = isTitle ? Self.lettered("A", in: bounds)[0].sized(old.size) : signed("A", atTop: true, .comic(nil)).sized(old.size)
                }
                e.id = old.id
                e.text = old.text
                e.center = old.center
                pages[i].elements[k] = .effect(e)
            }
            return
        }
        let gone = Set((now + by).map(\.id))
        pages[i].elements.removeAll { gone.contains($0.id) }
        pages[i].elements += lettered(pages[i], atTop: first.center.y < size.height / 2, store)
    }

    /// What there is to see on a panel. The same picture a little further to the left is still the same.
    private struct Sight: Equatable { var asset: String?, look: Look?, strength: Double, backdrop: Backdrop }
    private func sights(_ i: Int?) -> [Sight] {
        guard let i else { return [] }
        return pages[i].root.panels.map {
            Sight(asset: $0.picture?.asset, look: $0.look ?? style.look, strength: $0.lookStrength, backdrop: $0.backdrop)
        }
    }
    private var saidInFront: [Element] { front.map { pages[$0].elements.filter { !$0.isSticker } } ?? [] }

    /// Whether a cover has another picture than it had, behind the same letters.
    public func hasNewSight(since old: Comic) -> Bool { hasNewFront(since: old) || hasNewBack(since: old) }
    private func hasNewFront(since old: Comic) -> Bool {
        isBook && style.titles == old.style.titles && front != nil && old.front != nil && saidInFront == old.saidInFront
            && sights(front) != old.sights(old.front)
    }
    private func hasNewBack(since old: Comic) -> Bool {
        guard isBook, style.titles == old.style.titles, let i = back, let j = old.back else { return false }
        return pages[i].elements == old.pages[j].elements && sights(i) != old.sights(j)
    }

    /// Letters that go by the picture behind them go by the new one, light or dark, and so does the back. Those that somebody gave a color keep it.
    public mutating func relight(since old: Comic, store: AssetStore) {
        if hasNewBack(since: old) { relightBack(store) }
        if hasNewFront(since: old) { relightFront(since: old, store) }
    }

    private mutating func relightBack(_ store: AssetStore) {
        guard let kind = style.titles, let i = back else { return }
        let image = bare(pages[i], store)
        let usual = [true, false].map { kind.letters(light: $0).under }
        for k in pages[i].elements.indices {
            guard case .balloon(var b) = pages[i].elements[k], b.kind == .plain,
                usual.contains(where: { $0.font == b.font && $0.top == b.textColor })
            else { continue }
            let body = BalloonText(b, style: style).body
            let there = CGRect(x: b.center.x - body.width / 2, y: b.center.y - body.height / 2, width: body.width, height: body.height)
            b.textColor = suited(kind, to: ground(image, there.intersection(bounds)), on: ground(image, bounds)).under.top
            pages[i].elements[k] = .balloon(b)
        }
    }

    private mutating func relightFront(since old: Comic, _ store: AssetStore) {
        guard let kind = style.titles, let i = front else { return }
        let image = bare(pages[i], store)
        let whole = ground(image, bounds)
        let usual = [true, false].map { kind.letters(light: $0) }
        /// Which part of the style some letters look like. nil when somebody changed their color.
        func part(_ e: SoundEffect) -> TitleStyle.Part? {
            guard e.isSetLikeABook, e.top == e.bottom, e.halo.map(TitleStyle.glows.contains) ?? true else { return nil }
            let some = TitleStyle.Part.allCases.filter { p in usual.contains { $0[p].top == e.top } }
            return some.first { p in usual.contains { $0[p].font == e.font && $0[p].bold == e.bold } } ?? some.first
        }
        let title = lines(saying: self.title, on: pages[i]) ?? []
        let set = titled(self.title, atTop: true, .book(usual[0])).map(\.part)
        let by = author.flatMap { lines(saying: $0, on: pages[i]) } ?? []
        // The lines of a title are one thing, and get one color.
        var all = [(title, set.count == title.count ? set : title.map { _ in .title }), (by, by.map { _ in .name })]
        let known = Set((title + by).map(\.id))
        for case .effect(let e) in saidInFront where !known.contains(e.id) { all.append(([e], [part(e) ?? .under])) }
        for (letters, parts) in all where !letters.isEmpty {
            let now = suited(kind, to: ground(image, Self.around(letters)), on: whole)
            for (e, p) in zip(letters, parts) where part(e) != nil {
                guard let k = pages[i].elements.firstIndex(where: { $0.id == e.id }) else { continue }
                var x = e
                (x.top, x.bottom, x.outline, x.halo, x.glows) = (now[p].top, now[p].bottom, now[p].outline, now[p].halo, now[p].glows)
                pages[i].elements[k] = .effect(x)
            }
        }
        turnBack(from: old, store: store)
    }

    /// Something else a book says on its cover, in the letters of whoever wrote it. nil on pages that aren't set like a book.
    func quiet(_ text: String, on page: Page, at: CGPoint, store: AssetStore) -> SoundEffect? {
        guard isBook, page.role != nil, let kind = style.titles else { return nil }
        let image = bare(page, store)
        func put(_ like: SoundEffect) -> SoundEffect {
            var e = like.sized(100)
            e.id = UUID()
            e.text = text
            e = e.sized(min(size.height * 0.022, size.width * 0.8 / max(EffectArt(e).bounds.width / 100, 0.1)))
            e.center = at
            return e
        }
        let there = EffectArt(put(kind.letters(light: true).under)).bounds.offsetBy(dx: at.x, dy: at.y)
        return put(suited(kind, to: ground(image, there), on: ground(image, bounds)).under)
    }

    /// A color for the back and the spine: the one the front ends in, made calm enough to read words on.
    private func calm(_ store: AssetStore) -> Ink {
        guard let i = front, let image = bare(pages[i], store) else { return Ink(hex: 0x22304A) }
        let wide = CGFloat(image.width)
        let edge = CGRect(x: style.rightToLeft ? wide * 0.9 : 0, y: 0, width: max(1, wide * 0.1), height: CGFloat(image.height))
        guard let part = image.cropping(to: edge.integral), let most = Ink(mostOf: part) else { return Ink(hex: 0x22304A) }
        let isDark = Ground(most).dark < 0.2
        let letters = (style.titles ?? .classic).letters(light: isDark).under.top
        var ink = most
        for _ in 0..<20 where Ground(ink).contrast(letters) < 8 {
            ink = isDark ? ink.mixed(with: .black, 0.08) : ink.mixed(with: .white, 0.08)
        }
        return ink
    }

    /// The letters that are on the cover, to set others like them. Whatever somebody did to them comes along.
    private func hand(of now: [SoundEffect], saying old: String, atTop: Bool) -> Hand {
        guard isBook, let kind = style.titles, let first = now.first else { return .comic(now.first) }
        var k = kind.letters(light: Ground(first.top).dark > 0.35)
        let parts = titled(old, atTop: atTop, .book(k)).map(\.part)
        func like(_ part: TitleStyle.Part) -> SoundEffect? {
            parts.count == now.count ? zip(parts, now).first { $0.0 == part }?.1 : part == .title ? first : nil
        }
        guard let title = like(.title) else { return .book(k) }
        k.title = title.sized(100)
        if let s = like(.small) { k.small = s.sized(s.size / max(title.size, 1) * 100) }
        if let u = like(.under) { k.under = u.sized(100) }
        return .book(k)
    }

    /// The comic is called something else now, so its cover says that. Whatever somebody did to the letters there, the new ones are like them.
    /// A cover that says something of its own keeps it.
    mutating func retitle(from old: String) {
        // A back that has nothing to say yet says that, too.
        if let b = back {
            for k in pages[b].elements.indices {
                if case .balloon(var said) = pages[b].elements[k], said.kind == .plain, said.text == old {
                    said.text = title
                    pages[b].elements[k] = .balloon(said)
                }
            }
        }
        guard let i = front else { return }
        let blank = old.trimmed.isEmpty
        guard let now = blank ? [] : lines(saying: old, on: pages[i]), blank || !now.isEmpty else { return }
        guard let first = now.first else {
            let fresh = isBook ? Hand.book(style.titles!.letters(light: true)) : .comic(nil)
            pages[i].elements += titled(title, atTop: true, fresh).map { .effect($0.letters) }
            return
        }
        func middle(_ of: [SoundEffect]) -> CGPoint {
            CGPoint(x: of.map(\.center.x).reduce(0, +) / CGFloat(of.count), y: of.map(\.center.y).reduce(0, +) / CGFloat(of.count))
        }
        let there = middle(now)
        let atTop = there.y < size.height / 2
        let same = hand(of: now, saying: old, atTop: atTop)
        let was = titled(old, atTop: atTop, same)
        var new = titled(title, atTop: atTop, same).map(\.letters)
        guard let n = was.firstIndex(where: { $0.part == .title }) else { return }
        let from = middle(was.map(\.letters))
        let widest = new.map { EffectArt($0).bounds.width }.max() ?? 1
        let k = min(now[min(n, now.count - 1)].size / max(was[n].letters.size, 1), size.width * 0.96 / max(widest, 1))
        for n in new.indices {
            let center = CGPoint(x: there.x + (new[n].center.x - from.x) * k, y: there.y + (new[n].center.y - from.y) * k)
            new[n] = new[n].sized(new[n].size * k)
            new[n].center = center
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
            let said = lines(saying: title, on: pages[i])?.first
            var like = Hand.comic(nil)
            if isBook, let kind = style.titles {
                var letters = kind.letters(light: said.map { Ground($0.top).dark > 0.35 } ?? true)
                letters.name.halo = said?.halo
                letters.name.glows = said?.glows
                like = .book(letters)
            }
            pages[i].elements.append(.effect(signed(name, atTop: said.map { $0.center.y > size.height / 2 } ?? false, like)))
            return
        }
        guard let e = lines(saying: before, on: pages[i])?.first, let k = pages[i].elements.firstIndex(where: { $0.id == e.id }) else {
            return
        }
        guard !name.isEmpty else {
            pages[i].elements.remove(at: k)
            return
        }
        var new = e.sized(e.size * nameSize(name, e) / max(nameSize(before, e), 1))
        new.text = name
        pages[i].elements[k] = .effect(new)
    }

    /// The big letters that say something, line by line. nil when nothing on the page does.
    private func lines(saying text: String, on page: Page) -> [SoundEffect]? {
        // Books drop the mark between a title and what goes below it.
        func said(_ s: String) -> [Substring] {
            s.split(whereSeparator: \.isWhitespace).map { $0.hasSuffix(":") ? $0.dropLast() : $0 }.filter {
                $0 != "–" && $0 != "—" && !$0.isEmpty
            }
        }
        let words = said(text)
        let all = page.elements.compactMap { e -> SoundEffect? in if case .effect(let x) = e { x } else { nil } }
        for a in all.indices where !words.isEmpty {
            var left = words[...]
            for b in a..<all.count {
                let part = said(all[b].text)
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
