import CoreGraphics
import Foundation

// Pictures of a comic before there is one: somebody’s portrait, everybody together under the title, the poster of a kind of story.
// They are pages like any other, so what they promise is what comes out.

extension Comic {
    /// What stands behind somebody on a card, one after the other.
    static let cards: [(UInt32, UInt32)] = [
        (0xFFC93C, 0xFFE589), (0x6FCBF0, 0xC9ECFA), (0xF7A3B7, 0xFDDCE3), (0x93D6A4, 0xDCF3E0), (0xC3A8EA, 0xEADFFA), (0xFFB07A, 0xFFE0C7),
        (0x62D2C6, 0xCDF3EE),
    ]

    /// Somebody from the chest up, inked the way the comic is. `air` is the part of the card above their head.
    public func portrait(of name: String, _ size: CGSize, card: Int = 0, air: Double = 0.08, store: AssetStore, scale: CGFloat = 2)
        -> CGImage?
    {
        guard let m = member(name) else { return nil }
        var c = bare(size)
        c.cast = [m]
        let plain = [.noir, .manga].contains(style.look)
        let ink = plain ? (0xB9B9C2, 0xF4F4F6) : Self.cards[card % Self.cards.count]
        var staging = Staging(store)
        staging.stage(
            &c, page: 0, panels: Set(c.pages[0].root.panels.map(\.id)),
            .init(
                who: [name], shot: .close,
                backdrop: Backdrop(kind: .dots, front: Ink(hex: ink.0), back: Ink(hex: ink.1), focus: CGPoint(x: 0.5, y: 0.4)), air: air))
        return Exporter(c, store: store).bitmap(c.pages[0], scale: scale)
    }

    /// The front of the comic, as far as anybody can tell: everybody where the story starts, with their names, under the title.
    public func cover(_ size: CGSize, usual: Staging.Setting, tone: String, store: AssetStore, scale: CGFloat = 2) -> CGImage? {
        var c = bare(size)
        c.cast = Array(cast.prefix(6))
        let title = Self.lettered(
            self.title == "Untitled" ? "" : self.title,
            in: CGRect(x: size.width * 0.07, y: size.height * 0.055, width: size.width * 0.86, height: size.height * 0.24))
        if !c.cast.isEmpty {
            c.pages[0].role = .cover
            var staging = Staging(store, usual: usual, tone: tone)
            staging.stage(
                &c, page: 0, panels: Set(c.pages[0].root.panels.map(\.id)), .init(who: c.cast.map(\.name), setting: staging.now))
            // Of some people there is only a head. The name goes under the chin, not over the mouth.
            for var s in c.pages[0].figures {
                let low = (store.faces(of: s).map(\.box.maxY).max() ?? 0) - size.height * 0.915
                if low > 0 {
                    s.center.y -= low
                    c.pages[0].move(s, picture: store.size(s.asset))
                }
            }
        } else {
            c.pages[0].root.updateAllPanels { $0.backdrop = Backdrop(kind: .dots, front: Ink(hex: 0x6FCBF0), back: Ink(hex: 0xC9ECFA)) }
        }
        c.pages[0].elements += title.map(Element.effect) + names(on: c, size, store)
        return Exporter(c, store: store).bitmap(c.pages[0], scale: scale)
    }

    /// Everybody’s name at their feet, moved apart until none covers another.
    private func names(on c: Comic, _ size: CGSize, _ store: AssetStore) -> [Element] {
        var tags = c.pages[0].figures.compactMap { s -> Balloon? in
            guard let who = s.who else { return nil }
            let body = store.extent(s.asset).box
            let middle = s.pageRect(body, of: store.size(s.asset)).midX
            return Balloon(
                kind: .caption, text: who, center: CGPoint(x: middle, y: size.height * 0.955),
                scale: c.cast.count > 4 ? 1.3 : c.cast.count > 3 ? 1.6 : 2)
        }.sorted { $0.center.x < $1.center.x }
        let wide = tags.map { BalloonText($0, style: c.style).body.width }
        let gap: CGFloat = 6
        var x = gap
        for i in tags.indices {
            tags[i].center.x = max(tags[i].center.x, x + wide[i] / 2)
            x = tags[i].center.x + wide[i] / 2 + gap
        }
        x = size.width - gap
        for i in tags.indices.reversed() {
            tags[i].center.x = min(tags[i].center.x, x - wide[i] / 2)
            x = tags[i].center.x - wide[i] / 2 - gap
        }
        return tags.map(Element.balloon)
    }

    /// One borderless panel of this size, in the look of this comic.
    private func bare(_ size: CGSize) -> Comic {
        var c = Comic(size: PageSize(name: "Card", width: size.width, height: size.height))
        c.style = style
        c.style.margin = 0
        c.style.borderWidth = 0
        c.pages = [Page(root: .panel(Panel(border: .none)))]
        return c
    }

    /// From one line of a title to the next, for letters one point high.
    static let leading: CGFloat = 1.36

    /// A title in big letters, on as many lines as make it biggest. `like` has letters that the new ones should be like, whatever they say.
    static func lettered(_ title: String, in r: CGRect, most: CGFloat = 74, like: SoundEffect? = nil) -> [SoundEffect] {
        let words = title.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        let like = like ?? SoundEffect(text: "", center: .zero, size: 100, rotation: -0.035, shape: .straight, outlineWidth: 5.5, depth: 9)
        func wide(_ s: String) -> CGFloat {
            var e = like
            e.text = s
            e.size = 100
            e.rotation = 0
            return EffectArt(e).bounds.width / 100
        }
        // As evenly as the words allow.
        func broken(_ n: Int) -> [String] {
            let all = words.joined(separator: " ").count
            var lines = [[String]](repeating: [], count: n)
            var k = 0
            var used = 0
            for w in words {
                if k < n - 1, !lines[k].isEmpty, used + w.count / 2 > all * (k + 1) / n { k += 1 }
                lines[k].append(w)
                used += w.count + 1
            }
            return lines.filter { !$0.isEmpty }.map { $0.joined(separator: " ") }
        }
        let tries = (1...min(4, words.count)).map(broken).map { lines in
            (lines, min(r.width / max(lines.map(wide).max() ?? 1, 0.1), r.height / (CGFloat(lines.count) * leading), most))
        }
        let (lines, size) = tries.max { $0.1 < $1.1 }!
        return lines.enumerated().map { i, line in
            var e = like
            e.id = UUID()
            e.text = line
            e.center = CGPoint(x: r.midX, y: r.minY + size * leading * (CGFloat(i) + 0.5))
            e.size = size
            e.outlineWidth = max(2.4, like.outlineWidth / max(like.size, 1) * size)
            e.depth = like.depth == 0 ? 0 : max(2.5, like.depth / max(like.size, 1) * size)
            return e
        }
    }
}

extension StoryTemplate {
    /// What a story of this kind could look like from the outside.
    public func poster(_ size: CGSize, scale: CGFloat = 2) -> CGImage? {
        let store = AssetStore()
        var c = Comic(size: PageSize(name: "Poster", width: size.width, height: size.height))
        c.style.margin = 0
        c.style.borderWidth = 0
        c.style.look = .original
        guard let art = store.add(cover.picture(size)) else { return nil }
        c.pages = [Page(root: .panel(Panel(picture: Picture(asset: art), border: .none)))]
        c.pages[0].elements = Comic.lettered(
            name, in: CGRect(x: size.width * 0.07, y: size.height * 0.065, width: size.width * 0.86, height: size.height * 0.2)
        ).map(Element.effect)
        return Exporter(c, store: store).bitmap(c.pages[0], scale: scale)
    }
}
