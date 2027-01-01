import AppKit

/// What an agent can do with comics. Each change is one step the person can undo in the app.
enum Tools {
    /// Told to every agent when it connects. Some clients cut this off after 2,000 characters and some leave it out,
    /// so whatever a tool can't be used without is said with the tool.
    static let advice = """
        Suddenly is a comic maker for the Mac. These tools make and change real comics. The person can have them open in the app, sees each change as you make it, and can undo it.

        Asked for a comic? Call start_here first. It says what to ask the person about their story, all at once, and how to do the rest yourself. In short:
        1. make_comic with a script: it comes laid out and lettered. Characters can have photos, of the person's family say. They are cut out.
        2. Fill the panels. stage_cast puts the characters in front of drawn places, as they are in their photos or played by drawn actors. add_pictures takes photos, or drawings you write as SVG. draw_panels has an image model paint, which uses up pictures the person pays for: only when they asked for painted art or said yes to it.
        3. look_at every page. Look for words over faces, crowded panels, balloons far from their speakers, art that doesn't show what the script says. Fix it with letter, stage_cast, change_panels or add_pictures, and look again.
        4. Say what you made. It is open in Suddenly.

        Somebody wrote a book, and wants pictures or a cover for it? Call start_here with making: book. read_book reads its PDF.

        Pages and panels count from 1 in reading order. A cover is page 0, a back cover page -1. Positions are fractions of the page: 0,0 is its top left corner, 1,1 the bottom right. `comic` is a path or a title. Leave it out to go on with the last one you used, or the one in front in Suddenly.

        Never write a .suddenly file yourself, steer the app with the mouse, or ask the person to do steps in it. Publish only when they ask for it.
        """

    private static let script = """
        The whole comic as text, for example:
        TITLE: The Night Shift
        PAGE 1
        PANEL 1: Wide shot. A lighthouse on a rock at night, waves below.
        CAPTION: An ordinary night.
        PANEL 2: The cat looks up at a tall robot in a keeper's cap.
        CAT (thinking): He's *new*.
        KEEPER: Good evening.
        SFX: KLANG!
        After PANEL comes what a camera would see. Speakers are in capitals; in brackets thinking, whispering, shouting, radio or off-panel. *Stars* stress a word.
        """

    static let leftOut = "Leave out for the one you used last, or the one in front in Suddenly."
    private static let comic = Field.text("comic", "Path or title. \(leftOut)")
    private static let looks = Look.allCases.map(\.rawValue), styles = Illustrator.Style.allCases.map(\.rawValue),
        sizes = PageSize.all.map(\.name)
    private static let author = Field.text("author", "Who it is by, for the cover.")
    private static func paper(_ about: String) -> Field {
        .text("size", "\(about)One of \(sizes.joined(separator: ", ")), or the size a book is printed in, as in 5.25 × 8 in or 14 × 21 cm.")
    }
    private static let titleStyle = Field.pick(
        "title_style",
        "How the cover says what it is called: comic, or set like a book in one of the others. It picks light or dark letters for the picture that is there, and again when that changes.",
        TitleStyle.allCases.map(\.rawValue))
    private static let storybook = Field.yes(
        "storybook",
        "Told like a picture book: what the captions say goes under the pictures, in book letters. Made for one panel on each page.")
    private static let characters = Field.list(
        "characters", "Everybody in it. Whoever has photos already stays, listed or not.",
        [
            Field.text("name", "In capitals, as in the script.").needed,
            .text("role", "Who they are: the dad, a girl, a dog, a robot. How tall they stand and who plays them depends on it."),
            .text("look", "Age, build, hair, clothes, colors. Painted panels rely on it."),
            .texts(
                "photos",
                "Paths of photos of them on this Mac. They are cut out, to stand in panels. Several characters can have the same photo when they are all in it."
            ),
        ])

    private struct Person: Decodable {
        var name: String, role: String?, look: String?, photos: [String]?
        var member: CastMember {
            CastMember(
                name: name.uppercased().replacingOccurrences(of: ":", with: "").trimmingCharacters(in: .whitespacesAndNewlines),
                look: look ?? "", role: role ?? "")
        }
    }

    /// The characters an agent wrote down, and whoever could be cut out of the photos it had of them.
    private struct Troupe {
        var members: [CastMember], store = AssetStore(), news = ""

        /// Photos take a moment, so this comes before the comic is held.
        init?(_ people: [Person]?, _ report: Tool.Report) throws {
            guard let people else { return nil }
            members = people.map(\.member)
            guard members.allSatisfy({ !$0.name.isEmpty }) else { throw Bench.Trouble("Everybody needs a name.") }
            var paths: [String] = []
            for p in people.flatMap({ $0.photos ?? [] }) where !paths.contains(p) { paths.append(p) }
            for (n, path) in paths.enumerated() {
                report(Double(n) / Double(paths.count), "Cutting people out of photos")
                let url = file(path)
                let desk = AssetStore()
                let who = people.indices.filter { people[$0].photos?.contains(path) == true }
                guard FileManager.default.fileExists(atPath: url.path) else { throw Bench.Trouble("There is no file at \(url.path).") }
                guard let id = desk.add(contentsOf: url), let found = store.people(in: id, on: desk) else {
                    throw Bench.Trouble("\(url.lastPathComponent) isn't a picture Suddenly can read.")
                }
                guard !found.isEmpty else {
                    throw Bench.Trouble("Nobody stands out in \(url.lastPathComponent). Try one with less going on around them.")
                }
                for (i, f) in zip(who, Comic.Found.match(who.map { members[$0] }, in: found)) {
                    guard let f else {
                        throw Bench.Trouble(
                            "\(members[i].name) couldn't be told apart in \(url.lastPathComponent), where there \(found.count == 1 ? "is one figure" : "are \(found.count) figures"). Check the roles, or give a photo of them alone."
                        )
                    }
                    members[i].photos.append(f.asset)
                }
                if found.count > 1 {
                    news +=
                        "\n\(url.lastPathComponent) has \(found.count) figures in it. \(who.map { members[$0].name }.joined(separator: " and ")) \(who.count == 1 ? "was" : "were") told apart by size. Check with look_at, cast true. If it is the wrong one, give a photo of them alone."
                }
            }
        }

        /// Nobody loses their photos for being left out, and whoever has a new face has it on the pages, too.
        func join(_ c: inout ComicFile.Contents) {
            for id in members.flatMap(\.photos) { c.store.adopt(id, from: store) }
            let before = c.comic.cast
            let was = c.comic.faces
            c.comic.recast(members)
            c.comic.cast += before.filter { m in !m.photos.isEmpty && c.comic.member(m.name) == nil }
            let changed = Set(c.comic.faces.filter { was[$0.key] != nil && was[$0.key] != $0.value }.keys)
            if !changed.isEmpty { c.comic.redress(changed, store: c.store) }
        }
    }
    private struct Spot: Decodable {
        var x: Double, y: Double
        func on(_ c: Comic) -> CGPoint { CGPoint(x: min(1, max(0, x)) * c.size.width, y: min(1, max(0, y)) * c.size.height) }
    }

    private static func size(_ name: String) throws -> PageSize {
        guard let s = PageSize(named: name) else {
            throw Bench.Trouble(
                "There is no page size “\(name)”. Use one of \(sizes.joined(separator: ", ")), or something like 5.25 × 8 in.")
        }
        return s
    }
    private static func titles(_ name: String) throws -> TitleStyle {
        guard let t = TitleStyle(rawValue: name.lowercased()) else {
            throw Bench.Trouble(
                "There is no title style “\(name)”. Use one of \(TitleStyle.allCases.map(\.rawValue).joined(separator: ", ")).")
        }
        return t
    }
    private static func font(_ name: String) throws -> String {
        guard let family = LetteringFonts.family(name) else {
            throw Bench.Trouble(
                "This Mac has no font “\(name)”. It has \(LetteringFonts.titleFamilies.joined(separator: ", ")), among others.")
        }
        return family
    }
    private static func look(_ name: String) throws -> Look {
        guard let l = Look(rawValue: name.lowercased()) else {
            throw Bench.Trouble("There is no look “\(name)”. Use one of \(looks.joined(separator: ", ")).")
        }
        return l
    }
    private static func parsed(_ text: String) throws -> Script {
        let s = Script(parsing: text)
        guard !s.pages.isEmpty else {
            throw Bench.Trouble("There are no pages in that script. It needs lines like PAGE 1 and PANEL 1: what the picture shows.")
        }
        return s
    }
    private static func file(_ path: String) -> URL { URL(fileURLWithPath: (path as NSString).expandingTildeInPath) }

