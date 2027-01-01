import PDFKit
import XCTest

@testable import ComicCore

/// A comic between its covers.
final class CoverTests: XCTestCase {
    private let store = AssetStore()
    private let family = [
        CastMember(name: "DAD", role: "the dad", player: .man), CastMember(name: "MIA", role: "the daughter", player: .girl),
        CastMember(name: "BISCUIT", role: "the dog", player: .dog),
    ]
    private let script = """
        TITLE: The Pancake Incident
        PAGE 1
        PANEL 1: The kitchen. Dad and Mia.
        DAD: Today I'm making *pancakes*.
        PANEL 2: Mia looks up.
        MIA: Again?
        PAGE 2
        PANEL 1: The beach. Everybody.
        CAPTION: One hour later.
        """

    private func comic(staged: Bool = true) -> Comic {
        Comic(title: "", script: script, cast: family).laidOut(staged: staged, store: store)
    }
    private func says(_ p: Page) -> [String] {
        p.elements.compactMap { e in if case .effect(let x) = e { x.text } else { nil } }
    }

    func testTheScriptGoesOnTellingTheStoryAndNothingElse() throws {
        let bare = comic()
        var bound = bare
        bound.putOn(.cover, store: store)
        bound.putOn(.back, store: store)
        XCTAssertEqual(bound.pages.map(\.role), [.cover, nil, nil, .back])
        XCTAssertEqual(Array(bound.pages[1...2]), bare.pages, "a cover leaves the pages alone")
        XCTAssertEqual(bound.pages.indices.map(bound.name), ["Cover", "Page 1", "Page 2", "Back cover"])
        XCTAssertEqual(bound.pages.indices.map(bound.storyPage), [nil, 0, 1, nil])

        // What goes by the script finds the same pages as before.
        XCTAssertEqual(bound.scripted(1).count, bare.scripted(0).count)
        XCTAssertEqual(bound.scripted(2).values.first?.lines.map(\.text), ["One hour later."])
        XCTAssertTrue(bound.scripted(0).isEmpty)
        func shape(_ c: Comic) -> [[String]] {
            c.pages.filter { $0.role == nil }.map { p in p.figures.map { "\($0.who ?? "") \($0.asset) \($0.center) \($0.width)" } }
        }
        var a = bare
        var b = bound
        a.stage(usual: .init(.home), store: store)
        b.stage(usual: .init(.home), store: store)
        XCTAssertEqual(shape(a), shape(b), "people stand where they stood without a cover")
        XCTAssertEqual(b.pages[0], bound.pages[0])

        // A longer script gets its page before the back cover, and the covers stay.
        bound.follow(Script(parsing: script + "\nPAGE 3\nPANEL 1: Bed.\nMIA: Night."), store: store)
        XCTAssertEqual(bound.pages.map(\.role), [.cover, nil, nil, nil, .back])
        XCTAssertEqual(bound.pages[3].root.panels.map(\.note), ["Bed."])
        XCTAssertEqual(bound.pages[1].id, bare.pages[0].id)

        // Nobody pays for a cover to be drawn who hasn't asked for one.
        var empty = comic(staged: false)
        empty.putOn(.cover, store: store)
        empty.putOn(.back, store: store)
        XCTAssertEqual(empty.jobs().map(\.page), [1, 1, 2])
    }

