import CoreGraphics
import CryptoKit
import XCTest

@testable import ComicCore

/// Comics that more than one program works on, and comics on their way to the web.
final class SharingTests: XCTestCase {
    private var folder: URL!
    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("suddenly-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        FakeServer.calls = []
        FakeServer.route = nil
    }
    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
        FakeServer.route = nil
    }

    // MARK: Files

    func testNamesForNewComics() throws {
        XCTAssertEqual(ComicFile.free("AC/DC: Live", in: folder).lastPathComponent, "AC-DC- Live.suddenly")
        XCTAssertEqual(ComicFile.free("  ..  ", in: folder).lastPathComponent, "Untitled.suddenly")
        XCTAssertEqual(ComicFile.free("../../etc/passwd", in: folder).deletingLastPathComponent().path, folder.path)
        try Data().write(to: folder.appendingPathComponent("Cat.pdf"))
        XCTAssertEqual(ComicFile.free("Cat", "pdf", in: folder).lastPathComponent, "Cat 2.pdf")
        XCTAssertEqual(ComicFile.free("Cat", in: folder).lastPathComponent, "Cat.suddenly")
    }

    func testAChangeFromOutsideTouchesOnlyWhatItHasTo() throws {
        let url = folder.appendingPathComponent("a.suddenly")
        let (comic, store) = SampleComic.make()
        try ComicFile.create(comic, store: store, at: url)
        let old = Date(timeIntervalSince1970: 1_000_000)
        let picture = url.appendingPathComponent("images/\(comic.assetIDs.sorted()[0])")
        try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: picture.path)
        XCTAssertNil(ComicFile.mark(on: url))

        try ComicFile.edit(url, by: "Codex", "Change Style") { $0.comic.title = "Again" }
        XCTAssertEqual(ComicFile.mark(on: url), .init(by: "Codex", what: "Change Style"))
        XCTAssertEqual(try ComicFile.read(url).comic.title, "Again")
        XCTAssertEqual(
            try FileManager.default.attributesOfItem(atPath: picture.path)[.modificationDate] as? Date, old,
            "pictures that stay are left alone")
        // Who is who in the pictures is still known.
        XCTAssertEqual(try ComicFile.read(url).store.namedFaces.count, store.namedFaces.count)

        // Looking without changing anything leaves no mark, and trouble in the middle leaves the comic as it was.
        try ComicFile.edit(url, by: "Claude", "Nothing") { _ in }
        XCTAssertEqual(ComicFile.mark(on: url)?.by, "Codex")
        XCTAssertThrowsError(
            try ComicFile.edit(url, by: "Claude", "Half") { c in
                c.comic.title = "Half"
                throw ComicFile.Failure.busy("x")
            })
        XCTAssertEqual(try ComicFile.read(url).comic.title, "Again")
        XCTAssertThrowsError(try ComicFile.read(folder.appendingPathComponent("none.suddenly"))) {
            XCTAssertTrue($0.localizedDescription.contains("none.suddenly"))
        }
    }

    func testTheBookItBecameStaysWithTheComic() throws {
        let url = folder.appendingPathComponent("a.suddenly")
        let (comic, store) = SampleComic.make()
        let book = Publication(server: "https://x.test", owner: "ada", book: UUID(), url: "https://x.test/@ada/a")
        try ComicFile.create(comic, store: store, at: url)
        try ComicFile.edit(url, by: "Claude", "Publish") { $0.publication = book }
        XCTAssertEqual(try ComicFile.read(url).publication, book)
        // The app writes whole packages. It hands the book on.
        let package = try FileWrapper(url: url)
        let saved = try ComicPackage.wrapper(comic, store: store, publication: ComicPackage.publication(in: package), updating: package)
        XCTAssertEqual(ComicPackage.publication(in: saved), book)
        XCTAssertTrue(book.isHere(URL(string: "https://x.test")!, "ada"))
        XCTAssertFalse(book.isHere(URL(string: "https://x.test")!, "bo"), "somebody else's book on the same Mac")
    }

    func testBothSidesKeepWhatTheyDid() {
        var base = Comic(title: "A", pages: (0..<3).map { _ in Page(root: .panel(Panel())) })
        base.script = "PAGE 1"
        var mine = base
        var theirs = base
        mine.pages[0].elements = [.balloon(Balloon(text: "mine", center: .zero))]
        mine.style.gutter = 20
        mine.pages.append(Page(root: .panel(Panel(note: "new here"))))
        theirs.pages[1].elements = [.balloon(Balloon(text: "theirs", center: .zero))]
        theirs.title = "B"
        theirs.pages.remove(at: 2)
        let both = mine.merging(theirs, since: base)
        XCTAssertEqual(both.pages.map { $0.elements.first?.words ?? $0.root.panels[0].note }, ["mine", "theirs", "new here"])
        XCTAssertEqual(both.title, "B")
        XCTAssertEqual(both.style.gutter, 20)
        // Where both changed the same page, whoever came last has it.
        mine.pages[1].elements = [.balloon(Balloon(text: "also mine", center: .zero))]
        XCTAssertEqual(mine.merging(theirs, since: base).pages[1].elements.first?.words, "theirs")
        // With nothing done here, it is simply theirs.
        XCTAssertEqual(base.merging(theirs, since: base), theirs)
    }

    func testAFileWithTheSamePageTwiceDoesNotStopAnything() {
        let page = Page(root: .panel(Panel()))
        let odd = Comic(pages: [page, page])
        var mine = odd
        mine.title = "Mine"
        XCTAssertEqual(mine.merging(odd, since: odd).title, "Mine")
    }

    // MARK: Taking a comic apart for the web

    func testAnEditionPutsTogetherIsThePageAgain() throws {
        let (comic, store) = SampleComic.make()
        let e = try Edition(comic, store: store)
        let m = e.manifest
        XCTAssertEqual(m.title, "The Keeper")
        XCTAssertEqual(m.pages.map(\.panels.count), [5, 4])
        XCTAssertFalse(m.right_to_left)
        XCTAssertEqual(m.pages.map(\.letters.count).reduce(0, +), 10)
        XCTAssertEqual(m.pages[0].letters.compactMap(\.panel).sorted(), [0, 1, 2, 3, 4, 4])
        XCTAssertTrue(m.pages[0].letters.contains { $0.kind == "effect" && $0.text == "KLANG!" })
        for p in m.pages {
            let hashes = [p.image, try XCTUnwrap(p.art)] + p.letters.map(\.image)
            for h in hashes { XCTAssertEqual(SHA256.hash(data: try e.data(h)).map { String(format: "%02x", $0) }.joined(), h) }
            // The art with every balloon put back in its place looks like the finished page.
            func small(_ draw: (CGContext, CGSize) throws -> Void) rethrows -> [UInt8] {
                var px = [UInt8](repeating: 0, count: 200 * 300 * 4)
                let c = CGContext(
                    data: &px, width: 200, height: 300, bitsPerComponent: 8, bytesPerRow: 800,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                c.interpolationQuality = .high
                try draw(c, CGSize(width: 200, height: 300))
                return px
            }
            func image(_ h: String) throws -> CGImage {
                try XCTUnwrap(CGImageSourceCreateWithData(e.data(h) as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
            }
            let whole = try small { c, s in c.draw(try image(p.image), in: CGRect(origin: .zero, size: s)) }
            let built = try small { c, s in
                c.draw(try image(p.art!), in: CGRect(origin: .zero, size: s))
                for l in p.letters {
                    c.draw(
                        try image(l.image),
                        in: CGRect(
                            x: l.box[0] * s.width, y: (1 - l.box[1] - l.box[3]) * s.height, width: l.box[2] * s.width,
                            height: l.box[3] * s.height))
                }
            }
            let off = zip(whole, built).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
            XCTAssertLessThan(Double(off) / Double(whole.count), 2, "on average, out of 255")
        }
    }

    func testAnEditionWithoutWordsNeedsNoSecondPicture() throws {
        let e = try Edition(Comic(title: " ", pages: [Page(root: .panel(Panel()))]), store: AssetStore())
        XCTAssertEqual(e.manifest.title, "Untitled")
        XCTAssertNil(e.manifest.pages[0].art)
        XCTAssertTrue(e.manifest.pages[0].letters.isEmpty)
    }

    // MARK: The web

    private let book = "0197f3a0-0000-7000-8000-000000000001"
    private var me: [String: Any] {
        [
            "session": book, "email": "ada@example.com", "profile": ["handle": "ada", "name": "Ada", "url": "https://x.test/@ada"],
            "drawing": true,
            "allowance": [
                "plan": ["id": "inks", "name": "Inks", "pictures": 150, "scripts": 100], "status": "active",
                "renews": "2027-01-30T00:00:00Z", "pictures_used": 160, "scripts_used": 1,
            ],
        ]
    }

    func testPublishingSendsOnlyWhatIsMissing() async throws {
        let url = folder.appendingPathComponent("a.suddenly")
        let (comic, store) = SampleComic.make()
        let me = me
        let book = book
        try ComicFile.create(comic, store: store, at: url)
        nonisolated(unsafe) var had = Set<String>()
        nonisolated(unsafe) var editions = 0
        FakeServer.route = { c in
            let path = c.url.path
            if path == "/api/me" { return (200, me) }
            if path == "/api/editions" {
                let all = Set(
                    (c.body["pages"] as! [[String: Any]]).flatMap { p in
                        [p["image"] as! String, p["art"] as! String] + (p["letters"] as! [[String: Any]]).map { $0["image"] as! String }
                    })
                return (200, ["id": book, "missing": all.subtracting(had).sorted()])
            }
            if path.hasPrefix("/api/files/") {
                had.insert(c.url.lastPathComponent)
                return (200, [:])
            }
            editions += 1
            return (
                200,
                [
                    "id": book, "new": editions == 1, "edition": editions, "visibility": "link", "url": "https://x.test/@ada/a",
                    "edit": "https://x.test/app/books/a",
                ]
            )
        }
        let cloud = Cloud(base: URL(string: "https://x.test")!, token: "t", session: FakeServer.session)
        nonisolated(unsafe) var seen: [Double] = []
        let lock = NSLock()
        let first = try await cloud.publish(url, visibility: "link", by: "Ada") { p in lock.withLock { seen.append(p) } }
        XCTAssertTrue(first.new)
        XCTAssertEqual(seen.last, 1)
        let files = FakeServer.calls.filter { $0.method == "PUT" }
        XCTAssertEqual(files.count, 14, "two pages, two more without lettering, ten pieces of lettering")
        XCTAssertTrue(
            files.allSatisfy { SHA256.hash(data: $0.raw).map { String(format: "%02x", $0) }.joined() == $0.url.lastPathComponent })
        XCTAssertTrue(FakeServer.calls.allSatisfy { $0.headers["Authorization"] == "Bearer t" })
        XCTAssertNil(FakeServer.calls.first { $0.url.path == "/api/editions" }?.body["book"])

        // Again, with one word changed: the same book, and only what is new goes over the wire.
        FakeServer.calls = []
        try ComicFile.edit(url, by: "Ada", "Text") { c in
            if case .balloon(var b) = c.comic.pages[1].elements[0] {
                b.text += " Really."
                c.comic.pages[1].elements[0] = .balloon(b)
            }
        }
        let second = try await cloud.publish(url, visibility: "public", by: "Ada")
        XCTAssertEqual(second.edition, 2)
        XCTAssertEqual((FakeServer.calls.first { $0.url.path == "/api/editions" }?.body["book"] as? String)?.lowercased(), book)
        XCTAssertEqual(FakeServer.calls.filter { $0.method == "PUT" }.count, 2, "the finished page and one balloon")
    }

    func testAFullPlanSaysSoBeforeAnythingIsSent() async throws {
        let url = folder.appendingPathComponent("b.suddenly")
        let (comic, store) = SampleComic.make()
        let book = book
        try ComicFile.create(comic, store: store, at: url)
        nonisolated(unsafe) var me = me
        me["sharing"] = ["used": 2, "most": 2]
        FakeServer.calls = []
        FakeServer.route = { c in
            switch c.url.path {
            case "/api/me": (200, me)
            case "/api/editions": (200, ["id": book, "missing": []])
            default:
                (
                    200,
                    [
                        "id": book, "new": true, "edition": 1, "visibility": "private", "url": "https://x.test/@ada/b",
                        "edit": "https://x.test/app/books/b",
                    ]
                )
            }
        }
        let cloud = Cloud(base: URL(string: "https://x.test")!, token: "t", session: FakeServer.session)
        do {
            _ = try await cloud.publish(url, visibility: "public", by: "Ada")
            XCTFail()
        } catch { XCTAssertEqual((error as? Cloud.Failure)?.code, "too_many") }
        XCTAssertEqual(FakeServer.calls.map(\.url.path), ["/api/me"])
        _ = try await cloud.publish(url, visibility: "private", by: "Ada")
        // It is on the shelf now: a new edition is always fine.
        _ = try await cloud.publish(url, visibility: "public", by: "Ada")
        me["sharing"] = ["used": 9, "most": NSNull()]
        let free = try await cloud.account()
        XCTAssertFalse(free.isFull)
        XCTAssertEqual(free.sharing?.used, 9)
        me["sharing"] = nil
        let old = try await cloud.account()
        XCTAssertFalse(old.isFull, "a server that doesn't say")
    }

    func testWhatTheServerSaysReachesPeople() async throws {
        let cloud = Cloud(base: URL(string: "https://x.test")!, token: "t", session: FakeServer.session)
        let me = me
        FakeServer.route = { _ in (402, ["error": ["code": "used_up", "message": "No pictures left."]]) }
        do {
            _ = try await cloud.account()
            XCTFail()
        } catch { XCTAssertEqual(error as? Cloud.Failure, .init(code: "used_up", message: "No pictures left.")) }
        FakeServer.route = { _ in (404, "<html>") }
        do {
            _ = try await cloud.account()
            XCTFail()
        } catch { XCTAssertTrue(error.localizedDescription.contains("404")) }
        FakeServer.route = { _ in (200, "[1]") }
        do {
            _ = try await cloud.account()
            XCTFail()
        } catch { XCTAssertEqual((error as? Cloud.Failure)?.code, "garbled") }
        FakeServer.route = { _ in (200, me) }
        let a = try await cloud.account()
        XCTAssertEqual(a.allowance.picturesLeft, 0, "never fewer than none")
        XCTAssertEqual(a.allowance.scriptsLeft, 99)
    }

    func testTheTokenIsForNobodyElse() throws {
        setenv("SUDDENLY_ACCOUNT", folder.appendingPathComponent("in/here/account.json").path, 1)
        defer { unsetenv("SUDDENLY_ACCOUNT") }
        XCTAssertNil(Connection.load())
        let c = Connection(server: URL(string: "https://x.test")!, token: "secret")
        for _ in 0..<2 {
            try c.save()
            XCTAssertEqual(Connection.load(), c)
            XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: Connection.file.path)[.posixPermissions] as? Int, 0o600)
        }
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: Connection.file.deletingLastPathComponent().path), ["account.json"],
            "no drafts left lying around")
        Connection.forget()
        XCTAssertNil(Connection.load())
    }
}
