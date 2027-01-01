import AppKit
import Combine
import ComicCore

enum Tool: String, CaseIterable, Identifiable {
    case select, cut, balloon, caption, effect
    var id: String { rawValue }

    var name: String {
        switch self {
        case .select: "Select"
        case .cut: "Cut Panel"
        case .balloon: "Balloon"
        case .caption: "Caption"
        case .effect: "Sound Effect"
        }
    }
    var symbol: String {
        switch self {
        case .select: "cursorarrow"
        case .cut: "scissors"
        case .balloon: "bubble.left"
        case .caption: "character.textbox"
        case .effect: "burst"
        }
    }
    var key: String {
        switch self {
        case .select: "v"
        case .cut: "k"
        case .balloon: "b"
        case .caption: "c"
        case .effect: "e"
        }
    }
    var hint: String {
        switch self {
        case .select: ""
        case .cut: "Drag across a panel to cut it in two. Hold Shift to cut straight."
        case .balloon: "Press on whoever is talking, then drag to where the balloon goes."
        case .caption: "Click where the caption goes."
        case .effect: "Click where the noise is."
        }
    }
}

/// Everything one document window knows: the comic, what is selected, and what can be done to it.
@MainActor
final class Editor: ObservableObject {
    enum Selection: Equatable {
        case none
        case panels([UUID])
        case elements([UUID])
    }

    struct Work: Equatable {
        var title: String
        var progress: Double?
    }

    @Published private(set) var comic: Comic
    @Published var pageIndex = 0 {
        didSet {
            if oldValue != pageIndex, !isFollowing {
                typing = nil
                selection = .none
                touched = ProcessInfo.processInfo.systemUptime
            }
        }
    }
    /// The page on show is still the same one, and only has another number.
    private var isFollowing = false
    @Published var selection: Selection = .none
    @Published var tool: Tool = .select
    @Published var sidebar = Sidebar.Tab.pages
    /// The balloon or effect whose words are being typed.
    @Published var typing: UUID?
    @Published var work: Work?
    @Published var notice: String?

    /// The layout a blank comic came with. Several pictures at once may replace it, as long as nobody has changed it.
    var given: PanelNode?

    /// What goes with a comic that is still being planned. It is undone along with it. Documents have none.
    @Published private(set) var plan: Plan?

    let store: AssetStore
    let pictures: PictureCache
    weak var document: NSDocument?
    private let history = UndoManager()
    var undo: UndoManager? { document?.undoManager ?? (plan == nil ? nil : history) }
    /// Where a question about this comic is asked.
    var window: NSWindow? { document?.windowForSheet ?? (plan == nil ? nil : Welcome.window) }
    private var lastChange: (key: String, time: TimeInterval)?
    private var task: Task<Void, Never>?
    /// Whether a long job is running, even one too young to show its progress bar.
    private(set) var isWorking = false

    init(_ comic: Comic, store: AssetStore, plan: Plan? = nil) {
        self.comic = comic
        self.store = store
        self.plan = plan
        pictures = PictureCache(store)
    }

    var page: Page { comic.pages[min(pageIndex, comic.pages.count - 1)] }
    var layout: PageLayout { comic.layout(page) }
    /// Which page is on show, in words. The covers don’t count.
    var pageLabel: String {
        comic.storyPage(pageIndex).map { "Page \($0 + 1) of \(comic.story.count)" } ?? comic.name(of: pageIndex)
    }

    var selectedPanels: [Panel] {
        if case .panels(let ids) = selection { return page.root.panels.filter { ids.contains($0.id) } }
        return []
    }
    var selectedElements: [Element] {
        if case .elements(let ids) = selection { return page.elements.filter { ids.contains($0.id) } }
        return []
    }
    var selectedBalloon: Balloon? {
        if selectedElements.count == 1, case .balloon(let b) = selectedElements[0] { return b }
        return nil
    }
    var selectedEffect: SoundEffect? {
        if selectedElements.count == 1, case .effect(let e) = selectedElements[0] { return e }
        return nil
    }
    var selectedSticker: Sticker? {
        if selectedElements.count == 1, case .sticker(let s) = selectedElements[0] { return s }
        return nil
    }
    func element(_ id: UUID) -> Element? { page.elements.first { $0.id == id } }

    // MARK: Changing things

    /// Makes one undoable change. Changes that share a `merge` key and follow each other closely undo together;
    /// a key starting with "drag" always does.
    func change(_ name: String, merge key: String? = nil, _ body: (inout Comic) -> Void) {
        let old = comic
        var next = comic
        body(&next)
        guard next.hasNewSight(since: old) else { return commit(next, plan, name, key) }
        // Letters on a cover go by the picture behind them. That takes a moment to work out, so it comes after it, as part of the same step.
        let key = key ?? "drag-cover-\(UUID().uuidString)"
        commit(next, plan, name, key)
        let store = store
        relighting?.cancel()
        beingDressed += 1
        relighting = Task {
            try? await workOut(name, merge: key) { $0.relight(since: old, store: store) }
            beingDressed -= 1
        }
    }
    private var relighting: Task<Void, Never>?

