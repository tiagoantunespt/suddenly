import AppKit
import ComicCore
import UniformTypeIdentifiers

/// A book somebody wrote, and what should be drawn for it. What it is called, who wrote it, how large it is and who is in it goes with the comic.
struct BookPlan: Equatable {
    var file: URL
    var text: Manuscript
    /// What was suggested, and what its writer has thought of.
    var ideas = Ideas()
    /// The scenes that are going to be drawn.
    var chosen: Set<UUID> = []
    /// The idea for the cover that is taken. nil when there isn't going to be one.
    var cover: UUID?
    /// Scenes that came the last time somebody was asked for more.
    var new: Set<UUID> = []
    var blurb = ""
    /// What the writer would like, for whoever reads the book.
    var wishes = ""
    /// Whether somebody has counted the pages of the printed book, and it isn't a guess any more.
    var isCounted = false

    var isEmpty: Bool { ideas.scenes.isEmpty && ideas.covers.isEmpty }
    /// Whether somebody has read it and suggested something.
    var wasRead: Bool { ideas.scenes.contains { !$0.passage.isEmpty } }
    /// A file in another size says nothing about how long the printed book is going to be.
    func isGuessed(in size: PageSize) -> Bool { !isCounted && text.size != size }

    var commission: Commission {
        Commission(
            scenes: ideas.scenes.filter { chosen.contains($0.id) },
            cover: cover.flatMap { id in ideas.covers.first { $0.id == id }?.shows }, blurb: blurb)
    }

    mutating func change(scene id: UUID, _ body: (inout Ideas.Scene) -> Void) {
        if let i = ideas.scenes.firstIndex(where: { $0.id == id }) { body(&ideas.scenes[i]) }
    }
    mutating func change(cover id: UUID, _ body: (inout Ideas.Cover) -> Void) {
        if let i = ideas.covers.firstIndex(where: { $0.id == id }) { body(&ideas.covers[i]) }
    }
}

extension Plan {
    /// Starts anew with a book. `c` becomes the comic its pictures are going to be in.
    mutating func read(_ file: URL, _ text: Manuscript, _ c: inout Comic) {
        self = Plan()
        // Nobody prints a novel on office paper, so a file like that only says what it was written on.
        let size = [.letter, .a4].contains(text.size) ? PageSize.books[2] : text.size
        c = Comic(size: size)
        c.title = text.title ?? "Untitled"
        c.author = text.author
        c.volume = Volume(pages: text.length(printedIn: size))
        c.style.titles = .classic
        style = .painted
        c.style.look = style.look
        tone = ""
        book = BookPlan(file: file, text: text)
    }

    /// Takes in what somebody suggests who has read the book. Whatever its writer has said or chosen by now stays.
    mutating func take(_ ideas: Ideas, _ c: inout Comic) {
        guard var b = book else { return }
        let before = Set(b.ideas.scenes.map(\.id))
        let isFirst = !b.wasRead
        b.ideas.add(ideas)
        b.new = isFirst ? [] : Set(b.ideas.scenes.map(\.id)).subtracting(before)
        if isFirst {
            b.chosen.formUnion(ideas.best(Self.few))
            if b.cover == nil { b.cover = ideas.favorites.first { id in ideas.covers.contains { $0.id == id } } }
        }
        if b.blurb.isEmpty { b.blurb = ideas.blurb }
        if c.title.isEmpty || c.title == "Untitled", !ideas.title.isEmpty { c.title = ideas.title }
        if c.author?.isEmpty ?? true, !ideas.author.isEmpty { c.author = ideas.author }
        for m in ideas.people where c.member(m.name) == nil { c.cast.append(m) }
        if !chosen.contains(.style), let s = ideas.style, Scout.styles.contains(s) {
            style = s
            c.style.look = s.look
        }
        if !chosen.contains(.titles), let t = ideas.titles { c.style.titles = t }
        book = b
    }
    /// How many scenes are ticked to begin with.
    private static let few = 4

    /// Puts a book aside for a comic that starts from nothing.
    mutating func shelve(_ c: inout Comic) {
        guard book != nil else { return }
        self = Plan()
        c = Comic()
    }
}

extension Guide {
    // MARK: Which book

    /// A PDF of one page is a picture, and one of more is a book.
    static func isBook(_ u: URL) -> Bool {
        u.pathExtension.lowercased() == "pdf" && (CGPDFDocument(u as CFURL)?.numberOfPages ?? 0) > 1
    }