    func testEverybodyIsOnTheCoverUnderTheTitle() throws {
        var c = comic()
        c.author = "Rosa Leal"
        c.putOn(.cover, store: store)
        c.putOn(.back, store: store)
        let cover = c.pages[0]
        XCTAssertEqual(Set(cover.figures.compactMap(\.who)), ["DAD", "MIA", "BISCUIT"])
        XCTAssertNotNil(cover.root.panels[0].picture, "they are in the kitchen, where the story starts")
        XCTAssertEqual(says(cover).joined(separator: " "), "The Pancake Incident Rosa Leal")
        let letters = cover.elements.compactMap { e -> CGRect? in
            if case .effect(let x) = e { EffectArt(x).bounds.offsetBy(dx: x.center.x, dy: x.center.y) } else { nil }
        }
        for s in cover.figures {
            let face = store.faces(of: s)[0].box
            XCTAssertTrue(c.bounds.contains(face))
            for r in letters { XCTAssertFalse(r.intersects(face), "letters over \(s.who!)'s face") }
        }
        // At the back the smallest of them, out of the way of a barcode, and how the story opens.
        XCTAssertEqual(c.pages[3].figures.compactMap(\.who), ["BISCUIT"])
        let dog = try XCTUnwrap(c.pages[3].figures.first)
        XCTAssertLessThan(dog.pageRect(store.extent(dog.asset).box, of: store.size(dog.asset)).maxX, c.size.width - 2 * 72)
        guard case .balloon(let words) = try XCTUnwrap(c.pages[3].elements.last) else { return XCTFail("no words") }
        XCTAssertEqual(words.text, "“Today I'm making *pancakes*.”")
        // Asked for again, it is made anew in its place.
        let id = c.pages[0].id
        c.pages[0].elements = []
        c.putOn(.cover, store: store)
        XCTAssertEqual(c.pages.map(\.role), [.cover, nil, nil, .back])
        XCTAssertEqual(c.pages[0].id, id)
        XCTAssertEqual(c.pages[0].figures.count, 3)
    }

    func testAnyTitleFitsOnTheCover() {
        let titles = [
            "Go", "Mia", "The Pancake Incident", "Untitled", "Donaudampfschifffahrtsgesellschaft", "A A A A A A A A A A",
            "What My Grandfather Never Told Anybody About the Summer the River Ran Dry and We All Learned to Swim",
        ]
        for size in PageSize.all where size.name != "Newspaper strip" {
            for t in titles {
                var c = Comic(title: t, size: size, pages: [Page()])
                c.putOn(.cover, store: store)
                XCTAssertEqual(says(c.pages[0]).joined(separator: " "), t)
                let r = c.pages[0].elements.reduce(CGRect.null) { r, e in
                    if case .effect(let x) = e { r.union(EffectArt(x).bounds.offsetBy(dx: x.center.x, dy: x.center.y)) } else { r }
                }
                XCTAssertTrue(c.bounds.insetBy(dx: 6, dy: 6).contains(r), "“\(t)” on \(size.name): \(r)")
                XCTAssertLessThan(r.maxY, size.height * 0.4, "“\(t)” on \(size.name)")
            }
        }
    }

    func testTheCoverGoesAlongWithTheTitle() throws {
        var c = comic()
        c.putOn(.cover, store: store)
        func letters() -> [SoundEffect] { c.pages[0].elements.compactMap { if case .effect(let x) = $0 { x } else { nil } } }
        // Somebody made the letters green, larger and moved them. The next title is like that too.
        for k in c.pages[0].elements.indices {
            guard case .effect(var x) = c.pages[0].elements[k] else { continue }
            x.top = .green
            x.size *= 0.5
            x.center.y += 200
            c.pages[0].elements[k] = .effect(x)
        }
        let was = letters()
        c.title = "The Waffle Incident"
        XCTAssertEqual(letters().map(\.text).joined(separator: " "), "The Waffle Incident")
        XCTAssertEqual(letters().map(\.top), was.map(\.top))
        func middle(_ l: [SoundEffect]) -> Double { l.map { Double($0.center.y) }.reduce(0, +) / Double(l.count) }
        XCTAssertEqual(middle(letters()), middle(was), accuracy: 12)
        XCTAssertEqual(letters()[0].size, was[0].size, accuracy: was[0].size * 0.35)
        // One letter after the other, the way it is typed. Nothing is left behind and nothing piles up.
        for n in 0..."Waffles".count { c.title = String("Waffles".prefix(n)) }
        XCTAssertEqual(letters().map(\.text), ["Waffles"])

        // Whoever made it is on it too, until they are not.
        for n in 1..."Rosa Leal".count { c.author = String("Rosa Leal".prefix(n)) }
        XCTAssertEqual(letters().map(\.text), ["Waffles", "Rosa Leal"])
        XCTAssertGreaterThan(letters()[1].center.y, c.size.height * 0.9)
        c.author = nil
        XCTAssertEqual(letters().map(\.text), ["Waffles"])

        // What somebody wrote there themselves stays.
        guard let k = c.pages[0].elements.firstIndex(where: { !$0.isSticker }), case .effect(var x) = c.pages[0].elements[k] else {
            return XCTFail()
        }
        x.text = "Something else"
        c.pages[0].elements[k] = .effect(x)
        c.title = "Pancakes again"
        XCTAssertEqual(letters().map(\.text), ["Something else"])
    }