    /// Changes a comic together with the plan for it. A script that is still the template’s goes along with names and answers.
    func replan(_ name: String, merge key: String? = nil, fills: Bool = true, _ body: (inout Comic, inout Plan) -> Void) {
        guard var p = plan else { return }
        var next = comic
        let goesAlong = fills && p.book == nil && next.script == p.filled
        body(&next, &p)
        if goesAlong { p.fill(&next) }
        commit(next, p, name, key)
    }

    /// Changes who is in it, in a document or in a plan. Whoever looks different from then on does so on every page.
    func recast(_ name: String, merge key: String? = nil, _ body: (inout Comic) -> Void) {
        guard plan == nil else { return replan(name, merge: key) { c, _ in body(&c) } }
        let before = comic.faces
        let key = key ?? "drag-cast-\(UUID().uuidString)"
        change(name, merge: key, body)
        let changed = Set(comic.faces.compactMap { who, face in before[who].map { $0 != face } == true ? who : nil })
        guard
            comic.pages.contains(where: { p in
                p.elements.contains { if case .sticker(let s) = $0, s.within != nil, let w = s.who { changed.contains(w) } else { false } }
            })
        else { return }
        // One after the other, or the first would bring back what the second has changed.
        let last = dressing
        beingDressed += 1
        dressing = Task {
            await last?.value
            while true {
                let old = comic
                let store = store
                let new = await Task.detached(priority: .userInitiated) {
                    var c = old
                    c.redress(changed, store: store)
                    return c
                }.value
                // Whoever looks different again by now, after Command-Z for one, has to be dressed for that.
                if comic.faces == old.faces {
                    take(new, since: old, name, key)
                    break
                }
            }
            beingDressed -= 1
        }
    }
    private var dressing: Task<Void, Never>?
    /// How often somebody, or the letters on the cover, still have to be changed on the pages.
    private(set) var beingDressed = 0

    private func commit(_ next: Comic, _ nextPlan: Plan?, _ name: String, _ key: String?) {
        guard next != comic || nextPlan != plan, !next.pages.isEmpty else { return }
        let old = comic
        let oldPlan = plan
        let oldPage = pageIndex
        let shown = page.id
        let now = ProcessInfo.processInfo.systemUptime
        let merges = key != nil && key == lastChange?.key && (key!.hasPrefix("drag") || now - (lastChange?.time ?? 0) < 1.2)
        if next != comic { comic = next }
        // A cover put in front, say by an agent, doesn’t turn the page under somebody’s hands.
        if let i = comic.pages.firstIndex(where: { $0.id == shown }), i != pageIndex {
            isFollowing = true
            pageIndex = i
            isFollowing = false
        }
        if nextPlan != plan { plan = nextPlan }
        lastChange = key.map { ($0, now) }
        if !isWorking { touched = now }
        if merges { document?.updateChangeCount(.changeDone) } else { register(old, oldPlan, oldPage, name) }
        tidy()
    }

    /// When the person last did something here.
    private var touched: TimeInterval = 0
    /// Turns to a page where something is happening, unless they are busy with another.
    func glance(at page: Int) {
        guard comic.pages.indices.contains(page), page != pageIndex, typing == nil, selection == .none,
            ProcessInfo.processInfo.systemUptime - touched > 5
        else { return }
        let before = touched
        pageIndex = page
        touched = before
    }

    /// Takes in what somebody else did to the file, as a step that can be undone. What was done here in the meantime stays.
    func takeIn(_ theirs: Comic, _ from: AssetStore, since base: Comic, _ mark: ComicFile.Mark?) {
        for id in theirs.assetIDs where store.data(id) == nil || from.knownFaces(id) { store.adopt(id, from: from) }
        let old = comic
        let merged = comic.merging(theirs, since: base)
        guard merged != old else { return }
        let work = isWorking
        // Not something the person did, so it doesn’t count as them being busy.
        isWorking = true
        change(mark?.what ?? "Change on Disk") { $0 = merged }
        isWorking = work
        let was = Dictionary(old.pages.map { ($0.id, $0) }) { a, _ in a }
        if let i = merged.pages.firstIndex(where: { was[$0.id] != $0 }) {
            glance(at: i)
            if let mark { say("\(mark.by) changed \(merged.place(of: i)): \(mark.what). You can undo it.") }
        } else if let mark {
            say("\(mark.by): \(mark.what). You can undo it.")
        }
    }

    private var registered: TimeInterval = 0
    private func register(_ old: Comic, _ oldPlan: Plan?, _ page: Int, _ name: String) {
        // The undo manager makes one step of everything between two events. Work that finishes in the background
        // can land there too, and would be lumped together with whatever came before it.
        let now = ProcessInfo.processInfo.systemUptime
        if let undo, undo.groupingLevel == 1, !undo.isUndoing, !undo.isRedoing, now - registered > 0.2 {
            undo.endUndoGrouping()
            undo.beginUndoGrouping()
        }
        registered = now
        undo?.registerUndo(withTarget: self) { e in MainActor.assumeIsolated { e.restore(old, oldPlan, page, name) } }
        undo?.setActionName(name)
    }