    func chooseBook() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.pdf]
        p.message = "Choose your book, as a PDF. Every app that books are written in can save one."
        if p.runModal() == .OK, let u = p.url { open(book: u) }
    }

    func open(book file: URL) {
        Welcome.stopTyping()
        guard editor.isFree() else { return }
        let editor = editor
        editor.run("Opening the book") { [weak self] _ in
            let text: Manuscript
            do { text = try await Task.detached(priority: .userInitiated) { try Manuscript(file) }.value } catch {
                self?.explain(error, file)
                return
            }
            try Task.checkCancellation()
            editor.replan("Open a Book", fills: false) { c, p in p.read(file, text, &c) }
            editor.hush()
            self?.go(.book)
        }
    }

    /// Why a book can’t be opened is said where nobody overlooks it.
    private func explain(_ error: Error, _ file: URL) {
        let a = NSAlert()
        a.messageText = "“\(file.lastPathComponent)” can’t be read"
        a.informativeText = error.localizedDescription
        if let w = Welcome.window { a.beginSheetModal(for: w) } else { a.runModal() }
    }

    /// Another paper size takes another number of pages, unless somebody has counted them.
    func resize(_ s: PageSize) {
        change("Change Page") { c, p in
            c.size = s
            if let b = p.book, !b.isCounted { c.volume?.pages = b.text.length(printedIn: s) }
        }
    }
    /// nil for a book that is never printed.
    func print(on paper: Volume.Paper?) {
        change("Change Paper") { c, p in
            guard let paper, let b = p.book else {
                c.volume = nil
                return
            }
            c.volume = Volume(pages: c.volume?.pages ?? b.text.length(printedIn: c.size), paper: paper)
        }
    }

    /// The way on from any step. Whatever that is, the button says it.
    func onward() {
        switch step {
        case .pictures, .art: make()
        case .scenes where isUnread && reads == .model: haveItRead()
        case .scenes where isUnread && reads == .agent: askAgent()
        default: next()
        }
    }

    // MARK: What is drawn for it

    /// Nobody has suggested anything yet, and nobody has thought of anything.
    var isUnread: Bool { plan.book?.ideas.scenes.isEmpty ?? true }
    /// Whether there is anything to make.
    var hasOrdered: Bool { plan.book.map { $0.commission.cover != nil || $0.commission.count > 0 } ?? false }

    /// With neither an account nor a key, a connected agent is who reads it.
    var reads: Reader { reader ?? (agent != nil ? .agent : AI.shared.canGenerate ? .model : .writer) }

    /// Has a model read the book, once its writer has said yes to where it goes and what that costs.
    func haveItRead() {
        guard let book = plan.book, let window = Welcome.window, editor.isFree() else { return }
        Welcome.stopTyping()
        let a = NSAlert()
        let (text, send) = AI.warning(before: book.text, for: AI.shared.desk, judged: AI.shared.director != nil)
        a.messageText = "Send your book to be read?"
        a.informativeText = text
        a.addButton(withTitle: send)
        a.addButton(withTitle: "Cancel")
        a.beginSheetModal(for: window) { if $0 == .alertFirstButtonReturn { self.read(book) } }
    }

    private func read(_ book: BookPlan) {
        let ai = AI.shared
        let scout = Scout(ai.router)
        let director = ai.director
        let most = ai.maker == .account ? Scout.mostOnAPlan : Scout.most
        var known = book.ideas
        known.people = editor.comic.cast
        let editor = editor
        editor.run("Reading your book") { _ in
            defer { Account.shared.refresh() }
            var (ideas, cost) = try await scout.read(book.text, wishes: book.wishes, besides: book.isEmpty ? nil : known, most: most)
            try Task.checkCancellation()
            if let director {
                editor.doing("Looking for the best ones")
                // Without a second opinion, whoever read the book has the last word.
                ideas = (try? await director.weigh(ideas, for: book.text)) ?? ideas
                try Task.checkCancellation()
            }
            let before = editor.plan?.book?.ideas
            editor.replan(book.isEmpty ? "Suggest Pictures" : "Suggest More", fills: false) { c, p in p.take(ideas, &c) }
            guard let now = editor.plan?.book?.ideas else { return }
            let counts = [
                (now.scenes.count - (before?.scenes.count ?? 0), "scene"), (now.covers.count - (before?.covers.count ?? 0), "cover"),
            ].filter { $0.0 > 0 }.map { "\($0) \($1)\($0 == 1 ? "" : "s")" }
            editor.say(
                (counts.isEmpty ? "Nothing new this time" : "\(counts.joined(separator: " and ")) suggested")
                    + (cost.map { String(format: " for $%.2f.", $0) } ?? "."))
        }
    }

    /// Has an agent read the book and do the rest with its writer. The writer sends the request.
    func askAgent() {
        guard let book = plan.book, let a = agent else { return }
        Welcome.stopTyping()
        let request = Order.request(for: book, editor.comic, to: a)
        if let link = a.link(asking: request) {
            Browser.open(link)
            editor.say("Send the request in \(a.name). You choose the pictures there.")
        } else {
            NSPasteboard.app.put(request)
            editor.say("The request is copied. Paste it into \(a.name), and choose the pictures there.")
        }
    }

    func addScene() {
        let s = Ideas.Scene()
        change("Add a Scene") { _, p in
            p.book?.ideas.scenes.append(s)
            p.book?.chosen.insert(s.id)
        }
        pointedScene = s.id
    }
    func addCover() {
        // One that nobody has described yet is as good as a new one.
        let c = plan.book?.ideas.covers.first { $0.shows.isEmpty } ?? Ideas.Cover()
        change("Choose a Cover") { _, p in
            if p.book?.ideas.covers.contains(where: { $0.id == c.id }) == false { p.book?.ideas.covers.append(c) }
            p.book?.cover = c.id
        }
    }

    // MARK: The stage

    private func shown(_ book: BookPlan) -> Commission {
        step == .cover ? Commission(cover: book.commission.cover, blurb: book.blurb) : book.commission
    }

    func sheets(for book: BookPlan) -> [String] {
        guard step == .cover || step == .art else { return [] }
        let c = shown(book)
        let n = c.scenes.filter { !$0.shows.isEmpty }.count
        let inside = n == 0 ? [] : (1...n).map { "Picture \($0) of \(n)" }
        return c.cover == nil ? inside : ["Front"] + inside + (editor.comic.volume == nil ? [] : ["Back"])
    }

    func scene(for book: BookPlan) -> Scene {
        let c = shown(book)
        if step == .cover || step == .art, c.cover != nil || c.count > 0 {
            return .bound(editor.comic, c, book.text, page, staged: step == .art && best == .cast)
        }
        let s = step == .scenes ? shownScene : nil
        return .leaf(book.file, s?.page ?? 1, s?.passage ?? "")
    }

    /// The one whose page is on the stage while scenes are chosen.
    var shownScene: Ideas.Scene? {
        guard let book = plan.book else { return nil }
        let all = book.ideas.scenes
        return all.first { $0.id == pointedScene } ?? all.first { book.chosen.contains($0.id) } ?? all.first
    }

    // MARK: Making it

    /// Lays out a page for every picture, and the cover, and opens that.
    func make(for book: BookPlan) {
        let what = book.commission
        let text = book.text
        let comic = editor.comic
        if best == .agent {
            guard let agent else { return }
            let store = editor.store
            let style = plan.style
            isMaking = true
            Task {
                let made = await Task.detached(priority: .userInitiated) { comic.commissioned(what, for: text, store: store) }.value
                isMaking = false
                give(made, store, to: agent, renamed: false) { Order.request(for: $0, of: book, to: agent, style: style) }
            }
            return
        }
        let order = Order(style: plan.style, way: best, pictures: best == .own ? mine : [])
        begin(order) { comic.commissioned(what, for: text, staged: order.way == .cast, store: $0) }
    }
}