    func testACoverFromPhotosShowsTheBestOneWithTheTitleBesideIt() throws {
        var c = Comic(title: "Our summer")
        let wide = try XCTUnwrap(store.add(TestArt.plain(width: 1600, height: 500)))
        let small = try XCTUnwrap(store.add(TestArt.plain(width: 60, height: 90)))
        let tall = try XCTUnwrap(store.add(TestArt.plain(width: 1000, height: 1500)))
        // A face where the title would go.
        store.setScene(
            SceneInfo(faces: [.init(box: CGRect(x: 0.3, y: 0.06, width: 0.3, height: 0.2), mouth: CGPoint(x: 0.45, y: 0.22))]), for: tall)
        c.pages = SmartLayout.pages(from: [wide, small, tall], comic: c, store: store)
        c.putOn(.cover, store: store)
        XCTAssertEqual(c.pages[0].root.panels[0].picture?.asset, tall)
        guard case .effect(let title)? = c.pages[0].elements.first else { return XCTFail("no title") }
        XCTAssertGreaterThan(title.center.y, c.size.height * 0.6, "the title is where nobody's face is")
        c.author = "Rosa"
        guard case .effect(let name)? = c.pages[0].elements.last else { return XCTFail("no name") }
        XCTAssertLessThan(name.center.y, c.size.height * 0.1)
    }

    func testCoversStayAtTheEnds() {
        func roles(_ r: [Page.Role?]) -> [Page.Role?] {
            var c = Comic(pages: r.map { Page(role: $0) })
            c.bind()
            return c.pages.map(\.role)
        }
        XCTAssertEqual(roles([nil, .cover, nil]), [.cover, nil, nil])
        XCTAssertEqual(roles([.back, nil, .cover]), [.cover, nil, .back])
        XCTAssertEqual(roles([.cover, nil, .cover]), [.cover, nil, nil], "a copy of a cover is a page")
        XCTAssertEqual(roles([.cover, .back]), [.cover, nil, .back], "there is something between them")
        XCTAssertEqual(roles([nil, nil]), [nil, nil])
        XCTAssertNil(Page(role: .back).copied().role)
        let c = Comic(pages: [Page(role: .cover), Page(), Page(role: .back)])
        XCTAssertEqual(c.pages.indices.map(c.place), ["the cover", "page 1", "the back cover"])
    }

    func testBothSidesCanChangeAComicWithCovers() throws {
        let base = comic()
        var mine = base
        var theirs = base
        mine.putOn(.cover, store: store)
        mine.putOn(.back, store: store)
        theirs.pages.append(Page(root: .panel(Panel(note: "one more"))))
        theirs.title = "Waffles"
        let both = mine.merging(theirs, since: base)
        XCTAssertEqual(both.pages.map(\.role), [.cover, nil, nil, nil, .back])
        XCTAssertEqual(both.title, "Waffles")
        // Somebody gives it another title here while somebody else moves things on its cover there.
        var a = mine
        var b = mine
        a.title = "Crumbs"
        b.pages[0].elements.removeAll { $0.isSticker }
        let after = a.merging(b, since: mine)
        XCTAssertEqual(says(after.pages[0]), ["Crumbs"])
        XCTAssertTrue(after.pages[0].figures.isEmpty)
        // Two people thought of a cover.
        var other = base
        other.putOn(.cover, store: store)
        XCTAssertEqual(mine.merging(other, since: base).pages.map(\.role), [.cover, nil, nil, .back])
    }

    // MARK: Printed and published