    private func restore(_ old: Comic, _ oldPlan: Plan?, _ page: Int, _ name: String) {
        let now = comic
        let nowPlan = plan
        let nowPage = pageIndex
        lastChange = nil
        comic = old
        plan = oldPlan
        hush()
        if pageIndex != min(page, old.pages.count - 1) { pageIndex = min(page, old.pages.count - 1) }
        register(now, nowPlan, nowPage, name)
        tidy()
    }

    /// Drops selections that no longer exist.
    private func tidy() {
        if pageIndex >= comic.pages.count { pageIndex = comic.pages.count - 1 }
        switch selection {
        case .none: break
        case .panels(let ids):
            let left = page.root.panels.map(\.id).filter(ids.contains)
            if left.count != ids.count { selection = left.isEmpty ? .none : .panels(left) }
        case .elements(let ids):
            let left = page.elements.map(\.id).filter(ids.contains)
            if left.count != ids.count { selection = left.isEmpty ? .none : .elements(left) }
        }
        if let t = typing, element(t) == nil { typing = nil }
    }

    func changePage(_ name: String, merge: String? = nil, _ body: (inout Page) -> Void) {
        let i = pageIndex
        change(name, merge: merge) { c in
            let old = c
            body(&c.pages[i])
            // However long the words of a storybook get, its pictures make room for them.
            c.settle(since: old, store: store)
        }
    }

    /// Changes panels and carries whatever sits on them along: balloons keep their place, tails stay on the mouths they point at.
    func reshape(_ name: String, merge: String? = nil, from base: Page? = nil, _ body: (inout Page) -> Void) {
        changePage(name, merge: merge) { page in
            var next = base ?? page
            let before = comic.layout(next)
            body(&next)
            let after = comic.layout(next)
            before.carry(&next.elements, to: after, store: store)
            page = next
        }
    }

    func editPanels(_ name: String, merge: String? = nil, _ body: (inout Panel) -> Void) {
        let ids = selectedPanels.map(\.id)
        reshape(name, merge: merge) { page in for id in ids { page.root.updatePanel(id, body) } }
    }

    func editElements(_ name: String, merge: String? = nil, _ body: (inout Element) -> Void) {
        let ids = Set(selectedElements.map(\.id))
        changePage(name, merge: merge) { page in
            for i in page.elements.indices where ids.contains(page.elements[i].id) { body(&page.elements[i]) }
        }
    }
    func editBalloon(_ name: String, merge: String? = nil, _ body: (inout Balloon) -> Void) {
        editElements(name, merge: merge) {
            if case .balloon(var b) = $0 {
                body(&b)
                $0 = .balloon(b)
            }
        }
    }
    func editEffect(_ name: String, merge: String? = nil, _ body: (inout SoundEffect) -> Void) {
        editElements(name, merge: merge) {
            if case .effect(var e) = $0 {
                body(&e)
                $0 = .effect(e)
            }
        }
    }
    func editSticker(_ name: String, merge: String? = nil, _ body: (inout Sticker) -> Void) {
        let ids = Set(selectedElements.map(\.id))
        changePage(name, merge: merge) { page in
            for case .sticker(var s) in page.elements where ids.contains(s.id) {
                body(&s)
                page.move(s, picture: store.size(s.asset))
            }
        }
    }

    /// Follows the file’s name. Not something to undo.
    func retitle(_ title: String) { comic.title = title }

    // MARK: Pages

    func addPage() {
        guard comic.style.storybook == nil else { return insert([comic.blankPage], name: "Add Page") }
        // Like the one on show, unless that is a cover.
        let like = page.role == nil ? page : comic.story.last.map { comic.pages[$0] } ?? page
        let count = min(max(like.root.panels.count, 1), 6)
        let t = LayoutTemplate.suited(to: comic.size).first { $0.count == max(count, 2) } ?? LayoutTemplate.suited(to: comic.size)[0]
        insert([Page(root: t.make(size: comic.frame.size, gutter: comic.style.gutter))], name: "Add Page")
    }

    func insert(_ pages: [Page], name: String) {
        // Nothing comes after the back cover.
        let at = page.role == .back ? pageIndex : pageIndex + 1
        change(name) { $0.pages.insert(contentsOf: pages, at: at) }
        pageIndex = at
    }

    func duplicatePage() {
        insert([page.copied()], name: "Duplicate Page")
    }

    func deletePage(_ i: Int? = nil) {
        let i = i ?? pageIndex
        change("Delete Page") { c in
            c.pages.remove(at: i)
            if c.pages.isEmpty { c.pages = [c.blankPage] }
            c.bind()
        }
    }