extension Order {
    /// What an agent is asked who reads the book, and suggests something before it draws.
    static func request(for book: BookPlan, _ comic: Comic, to a: KnownAgent) -> String {
        var out = "I wrote a book and would like pictures for it, made with Suddenly. Here it is: \(book.file.path)\n\n"
        out += AgentSetup.standard.means(for: a) + " It is for a book, so tell start_here that: making is “book”.\n\n"
        let title = comic.title == "Untitled" ? "" : comic.title
        let name = [title.isEmpty ? "" : "It is called “\(title)”", (comic.author ?? "").isEmpty ? "" : "by \(comic.author!)"]
            .filter { !$0.isEmpty }.joined(separator: title.isEmpty ? "" : ", ")
        if !title.isEmpty { out += name + ". " }
        out +=
            comic.volume.map {
                "It gets printed on pages of \(comic.size.inches), \($0.paper.isBlack ? "in black ink" : "in color"), and will have \(book.isGuessed(in: comic.size) ? "about " : "")\($0.pages) of them."
            }
            ?? "It is an ebook and doesn’t get printed, so its pictures can be in color, and it needs no back cover. Its pages are \(comic.size.inches)."
        out += "\n\n"
        if !book.wishes.isEmpty { out += "What I have in mind: \(book.wishes)\n\n" }
        return out + "Read it, then suggest scenes and covers. Draw nothing before I have chosen."
    }

    /// What an agent is asked once it has been decided what to draw.
    static func request(for file: URL, of book: BookPlan, to a: KnownAgent, style: Illustrator.Style) -> String {
        let c = book.commission
        var out =
            "Draw the pictures for my book in Suddenly. The file is open there already, with a page for every picture and a note on each of what goes there\(c.cover == nil ? "" : ", and with its cover"): \(file.path)\n\n"
        out +=
            AgentSetup.standard.means(for: a)
            + " It is for a book, so tell start_here that: making is “book”. I have chosen what to draw, so go on from there.\n\n"
        out += "The book itself is here, if you have to look something up: \(book.file.path)\n\n"
        return out
            + "Draw them yourself as vector art, in this style: \(style.name.lowercased()). Everybody in them has to look the same every time, and the way the book says. Look at the finished pages and fix what isn’t right."
    }
}