    func testAPaperbackIsTheSizeAmazonAsksFor() throws {
        var c = comic()
        c.author = "Rosa & Leal"
        for _ in 0..<21 { c.pages.append(Page()) }
        XCTAssertEqual(Paperback.count(c), 24)
        let p = Paperback(c, store: store, dpi: 36)
        XCTAssertEqual(p.comic.pages.first?.role, .cover)
        XCTAssertEqual(p.comic.pages.last?.role, .back)
        XCTAssertGreaterThanOrEqual(p.comic.style.margin, 27, "nothing closer to the binding than three eighths of an inch")

        let pages = try XCTUnwrap(PDFDocument(data: p.pages()))
        XCTAssertEqual(pages.pageCount, 24, "an even number, without the covers")
        // Amazon asks for files that say nothing about themselves. Who wrote a book is asked when it is set up there.
        XCTAssertNil(pages.documentAttributes?[PDFDocumentAttribute.authorAttribute])
        let read = PDFDocument(data: try Exporter(c, store: store).pdf(dpi: 36))
        XCTAssertEqual(read?.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String, "Rosa & Leal", "one for reading does")
        for (n, x) in [(0, CGFloat(0)), (1, CGFloat(9))] {
            let sheet = try XCTUnwrap(pages.page(at: n))
            XCTAssertEqual(sheet.bounds(for: .mediaBox), CGRect(x: 0, y: 0, width: 477 + 9, height: 738 + 18))
            XCTAssertEqual(sheet.bounds(for: .trimBox), CGRect(x: x, y: 9, width: 477, height: 738), "page \(n + 1) is cut on its outside")
        }
        XCTAssertTrue(pages.page(at: 0)?.string?.uppercased().contains("PANCAKES") ?? false, pages.page(at: 0)?.string ?? "nothing")

        let cover = try XCTUnwrap(PDFDocument(data: p.cover()))
        XCTAssertEqual(cover.pageCount, 1)
        let box = try XCTUnwrap(cover.page(at: 0)).bounds(for: .mediaBox)
        let spine: CGFloat = 24 * 0.002347 * 72
        XCTAssertEqual(box.width, 477 + 477 + 18 + spine, accuracy: 0.01)
        XCTAssertEqual(box.height, 738 + 18, accuracy: 0.01)
        XCTAssertEqual(c.size.inches, "6.625 × 10.25 inches")

        // What it won't print is said before somebody uploads it.
        XCTAssertNil(Paperback.obstacle(c))
        c.pages.removeLast(2)
        XCTAssertEqual(Paperback.obstacle(c), "Amazon prints books from 24 pages. This one has 22 between its covers.")
        let refused = PageSize.all.filter { s in
            c.size = s
            return Paperback.obstacle(c)?.contains("8.5 × 11.69 inches") ?? false
        }
        XCTAssertEqual(refused.map(\.name), ["Newspaper strip", "Story", "Widescreen"])
    }

    func testAPictureThatRunsOffThePageGoesOnForWhoeverCutsIt() throws {
        let red = Backdrop(kind: .flat, front: Ink(hex: 0xFF0000))
        var c = Comic(pages: [Page(root: .panel(Panel(backdrop: red, border: .none, bleeds: true)))])
        func corner(_ c: Comic, _ bleed: CGFloat) throws -> [Int] {
            let page = try XCTUnwrap(PDFDocument(data: Exporter(c, store: store).pdf(dpi: 72, bleed: bleed))?.page(at: 0))
            let box = page.bounds(for: .mediaBox)
            XCTAssertEqual(box.size, CGSize(width: 477 + bleed * 2, height: 738 + bleed * 2))
            let i = try XCTUnwrap(page.thumbnail(of: box.size, for: .mediaBox).cgImage(forProposedRect: nil, context: nil, hints: nil))
            let one = NSBitmapImageRep(cgImage: i).colorAt(x: 2, y: 2)!.usingColorSpace(.sRGB)!
            return [one.redComponent, one.greenComponent, one.blueComponent].map { Int($0.rounded()) }
        }
        XCTAssertEqual(try corner(c, 9), [1, 0, 0])
        c.pages[0].root.updateAllPanels { $0.bleeds = false }
        XCTAssertEqual(try corner(c, 9), [1, 1, 1])
    }