    func movePage(_ from: Int, before to: Int) {
        guard from != to, from + 1 != to else { return }
        let id = comic.pages[pageIndex].id
        change("Move Page") { c in
            let p = c.pages.remove(at: from)
            c.pages.insert(p, at: to > from ? to - 1 : to)
            c.bind()
        }
        if let i = comic.pages.firstIndex(where: { $0.id == id }) { pageIndex = i }
    }

    // MARK: The whole book

    /// Puts a cover on, or makes the one there is anew, and turns to it.
    func putOn(_ role: Page.Role) {
        guard isFree() else { return }
        let store = store
        let isNew = !comic.pages.contains { $0.role == role }
        run("Making the \(role.name.lowercased())") { [self] _ in
            try await workOut("\(isNew ? "Add" : "Remake") \(role.name)") { $0.putOn(role, store: store) }
            if let i = comic.pages.firstIndex(where: { $0.role == role }) { pageIndex = i }
        }
    }

    /// Sets the title and the name on the cover in other letters, in colors for the picture that is there now.
    func entitle(in kind: TitleStyle) {
        guard isFree() else { return }
        let store = store
        run("Setting the title") { [self] _ in try await workOut("Title Style") { $0.entitle(in: kind, store: store) } }
    }

    /// Tells it like a storybook, with the words under the pictures, or like a comic again.
    func tellStories(_ on: Bool) {
        guard on != (comic.style.storybook != nil), isFree() else { return }
        let store = store
        run(on ? "Making room for the words" : "Putting the words in the pictures") { [self] _ in
            try await workOut(on ? "Tell as a Storybook" : "Tell as a Comic") {
                $0.tell(like: on ? Storybook(for: $0.size) : nil, store: store)
            }
        }
    }

    /// Makes one undoable change that takes a moment, away from the main thread. It is worked out for the comic as it is by then.
    func workOut(_ name: String, merge: String? = nil, _ body: @escaping @Sendable (inout Comic) -> Void) async throws {
        while true {
            let old = comic
            let new = await Task.detached(priority: .userInitiated) {
                var c = old
                body(&c)
                return c
            }.value
            try Task.checkCancellation()
            // Somebody went on with it in the meantime, so it has to go by what they did, too.
            guard comic == old else { continue }
            return change(name, merge: merge) { $0 = new }
        }
    }

    // MARK: Layout

    func use(_ root: PanelNode, name: String = "Change Layout") {
        let old = page.root.panels
        let slots = root.panels.count
        let busy = old.filter { $0.picture != nil || $0.backdrop != .blank || !$0.note.isEmpty }
        // Empty panels only matter while there is room for them.
        let kept = old.count <= slots ? old : busy
        let left = Array(kept.dropFirst(slots))
        let before = layout
        let i = pageIndex
        change(name) { c in
            var page = c.pages[i]
            page.root = root.filled(with: Array(kept.prefix(slots)))
            guard !left.isEmpty else {
                before.carry(&page.elements, to: c.layout(page), store: store)
                c.pages[i] = page
                return
            }
            // Nothing is thrown away: panels that no longer fit start a page of their own.
            let gone = Set(left.map(\.id))
            var extra = Page(
                root: SmartLayout.arrange(
                    left.map { p in
                        p.picture.map {
                            let s = store.size($0.asset)
                            return s.width / max(s.height, 1)
                        } ?? 1
                    }, size: c.frame.size, gutter: c.style.gutter
                ).filled(with: left))
            extra.elements = page.elements.filter { e in before.home(of: e).map { gone.contains($0.id) } ?? false }
            page.elements.removeAll { e in extra.elements.contains { $0.id == e.id } }
            before.carry(&page.elements, to: c.layout(page), store: store)
            before.carry(&extra.elements, to: c.layout(extra), store: store)
            c.pages[i] = page
            c.pages.insert(extra, at: i + 1)
            c.bind()
        }
        if !left.isEmpty {
            say(
                left.count == 1
                    ? "One panel didn’t fit, so it has moved to the next page."
                    : "\(left.count) panels didn’t fit, so they have moved to the next page.")
        }
    }

    func use(_ t: LayoutTemplate) { use(t.make(size: comic.frame(of: page).size, gutter: comic.style.gutter)) }

    func fitLayoutToPictures(dynamic: Bool = false) {
        let shapes = page.root.panels.map { p in
            p.picture.map {
                let s = store.size($0.asset)
                return s.width / max(s.height, 1)
            } ?? 1.2
        }
        use(
            SmartLayout.arrange(
                shapes.map { CGFloat($0) }, size: comic.frame(of: page).size, gutter: comic.style.gutter, dynamic: dynamic),
            name: "Fit Layout to Pictures")
    }

    func cut(_ id: UUID, from a: CGPoint, to b: CGPoint) {
        guard let p = layout.placed(id), let cut = Cut(from: a, to: b, in: p.polygon.bounds) else { return }
        split(p, cut)
    }