extension Manuscript {
    /// How long it is, as people would say it: “about 111,000 words”.
    var length: String {
        let n = words
        guard n >= 1000 else { return n == 1 ? "one word" : "\(n) words" }
        let step = n < 10_000 ? 100 : 1000
        return "about \((Int((Double(n) / Double(step)).rounded()) * step).formatted()) words"
    }
}

extension AI {
    /// Where a book goes to be read.
    enum Desk {
        /// Suddenly’s own server, with so many scripts left on the plan.
        case plan(left: Int?)
        /// OpenRouter, for a model of this name.
        case router(String)
        case own(String)
    }

    var desk: Desk {
        maker == .account
            ? .plan(left: Account.shared.me?.allowance.scriptsLeft)
            : base.host == "openrouter.ai" ? .router(textModel) : .own(base.host ?? "one without a name")
    }

    /// The model that reads, by the name people know it by: “Claude Sonnet 5.6”.
    var readerName: String { Self.name(textModel) }
    static func name(_ model: String) -> String {
        (model.split(separator: "/").last ?? "the model in Settings").split(separator: "-").map {
            ["gpt", "glm"].contains($0) ? $0.uppercased() : $0.prefix(1).uppercased() + $0.dropFirst()
        }.joined(separator: " ")
    }

    /// What having a book read costs, in a sentence.
    func price(reading book: Manuscript) -> String { Self.price(reading: book, at: desk) }
    private static func price(reading book: Manuscript, at desk: Desk) -> String {
        switch desk {
        case .plan(let left):
            return left.map {
                $0 == 0 ? "You have no scripts left." : "It uses one of the \($0) script\($0 == 1 ? "" : "s") you have left."
            } ?? ""
        case .router(let model):
            guard let p = Scout.price(of: book, with: model) else { return "OpenRouter charges your account by the length of the book." }
            return "It costs about $\(String(format: "%.2f", max(p, 0.01))) on your OpenRouter account."
        case .own: return "Your own server does the work."
        }
    }

    /// The same for its pictures.
    func price(painting n: Int) -> String {
        if maker == .account {
            guard let left = Account.shared.me?.allowance.picturesLeft else { return "" }
            if n <= left { return price(pictures: n) }
            return left == 0
                ? "You have no pictures left, so the pages stay empty until you have more."
                : "It takes \(n) pictures and you have \(left), so the last pages stay empty."
        }
        guard base.host == "openrouter.ai" else { return "Your own server paints them." }
        return n == 1
            ? "It is one paid picture on your OpenRouter account." : "Each of the \(n) is a paid picture on your OpenRouter account."
    }

    /// Where a book goes, what becomes of it there and what that costs: everything its writer has to know before saying yes.
    /// `judged`: whether Jev gets to see what was suggested.
    static func warning(before book: Manuscript, for desk: Desk, judged: Bool) -> (text: String, button: String) {
        var out: [String] = []
        var button = "Send the Book"
        let whole = "The whole book goes, \(book.length),"
        switch desk {
        case .plan:
            let some = book.told(in: Scout.mostOnAPlan).pages
            let isWhole = some >= book.pages.filter { !$0.isEmpty }.count
            if !isWhole {
                button = "Send \(some) Pages"
                out.append(
                    "Suddenly’s AI can only take in so much at once. So it gets \(some) of the \(book.pages.count) pages: how the book starts and ends, how its chapters begin, and some in between."
                )
            }
            out.append(
                "\(isWhole ? whole : "They go") to Suddenly, and through OpenRouter to a company that runs Claude. Suddenly keeps nothing of it, and asks for a company that doesn’t train on it. That company may still hold on to it for a limited time, to find abuse."
            )
        case .router(let model):
            out.append(
                "\(whole) to OpenRouter, and from there to a company that runs \(name(model)). Suddenly asks for one that neither keeps the book nor trains on it. If there is none, it goes no further."
            )
        case .own(let host): out.append("\(whole) to your own server, \(host).")
        }
        if judged {
            out.append(
                "Jev, by TypeSafe, then says which suggestions are the best. It gets those, the pages they are about and how the book ends, and isn’t trained on any of it."
            )
        }
        if case .own = desk {} else { out.append(price(reading: book, at: desk)) }
        return (out.filter { !$0.isEmpty }.joined(separator: "\n\n"), button)
    }
}