    func testPagesKeepTheirNumbersInAPileOfFiles() throws {
        var c = Comic(title: "T", pages: [Page(), Page()])
        XCTAssertEqual(c.pages.indices.map(Exporter(c, store: store).number), ["001", "002"])
        c.putOn(.cover, store: store)
        c.putOn(.back, store: store)
        c.author = "R & L"
        let e = Exporter(c, store: store)
        XCTAssertEqual(c.pages.indices.map(e.number), ["000", "001", "002", "003"])
        let zip = String(decoding: try e.cbz(scale: 0.2), as: UTF8.self)
        XCTAssertTrue(zip.contains("<Writer>R &amp; L</Writer>"))
        XCTAssertTrue(zip.contains("<Page Image=\"0\" Type=\"FrontCover\"/><Page Image=\"3\" Type=\"BackCover\"/>"))
    }

    func testTheWebShowsCoversWhole() throws {
        var c = comic()
        c.putOn(.cover, store: store)
        c.putOn(.back, store: store)
        let pages = try Edition(c, store: store).manifest.pages
        XCTAssertEqual(pages.map(\.panels.count), [0, 2, 1, 0])
        for p in [pages[0], pages[3]] {
            XCTAssertFalse(p.letters.isEmpty)
            XCTAssertTrue(p.letters.allSatisfy { $0.panel == nil })
        }
        // The server knows no other kinds than these.
        let known: Set<String> = ["speech", "thought", "shout", "whisper", "electric", "caption", "effect", "sticker"]
        XCTAssertTrue(pages.flatMap(\.letters).allSatisfy { known.contains($0.kind) })
    }
}

/// Words under the pictures.
final class StorybookTests: XCTestCase {
    private let store = AssetStore()
    private let cast = [
        CastMember(name: "MIA", role: "the girl", player: .girl), CastMember(name: "PEPPER", role: "the cat", player: .cat),
    ]
    private let script = """
        TITLE: Mia Goes to the Moon
        PAGE 1
        PANEL 1: Mia's bedroom at night.
        CAPTION: Everybody in the house was sleeping. Almost everybody.
        MIA: I'm not tired.
        PANEL 2: The rooftops. Mia and Pepper.
        CAPTION: So they tiptoed over the rooftops, past the chimneys and the sleeping birds.
        PAGE 2
        PANEL 1: The moon.
        PEPPER: It is quiet here.
        """

    private func words(_ c: Comic, _ i: Int) throws -> (Balloon, room: CGRect, body: CGRect) {
        let b = try XCTUnwrap(c.told(on: c.pages[i]))
        return (b, try XCTUnwrap(c.layout(c.pages[i]).words), CGRect(center: b.center, size: BalloonText(b, style: c.style).body))
    }
    private func boxes(_ p: Page) -> [String] {
        p.elements.compactMap { if case .balloon(let b) = $0, b.kind == .caption { b.text } else { nil } }
    }
    private func said(_ p: Page) -> [String] {
        p.elements.compactMap { if case .balloon(let b) = $0, b.kind.isSaid { b.text } else { nil } }
    }

    private func book(_ size: PageSize = .comicBook, byPage: Bool = false) -> Comic {
        var c = Comic(size: size, cast: cast)
        c.style.tellStories(on: size)
        let s = Script(parsing: script)
        c.script = (byPage ? s.pageByPage : s).text
        return c.laidOut(staged: true, store: store)
    }