    func split(_ p: PageLayout.PlacedPanel, _ cut: Cut) {
        let other = Panel(backdrop: p.panel.backdrop, look: p.panel.look, lookStrength: p.panel.lookStrength, border: p.panel.border)
        // A sliver can vanish into the gutter altogether, so nothing that small is cut off.
        var trial = page
        trial.root.replacePanel(p.id, with: .cut(cut, .panel(p.panel), .panel(other)))
        let halves = comic.layout(trial).panels.filter { $0.id == p.id || $0.id == other.id }
        guard halves.count == 2, halves.allSatisfy({ $0.bounds.width >= 12 && $0.bounds.height >= 12 }) else {
            say("That would leave a panel too small to use.")
            return
        }
        changePage("Cut Panel") { page in
            let before = PageRenderer.pictureRect(p)
            page.root.replacePanel(p.id, with: .cut(cut, .panel(p.panel), .panel(other)))
            let after = comic.layout(page)
            // Whoever stands on the other side of the cut is in the other panel now.
            for i in page.elements.indices {
                if case .sticker(var s) = page.elements[i], s.within == p.id, after.panel(near: s.center)?.id == other.id {
                    s.within = other.id
                    page.elements[i] = .sticker(s)
                }
            }
            // The picture stays where it was: each half keeps its own part.
            guard let picture = p.panel.picture else { return }
            let size = store.size(picture.asset)
            let placed = picture.placement(of: size, in: before)
            for id in [p.id, other.id] {
                guard let half = after.placed(id) else { continue }
                page.root.updatePanel(id) { $0.picture = picture.kept(at: placed, size: size, in: PageRenderer.pictureRect(half)) }
            }
        }
        selection = .panels([p.id])
    }

    func splitSelected(_ axis: Cut.Axis) {
        guard let id = selectedPanels.first?.id, let p = layout.placed(id) else { return }
        split(p, Cut(axis, 0.5))
    }

    func removeSelectedPanels() {
        let ids = selectedPanels.map(\.id)
        guard page.root.panels.count > ids.count else {
            // The last panel is emptied instead.
            reshape("Clear Panel") { page in
                page.clearFigures(in: Set(ids))
                ids.forEach { page.root.updatePanel($0) { $0 = Panel(id: $0.id) } }
            }
            return
        }
        reshape("Remove Panel") { page in
            page.clearFigures(in: Set(ids))
            ids.forEach { _ = page.root.removePanel($0) }
        }
        selection = .none
    }

    // MARK: Pictures

    /// Reads files away from the main thread, including what is in them, then hands over their names.
    func importPictures(_ sources: [PictureSource], then: @escaping @MainActor ([String]) -> Void) {
        guard !sources.isEmpty else { return }
        run(Self.reading(sources)) { [self] report in
            let good = await read(sources, report)
            if !good.isEmpty { then(good) }
        }
    }

    static func reading(_ sources: [PictureSource]) -> String {
        sources.count == 1 ? "Reading picture" : "Reading \(sources.count) pictures"
    }

    /// The same as part of a longer job. Whatever isn’t a picture is left out, and that is said.
    func read(_ sources: [PictureSource], _ report: @MainActor (Double?) -> Void) async -> [String] {
        let store = store
        var ids = [String?](repeating: nil, count: sources.count)
        await withTaskGroup(of: (Int, String?).self) { group in
            var next = 0
            var done = 0
            func start() {
                guard next < sources.count else { return }
                let i = next
                let s = sources[i]
                next += 1
                group.addTask {
                    let id = s.add(to: store)
                    if let id { _ = store.scene(id) }
                    return (i, id)
                }
            }
            for _ in 0..<4 { start() }
            for await (i, id) in group {
                ids[i] = id
                done += 1
                report(Double(done) / Double(sources.count))
                start()
            }
        }
        let good = ids.compactMap { $0 }
        let bad = sources.count - good.count
        if bad > 0 {
            say(
                good.isEmpty
                    ? "That isn’t a picture Suddenly can read."
                    : bad == 1 ? "One file wasn’t a picture and was left out." : "\(bad) files weren’t pictures and were left out.")
        }
        return good
    }

