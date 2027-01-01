import AppKit
import ComicCore
import PDFKit
import SwiftUI

/// What goes with a comic while it is still being planned: what kind of story it is, and what somebody has said about it so far.
struct Plan: Equatable {
    enum Choice { case tone, style, size, pages, titles }

    var template = StoryTemplate.idea
    /// Whether somebody chose that one, or it is only there because something has to be.
    var isChosen = false
    var answers: [String: String] = [:], idea = ""
    /// The idea the script was last written from.
    var written: String?
    var tone = StoryTemplate.idea.tone, style = StoryTemplate.idea.style, pages = StoryTemplate.idea.pages
    /// What somebody chose themselves. Another kind of story leaves that alone.
    var chosen: Set<Choice> = []
    /// Whether it gets a cover and a back. Unless somebody says so, only a story of more than one page does.
    var covers: Bool?
    /// The script as the template has it. As long as it is still that one, it goes along with names and answers.
    var filled = ""
    /// The book somebody wrote, when it is that which gets pictures. Then there is no story to choose and no script.
    var book: BookPlan?

    mutating func fill(_ c: inout Comic) {
        let script = template.script(template.parts(for: c.cast), answers)
        filled = (c.style.storybook == nil ? script : script.pageByPage).text
        c.script = filled
    }

    /// A storybook has a page for every picture, so it takes more of them.
    private func length(_ c: Comic) -> Int { c.style.storybook == nil ? template.pages : max(8, template.pages) }

    /// Tells it like a storybook, with the words under the pictures, or like a comic. A script that is somebody’s own is only divided differently.
    mutating func tellStories(_ on: Bool, _ c: inout Comic) {
        if on {
            c.style.tellStories(on: c.size)
        } else {
            c.style.storybook = nil
            c.style.letteringSize = ComicStyle().letteringSize
        }
        pages = chosen.contains(.pages) ? min(pages, Self.most(c)) : length(c)
        guard c.script != filled else { return fill(&c) }
        let script = Script(parsing: c.script)
        let new = on ? script.pageByPage : script.gathered(c.size == .strip ? 3 : 5)
        if new != script { c.script = new.text }
    }
    /// How many pages it can have.
    static func most(_ c: Comic) -> Int { c.style.storybook == nil ? 12 : 24 }

    /// Turns to another kind of story. Whoever has a photo, a name or a description from somebody comes along and takes over a part in it.
    mutating func use(_ t: StoryTemplate, _ c: inout Comic) {
        let usual = template.roles.map(\.name)
        let kept = c.cast.filter { !$0.photos.isEmpty || !$0.look.isEmpty || !usual.contains($0.name) }
        template = t
        isChosen = true
        written = nil
        answers = answers.filter { a in t.blanks.contains { $0.id == a.key } }
        if !chosen.contains(.tone) { tone = t.tone }
        if !chosen.contains(.style) { style = t.style }
        if !chosen.contains(.size) { resize(t.size, &c) }
        if !chosen.contains(.pages) { pages = length(c) }
        c.cast = t.cast
        c.sheet = nil
        c.style.look = style.look
        for m in kept { c.invite(m, for: t.cast.map(\.name)) }
        fill(&c)
    }

    /// Goes to another kind of page. The words of a storybook are as large there as they were.
    func resize(_ s: PageSize, _ c: inout Comic) {
        c.size = s
        if c.style.storybook != nil { c.style.tellStories(on: s) }
    }
}

/// The way from nothing to a comic, in five steps: what kind of story, who is in it, how it looks, what happens, and who makes the pictures.
/// Every step can be done by hand, and none of them has to be. Somebody who has written a book gets there in four others.
@MainActor
final class Guide: ObservableObject {
    static let shared = Guide()

    enum Step: CaseIterable {
        case story, cast, look, script, pictures
        /// For a book: which one it is, what is drawn for it, what goes around it, and who does that.
        case book, scenes, cover, art

        static let forComic: [Step] = [.story, .cast, .look, .script, .pictures], forBook: [Step] = [.book, .scenes, .cover, .art]
        var name: String {
            switch self {
            case .story: "Story"
            case .cast: "Cast"
            case .look: "Look"
            case .script: "Script"
            case .pictures, .art: "Pictures"
            case .book: "Book"
            case .scenes: "Scenes"
            case .cover: "Cover"
            }
        }
    }
    /// Who makes the pictures: the cast itself, cut out of their photos, a model, an agent, or whoever is asking.
    enum Way: String, CaseIterable { case cast, drawn, agent, own }
    /// Who reads a book and says what could be drawn for it: a model, an agent, or nobody, since its writer knows.
    enum Reader: String { case model, agent, writer }