    func testCaptionsAreToldUnderThePictures() throws {
        for size in PageSize.all {
            let c = book(size)
            let (b, room, body) = try words(c, 0)
            XCTAssertEqual(
                b.text,
                "Everybody in the house was sleeping. Almost everybody.\nSo they tiptoed over the rooftops, past the chimneys and the sleeping birds."
            )
            XCTAssertTrue(room.insetBy(dx: -1, dy: -1).contains(body), "\(size.name): \(body) in \(room)")
            for p in c.layout(c.pages[0]).panels {
                XCTAssertFalse(p.bounds.intersects(room), "\(size.name): a picture over the words")
                XCTAssertGreaterThan(p.bounds.height, 30, size.name)
            }
            XCTAssertEqual(boxes(c.pages[0]), [])
            XCTAssertEqual(said(c.pages[0]), ["I'm not tired."])
            // Nothing to tell, so the picture has the page to itself.
            XCTAssertNil(c.pages[1].words)
            XCTAssertNil(c.told(on: c.pages[1]))
            XCTAssertEqual(said(c.pages[1]), ["It is quiet here."])
        }
    }

    func testOnePictureAPageRunsToTheEdges() throws {
        let c = book(byPage: true)
        XCTAssertEqual(c.pages.count, 3)
        let p = c.layout(c.pages[0]).panels[0]
        XCTAssertEqual(p.bounds.minX, 0)
        XCTAssertEqual(p.bounds.minY, 0)
        XCTAssertEqual(p.bounds.maxX, c.size.width)
        XCTAssertEqual(p.bounds.maxY, try words(c, 0).room.minY, accuracy: 20)
        XCTAssertEqual(c.layout(c.pages[2]).panels[0].bounds, c.bounds)
        // What is said stays clear of where the paper is cut.
        for page in c.pages {
            for case .balloon(let b) in page.elements where b.kind.isSaid {
                XCTAssertTrue(
                    c.bounds.insetBy(dx: 14, dy: 14).contains(CGRect(center: b.center, size: BalloonText(b, style: c.style).body)))
            }
        }
        XCTAssertEqual(c.closeUps(of: c.pages[0]).count, 0, "it is read as a whole")
        XCTAssertEqual(c.closeUps(of: c.pages[2]).count, 1)
    }

    func testItCanBeAComicAgain() throws {
        let comic = Comic(script: script, cast: cast).laidOut(staged: true, store: store)
        var c = comic
        c.tell(like: Storybook(), store: store)
        XCTAssertEqual(boxes(c.pages[0]), [])
        XCTAssertEqual(try words(c, 0).0.text.components(separatedBy: "\n").count, 2)
        XCTAssertEqual(said(c.pages[0]), said(comic.pages[0]))
        XCTAssertEqual(c.pages[1].elements.count, comic.pages[1].elements.count)
        // Set differently, it is still the same book.
        let was = c
        c.tell(
            like: {
                var s = Storybook(); s.size = 30; return s
            }(), store: store)
        XCTAssertGreaterThan(try XCTUnwrap(c.pages[0].words), try XCTUnwrap(was.pages[0].words))
        c.tell(like: Storybook(), store: store)
        XCTAssertEqual(c.pages[0].words, was.pages[0].words, "smaller letters give the pictures their room back")

        c.tell(like: nil, store: store)
        XCTAssertNil(c.pages[0].words)
        XCTAssertEqual(boxes(c.pages[0]), boxes(comic.pages[0]))
        let layout = c.layout(c.pages[0])
        for e in c.pages[0].elements {
            guard case .balloon(let b) = e, b.kind == .caption else { continue }
            let there = try XCTUnwrap(layout.home(of: e))
            XCTAssertEqual(b.text.hasPrefix("So they"), there.id == layout.panels[1].id, "each in the panel it came from")
        }
        // Words somebody wrote over come back as they wrote them.
        c.tell(like: Storybook(), store: store)
        c.tell("One.\nTwo.\nThree.", on: &c.pages[0], store: store)
        c.tell(like: nil, store: store)
        XCTAssertEqual(boxes(c.pages[0]), ["One.", "Two.", "Three."])
    }

