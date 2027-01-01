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
    /// What was drawn for this comic before.
    private var panels: [Data] = []

    /// Starts from what was drawn for the comic before, so page five looks like page one.
    public init(_ ai: OpenRouter, director: Director? = nil, style: Illustrator.Style, going comic: Comic, _ store: AssetStore) {
        illustrator = Illustrator(ai)
        self.director = director
        self.style = style
        let used = comic.assetIDs
        let before = (comic.drawn ?? []).filter(used.contains)
        if comic.drawnIn == style { for a in before.prefix(2) + before.dropFirst(2).suffix(1) { remember(a, in: store) } }
    }

    /// Whether there is anything yet for the next drawing to go by.
    var knowsTheLook: Bool { !panels.isEmpty }

    /// Shows the next drawing what the comic looks like so far.
    mutating func remember(_ asset: String, in store: AssetStore) {
        // Early panels set the look; the latest keeps the thread.
        if let small = store.image(asset).flatMap({ Illustrator.reference($0) }) { panels = Array((panels.prefix(2) + [small]).suffix(3)) }
    }

    /// What the next drawing gets to see: the cast sheet, or else the photos of whoever is in it, and then earlier panels.
    func references(for job: Job, of comic: Comic, _ store: AssetStore) -> [Illustrator.Reference] {
        var out: [Illustrator.Reference] = []
        let sheet = comic.sheet.flatMap { $0.style == style ? $0 : nil }
        if let sheet, let small = store.image(sheet.asset).flatMap({ Illustrator.reference($0, longest: 1024) }) {
            out.append(.init(small, .sheet(sheet.names)))
        }
        let known = Set(out.isEmpty ? [] : sheet?.names ?? [])
        let faces = Illustrator.present(job.scene, comic.cast, job.talking).filter { !known.contains($0.name) }.compactMap {
            Self.photo(of: $0, store)
        }
        out += faces.prefix(panels.isEmpty ? 4 - out.count : 3 - out.count)
        // The first panels set the look; the last keeps the thread.
        let room = 4 - out.count
        out += (panels.count <= room ? panels : panels.prefix(room - 1) + panels.suffix(1)).map { .init($0, .panel) }
        return out
    }

    private static func photo(of m: CastMember, _ store: AssetStore) -> Illustrator.Reference? {
        m.photos.lazy.compactMap { store.image($0) }.first.flatMap { Illustrator.reference($0) }.map { .init($0, .photo(m.name)) }
    }

    /// Draws the cast side by side. The people with photos come first, since theirs are the faces that have to be right.
    public mutating func drawSheet(_ comic: Comic, _ store: AssetStore) async throws -> CastSheet {
        let cast = Array(
            (comic.cast.filter { !$0.photos.isEmpty } + comic.cast.filter { $0.photos.isEmpty && !($0.look.isEmpty && $0.role.isEmpty) })
                .prefix(Illustrator.mostOnSheet))
        let result = try await illustrator.sheet(of: cast, style: style, photos: cast.compactMap { Self.photo(of: $0, store) })
        try Task.checkCancellation()
        guard let id = store.add(result.data) else { throw AIFailure.garbled("The image model") }
        cost += result.cost ?? 0
        return CastSheet(asset: id, style: style, names: cast.map(\.name))
    }

    /// Draws one panel and returns the picture's name in `store`. nil when the panel is gone.
    public mutating func draw(_ job: Job, of comic: Comic, _ store: AssetStore) async throws -> String? {
        guard comic.pages.indices.contains(job.page), let p = comic.layout(comic.pages[job.page]).placed(job.panel) else { return nil }
        let r = PageRenderer.pictureRect(p)
        let result = try await illustrator.draw(
            job.scene, style: style, cast: comic.cast, talking: job.talking, aspect: r.width / max(r.height, 1),
            references: references(for: job, of: comic, store), for: comic.purpose(of: job))
        try Task.checkCancellation()
        guard let id = store.add(result.data) else { throw AIFailure.garbled("The image model") }
        cost += result.cost ?? 0
        await Task.detached { _ = store.scene(id) }.value
        remember(id, in: store)
        // The Mac finds faces in most drawings, but only Jev can say whose they are.
        let people = job.talking.map { name in comic.cast.first { $0.name == name } ?? CastMember(name: name) }
        if let director, !people.isEmpty, let small = panels.last, let named = try? await director.faces(of: people, in: small),
            !named.isEmpty
        {
            var scene = store.scene(id)
            scene.faces = named + scene.faces.filter { f in !named.contains { $0.box.intersects(f.box) } }
            store.setScene(scene, for: id)
        }
        return id
    }
}