    var steps: [Step] { plan.book == nil ? Step.forComic : Step.forBook }
    @Published private var place = Step.story
    /// Command-Z can take a book away again, and the steps with it.
    var step: Step { steps.contains(place) ? place : steps[0] }
    @Published var reader: Reader?
    /// The scene the pointer is on.
    @Published var pointedScene: UUID?
    /// The kind of story the pointer is on.
    @Published var pointed: StoryTemplate?
    /// The page on the stage.
    @Published var page = 0
    @Published var way: Way?
    /// Pictures somebody brought for the panels.
    @Published var mine: [PictureSource] = []
    @Published var isMaking = false
    /// Holds the comic without its pages, and the plan. Everything that can be undone is in there.
    @Published private(set) var editor: Editor
    @Published private(set) var casting: Casting
    @Published private(set) var agents: [KnownAgent] = []
    /// The agent that writes and draws, if somebody picked one. Empty means Suddenly’s own AI.
    @Published var handover = UserDefaults.standard.string(forKey: "handover") ?? "" {
        didSet { UserDefaults.standard.set(handover, forKey: "handover") }
    }
    private(set) var isForward = true
    let stagehand = Stagehand()
    /// What can be seen on the stage by now, for the run-throughs.
    var onStage: Scene?

    private init() {
        let e = Self.fresh()
        editor = e
        casting = Casting(e)
        look()
    }

    private static func fresh() -> Editor {
        var c = Comic()
        var p = Plan()
        p.use(.idea, &c)
        p.isChosen = false
        return Editor(c, store: AssetStore(), plan: p)
    }

    var plan: Plan { editor.plan ?? Plan() }

    func change(_ name: String, merge: String? = nil, _ body: (inout Comic, inout Plan) -> Void) { editor.replan(name, merge: merge, body) }

    /// Somebody may have connected an agent in the meantime.
    func look() {
        agents = KnownAgent.allCases.filter(AgentSetup.standard.isConnected)
        casting.look()
    }

    // MARK: Getting around

    func canOpen(_ s: Step) -> Bool { steps.contains(s) && (s == .story || plan.isChosen || plan.book != nil) }

    func go(_ s: Step) {
        guard canOpen(s), s != step else { return }
        Welcome.stopTyping()
        let (from, to) = (steps.firstIndex(of: step) ?? 0, steps.firstIndex(of: s) ?? 0)
        isForward = to > from
        pointed = nil
        pointedScene = nil
        page = 0
        place = s
    }
    private func turn(_ by: Int) {
        let to = (steps.firstIndex(of: step) ?? 0) + by
        if steps.indices.contains(to) { go(steps[to]) }
    }
    func next() { turn(1) }
    func back() { turn(-1) }

    func startOver() {
        Welcome.stopTyping()
        editor.cancelWork()
        editor = Self.fresh()
        casting = Casting(editor)
        casting.look()
        isForward = false
        way = nil
        reader = nil
        mine = []
        page = 0
        pointed = nil
        pointedScene = nil
        place = .story
    }

    // MARK: The story

    func pick(_ t: StoryTemplate) {
        if !plan.isChosen || plan.template != t {
            let theirs = editor.comic.script != plan.filled
            change("Choose a Story") { c, p in
                p.shelve(&c)
                p.use(t, &c)
            }
            if theirs { editor.say("“\(t.name)” comes with a script of its own. Command-Z brings yours back.") }
        }
        go(.cast)
    }

    /// Goes straight to the writing, with whatever is known already filled in. A story that is under way stays, unless another one is asked for,
    /// and Command-Z brings that back too.
    func begin(_ asked: StoryTemplate? = nil, idea: String = "", pages: Int? = nil, style: Illustrator.Style? = nil) {
        change("New Idea") { c, p in
            p.shelve(&c)
            let t = asked ?? (p.isChosen ? p.template : .idea)
            if let pages {
                p.pages = pages
                p.chosen.insert(.pages)
            }
            if let style {
                p.style = style
                c.style.look = style.look
                p.chosen.insert(.style)
            }
            if !p.isChosen || p.template != t { p.use(t, &c) }
            if !idea.isEmpty { p.idea = idea }
        }
        go(.script)
    }