    /// Puts pictures into panels: the one they were dropped on, then the empty ones, then those on the pages after it that are waiting for
    /// what the script has there, then new pages. Several at once on a page nobody has laid out get a layout that fits them.
    func place(_ assets: [String], at id: UUID? = nil, _ step: String = "Add Pictures", merge: String? = nil) {
        guard !assets.isEmpty else { return }
        let i = pageIndex
        if assets.count > 1, page.role == nil, page.elements.isEmpty,
            page.root.panels.allSatisfy({ $0.picture == nil && $0.note.isEmpty && $0.backdrop == .blank }),
            page.root.panels.count == 1 || (comic.pages.count == 1 && page.root == given)
        {
            change(step, merge: merge) { c in
                c.pages.replaceSubrange(i...i, with: SmartLayout.pages(from: assets, comic: c, store: store))
            }
            return
        }
        change(step, merge: merge) { c in
            var rest = assets[...]
            let panels = c.layout(c.pages[i]).panels
            var slots = panels.filter { c.pages[i].isEmpty($0.panel) && $0.id != id }
            if let id, let p = panels.first(where: { $0.id == id }) {
                slots.insert(p, at: 0)
            } else if slots.isEmpty, assets.count == 1, let p = panels.first(where: { selectedPanels.map(\.id).contains($0.id) }) {
                slots = [p]
            }
            var last = i
            func fill(_ slots: [PageLayout.PlacedPanel], on k: Int) {
                for p in slots {
                    guard let a = rest.popFirst() else { break }
                    c.pages[k].root.updatePanel(p.id) { $0.picture = SmartLayout.framed(a, in: p, store: store) }
                    last = k
                }
            }
            fill(slots, on: i)
            for k in c.story where k > i {
                fill(c.layout(c.pages[k]).panels.filter { c.pages[k].isEmpty($0.panel) && !$0.panel.note.isEmpty }, on: k)
            }
            if !rest.isEmpty { c.pages.insert(contentsOf: SmartLayout.pages(from: Array(rest), comic: c, store: store), at: last + 1) }
            c.bind()
        }
    }

    /// Puts somebody from the cast on the page: where they were let go of, in the selected panel, or in the first one with nobody in it.
    func enter(_ name: String, at p: CGPoint? = nil) {
        var cast = comic
        cast.fillParts()
        let panels = layout.panels
        let chosen = selectedPanels.map(\.id)
        guard let m = cast.member(name),
            let panel = p.flatMap({ layout.panel(near: $0) }) ?? panels.first(where: { chosen.contains($0.id) }) ?? panels.first(where: {
                page.figures(in: $0.id).isEmpty
            }) ?? panels.first
        else { return }
        let r = PageRenderer.pictureRect(panel)
        let at = p ?? CGPoint(x: r.midX, y: r.minY + r.height * 0.42)
        let others = page.figures(in: panel.id)
        let style = comic.style
        let store = store
        let on = page.id
        Task {
            let new = await Task.detached(priority: .userInitiated) { () -> Sticker? in
                var s = Staging(store)
                return s.enter(m, panel, with: others, at: at, style)
            }.value
            guard let new, let i = comic.pages.firstIndex(where: { $0.id == on }) else { return }
            change("Add \(name.asName)") { c in
                if m.photos.isEmpty, let k = c.cast.firstIndex(where: { $0.name == name }) { c.cast[k].player = m.player }
                // Over whoever is there already, under what they say.
                let top = c.pages[i].elements.lastIndex { if case .sticker(let s) = $0 { s.within == panel.id } else { false } }
                c.pages[i].elements.insert(.sticker(new), at: top.map { $0 + 1 } ?? 0)
            }
            if pageIndex == i { selection = .elements([new.id]) }
        }
    }

    /// Has the selected cut-out stand in the panel it is over, or stuck on top of the page.
    func stand(_ inside: Bool) {
        guard let s = selectedSticker else { return }
        let panel = inside ? layout.panel(near: s.center)?.id : nil
        editSticker(inside ? "Put in Panel" : "Put on Top") { $0.within = panel }
    }

    func addSticker(_ asset: String, at p: CGPoint) {
        let size = store.size(asset)
        let w = min(comic.size.width * 0.42, comic.size.height * 0.42 * size.width / max(size.height, 1))
        let s = Sticker(asset: asset, center: p, width: w)
        changePage("Add Cut-out") { $0.elements.append(.sticker(s)) }
        selection = .elements([s.id])
    }

    // MARK: Words

    @discardableResult
    func addBalloon(_ kind: Balloon.Kind, at p: CGPoint, tip: CGPoint? = nil) -> UUID {
        var b = Balloon(kind: kind, text: "", center: p)
        if kind.isSaid, let tip {
            b.tails = [Tail(tip: tip, bend: tip.x > p.x ? -0.28 : 0.28)]
            b.speaker = speaker(near: tip)?.name ?? ""
        }
        changePage("Add \(kind == .caption ? "Caption" : kind == .plain ? "Words" : "Balloon")") { $0.elements.append(.balloon(b)) }
        selection = .elements([b.id])
        tool = .select
        typing = b.id
        return b.id
    }

    func addEffect(at p: CGPoint, _ preset: EffectPreset = EffectPreset.all[0]) {
        var e = preset.effect(at: p)
        let width = layout.panel(near: p)?.bounds.width ?? CGFloat(comic.size.width)
        let k = min(1, width * 0.8 / max(EffectArt(e).reach(e).width, 1))
        e.size *= k
        e.depth *= k
        e.outlineWidth *= max(k, 0.6)
        changePage("Add Sound Effect") { $0.elements.append(.effect(e)) }
        selection = .elements([e.id])
        tool = .select
        typing = e.id
    }