    static let all: [Tool] = [
        startHere, listComics, readComic, readBook, makeComic, writeScript, changeComic, changePages, stageCast, addPictures, drawPanels,
        changePanels, letter, lookAt, exportComic, openInApp, publishComic,
    ]

    // MARK: Finding and reading

    private struct Nothing: Decodable {}
    private struct Start: Decodable { var making: String? }
    private static let startHere = Tool(
        "start_here", "How to make a comic, or pictures for a book",
        "Read this before you make a comic with somebody, or pictures and a cover for a book they wrote. It says what to ask them, how to go about it, and how to check what you made.",
        [.looks],
        [
            .pick(
                "making", "comic when left out. book is for somebody who has a book, and needs pictures or a cover for it.",
                ["comic", "book"])
        ]
    ) { (_, a: Start, _) in [.text(a.making == "book" ? Playbook.book : Playbook.text)] }

    private static let listComics = Tool(
        "list_comics", "List comics", "Comics that are open in Suddenly, front one first, and those in the person's Suddenly folder.",
        [.looks], []
    ) { (bench, _: Nothing, _) in
        let open = Set(Desk.read().map(\.path))
        let all = bench.known()
        guard !all.isEmpty else { return [.text("There are no comics yet. New ones go in \(ComicFile.folder.path).")] }
        return [
            .text(
                all.prefix(40).map { u in
                    "\(u.deletingPathExtension().lastPathComponent)\(open.contains(u.path) ? " (open)" : "")\n  \(u.path)"
                }.joined(separator: "\n"))
        ]
    }

    private struct Read: Decodable { var comic: String?, pages: [Int]?, script: Bool? }
    private static let readComic = Tool(
        "read_comic", "Read a comic",
        "What is in a comic: each panel's size and place, what it should show, whether it has a picture, and every balloon, caption and sound effect with its id and position.",
        [.looks],
        [comic, .pages("pages", "Only these pages."), .yes("script", "Also give the script as text.")]
    ) { (bench, a: Read, _) in
        let url = try bench.find(a.comic)
        return [.text(try ComicFile.read(url).described(url, pages: a.pages, script: a.script ?? false))]
    }