    /// An idea nobody has turned into a script yet.
    var isUnwritten: Bool { !plan.idea.isEmpty && plan.written != plan.idea }
    /// Everything somebody said about what happens.
    var said: String { [plan.idea, plan.template.told(plan.answers)].filter { !$0.isEmpty }.joined(separator: "\n") }

    var isStorybook: Bool { editor.comic.style.storybook != nil }
    func tellStories(_ on: Bool) {
        guard on != isStorybook else { return }
        change(on ? "Tell as a Storybook" : "Tell as a Comic") { $1.tellStories(on, &$0) }
        page = 0
    }

    /// About as many as a page can hold and still be read.
    var panels: Int { isStorybook ? 1 : editor.comic.size == .strip ? 3 : 5 }

    /// Whether it is going to have covers. A strip or a single page goes without, unless somebody wants them.
    var getsCovers: Bool {
        plan.covers
            ?? (editor.comic.size != .strip
                && (getsWritten ? plan.pages : Script(parsing: editor.comic.script).pages.count) > 1)
    }
    /// Whether there is going to be another script than the one there is.
    private var getsWritten: Bool { isUnwritten && (AI.shared.canGenerate || agent != nil) }

    var brief: Writer.Brief {
        .init(
            idea: said, pages: plan.pages, panels: panels, tone: plan.tone, cast: editor.comic.cast, guidance: plan.template.guidance,
            staged: best == .cast, storybook: isStorybook)
    }

    func surprise() {
        let all = plan.template.ideas(plan.template.parts(for: editor.comic.cast))
        let at = all.firstIndex(of: plan.idea) ?? -1
        guard !all.isEmpty else { return }
        change("Surprise Me", merge: "idea") { $1.idea = all[(at + 1) % all.count] }
    }

    /// Has the script written from what somebody said. The one that was there can be had back.
    func write() {
        Welcome.stopTyping()
        let writer = Writer(AI.shared.router)
        let brief = brief
        let idea = plan.idea
        let editor = editor
        editor.run("Writing") { [weak self] _ in
            let (script, cast) = try await writer.write(brief)
            try Task.checkCancellation()
            editor.replan("Write Script", fills: false) { c, p in
                c.recast(cast)
                c.fillParts()
                c.script = script.text
                p.written = idea
            }
            self?.page = 0
            Account.shared.refresh()
        }
    }

    /// Who is in the cast but not in the script.
    var idle: [String] {
        let script = editor.comic.script
        return editor.comic.cast.map(\.name).filter { !script.contains($0) && !script.localizedCaseInsensitiveContains($0) }
    }

    // MARK: The pictures

    /// With neither an account nor a key, a connected agent is who does it.
    var agent: KnownAgent? { agents.first { $0.rawValue == handover } ?? (AI.shared.canGenerate ? nil : agents.first) }
    /// Somebody wants an agent for it. Whichever there is will do until they pick another.
    func callAgent() {
        if agent == nil, let a = agents.first { handover = a.rawValue }
    }
    /// Whether an agent can be opened with a request in it. The others get theirs pasted.
    func opens(_ a: KnownAgent) -> Bool { a.link(asking: "Make a comic.") != nil }
    var hasPhotos: Bool { editor.comic.cast.contains { !$0.photos.isEmpty } }

    /// What somebody chose, or else what suits what there is.
    var best: Way {
        if let way { return way }
        if let book = plan.book, AI.shared.canGenerate || agent != nil || book.commission.people(of: editor.comic.cast).isEmpty {
            // Actors can only play somebody.
            return agent != nil ? .agent : AI.shared.canGenerate ? .drawn : .own
        }
        return hasPhotos ? .cast : agent != nil ? .agent : AI.shared.canGenerate && AI.shared.covers(pictures: pictures) ? .drawn : .cast
    }

    /// How many pictures a model would draw, the cast on their own included.
    var pictures: Int { toDraw + (drawsCast ? 1 : 0) }
    /// Whether one of them is the cast.
    var drawsCast: Bool {
        var c = editor.comic
        if let book = plan.book { c.cast = book.commission.people(of: c.cast) }
        return c.wantsSheet(in: plan.style, for: toDraw)
    }
    private var toDraw: Int {
        if let book = plan.book { return book.commission.count }
        return isUnwritten && AI.shared.canGenerate
            ? plan.pages * panels : Script(parsing: editor.comic.script).pages.reduce(0) { $0 + $1.panels.count }
    }

