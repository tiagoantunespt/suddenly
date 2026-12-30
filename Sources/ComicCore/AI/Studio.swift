import CoreGraphics
import Foundation

/// Draws panels one after another, so people, clothes and style carry over from each to the next.
public struct Studio: Sendable {
    public struct Job: Equatable, Sendable {
        public var page: Int, panel: UUID, scene: String, talking: [String]
    }

    public var illustrator: Illustrator
    public var director: Director?
    public var style: Illustrator.Style
    /// What the service said it cost, where it says so.
    public private(set) var cost = 0.0
    private var references: [Data] = []

    /// Starts from what was drawn for the comic before, so page five looks like page one.
    public init(_ ai: OpenRouter, director: Director? = nil, style: Illustrator.Style, going comic: Comic, _ store: AssetStore) {
        illustrator = Illustrator(ai); self.director = director; self.style = style
        let used = comic.assetIDs, before = (comic.drawn ?? []).filter(used.contains)
        if comic.drawnIn == style { for a in before.prefix(2) + before.dropFirst(2).suffix(1) { remember(a, in: store) } }
    }

    /// Whether there is anything yet for the next drawing to go by.
    var knowsTheLook: Bool { !references.isEmpty }

    /// Shows the next drawing what the comic looks like so far.
    mutating func remember(_ asset: String, in store: AssetStore) {
        // Early panels set the look; the latest keeps the thread.
        if let small = store.image(asset).flatMap({ Illustrator.reference($0) }) { references = Array((references.prefix(2) + [small]).suffix(3)) }
    }

    /// Draws one panel and returns the picture's name in `store`. nil when the panel is gone.
    public mutating func draw(_ job: Job, of comic: Comic, _ store: AssetStore) async throws -> String? {
        guard comic.pages.indices.contains(job.page), let p = comic.layout(comic.pages[job.page]).placed(job.panel) else { return nil }
        let r = PageRenderer.pictureRect(p)
        let result = try await illustrator.draw(job.scene, style: style, cast: comic.cast, talking: job.talking, aspect: r.width / max(r.height, 1), references: references)
        try Task.checkCancellation()
        guard let id = store.add(result.data) else { throw AIFailure.garbled("The image model") }
        cost += result.cost ?? 0
        await Task.detached { _ = store.scene(id) }.value
        remember(id, in: store)
        // The Mac finds faces in most drawings, but only Jev can say whose they are.
        let people = job.talking.map { name in comic.cast.first { $0.name == name } ?? CastMember(name: name) }
        if let director, !people.isEmpty, let small = references.last, let named = try? await director.faces(of: people, in: small), !named.isEmpty {
            var scene = store.scene(id)
            scene.faces = named + scene.faces.filter { f in !named.contains { $0.box.intersects(f.box) } }
            store.setScene(scene, for: id)
        }
        return id
    }
}

public extension Comic {
    /// What there is to draw: every panel somebody described, unless `wanted` says no.
    func jobs(where wanted: (Int, PageLayout.PlacedPanel) -> Bool = { $1.panel.picture == nil }) -> [Studio.Job] {
        let script = Script(parsing: script)
        return pages.indices.flatMap { i in
            layout(pages[i]).panels.enumerated().compactMap { j, p -> Studio.Job? in
                guard wanted(i, p) else { return nil }
                let written = script.pages.indices.contains(i) && script.pages[i].panels.indices.contains(j) ? script.pages[i].panels[j] : nil
                let scene = p.panel.note.isEmpty ? written?.description ?? "" : p.panel.note
                guard !scene.isEmpty else { return nil }
                var names: [String] = []
                for l in written?.lines ?? [] where !l.speaker.isEmpty && !l.offPanel && !names.contains(l.speaker) { names.append(l.speaker) }
                return Studio.Job(page: i, panel: p.id, scene: scene, talking: names)
            }
        }
    }

    /// Puts a drawing where it belongs.
    mutating func hang(_ asset: String, _ job: Studio.Job, in style: Illustrator.Style, store: AssetStore) {
        guard pages.indices.contains(job.page), let p = layout(pages[job.page]).placed(job.panel) else { return }
        // Drawn art is already inked.
        pages[job.page].root.updatePanel(job.panel) { $0.picture = SmartLayout.framed(asset, in: p, store: store); $0.look = .original }
        drawn = (drawn ?? []).filter { $0 != asset } + [asset]; drawnIn = style
    }