    func testPicturesMakeRoomForTheWords() throws {
        var c = book(byPage: true)
        func fits(_ line: UInt = #line) throws {
            let (_, room, body) = try words(c, 0)
            XCTAssertTrue(room.insetBy(dx: -1, dy: -1).contains(body), "\(body) in \(room)", line: line)
        }
        func write(_ text: String) {
            let old = c
            for k in c.pages[0].elements.indices {
                guard case .balloon(var b) = c.pages[0].elements[k], b.kind == .plain else { continue }
                b.text = text
                c.pages[0].elements[k] = .balloon(b)
            }
            c.settle(since: old, store: store)
        }
        let usual = try XCTUnwrap(c.pages[0].words)
        write(Array(repeating: "Nobody in the whole wide world was as awake as Mia.", count: 9).joined(separator: " "))
        XCTAssertGreaterThan(try XCTUnwrap(c.pages[0].words), usual)
        try fits()
        write("Short.")
        XCTAssertEqual(try XCTUnwrap(c.pages[0].words), 0.18)
        try fits()
        // Room somebody chose stays, however little there is to say. It grows if it must.
        let old = c
        c.pages[0].words = 0.45
        c.settle(since: old, store: store)
        write("Short again.")
        XCTAssertEqual(try XCTUnwrap(c.pages[0].words), 0.45)
        write(Array(repeating: "Nobody in the whole wide world was as awake as Mia.", count: 14).joined(separator: " "))
        XCTAssertGreaterThan(try XCTUnwrap(c.pages[0].words), 0.45)
        try fits()
        // A whole chapter is too much for one page. It gets small, but it doesn't run off it.
        write(Array(repeating: "Nobody in the whole wide world was as awake as Mia.", count: 60).joined(separator: " "))
        try fits()
        write("And that was that.")
        XCTAssertEqual(c.told(on: c.pages[0])?.scale, 1, "there is room for full size again")

        // On other paper it still adds up.
        for size in PageSize.all {
            c.reshape(store: store) { $0.size = size }
            try fits()
        }
    }

    /// Somebody adds a page and types on it.
    func testWordsWrittenOnAnEmptyPageTakeTheMiddle() throws {
        var c = book(byPage: true)
        c.pages.append(c.blankPage)
        let i = c.pages.count - 1
        let room = try XCTUnwrap(c.layout(c.pages[i]).words)
        XCTAssertEqual(c.layout(c.pages[i]).panels[0].bounds.maxX, c.size.width)
        XCTAssertNil(c.told(on: c.pages[i]))
        var old = c
        var b = Balloon(kind: .plain, text: "", center: CGPoint(x: room.minX + 30, y: room.minY + 8))
        c.pages[i].elements.append(.balloon(b))
        c.settle(since: old, store: store)
        XCTAssertEqual(try words(c, i).0.center, room.center)
        old = c
        b.text = Array(repeating: "Nobody knows how they got home.", count: 8).joined(separator: " ")
        c.pages[i].elements = [.balloon(b)]
        c.settle(since: old, store: store)
        let (_, now, body) = try words(c, i)
        XCTAssertGreaterThan(now.height, room.height)
        XCTAssertTrue(now.insetBy(dx: -1, dy: -1).contains(body))
        // Words moved by hand stay where they were put.
        old = c
        guard case .balloon(var moved) = c.pages[i].elements[0] else { return XCTFail() }
        moved.center.x += 20
        c.pages[i].elements = [.balloon(moved)]
        c.settle(since: old, store: store)
        XCTAssertEqual(try words(c, i).0.center, moved.center)
    }

    func testAPictureAPageAndBack() throws {
        let s = Script(parsing: script)
        XCTAssertEqual(s.pageByPage.pages.map(\.panels.count), [1, 1, 1])
        XCTAssertEqual(s.pageByPage.gathered(5).pages.map(\.panels.count), [3])
        XCTAssertEqual(s.pageByPage.gathered(2).pages.map(\.panels.count), [1, 2])
        XCTAssertEqual(s.pageByPage.gathered(2).pages.flatMap(\.panels), s.pages.flatMap(\.panels))
        XCTAssertEqual(s.gathered(2), s, "somebody laid this one out")

        // Photos get a page each, with room to say something about them.
        var c = Comic()
        c.style.tellStories(on: c.size)
        let ids = try (1...3).map { try XCTUnwrap(store.add(TestArt.plain(width: 100 * $0, height: 200))) }
        let pages = SmartLayout.pages(from: ids, comic: c, store: store)
        XCTAssertEqual(pages.map { $0.root.panels.compactMap(\.picture?.asset) }, ids.map { [$0] })
        XCTAssertTrue(pages.allSatisfy { $0.words != nil })
    }