    /// The same sheet every time, or the stage would take every look at the comic for a new one.
    private static let sheet = Page()
    /// The comic as far as it is known, without its pages.
    var draft: Comic {
        var c = editor.comic
        let title = Script(parsing: c.script).title
        c.title = title.isEmpty ? "Untitled" : title
        c.pages = [Self.sheet]
        return c
    }

    // MARK: The stage

    enum Scene: Equatable, Sendable {
        case splash
        case poster(StoryTemplate)
        case cover(Comic, Staging.Setting, String)
        case page(Comic, Int, staged: Bool, Staging.Setting, String)
        /// A page of somebody’s book, with some of its words marked.
        case leaf(URL, Int, String)
        /// What is made for a book.
        case bound(Comic, Commission, Manuscript, Int, staged: Bool)
    }

    /// What the pages are called that can be turned to on the stage.
    var sheets: [String] {
        if let book = plan.book { return sheets(for: book) }
        guard case .page = scene else { return [] }
        let n = max(1, Script(parsing: editor.comic.script).pages.count)
        return (1...n).map { "Page \($0) of \(n)" }
    }

    var scene: Scene {
        let plan = plan
        if let book = plan.book { return scene(for: book) }
        let usual = plan.template.usual
        func cover() -> Scene {
            var c = draft
            c.script = ""
            return .cover(c, usual, plan.tone)
        }
        switch step {
        case .story:
            if let t = pointed, !plan.isChosen || t != plan.template { return .poster(t) }
            return plan.isChosen ? cover() : .splash
        // The words of a storybook are as much of how it looks as the pictures.
        case .look where isStorybook: return .page(draft, page, staged: true, usual, plan.tone)
        case .cast, .look: return cover()
        default: return .page(draft, page, staged: step == .script || best == .cast, usual, plan.tone)
        }
    }

    // MARK: Making it

    /// Lays the comic out and opens it. Whatever takes longer goes on there, where it can be watched, stopped and undone.
    func make() {
        guard !isMaking else { return }
        Welcome.stopTyping()
        if let book = plan.book { return make(for: book) }
        if best == .agent {
            if let agent { handOver(to: agent, writing: isUnwritten) }
            return
        }
        let writes = isUnwritten && AI.shared.canGenerate && agent == nil
        let order = Order(
            brief: writes ? brief : nil, style: plan.style, way: best, pictures: best == .own ? mine : [], usual: plan.template.usual,
            tone: plan.tone, covers: getsCovers)
        let store = editor.store
        var comic = draft
        comic.pages = [Page()]
        remember(comic.cast)
        isMaking = true
        Task {
            if writes {
                // Until there is a script, the idea itself is pencilled in.
                comic.script = ""
                comic.title = "Untitled"
                comic.pages = [Page(root: .panel(Panel(note: plan.idea)))]
            } else {
                comic = await Task.detached(priority: .userInitiated) { [comic] in
                    var c = comic.laidOut(staged: order.way == .cast, usual: order.usual, tone: order.tone, store: store)
                    guard order.way == .cast, order.covers else { return c }
                    for role in [Page.Role.cover, .back] { c.putOn(role, usual: order.usual, tone: order.tone, store: store) }
                    return c
                }.value
            }
            open(comic, store, order)
        }
    }

    /// Opens what was planned, and goes on with it there.
    func open(_ comic: Comic, _ store: AssetStore, _ order: Order) {
        let d = ComicDocument.open(comic, store: store)
        let isBook = plan.book != nil
        isMaking = false
        startOver()
        d.editor.make(order)
        if isBook, !d.editor.isWorking { d.editor.say(Editor.onward) }
    }
    func begin(_ order: Order, _ comic: @escaping @Sendable (AssetStore) -> Comic) {
        let store = editor.store
        isMaking = true
        Task { open(await Task.detached(priority: .userInitiated) { comic(store) }.value, store, order) }
    }

    private func remember(_ cast: [CastMember]) {
        let store = editor.store
        Task.detached(priority: .utility) { try? People().remember(cast, from: store) }
    }