extension Comic {
    /// Whether it is worth having the cast drawn on their own before `count` panels are: when there are photos to go by, and more to draw than a panel or two.
    /// It is one more picture, and it is what makes them look the same everywhere.
    public func wantsSheet(in style: Illustrator.Style, for count: Int) -> Bool {
        let people = cast.filter { !$0.photos.isEmpty }
        guard count > 2, !people.isEmpty else { return false }
        guard let sheet, sheet.style == style else { return true }
        return !people.prefix(Illustrator.mostOnSheet).allSatisfy { sheet.names.contains($0.name) }
    }

    /// What a drawing is going to be: a panel, a cover, or the one picture on a page of a book that isn't a comic.
    func purpose(of job: Studio.Job) -> Illustrator.Purpose {
        let page = pages[job.page]
        switch page.role {
        case .cover: return .cover(ofBook: style.isBookish)
        case .back: return .back(ofBook: style.isBookish)
        case nil:
            let isAlone = style.isBookish && page.root.panels.count == 1 && job.talking.isEmpty
            return isAlone ? .page(inBlack: volume?.paper.isBlack ?? false) : .panel
        }
    }

    /// What there is to draw: the empty panels somebody described, or whichever of them are `wanted`.
    public func jobs(where wanted: ((Int, PageLayout.PlacedPanel) -> Bool)? = nil) -> [Studio.Job] {
        let script = Script(parsing: script)
        return pages.indices.flatMap { i in
            let page = written(i, in: script)
            return layout(pages[i]).panels.enumerated().compactMap { j, p -> Studio.Job? in
                // Covers are only drawn for somebody who asks for it.
                guard wanted?(i, p) ?? (pages[i].role == nil && pages[i].isEmpty(p.panel)) else { return nil }
                let written = page.flatMap { $0.panels.indices.contains(j) ? $0.panels[j] : nil }
                let scene = p.panel.note.isEmpty ? written?.description ?? "" : p.panel.note
                guard !scene.isEmpty else { return nil }
                var names: [String] = []
                for l in written?.lines ?? [] where !l.speaker.isEmpty && !l.offPanel && !names.contains(l.speaker) {
                    names.append(l.speaker)
                }
                return Studio.Job(page: i, panel: p.id, scene: scene, talking: names)
            }
        }
    }

    /// Puts a drawing where it belongs.
    public mutating func hang(_ asset: String, _ job: Studio.Job, in style: Illustrator.Style, store: AssetStore) {
        guard pages.indices.contains(job.page), let p = layout(pages[job.page]).placed(job.panel) else { return }
        // Drawn art is already inked.
        pages[job.page].root.updatePanel(job.panel) {
            $0.picture = SmartLayout.framed(asset, in: p, store: store)
            $0.look = .original
        }
        // Everybody is in the drawing now.
        pages[job.page].clearFigures(in: [job.panel])
        drawn = (drawn ?? []).filter { $0 != asset } + [asset]
        drawnIn = style
    }

    /// Takes on a script: a layout for every page that hasn't got the right number of panels, pictures kept in order, and every word placed.
    public mutating func follow(_ script: Script, store: AssetStore) {
        self.script = script.text
        if !script.title.isEmpty, title.isEmpty || title == "Untitled" { title = script.title }
        let covers = pages.filter { $0.role != nil }
        var old = pages.filter { $0.role == nil }[...]
        pages = script.pages.map { s in
            var new = PageBuilder.page(for: s, comic: self)
            guard let page = old.popFirst() else { return new }
            new.id = page.id
            new.paper = page.paper
            // What a new comic starts with was nobody's choice. In a storybook its frame would stay around the first picture alone.
            if style.storybook != nil, page.isEmpty, page.words == nil { return new }
            // The words under the pictures are told anew further down, but how they are set and the room they have was somebody's choice.
            let told = told(on: page)
            new.words = page.words
            new.elements = page.elements.filter { if case .sticker = $0 { true } else { $0.id == told?.id } }
            if page.root.panels.count == new.root.panels.count {
                new.root = page.root
                for (p, says) in zip(layout(new).panels, s.panels) { new.root.updatePanel(p.id) { $0.note = says.description } }
            } else {
                for (p, was) in zip(layout(new).panels, layout(page).panels) {
                    new.root.updatePanel(p.id) {
                        let note = $0.note
                        $0 = was.panel
                        $0.id = p.id
                        $0.note = note
                        if let a = was.panel.picture?.asset { $0.picture = SmartLayout.framed(a, in: p, store: store) }
                    }
                }
                let before = layout(page)
                let after = layout(new)
                let homes = Dictionary(uniqueKeysWithValues: zip(before.panels.map(\.id), after.panels.map(\.id)))
                for i in new.elements.indices {
                    guard case .sticker(let s) = new.elements[i], let from = s.within.flatMap(before.placed),
                        let to = homes[from.id].flatMap(after.placed)
                    else { continue }
                    new.elements[i] = .sticker(s.carried(from: from.bounds, to: to.bounds))
                }
                new.rehouse(homes)
            }
            return new
        }
        // Pages past the end of the script stay if there is anything on them.
        pages += old.filter { !$0.isEmpty }
        if pages.isEmpty { pages = [Page()] }
        for i in script.pages.indices { pages[i] = AutoLetterer(self, store: store).letter(pages[i], with: script.pages[i]) }
        if !covers.isEmpty {
            pages += covers
            bind()
        }
    }

