import CoreGraphics
import Foundation

/// How a storybook sets the words under its pictures.
public struct Storybook: Codable, Equatable, Hashable, Sendable {
    public var font = "Baskerville"
    public var size: Double = 18
    public init() {}

    /// Letters as large on this page as they would be on a small one.
    public init(for page: PageSize) { size = min(28, max(13, (min(page.width, page.height) / 477 * 18).rounded())) }
}

extension ComicStyle {
    /// For a storybook that is about to be laid out with one picture to a page. Those are large, so what is said in them is too.
    public mutating func tellStories(on page: PageSize) {
        storybook = Storybook(for: page)
        letteringSize = min(22, max(10.5, (min(page.width, page.height) / 477 * 14.5).rounded()))
    }
}

extension Script {
    /// The same story with a page for every picture, the way a storybook has it.
    public var pageByPage: Script {
        var s = self
        s.pages = pages.flatMap { p in p.panels.map { Page(panels: [$0]) } }
        return s
    }

    /// And the way back: a few pictures to every page. Only where each had a page of its own, since anything else was laid out by somebody.
    public func gathered(_ most: Int) -> Script {
        guard pages.count > 2, pages.allSatisfy({ $0.panels.count < 2 }) else { return self }
        let all = pages.flatMap(\.panels)
        var s = self
        // As even as it goes, and never a page with next to nothing on it.
        let count = Int((Double(all.count) / Double(max(most, 1))).rounded(.up))
        s.pages = (0..<count).map { i in Page(panels: Array(all[(all.count * i / count)..<(all.count * (i + 1) / count)])) }
        return s
    }
}

extension Script.Page {
    /// Everything the captions tell, a paragraph for each.
    public var told: String {
        panels.flatMap(\.lines).filter { $0.kind == .balloon(.caption) }.map(\.text).joined(separator: "\n")
    }
}

extension Comic {
    /// What goes into a panel of what the script has for it. A storybook tells its captions under the pictures instead.
    func inside(_ p: Script.Panel) -> [Script.Line] {
        style.storybook == nil ? p.lines : p.lines.filter { $0.kind != .balloon(.caption) }
    }

    /// A page nobody has done anything with yet. In a storybook it has one picture, up to the edges, and room for words.
    public var blankPage: Page {
        style.storybook == nil ? Page() : Page(root: .panel(Panel(border: .none, bleeds: true)), words: Self.rooms[0])
    }

    /// The words under the pictures of a page.
    public func told(on page: Page) -> Balloon? {
        guard let room = layout(page).words else { return nil }
        return page.elements.lazy.compactMap { e -> Balloon? in
            if case .balloon(let b) = e, b.kind == .plain, room.contains(b.center) { b } else { nil }
        }.first
    }