    /// Whoever of the people in the panel under `p` is nearest to it.
    private func speaker(near p: CGPoint) -> SceneInfo.Face? {
        guard let panel = layout.panel(near: p) else { return nil }
        return page.figures(in: panel.id).flatMap { store.faces(of: $0, known: true) }.filter { panel.outline.contains($0.mouth) }.min {
            $0.mouth.distance(to: p) < $1.mouth.distance(to: p)
        }
    }

    /// The nearest mouth in the panel under `p`, or somewhere sensible below it.
    func voice(near p: CGPoint) -> CGPoint {
        guard let panel = layout.panel(near: p) else { return CGPoint(x: p.x, y: p.y + 60) }
        if let f = speaker(near: p) { return AutoLetterer.tip(from: p, to: f.mouth, of: f.box) }
        if let picture = panel.panel.picture, let scene = store.knownScene(picture.asset), !scene.faces.isEmpty {
            let size = store.size(picture.asset)
            let rect = PageRenderer.pictureRect(panel)
            let mouths = scene.faces.map {
                (picture.pagePoint($0.mouth, size: size, in: rect), picture.pageRect($0.box, size: size, in: rect))
            }.filter { panel.outline.contains($0.0) }
            if let (m, face) = mouths.min(by: { $0.0.distance(to: p) < $1.0.distance(to: p) }) {
                return AutoLetterer.tip(from: p, to: m, of: face)
            }
        }
        return CGPoint(x: p.x + 14, y: min(panel.bounds.maxY - 12, p.y + 62))
    }

    func letterPages(_ which: Range<Int>? = nil) {
        let script = Script(parsing: comic.script)
        guard script.lineCount > 0 else {
            say("The script has no dialogue yet.")
            return
        }
        letter(script, pages: which ?? 0..<comic.pages.count)
    }

    func letter(_ script: Script, pages which: Range<Int>, name: String = "Letter Pages", then: (@MainActor () -> Void)? = nil) {
        let comic = comic
        let store = store
        let director = AI.shared.director
        run("Lettering") { report in
            var script = script
            if let director {
                // Judgment calls only: if Jev can’t be reached, punctuation decides as usual.
                do { script = try await director.deliveries(for: script) } catch let e as AIFailure {
                    self.say("Lettered without Jev. \(e.localizedDescription)")
                }
            }
            let words = script
            let pages = await Task.detached { [script = words] () -> [Int: Page] in
                var out: [Int: Page] = [:]
                for i in which {
                    guard let words = comic.written(i, in: script) else { continue }
                    out[i] = AutoLetterer(comic, store: store).letter(comic.pages[i], with: words)
                }
                return out
            }.value
            self.change(name) { c in for (i, p) in pages where c.pages.indices.contains(i) && c.pages[i].id == p.id { c.pages[i] = p } }
            let missing = script.pages.count - self.comic.story.count
            if missing > 0 {
                self.say(
                    missing == 1 ? "The script has one more page than the comic." : "The script has \(missing) more pages than the comic.")
            }
            then?()
        }
    }

    /// Adds a page for every page the script has and the comic doesn’t.
    func buildPagesFromScript() {
        let script = Script(parsing: comic.script)
        guard !script.pages.isEmpty else {
            say("Write a script first.")
            return
        }
        change("Build Pages") { c in
            // An untouched blank page doesn’t count.
            if c.story.count == 1, let i = c.story.first, c.pages[i].elements.isEmpty,
                c.pages[i].root.panels.allSatisfy({ $0.picture == nil && $0.backdrop == .blank })
            {
                c.pages.remove(at: i)
            }
            let new = script.pages.dropFirst(c.story.count).map { PageBuilder.page(for: $0, comic: c) }
            c.pages.insert(contentsOf: new, at: c.back ?? c.pages.count)
        }
        letter(script, pages: 0..<comic.pages.count, name: "Build Pages")
    }

    // MARK: Arranging

    func deleteSelection() {
        switch selection {
        case .none: break
        case .elements(let ids):
            changePage("Delete") { page in
                page.elements.removeAll { ids.contains($0.id) }
                for i in page.elements.indices {
                    if case .balloon(var b) = page.elements[i], let j = b.joinedTo, ids.contains(j) {
                        b.joinedTo = nil
                        page.elements[i] = .balloon(b)
                    }
                }
            }
        case .panels(let ids):
            if selectedPanels.contains(where: { !page.isEmpty($0) }) {
                changePage("Remove Picture") { page in
                    page.clearFigures(in: Set(ids))
                    for id in ids {
                        page.root.updatePanel(id) {
                            $0.picture = nil
                            $0.popsOut = false
                        }
                    }
                }
            } else {
                removeSelectedPanels()
            }
        }
    }

    func duplicateSelection() {
        let copies = selectedElements.map { $0.duplicated(offset: 14) }
        guard !copies.isEmpty else { return }
        changePage("Duplicate") { $0.elements += copies }
        selection = .elements(copies.map(\.id))
    }