    /// Saves what there is, opens it, and gives the rest to an agent, who works on that file. The person sends the request.
    func handOver(to a: KnownAgent, writing: Bool) {
        Welcome.stopTyping()
        let plan = plan
        let store = editor.store
        let brief = brief
        var comic = draft
        comic.pages = [Page()]
        remember(comic.cast)
        if writing {
            comic.pages = [Page(root: .panel(Panel(note: said)))]
            comic.script = ""
            if comic.title.isEmpty || !plan.idea.isEmpty { comic.title = plan.template == .idea ? "New comic" : plan.template.name }
        } else {
            comic = comic.laidOut(staged: false, store: store)
        }
        let (hasPhotos, covers) = (hasPhotos, getsCovers)
        give(comic, store, to: a, renamed: true) {
            Order.request(for: $0, to: a, brief, style: plan.style, writing: writing, hasPhotos: hasPhotos, covers: covers)
        }
    }

    /// Saves a comic, opens it, and has an agent go on with that file. A comic is called what its file is. A book has a name already.
    func give(_ comic: Comic, _ store: AssetStore, to a: KnownAgent, renamed: Bool, asking: (URL) -> String) {
        var comic = comic
        let url = ComicFile.free(comic.title)
        if renamed { comic.title = url.deletingPathExtension().lastPathComponent }
        do {
            try FileManager.default.createDirectory(at: ComicFile.folder, withIntermediateDirectories: true)
            try ComicFile.create(comic, store: store, at: url)
        } catch {
            editor.say(error.localizedDescription)
            return
        }
        let request = asking(url)
        startOver()
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { d, _, error in
            if let error {
                NSApp.presentError(error)
                return
            }
            if let link = a.link(asking: request) {
                Browser.open(link)
                (d as? ComicDocument)?.editor.say("Send the request in \(a.name), and the pages fill in here while it works.")
            } else {
                NSPasteboard.app.put(request)
                (d as? ComicDocument)?.editor.say(
                    "The request is copied. Paste it into \(a.name), and the pages fill in here while it works.")
            }
        }
    }
}