    /// Somebody's photos next to each other, or the actor who plays them.
    private static func likeness(_ m: CastMember, _ store: AssetStore, tall: CGFloat) -> Data? {
        let photos = m.photos.prefix(3).compactMap(store.image)
        let all = photos.isEmpty ? [m.player?.picture()].compactMap { $0 } : photos
        let gap: CGFloat = 14
        let sizes = all.map { i in
            let k = tall / CGFloat(max(i.width, i.height))
            return CGSize(width: CGFloat(i.width) * k, height: CGFloat(i.height) * k)
        }
        let w = sizes.reduce(gap) { $0 + $1.width + gap }
        let h = (sizes.map(\.height).max() ?? 0) + gap * 2
        guard !all.isEmpty,
            let c = CGContext(
                data: nil, width: Int(w), height: Int(h), bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        c.setFillColor(CGColor(gray: 1, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.interpolationQuality = .high
        var x = gap
        for (i, s) in zip(all, sizes) {
            c.draw(i, in: CGRect(origin: CGPoint(x: x, y: gap), size: s))
            x += s.width + gap
        }
        return c.makeImage().flatMap(Exporter.jpeg)
    }

    private struct LookAt: Decodable { var comic: String?, pages: [Int]?, panel: Int?, close_up: Spot?, numbers: Bool?, cast: Bool? }
    private static let lookAt = Tool(
        "look_at", "Look at pages",
        "Shows finished pages as images, the way a reader sees them. Up to four pages at a time, or one panel or a part of a page close up. Or the cast: photos of the people in the comic, so you can draw them the way they are.",
        [.looks],
        [
            comic, .pages("pages", "Which pages. The first ones when left out."),
            .whole("panel", "Only this panel, close up. Needs a single page."),
            .thing(
                "close_up", "Only what is around this point of the page, large enough to check a face or a hand. Needs a single page.",
                [Field.number("x").needed, Field.number("y").needed]),
            .yes("numbers", "Mark each panel with its number."),
            .yes("cast", "Show the cast instead of pages."),
        ]
    ) { (bench, a: LookAt, _) in
        let now = try ComicFile.read(bench.find(a.comic))
        if a.cast == true {
            var c = now.comic
            c.fillParts()
            guard !c.cast.isEmpty else { throw Bench.Trouble("Nobody is in the cast yet. Name them with change_comic, characters.") }
            let drawn =
                c.sheet.flatMap { s in
                    now.store.image(s.asset).flatMap { Illustrator.reference($0, longest: 1000) }.map {
                        [Content.text("As they were painted, from left to right: \(s.names.joined(separator: ", "))"), .picture($0)]
                    }
                } ?? []
            return c.cast.prefix(12).flatMap { m in
                [Content.text(m.described)]
                    + (likeness(m, now.store, tall: c.cast.count > 4 ? 440 : 640).map { [Content.picture($0)] } ?? [])
            } + drawn
        }
        let wanted = (a.pages ?? now.comic.pages.indices.map(now.number)).prefix(4)
        let draw = Exporter(now.comic, store: now.store)
        let longest = CGFloat(wanted.count == 1 ? 1200 : 900)
        let page = max(now.comic.size.width, now.comic.size.height)
        return try wanted.flatMap { n -> [Content] in
            let i = try now.page(n)
            var p = now.comic.pages[i]
            /// Larger than it is when the whole page is shown, even if it fills all of it.
            func part(_ r: CGRect) throws -> Data {
                let scale = min(6, 1400 / max(r.width, r.height))
                guard let image = draw.bitmap(p, scale: scale)?.cropping(to: r.applying(.init(scaleX: scale, y: scale)).integral),
                    let jpeg = Exporter.jpeg(image)
                else { throw Exporter.Failure.couldNotDraw }
                return jpeg
            }
            if let k = a.panel {
                let panel = try now.panel(k, on: i)
                let r = now.comic.closeUps(of: p).first { $0.panel.id == panel.id }?.rect ?? panel.bounds
                return [.text("\(now.comic.name(of: i)), panel \(k)"), .picture(try part(r))]
            }
            if let c = a.close_up {
                // As much of the page around a corner as around its middle.
                let (size, some) = (now.comic.size, 0.4)
                let r = CGRect(
                    x: min(1 - some, max(0, c.x - some / 2)) * size.width, y: min(1 - some, max(0, c.y - some / 2)) * size.height,
                    width: some * size.width, height: some * size.height)
                return [.text("\(now.comic.name(of: i)), close up"), .picture(try part(r))]
            }
            if a.numbers == true {
                for (k, panel) in now.comic.layout(p).panels.enumerated() {
                    p.elements.append(
                        .balloon(
                            Balloon(
                                kind: .caption, text: "\(k + 1)", center: CGPoint(x: panel.bounds.maxX - 13, y: panel.bounds.maxY - 13),
                                fill: .cyan)))
                }
            }
            guard let image = draw.bitmap(p, scale: longest / page), let jpeg = Exporter.jpeg(image) else {
                throw Exporter.Failure.couldNotDraw
            }
            return [.text(now.comic.name(of: i)), .picture(jpeg)]
        }
    }

    private struct ReadBook: Decodable { var path: String, from: Int? }
    private static let readBook = Tool(
        "read_book", "Read a book",
        "What is in a book somebody wrote, from its PDF: its size, its chapters, then its words page by page, as much at a time as you can take in. Read start_here with making: book first. Suddenly sends the book nowhere: its words go to you, and so to whoever runs you.",
        [.looks],
        [Field.text("path", "Of the PDF on this Mac.").needed, .whole("from", "The page of the file to go on from.")]
    ) { (_, a: ReadBook, report) in
        report(0.1, "Reading the book")
        let book = try Manuscript(file(a.path))
        let from = a.from ?? 1
        guard book.pages.indices.contains(from - 1) else {
            throw Bench.Trouble("There is no page \(from). The book has \(book.pages.count).")
        }
        return [.text(book.described(from: from))]
    }

    // MARK: Making

    private struct Make: Decodable {
        var title: String, author: String?, script: String?, storybook: Bool?, size: String?, look: String?, title_style: String?,
            characters: [Person]?, cast_from: String?, right_to_left: Bool?, folder: String?, open: Bool?
    }
    private static let makeComic = Tool(
        "make_comic", "Make a comic",
        "Makes a new comic and opens it in Suddenly. With a script it comes laid out and lettered, ready for pictures. Read start_here before your first one.",
        [],
        [
            Field.text("title").needed, author, .text("script", script), storybook, paper("Comic book when left out. "),
            .pick("look", "How photos are inked. ink when left out.", looks), titleStyle, characters,
            .text("cast_from", "Path or title of another comic with the same people in it. They come along with their photos."),
            .yes("right_to_left", "Read like manga."), .text("folder", "Where to keep it. The Suddenly folder in Pictures when left out."),
            .yes("open", "Show it in the app. true when left out."),
        ]
    ) { (bench, a: Make, report) in
        var now = ComicFile.Contents(comic: Comic(title: a.title), store: AssetStore(), publication: nil)
        if let s = a.size { now.comic.size = try size(s) }
        if let l = a.look { now.comic.style.look = try look(l) }
        if let t = a.title_style { now.comic.style.titles = try titles(t) }
        now.comic.style.rightToLeft = a.right_to_left ?? false
        now.comic.author = a.author
        if a.storybook == true { now.comic.style.tellStories(on: now.comic.size) }
        let script = try a.script.map(parsed)
        if let from = a.cast_from {
            let other = try ComicFile.read(bench.find(from))
            now.comic.cast = other.comic.cast
            now.comic.sheet = other.comic.sheet
            for id in other.comic.cast.flatMap(\.photos) + [other.comic.sheet?.asset].compactMap({ $0 }) {
                now.store.adopt(id, from: other.store)
            }
        }
        let troupe = try Troupe(a.characters, report)
        troupe?.join(&now)
        if let script {
            now.comic.follow(script, store: now.store)
        } else if a.storybook == true {
            now.comic.pages = [now.comic.blankPage]
        } else {
            let c = now.comic
            let all = LayoutTemplate.suited(to: c.size)
            now.comic.pages = [
                Page(
                    root: (all.first { ["Classic", "Gag strip"].contains($0.name) } ?? all[0]).make(
                        size: c.frame.size, gutter: c.style.gutter))
            ]
        }
        let url = ComicFile.free(a.title, in: a.folder.map(file) ?? ComicFile.folder)
        try ComicFile.create(now.comic, store: now.store, at: url)
        bench.use(url)
        var out = "Made it.\(troupe?.news ?? "")\n\n" + now.described(url)
        if a.open != false {
            do { try await Desk.open(url, front: false) } catch {
                out += "\nIt couldn't be opened in the app: \(error.localizedDescription)"
            }
        }
        return [.text(out)]
    }

    private struct Write: Decodable { var comic: String?, script: String, characters: [Person]? }
    private static let writeScript = Tool(
        "write_script", "Write the script",
        "Gives a comic a new script: pages are laid out to fit it, pictures stay with their panels in order, and all lettering is placed again from its words.",
        [.removes],
        [comic, Field.text("script", "Everything, not just what changes. " + script).needed, characters]
    ) { (bench, a: Write, report) in
        let s = try parsed(a.script)
        let troupe = try Troupe(a.characters, report)
        return try bench.edit(a.comic, "Write Script") { c, url in
            troupe?.join(&c)
            c.comic.follow(s, store: c.store)
            return [.text(c.described(url) + (troupe?.news ?? ""))]
        }
    }

    private struct Change: Decodable {
        var comic: String?, title: String?, author: String?, storybook: Bool?, size: String?, look: String?, title_style: String?,
            characters: [Person]?, right_to_left: Bool?, all_caps: Bool?, lettering_size: Double?, storybook_size: Double?, gutter: Double?,
            margin: Double?, border: Double?, paper: String?
    }
    private static let changeComic = Tool(
        "change_comic", "Change the whole comic",
        "Changes what holds for every page: title, author, page size, look, characters, lettering, spacing, paper, how the cover is lettered, and whether it is told as a comic or as a storybook.",
        [],
        [
            comic, .text("title"), author, storybook, paper(""),
            .pick("look", "How photos are inked, unless a panel says otherwise.", looks), titleStyle, characters, .yes("right_to_left"),
            .yes("all_caps"), .number("lettering_size", "In points. 10.5 is usual.", 6...22),
            .number("storybook_size", "The words under the pictures of a storybook, in points. 18 is usual.", 9...40),
            .number("gutter", "Space between panels in points. 9 is usual.", 0...40), .number("margin", "In points. 24 is usual.", 0...80),
            .number("border", "Width of the panel borders in points. 2.2 is usual.", 0...12), .text("paper", "A color."),
        ]
    ) { (bench, a: Change, report) in
        let troupe = try Troupe(a.characters, report)
        let others: [Any?] = [
            a.title, a.author, a.storybook, a.size, a.look, a.title_style, a.right_to_left, a.all_caps, a.lettering_size, a.storybook_size,
            a.gutter, a.margin, a.border, a.paper,
        ]
        return try bench.edit(a.comic, troupe != nil && others.allSatisfy { $0 == nil } ? "Change Cast" : "Change Style") { c, url in
            let paper = try a.paper.map(Ink.init(word:))
            let size = try a.size.map(size)
            let look = try a.look.map(look)
            let titles = try a.title_style.map(titles)
            if let on = a.storybook, on != (c.comic.style.storybook != nil) {
                c.comic.tell(like: on ? Storybook(for: size ?? c.comic.size) : nil, store: c.store)
            }
            c.comic.reshape(store: c.store) { k in
                if let t = a.title { k.title = t }
                if let n = a.author { k.author = n.isEmpty ? nil : n }
                if let v = a.storybook_size { k.style.storybook?.size = min(40, max(9, v)) }
                if let size { k.size = size }
                if let look { k.style.look = look }
                if let v = a.right_to_left { k.style.rightToLeft = v }
                if let v = a.all_caps { k.style.allCaps = v }
                if let v = a.lettering_size { k.style.letteringSize = min(22, max(6, v)) }
                if let v = a.gutter { k.style.gutter = min(40, max(0, v)) }
                if let v = a.margin { k.style.margin = min(80, max(0, v)) }
                if let v = a.border { k.style.borderWidth = min(12, max(0, v)) }
                if let paper {
                    k.style.paper = paper
                    for i in k.pages.indices { k.pages[i].paper = nil }
                }
            }
            troupe?.join(&c)
            // Last, since it goes by the picture that is on the cover now.
            if let titles { c.comic.entitle(in: titles, store: c.store) }
            return [.text(c.described(url, pages: titles != nil && c.comic.front != nil ? [0] : []) + (troupe?.news ?? ""))]
        }
    }

    private struct Pages: Decodable {
        var comic: String?, action: String, page: Int?, layout: String?, rows: [[Double]]?, heights: [Double]?, slant: Double?, to: Int?,
            paper: String?, words: String?
    }
    private static let changePages = Tool(
        "change_pages", "Change pages",
        "Lays a page out differently, or adds, removes or moves one. Pictures and words go along with their panels. cover and back_cover put one on, or make it anew, from the title, the author, and the people or the best picture there are by then. Look at it afterwards: it can be changed like any page.",
        [.removes],
        [
            comic, Field.pick("action", "", ["layout", "add", "remove", "move", "paper", "cover", "back_cover"]).needed,
            .page("page", "Which page. For add, the page it comes after; the end when left out."),
            .pick(
                "layout", "A ready-made layout.",
                Array(Set((LayoutTemplate.suited(to: .comicBook) + LayoutTemplate.suited(to: .strip)).map(\.name))).sorted()),
            .rows("rows", "Or your own: one list of panel widths for each row. [[1],[2,1]] is a wide panel above a wide and a narrow one."),
            .numbers("heights", "How tall the rows are compared with each other."),
            .number("slant", "Leans the gutters for action, 0 to 0.12.", 0...0.2), .whole("to", "For move: where the page should end up."),
            .text("paper", "For paper: a color."),
            .text(
                "words",
                "For back_cover: what it says there, with an empty line between paragraphs. The opening of the story when left out. If there is a picture already, it stays."
            ),
        ]
    ) { (bench, a: Pages, _) in
        try bench.edit(
            a.comic,
            [
                "add": "Add Page", "remove": "Delete Page", "move": "Move Page", "paper": "Paper", "cover": "Add Cover",
                "back_cover": "Add Back Cover",
            ][a.action] ?? "Change Layout"
        ) { c, url in
            func root(_ page: Page) throws -> PanelNode? {
                let size = c.comic.frame(of: page).size
                let b = LayoutTemplate.Builder(size: size, gutter: c.comic.style.gutter)
                let one: (LayoutTemplate.Builder) -> PanelNode = { _ in .panel(Panel()) }
                if let rows = a.rows, !rows.isEmpty {
                    guard rows.count <= 8, rows.allSatisfy({ (1...8).contains($0.count) && $0.allSatisfy { $0 > 0.05 && $0 < 100 } }) else {
                        throw Bench.Trouble("A page takes up to eight rows of up to eight panels, with widths above 0.")
                    }
                    let heights =
                        a.heights.flatMap { $0.count == rows.count && $0.allSatisfy { $0 > 0.05 && $0 < 100 } ? $0 : nil }
                        ?? rows.map { _ in 1 }
                    let lean = min(0.2, max(0, a.slant ?? 0))
                    return b.rows(
                        heights, slant: rows.indices.dropLast().map { $0 % 2 == 0 ? lean : -lean },
                        rows.enumerated().map { r, w in
                            { $0.columns(w, slant: w.indices.dropLast().map { ($0 + r) % 2 == 0 ? lean : -lean }, w.map { _ in one }) }
                        })
                }
                guard let name = a.layout else { return nil }
                guard let t = LayoutTemplate.suited(to: c.comic.size).first(where: { $0.name.lowercased() == name.lowercased() }) else {
                    throw Bench.Trouble(
                        "There is no layout “\(name)” for this page size. Use one of \(LayoutTemplate.suited(to: c.comic.size).map { "\($0.name) (\($0.count))" }.joined(separator: ", "))."
                    )
                }
                return t.make(size: size, gutter: c.comic.style.gutter)
            }
            switch a.action {
            case "cover", "back_cover":
                let role = a.action == "cover" ? Page.Role.cover : .back
                c.comic.putOn(role, saying: role == .back ? a.words : nil, store: c.store)
                return [.text(c.described(url, pages: [role == .cover ? 0 : -1]))]
            case "add":
                var page = c.comic.blankPage
                if let new = try root(page) {
                    page.root = new
                } else if c.comic.style.storybook == nil {
                    let all = LayoutTemplate.suited(to: c.comic.size)
                    page.root = (all.first { ["Classic", "Gag strip"].contains($0.name) } ?? all[0]).make(
                        size: c.comic.frame.size, gutter: c.comic.style.gutter)
                }
                c.comic.pages.insert(page, at: try a.page.map { try c.page($0) + 1 } ?? c.comic.pages.count)
                // Nothing comes after the back cover.
                c.comic.bind()
                return [.text(c.described(url, pages: c.comic.pages.indices.filter { c.comic.pages[$0].id == page.id }.map(c.number)))]
            case "remove":
                guard let n = a.page else { throw Bench.Trouble("Which page?") }
                let i = try c.page(n)
                guard c.comic.pages[i].role != nil || c.comic.story.count > 1 else {
                    throw Bench.Trouble("It is the only page. A comic needs one.")
                }
                let place = c.comic.place(of: i)
                c.comic.pages.remove(at: i)
                let left = c.comic.story.count
                return [.text("Removed \(place). There \(left == 1 ? "is 1 page" : "are \(left) pages") left.")]
            case "move":
                guard let n = a.page, let to = a.to else { throw Bench.Trouble("Which page, and where to? Give page and to.") }
                guard n > 0, to > 0 else { throw Bench.Trouble("Covers stay where they are. Only the pages between them can be moved.") }
                let i = try c.page(n)
                let j = try c.page(to)
                let moved = c.comic.pages.remove(at: i)
                c.comic.pages.insert(moved, at: j)
                return [.text("Page \(n) is now page \(to).")]
            case "paper":
                let color = try Ink(word: a.paper ?? "")
                c.comic.pages[try c.page(a.page ?? 1)].paper = color
                return [.text("Done.")]
            default:
                let i = try c.page(a.page ?? 1)
                let page = c.comic.pages[i]
                guard let new = try root(page) else { throw Bench.Trouble("Which layout? Give layout or rows.") }
                let room = new.panels.count
                let old = c.comic.layout(page).panels.map(\.panel)
                var keep = old.filter { $0.picture != nil }
                guard keep.count <= room else {
                    throw Bench.Trouble(
                        "That layout has \(room) panels, and \(c.comic.place(of: i)) has \(keep.count) pictures. Choose a bigger one, or take pictures out with change_panels first."
                    )
                }
                // Empty panels give way first, the last ones before the others.
                for p in old where p.picture == nil && keep.count < room { keep.append(p) }
                let order = Dictionary(uniqueKeysWithValues: old.enumerated().map { ($1.id, $0) })
                keep.sort { order[$0.id]! < order[$1.id]! }
                let words = c.comic.scripted(i)
                c.comic.reshape(store: c.store) { $0.pages[i].root = new.filled(with: keep) }
                // Pictures are framed for the panel they are in.
                let store = c.store
                for p in c.comic.layout(c.comic.pages[i]).panels {
                    if let pic = p.panel.picture, pic.zoom <= 1 {
                        c.comic.pages[i].root.updatePanel(p.id) { $0.picture = SmartLayout.framed(pic.asset, in: p, store: store) }
                    }
                }
                c.comic.reletter(i, words, store: c.store)
                return [.text(c.described(url, pages: [c.number(i)]))]
            }
        }
    }

    // MARK: Pictures

    private struct Stage: Decodable {
        var comic: String?, page: Int?, panels: [Int]?, who: [String]?, place: String?, night: Bool?, shot: String?, tone: String?
    }
    private static let places = Place.allCases.map(\.rawValue), shots = Staging.Shot.allCases.map(\.rawValue)
    private static let stageCast = Tool(
        "stage_cast", "Put the cast into panels",
        "Puts the characters into panels, cut out of their photos or played by drawn actors, in front of a drawn place, and places the words again to suit. Free, and done on this Mac. Who is there, how close we are and where it is comes from the script, unless you say. It leaves panels alone that have a picture, unless you name them: then the picture stays, and they stand in front of it. So you can draw a place with add_pictures and have them in it.",
        [],
        [
            comic, .page("page", "Only this page. Every page but the covers when left out."),
            .wholes("panels", "These panels of the page, whether there is anything in them or not."),
            .texts(
                "who",
                "Names from the cast in reading order. When left out, whoever is there already, or else whoever the script has there. An empty list for nobody."
            ),
            .pick("place", "A drawn place, instead of what is behind them now.", places),
            .yes("night", "At night: that place, or wherever the script has them."),
            .pick(
                "shot", "How much we see: close is a face, medium down to the waist, full from head to toe, wide mostly the place.", shots),
            .pick("tone", "How it should feel. Colors what is behind faces close up.", Writer.tones),
        ]
    ) { (bench, a: Stage, _) in
        let shot = try a.shot.map { s in
            try Staging.Shot(rawValue: s.lowercased())
                ?? { throw Bench.Trouble("There is no shot “\(s)”. Use one of \(shots.joined(separator: ", ")).") }()
        }
        let place = try a.place.map { s in
            try Place(rawValue: s.lowercased())
                ?? {
                    throw Bench.Trouble(
                        "There is no place “\(s)”. Use one of \(places.joined(separator: ", ")), or draw it yourself with add_pictures.")
                }()
        }
        return try bench.edit(a.comic, "Place Cast") { c, url in
            guard !c.comic.cast.isEmpty else {
                throw Bench.Trouble(
                    "Nobody is in the cast yet. Name them with change_comic, characters\(c.comic.strangers.isEmpty ? "" : ": \(c.comic.strangers.joined(separator: ", "))")."
                )
            }
            if a.panels != nil, a.page == nil { throw Bench.Trouble("Which page are those panels on?") }
            let i = try a.page.map { try c.page($0) }
            let named = try a.panels.map { try Set($0.map { try c.panel($0, on: i!).id }) }
            let who = try a.who.map {
                try $0.map { n in
                    try c.comic.cast.first { $0.name == n.uppercased() }?.name
                        ?? {
                            throw Bench.Trouble(
                                "There is nobody called \(n) in the cast. There is \(c.comic.cast.map(\.name).joined(separator: ", ")).")
                        }()
                }
            }
            let pages = i.map { [$0] } ?? c.comic.story
            let ids = named ?? Set(pages.flatMap { k in c.comic.pages[k].root.panels.filter(c.comic.pages[k].isEmpty).map(\.id) })
            guard !ids.isEmpty else {
                throw Bench.Trouble("Every panel has a picture already. Name the ones you mean with page and panels.")
            }
            let setting = place.map { Staging.Setting($0, night: a.night ?? false) }
            func direction(_ who: [String]?) -> Staging.Direction {
                .init(who: who, shot: shot, setting: setting, night: a.night, keeps: named != nil && setting == nil && a.night == nil)
            }
            // Whoever is in a panel already stays in it. The rest are done together, so that no two look alike.
            var there: [UUID: [String]] = [:]
            if who == nil {
                for k in pages {
                    for p in c.comic.pages[k].root.panels where ids.contains(p.id) {
                        let w = c.comic.pages[k].who(in: p.id)
                        if !w.isEmpty { there[p.id] = w }
                    }
                }
            }
            let rest = ids.subtracting(there.keys)
            if !rest.isEmpty { c.comic.stage(rest, direction(who), tone: a.tone ?? "", store: c.store) }
            for (id, who) in there { c.comic.stage([id], direction(who), tone: a.tone ?? "", store: c.store) }
            return [
                .text(
                    c.described(
                        url, pages: pages.filter { k in c.comic.pages[k].root.panels.contains { ids.contains($0.id) } }.map(c.number)))
            ]
        }
    }

    private struct Face: Decodable {
        var name: String, x: Double, y: Double, size: Double, top: Double?
        func found(_ s: CGSize) -> SceneInfo.Face {
            let h = min(1, max(0.02, size))
            let w = min(1, h * s.height / max(s.width, 1))
            // Balloons stay off ears and hats too, but those don't move the mouth.
            let from = min(y - h / 2, max(0, top ?? 1))
            return SceneInfo.Face(
                box: CGRect(x: x - w / 2, y: from, width: w, height: y + h / 2 - from), mouth: CGPoint(x: x, y: y + h * 0.22),
                name: name.uppercased())
        }
    }
    private struct Hanging: Decodable {
        var page: Int?, panel: Int?, file: String?, svg: String?, look: String?, zoom: Double?, center: Spot?, flip: Bool?, shows: String?,
            people: [Face]?
    }
    private struct Add: Decodable { var comic: String?, pictures: [Hanging] }
    private static let addPictures = Tool(
        "add_pictures", "Add pictures",
        "Puts pictures in panels: photos or image files from this Mac, or drawings you write as SVG. Words in those panels are placed again so they stay off faces. Whoever stage_cast put in a panel stays, in front of the new picture. Without page and panel, pictures fill the empty panels in order, and then new pages laid out to fit them.",
        [],
        [
            comic,
            Field.list(
                "pictures", "",
                [
                    .page("page"), .whole("panel"), .text("file", "Path of an image, or of a folder of them."),
                    .text(
                        "svg",
                        "Or a drawing: a whole <svg> whose viewBox is the panel's size in points, from read_comic (say 0 0 429 288). Draw the scene to its edges: background, then people, then what stands in front. Thick dark outlines if it is a comic, a few flat colors, one light source. Keep each character as a <g> and place it with transform, so it looks the same every time. For a comic, leave quiet space near the top for balloons, and put no words in the picture. Shapes, paths, gradients, patterns, clips, masks, blurs, <use> and transforms work. Scripts, animation and links to other files don't."
                    ),
                    .pick("look", "How to ink it. The comic's look for files, original (untouched) for SVG when left out.", looks),
                    .number("zoom", "1 just fills the panel.", 1...6),
                    .thing(
                        "center", "Which point of the picture sits in the middle of the panel, in fractions of the picture.",
                        [Field.number("x").needed, Field.number("y").needed]),
                    .yes("flip", "Mirror it."), .text("shows", "What the picture shows, in a few words."),
                    .list(
                        "people",
                        "Whose faces are where in the picture, so balloons point at the right mouths and stay off people. In fractions of the picture.",
                        [
                            Field.text("name", "As in the script.").needed, Field.number("x", "Middle of the face.").needed,
                            Field.number("y").needed, Field.number("size", "Height of the face as a part of the picture's height.").needed,
                            Field.number("top", "Where the head ends on top, if ears, hair or a hat reach well above the face."),
                        ]),
                ]
            ).needed,
        ]
    ) { (bench, a: Add, report) in
        // Reading and rendering come first, so the comic is only held for a moment.
        let store = AssetStore()
        var ready: [(place: Hanging, asset: String)] = []
        for (n, p) in a.pictures.enumerated() {
            report(Double(n) / Double(max(a.pictures.count, 1)), "Reading pictures")
            if let svg = p.svg {
                do {
                    guard let id = store.add(try VectorArt.render(svg)) else { throw VectorArt.Failure.unreadable }
                    ready.append((p, id))
                } catch { throw Bench.Trouble("Picture \(n + 1): \(error.localizedDescription)") }
            } else if let path = p.file {
                let url = file(path)
                var folder: ObjCBool = false
                guard FileManager.default.fileExists(atPath: url.path, isDirectory: &folder) else {
                    throw Bench.Trouble("There is no file at \(url.path).")
                }
                if folder.boolValue {
                    let inside =
                        ((try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles))
                        ?? []).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                    let ids = inside.prefix(200).compactMap { store.add(contentsOf: $0) }.prefix(60)
                    guard !ids.isEmpty else { throw Bench.Trouble("There are no pictures in \(url.path).") }
                    ready += ids.map { (Hanging(look: p.look), $0) }
                } else {
                    guard let id = store.add(contentsOf: url) else {
                        throw Bench.Trouble("\(url.lastPathComponent) isn't a picture Suddenly can read.")
                    }
                    ready.append((p, id))
                }
            } else {
                throw Bench.Trouble("Picture \(n + 1) needs a file or an svg.")
            }
        }
        guard !ready.isEmpty else { throw Bench.Trouble("Which pictures?") }
        for (p, id) in ready {
            var scene = store.scene(id)
            // Told where the people are, there is no need to guess.
            if let people = p.people {
                scene.faces = people.map { $0.found(store.size(id)) }
                store.setScene(scene, for: id)
            }
        }
        return try bench.edit(a.comic, ready.count == 1 ? "Add Picture" : "Add Pictures") { c, url in
            var touched: [Int: Set<UUID>] = [:]
            var loose: [(Hanging, String)] = []
            for (_, id) in ready { c.store.adopt(id, from: store) }
            func put(_ p: Hanging, _ id: String, _ slot: PageLayout.PlacedPanel, _ i: Int) throws {
                var picture = p.svg == nil ? SmartLayout.framed(id, in: slot, store: c.store) : Picture(asset: id)
                if let z = p.zoom { picture.zoom = min(6, max(1, z)) }
                if let at = p.center { picture.center = CGPoint(x: min(1, max(0, at.x)), y: min(1, max(0, at.y))) }
                picture.flipped = p.flip ?? false
                let look = try p.look.map(look)
                c.comic.pages[i].root.updatePanel(slot.id) {
                    $0.picture = picture
                    $0.look = look ?? (p.svg == nil ? nil : .original)
                    if let s = p.shows { $0.note = s }
                }
                // Whoever is in the picture itself needn't stand in front of it as well.
                let drawn = Set((p.people ?? []).map { $0.name.uppercased() })
                c.comic.pages[i].elements.removeAll {
                    if case .sticker(let s) = $0, s.within == slot.id, let w = s.who { drawn.contains(w) } else { false }
                }
                touched[i, default: []].insert(slot.id)
            }
            for (p, id) in ready {
                guard let n = p.panel else {
                    loose.append((p, id))
                    continue
                }
                let i = try c.page(p.page ?? 1)
                try put(p, id, try c.panel(n, on: i), i)
            }
            if !loose.isEmpty {
                let fresh =
                    c.comic.pages.count == 1 && c.comic.pages[0].elements.isEmpty
                    && c.comic.pages[0].root.panels.allSatisfy { $0.picture == nil && $0.note.isEmpty && $0.backdrop == .blank }
                if !fresh || loose.count == 1 {
                    for i in c.comic.story {
                        for slot in c.comic.layout(c.comic.pages[i]).panels where c.comic.pages[i].isEmpty(slot.panel) && !loose.isEmpty {
                            let (p, id) = loose.removeFirst()
                            try put(p, id, slot, i)
                        }
                    }
                }
                if !loose.isEmpty {
                    let pages = SmartLayout.pages(from: loose.map(\.1), comic: c.comic, store: c.store)
                    if fresh, loose.count == ready.count { c.comic.pages = pages } else { c.comic.pages += pages }
                    c.comic.bind()
                }
            }
            for (i, ids) in touched { c.comic.reletter(i, c.comic.scripted(i).filter { ids.contains($0.key) }, store: c.store) }
            return [
                .text(
                    "Added \(ready.count) picture\(ready.count == 1 ? "" : "s").\n\n"
                        + c.described(url, pages: ready.count == 1 ? touched.keys.map(c.number) : nil))
            ]
        }
    }

    /// Tests have one of their own.
    nonisolated(unsafe) static var session = URLSession.shared

    /// What painted panels are made with: a key in the environment, else what the person chose in the app.
    static func painter() throws -> OpenRouter {
        let env = ProcessInfo.processInfo.environment
        if let key = env["OPENROUTER_API_KEY"], !key.isEmpty {
            return OpenRouter(
                key: key, base: env["OPENROUTER_BASE_URL"].flatMap(URL.init) ?? OpenRouter.standard,
                imageModel: env["SUDDENLY_IMAGE_MODEL"] ?? OpenRouter.imageModels[0], session: session)
        }
        if let ai = Maker.chosen().ai() { return ai }
        throw Bench.Trouble(
            "Painting needs an image model. The person can connect an account or add an OpenRouter key in Suddenly, under Settings. Or write the drawing yourself as SVG and use add_pictures, which costs nothing."
        )
    }

    private struct Paint: Decodable { var comic: String?, page: Int?, panels: [Int]?, style: String?, redraw: Bool? }
    private static let drawPanels = Tool(
        "draw_panels", "Have panels painted",
        "Has an image model paint panels from their descriptions and the characters. Each panel uses one picture of the person's plan, or their own OpenRouter credit: do it only when they want painted art. When characters have photos, those are sent along, and the cast is painted on its own first so everybody stays the same, which is one picture more. Works for up to a minute, then says what is left; call it again to go on.",
        [.leaves],
        [
            comic, .page("page", "Only this page. Every page when left out."), .wholes("panels", "Only these panels of the page."),
            .pick(
                "style", "Stays the same through a comic. clear is European clear line, heroic American inks, retro a sixties print.",
                styles), .yes("redraw", "Also paint panels that have a picture already."),
        ]
    ) { (bench, a: Paint, report) in
        let url = try bench.find(a.comic)
        let first = try ComicFile.read(url)
        let i = try a.page.map(first.page)
        if a.panels != nil, i == nil { throw Bench.Trouble("Which page are those panels on?") }
        let only = try a.panels.map { try Set($0.map { try first.panel($0, on: i!).id }) }
        let jobs = first.comic.jobs { k, p in
            (i == nil || i == k) && (only?.contains(p.id) ?? true) && (a.redraw == true || first.comic.pages[k].isEmpty(p.panel))
        }
        guard !jobs.isEmpty else {
            throw Bench.Trouble(
                "There is nothing to paint. A panel needs a description, from the script or from change_panels, and no picture yet unless you say redraw."
            )
        }
        guard let style = a.style.map({ Illustrator.Style(rawValue: $0.lowercased()) }) ?? first.comic.drawnIn ?? .clear else {
            throw Bench.Trouble("There is no style “\(a.style ?? "")”. Use one of \(styles.joined(separator: ", ")).")
        }
        var going = Studio(try painter(), style: style, going: first.comic, first.store)
        var known = first.comic
        var waiting = jobs[...]
        var drawn = 0
        var trouble: Error?
        let began = Date.now
        let castFirst = known.wantsSheet(in: style, for: jobs.count)
        if castFirst {
            report(0, "Painting the cast")
            do {
                let sheet = try await going.drawSheet(known, first.store)
                known.sheet = sheet
                try ComicFile.edit(url, by: bench.who, "Draw Cast") { c in
                    c.store.adopt(sheet.asset, from: first.store)
                    c.comic.sheet = sheet
                }
            } catch AIFailure.refused { /* They can still be painted from their photos, a panel at a time. */  }
        }
        let comic = known

        func paint(_ some: ArraySlice<Studio.Job>, with studio: Studio, after done: Int) async throws -> (Studio, Int, Error?) {
            var studio = studio
            var drawn = done
            var trouble: Error?
            try await withThrowingTaskGroup(of: (Studio.Job, String?).self) { group in
                for job in some {
                    let mine = studio
                    group.addTask {
                        var s = mine
                        return (job, try await s.draw(job, of: comic, first.store))
                    }
                }
                while let next = await group.nextResult() {
                    switch next {
                    case .failure(let e): trouble = trouble ?? e
                    case .success((let job, let id)):
                        guard let id else { continue }
                        try ComicFile.edit(url, by: bench.who, "Draw Panel") { c in
                            c.store.adopt(id, from: first.store)
                            c.comic.hang(id, job, in: style, store: c.store)
                            c.comic.reletter(job.page, c.comic.scripted(job.page).filter { $0.key == job.panel }, store: c.store)
                        }
                        drawn += 1
                        studio.remember(id, in: first.store)
                        report(Double(drawn) / Double(jobs.count), "Painted \(drawn) of \(jobs.count)")
                    }
                }
            }
            return (studio, drawn, trouble)
        }
        // The first sets the look for the rest, which can then be painted side by side.
        if !going.knowsTheLook {
            (going, drawn, trouble) = try await paint(waiting.prefix(1), with: going, after: drawn)
            waiting = waiting.dropFirst()
        }
        while trouble == nil, !waiting.isEmpty, Date.now.timeIntervalSince(began) < 32 {
            (going, drawn, trouble) = try await paint(waiting.prefix(3), with: going, after: drawn)
            waiting = waiting.dropFirst(3)
        }
        try Task.checkCancellation()
        if drawn == 0, let trouble { throw trouble }
        let left = jobs.count - drawn
        return [
            .text(
                "Painted \(drawn) panel\(drawn == 1 ? "" : "s")\(comic.sheet != first.comic.sheet ? ", and the cast on its own before that" : "")."
                    + (trouble.map { " Then it stopped: \($0.localizedDescription)" } ?? "")
                    + (left > 0 ? " \(left) still to do. Call draw_panels again to go on." : "") + " Look at the pages before you go on.")
        ]
    }

    private struct Panels: Decodable {
        var comic: String?, page: Int, panels: [Int]?, shows: String?, look: String?, strength: Double?, border: String?, bleed: Bool?,
            pop_out: Bool?, zoom: Double?, center: Spot?, flip: Bool?, background: Background?, take_out_picture: Bool?
        struct Background: Decodable { var kind: String, front: String?, back: String?, x: Double?, y: Double? }
    }
    private static let changePanels = Tool(
        "change_panels", "Change panels",
        "Changes how panels look: ink look, border, crop, background, bleeding off the page, the subject breaking out over the border.", [],
        [
            comic, Field.page().needed, .wholes("panels", "Which panels. All of them when left out."),
            .text("shows", "What the panel should show, for painting it."), .pick("look", "", looks),
            .number("strength", "Of the look.", 0...1),
            .pick("border", "", Panel.Border.allCases.map(\.rawValue)), .yes("bleed", "Run it off the edge of the paper."),
            .yes("pop_out", "Let the subject of the picture break out over the border."), .number("zoom", "1 just fills the panel.", 1...6),
            .thing(
                "center", "Which point of the picture sits in the middle, in fractions of the picture.",
                [Field.number("x").needed, Field.number("y").needed]), .yes("flip", "Mirror the picture."),
            .thing(
                "background", "What shows where there is no picture.",
                [
                    Field.pick("kind", "", Backdrop.Kind.allCases.map(\.rawValue)).needed, .text("front", "A color."),
                    .text("back", "A color."), .number("x", "Where speed lines and bursts come from, in fractions of the panel."),
                    .number("y"),
                ]),
            .yes("take_out_picture", "Only the picture. stage_cast with nobody in who takes people out."),
        ]
    ) { (bench, a: Panels, _) in
        try bench.edit(a.comic, "Change Panel") { c, url in
            let i = try c.page(a.page)
            let ids = try a.panels.map { try $0.map { try c.panel($0, on: i).id } } ?? c.comic.pages[i].root.panels.map(\.id)
            let look = try a.look.map(look)
            let border = a.border.flatMap(Panel.Border.init(rawValue:))
            var ground: Backdrop?
            if let b = a.background {
                guard let kind = Backdrop.Kind(rawValue: b.kind) else {
                    throw Bench.Trouble(
                        "There is no background “\(b.kind)”. Use one of \(Backdrop.Kind.allCases.map(\.rawValue).joined(separator: ", ")).")
                }
                ground = Backdrop(
                    kind: kind, front: try b.front.map(Ink.init(word:)) ?? .cyan, back: try b.back.map(Ink.init(word:)) ?? .white,
                    focus: CGPoint(x: b.x ?? 0.5, y: b.y ?? 0.5))
            }
            c.comic.reshape(store: c.store) { k in
                for id in ids {
                    k.pages[i].root.updatePanel(id) { p in
                        if let s = a.shows { p.note = s }
                        if let look { p.look = look }
                        if let v = a.strength { p.lookStrength = min(1, max(0, v)) }
                        if let border { p.border = border }
                        if let v = a.bleed { p.bleeds = v }
                        if let v = a.pop_out { p.popsOut = v }
                        if let ground { p.backdrop = ground }
                        if let v = a.zoom { p.picture?.zoom = min(6, max(1, v)) }
                        if let v = a.center { p.picture?.center = CGPoint(x: min(1, max(0, v.x)), y: min(1, max(0, v.y))) }
                        if let v = a.flip { p.picture?.flipped = v }
                        if a.take_out_picture == true { p.picture = nil }
                    }
                }
            }
            return [.text(c.described(url, pages: [a.page]))]
        }
    }

    // MARK: Words

    private struct Letter: Decodable {
        struct New: Decodable {
            var panel: Int, kind: String, text: String, speaker: String?, x: Double?, y: Double?, tail: Spot?, size: Double?
        }
        struct Edit: Decodable {
            var id: String, text: String?, kind: String?, speaker: String?, x: Double?, y: Double?, tail: Spot?, size: Double?,
                turn: Double?, font: String?, color: String?, capitals: Bool?
        }
        var comic: String?, page: Int, from_script: Bool?, remove: [String]?, change: [Edit]?, add: [New]?
    }
    private static let kinds = Balloon.Kind.allCases.map(\.word)
    private static let letter = Tool(
        "letter", "Letter a page",
        "Adds, changes, moves and removes balloons, captions and sound effects on a page, and moves people who stand in its panels. Suddenly finds a good place for anything you give no position. plain words have nothing around them; in a storybook they go under the pictures, which make room. The title and the author on a cover are effects, one for each line; more of them there, for a series or a line below the title, are set in the same letters.",
        [.removes],
        [
            comic, Field.page().needed,
            .yes("from_script", "First throw away the lettering on this page and place it again from the script."),
            .texts("remove", "Ids from read_comic."),
            .list(
                "change", "",
                [
                    Field.text("id", "From read_comic.").needed, .text("text"), .pick("kind", "", kinds), .text("speaker"),
                    .number("x", "Its middle, in fractions of the page."), .number("y"),
                    .thing(
                        "tail", "Where the tail points, in fractions of the page.", [Field.number("x").needed, Field.number("y").needed]),
                    .number("size", "1 is usual. For sound effects and people, times what they are now.", 0.2...5),
                    .number("turn", "Sound effects and people only: degrees, clockwise.", -90...90),
                    .text("font", "One on this Mac, by its name: Baskerville, Didot, Futura."), .text("color", "Of the letters."),
                    .yes("capitals", "Effects only. false sets them in large and small letters, as typed."),
                ]),
            .list(
                "add", "",
                [
                    Field.whole("panel").needed, Field.pick("kind", "", kinds + ["effect"]).needed,
                    Field.text("text", "*Stars* stress a word.").needed, .text("speaker"),
                    .number(
                        "x",
                        "Its middle, in fractions of the page. Leave out x and y to have it placed; the panel's other words may move to make room."
                    ), .number("y"),
                    .thing(
                        "tail", "Where the tail points, in fractions of the page. The speaker's mouth when left out.",
                        [Field.number("x").needed, Field.number("y").needed]), .number("size", "1 is usual.", 0.4...4),
                ]),
        ]
    ) { (bench, a: Letter, _) in
        try bench.edit(a.comic, "Lettering") { c, url in
            let i = try c.page(a.page)
            let before = c.comic
            let letterer = AutoLetterer(c.comic, store: c.store)
            let style = c.comic.style
            func index(_ id: String) throws -> Int {
                let hits = c.comic.pages[i].elements.indices.filter {
                    c.comic.pages[i].elements[$0].id.uuidString.lowercased().hasPrefix(id.lowercased())
                }
                guard id.count >= 4, hits.count == 1 else {
                    throw Bench.Trouble("There is nothing with the id “\(id)” on \(c.comic.place(of: i)). See read_comic.")
                }
                return hits[0]
            }
            func kind(_ word: String) throws -> Balloon.Kind {
                guard let k = Balloon.Kind(word: word) else {
                    throw Bench.Trouble("There is no balloon “\(word)”. Use one of \((kinds + ["effect"]).joined(separator: ", ")).")
                }
                return k
            }
            if a.from_script == true {
                guard let words = c.comic.written(i, in: Script(parsing: c.comic.script)) else {
                    throw Bench.Trouble("The script has nothing for \(c.comic.place(of: i)).")
                }
                c.comic.pages[i] = letterer.letter(c.comic.pages[i], with: words)
            }
            for id in a.remove ?? [] { c.comic.pages[i].elements.remove(at: try index(id)) }
            for e in a.change ?? [] {
                let k = try index(e.id)
                let at = CGPoint(
                    x: e.x.map { min(1, max(0, $0)) * c.comic.size.width } ?? c.comic.pages[i].elements[k].center.x,
                    y: e.y.map { min(1, max(0, $0)) * c.comic.size.height } ?? c.comic.pages[i].elements[k].center.y)
                switch c.comic.pages[i].elements[k] {
                case .balloon(var b):
                    if let t = e.text { b.text = t }
                    if let w = e.kind {
                        b.kind = try kind(w)
                        if !b.kind.isSaid {
                            b.tails = []
                            b.joinedTo = nil
                        }
                    }
                    if let s = e.speaker { b.speaker = s.uppercased() }
                    if let s = e.size { b.scale = min(4, max(0.4, s)) }
                    if let f = e.font { b.font = try font(f) }
                    if let k = e.color { b.textColor = try Ink(word: k) }
                    if let t = e.tail {
                        let tip = t.on(c.comic)
                        if b.tails.isEmpty { b.tails = [Tail(tip: tip, bend: tip.x > at.x ? -0.28 : 0.28)] } else { b.tails[0].tip = tip }
                    }
                    b.center = at
                    c.comic.pages[i].elements[k] = .balloon(b)
                case .effect(var x):
                    if let t = e.text { x.text = t }
                    if let s = e.size { x.size = min(320, max(8, x.size * s)) }
                    if let d = e.turn { x.rotation = min(90, max(-90, d)) * .pi / 180 }
                    if let f = e.font { x.font = try font(f) }
                    if let k = e.color {
                        x.top = try Ink(word: k)
                        x.bottom = x.top
                    }
                    if let caps = e.capitals { x.allCaps = caps && !x.isSetLikeABook ? nil : caps }
                    x.center = at
                    c.comic.pages[i].elements[k] = .effect(x)
                case .sticker(var s):
                    s.center = at
                    if let times = e.size { s.width = min(max(s.width * times, 8), c.comic.size.width * 4) }
                    if let d = e.turn { s.rotation = min(90, max(-90, d)) * .pi / 180 }
                    // What they say goes on coming out of their mouth.
                    c.comic.pages[i].move(s, picture: c.store.size(s.asset))
                }
            }
            for n in a.add ?? [] {
                let p = try c.panel(n.panel, on: i)
                let layout = c.comic.layout(c.comic.pages[i])
                let line =
                    n.kind == "effect"
                    ? Script.Line(.effect, text: n.text, isExplicit: true)
                    : Script.Line(
                        .balloon(try kind(n.kind)), speaker: n.kind == "caption" ? "" : (n.speaker ?? "").uppercased(), text: n.text,
                        isExplicit: true)
                guard let x = n.x, let y = n.y else {
                    if line.kind == .balloon(.plain), layout.words != nil || c.comic.style.storybook != nil, c.comic.pages[i].role == nil {
                        var page = c.comic.pages[i]
                        let told = [c.comic.told(on: page)?.text, n.text].compactMap { $0 }.joined(separator: "\n")
                        c.comic.tell(told, on: &page, store: c.store)
                        c.comic.pages[i] = page
                        continue
                    }
                    let mine = c.comic.pages[i].elements.filter { !$0.isSticker && layout.home(of: $0)?.id == p.id }
                    let old = Set(mine.map(\.id))
                    c.comic.pages[i].elements.removeAll { old.contains($0.id) }
                    c.comic.pages[i].elements += letterer.letter(
                        p, mine.compactMap(\.line) + [line], with: c.comic.pages[i].figures(in: p.id))
                    continue
                }
                let at = Spot(x: x, y: y).on(c.comic)
                guard case .balloon(let k) = line.kind else {
                    if var e = c.comic.quiet(n.text, on: c.comic.pages[i], at: at, store: c.store) {
                        e = e.sized(e.size * min(4, max(0.4, n.size ?? 1)))
                        c.comic.pages[i].elements.append(.effect(e))
                        continue
                    }
                    var e = EffectPreset.best(for: n.text).effect(n.text, at: at)
                    e.size = min(e.size, p.bounds.height * 0.3) * min(4, max(0.4, n.size ?? 1))
                    c.comic.pages[i].elements.append(.effect(e))
                    continue
                }
                var b = Balloon(kind: k, text: n.text, center: at, speaker: line.speaker, scale: min(4, max(0.4, n.size ?? 1)))
                if k.isSaid {
                    let body = BalloonText(b, style: style).body
                    let r = CGRect(x: at.x - body.width / 2, y: at.y - body.height / 2, width: body.width, height: body.height)
                    if let t = n.tail {
                        let tip = t.on(c.comic)
                        b.tails = [Tail(tip: tip, bend: tip.x > at.x ? -0.28 : 0.28)]
                    } else {
                        let there = c.comic.pages[i].figures(in: p.id)
                        let s = letterer.scenery(p, there)
                        if let spot = letterer.spots([line], p, s.faces, s.subject, cast: !there.isEmpty)[line.speaker] {
                            b.tails = [letterer.tail(from: r, to: spot, in: p, kind: k)]
                        }
                    }
                }
                c.comic.pages[i].elements.append(.balloon(b))
            }
            c.comic.settle(since: before, store: c.store)
            return [.text(c.described(url, pages: [a.page]))]
        }
    }

    // MARK: Showing it to people

    private struct Export: Decodable {
        var comic: String?, format: String, to: String?, page: Int?, bleed: Bool?, book_pages: Int?, paper: String?
    }
    private static let exportComic = Tool(
        "export_comic", "Export a comic",
        "Writes a finished comic as a PDF, a CBZ comic archive, or a PNG of one page, fine enough to print. paperback makes a folder with the two PDFs Amazon prints a book from: the pages, and one wide cover with the spine. cover makes only such a cover, for a book that was written somewhere else. Never replaces a file that is already there.",
        [],
        [
            comic, Field.pick("format", "", Exporter.Format.allCases.map(\.rawValue)).needed,
            .text("to", "A file or folder. Next to the comic when left out."), .page("page", "For png: which page."),
            .yes("bleed", "For png: an eighth of an inch more on every side, for a picture that runs off the edge of a printed page."),
            .whole(
                "book_pages",
                "For cover: how many pages the finished book has. The spine gets that wide. The same as last time when left out."),
            .pick(
                "paper",
                "For cover: \(Volume.Paper.allCases.map { "\($0.rawValue) is \($0.name.lowercased())" }.joined(separator: ", ")). The same as last time, or cream, when left out.",
                Volume.Paper.allCases.map(\.rawValue)),
        ]
    ) { (bench, a: Export, report) in
        let url = try bench.find(a.comic)
        let now = try ComicFile.read(url)
        let draw = Exporter(now.comic, store: now.store)
        guard let format = Exporter.Format(rawValue: a.format.lowercased()) else {
            throw Bench.Trouble("Use one of \(Exporter.Format.allCases.map(\.rawValue).joined(separator: ", ")).")
        }
        let page = format == .png ? try now.page(a.page ?? 1) : 0
        var to = a.to.map(file) ?? url.deletingLastPathComponent()
        var folder: ObjCBool = false
        if FileManager.default.fileExists(atPath: to.path, isDirectory: &folder), folder.boolValue {
            let what = format == .png ? " " + now.comic.name(of: page).lowercased() : format == .cover ? " cover" : ""
            to.appendPathComponent(url.deletingPathExtension().lastPathComponent + what)
        }
        if format == .paperback {
            to = ComicFile.free(to.lastPathComponent + " to print", "", in: to.deletingLastPathComponent())
            try Paperback(now.comic, store: now.store).write(to: to) { report($0, "Drawing pages") }
            let next =
                Paperback.obstacle(now.comic).map { "\($0) Another printer may take it as it is." }
                ?? "When setting up the book there, the size is \(now.comic.size.inches) and it has bleed."
            return [.text("Wrote Cover.pdf and Pages.pdf in \(to.path)\n\(next)")]
        }
        let ending = format == .cover ? "pdf" : format.rawValue
        if to.pathExtension.lowercased() == ending { to.deletePathExtension() }
        to = ComicFile.free(to.lastPathComponent, ending, in: to.deletingLastPathComponent())
        if format == .cover {
            guard let pages = a.book_pages ?? now.comic.volume?.pages else {
                throw Bench.Trouble(
                    "How many pages does the finished book have? The spine depends on it. Ask them, then pass it as book_pages.")
            }
            let paper = try a.paper.map { name in
                guard let p = Volume.Paper(rawValue: name.lowercased()) else {
                    throw Bench.Trouble(
                        "There is no paper “\(name)”. Use one of \(Volume.Paper.allCases.map(\.rawValue).joined(separator: ", ")).")
                }
                return p
            }
            let volume = Volume(pages: pages, paper: paper ?? now.comic.volume?.paper ?? .cream)
            let wrap = Wrap(now.comic, volume, store: now.store)
            report(0.2, "Drawing the cover")
            try wrap.pdf().write(to: to, options: .withoutOverwriting)
            // For the next time, here or in the app.
            if volume != now.comic.volume { try bench.edit(url.path, "Set Up Printed Book") { c, _ in c.comic.volume = volume } }
            var said =
                "Wrote \(to.path)\nThe back, the spine and the front in one, for a book of \(now.comic.size.inches) and \(volume.described)."
            if let why = volume.obstacle(now.comic.size) {
                said += "\n\(why) Another printer may take it as it is."
            } else {
                let corner = now.comic.style.rightToLeft ? "left" : "right"
                said +=
                    " Amazon wants the same size, page count and paper when the book is set up there. It puts a barcode in the bottom \(corner) corner of the back, where there should be nothing but a color."
            }
            guard let small = wrap.bitmap(scale: 1200 / wrap.size.width), let jpeg = Exporter.jpeg(small) else { return [.text(said)] }
            return [
                .text(said + "\nThis is how it lies on the printer’s sheet. An eighth of an inch is cut off all around."), .picture(jpeg),
            ]
        }
        let data: Data
        switch format {
        case .pdf: data = try draw.pdf { report($0, "Drawing pages") }
        case .cbz: data = try draw.cbz { report($0, "Drawing pages") }
        case .png:
            guard let image = draw.bitmap(now.comic.pages[page], scale: 300 / 72, bleed: a.bleed == true ? 9 : 0),
                let png = Exporter.png(image, dpi: 300)
            else {
                throw Exporter.Failure.couldNotDraw
            }
            data = png
        case .paperback, .cover: return []
        }
        try data.write(to: to, options: .withoutOverwriting)
        return [.text("Wrote \(to.path)")]
    }

    private struct Open: Decodable { var comic: String? }
    private static let openInApp = Tool(
        "open_in_app", "Open in Suddenly", "Brings a comic to the front in Suddenly for the person to see.", [], [comic]
    ) { (bench, a: Open, _) in
        let url = try bench.find(a.comic)
        try await Desk.open(url, front: true)
        return [.text("“\(url.deletingPathExtension().lastPathComponent)” is open in Suddenly.")]
    }

    private struct Publish: Decodable { var comic: String?, visibility: String? }
    private static let publishComic = Tool(
        "publish_comic", "Publish a comic",
        "Puts a comic on the person's shelf on the web, or a new edition of it if it is there already. Only when they asked for it. A new book is private, for them alone to see, unless they said it should be public or go to people with the link.",
        [.leaves],
        [comic, .pick("visibility", "For a new book. private when left out.", ["private", "link", "public"])]
    ) { (bench, a: Publish, report) in
        guard let c = Connection.load() else {
            throw Bench.Trouble(
                "This Mac isn't connected to an account yet. The person can do that in Suddenly: Settings, then Web, then Connect.")
        }
        let visibility = a.visibility ?? "private"
        guard ["private", "link", "public"].contains(visibility) else { throw Bench.Trouble("Use private, link or public.") }
        let book = try await c.cloud.publish(bench.find(a.comic), visibility: visibility, by: bench.who) { report($0, "Publishing") }
        let who =
            ["public": "Everybody can read it.", "link": "People with the link can read it."][book.visibility]
            ?? "Only the person can see it. They can change that at \(book.edit)."
        return [.text("\(book.new ? "Published" : "Published edition \(book.edition)"): \(book.url)\n\(who)")]
    }
}