    /// Puts words under the pictures of a page, instead of any that were there. The pictures make room for them, and take it back when there are none.
    public func tell(_ text: String, on page: inout Page, store: AssetStore) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let before = layout(page)
        let old = told(on: page)
        var b = old ?? Balloon(kind: .plain, text: "", center: .zero)
        page.elements.removeAll { $0.id == b.id }
        if isSquashed(b) { b.scale = 1 }
        b.text = text
        if text.isEmpty {
            page.words = nil
        } else if let part = page.words, old.map({ room(for: $0) != part }) ?? true {
            // Somebody chose the room by hand.
            page.words = max(part, min(needed(b), Self.rooms.last!))
        } else {
            page.words = room(for: b)
        }
        let after = layout(page)
        before.carry(&page.elements, to: after, store: store)
        if let room = after.words { page.elements.append(.balloon(seated(b, in: room))) }
    }

    /// How much of the page is kept for words under the pictures. In steps, so that one page looks like the next.
    static let rooms: [Double] = [0.18, 0.26, 0.34, 0.42, 0.50, 0.58, 0.66]
    /// The least and the most of it that they can have.
    public static let roomForWords = rooms.first!...rooms.last!

    /// The room these words need, as a part of the height panels are laid out in.
    func room(for b: Balloon) -> Double {
        let need = needed(b)
        return Self.rooms.first { $0 >= need } ?? Self.rooms.last!
    }
    private func needed(_ b: Balloon, at scale: Double? = nil) -> Double {
        var b = b
        b.scale = scale ?? b.scale
        b.width = measure(frame.width)
        return Double((BalloonText(b, style: style).body.height + style.gutter) / max(frame.height, 1))
    }
    /// Whether these words are only as small as they are because there were so many of them. With fewer, they can be their full size again.
    private func isSquashed(_ b: Balloon) -> Bool { b.scale < 1 && needed(b, at: 1) > Self.rooms.last! }
    /// Lines much longer than this are hard to find the next one from.
    private func measure(_ room: CGFloat) -> CGFloat { min(room, CGFloat(style.storybook?.size ?? style.letteringSize) * 34) }

    /// The words in the middle of their room. They only get smaller where there is no more room to give them.
    private func seated(_ b: Balloon, in room: CGRect) -> Balloon {
        var b = b
        b.center = room.center
        b.width = measure(room.width)
        while b.scale > 0.4, BalloonText(b, style: style).body.height > room.height { b.scale -= 0.04 }
        return b
    }

    /// After a change to the words or how they are set, the pictures leave as much room as there has to be now.
    /// Room that somebody chose by hand is only ever added to.
    public mutating func settle(since old: Comic, store: AssetStore) {
        guard pages.contains(where: { $0.words != nil }) else { return }
        let was = Dictionary(old.pages.map { ($0.id, $0) }) { a, _ in a }
        let restyled = old.style != style || old.size != size
        for i in pages.indices {
            let before = was[pages[i].id]
            guard restyled || before != pages[i], let part = pages[i].words, var b = told(on: pages[i]) else { continue }
            let said = before.flatMap(old.told)
            // Words that have only just been written here take the middle of their room. Any that were on the page already were put there.
            let fresh = said == nil && before?.elements.contains { $0.id == b.id } != true
            let grows = said.map(old.isSquashed) ?? false
            if grows { b.scale = 1 }
            // It was as much as the words needed before, so it goes along with them now.
            let goesAlong = before?.words == part && said.map { old.room(for: $0) == part } ?? false
            let new = goesAlong ? room(for: b) : max(part, min(needed(b), Self.rooms.last!))
            let then = layout(pages[i])
            pages[i].words = new
            let now = layout(pages[i])
            if new != part { then.carry(&pages[i].elements, to: now, store: store) }
            guard let room = now.words, let k = pages[i].elements.firstIndex(where: { $0.id == b.id }),
                restyled || fresh || grows || new != part || BalloonText(b, style: style).body.height > room.height
            else { continue }
            pages[i].elements[k] = .balloon(seated(b, in: room))
        }
    }

    /// Tells the comic like a storybook from here on, or like a comic again. What the captions say goes under the pictures, or back into them.
    public mutating func tell(like new: Storybook?, store: AssetStore) {
        guard new != style.storybook else { return }
        let old = self
        style.storybook = new
        // Still a storybook, set differently.
        guard (new == nil) != (old.style.storybook == nil) else { return settle(since: old, store: store) }
        let script = Script(parsing: script)
        for i in pages.indices where pages[i].role == nil {
            let same = old.scripted(i)
            var page = pages[i]
            if new != nil {
                let boxes = old.captions(of: page)
                page.elements.removeAll { e in boxes.contains { $0.id == e.id } }
                tell(boxes.map(\.text).joined(separator: "\n"), on: &page, store: store)
                pages[i] = page
                // With the captions gone, what else is said has more room.
                reletter(i, same.mapValues { ($0.elements, $0.lines.filter { $0.kind != .balloon(.caption) }) }, store: store)
                continue
            }
            let told = old.told(on: page)?.text ?? ""
            tell("", on: &page, store: store)
            pages[i] = page
            guard !told.isEmpty else { continue }
            let panels = layout(page).panels
            let boxes: [[String]]
            if let written = written(i, in: script), written.told == told {
                // Word for word what the script has, so every caption knows its panel.
                boxes = written.panels.map { $0.lines.filter { $0.kind == .balloon(.caption) }.map(\.text) }
            } else {
                // Somebody wrote it over: a paragraph for each panel, and whatever is left in the last.
                let parts = told.split(separator: "\n").map(String.init)
                boxes = panels.indices.map { k in
                    k == panels.count - 1 ? Array(parts.dropFirst(k)) : parts.indices.contains(k) ? [parts[k]] : []
                }
            }
            for (p, words) in zip(panels, boxes) where !words.isEmpty {
                let lines = words.map { Script.Line(.balloon(.caption), text: $0, isExplicit: true) }
                // Where nobody touched what else is said, everything is placed together.
                let said = same[p.id]
                pages[i].elements.removeAll { said?.elements.contains($0.id) ?? false }
                pages[i].elements += AutoLetterer(self, store: store).letter(
                    p, lines + (said?.lines ?? []), with: pages[i].figures(in: p.id))
            }
        }
    }

    /// The boxes of a page in the order they are read.
    private func captions(of page: Page) -> [Balloon] {
        let layout = layout(page)
        let order = Dictionary(uniqueKeysWithValues: layout.panels.enumerated().map { ($1.id, $0) })
        return page.elements.compactMap { e -> (Int, Balloon)? in
            guard case .balloon(let b) = e, b.kind == .caption, let p = layout.home(of: e) else { return nil }
            return (order[p.id] ?? 0, b)
        }.sorted { a, b in (a.0, a.1.center.y, a.1.center.x) < (b.0, b.1.center.y, b.1.center.x) }.map(\.1)
    }
}