/// Draws what is on the stage, one thing at a time and away from the main thread.
actor Stagehand {
    static let size = CGSize(width: 440, height: 660)
    private var posters: [String: CGImage] = [:]
    private var ground: CGImage?
    private var laid: (from: Comic, staged: Bool, usual: Staging.Setting, tone: String, comic: Comic)?
    private var bound: (from: Comic, what: Commission, staged: Bool, comic: Comic)?
    private var book: (file: URL, pdf: PDFDocument)?

    /// nil when nobody is waiting for it any more.
    func picture(_ scene: Guide.Scene, _ store: AssetStore) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        switch scene {
        case .splash: return kept("") { SampleComic.splash(scale: 2, height: Self.size.height) }
        case .poster(let t): return kept(t.id) { t.poster(Self.size) }
        case .cover(let c, let usual, let tone): return c.cover(Self.size, usual: usual, tone: tone, store: store)
        case .page(let c, let n, let staged, let usual, let tone):
            if laid.map({ $0.from != c || $0.staged != staged || $0.usual != usual || $0.tone != tone }) ?? true {
                laid = (c, staged, usual, tone, c.laidOut(staged: staged, usual: usual, tone: tone, store: store))
            }
            return laid.flatMap { page(min(n, $0.comic.pages.count - 1), of: $0.comic, store) }
        case .leaf(let file, let n, let words):
            if book?.file != file { book = PDFDocument(url: file).map { (file, $0) } }
            return book?.pdf.page(at: n - 1).flatMap { leaf($0, words, store) }
        case .bound(let c, let what, let book, let n, let staged):
            if bound.map({ $0.from != c || $0.what != what || $0.staged != staged }) ?? true {
                bound = (c, what, staged, c.commissioned(what, for: book, staged: staged, store: store))
            }
            guard let all = bound?.comic else { return nil }
            // A cover alone goes around a page with nothing on it.
            let shown =
                what.scenes.contains { !$0.shows.isEmpty }
                ? Array(all.pages.indices) : all.pages.indices.filter { all.pages[$0].role != nil }
            return shown.isEmpty ? nil : page(shown[min(n, shown.count - 1)], of: all, store)
        }
    }

    private func kept(_ key: String, _ draw: () -> CGImage?) -> CGImage? {
        if let p = posters[key] { return p }
        let p = draw()
        posters[key] = p
        return p
    }

    /// A page of somebody’s book.
    private func leaf(_ p: PDFPage, _ words: String, _ store: AssetStore) -> CGImage? {
        let box = p.bounds(for: .trimBox)
        return lying(p.rotation % 180 == 0 ? box.size : CGSize(width: box.height, height: box.width), store) { c, k in
            c.translateBy(x: 0, y: k.size.height)
            c.scaleBy(x: 1, y: -1)
            p.draw(marking: words, in: c, CGRect(origin: .zero, size: k.size))
        }
    }

    /// A page of the comic, with what goes in its empty panels pencilled in.
    private func page(_ i: Int, of comic: Comic, _ store: AssetStore) -> CGImage? {
        lying(CGSize(width: comic.size.width, height: comic.size.height), store) { c, at in
            let r = PageRenderer(comic, store: store)
            r.showsPlaceholders = true
            r.draw(comic.pages[i], in: c, scale: at.scale)
            let words = NSGraphicsContext.current
            NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
            defer { NSGraphicsContext.current = words }
            for p in comic.layout(comic.pages[i]).panels where comic.pages[i].isEmpty(p.panel) && !p.panel.note.isEmpty {
                Pencil.write(
                    p.panel.note, in: p.outline.inset(by: 8).bounds,
                    low: comic.pages[i].role == nil && comic.pages[i].elements.contains { p.outline.contains($0.center) })
            }
        }
    }

    /// Paper of some size, as large as fits on the stage, and whatever is drawn on it: from its top left corner down, in its own measure.
    private func lying(_ paper: CGSize, _ store: AssetStore, _ draw: (CGContext, (size: CGSize, scale: CGFloat)) -> Void) -> CGImage? {
        let s = Self.size
        let scale: CGFloat = 2
        let room = CGRect(x: 24, y: 24, width: s.width - 48, height: s.height - 86)
        let k = min(room.width / max(paper.width, 1), room.height / max(paper.height, 1))
        let w = paper.width * k
        let h = paper.height * k
        guard
            let c = CGContext(
                data: nil, width: Int(s.width * scale), height: Int(s.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        if ground == nil {
            var g = Comic(size: PageSize(name: "Ground", width: s.width, height: s.height))
            g.style.margin = 0
            g.style.borderWidth = 0
            g.pages = [
                Page(
                    root: .panel(
                        Panel(
                            backdrop: Backdrop(
                                kind: .dots, front: Ink(hex: 0xFFC21F), back: Ink(hex: 0xFFE27A), focus: CGPoint(x: 0.5, y: 0.35)),
                            border: .none)))
            ]
            ground = Exporter(g, store: store).bitmap(g.pages[0], scale: scale)
        }
        if let ground { c.draw(ground, in: CGRect(x: 0, y: 0, width: c.width, height: c.height)) }
        c.translateBy(x: 0, y: CGFloat(c.height))
        c.scaleBy(x: scale, y: -scale)
        let at = CGRect(x: room.midX - w / 2, y: room.midY - h / 2, width: w, height: h)
        c.setFillColor(Ink.black.cgColor)
        c.fill(at.offsetBy(dx: 7, dy: 7))
        c.fill(at.insetBy(dx: -2, dy: -2))
        c.translateBy(x: at.minX, y: at.minY)
        c.scaleBy(x: k, y: k)
        draw(c, (paper, k * scale))
        return c.makeImage()
    }
}

/// What the script asks for, pencilled into a panel in the blue that never shows up in print.
enum Pencil {
    /// `low`: at the foot of the panel, when balloons are in the middle. A cover has its title at the top and its writer at the foot.
    static func write(_ note: String, in b: CGRect, low: Bool) {
        let font = LetteringFonts.font(LetteringFonts.defaultFamily, size: min(9.5, b.width / 12), italic: true)
        let style = NSMutableParagraphStyle()
        style.alignment = .left
        style.lineSpacing = 1
        let text = NSAttributedString(
            string: LetteringRules.capitals(note, alternates: true),
            attributes: [.font: font, .foregroundColor: NSColor.pencil.withAlphaComponent(0.75), .paragraphStyle: style])
        let h = text.boundingRect(with: CGSize(width: b.width - 8, height: b.height), options: [.usesLineFragmentOrigin]).height
        text.draw(
            with: CGRect(x: b.minX + 4, y: low ? max(b.minY, b.maxY - h - 4) : b.midY - h / 2, width: b.width - 8, height: h + 2),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}