    /// Panels whose lettering says what the script says, so it can be placed anew. Where it doesn't, somebody changed it, and it stays.
    public func scripted(_ i: Int) -> [UUID: (elements: Set<UUID>, lines: [Script.Line])] {
        guard let written = written(i, in: Script(parsing: script)) else { return [:] }
        let layout = layout(pages[i])
        return zip(layout.panels, written.panels).reduce(into: [:]) { out, pair in
            let mine = pages[i].elements.filter { !$0.isSticker && layout.home(of: $0)?.id == pair.0.id }
            let lines = inside(pair.1)
            if mine.compactMap(\.words).sorted() == lines.map(\.text).sorted() { out[pair.0.id] = (Set(mine.map(\.id)), lines) }
        }
    }

    /// Places the words of these panels again, to suit what the panels look like now.
    public mutating func reletter(_ i: Int, _ words: [UUID: (elements: Set<UUID>, lines: [Script.Line])], store: AssetStore) {
        guard pages.indices.contains(i) else { return }
        for p in layout(pages[i]).panels {
            guard let w = words[p.id] else { continue }
            pages[i].elements.removeAll { w.elements.contains($0.id) }
            pages[i].elements += AutoLetterer(self, store: store).letter(p, w.lines, with: pages[i].figures(in: p.id))
        }
    }

    /// Changes something that moves panels about and takes along what sits on them: balloons keep their place, tails stay on the mouths they point at.
    public mutating func reshape(store: AssetStore, _ body: (inout Comic) -> Void) {
        let old = self
        let before = Dictionary(uniqueKeysWithValues: pages.map { ($0.id, layout($0)) })
        body(&self)
        for i in pages.indices { if let was = before[pages[i].id] { was.carry(&pages[i].elements, to: layout(pages[i]), store: store) } }
        settle(since: old, store: store)
    }
}

extension PageLayout {
    /// Moves what sat on the panels of this layout to where those panels are in another one.
    public func carry(_ elements: inout [Element], to new: PageLayout, store: AssetStore) {
        func moved(_ p: CGPoint, _ a: CGRect, _ b: CGRect) -> CGPoint { p.carried(from: a, to: b) }
        // Whoever stands in a panel, before and after.
        var cast: [String: (was: Sticker, now: Sticker)] = [:]
        for i in elements.indices {
            guard case .sticker(let s) = elements[i], let was = s.within.flatMap(placed), let now = new.placed(was.id) else { continue }
            let next = was.bounds == now.bounds ? s : s.carried(from: was.bounds, to: now.bounds)
            elements[i] = .sticker(next)
            if let who = s.who { cast["\(was.id) \(who)"] = (s, next) }
        }
        for i in elements.indices {
            if case .sticker(let s) = elements[i], s.within.flatMap(placed) != nil { continue }
            if let a = words, a.contains(elements[i].center) {
                guard let b = new.words, a != b else { continue }
                elements[i].center = moved(elements[i].center, a, b)
                if case .balloon(var told) = elements[i], let w = told.width {
                    told.width = w * b.width / max(a.width, 1)
                    elements[i] = .balloon(told)
                }
                continue
            }
            guard let was = panel(near: elements[i].center), let now = new.placed(was.id) else { continue }
            if was.bounds != now.bounds { elements[i].center = moved(elements[i].center, was.bounds, now.bounds) }
            guard case .balloon(var b) = elements[i], !b.tails.isEmpty else { continue }
            for t in b.tails.indices {
                if let c = cast["\(was.id) \(b.speaker)"] {
                    if c.was != c.now {
                        let size = store.size(c.was.asset)
                        b.tails[t].tip = c.now.pagePoint(c.was.picturePoint(b.tails[t].tip, of: size), of: size)
                    }
                } else if let p = was.panel.picture, let q = now.panel.picture, p.asset == q.asset, was.bounds.width > 0,
                    was.bounds.height > 0
                {
                    let size = store.size(p.asset)
                    let a = p.placement(of: size, in: PageRenderer.pictureRect(was))
                    var u = CGPoint(x: (b.tails[t].tip.x - a.minX) / a.width, y: (b.tails[t].tip.y - a.minY) / a.height)
                    if p.flipped { u.x = 1 - u.x }
                    if a != q.placement(of: size, in: PageRenderer.pictureRect(now)) || p.flipped != q.flipped {
                        b.tails[t].tip = q.pagePoint(u, size: size, in: PageRenderer.pictureRect(now))
                    }
                } else if was.bounds != now.bounds {
                    b.tails[t].tip = moved(b.tails[t].tip, was.bounds, now.bounds)
                }
            }
            elements[i] = .balloon(b)
        }
    }
}