    /// Takes on a script: a layout for every page that hasn't got the right number of panels, pictures kept in order, and every word placed.
    mutating func follow(_ script: Script, store: AssetStore) {
        self.script = script.text
        if !script.title.isEmpty, title.isEmpty || title == "Untitled" { title = script.title }
        var old = pages[...]
        pages = script.pages.map { s in
            var new = PageBuilder.page(for: s, comic: self)
            guard let page = old.popFirst() else { return new }
            new.id = page.id; new.paper = page.paper; new.elements = page.elements.filter { if case .sticker = $0 { true } else { false } }
            if page.root.panels.count == new.root.panels.count {
                new.root = page.root
                for (p, says) in zip(layout(new).panels, s.panels) { new.root.updatePanel(p.id) { $0.note = says.description } }
            } else {
                for (p, was) in zip(layout(new).panels, layout(page).panels) {
                    new.root.updatePanel(p.id) { let note = $0.note; $0 = was.panel; $0.id = p.id; $0.note = note; if let a = was.panel.picture?.asset { $0.picture = SmartLayout.framed(a, in: p, store: store) } }
                }
            }
            return new
        }
        // Pages past the end of the script stay if there is anything on them.
        pages += old.filter { p in p.root.panels.contains { $0.picture != nil } }
        if pages.isEmpty { pages = [Page()] }
        for i in script.pages.indices { pages[i] = AutoLetterer(self, store: store).letter(pages[i], with: script.pages[i]) }
    }

    /// Panels whose lettering says what the script says, so it can be placed anew. Where it doesn't, somebody changed it, and it stays.
    func scripted(_ i: Int) -> [UUID: (elements: Set<UUID>, lines: [Script.Line])] {
        let script = Script(parsing: script)
        guard pages.indices.contains(i), script.pages.indices.contains(i) else { return [:] }
        let layout = layout(pages[i])
        return zip(layout.panels, script.pages[i].panels).reduce(into: [:]) { out, pair in
            let mine = pages[i].elements.filter { !$0.isSticker && layout.panel(near: $0.center)?.id == pair.0.id }
            if mine.compactMap(\.words).sorted() == pair.1.lines.map(\.text).sorted() { out[pair.0.id] = (Set(mine.map(\.id)), pair.1.lines) }
        }
    }

    /// Places the words of these panels again, to suit what the panels look like now.
    mutating func reletter(_ i: Int, _ words: [UUID: (elements: Set<UUID>, lines: [Script.Line])], store: AssetStore) {
        guard pages.indices.contains(i) else { return }
        for p in layout(pages[i]).panels {
            guard let w = words[p.id] else { continue }
            pages[i].elements.removeAll { w.elements.contains($0.id) }
            pages[i].elements += AutoLetterer(self, store: store).letter(p, w.lines)
        }
    }

    /// Changes something that moves panels about and takes along what sits on them: balloons keep their place, tails stay on the mouths they point at.
    mutating func reshape(store: AssetStore, _ body: (inout Comic) -> Void) {
        let before = Dictionary(uniqueKeysWithValues: pages.map { ($0.id, layout($0)) })
        body(&self)
        for i in pages.indices { if let was = before[pages[i].id] { was.carry(&pages[i].elements, to: layout(pages[i]), store: store) } }
    }
}

public extension PageLayout {
    /// Moves what sat on the panels of this layout to where those panels are in another one.
    func carry(_ elements: inout [Element], to new: PageLayout, store: AssetStore) {
        func moved(_ p: CGPoint, _ a: CGRect, _ b: CGRect) -> CGPoint {
            CGPoint(x: b.minX + (p.x - a.minX) / max(a.width, 1) * b.width, y: b.minY + (p.y - a.minY) / max(a.height, 1) * b.height)
        }
        for i in elements.indices {
            guard let was = panel(near: elements[i].center), let now = new.placed(was.id) else { continue }
            if was.bounds != now.bounds { elements[i].center = moved(elements[i].center, was.bounds, now.bounds) }
            guard case .balloon(var b) = elements[i], !b.tails.isEmpty else { continue }
            for t in b.tails.indices {
                if let p = was.panel.picture, let q = now.panel.picture, p.asset == q.asset, was.bounds.width > 0, was.bounds.height > 0 {
                    let size = store.size(p.asset), a = p.placement(of: size, in: PageRenderer.pictureRect(was))
                    var u = CGPoint(x: (b.tails[t].tip.x - a.minX) / a.width, y: (b.tails[t].tip.y - a.minY) / a.height)
                    if p.flipped { u.x = 1 - u.x }
                    if a != q.placement(of: size, in: PageRenderer.pictureRect(now)) || p.flipped != q.flipped {
                        b.tails[t].tip = q.pagePoint(u, size: size, in: PageRenderer.pictureRect(now))
                    }
                } else if was.bounds != now.bounds { b.tails[t].tip = moved(b.tails[t].tip, was.bounds, now.bounds) }
            }
            elements[i] = .balloon(b)
        }
    }
}