    func reorder(toFront: Bool) {
        let ids = selectedElements.map(\.id)
        changePage(toFront ? "Bring to Front" : "Send to Back") { page in
            let picked = page.elements.filter { ids.contains($0.id) }
            let rest = page.elements.filter { !ids.contains($0.id) }
            page.elements = toFront ? rest + picked : picked + rest
        }
    }

    var canJoin: Bool {
        selectedElements.count > 1
            && selectedElements.allSatisfy {
                if case .balloon(let b) = $0 { return b.kind.isSaid }
                return false
            }
    }
    var isJoined: Bool {
        selectedElements.contains {
            if case .balloon(let b) = $0 { return PageRenderer.family(of: b, in: page).count > 1 }
            return false
        }
    }

    func joinSelection() {
        let ids = selectedElements.map(\.id)
        changePage("Join Balloons") { page in
            var last: UUID?
            for i in page.elements.indices where ids.contains(page.elements[i].id) {
                guard case .balloon(var b) = page.elements[i] else { continue }
                if let last {
                    b.joinedTo = last
                    b.tails = []
                }
                last = b.id
                page.elements[i] = .balloon(b)
            }
        }
    }

    func separateSelection() {
        let ids = Set(selectedElements.map(\.id))
        changePage("Separate Balloons") { page in
            for i in page.elements.indices {
                guard case .balloon(var b) = page.elements[i], let j = b.joinedTo, ids.contains(b.id) || ids.contains(j) else { continue }
                b.joinedTo = nil
                if b.tails.isEmpty { b.tails = [Tail(tip: CGPoint(x: b.center.x + 14, y: b.center.y + 58))] }
                page.elements[i] = .balloon(b)
            }
        }
    }

    func nudge(_ dx: CGFloat, _ dy: CGFloat) {
        let ids = Set(selectedElements.map(\.id))
        changePage("Move", merge: "nudge") { page in
            for e in page.elements where ids.contains(e.id) { move(e, to: e.center.moved(dx, dy), on: &page) }
        }
    }

    /// Puts something somewhere else. What somebody says goes on pointing at their mouth.
    func move(_ e: Element, to p: CGPoint, within panel: UUID? = nil, on page: inout Page) {
        guard let i = page.elements.firstIndex(where: { $0.id == e.id }) else { return }
        guard case .sticker(var s) = page.elements[i] else {
            page.elements[i].center = p
            return
        }
        s.center = p
        if s.within != nil, let panel { s.within = panel }
        page.move(s, picture: store.size(s.asset))
    }

    // MARK: Long jobs

    /// Runs something slow with a progress bar, one job at a time.
    func run(_ title: String, _ body: @escaping @MainActor (_ report: @escaping @MainActor (Double?) -> Void) async throws -> Void) {
        task?.cancel()
        job = Work(title: title, progress: nil)
        // Quick jobs never show a bar.
        let show = Task {
            try await Task.sleep(for: .milliseconds(250))
            try Task.checkCancellation()
            work = job
        }
        isWorking = true
        task = Task {
            do {
                try await body { [weak self] p in
                    guard let self else { return }
                    job.progress = p
                    if work != nil { work = job }
                }
            } catch is CancellationError {} catch let e as URLError where e.code == .cancelled {} catch {
                say(error.localizedDescription)
                Account.shared.explain(error, over: window)
            }
            show.cancel()
            if !Task.isCancelled {
                work = nil
                isWorking = false
            }
        }
    }

    /// Whether something else can start. What is under way may cost money, so nothing stops it but the button for that.
    func isFree() -> Bool {
        guard let work else { return true }
        say("“\(work.title)” is still under way. Wait for it, or stop it first.")
        return false
    }

    private var job = Work(title: "", progress: nil)
    /// What a long job is on now.
    func doing(_ title: String) {
        job.title = title
        if work != nil { work = job }
    }

    func cancelWork() {
        task?.cancel()
        work = nil
        isWorking = false
    }

    private var noticeTask: Task<Void, Never>?
    /// Whatever the last message said is no longer so.
    func hush() {
        noticeTask?.cancel()
        notice = nil
    }

    func say(_ text: String) {
        notice = text
        NSAccessibility.post(
            element: NSApp.mainWindow as Any, notification: .announcementRequested,
            userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        noticeTask?.cancel()
        noticeTask = Task {
            try? await Task.sleep(for: .seconds(max(4, Double(text.count) / 14)))
            if !Task.isCancelled { notice = nil }
        }
    }
}

/// Where a picture can come from.
enum PictureSource: Sendable {
    case file(URL)
    case data(Data)
    func add(to store: AssetStore) -> String? {
        switch self {
        case .file(let u):
            let scoped = u.startAccessingSecurityScopedResource()
            defer { if scoped { u.stopAccessingSecurityScopedResource() } }
            return store.add(contentsOf: u)
        case .data(let d): return store.add(d)
        }
    }
}