    func testANewScriptIsToldTheSameWay() throws {
        var c = book(byPage: true)
        for k in c.pages[0].elements.indices {
            guard case .balloon(var b) = c.pages[0].elements[k], b.kind == .plain else { continue }
            b.textColor = .red
            c.pages[0].elements[k] = .balloon(b)
        }
        let figures = c.pages[0].figures.count
        c.follow(Script(parsing: c.script.replacingOccurrences(of: "Almost everybody.", with: "But not Mia.")), store: store)
        let (b, room, body) = try words(c, 0)
        XCTAssertEqual(b.text, "Everybody in the house was sleeping. But not Mia.")
        XCTAssertEqual(b.textColor, .red, "how somebody set the words stays")
        XCTAssertTrue(room.insetBy(dx: -1, dy: -1).contains(body))
        XCTAssertEqual(c.pages[0].figures.count, figures)
        XCTAssertEqual(c.pages.count, 3)
        XCTAssertFalse(c.scripted(0).isEmpty, "the words under a picture don't make its panel look changed")
    }

    func testTheFirstPictureHasNoFrameEither() throws {
        var c = Comic(title: "The Moon Is Late", cast: cast)
        c.style.tellStories(on: c.size)
        let was = c.pages[0].id
        let script = "PAGE 1\nPANEL 1: A roof.\nCAPTION: Good night, moon.\nPAGE 2\nPANEL 1: A bed.\nCAPTION: It isn't there."
        c.follow(Script(parsing: script), store: store)
        XCTAssertEqual(c.pages[0].id, was)
        XCTAssertEqual(c.pages.flatMap(\.root.panels).map(\.bleeds), [true, true])
        XCTAssertEqual(c.pages.flatMap(\.root.panels).map(\.border), [.none, .none])
        // A frame somebody gave it stays, and so does the one of a comic.
        c.pages[0].root.updatePanel(c.pages[0].root.panels[0].id) { $0.border = .ink }
        c.follow(Script(parsing: c.script), store: store)
        XCTAssertEqual(c.pages[0].root.panels[0].border, .ink)
        var comic = Comic()
        comic.follow(Script(parsing: "PAGE 1\nPANEL 1: A roof.\nCAPTION: Good night, moon."), store: store)
        XCTAssertEqual(comic.pages[0].root.panels.map(\.border), [.ink])
    }

    func testPlainWordsAreSetLikeABook() {
        var style = ComicStyle()
        let b = Balloon(
            kind: .plain, text: "Once upon a time there was a girl who could not sleep, and a cat who would not.", center: .zero, width: 300
        )
        XCTAssertTrue(style.allCaps)
        let comic = BalloonText(b, style: style)
        style.storybook = Storybook()
        let book = BalloonText(b, style: style)
        XCTAssertEqual(book.fontSize, 18)
        XCTAssertLessThan(comic.fontSize, book.fontSize)
        XCTAssertGreaterThan(book.lines.count, 1)
        // No line is much shorter than the others.
        XCTAssertGreaterThan(book.lines.map(\.width).min()!, book.lines.map(\.width).max()! * 0.6)
        // A tail makes no sense there, whatever a file says.
        var tailed = b
        tailed.tails = [Tail(tip: CGPoint(x: 300, y: 300))]
        XCTAssertEqual(BalloonArt(tailed, style: style).bounds, BalloonArt(b, style: style).bounds)
    }

    func testTheWebTellsItAsAWhole() throws {
        let m = try Edition(book(byPage: true), store: store).manifest
        XCTAssertEqual(m.pages.map(\.panels.count), [0, 0, 1])
        let told = try XCTUnwrap(m.pages[0].letters.first { $0.text.hasPrefix("Everybody") })
        XCTAssertEqual(told.kind, "caption")
        XCTAssertNil(told.panel)
    }
}
